# Windows part of the Bundle step (bundle.sh is the Linux and macOS one): runs
# the official bundle script from the Zed checkout and sets the outputs `path`
# (from the workspace root) and `name` of the bundle.
$ErrorActionPreference = 'Stop'

# In this same process: it changes PATH.
& "$PSScriptRoot/prepare-windows.ps1"

./script/bundle-windows.ps1 -Architecture $env:TARGET_ARCH
if ($LASTEXITCODE) { exit $LASTEXITCODE }

$name = "Zed-$($env:TARGET_ARCH).exe"
"path=zed/target/$name", "name=$name" | Out-File -FilePath $env:GITHUB_OUTPUT -Append -Encoding utf8
