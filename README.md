# 墨排 Typst

墨排是一款面向 HarmonyOS 手机、平板和二合一设备的原生 Typst 编辑器。ArkTS 与 ArkUI 负责界面和文件访问，Rust 版 Typst 0.15.1 在设备上完成编译、预览和 PDF 导出。编辑文稿时无需账号或联网。

[下载 v0.1.1](https://github.com/Tinse/TypstStudio/releases/tag/v0.1.1) · [从源码构建](#从纯源码包开始) · [查看示例文稿](entry/src/main/resources/rawfile/intro.typ)

![模拟器实测，左侧源码与右侧同步预览](docs/images/split.png)

[代码审查和优化记录](docs/REVIEW.md) · [沉浸光感与界面验收](docs/IMMERSIVE.md) · [分阶段计划和市场调研](docs/ROADMAP.md) · [实测数据与限制](docs/VALIDATION.md) · [开源组件和文档](docs/OPEN_SOURCE.md) · [实测 PDF](docs/UnitCircle.pdf) · [多文件示例 ZIP](docs/MemoryStudy.zip)

| 手机编辑 | 分页预览 | 标题目录 |
| --- | --- | --- |
| ![ArkUI 编辑区](docs/images/editor.png) | ![第一页](docs/images/preview.png) | ![目录面板](docs/images/outline.png) |

更多模拟器截图见[深色分栏](docs/images/dark.png)、[文稿库](docs/images/library.png)、[诊断列表](docs/images/diagnostics.png)、[工程附件](docs/images/attachments.png)和[系统打开方式](docs/images/open-with.png)。

## 下载与试用

[v0.1.1 发布页](https://github.com/Tinse/TypstStudio/releases/tag/v0.1.1)提供该标签的源码 ZIP、两个架构的 HAP 和 SHA-256 校验文件。需要[本次修复](docs/REVIEW.md)时，请从当前源码构建。**两个 HAP 均未签名**。x86_64 Debug 用于 DevEco 模拟器，ARM64 Release 需要自行配置开发者签名并重新打包后才能在真机试用。

已准备好 DevEco CLI 和 x86_64 手机模拟器时，将下载的调试包放入工程根目录的 `dist/` 文件夹，在 PowerShell 7 执行以下命令。将 `TypstStudioQA` 替换为设备列表中的模拟器名称或序列号。

```powershell
devecocli device list
.\tools\Smoke.ps1 -Compat -Device TypstStudioQA -Install
```

首次打开编辑器，点「预览」查看两页中文数学笔记，点「目录」跳转章节。可将 [MemoryStudy.zip](docs/MemoryStudy.zip) 传入模拟器，在左上角文稿库选择「工程 ZIP」导入多文件示例。

如果通过[模拟器验证](#模拟器验证)一节的脚本创建了专用模拟器并安装了应用，可以用下方命令重新打开编辑器。

```powershell
.\tools\Emulator.ps1 -Action Run -ShowWindow
```

试用结束后执行 `.\tools\Emulator.ps1 -Action Stop` 关闭专用模拟器，文稿会保留。省略 `-ShowWindow` 时可在后台做 CLI 检查。若专用模拟器已经在后台运行，先停止再带上 `-ShowWindow` 启动。

## 现在可以做什么

- 首次打开会创建一份两页的中文数学笔记。点「预览」浏览公式和表格，双击页面切换缩放，长按正文返回源码。预览支持翻页和 100% 至 300% 缩放。
- 通过左上角的文稿库新建空白稿、课堂笔记或实验报告，也能导入 UTF-8 的 `.typ` 或 `.txt`。导入会创建独立副本。可按名称搜索，将非当前文稿归档并随时恢复。
- 文稿库的「工程 ZIP」可导入带有图片、数据和子文稿的本地项目。进入后编辑 `main.typ`，点「目录」→「附件」查看或插入引用。选「导出完整工程 ZIP」即可带走修改后的主文件和附件。参见[工程示例和格式说明](docs/PROJECTS.md)。
- 在系统文件管理器中长按 `.typ` →「其他应用打开」→「墨排 Typst」。应用先显示文件名，点「导入副本」再读取文稿。如果系统未列出墨排，可随时用文稿库里的「导入 .typ」。
- 点「目录」检索章节。编辑时点标题会定位至源码，预览时会翻到对应页面。也可以输入页码直接跳转。「诊断」会显示编译器本次给出的错误和警告。为控制列表开销，最多列出 256 个标题和 32 条诊断。
- 点按文稿标题可重命名。暂停输入后自动保存到应用私有目录，重新打开时恢复上次文稿。若看到保存失败，点按状态文字重试。卸载应用或清除数据前，请将重要文稿导出。
- 选中文字后可用下方的快捷栏添加公式或强调标记。在代码位置输入 `#hea`，点「补全」后选择 `heading`。候选由 Typst IDE 生成，最多显示 12 项。
- 输入错误时点底部诊断可定位源码。分栏中出现错误会标注上一次成功的预览。导出 PDF 会检查当前内容，源文件即使有排版错误也可以导出。
- 支持沉浸光感的设备上，标题栏按钮、浮动工具栏、菜单和面板使用鸿蒙系统材质。配色随系统深浅色切换，预览保留文档设定的纸张和正文颜色。
- 窗口宽度达到 720 vp 时可以并排编辑和预览。目录和文稿库从右侧展开，留出左侧源码。窄窗口用顶部分段按钮切换编辑和预览，底部弹层可上拉展开。横向滑动快捷栏可访问更多 Typst 语法。

| 操作 | 快捷键 |
| --- | --- |
| 新建、导入、保存本地副本 | Ctrl+N、Ctrl+O、Ctrl+S |
| 查找替换、按需补全 | Ctrl+F、Ctrl+空格 |
| 撤销、重做 | Ctrl+Z、Ctrl+Y 或 Ctrl+Shift+Z |
| 导出 PDF | Ctrl+E |

## SDK 与工具链

主工程的编译和目标版本均为 **26.0.1 Release**，兼容级别设置为 6.1.1（API 24）。[华为 26.0.1 发布说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/overview-2601/)列出 26.0.1.130 版 SDK。当前本地实际安装并验证的是 **26.0.0.105 Release**。主工程未在 26.0.1 上编译，API 24 也尚未实机验证。

v0.1.1 的构建环境为 Windows、PowerShell 7、DevEco CLI 1.3.14-alpha、DevEco Studio 自带的 Node 24.14.1、Hvigor 6.26.8、ohpm 26.0.0.630 和 Rust 1.100.1。

### 用本机现有环境构建

在工程目录打开 PowerShell。脚本优先使用 DevEco CLI，自动为本次构建设置 Node、Java、SDK 和 NDK 路径，使用工程内已准备好的 Rust 工具链。编译需要较多内存，16 GB 主机建议先关闭本工程的模拟器，使用两个构建任务。

```powershell
.\tools\Build.ps1 -Compat -Abi x86_64 -Mode debug -Jobs 2
.\tools\Build.ps1 -Compat -Abi arm64-v8a -Mode release -Jobs 2
.\tools\Verify.ps1 -Compat -Bench
.\tools\Package.ps1 -Compat
```

构建会把源码同步到 `.local/pack-版本-架构/`，仅在该副本内套用指定的 SDK 和架构，产物放到 `dist/`。请始终编辑主工程。Rust 源码和依赖均未改动时，加 `-SkipNative` 可以跳过 Cargo。指定 `-Hvigor` 可直接调用 DevEco 提供的 ohpm 和 Hvigor。支持 `-Abi all` 生成包含两种架构的 HAP，验证脚本检查的是上面两个分架构包。

26.0.0 使用 `engine/target/` 下的目标缓存。升级到 26.0.1 时，原生依赖会在 `engine/target/sdk-26.0.1/` 中全量重建。工作目录中的 `.local/` 和 `engine/target/` 包含数 GB 的工具、模拟器与编译缓存，均已排除在版本管理与源码 ZIP 之外。

### 从纯源码包开始

1. 安装与目标版本配套的 DevEco Studio 或 Command Line Tools，包含 Native SDK、Node、JDK、ohpm、Hvigor 与 hdc。设置 `DEVECO_CLI_STUDIO_PATH` 指向 Studio 安装目录，或向脚本传入 `-Cli` 指定完整的命令行工具目录。按[华为 DevEco CLI 文档](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-deveco-cli-options/)配置 CLI。
2. Windows 主机需有 Visual Studio C++ Build Tools、Windows SDK 和 [Rustup](https://rustup.rs/)。如工程目录里没有专用 Rust，脚本会使用命令行可用的 Cargo。首次构建需要访问 crates.io、GitHub 和华为 OHPM。工程锁定了 [citationberg 上游修复](https://github.com/typst/citationberg/pull/44) 的完整提交号，请保留 `engine/Cargo.lock`。

```powershell
rustup toolchain install 1.100.1 --profile minimal --component rustfmt,clippy
$env:RUSTUP_TOOLCHAIN = '1.100.1'
rustup target add aarch64-unknown-linux-ohos x86_64-unknown-linux-ohos
```

3. 本地 SDK 为 26.0.0 时使用上节带 `-Compat` 的命令。安装 26.0.1 Release 和对应工具后，按以下命令构建。脚本会校验 SDK 版本和 Release 标记，版本不符时会停止并提示。

```powershell
.\tools\Build.ps1 -Abi x86_64 -Mode debug -Jobs 2
.\tools\Build.ps1 -Abi arm64-v8a -Mode release -Jobs 2
.\tools\Verify.ps1 -Bench
.\tools\Package.ps1
```

### 模拟器验证

[Emulator.ps1](tools/Emulator.ps1) 调用 DevEco 的模拟器程序，在 `.local/devices` 下管理独立的 x86_64 手机模拟器 `TypstStudioQA`。默认无窗口运行，通过 DevEco CLI 交互。首次使用时需先安装官方 x86_64 手机镜像，再执行一次 `.\tools\Emulator.ps1 -Action Create`，默认镜像为 HarmonyOS 7.0.0(26.0.0)。可用 `-ImageRoot` 和 `-OsVersion` 指定已安装的镜像。

```powershell
.\tools\Emulator.ps1 -Action Start
devecocli device list
devecocli device unlock --device TypstStudioQA
.\tools\Smoke.ps1 -Compat -Device TypstStudioQA -Install
.\tools\Emulator.ps1 -Action Stop
```

`Smoke.ps1` 覆盖安装调试包并检查编辑、预览、目录和文稿库。它会调用 [Layout.ps1](tools/Layout.ps1) 检查控件可见性和位置，截图保存在 `.local/smoke/`。保持一份能正常排版的文稿作为最近打开的文稿。省略 `-Install` 可仅测试已安装的应用。使用已有 x86_64 设备时可以跳过创建、启动和停止步骤，指定实际设备名或序列号。模拟器运行情况和翻页测试方法见[验证记录](docs/VALIDATION.md)。

`Verify.ps1` 校验示例工程、翻页数据、两个 HAP 的版本和光感声明，使用 DevEco 的 Node 24 检查模块依赖、操作码、编辑与撤销、读写失败、预览调度和配色，随后执行 Rust 格式检查、Clippy、原生功能测试以及 DevEco CLI 的 ArkTS 和 Code Linter 检查。加上 `-Bench` 后会单独运行编辑历史和 Rust 排版的主机计时用例。更新示例、图标或八页测试数据后，先运行 `.\tools\Example.ps1` 重建示例工程。

`Package.ps1` 在 `dist/` 下生成纯源码包、校验包内每个文件并写入 `SHA256SUMS.txt`。源码包包含构建脚本和依赖版本锁，不含开发机工具缓存、模拟器、调试数据和签名文件。

两个 HAP 都是**未签名**产物。当前包名暂用 `com.tinse.typststudio`。真机部署和发布需要匹配包名、开发者账号及设备的签名配置。工程没有附带私钥、证书、开发者凭据或发布配置。

## 工程结构

| 位置 | 内容 |
| --- | --- |
| [entry/src/main/ets](entry/src/main/ets) | 编辑器、预览、文稿存储、任务调度与撤销历史 |
| [entry/src/main/cpp](entry/src/main/cpp) | CMake、异步 Node-API 桥接和 ArkTS 类型声明 |
| [engine/src](engine/src) | Typst 环境、布局、渲染、PDF、补全、定位和原生测试 |
| [entry/src/main/resources/rawfile](entry/src/main/resources/rawfile) | 示例、模板和第三方许可 |
| [tools](tools) | 构建、测试、验包及性能采样脚本 |
| [docs](docs) | 调研、路线、验证记录、组件说明与实测截图 |

## 当前边界

版本 0.1.1 支持单文件和 ZIP 工程的主文件编辑。单份主文件导入与排版上限为 2 MiB UTF-8，系统选择器导入会去除开头的 UTF-8 BOM。普通文件可使用语法着色，长文稿自动使用原生 TextArea。ZIP 附件为只读副本。普通 `.typ` 不会获得同目录其他文件的访问权。暂不支持直接编辑外部目录、包下载或自定义字体。复杂的 Typst 程序和大尺寸图片仍可能占用较长时间或较高内存，当前版本不提供强制中止编译的独立进程。请仅打开来源可信的文稿。
