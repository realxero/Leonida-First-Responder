# Controle complet du mod, hors jeu : tests, validation statique, taille des sources, liste des fichiers.
#
#   .\tools\verifier.ps1                 tout
#   .\tools\verifier.ps1 -Filtre radio   seulement les fichiers de test dont le nom contient "radio"
#
# Le depot n'est jamais modifie. Les tests tournent sur une copie temporaire sans les voix ni les images :
# le lanceur de tests recopie tout le dossier a chaque fichier, et ces 3 600 petits fichiers prenaient
# plusieurs minutes. Les fichiers de test sont independants : ils tournent en parallele.
#
# Outils cherches, dans l'ordre : -Sdk / -Vise, puis LEONIDA_VISE_SDK / LEONIDA_VISE,
# puis ..\outils\vise-sdk-0.9.0 a cote du depot et le runner du Bureau.
param(
    [string]$Filtre = "",
    [string]$Sdk = $env:LEONIDA_VISE_SDK,
    [string]$Vise = $env:LEONIDA_VISE,
    [int]$Paralleles = 6
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if (-not $Sdk) { $Sdk = Join-Path (Split-Path -Parent $root) "outils\vise-sdk-0.9.0" }
if (-not $Vise) { $Vise = Join-Path $env:USERPROFILE "Desktop\VODKA" }
$runner = Join-Path $Sdk "bin\vise-mod-test.exe"
$validator = Join-Path $Vise "tools\validate-luau-scripts.py"
$natives = Join-Path $Vise "profiles\natives.1.0.2.1.json"
foreach ($f in $runner, $validator, $natives) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Outil introuvable : $f (voir CONTRIBUTING.md, Outils)" }
}

