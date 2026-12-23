# Compile les plugins dont la source est dans ce depot.
#
#   .\tools\build-plugins.ps1                       compile dans build\plugins, ne remplace rien
#   .\tools\build-plugins.ps1 -Plugin swat          un seul plugin : swat, rs ou ui
#   .\tools\build-plugins.ps1 -Plugin swat -Installer   copie aussi le resultat dans plugins\
#
# leonida_native.asi n'est pas compile ici : la source de la version distribuee (0.4.23) n'est pas
# dans le depot. plugins-source\leonida_fr_swat ne contient que la 0.4.6, utilisee pour leonida_fr_swat.asi.
#
# CMake n'est pas necessaire. Il faut Visual Studio Build Tools (C++), le SDK VISE et Rust.
param(
    [ValidateSet("swat", "rs", "ui", "tous")][string]$Plugin = "tous",
    [switch]$Installer,
    [string]$Sdk = $env:LEONIDA_VISE_SDK
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$outils = Join-Path (Split-Path -Parent $root) "outils"
if (-not $Sdk) { $Sdk = Join-Path $outils "vise-sdk-0.9.0" }
$out = Join-Path $root "build\plugins"
New-Item -ItemType Directory -Path $out -Force | Out-Null

function Import-VcVars {
    if (Get-Command cl.exe -ErrorAction SilentlyContinue) { return }
    $bat = @(Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft Visual Studio\*\*\VC\Auxiliary\Build\vcvars64.bat",
        "$env:ProgramFiles\Microsoft Visual Studio\*\*\VC\Auxiliary\Build\vcvars64.bat" -ErrorAction SilentlyContinue) | Select-Object -Last 1
    if (-not $bat) { throw "Visual Studio Build Tools (C++) introuvable" }
    cmd.exe /d /c "`"$($bat.FullName)`" >nul 2>nul && set" | ForEach-Object {
        if ($_ -match '^([^=]+)=(.*)$') { Set-Item -LiteralPath "env:$($Matches[1])" -Value $Matches[2] }
    }
}

function Save-Result([string]$built, [string]$name) {
    $target = Join-Path $out $name
    if ($built -ne $target) { Copy-Item -LiteralPath $built $target -Force }
    # le nom du compte Windows ne doit pas partir dans un fichier public
    $text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($target))
    if ($text.IndexOf("\Users\$env:USERNAME", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        throw "$name contient le chemin du dossier utilisateur : ne pas le distribuer"
    }
    if ($Installer) { Copy-Item -LiteralPath $target (Join-Path $root "plugins\$name") -Force }
    "{0}  {1:N0} octets  sha256 {2}" -f $name, (Get-Item $target).Length, (Get-FileHash $target -Algorithm SHA256).Hash.ToLower()
}

if ($Plugin -in "swat", "tous") {
    if (-not (Test-Path (Join-Path $Sdk "include\vise.hpp"))) { throw "SDK VISE introuvable : $Sdk" }
    Import-VcVars
    $obj = Join-Path $root "build\obj-swat"
    New-Item -ItemType Directory -Path $obj -Force | Out-Null
    $src = Join-Path $root "plugins-source\leonida_fr_swat\src"
    # cl transmet mal a link les chemins avec des espaces : tout se compile depuis le dossier de sortie
    Push-Location $obj
    try {
        & cl.exe /nologo /std:c++20 /EHsc /LD /O2 /MD /W4 /permissive- /utf-8 /DLEONIDA_SWAT_ONLY /I "$Sdk\include" `
            "$src\main.cpp" "$src\scarlett.cpp" /link /OUT:leonida_fr_swat.asi | Write-Host
        if ($LASTEXITCODE -ne 0) { throw "La compilation de leonida_fr_swat a echoue" }
        # essais hors jeu du changement de tenue, sur une fausse image du jeu
        & cl.exe /nologo /std:c++20 /EHsc /O2 /MD /W4 /permissive- /utf-8 /I "$Sdk\include" `
            "$root\plugins-source\leonida_fr_swat\tests\own_body_test.cpp" "$src\scarlett.cpp" /Fe:own_body_test.exe | Write-Host
        if ($LASTEXITCODE -ne 0) { throw "La compilation des essais a echoue" }
        & .\own_body_test.exe | Write-Host
        if ($LASTEXITCODE -ne 0) { throw "Les essais de leonida_fr_swat ont echoue" }
    } finally { Pop-Location }
    Save-Result "$obj\leonida_fr_swat.asi" "leonida_fr_swat.asi"
}

foreach ($p in @("rs", "ui") | Where-Object { $Plugin -in $_, "tous" }) {
    $rust = Join-Path $outils "rust"
    if (Test-Path "$rust\cargo\bin\cargo.exe") {
        $env:CARGO_HOME = "$rust\cargo"; $env:RUSTUP_HOME = "$rust\rustup"; $env:PATH = "$rust\cargo\bin;$env:PATH"
    }
    if (-not (Get-Command cargo.exe -ErrorAction SilentlyContinue)) { throw "Rust introuvable (outils\rust ou PATH)" }
    $env:RUSTFLAGS = "-C target-feature=+crt-static --remap-path-prefix=$env:USERPROFILE=u"
    $env:CARGO_TARGET_DIR = Join-Path $root "build\cargo-$p"
    $ErrorActionPreference = "Continue" # cargo ecrit son avancement sur stderr
    & cargo.exe build --release --locked --manifest-path (Join-Path $root "plugins-source\leonida_$p\Cargo.toml")
    $code = $LASTEXITCODE
    $ErrorActionPreference = "Stop"
    if ($code -ne 0) { throw "La compilation de leonida_$p a echoue" }
    Save-Result (Join-Path $env:CARGO_TARGET_DIR "release\leonida_$p.dll") "leonida_$p.asi"
}
