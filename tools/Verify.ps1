[CmdletBinding()]
param(
    [switch]$Compat,
    [switch]$Bench,
    [switch]$SkipHost,
    [switch]$SkipStatic,
    [int]$Jobs=2,
    [string]$Studio=$env:DEVECO_CLI_STUDIO_PATH,
    [string]$Cli=$env:COMMAND_LINE_TOOL_PATH
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$version = if ($Compat) { '26.0.0' } else { '26.0.1' }
if (!$Studio -and !$Cli) { $Cli=$env:DEVECO_CLI_CLT_PATH }
$toolRoot = if ($Cli) { $Cli } else { "$Studio\tools" }
$env:STUDIO_ENGINE_TARGET = & "$PSScriptRoot\EngineTarget.ps1" -Platform $version
$env:Path = "$toolRoot\node;$toolRoot\ohpm\bin;$toolRoot\hvigor\bin;$env:Path"
if ($Cli) {
    $env:DEVECO_SDK_HOME = "$Cli\sdk"
    $env:DEVECO_CLI_CLT_PATH = $Cli
} elseif ($Studio) {
    $env:DEVECO_CLI_STUDIO_PATH = $Studio
    $env:DEVECO_SDK_HOME = "$Studio\sdk"
    $env:JAVA_HOME = "$Studio\jbr"
}

function Test-StudioHap([string]$Abi, [string]$Mode, [int]$Machine) {
    $path = "$project\dist\TypstStudio-$version-$Abi-$Mode-unsigned.hap"
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try {
        foreach ($entry in @('module.json','ets/modules.abc','resources/rawfile/licenses/rust-dependencies.txt',
            'resources/rawfile/licenses/typst-assets-NOTICE.txt','resources/rawfile/licenses/autocompletecodeview-LICENSE.txt',
            'resources/rawfile/licenses/typst-LICENSE.txt','resources/rawfile/licenses/typst-NOTICE.txt',
            'resources/rawfile/arkdata/utd/utd.json5',"libs/$Abi/libc++_shared.so",
            'resources/rawfile/intro.typ','resources/rawfile/note.typ','resources/rawfile/report.typ')) {
            if (!$zip.GetEntry($entry) -or $zip.GetEntry($entry).Length -eq 0) { throw "Missing $entry in $path" }
        }
        $reader = [IO.StreamReader]::new($zip.GetEntry('module.json').Open())
        try { $info = $reader.ReadToEnd() | ConvertFrom-Json } finally { $reader.Dispose() }
        if ($info.app.bundleName -ne 'com.tinse.typststudio' -or $info.app.buildMode -ne $Mode -or
            !$info.app.compileSdkVersion.StartsWith("$version.") -or $info.app.apiReleaseType -ne 'Release' -or
            $info.app.debug -ne ($Mode -eq 'debug')) { throw "Unexpected platform or build mode in $path" }
        if ($info.module.requestPermissions) { throw "Unexpected permissions in $path" }
        $manifest = (Get-Content -Raw -LiteralPath "$project\AppScope\app.json5" | ConvertFrom-Json).app
        if ($info.app.versionName -ne $manifest.versionName -or $info.app.versionCode -ne $manifest.versionCode) {
            throw "Stale application version in $path"
        }
        $material = @($info.module.metadata | Where-Object { $_.name -ceq 'ohos.arkui.UIMaterial.state' })
        if ($material.Count -ne 1 -or $material[0].value -cne 'enable') {
            throw "Missing or invalid immersive material metadata in $path"
        }
        $reader = [IO.StreamReader]::new($zip.GetEntry('resources/rawfile/arkdata/utd/utd.json5').Open())
        try { $utd = ($reader.ReadToEnd() | ConvertFrom-Json).UniformDataTypeDeclarations[0] } finally { $reader.Dispose() }
        $open = $info.module.abilities[0].skills | Where-Object { 'ohos.want.action.viewData' -in $_.actions }
        if ($utd.TypeId -ne "$($info.app.bundleName).typst-source" -or
            ($utd.FilenameExtensions -join ',') -ne '.typ' -or $open.uris.Count -ne 1 -or
            $open.uris[0].scheme -ne 'file' -or $open.uris[0].type -ne $utd.TypeId -or
            $open.uris[0].linkFeature -cne 'FileOpen') { throw "Unexpected file registration in $path" }
        foreach ($raw in Get-ChildItem -LiteralPath "$project\entry\src\main\resources\rawfile" -File -Recurse) {
            $rel = $raw.FullName.Substring("$project\entry\src\main\".Length).Replace('\','/')
            $stream = $zip.GetEntry($rel).Open()
            try { $hash = (Get-FileHash -InputStream $stream).Hash } finally { $stream.Dispose() }
            if ($hash -ne (Get-FileHash -LiteralPath $raw.FullName).Hash) { throw "Stale raw file in ${path}: $rel" }
        }
        $libs = @($zip.Entries | Where-Object { $_.Name -eq 'libstudio.so' })
        if ($libs.Count -ne 1 -or $libs[0].FullName -ne "libs/$Abi/libstudio.so" -or
            $libs[0].CompressedLength -ge $libs[0].Length) { throw "Unexpected native library in $path" }
        $reader = [IO.BinaryReader]::new($libs[0].Open())
        try {
            $elf = $reader.ReadBytes(64)
            if ([BitConverter]::ToUInt32($elf,0) -ne 0x464c457f -or $elf[4] -ne 2 -or $elf[5] -ne 1 -or
                [BitConverter]::ToUInt16($elf,18) -ne $Machine) { throw "Wrong ELF header for $Abi" }
            # Check the library actually packed into the HAP, including linker page alignment.
            $offset = [BitConverter]::ToUInt64($elf,32)
            $size = [BitConverter]::ToUInt16($elf,54)
            $count = [BitConverter]::ToUInt16($elf,56)
            if ($offset -lt 64 -or $offset -gt 65536 -or $size -ne 56 -or $count -gt 256) {
                throw "Unexpected ELF program headers for $Abi"
            }
            $null = $reader.ReadBytes([int]$offset - 64)
            $loads = 0
            for ($i = 0; $i -lt $count; $i++) {
                $header = $reader.ReadBytes($size)
                if ([BitConverter]::ToUInt32($header,0) -ne 1) { continue }
                $loads++
                if ([BitConverter]::ToUInt64($header,48) -lt 16384) {
                    throw "Load segment $i does not meet the configured 16 KiB alignment for $Abi"
                }
            }
            if (!$loads) { throw "Missing ELF load segments for $Abi" }
        } finally { $reader.Dispose() }
        Write-Host "Checked $Abi $Mode on SDK $($info.app.compileSdkVersion), $((Get-Item $path).Length) bytes"
    } finally {
        $zip.Dispose()
    }
}

Push-Location $project
try {
    & "$PSScriptRoot\Example.ps1" -Check
    $profile = (Get-Content -Raw build-profile.json5 | ConvertFrom-Json).app.products[0]
    if ($profile.targetSdkVersion -ne '26.0.1' -or $profile.compileSdkVersion -ne '26.0.1') {
        throw 'The primary SDK configuration was changed.'
    }
    Test-StudioHap 'x86_64' 'debug' 62
    Test-StudioHap 'arm64-v8a' 'release' 183
    if (!$SkipHost) {
        & node --test tools/history.test.mjs tools/contrast.test.mjs
        if ($LASTEXITCODE) { throw 'History or color contrast tests failed' }
        & "$PSScriptRoot\Native.ps1" -Action lint -Abi host -Jobs $Jobs
        & "$PSScriptRoot\Native.ps1" -Action test -Abi host -Jobs $Jobs
        if ($Bench) { & "$PSScriptRoot\Native.ps1" -Action bench -Abi host -Jobs $Jobs }
    }
    if (!$SkipStatic) {
        $stage = "$project\.local\pack-$version-x86_64"
        foreach ($src in Get-ChildItem -LiteralPath "$project\entry\src\main\ets" -Filter '*.ets' -Recurse -File) {
            $relative = $src.FullName.Substring($project.Length + 1)
            if ((Get-FileHash -LiteralPath $src.FullName).Hash -ne (Get-FileHash -LiteralPath "$stage\$relative").Hash) {
                throw "Build the x86_64 debug HAP again before checking $relative"
            }
        }
        Set-Location -LiteralPath $stage
        & devecocli check arkts --project "$stage"
        if ($LASTEXITCODE) { throw 'ArkTS check failed' }
        # Some CLI builds exit with 0 even when the report contains errors.
        $report = "$project\.local\lint-$version-$PID.json"
        & devecocli check lint entry/src/main/ets --format json --output-path $report
        if ($LASTEXITCODE) { throw 'Code Linter failed' }
        $lint = Get-Content -Raw -LiteralPath $report | ConvertFrom-Json
        if ($null -eq $lint.summary.errors -or $lint.summary.errors -gt 0) {
            $lint.issues | Format-List file,line,column,severity,rule,message
            throw "Code Linter checks did not pass. See $report"
        }
    }
} finally {
    Pop-Location
}
