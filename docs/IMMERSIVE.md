# 墨排 Typst 0.1.1 · 沉浸光感

![宽屏分栏，左侧可编辑源码，右侧是当前页的实际排版](images/split.png)

参照华为的[标题栏](https://developer.huawei.com/consumer/cn/doc/design-guides/titlebar-0000001929628982/)和[工具栏](https://developer.huawei.com/consumer/cn/doc/design-guides/toolbar-0000001929683232/)设计指南，文稿名称和视图切换放在顶部，输入和翻页操作靠近拇指。顶部用淡青到浅蓝的渐变衔接系统状态栏，已保存、语法着色和主要操作沿用墨绿色。深色模式下编辑器改用深灰底，预览遵循 Typst 文档自身的配色，便于核对导出的纸面效果。

| 编辑 | 校对 | 目录 |
| --- | --- | --- |
| ![编辑与快捷输入](images/editor.png) | ![适宽预览与页码](images/preview.png) | ![目录与页码跳转](images/outline.png) |

- 点标题可重命名，点保存状态可重试保存。顶部分段按钮用于切换视图。语法快捷栏可以横向滑动，撤销和重做始终留在左侧。
- 窄屏的文稿库与目录从下方展开。目录初始高度为可用区域的 58%，文稿库为 84%，均可上拉到大挡。文稿库把新建模板、最近文稿、导入操作分开，文件和 ZIP 工程用不同的系统图标标识。
- 窗口宽度达到 720 vp 后可以分栏，面板从右侧滑入。打开[目录面板](images/side.png)时左侧源码仍然可见。宽度收窄时分栏回到编辑视图。

| 本地文稿 | 导出菜单 | 关闭光感后的预览 |
| --- | --- | --- |
| ![模板、本地稿和导入操作](images/library.png) | ![导出 PDF 和源码](images/menu.png) | ![API 26 模拟器使用关闭材质的测试包](images/fallback.png) |

## 组件和渲染

- [模块声明](../entry/src/main/module.json5)按华为[启用说明](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-enable)配置 `ohos.arkui.UIMaterial.state = enable`。系统分段按钮使用 `TabSegmentButtonV2`，图标使用 `SymbolGlyph`。标题区只为文稿库、查找和目录等控件附加轻薄材质，导出按钮用实色强调。
- [Surfaces.ets](../entry/src/main/ets/components/Surfaces.ets) 统一管理三档系统材质。参考[组件适配范围](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-component-adaptation/)和[阅读场景实践](https://developer.huawei.com/consumer/cn/doc/best-practices/bpta-immersive-reading/)，标题区使用 `Navigation`，底栏使用横向 `Tabs`、`BarPosition.End`、`barOverlap` 与 `barFloatingStyle`。菜单和半模态面板通过选项显式指定 `systemMaterial`。
- 按照[半模态面板规范](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-attributes-sheet-transition)分别使用 `SheetType.BOTTOM` 和 `SheetType.SIDE`。仅底部面板设置拖动条和两个高度挡位。编辑区预留底部 64 vp，预览在末页下方保留 70 vp 滚动空间，让文末可以滚出浮动栏覆盖区域。
- 依照[功耗优化建议](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-immersive-light-sense-constraints/)，复用材质实例。光感工具栏宽度上限为 564 vp。源码区、预览纸张和列表各行不另加材质。页面底图使用静态渐变，无逐帧动画或截图模糊。
- [API 版本保护](https://developer.huawei.com/consumer/cn/doc/harmonyos-releases/arkts-api-compatibility-warning-elim/)与设备能力检测在调用新接口前执行。无法使用沉浸材质时，标准按钮、实色工具栏与常规面板继续提供相同操作。系统级的实际光感强度由设备和系统决定。

![深色模式，编辑器和工具栏随系统切换，纸面维持原配色](images/dark.png)

## 可读性与验证

[对比度测试](../tools/contrast.test.mjs)按[华为可读性设计要求](https://developer.huawei.com/consumer/cn/doc/doccenter-ux-design/ux-guidelines-general-0000001760708152/)与 [W3C 的相对亮度算法](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum)检查每个主题的 13 对不透明前景色和背景色。正文与编辑底色在浅色和深色下分别为 16.26∶1 和 15.84∶1。最低一组为浅色主题下的强调色与选中背景，约 5.33∶1。该项不覆盖系统动态材质、禁用态和用户文档自定义颜色。

在工程根目录使用 PowerShell 7，指定已启动的测试模拟器。竖屏测试需有一份可排版的当前文稿，分栏测试需先切换到宽屏分栏界面。

```powershell
.\tools\Smoke.ps1 -Compat -Install -Device TypstStudioQA
.\tools\Layout.ps1 -Device TypstStudioQA -Scene Split
```

[布局检查](../tools/Layout.ps1)读取 DevEco CLI 的控件树，验证工具栏与内容的位置、翻页和缩放控件的次序、文稿库各区域以及竖屏目录的初始挡位。它只打印场景和位置，避免在日志中记录文稿内容。编辑区使用原生输入组件，已声明沉浸式键盘外观。输入测试使用模拟按键。输入法首次启动的弹窗可能延迟出现，执行自动化操作前请确认当前窗口和控件。实际中文组合输入和软键盘展开后的布局仍需实机确认。

[验证记录](VALIDATION.md)列出实际 SDK、模拟器、构建结果和翻页性能。这里的截图均来自项目专用模拟器。关闭光感的对照图来自只在临时构建目录将元数据改成 `disable` 的 API 26 测试包。它验证了回退样式，API 24、25 的安装运行以及 ARM 真机上的反射细节、帧率与功耗仍需独立验收。
