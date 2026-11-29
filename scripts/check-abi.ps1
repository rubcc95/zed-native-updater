# Windows part of "Check against official build" (check-abi.sh is the Linux
# and macOS one). Installs the official build of the same version (official/,
# from "Download official build") in a temporary directory and compares each
# executable and DLL of ours (the files the installer was made from) with the
# official one of the same name: ours can't need any DLL the official one
# doesn't (apart from DLLs shipped with Zed), a newer Windows version or
# another machine type.
#
# Runs on the runner, from the workspace root.
$ErrorActionPreference = 'Stop'

$official = Get-ChildItem official -File | Select-Object -First 1
if (-not $official) { throw "no official build in official/" }
$oursDir = Join-Path $PWD "zed\inno\$env:TARGET_ARCH"
if (-not (Test-Path $oursDir)) { throw "$oursDir does not exist" }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$dumpbin = & $vswhere -latest -products * -find 'VC\Tools\MSVC\**\bin\Host*\*\dumpbin.exe' | Select-Object -First 1
if (-not $dumpbin) { throw "dumpbin.exe was not found" }

# The installer can't be extracted (innoextract doesn't support its Inno
# Setup version), so it is installed silently, for this user only.
$officialDir = Join-Path $env:RUNNER_TEMP 'zed-official'
$process = Start-Process -FilePath $official.FullName -Wait -PassThru -ArgumentList @(
    '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', '/CURRENTUSER', "/DIR=`"$officialDir`"")
if ($process.ExitCode -ne 0 -or -not (Test-Path $officialDir)) {
    Write-Output "::warning::the official installer failed ($($process.ExitCode)); the build could not be checked against it"
    exit 0
}

# Files by name; by folder and name when a name appears more than once.
function Get-PeFiles($root) {
    $files = Get-ChildItem $root -Recurse -File -Include *.exe, *.dll
    $counts = $files | Group-Object { $_.Name.ToLower() } -AsHashTable -AsString
    $map = @{}
    foreach ($file in $files) {
        $key = $file.Name.ToLower()
        if ($counts[$key].Count -gt 1) { $key = "$($file.Directory.Name.ToLower())\$key" }
        $map[$key] = $file.FullName
    }
    $map
}

function Get-Dependencies($file) {
    & $dumpbin /nologo /dependents $file | Select-String '^\s+(\S+\.dll)\s*$' |
        ForEach-Object { $_.Matches[0].Groups[1].Value.ToLower() } | Sort-Object -Unique
}

function Get-Headers($file) {
    $text = (& $dumpbin /nologo /headers $file) -join "`n"
    @{
        Machine = if ($text -match '(?m)^\s*(\S+) machine') { $Matches[1] } else { '?' }
        Os = if ($text -match '(?m)^\s*([\d.]+) operating system version') { [version]$Matches[1] } else { [version]'0.0' }
        Subsystem = if ($text -match '(?m)^\s*([\d.]+) subsystem version') { [version]$Matches[1] } else { [version]'0.0' }
    }
}

$ours = Get-PeFiles $oursDir
$theirs = Get-PeFiles $officialDir
$shipped = $ours.Keys | ForEach-Object { Split-Path $_ -Leaf }
$errors = 0
function Fail($message) {
    Write-Output "::error::$message"
    $script:errors++
}

foreach ($key in ($ours.Keys | Sort-Object)) {
    if (-not $theirs.ContainsKey($key)) {
        Write-Output "Not in the official build, skipped: $key"
        continue
    }
    $o = Get-Headers $ours[$key]
    $t = Get-Headers $theirs[$key]
    if ($o.Machine -ne $t.Machine) { Fail "${key}: machine $($o.Machine), official $($t.Machine)" }
    if ($o.Os -gt $t.Os) { Fail "${key}: needs Windows $($o.Os), official $($t.Os)" }
    if ($o.Subsystem -gt $t.Subsystem) { Fail "${key}: subsystem $($o.Subsystem), official $($t.Subsystem)" }
    $officialDeps = @(Get-Dependencies $theirs[$key])
    foreach ($dll in Get-Dependencies $ours[$key]) {
        if ($officialDeps -notcontains $dll -and $shipped -notcontains $dll) {
            Fail "${key}: needs $dll, the official build doesn't"
        }
    }
    Write-Output "${key}: Windows $($o.Os), $($o.Machine)"
}

if ($errors) {
    Write-Output "::error::the build needs more from the system than the official one ($errors problems above)"
    exit 1
}
Write-Output "OK: needs nothing from the system that the official build doesn't."
