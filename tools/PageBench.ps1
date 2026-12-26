# Run with a valid document open in preview on a QA emulator.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Device,
    [ValidateRange(2,500)][int]$Turns=100,
    [ValidateRange(2,5000)][int]$Pages=2
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$hdc = (Get-Command hdc -ErrorAction SilentlyContinue).Source
if (!$hdc) { $hdc = "$env:DEVECO_SDK_HOME\default\openharmony\toolchains\hdc.exe" }
if (!(Test-Path -LiteralPath $hdc)) { throw 'Put the DevEco hdc utility on PATH or set DEVECO_SDK_HOME.' }
$logDir = "$project\.local\profiling"
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$run = Get-Date -Format 'yyyyMMdd-HHmmss'
$output = "$logDir\pages-$run.csv"
$dump = "/data/local/tmp/typst-layout-$run.json"
$processId = (& $hdc -t $Device shell pidof com.tinse.typststudio | Out-String).Trim()
if ($processId -notmatch '^\d+$') { throw 'Start the app and open a preview.' }

function Get-StudioPage {
    & $hdc -t $Device shell uitest dumpLayout -p $dump | Out-Null
    $raw = (& $hdc -t $Device shell cat $dump | Out-String)
    $root = $raw | ConvertFrom-Json -AsHashtable -Depth 100
    $queue = [Collections.Generic.Queue[object]]::new()
    $queue.Enqueue($root)
    $state = @{cacheHit=$false}
    while ($queue.Count) {
        $node = $queue.Dequeue()
        $attrs = $node.attributes
        if ($attrs.id -in @('上一页','下一页','文稿库')) { $state[$attrs.id] = $attrs }
        if ($attrs.type -eq 'Text' -and $attrs.text -match '^(\d+) / (\d+)$' -and [int]$Matches[2] -eq $Pages) {
            $state.page = [int]$Matches[1]
        }
        if ($attrs.type -eq 'Text' -and $attrs.text -match '^(\d+) ms$') { $state.ms = [int]$Matches[1] }
        if ($attrs.type -eq 'Text' -and $attrs.text -eq '< 1 ms') { $state.ms = 0 }
        if ($attrs.type -eq 'Text' -and $attrs.text -eq '已缓存') { $state.cacheHit = $true }
        foreach ($child in $node.children) { $queue.Enqueue($child) }
    }
    if (!$state['文稿库'] -or !$state.page) { throw "An open $Pages-page preview must be in the foreground." }
    return $state
}

function Get-StudioPss {
    $report = & $hdc -t $Device shell "hidumper --mem $processId"
    foreach ($line in $report) {
        if ($line -match '^\s+Total\s+(\d+)\s+') { return [int]$Matches[1] }
    }
    throw 'Unable to read the app PSS. The process may have restarted.'
}

try {
    $state = Get-StudioPage
    $memory = Get-StudioPss
    Write-Host "Before paging $memory KiB"
    [PSCustomObject]@{turn=0; page=$state.page; pssKiB=$memory; engineMs=$null; cacheHit=$null} |
        Export-Csv -LiteralPath $output -NoTypeInformation
    $direction = 1
    for ($n=1; $n -le $Turns; $n++) {
        if ($state.page -eq $Pages) { $direction = -1 }
        if ($state.page -eq 1) { $direction = 1 }
        $next = $state.page + $direction
        $button = if ($direction -lt 0) { $state['上一页'] } else { $state['下一页'] }
        if ($button.enabled -ne 'true' -or $button.bounds -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') {
            throw "Page control unavailable at turn $n"
        }
        $x = [int](([int]$Matches[1] + [int]$Matches[3]) / 2)
        $y = [int](([int]$Matches[2] + [int]$Matches[4]) / 2)
        & $hdc -t $Device shell uitest uiInput click $x $y | Out-Null
        for ($retry=0; $retry -lt 5; $retry++) {
            $state = Get-StudioPage
            if ($state.page -eq $next) { break }
        }
        if ($state.page -ne $next) { throw "Page did not update at turn $n" }
        $memory = $null
        if ($n % 10 -eq 0 -or $n -eq $Turns) {
            $memory = Get-StudioPss
            Write-Host "After $n turns $memory KiB"
        }
        [PSCustomObject]@{turn=$n; page=$state.page; pssKiB=$memory; engineMs=$state.ms; cacheHit=$state.cacheHit} |
            Export-Csv -LiteralPath $output -NoTypeInformation -Append
    }
    Write-Host "Recorded $output"
    & "$PSScriptRoot\PageStats.ps1" -Path $output | Format-List
} finally {
    & $hdc -t $Device shell rm -f $dump | Out-Null
}
