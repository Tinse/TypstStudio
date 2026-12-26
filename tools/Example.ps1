# Assemble the importable example from the exact files used in the tests.
[CmdletBinding()]
param([switch]$Check)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$example = "$root\docs\MemoryStudy.zip"
$files = [ordered]@{
    'main.typ' = 'docs/example/main.typ'
    'chapters/log.typ' = 'docs/example/log.typ'
    'art/mark.svg' = 'AppScope/resources/base/media/app_icon.svg'
    'data/pages.csv' = 'docs/benchmarks/eight-cached.csv'
}
if (!$Check) {
    New-Item -ItemType Directory -Force -Path "$root\.local" | Out-Null
    $stage = "$root\.local\MemoryStudy-$PID.tmp"
    $zip = [IO.Compression.ZipFile]::Open($stage, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($path in $files.Keys) {
            $item = $zip.CreateEntry($path)
            $item.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $stream = $item.Open()
            try {
                $bytes = [IO.File]::ReadAllBytes("$root\$($files[$path])")
                $stream.Write($bytes,0,$bytes.Length)
            } finally { $stream.Dispose() }
        }
    } finally {
        $zip.Dispose()
    }
    Move-Item -LiteralPath $stage -Destination $example -Force
}
$zip = [IO.Compression.ZipFile]::OpenRead($example)
try {
    if ($zip.Entries.Count -ne $files.Count) { throw 'Unexpected files in example ZIP.' }
    foreach ($path in $files.Keys) {
        $stream = $zip.GetEntry($path).Open()
        try { $actual = (Get-FileHash -InputStream $stream).Hash } finally { $stream.Dispose() }
        if ($actual -ne (Get-FileHash -LiteralPath "$root\$($files[$path])").Hash) {
            throw "Rebuild stale example ZIP with tools/Example.ps1. Mismatch in $path."
        }
    }
    Write-Host "Checked $($files.Count) files in $example"
} finally {
    $zip.Dispose()
}
