# 开源与官方组件

工程固定了 [Cargo.lock](../engine/Cargo.lock) 与 [OHPM 锁文件](../entry/oh-package-lock.json5)。开发时先核对上游实现及 SDK 声明，再编写适配代码。

| 用途 | 来源 | 采用方式 |
| --- | --- | --- |
| 沉浸光感 | [应用配置](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-enable)、[组件适配](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-component-adaptation/)、[沉浸式阅读](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-immersive-reading/) | 直接使用 ArkUI 的 Navigation、Tabs、bindSheet、bindMenu 和 uiMaterial。作用域与兼容性见[适配说明](IMMERSIVE.md) |
| 排版与诊断 | [Typst 0.15.1](https://github.com/typst/typst/releases/tag/v0.15.1) | 直接调用 typst、typst-layout，维护一个仅暴露当前主文件和已导入附件的 World。复用[源文件增量更新](https://docs.rs/typst-syntax/0.15.1/typst_syntax/struct.Source.html#method.replace)和编译缓存 |
| 离线工程 | [Typst World 接口](https://docs.rs/typst/0.15.1/typst/trait.World.html)、[虚拟路径实现](https://github.com/typst/typst/blob/v0.15.1/crates/typst-syntax/src/path.rs)、[zip-rs 9.10.0](https://docs.rs/zip/9.10.0/zip/) | 用 ZipArchive 读取并校验条目，使用虚拟根与 Bytes 共享资源，子文稿按需解析。用 ZipWriter 导出。只启用 deflate-flate2-zlib-rs 功能 |
| 单页图像和整稿 PDF | [typst-render](https://docs.rs/typst-render/0.15.1/typst_render/fn.render.html)、[typst-pdf](https://docs.rs/typst-pdf/0.15.1/typst_pdf/fn.pdf.html) | 预览使用单页 RGBA，PDF 由文档对象直接生成 |
| 补全与跳转 | [typst-ide](https://docs.rs/typst-ide/0.15.1/typst_ide/) | 使用 autocomplete、jump_from_cursor、jump_from_click_in_frame，按 UTF-16 索引转换选区 |
| 文稿目录 | [Typst PDF 书签实现](https://github.com/typst/typst/blob/v0.15.1/crates/typst-pdf/src/outline.rs)、[Typst 标题](https://typst.app/docs/reference/model/heading/) | 复用编译后的 HeadingElem 与 Introspector 获取标题、层级和真实页码，按需查询 |
| 输入与颜色 | [AutoCompleteCodeView 1.0.0](https://gitcode.com/hxa-atpc/AutoCompleteCodeView)、[ArkUI RichEditor](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-basic-components-richeditor/) | OHPM 引入上游控制器及其高亮调度器。使用自定义的 Typst 颜色规则，原生回调接收粘贴、剪切和输入法提交 |
| 文件选择 | [Core File Kit](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/select-user-file/) | 通过系统选择器读入副本或导出文件，应用内部使用私有目录 |
| 从其他应用打开 | [文件打开能力](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-guides/file-processing-apps-startup/)、[自定义 UTD](https://developer.huawei.com/consumer/en/doc/harmonyos-guides/uniform-data-type-descriptors/) | 为 .typ 声明自定义类型，在 UIAbility 冷启动和热启动时接收系统传递的文件 URI |
| 图像与缓存 | [Image Kit 原生 PixelMap](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/capi-pixelmap-native-h/)、[解码及释放说明](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/image-decoding/)、[内存优化指导](https://developer.huawei.com/consumer/cn/doc/doccenter-app-quality/bpta-memory-optimization/) | 后台转换 RGBA，交给 ArkUI Image 显示，系统 LRUCache 最多保留两页。收到内存告警后清理缓存 |
| 包体积 | [华为包体积优化指导](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-decrease-pakage-size/) | 分架构构建，裁剪符号，压缩 HAP 内的原生库 |
| 工程构建及测试 | [DevEco CLI 命令参考](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-deveco-cli-options/)、[命令行构建](https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-command-line-building-app/) | 执行构建、静态检查、安装与界面回归。Code Linter 采用 DevEco 新建工程的推荐规则 |

## 声明文件

随 HAP 分发的文件在 [resources/rawfile/licenses](../entry/src/main/resources/rawfile/licenses/)。

- Typst 主仓的 Apache-2.0 许可证与 NOTICE，typst-assets 的字体和素材声明。
- AutoCompleteCodeView 的 MIT 许可证，保留原作者和鸿蒙移植方的署名。
- Rust 依赖声明由 [cargo-about 0.9.3](https://github.com/EmbarkStudios/cargo-about/releases/tag/0.9.3) 根据所选 OHOS 目标和锁定依赖生成。部分上游包只提供标准许可证文本，正式发布前还应复核归属信息和适用条款。
- 中文字体由设备系统提供。工程与源码压缩包不包含从模拟器提取的系统字体文件。

本次审查后，`engine/Cargo.toml` 的 `[patch.crates-io]` 使用 [citationberg 官方提交 06a591e](https://github.com/typst/citationberg/commit/06a591e2f237d25e1dfdedac3f3d1494c496c52d)。这是紧随 0.7.0 发布提交的单行修复，更新了 `quick-xml` 依赖。首次下载该依赖需要访问 GitHub。后续移除补丁的条件见[审查记录](REVIEW.md)。

更新 Rust 依赖后，使用相同的 Rust 环境重新生成声明。以下在工程根目录运行，要求 cargo-about 已加入命令搜索路径。

```powershell
cargo fetch --locked --manifest-path engine/Cargo.toml
cargo-about generate --locked --manifest-path engine/Cargo.toml -c engine/about.toml -o entry/src/main/resources/rawfile/licenses/rust-dependencies.txt engine/notices.hbs
```

更新 OHPM 组件后需同步核对新版本的许可证。更新 Typst 后需同步核对主仓和 typst-assets 的声明、编译器 API、示例 PDF 与基准测试。
