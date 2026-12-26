# Validate a saved PageBench run without a device and report nearest-rank times.
[CmdletBinding()]
param([Parameter(Position=0)][string[]]$Path)
$ErrorActionPreference = 'Stop'
if (!$Path) {
    $dir = Join-Path (Split-Path -Parent $PSScriptRoot) 'docs\benchmarks'
    $Path = (Get-ChildItem -LiteralPath $dir -Filter '*.csv' -File).FullName
}
foreach ($csv in $Path) {
    $rows = @(Import-Csv -LiteralPath $csv)
    $turns = $rows.Count - 1
    if ($turns -lt 1 -or $rows[0].turn -ne '0' -or !$rows[0].pssKiB) {
        throw "Missing initial sample in $csv"
    }
    for ($i=1; $i -le $turns; $i++) {
        $row = $rows[$i]
        if ([int]$row.turn -ne $i -or [int]$row.page -lt 1 -or
            [Math]::Abs([int]$row.page - [int]$rows[$i-1].page) -ne 1) {
            throw "Unexpected page transition at $i in $csv"
        }
        if (($i % 10 -eq 0 -or $i -eq $turns) -and [int]$row.pssKiB -le 0) {
            throw "Missing PSS at $i in $csv"
        }
        if ($row.cacheHit -notin 'False','True' -or
            ($row.cacheHit -eq 'False' -and $row.engineMs -notmatch '^\d+$') -or
            ($row.cacheHit -eq 'True' -and $row.engineMs)) {
            throw "Missing or conflicting preview counters at $i in $csv"
        }
    }
    $memory = @($rows | Where-Object { $_.pssKiB } | ForEach-Object { [int]$_.pssKiB })
    $times = @($rows | Where-Object { $_.engineMs } | ForEach-Object { [int]$_.engineMs } | Sort-Object)
    $peak = ($memory | Measure-Object -Maximum).Maximum
    [PSCustomObject]@{
        Run = [IO.Path]::GetFileNameWithoutExtension($csv)
        Turns = $turns
        Hits = $turns - $times.Count
        Misses = $times.Count
        P50ms = if ($times.Count) { $times[[Math]::Ceiling($times.Count * 0.5)-1] }
        P95ms = if ($times.Count) { $times[[Math]::Ceiling($times.Count * 0.95)-1] }
        StartMiB = [Math]::Round($memory[0] / 1024,2)
        PeakMiB = [Math]::Round($peak / 1024,2)
        EndMiB = [Math]::Round($memory[-1] / 1024,2)
        DeltaMiB = [Math]::Round(($memory[-1] - $memory[0]) / 1024,2)
        After10MiB = if ($turns -gt 10) { [Math]::Round(($memory[-1] - [int]$rows[10].pssKiB) / 1024,2) }
    }
}
