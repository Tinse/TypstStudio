[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Device,
    [switch]$Compat,
    [switch]$Install,
    [string]$Studio=$env:DEVECO_CLI_STUDIO_PATH
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$version = if ($Compat) { '26.0.0' } else { '26.0.1' }
if ($Studio) {
    $env:DEVECO_CLI_STUDIO_PATH=$Studio
    $env:Path="$Studio\tools\node;$env:Path"
}
$hap = "$project\dist\TypstStudio-$version-x86_64-debug-unsigned.hap"
$shots = "$project\.local\smoke\$(Get-Date -Format 'yyyyMMdd-HHmmss')-$PID"
New-Item -Path $shots -ItemType Directory -Force | Out-Null
function Invoke-StudioDevice {
    param([string[]]$Command)
    & devecocli @Command --device $Device
    if ($LASTEXITCODE) { throw "Device check failed at $($Command -join ' ')" }
}
# Run only on a booted, unlocked QA emulator. No reset or uninstall.
if ($Install) {
    Invoke-StudioDevice -Command @('device','app','install','--replace',$hap)
}
Invoke-StudioDevice -Command @('device','app','start','--bundle','com.tinse.typststudio','--ability','EntryAbility')
Invoke-StudioDevice -Command @('ui','wait','text=编辑','15000')
Invoke-StudioDevice -Command @('ui','click','--selector','text=编辑')
Invoke-StudioDevice -Command @('ui','wait','text=补全','5000')
& "$PSScriptRoot\Layout.ps1" -Device $Device -Scene Editor -Studio $Studio
Invoke-StudioDevice -Command @('ui','screenshot','--path',"$shots\editor.png")
Invoke-StudioDevice -Command @('ui','click','--selector','text=预览')
Invoke-StudioDevice -Command @('ui','wait','id=下一页','8000')
Invoke-StudioDevice -Command @('ui','wait','id=预览页面','10000')
& "$PSScriptRoot\Layout.ps1" -Device $Device -Scene Preview -Studio $Studio
Invoke-StudioDevice -Command @('ui','screenshot','--path',"$shots\preview.png")
Invoke-StudioDevice -Command @('ui','click','--id','文稿目录')
Invoke-StudioDevice -Command @('ui','wait','text=文稿目录','10000')
Invoke-StudioDevice -Command @('ui','wait','id=页码','5000')
& "$PSScriptRoot\Layout.ps1" -Device $Device -Scene Outline -Studio $Studio
Invoke-StudioDevice -Command @('ui','screenshot','--path',"$shots\outline.png")
Invoke-StudioDevice -Command @('ui','click','--id','关闭目录')
Invoke-StudioDevice -Command @('ui','wait','text=文稿目录','5000','--disappear')
Invoke-StudioDevice -Command @('ui','click','--selector','text=编辑')
Invoke-StudioDevice -Command @('ui','click','--id','文稿库')
Invoke-StudioDevice -Command @('ui','wait','text=本地文稿','5000')
& "$PSScriptRoot\Layout.ps1" -Device $Device -Scene Library -Studio $Studio
Invoke-StudioDevice -Command @('ui','screenshot','--path',"$shots\library.png")
Invoke-StudioDevice -Command @('ui','press_key','Back')
Invoke-StudioDevice -Command @('ui','wait','text=本地文稿','5000','--disappear')
Write-Host "Smoke check completed. Screenshots are in $shots"
