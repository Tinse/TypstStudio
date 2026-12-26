# Keep the existing host/26.0.0 cache. Never link its OHOS archives into a
# 26.0.1 HAP, even if DevEco was upgraded in place with the same NDK path.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Platform)
$root = Join-Path (Split-Path -Parent $PSScriptRoot) 'engine\target'
if ($Platform -eq '26.0.0') { return $root }
return (Join-Path $root "sdk-$Platform")
