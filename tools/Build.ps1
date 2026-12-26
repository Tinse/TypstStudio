[CmdletBinding()]
param(
    [ValidateSet('arm64-v8a','x86_64','all')][string]$Abi = 'all',
    [ValidateSet('debug','release')][string]$Mode = 'release',
    [switch]$Compat,
    [switch]$SkipNative,
    [switch]$Hvigor,
    [int]$Jobs = 3,
    [string]$Studio = $env:DEVECO_CLI_STUDIO_PATH,
    [string]$Cli = $env:COMMAND_LINE_TOOL_PATH
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
if (!$Cli -and !$Studio -and $env:DEVECO_CLI_CLT_PATH) { $Cli = $env:DEVECO_CLI_CLT_PATH }
$cliRoot = if ($Cli) { $Cli } else { "$Studio\tools" }
if ($Cli) {
    $env:DEVECO_SDK_HOME = "$Cli\sdk"
    $env:DEVECO_CLI_CLT_PATH = $Cli
    $env:COMMAND_LINE_TOOL_PATH = $Cli
} elseif ($Studio) {
    $env:DEVECO_SDK_HOME = "$Studio\sdk"
    $env:DEVECO_CLI_STUDIO_PATH = $Studio
} else {
    throw 'Set DEVECO_CLI_STUDIO_PATH, or pass -Cli with the Command Line Tools directory.'
}
if (Test-Path "$Studio\jbr\bin\java.exe") { $env:JAVA_HOME = "$Studio\jbr" }
if (Test-Path "$Cli\jbr\bin\java.exe") { $env:JAVA_HOME = "$Cli\jbr" }
$env:Path = "$cliRoot\node;$cliRoot\ohpm\bin;$cliRoot\hvigor\bin;$env:JAVA_HOME\bin;$env:Path"
$info = (Get-Content -Raw "$env:DEVECO_SDK_HOME\default\sdk-pkg.json" | ConvertFrom-Json).data
$version = if ($Compat) { '26.0.0' } else { '26.0.1' }
$env:STUDIO_ENGINE_TARGET = & "$PSScriptRoot\EngineTarget.ps1" -Platform $version
if ($info.platformVersion -ne $version -or $info.releaseType -ne 'Release') {
    throw "Expected HarmonyOS $version Release, found $($info.platformVersion) $($info.releaseType). For local 26.0.0 use -Compat."
}
if (!$SkipNative) { & "$PSScriptRoot\Native.ps1" -Abi $Abi -Jobs $Jobs }
$targets = @{ 'arm64-v8a'='aarch64'; 'x86_64'='x86_64' }
foreach ($arch in $targets.Keys) {
    if ($Abi -eq 'all' -or $Abi -eq $arch) {
        $lib = "$env:STUDIO_ENGINE_TARGET\$($targets[$arch])-unknown-linux-ohos\release\libtypst_studio.a"
        if (!(Test-Path -LiteralPath $lib)) { throw "Missing $lib. Run the build without -SkipNative." }
    }
}

# Keep IDE configuration, signing and dependencies in the original tree untouched.
$stage = "$project\.local\pack-$version-$Abi"
New-Item -ItemType Directory -Force -Path $stage | Out-Null
$files = @('build-profile.json5','oh-package.json5','oh-package-lock.json5','hvigorfile.ts','code-linter.json5',
    'hvigor\hvigor-config.json5','entry\build-profile.json5','entry\oh-package.json5',
    'entry\oh-package-lock.json5','entry\hvigorfile.ts')
foreach ($base in @('AppScope','entry\src')) {
    $files += Get-ChildItem "$project\$base" -Recurse -File | ForEach-Object { $_.FullName.Substring($project.Length+1) }
}
# Only prune files previously copied by this script, under the staged source directories.
$manifest = "$stage\.source-files"
if (Test-Path -LiteralPath $manifest) {
    foreach ($old in Get-Content -LiteralPath $manifest) {
        if ($old -in $files -or $old -notmatch '^(AppScope|entry\\src)\\' -or $old.Contains('..')) { continue }
        $stale = [IO.Path]::GetFullPath("$stage\$old")
        if (!$stale.StartsWith("$stage\", [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid stage path' }
        if (Test-Path -LiteralPath $stale -PathType Leaf) { Remove-Item -LiteralPath $stale }
    }
}
foreach ($file in $files) {
    $src = "$project\$file"
    if (!(Test-Path -LiteralPath $src)) { continue }
    $dest = "$stage\$file"
    New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
    if ($file -in @('build-profile.json5','oh-package.json5','hvigor\hvigor-config.json5','entry\build-profile.json5')) {
        $body = [IO.File]::ReadAllText($src).Replace('26.0.1',$version)
        if ($Abi -ne 'all') { $body = $body.Replace('["arm64-v8a", "x86_64"]',('["' + $Abi + '"]')) }
        [IO.File]::WriteAllText($dest, $body, [Text.UTF8Encoding]::new($false))
    } else {
        Copy-Item -LiteralPath $src -Destination $dest -Force
    }
}
[IO.File]::WriteAllLines($manifest, [string[]]$files, [Text.UTF8Encoding]::new($false))
Push-Location $stage
try {
    if (!$Hvigor -and (Get-Command devecocli -ErrorAction SilentlyContinue)) {
        & devecocli build --product default --modules entry@default --build-mode $Mode
        if ($LASTEXITCODE) { throw 'DevEco CLI build failed' }
    } else {
        & "$cliRoot\ohpm\bin\ohpm.bat" install --all
        if ($LASTEXITCODE) { throw 'ohpm install failed' }
        & "$cliRoot\hvigor\bin\hvigorw.bat" assembleHap --mode module -p module=entry@default -p product=default -p "buildMode=$Mode" --no-daemon
        if ($LASTEXITCODE) { throw 'Hvigor assembleHap failed' }
    }
    $artifact = "$project\dist\TypstStudio-$version-$Abi-$Mode-unsigned.hap"
    New-Item -ItemType Directory -Force -Path "$project\dist" | Out-Null
    Copy-Item -LiteralPath "entry\build\default\outputs\default\entry-default-unsigned.hap" -Destination $artifact -Force
    Get-FileHash -Algorithm SHA256 -LiteralPath $artifact | Format-List Path,Hash
} finally {
    Pop-Location
}
