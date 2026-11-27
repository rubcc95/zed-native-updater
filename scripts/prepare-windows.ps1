# Adapts the GitHub runner to what script/bundle-windows.ps1 expects, since it
# is meant for Zed's own runners.
$ErrorActionPreference = 'Stop'

# 1. bundle-windows.ps1 hardcodes the VS 2022 Community path; the runner ships another edition.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vsPath = & $vswhere -latest -products * -property installationPath
if (-not $vsPath) { throw "Visual Studio with the C++ tools was not found" }
$bundleScript = "script/bundle-windows.ps1"
$original = 'C:\Program Files\Microsoft Visual Studio\2022\Community'
$content = Get-Content $bundleScript -Raw
if (-not $content.Contains($original)) { throw "bundle-windows.ps1 no longer contains the expected VS path; review this script" }
$content.Replace($original, $vsPath) | Set-Content $bundleScript -NoNewline
Write-Output "Visual Studio: $vsPath"

# 2. Inno Setup builds the installer used by the auto-updater on Windows.
$iscc = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
if (-not (Test-Path $iscc)) {
    choco install innosetup -y --no-progress
    if (-not (Test-Path $iscc)) { throw "Inno Setup could not be installed" }
}

# 3. makeAppx: the script adds a specific SDK version to PATH; if the runner
#    doesn't have it, add the newest one available.
$hostArch = if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'Arm64') { 'arm64' } else { 'x64' }
$makeAppx = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\$hostArch\makeappx.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
if (-not $makeAppx) { throw "makeappx.exe (Windows SDK) was not found" }
$makeAppx.DirectoryName | Out-File -FilePath $env:GITHUB_PATH -Append -Encoding utf8
Write-Output "makeappx: $($makeAppx.FullName)"
