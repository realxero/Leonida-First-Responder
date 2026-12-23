# Builds LeonidaFirstResponderLauncher.exe (one self-contained window, mod files + logo embedded).
# Needs only the .NET Framework compiler that ships with Windows.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$tmpRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$tmp = Join-Path $tmpRoot ("ld-installer-build-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Drawing

# mod files
$zipPath = Join-Path $tmp "payload.zip"
$zip = [IO.Compression.ZipFile]::Open($zipPath, "Create")
$src = Join-Path $root "scripts"
Get-ChildItem $src -Recurse -File | Where-Object { $_.Name -ne "lengths.txt" -and $_.FullName -notmatch '__pycache__' } | ForEach-Object {
    $rel = $_.FullName.Substring($src.Length + 1).Replace('\', '/')
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $rel, "Optimal") | Out-Null
}
$zip.Dispose()

# logo: banner as JPEG, 2000 px wide at most
$logoPath = Join-Path $tmp "logo.jpg"
$img = [Drawing.Image]::FromFile((Join-Path $PSScriptRoot "logo.png"))
$w = 2000; $h = [int]($img.Height * $w / $img.Width)
$bmp = New-Object Drawing.Bitmap $w, $h
$g = [Drawing.Graphics]::FromImage($bmp)
$g.InterpolationMode = "HighQualityBicubic"
$g.DrawImage($img, 0, 0, $w, $h)
$g.Dispose(); $img.Dispose()
$enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" }
$ep = New-Object Drawing.Imaging.EncoderParameters 1
$ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), 90L
$bmp.Save($logoPath, $enc, $ep); $bmp.Dispose()

$version = (Get-Content (Join-Path $root "mods.json") -Raw | ConvertFrom-Json).version
$cs = (Get-Content (Join-Path $PSScriptRoot "Installer.cs") -Raw -Encoding UTF8).Replace("@VERSION@", $version)
$csPath = Join-Path $tmp "Installer.cs"
[IO.File]::WriteAllText($csPath, $cs, (New-Object Text.UTF8Encoding($true)))
$csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$out = Join-Path $root "LeonidaFirstResponderLauncher.exe"
$refs = @("/r:System.Windows.Forms.dll", "/r:System.Drawing.dll", "/r:System.IO.Compression.dll", "/r:System.IO.Compression.FileSystem.dll", "/r:System.Web.Extensions.dll")
$viseZip = Join-Path $PSScriptRoot "vise-bundle.zip"
if (-not (Test-Path $viseZip)) { throw "installer\vise-bundle.zip is missing (the VISE Runner Bundle zip, see CONTRIBUTING.md)" }
$res = @("/resource:$viseZip,vise_bundle.zip", "/resource:$zipPath,payload.zip", "/resource:$logoPath,logo.jpg", "/resource:$(Join-Path $PSScriptRoot 'launcher-locales.json'),launcher_locales.json", "/resource:$(Join-Path $root 'plugins\leonida_native.asi'),leonida_native.asi", "/resource:$(Join-Path $root 'plugins\leonida_fr_swat.asi'),leonida_fr_swat.asi", "/resource:$(Join-Path $root 'plugins\leonida_rs.asi'),leonida_rs.asi", "/resource:$(Join-Path $root 'plugins\leonida_ui.asi'),leonida_ui.asi")

# pass 1: plain build, only used to draw the icon (same drawing code as the program)
$probe = Join-Path $tmp "probe.exe"
& $csc /nologo /target:winexe /optimize+ "/out:$probe" @res @refs $csPath (Join-Path $PSScriptRoot "LauncherLanguages.cs")
if ($LASTEXITCODE -ne 0) { throw "csc failed" }
$ico = Join-Path $tmp "icon.ico"
Start-Process $probe -ArgumentList "--make-icon", "`"$ico`"" -WindowStyle Hidden -Wait
if (-not (Test-Path $ico)) { throw "icon was not written" }

# pass 2: the real exe with the icon
& $csc /nologo /target:winexe /optimize+ "/win32icon:$ico" "/out:$out" @res @refs $csPath (Join-Path $PSScriptRoot "LauncherLanguages.cs")
if ($LASTEXITCODE -ne 0) { throw "csc failed" }
$checkedTemp = (Resolve-Path -LiteralPath $tmp).Path
if ($checkedTemp -eq $tmp -and $checkedTemp.StartsWith($tmpRoot, [StringComparison]::OrdinalIgnoreCase)) {
    Remove-Item -LiteralPath $checkedTemp -Recurse -Force
}
"Built $out ($([math]::Round((Get-Item $out).Length / 1KB)) KB, version $version)"
