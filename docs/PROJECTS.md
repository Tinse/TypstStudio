# 在手机上打开 Typst 工程

将 [MemoryStudy.zip](MemoryStudy.zip) 放到设备的「文档」或「下载」目录。打开墨排，点左上角文稿库，再点「工程 ZIP」，通过系统选择器选中它。应用保留一份私有副本，后续修改不会写回原 ZIP。可以先查看[模拟器导出的两页 PDF](MemoryStudy.pdf)。

| 工程预览 | 附件与插入 | 子文稿报错示例 |
| --- | --- | --- |
| ![读取 CSV 计算内存增量](images/project.png) | ![三种附件](images/attachments.png) | ![另一份测试工程的子文稿诊断](images/child-error.png) |

## 试用示例

1. 「编辑」打开主文件 `main.typ`。改动「连续翻页的内存变化」这个标题，点「预览」看第一页的应用图标、文字和数值。
2. 点「目录」，选择「每十次翻页的读数」，会打开第二页。这一页由子文稿生成。主文件与子文稿分别引用同一份 CSV。
3. 「目录」里的「附件」列出相对路径和可插入的代码。点击「插入」会在主文件的光标处加入该条引用。图片默认适应正文宽度，子文稿使用 `#include`，其他资源可以把路径放到需要的函数中。
4. 选择「导出」→「导出完整工程 ZIP」，会将当前主文件和所有附件写到一个新压缩包中。只有主文件需要编辑时，也可以选「仅导出 main.typ」。要分享排版结果，选「导出 PDF」。

示例结构如下。两份源码位于 [example](example/)，图标取自本工程，数据来自[八页文稿的翻页记录](benchmarks/eight-cached.csv)。

```text
MemoryStudy.zip
├── main.typ
├── art/mark.svg
├── chapters/log.typ
└── data/pages.csv
```

在工程目录运行 `.\tools\Example.ps1` 可重建示例，运行 `.\tools\Example.ps1 -Check` 可逐文件校验。Typst 用法见官方 [CSV](https://typst.app/docs/reference/data-loading/csv/)、[表格](https://typst.app/docs/reference/model/table/)和[图片](https://typst.app/docs/reference/visualize/image/)文档。

本机也可用 DevEco CLI 将示例送入已启动的独立模拟器。目标参数为设备目录。在已存在同名文件的设备上请先更换示例文件名，避免覆盖。

```powershell
devecocli device file send "$pwd\docs\MemoryStudy.zip" /storage/media/100/local/files/Docs/Download/ --device TypstStudioQA
```

在此模拟器上，文件选择器的「最近」可能不显示 CLI 传入的文件。切换到「浏览」→「我的手机」→「Download」即可选取。

## 自己准备 ZIP

- 用 UTF-8 编写 `main.typ`，将其放在 ZIP 根目录。若压缩软件在外面套了一层唯一的文件夹，也可以导入。子文稿须以 `.typ` 结尾。文件名区分大小写，路径用正斜杠。
- 允许子文稿使用 `../` 指向工程内其他目录。路径由 Typst 解析，文稿只能读取本工程内的文件。ZIP 条目名称本身必须规范，不能含绝对路径、父目录、反斜杠、重复文件名或符号链接。
- 使用未加密的普通 ZIP，压缩方式选「存储」或 Deflate。压缩包最多 16 MiB，含目录最多 128 个条目。主文件最多 2 MiB，解压后附件合计最多 12 MiB，其中所有子文稿合计最多 2 MiB。不要放入操作系统生成的隐藏文件或无关文件。
- 可携带的扩展名包括 `typ`、`png`、`jpg`、`jpeg`、`gif`、`webp`、`svg`、`pdf`、`bib`、`yml`、`yaml`、`csl`、`csv`、`tsv`、`json`、`xml`、`toml`、`txt`。能否直接排版由 Typst 0.15.1 的具体函数和文件内容决定。
- 仅导入可信工程。文件体积限制不能约束所有程序的排版耗时或大图解码后的内存。请提前缩小超大图片。

## 保存与恢复

编辑器保留原始工程作为附件来源，自动保存只写主文件。导出 ZIP 时，会写入当前编辑的主文件，重新压缩所有附件并保留它们的内容。导出包使用根目录中的 `main.typ`，不会保留外层文件夹、空目录、原压缩方式、文件时间或 ZIP 注释。导出前请确认所有附件都可随稿分享。

当前版本只编辑主文件，子文稿和附件为只读。子文稿报错会显示来源位置，可以在原始工程里修正后重新导入。尚未接入包下载、外部目录同步或设备自定义字体。卸载应用、清除数据前，请先导出完整工程。
