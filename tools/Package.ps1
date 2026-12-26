# Source distribution and checksums. No signing material, caches or private QA state.
[CmdletBinding()]
param([switch]$Compat)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\Example.ps1" -Check
$project = Split-Path -Parent $PSScriptRoot
$out = "$project\dist"
$version = if ($Compat) { '26.0.0' } else { '26.0.1' }
$artifacts = @("TypstStudio-$version-arm64-v8a-release-unsigned.hap",
    "TypstStudio-$version-x86_64-debug-unsigned.hap")
foreach ($name in $artifacts) {
    if (!(Test-Path "$out\$name" -PathType Leaf)) { throw "Build $name before packaging." }
}
$files = @(
    '.gitattributes','.gitignore','README.md','build-profile.json5','code-linter.json5','hvigorfile.ts',
    'oh-package.json5','oh-package-lock.json5','hvigor/hvigor-config.json5',
    'entry/build-profile.json5','entry/hvigorfile.ts','entry/oh-package.json5','entry/oh-package-lock.json5',
    'engine/Cargo.toml','engine/Cargo.lock','engine/about.toml','engine/notices.hbs'
)
if ((Get-Content -Raw -LiteralPath "$project\build-profile.json5" | ConvertFrom-Json).app.signingConfigs) {
    throw 'Do not package a profile containing signing credentials.'
}
foreach ($dir in @('AppScope','entry/src','engine/src','tools','docs')) {
    foreach ($file in Get-ChildItem -File -LiteralPath "$project\$dir" -Recurse) {
        $rel = $file.FullName.Substring($project.Length+1).Replace('\','/')
        if ($file.LinkType -or $rel -match '(^|/)(\.local|\.hvigor|oh_modules|dist|build|target)/' -or
            ($rel -ne 'docs/MemoryStudy.zip' -and $rel -notmatch '\.(json5?|ts|ets|rs|cpp|txt|svg|typ|ps1|mjs|md|png|csv|pdf)$')) {
            throw "Review unexpected package input $rel"
        }
        $files += $rel
    }
}
$files = $files | Sort-Object -Unique
$archive = "$out\TypstStudio-source.zip"
$temp = "$out\TypstStudio-source-$PID.tmp"
$zip = [IO.Compression.ZipFile]::Open($temp, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($rel in $files) {
        $entry = $zip.CreateEntry("TypstStudio/$rel", [IO.Compression.CompressionLevel]::Optimal)
        $entry.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
        $source = [IO.File]::OpenRead("$project\$rel")
        try {
            $stream = $entry.Open()
            try { $source.CopyTo($stream) } finally { $stream.Dispose() }
        } finally { $source.Dispose() }
    }
} finally { $zip.Dispose() }
$zip = [IO.Compression.ZipFile]::OpenRead($temp)
try {
    if ($zip.Entries.Count -ne $files.Count) { throw 'Unexpected ZIP entry count' }
    foreach ($rel in $files) {
        $stream = $zip.GetEntry("TypstStudio/$rel").Open()
        try { $hash = (Get-FileHash -Algorithm SHA256 -InputStream $stream).Hash } finally { $stream.Dispose() }
        if ($hash -ne (Get-FileHash -Algorithm SHA256 -LiteralPath "$project\$rel").Hash) {
            throw "File integrity check failed for $rel"
        }
    }
} finally { $zip.Dispose() }
Move-Item -LiteralPath $temp -Destination $archive -Force
Write-Host "Verified $($files.Count) source files in $archive"
$checks = foreach ($name in ($artifacts + @('TypstStudio-source.zip'))) {
    $hash = (Get-FileHash -LiteralPath "$out\$name" -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $name"
}
$checks | Set-Content -LiteralPath "$out\SHA256SUMS.txt" -Encoding ascii
$checks