$started = Get-Date
$tmpRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$tmp = Join-Path $tmpRoot ("leonida-check-" + [guid]::NewGuid().ToString("N"))
$failed = @()
try {
    # --- copie legere : le code seulement
    $mod = Join-Path $tmp "scripts"
    New-Item -ItemType Directory -Path (Join-Path $mod "lib") -Force | Out-Null
    Copy-Item (Join-Path $root "scripts\*.luau") $mod
    Copy-Item (Join-Path $root "scripts\lib\leonida_responder") (Join-Path $mod "lib") -Recurse

    # --- tests, un processus par fichier
    $tests = @(Get-ChildItem (Join-Path $root "tests") -Filter "*.test.luau" | Where-Object { $_.Name -like "*$Filtre*" })
    if ($tests.Count -eq 0) { throw "Aucun fichier de test ne contient '$Filtre'" }
    $queue = New-Object Collections.Queue (, $tests)
    $running = @(); $passed = 0; $lost = 0
    while ($queue.Count -gt 0 -or $running.Count -gt 0) {
        while ($queue.Count -gt 0 -and $running.Count -lt $Paralleles) {
            $t = $queue.Dequeue()
            $dir = Join-Path $tmp ("t-" + $t.BaseName)
            New-Item -ItemType Directory -Path $dir | Out-Null
            Copy-Item -LiteralPath $t.FullName $dir
            $log = Join-Path $dir "sortie.txt"
            $arguments = '"{0}" --tests "{1}" --lib "{2}" --natives "{3}"' -f $mod, $dir, (Join-Path $Vise "scripts\lib"), $natives
            $p = Start-Process $runner -ArgumentList $arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err"
            $null = $p.Handle # sans cela, Windows PowerShell perd le code de sortie
            $running += [pscustomobject]@{ Name = $t.Name; Process = $p; Log = $log }
        }
        Start-Sleep -Milliseconds 100
        foreach ($r in @($running | Where-Object { $_.Process.HasExited })) {
            $running = @($running | Where-Object { $_ -ne $r })
            $text = (Get-Content -LiteralPath $r.Log -Raw -Encoding UTF8) + (Get-Content -LiteralPath "$($r.Log).err" -Raw -Encoding UTF8)
            $m = [regex]::Match($text, '(\d+) passed, (\d+) failed')
            if ($m.Success) { $passed += [int]$m.Groups[1].Value; $lost += [int]$m.Groups[2].Value }
            if ($r.Process.ExitCode -ne 0 -or -not $m.Success -or [int]$m.Groups[1].Value -eq 0) {
                $failed += "tests : $($r.Name)"
                Write-Host "ECHEC $($r.Name)" -ForegroundColor Red
                Write-Host $text
            } else {
                Write-Host ("ok    {0} ({1})" -f $r.Name, $m.Groups[1].Value)
            }
        }
    }
    Write-Host ("Tests : {0} reussis, {1} echoues, {2} fichiers" -f $passed, $lost, $tests.Count)

    if (-not $Filtre) {
        # --- validation statique, avec les modules communs de VISE a cote de ceux du mod
        $static = Join-Path $tmp "statique\scripts"
        New-Item -ItemType Directory -Path (Join-Path $static "lib") -Force | Out-Null
        Get-ChildItem (Join-Path $Vise "scripts\lib") -Filter "*.luau" -File | Where-Object { $_.Name -notlike "leonida_*" } |
            Copy-Item -Destination (Join-Path $static "lib")
        Copy-Item (Join-Path $mod "*.luau") $static
        Copy-Item (Join-Path $mod "lib\leonida_responder") (Join-Path $static "lib") -Recurse
        $files = @(Join-Path $static "leonida_responder.luau") + @(Get-ChildItem (Join-Path $static "lib\leonida_responder") -Recurse -Filter "*.luau" | ForEach-Object FullName)
        $ErrorActionPreference = "Continue"
        $report = @(& python $validator --check @files)
        $code = $LASTEXITCODE
        $ErrorActionPreference = "Stop"
        $report | Select-Object -Last 3 | Write-Host
        if ($code -ne 0) { $failed += "validation statique"; $report | Write-Host }

        # --- noms oublies : ils valent nil et ne se voient qu'en jeu, le validateur ne les signale pas
        $ErrorActionPreference = "Continue"
        $report = @(& python (Join-Path $PSScriptRoot "noms-inconnus.py") @files)
        $code = $LASTEXITCODE
        $ErrorActionPreference = "Stop"
        $report | Select-Object -Last 1 | Write-Host
        if ($code -ne 0) { $failed += "noms inconnus"; $report | Write-Host }

        # --- taille : VISE refuse un script de plus de 262 144 octets
        $limit = 262144
        foreach ($f in Get-ChildItem (Join-Path $root "scripts") -Recurse -Filter "*.luau") {
            if ($f.Length -gt $limit) { $failed += "taille : $($f.Name) depasse $limit octets" }
        }
        $main = (Get-Item (Join-Path $root "scripts\leonida_responder.luau")).Length
        Write-Host ("Script principal : {0:N0} octets, marge {1:N0} octets" -f $main, ($limit - $main))

        # --- mods.json doit lister exactement ce qui est distribue
        $listed = @((Get-Content (Join-Path $root "mods.json") -Raw -Encoding UTF8 | ConvertFrom-Json).files)
        $present = @(Get-ChildItem (Join-Path $root "scripts"), (Join-Path $root "plugins") -Recurse -File |
            Where-Object { $_.Name -ne "lengths.txt" -and $_.FullName -notmatch '\\(\.data|__pycache__)\\' } |
            ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') })
        # une entree qui finit par / couvre tout un dossier (voix, glyphes)
        $folders = @($listed | Where-Object { $_.EndsWith("/") })
        foreach ($d in $folders) { if (-not (Test-Path (Join-Path $root $d))) { $failed += "mods.json : dossier $d absent" } }
        $listed = @($listed | Where-Object { -not $_.EndsWith("/") })
        $present = @($present | Where-Object { $f = $_; -not ($folders | Where-Object { $f.StartsWith($_) }) })
        $diff = @(Compare-Object $listed $present)
        foreach ($d in $diff) {
            $what = if ($d.SideIndicator -eq "<=") { "absent du disque" } else { "absent de mods.json" }
            $failed += "mods.json : $($d.InputObject) $what"
        }
        Write-Host ("mods.json : {0} fichiers, {1} ecart(s)" -f ($listed.Count + $folders.Count), $diff.Count)
    }
} finally {
    if ($tmp.StartsWith($tmpRoot, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $tmp)) {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Write-Host ("Duree : {0:N0} s" -f ((Get-Date) - $started).TotalSeconds)
if ($failed.Count -gt 0) {
    $failed | ForEach-Object { Write-Host "ECHEC $_" -ForegroundColor Red }
    exit 1
}
Write-Host "Tout est bon."
