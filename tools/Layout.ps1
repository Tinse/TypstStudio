# Use a valid foreground document on an unlocked QA device. Read-only.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Device,
    [Parameter(Mandatory)][ValidateSet('Editor','Preview','Split','Library','Outline')][string]$Scene,
    [string]$Studio=$env:DEVECO_CLI_STUDIO_PATH
)
$ErrorActionPreference = 'Stop'
if ($Studio) {
    $env:DEVECO_CLI_STUDIO_PATH = $Studio
    $env:Path = "$Studio\tools\node;$env:Path"
}
# Keep document contents out of the logs. Only use IDs and visible pixel bounds.
$screens = @((& devecocli ui layout --device $Device --format json --mode full | Out-String) | ConvertFrom-Json -Depth 100)
if ($LASTEXITCODE -or $screens.Count -eq 0) { throw 'No DevEco UI layout.' }
$queue = [Collections.Generic.Queue[object]]::new()
foreach ($screen in $screens) { $queue.Enqueue($screen) }
$rects = @{}
while ($queue.Count) {
    $node = $queue.Dequeue()
    if ($node.id) { $rects[$node.id] = $node.bounds }
    if ($node.type -eq 'SheetPage') { $rects['SheetPage'] = $node.bounds }
    foreach ($child in $node.children) { $queue.Enqueue($child) }
}
$screen = $screens[0].bounds
function Test-StudioSequence([string[]]$Ids, [int]$Axis=0) {
    $end = $screen[$Axis]
    foreach ($id in $Ids) {
        $box = $rects[$id]
        if ($box.Count -ne 4 -or $box[0] -lt $screen[0] -or $box[1] -lt $screen[1] -or
            $box[2] -gt $screen[2] -or $box[3] -gt $screen[3] -or
            $box[2] -le $box[0] -or $box[3] -le $box[1]) {
            throw "Missing or invisible $id at [$box] in $Scene"
        }
        # Neighbouring controls can round a common fractional edge one pixel apart.
        if ($box[$Axis] -lt $end-1) { throw "Overlapping $id at [$box] in $Scene" }
        $end = $box[$Axis+2]
    }
}
if ($Scene -in @('Editor','Preview','Split')) {
    Test-StudioSequence @('文稿库','文稿名称','查找替换','导出')
    Test-StudioSequence @('视图切换','文稿目录')
}
if ($Scene -in @('Editor','Split')) {
    $source = if ($rects.ContainsKey('plainSource')) { 'plainSource' } else { 'source' }
    Test-StudioSequence @('视图切换',$source,'编辑工具栏','排版状态') 1
    Test-StudioSequence @('撤销','重做','快捷输入')
    Test-StudioSequence @('代码补全')
}
if ($Scene -in @('Preview','Split')) {
    Test-StudioSequence @('视图切换','预览工具栏','排版状态') 1
    Test-StudioSequence @('上一页','当前页','下一页','缩小','适宽','放大')
    Test-StudioSequence @('预览页面')
}
if ($Scene -eq 'Split') {
    Test-StudioSequence @($source,'预览页面')
    Test-StudioSequence @('编辑工具栏','预览工具栏')
}
if ($Scene -eq 'Library') {
    Test-StudioSequence @('切换归档','关闭文稿库')
    Test-StudioSequence @('新建空白文稿','新建课堂笔记','新建实验报告')
    Test-StudioSequence @('关闭文稿库','文稿搜索','新建空白文稿','本地文稿列表','导入工程') 1
    Test-StudioSequence @('导入工程','导入文稿')
}
if ($Scene -eq 'Outline') {
    Test-StudioSequence @('文稿面板','关闭目录')
    Test-StudioSequence @('文稿面板','搜索标题') 1
    Test-StudioSequence @('搜索标题','页码')
    Test-StudioSequence @('SheetPage')
    if ($screen[3] -gt $screen[2] -and $rects['SheetPage'][1] -lt 0.2 * $screen[3]) {
        throw 'The portrait outline lost its initial bottom-sheet detent.'
    }
}
Write-Host "Layout OK: $Scene on $($screen[2]) x $($screen[3])"
