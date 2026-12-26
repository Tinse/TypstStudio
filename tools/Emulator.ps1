# DevEco's emulator executable supports a private instance directory, unlike
# the global emulator list. This script never starts or wipes another device.
[CmdletBinding()]
param(
    [ValidateSet('Status','Create','Start','Run','Stop')][string]$Action='Status',
    [switch]$ShowWindow,
    [string]$Studio=$env:DEVECO_CLI_STUDIO_PATH,
    [string]$ImageRoot="$env:LOCALAPPDATA\Huawei\Sdk",
    [string]$OsVersion='HarmonyOS 7.0.0(26.0.0)',
    [ValidateRange(10000,16555)][int]$Port=14626
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$instances = "$project\.local\devices"
$tool = "$Studio\tools\emulator\Emulator.exe"
$env:Path = "$Studio\sdk\default\openharmony\toolchains;$env:Path"
$name = 'TypstStudioQA'
if (!(Test-Path -LiteralPath $tool)) { throw "Missing DevEco emulator in $Studio" }
if (!(Test-Path -LiteralPath $ImageRoot)) { throw 'Install the official x86_64 system image first.' }
if ($Action -eq 'Create') {
    New-Item -ItemType Directory -Path $instances -Force | Out-Null
    if (Test-Path -LiteralPath "$instances\$name") { throw 'QA emulator already exists.' }
    & $tool -create $name -deviceType phone -osVersion $OsVersion -instancePath $instances -imageRoot $ImageRoot -screen '1080 2160 420 6.0' -memory 3 -storage 4 -hotBoot false
    if (!(Test-Path -LiteralPath "$instances\$name\config.ini")) { throw 'Emulator creation failed.' }
}
if (!(Test-Path -LiteralPath "$instances\$name\config.ini")) {
    throw 'No local QA emulator. Run -Action Create with an installed phone system image first.'
}
$items = & $tool -list -details -instancePath $instances -imageRoot $ImageRoot 2>&1 | Out-String | ConvertFrom-Json
$instance = $items | Where-Object { $_.name -eq $name }
if (!$instance -or [IO.Path]::GetFullPath($instance.instancePath) -ne "$instances\$name") {
    throw 'Cannot identify the project emulator. Check the instance path.'
}
$running = "$($instance.isRunning)" -eq 'true'
if ($Action -eq 'Run') {
    if (!$running) {
        & $PSCommandPath -Action Start -Studio $Studio -ImageRoot $ImageRoot -Port $Port -ShowWindow:$ShowWindow
    } elseif ($ShowWindow) {
        Write-Host 'Reusing the running emulator. To switch display modes, stop it and start it again.'
    }
    $env:Path = "$Studio\tools\node;$env:Path"
    & devecocli device unlock --device $name
    if ($LASTEXITCODE) { throw 'Unable to unlock the project emulator.' }
    & devecocli device app start --bundle com.tinse.typststudio --ability EntryAbility --device $name
    if ($LASTEXITCODE) { throw 'Install the x86_64 debug HAP with tools/Smoke.ps1 -Install first.' }
    & devecocli ui wait 'text=编辑' 15000 --device $name
    if ($LASTEXITCODE) { throw 'The editor was not visible within 15 seconds.' }
    return
}
if ($Action -eq 'Stop') {
    if ($running) {
        & $tool -stop $name
        if ($LASTEXITCODE) { throw 'Emulator shutdown failed' }
        # The command can return before the running flag clears. A subsequent
        # Run must not try to reuse an instance that is still shutting down.
        $watch = [Diagnostics.Stopwatch]::StartNew()
        do {
            Start-Sleep -Milliseconds 750
            $current = & $PSCommandPath -Action Status -Studio $Studio -ImageRoot $ImageRoot
            if ("$($current.isRunning)" -eq 'false') { return }
        } while ($watch.Elapsed.TotalSeconds -lt 30)
        throw 'The private emulator is still shutting down. Check -Action Status.'
    }
} elseif ($Action -eq 'Start') {
    if ($running) { Write-Host "$name is already running"; return }
    if (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue) {
        throw "Local HDC port $Port is in use. Choose another port."
    }
    $params = @('-start',$name,'-instancePath',('"' + $instances + '"'),'-imageRoot',('"' + $ImageRoot + '"'),
        '-bootMode','coldboot','-hdcPort',"$Port")
    $window = 'Hidden'
    if ($ShowWindow) { $window = 'Normal' } else { $params += '-noWindow' }
    $process = Start-Process -FilePath $tool -ArgumentList $params -WindowStyle $window -PassThru `
        -RedirectStandardOutput "$project\.local\emulator.log" -RedirectStandardError "$project\.local\emulator.err"
    Write-Host "Started $name (PID $($process.Id)). Waiting for the system to boot on port $Port."
    $serial = "127.0.0.1:$Port"
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt 200) {
        & hdc tconn $serial | Out-Null
        $state = (& hdc -t $serial shell param get bootevent.boot.completed | Out-String).Trim()
        if ($state -eq 'true') {
            Write-Host "Ready: $serial"
            Write-Host "To unlock the QA emulator use devecocli device unlock --device $name"
            return
        }
        Start-Sleep -Seconds 5
    }
    throw "Boot timeout. Inspect $instances\$name\Log\Emulator.log"
} else {
    $instance | Select-Object name,deviceType,instancePath,isRunning,'os.osVersion','hw.cpu.arch'
}
