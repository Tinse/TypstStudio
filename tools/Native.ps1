[CmdletBinding()]
param(
    [ValidateSet('arm64-v8a','x86_64','all','host')][string]$Abi='all',
    [ValidateSet('build','test','bench','check','lint')][string]$Action='build',
    [int]$Jobs = 4,
    [string]$Sdk = $env:DEVECO_SDK_HOME
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
if (Test-Path "$project\.local\cargo\bin\cargo.exe") {
    $env:CARGO_HOME="$project\.local\cargo"
    $env:RUSTUP_HOME="$project\.local\rustup"
    $env:Path="$env:CARGO_HOME\bin;$env:Path"
}
$env:CARGO_BUILD_JOBS = "$Jobs"
$manifest = "$project\engine\Cargo.toml"
if ($Action -eq 'lint') {
    & cargo fmt --manifest-path $manifest --check
    if ($LASTEXITCODE) { throw 'Run cargo fmt for the engine before distributing.' }
    & cargo clippy --manifest-path $manifest --release --locked --all-targets -- -D warnings
    if ($LASTEXITCODE) { throw 'Native lint checks failed' }
    return
}
if ($Action -eq 'test' -or $Action -eq 'bench') {
    $options = @('test','--manifest-path',$manifest,'--locked','--release')
    if ($Action -eq 'bench') { $options += @('--','--ignored','--nocapture','--test-threads=1') }
    & cargo @options
    if ($LASTEXITCODE) { throw "Engine $Action failed" }
    return
}
if ($Abi -eq 'host') {
    & cargo $Action --manifest-path $manifest --locked --release
    if ($LASTEXITCODE) { throw "Host $Action failed" }
    return
}
$native = "$Sdk\default\openharmony\native"
if (!(Test-Path "$native\llvm\bin\clang.exe")) { throw "Missing HarmonyOS NDK under $Sdk" }
$platform = (Get-Content -Raw -LiteralPath "$Sdk\default\sdk-pkg.json" | ConvertFrom-Json).data.platformVersion
$targetDir = & "$PSScriptRoot\EngineTarget.ps1" -Platform $platform
$targets = [ordered]@{'arm64-v8a'='aarch64'; 'x86_64'='x86_64'}
foreach ($name in $targets.Keys) {
    if ($Abi -ne 'all' -and $name -ne $Abi) { continue }
    $cpu = $targets[$name]
    $target = "$cpu-unknown-linux-ohos"
    $suffix = $target.Replace('-', '_')
    Set-Item "Env:CC_$suffix" "$native\llvm\bin\clang.exe"
    Set-Item "Env:AR_$suffix" "$native\llvm\bin\llvm-ar.exe"
    Set-Item "Env:CFLAGS_$suffix" "--target=$cpu-linux-ohos -D__MUSL__ -fPIC"
    & cargo $Action --manifest-path $manifest --target $target --target-dir $targetDir --release --locked
    if ($LASTEXITCODE) { throw "Native $Action failed for $target" }
}
