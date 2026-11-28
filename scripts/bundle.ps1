# Runs the official bundle script of the target OS from the Zed checkout and
# sets the outputs `path` (from the workspace root) and `name` of the bundle.
#
# The entry point is PowerShell, available on every runner, because Windows
# can't go through bash: Git's tools would shadow the Visual Studio ones in
# PATH. Linux and macOS continue in bundle.sh.
$ErrorActionPreference = 'Stop'

if ($env:TARGET_OS -ne 'windows') {
    bash "$PSScriptRoot/bundle.sh"
    exit $LASTEXITCODE
}

# In this same process: it changes PATH.
& "$PSScriptRoot/prepare-windows.ps1"

./script/bundle-windows.ps1 -Architecture $env:TARGET_ARCH
if ($LASTEXITCODE) { exit $LASTEXITCODE }

$name = "Zed-$($env:TARGET_ARCH).exe"
"path=zed/target/$name", "name=$name" | Out-File -FilePath $env:GITHUB_OUTPUT -Append -Encoding utf8
