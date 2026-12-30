# 墨排代码审查与优化记录

本次对照版本为 [v0.1.1](https://github.com/Tinse/TypstStudio/tree/v0.1.1)（`4bf9382`），审查日期为 2026 年 12 月 26 日。范围覆盖应用源码、N-API 桥、Rust 编译引擎、锁文件、构建与验证脚本。已发布的 v0.1.1 安装包不包含本次修复。

## 优先处理的风险

| 范围 | 发现 | 修改和复核 |
| --- | --- | --- |
| XML 间接依赖 | `typst-library → hayagriva → citationberg 0.7.0` 引入的 `quick-xml 0.38.4` 命中 [RUSTSEC-2026-0194](https://rustsec.org/advisories/RUSTSEC-2026-0194.html) 和 [RUSTSEC-2026-0195](https://rustsec.org/advisories/RUSTSEC-2026-0195.html)。涉及异常 CPU 或内存占用。锁文件命中并不能证明应用中每条路径都可触发 | 使用 [citationberg 上游修复](https://github.com/typst/citationberg/pull/44)，将依赖升级至 0.41.0。复测实际引用、CSL 样式、预览和 PDF 导出 |
| 外部文件 | FileOpen 的旧检查只校验前缀和最终文件名。工程复制只在复制前后比较大小 | 校验解码后的每个路径段、协议和来源。保留用户确认与原 URI 授权。普通文稿上限 2 MiB，ZIP 上限 16 MiB。以 256 KiB 为上限分块复制，处理部分读写，拒绝提前结束或额外数据。导入失败清理私有副本 |
| ZIP 元数据 | 先建立整个索引，后检查条目数。原有重叠检查仅覆盖压缩数据 | 使用项目已锁定的 `zip 9.10.0` 的 `ZipIterable` 先取条目数，超过 128 直接拒绝。调用 `validate_header_consistency` 核对本地头、目录、重复和重叠。保留虚拟文件系统、解压字节限制、扩展名白名单和符号链接拒绝规则 |
| 文稿完整性 | 时间戳重用可能覆盖同名私有副本。自动保存与手动保存可能排队重写同一份内容 | 分配 ID 时检查活跃、已归档文稿和配套 ZIP。相邻同一快照共享写入，A → B → A 仍按顺序执行。临时文件同步后再替换，失败不影响旧稿和后续重试 |

文件处理参考 [Core File Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-file-fs/)、[FileUri](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/js-apis-file-fileuri/) 和 [OWASP 文件接收建议](https://cheatsheetseries.owasp.org/cheatsheets/File_Upload_Cheat_Sheet.html)。应用没有增加网络、共享存储或后台权限。仅导入来源可信的外部文件。原子替换用于应用私有文稿。系统保存选择器返回的目标 URI 由文件提供方管理，写入中断时可能留下部分导出内容，应用会报告失败。

## 模块边界

原有 12 个 ArkTS 文件未发现静态相对导入环。Rust 的 `editor`、`ide`、`navigation`、`world` 和 `project` 构成一组相互可达的源码模块。例如 `editor → ide → editor`、`editor → navigation → editor` 和 `editor → world → project → editor`。这些属于同一 crate 内的双向引用，未发现它们引发运行时递归或 Cargo 构建环。

- [report.rs](../engine/src/report.rs) 只定义序列化结构。IDE 和目录模块依赖编辑器，编辑器不再反向导入它们的类型。文稿大小上限由 crate 统一定义。跨语言操作码在 [结构测试](../tools/architecture.test.mjs) 里逐项核对。
- [Draft.ets](../entry/src/main/ets/model/Draft.ets) 管私有键与名称，[FileAccess.ets](../entry/src/main/ets/model/FileAccess.ets) 管文件边界，[Documents.ets](../entry/src/main/ets/model/Documents.ets) 管文稿生命周期。启动入口无需经过文稿库引入原生排版模块。
- [EditorSession.ets](../entry/src/main/ets/model/EditorSession.ets) 管选区、插入、查找、替换和撤销。[EditorToolbar.ets](../entry/src/main/ets/components/EditorToolbar.ets) 单独承载快捷操作，[PreviewQueue.ets](../entry/src/main/ets/model/PreviewQueue.ets) 管防抖、串行排版和取消。首页负责连接视图、窗口生命周期和文稿操作。
- [DevEco.ps1](../tools/DevEco.ps1) 统一构建和验证时的 SDK、Node、Java、原生库目录选择。主工程继续使用 26.0.1，兼容构建只在暂存目录里使用 26.0.0。

调整后，首页从 1,013 行减至 919 行。17 个 ArkTS 文件的静态相对导入与 Rust 顶层业务模块的直接引用均未发现环。这两项已加入回归测试，范围不包括宏展开和运行时动态加载。对 ARM64 的 `cargo metadata --locked` 解析结果另做拓扑排序，303 个节点可全部排序。

首页仍负责多项异步操作。下一步若加入多标签页，应先把切换文稿、保存状态和草稿恢复放在同一个控制器中，再让每个标签页独立管理编辑状态。当前保留一处负责切换与保存的入口，避免多个控制器同时更改活动文稿。

## 重复工作与资源占用

| 位置 | 变更 |
| --- | --- |
| [排版引擎](../engine/src/editor.rs) | 先布局，再按需渲染。跟随光标从两次进入处理流程改为一次布局、一次选页、一次渲染。旧版第二次通常命中缓存，并非每次都重新编译。相同内容的错误诊断可复用于目录与导出检查，切换文稿资源、修改源码、日期窗口或时区变化会使旧结果失效 |
| [虚拟文件系统](../engine/src/world.rs) | 用 Typst 自带的 `Bytes::from_string` 持有只读 `Source` 快照。测试直接核对底层 UTF-8 地址及改稿前后两个版本的内容 |
| [历史记录](../entry/src/main/ets/model/History.ets) | 保留原有 80 步及 4,194,304 个 UTF-16 码元的共享上限。连续输入时不再遍历所有历史项或分配空重做栈。撤销后首次改稿时才结算失效的重做记录 |
| 预览和交互 | 延迟到期后只处理最新预览，隐藏或离开页面时使旧请求失效。缩放比例只保留一份状态。工具栏使用 ArkUI [按引用传参的全局构建函数](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-arkui-1078/) |
| 原生接口 | 合并两处 UTF-8 复制校验，移除未被 ArkTS 消费的 `reused` 序列化字段和无引用的 `libhilog_ndk.z.so` 链接。Rust 保留测试专用的缓存命中标记。未知操作码不会切换工程 |
| 文稿和导出 | 两个选择器共用过滤与单选逻辑，普通文件和工程统一返回已打开的文稿。相同的 PDF 和 ZIP 处理流程合并，保留各自的错误提示。文件访问失败不再将原始路径或 SDK 异常写入文稿操作日志 |

## 依赖与剩余风险

用 [cargo-audit 0.23.0](https://github.com/rustsec/rustsec/releases/tag/cargo-audit%2Fv0.23.0) 比较更新前后的 316 项锁文件记录，使用同一份 [RustSec 数据库快照](https://github.com/RustSec/advisory-db/tree/bc59f0e1a3b483937cc168f612e1fee83e0216ec)。已知漏洞告警由 2 条降至 0 条。新的上游依赖固定到 [06a591e](https://github.com/typst/citationberg/commit/06a591e2f237d25e1dfdedac3f3d1494c496c52d)，它只改变一行版本要求。等 `hayagriva` 能选中包含此修复的 crates.io 发行版，再移除补丁、定向更新锁文件、重新审计和生成[第三方声明](OPEN_SOURCE.md)。

6 个停止维护的间接依赖仍在构建链上。此分类与已知漏洞分开统计。以下列出一条主要引入路径，后续随 Typst 和上游组件迁移后再复查。

| 引入路径 | 停止维护的组件 |
| --- | --- |
| typst-layout | [rustybuzz 0.20.1](https://rustsec.org/advisories/RUSTSEC-2026-0206.html)、[ttf-parser 0.25.1](https://rustsec.org/advisories/RUSTSEC-2026-0192.html) |
| typst-library → hayagriva | [paste 1.0.15](https://rustsec.org/advisories/RUSTSEC-2024-0436.html) |
| typst-library → serde_yaml | [unsafe-libyaml 0.2.11](https://rustsec.org/advisories/RUSTSEC-2024-0449.html) |
| typst-library → syntect | [bincode 1.3.3](https://rustsec.org/advisories/RUSTSEC-2025-0141.html)、[yaml-rust 0.4.5](https://rustsec.org/advisories/RUSTSEC-2024-0320.html) |

11 个直接 Rust 依赖均在业务源码中被使用。ARM64 的 `cargo tree -e normal,build` 发现 6 组多版本依赖，包括 `base64`、`fearless_simd`、`hayro-ccitt`、`miniz_oxide`、`quick-xml` 和 `syn`。例如 `citationberg` 需要 0.41 系列，`plist` 需要 0.42 系列。保留各自上游的版本约束，不做强制替换。Cargo 元数据还含有两个版本的 `vello_common`，该目标的实际构建树只包含 0.0.8。

OHPM 锁定的 `@hxa-atpc/autocompletecodeview@1.0.0` 下载包 SHA-512 与锁文件一致。该 HAR 的清单未声明其他依赖。核对过公开源码与打包权限，尚未从源码复现其字节码。依赖审计无法覆盖所有未知问题。应用仍应只接收可信文稿，复杂 Typst 代码和图片解码可能耗尽时间或内存，取消预览不会中断已进入 Rust 的编译。将排版隔离到可受限和重启的独立进程仍是后续工作。

## 复核方法

在安装好依赖的工程目录下，用 PowerShell 7 执行以下命令。完整构建环境见 [README](../README.md)。`cargo audit` 需单独安装 [cargo-audit](https://rustsec.org/)。

```powershell
cargo audit --file engine/Cargo.lock
cargo tree --locked --manifest-path engine/Cargo.toml --target aarch64-unknown-linux-ohos -e normal,build -d
.\tools\Build.ps1 -Compat -Abi x86_64 -Mode debug -Jobs 2
.\tools\Build.ps1 -Compat -Abi arm64-v8a -Mode release -Jobs 2
.\tools\Verify.ps1 -Compat -Bench
```

### 自动化与模拟器验证

- 24 项 Rust 功能测试和 30 项 Node 测试通过。另行运行 1 项 Rust 计时用例。Rust 格式、Clippy、DevEco CLI 对 17 个 ArkTS 文件的检查均通过。Code Linter 未报告问题。此版本 CLI 在无问题时同时显示检查文件数为 0，因此另在暂存工程中复现旧的 `await-thenable` 报错，恢复源码后再次检查。覆盖数量以 ArkTS 检查为准。
- Node 直接加载工程中的 ArkTS 模型，平台文件接口和 LRU 容器使用可控的替身。文件测试验证 UTF-8 多字节字符恰好跨过 256 KiB 边界后能逐字节导出。故障测试覆盖部分读写、同步失败、重命名失败、过期预览和渲染回调异常。[缓存用例](../tools/cache.test.mjs)覆盖时区、日期边界、文稿版本、预览宽度、16 MiB 像素预算及位图释放时机。
- 在 1080 × 2160 的 x86_64 模拟器上覆盖安装，原有 `UnitCircle.typ` 恢复为 1,187 个字符、2 页。使用 DevEco CLI 验证编辑、预览、目录和文稿库布局。通过系统文件选择器导入 [MemoryStudy.zip](MemoryStudy.zip)，核对新副本的修改时间、916 个字符与 2 页排版。
- 以该示例生成 529,403 字节的无压缩 ZIP，在 `data/boundary.txt` 中存放 524,288 个 ASCII 字符 `x` 和末尾的 `END!`。在主文件开头加入 `#assert(read("data/boundary.txt") == "x" * 524288 + "END!")`，跨越两个 256 KiB 边界后仍通过全文校验。点击插入一级标题、撤销、重做、再次撤销，字数按 976 → 978 → 976 → 978 → 976 变化，页数在 2 和 3 间切换，均显示已保存。
- 关闭应用、移除该临时 ZIP 的外部原件后启动，恢复 976 个字符、2 页、4 个附件和 0 条诊断。附件列表含 `data/boundary.txt`。第 1 页翻到第 2 页，放大到 150%，恢复适宽并返回第 1 页。
- 通过系统保存选择器将测试工程导出至 Download，传回主机并比对 SHA-256。导出 ZIP 为 3,276 字节，重新压缩改变了包的字节数。解压后，主文件、子文稿、SVG、CSV、524,292 字节文本附件的路径和内容均与原件相同。
- 再选择一份缺少 `main.typ` 的 ZIP，确认原文稿仍显示已保存，字数和页数未变化。重新打开文稿库，列表里没有无效工程。

### 构建提示

- Hvigor 提示上游编辑器 HAR 的 `page_show` 与工具链生成的字符串重名。应用源码没有声明或引用该名称。ARM64 构建同时提示 HAR 字节码未混淆、NDK 默认的 `--gcc-toolchain` 参数未使用。保留上游原包和默认工具配置。
- `TextAreaController` 存在设备能力提示。长文稿使用该控制器时已检查 `SystemCapability.ArkUI.ArkUI.Full`，仍需补充不同机型实测。签名提示对应本地未配置开发者证书，两个包均未签名。
- [Verify.ps1](../tools/Verify.ps1) 包含 [PageStats.ps1](../tools/PageStats.ps1) 的离线校验。翻页统计放在 `docs/benchmarks/` 顶层，其他格式的主机数据放在子目录，防止读取不兼容的列。

### 性能与包体

主机历史记录微基准使用 DevEco 的 Node 24.14.1，分别运行旧版和当前的 `History.ets`。预填 79 条独立编辑，按 256 字符一组模拟连续输入，时钟每次加 1 ms。两版交替先后顺序，每轮调用 100,000 次 `remember`，先预热 4 轮，再各取 13 轮的中位数。旧版为 22.555 ms，当前为 2.920 ms。参见[两组原始计时](benchmarks/host/history.txt)。使用 `node tools/history.bench.mjs` 可单独测量本地代码，计时会受硬件和当前负载影响。这组数据只反映历史记录簿记开销，不覆盖 UI、真实键盘、编译或文件写入。

Windows 主机另外执行相同的 Rust `timings` 用例，使用本次修改前、后两个 Release 测试程序交替运行。各预热 2 轮，再各测 9 轮。每轮每种页数模拟 20 次修改。下表是每轮 p50 的中位数，单位为毫秒。[完整数据](benchmarks/host/review.csv)另含 p95 和 PDF 导出计时。

| 页数 | 原版带预览 | 当前带预览 | 原版只编辑 | 当前只编辑 |
| --- | ---: | ---: | ---: | ---: |
| 1 | 1.752 | 1.839 | 0.336 | 0.321 |
| 10 | 2.383 | 2.401 | 1.030 | 1.108 |
| 50 | 5.333 | 5.302 | 3.911 | 3.867 |

普通排版结果有升有降，不能据此推断整体提速。10 页只编辑的中位数增加 0.078 ms。三组 PDF 的字节数与优化前相同。文稿含错误时复用诊断、重复保存合并和预览取消的效果分别用单元测试验证。

模拟器通过 [PageBench.ps1](../tools/PageBench.ps1) 逐次核对页码，每 10 次记录进程总 PSS。下面的峰值只指 11 个采样点中的最大值。引擎计时只统计未命中缓存的请求，不包括界面合成和屏幕刷新。

| 测试场景 | 命中缓存 | 未命中时 p50 / p95 | 起点 | 采样最大值 | 第 100 次 |
| --- | ---: | ---: | ---: | ---: | ---: |
| [切换到两页工程](benchmarks/review-project.csv) | 99 / 100 | 4 / 4 ms | 160.25 MiB | 167.50 MiB | 131.56 MiB |
| [八页长稿，优化包首轮](benchmarks/review-long.csv) | 14 / 100 | 7 / 27 ms | 119.80 MiB | 126.98 MiB | 126.68 MiB |
| [八页长稿，v0.1.1](benchmarks/review-baseline.csv) | 14 / 100 | 7 / 20 ms | 118.39 MiB | 125.92 MiB | 125.81 MiB |
| [八页长稿，优化包复测](benchmarks/review-repeat.csv) | 14 / 100 | 6 / 20 ms | 119.11 MiB | 126.69 MiB | 126.69 MiB |

两页工程只有一次未命中，两个分位数来自同一次渲染。此前同一进程已打开大附件测试工程、缩放并切换过文稿，不能用首末差值推断优化节省了多少内存。

八页长稿 `LongEdit.typ` 有 20,331 个字符。按表格顺序测试，每轮冷启动应用进程，适宽显示第 1 页后开始往返翻页。三轮的页码序列和每次的缓存命中情况完全一致。第 10 次至第 100 次的进程 PSS 分别变化 −0.30、−0.05 和 +0.77 MiB。旧包在[之前的测试](VALIDATION.md)中未命中时的 p95 为 10 ms，本次同一旧包为 20 ms。优化包首轮 p95 偏高，复测与本次旧包持平。样本量和系统负载限制了结论，无法判断是否有稳定的速度差异或长期内存泄漏。

两个未签名 HAP 均通过 DevEco CLI 和本机 26.0.0.105 Release SDK 构建。主工程仍以 26.0.1 为目标。ARM64 Release 从 24,309,163 增至 24,335,101 字节，x86_64 Debug 从 26,172,290 增至 26,211,197 字节。两份 `libstudio.so` 的直接动态库依赖数均从 5 降至 4，包内权限、签名状态、架构、16 KiB 对齐、资源文件和沉浸光感声明已核对。
