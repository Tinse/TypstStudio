# Process-local setup shared by DevEco CLI builds and verification. Host-only
# verification can run without an SDK when the caller already has Node on PATH.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Version,
    [string]$Studio,
    [string]$Cli,
    [switch]$RequireSdk
)
$ErrorActionPreference = 'Stop'
if (!$Cli -and !$Studio -and $env:DEVECO_CLI_CLT_PATH) { $Cli = $env:DEVECO_CLI_CLT_PATH }
$cliRoot = if ($Cli) { $Cli } else { "$Studio\tools" }
if ($Cli) {
    $env:DEVECO_SDK_HOME = "$Cli\sdk"
    $env:DEVECO_CLI_CLT_PATH = $Cli
    $env:COMMAND_LINE_TOOL_PATH = $Cli
} elseif ($Studio) {
    $env:DEVECO_SDK_HOME = "$Studio\sdk"
    $env:DEVECO_CLI_STUDIO_PATH = $Studio
} elseif (!$RequireSdk) {
    return
} else {
    throw 'Set DEVECO_CLI_STUDIO_PATH, or pass -Cli with the Command Line Tools directory.'
}
if ($Studio -and (Test-Path -LiteralPath "$Studio\jbr\bin\java.exe")) { $env:JAVA_HOME = "$Studio\jbr" }
if ($Cli -and (Test-Path -LiteralPath "$Cli\jbr\bin\java.exe")) { $env:JAVA_HOME = "$Cli\jbr" }
$paths = @("$cliRoot\node","$cliRoot\ohpm\bin","$cliRoot\hvigor\bin")
if ($env:JAVA_HOME) { $paths += "$env:JAVA_HOME\bin" }
$env:Path = ($paths + $env:Path) -join ';'
$env:STUDIO_ENGINE_TARGET = & "$PSScriptRoot\EngineTarget.ps1" -Platform $version
if (!$RequireSdk) { return }
$info = (Get-Content -Raw -LiteralPath "$env:DEVECO_SDK_HOME\default\sdk-pkg.json" | ConvertFrom-Json).data
if ($info.platformVersion -ne $version -or $info.releaseType -ne 'Release') {
    throw "Expected HarmonyOS $version Release, found $($info.platformVersion) $($info.releaseType). For local 26.0.0 use -Compat."
}
return $cliRoot
