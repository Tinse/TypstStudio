import { LengthMetrics, SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI';
import { DockLight, dockWidth, LightCanvas, studioSurfaces } from '../components/Surfaces';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { KeyCode } from '@kit.InputKit';
import { Documents } from '../model/Documents';
import { Draft } from '../model/Draft';
import { DocumentError, offeredName } from '../model/FileAccess';
import { EditorSession } from '../model/EditorSession';
import { PageCache, PreviewPage } from '../model/PageCache';
import { PreviewQueue } from '../model/PreviewQueue';
import { Layout, Notice, Report, Section, Suggestion, Operation, layout } from '../model/Typesetter';
import { LibrarySheet } from '../components/LibrarySheet';
import { DocumentNavigator } from '../components/DocumentNavigator';
import { CompletionBar, EditorToolbar } from '../components/EditorToolbar';
import { SourcePane } from '../components/SourcePane';
import { PageView } from '../components/PageView';
import { ToolIcon } from '../components/ToolIcon';

enum Mode { Edit, Split, Preview }
enum Output { Pdf, Source, Project }

@Entry
@Component
struct Index {
  private paths: NavPathStack = new NavPathStack();
  private narrowModes: SegmentButtonV2Items = new SegmentButtonV2Items([{ text: '编辑' }, { text: '预览' }]);
  private wideModes: SegmentButtonV2Items =
    new SegmentButtonV2Items([{ text: '编辑' }, { text: '分栏' }, { text: '预览' }]);
  private dock: DockLight = new DockLight();
  private files: Documents = new Documents(this.getUIContext().getHostContext() as common.UIAbilityContext);
  private draft: Draft | undefined;
  private editor: EditorSession = new EditorSession('', () => this.edited());
  private cache: PageCache = new PageCache();
  private trimming: boolean = false;
  private revision: number = 0;
  private saved: number = -1;
  private saveTimer: number = -1;
  private previews: PreviewQueue = new PreviewQueue((id: number) => this.preview(id));
  private hidden: boolean = false;
  private alive: boolean = true;
  @State private zoom: number = 1;
  @State private viewWidth: number = 360;
  private selectedMode: boolean = false;
  private followCaret: number = -1;
  private previewRevision: number = -1;
  private completionStart: number = 0;
  private completionEnd: number = 0;
  private locating: boolean = false;
  @State private completing: boolean = false;
  @State private suggestions: Suggestion[] = [];
  @State private title: string = '墨排 Typst';
  @State private docKey: string = '';
  @State private projectPath: string = '';
  @StorageLink('studio.offered') private offered: string = '';
  @State private saving: string = '读取中';
  @State private fault: string = '';
  @State private locked: boolean = true;
  @State private canUndo: boolean = false;
  @State private canRedo: boolean = false;
  @State private wide: boolean = false;
  @State private mode: Mode = Mode.Edit;
  @State private count: number = 0;
  @State private page: number = 1;
  private requestedPage: number = 1;
  @State private pages: number = 0;
  @State private busy: boolean = false;
  @State private exporting: boolean = false;
  @State private pixels: image.PixelMap | undefined = undefined;
  @State private ratio: number = 0.707;
  @State private timing: string = '';
  @State private notice: Notice | null = null;
  @State private invalid: boolean = false;
  @State private showLibrary: boolean = false;
  @State private drafts: Draft[] = [];
  @State private archived: boolean = false;
  @State private query: string = '';
  @State private editingName: boolean = false;
  @State private nextTitle: string = '';
  @State private findOpen: boolean = false;
  @State private findText: string = '';
  @State private replacement: string = '';
  @State private match: string = '';

  aboutToAppear(): void {
    studioSurfaces.prepare();
    this.alive = true;
    this.getUIContext().getHostContext()?.eventHub.on('studio.trim', this.trimMemory);
    this.restore();
  }

  private trimMemory = (): void => {
    this.cache.clear();
    if (this.mode === Mode.Edit) {
      this.pixels = undefined;
    }
    if (!this.trimming) {
      this.trimming = true;
      layout('', 1, 0, Operation.Trim).catch(() => {
        console.warn('Unable to clear the layout cache');
      }).finally(() => this.trimming = false);
    }
  };

  onPageShow(): void {
    if (this.hidden) {
      this.hidden = false;
      if (this.docKey) {
        this.schedule(0);
      }
    }
  }

  onPageHide(): void {
    this.hidden = true;
    this.previews.cancel();
    this.cache.clear();
    this.flush();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.getUIContext().getHostContext()?.eventHub.off('studio.trim', this.trimMemory);
    this.cache.clear();
    this.previews.cancel();
    this.flush();
  }

  onBackPress(): boolean {
    if (this.suggestions.length > 0) {
      this.suggestions = [];
      return true;
    }
    if (this.findOpen || this.editingName) {
      this.findOpen = false;
      this.editingName = false;
      return true;
    }
    return this.revealEditor();
  }

  private async template(file: string): Promise<string> {
    if (!file) {
      return '';
    }
    try {
      const resource = this.getUIContext().getHostContext()!.resourceManager;
      return util.TextDecoder.create('utf-8').decodeToString(await resource.getRawFileContent(file));
    } catch (e) {
      throw new Error('模板读取失败');
    }
  }

  private toast(text: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: text, duration: 1800 });
    } catch (e) {
      console.warn('Cannot show status after window closed');
    }
  }

  private async restore(): Promise<void> {
    this.locked = true;
    this.fault = '';
    try {
      await this.files.prepare();
      const previous = await this.files.latest();
      if (previous) {
        this.opened(previous, await this.files.read(previous));
      } else {
        const text = await this.template('intro.typ');
        this.opened(await this.files.create('初见 Typst', text), text);
      }
    } catch (e) {
      this.fault = '文稿读取失败，请重试或从文稿库打开其他文件。';
      this.saving = '读取失败';
      console.error('Open draft failed');
    } finally {
      this.locked = false;
    }
  }

  private opened(draft: Draft, text: string): void {
    this.fault = '';
    this.draft = draft;
    this.title = draft.label;
    this.projectPath = this.files.projectPath(draft);
    this.editor = new EditorSession(text, () => this.edited());
    this.docKey = draft.key;
    this.count = text.length;
    this.canUndo = this.canRedo = false;
    this.saved = ++this.revision;
    this.saving = '已保存';
    this.findOpen = this.editingName = this.showLibrary = false;
    this.suggestions = [];
    this.followCaret = -1;
    this.selectedMode = false;
    this.mode = this.wide ? Mode.Split : Mode.Edit;
    this.cache.clear();
    this.pixels = undefined;
    this.pages = 0;
    this.zoom = 1;
    this.page = this.requestedPage = 1;
    this.schedule(0);
  }

  private async flush(): Promise<boolean> {
    clearTimeout(this.saveTimer);
    const current = this.draft;
    const revision = this.revision;
    if (!current || revision === this.saved) {
      return true;
    }
    this.saving = '保存中';
    try {
      await this.files.save(current, this.editor.text);
      if (revision === this.revision) {
        this.saved = revision;
        this.saving = '已保存';
      }
      return true;
    } catch (e) {
      if (revision === this.revision) {
        this.saving = '保存失败，点按重试';
      }
      return false;
    }
  }

  private async switchDraft(key: string, title: string = '', template: string = '', uri: string = ''): Promise<void> {
    if (this.locked) {
      return;
    }
    this.locked = true;
    try {
      const revision = this.revision;
      if (!(await this.flush()) || revision !== this.revision) {
        this.toast('当前文稿未保存，已暂停切换');
        return;
      }
      if (key === 'new') {
        const text = await this.template(template);
        this.opened(await this.files.create(title, text), text);
      } else if (key === 'project' || key === 'import' || key === 'offered') {
        const file = key === 'project' ? await this.files.importProject() :
          await this.files.importTyp(key === 'offered' ? uri : undefined);
        if (file) {
          this.opened(file.draft, file.text);
          if (key === 'project') {
            this.toast('正在编辑 main.typ，附件可在目录中查看');
          } else if (key === 'offered' && this.offered === uri) {
            this.offered = '';
          }
        }
      } else if (key === 'rename' && this.draft) {
        const name = this.draft.project ? this.nextTitle.replace(/\.zip$/i, '') : this.nextTitle;
        this.draft = await this.files.rename(this.draft, name);
        this.title = this.draft.label;
        this.editingName = false;
      } else if (this.draft?.key === key) {
        this.showLibrary = false;
      } else {
        const selected = new Draft(key);
        const source = await this.files.read(selected);
        await this.files.activate(selected);
        this.opened(selected, source);
      }
    } catch (e) {
      this.toast(e instanceof DocumentError ? e.message : '无法操作文稿，请检查访问权限和存储空间');
      console.error('Draft operation failed');
    } finally {
      this.locked = false;
    }
  }

  private async library(archived: boolean = false): Promise<void> {
    if (this.locked) {
      return;
    }
    this.locked = true;
    try {
      this.drafts = await this.files.list(archived);
      this.archived = archived;
      this.query = '';
      this.showLibrary = true;
    } catch (e) {
      this.toast('无法读取本地文稿');
    } finally {
      this.locked = false;
    }
  }

  private async archive(draft: Draft): Promise<void> {
    if (this.locked || this.draft?.key === draft.key) {
      return;
    }
    this.locked = true;
    try {
      await this.files.archive(draft, this.archived);
      this.drafts = this.drafts.filter((item: Draft) => item.key !== draft.key);
      this.toast(this.archived ? '已恢复到本地文稿' : '已归档，可随时恢复');
    } catch (e) {
      this.toast('无法移动文稿，请稍后重试');
    } finally {
      this.locked = false;
    }
  }

  private edited(): void {
    this.canUndo = this.editor.history.canUndo();
    this.canRedo = this.editor.history.canRedo();
    this.suggestions = [];
    this.followCaret = -1;
    this.count = this.editor.text.length;
    this.revision++;
    this.cache.clear();
    this.saving = '待保存';
    this.match = '';
    clearTimeout(this.saveTimer);
    this.saveTimer = setTimeout(() => this.flush(), 650);
    this.schedule(this.count > 12000 ? 650 : 250);
  }

  private find(replace: boolean): void {
    if (this.findText && !this.locked) {
      const found = this.editor.find(this.findText, replace ? this.replacement : undefined);
      this.match = found ? '' : '无匹配';
    }
  }

  private typeset(source: string, page: number, width: number, action: Operation,
    caret: number = 0, x: number = 0, y: number = 0): Promise<Layout> {
    return layout(source, page, width, action, caret, x, y, this.projectPath);
  }

  private async complete(): Promise<void> {
    if (this.completing || this.mode === Mode.Preview || !this.docKey) {
      return;
    }
    const revision = this.revision;
    const caret = this.editor.port.end;
    const mode = this.mode;
    this.completing = true;
    this.suggestions = [];
    try {
      const result = await this.typeset(this.editor.text, 1, 0, Operation.Complete, caret);
      if (!this.alive || revision !== this.revision || this.editor.port.end !== caret || this.mode !== mode) {
        return;
      }
      const r = result.report;
      if (r.position === null || !r.suggestions.length) {
        this.toast('当前位置没有可用补全');
        return;
      }
      this.completionStart = r.position;
      this.completionEnd = caret;
      this.suggestions = r.suggestions;
    } catch (e) {
      this.toast('补全暂时不可用');
    } finally {
      this.completing = false;
    }
  }

  private accept(item: Suggestion): void {
    this.suggestions = [];
    if (this.editor.port.end !== this.completionEnd) {
      this.toast('光标已移动，请重新补全');
      return;
    }
    const start = this.completionStart;
    const value = this.editor.text.slice(0, start) + item.insert + this.editor.text.slice(this.completionEnd);
    this.editor.edit(value, true);
    this.editor.port.select(start + item.caret, start + item.end);
  }

  private async locate(x: number, y: number): Promise<void> {
    if (this.locating || this.invalid || this.busy || this.previewRevision !== this.revision) {
      return;
    }
    const request = this.previews.current();
    this.locating = true;
    try {
      const result = await this.typeset(this.editor.text, this.page, 0, Operation.Locate, 0, x, y);
      if (!this.alive || request !== this.previews.current() || this.mode === Mode.Edit) {
        return;
      }
      const pos = result.report.position;
      if (pos === null) {
        this.toast('请长按页面中的正文');
        return;
      }
      this.revealEditor();
      this.editor.port.select(pos, pos);
    } catch (e) {
      this.toast('暂时无法定位源码');
    } finally {
      this.locating = false;
    }
  }

  private schedule(delay: number): void {
    if (this.hidden || !this.alive) {
      return;
    }
    this.notice = null;
    this.invalid = false;
    this.timing = '待排版';
    this.previews.schedule(delay);
  }

  private displayReport(r: Report): void {
    this.page = this.requestedPage = r.page;
    this.pages = r.pages;
    this.notice = r.warning;
  }

  private display(item: PreviewPage, cached: boolean): void {
    this.pixels = item.pixels;
    this.previewRevision = this.revision;
    this.ratio = item.report.width / item.report.height;
    this.displayReport(item.report);
    if (cached) {
      this.timing = '已缓存';
    }
  }

  private async preview(request: number): Promise<void> {
    if (!this.alive || this.hidden || !this.docKey) {
      return;
    }
    this.busy = true;
    try {
      const vp = this.mode === Mode.Split ? this.viewWidth * 0.5 : this.viewWidth;
      const width = this.mode === Mode.Edit ? 0 :
        Math.max(640, Math.min(1920, Math.round(this.getUIContext().vp2px(vp - 24) * this.zoom)));
      const caret = width > 0 ? this.followCaret : -1;
      if (width > 0) {
        this.cache.prepare(this.revision, width);
        const cached = caret > 0 ? undefined : this.cache.get(this.requestedPage);
        if (cached) {
          this.followCaret = -1;
          this.display(cached, true);
          return;
        }
      }
      const result = await this.typeset(this.editor.text, this.requestedPage, width,
        caret > 0 ? Operation.FollowCaret : Operation.Layout, Math.max(0, caret));
      if (request !== this.previews.current() || !this.alive) {
        // This result was never handed to an Image.
        await result.pixels?.release();
        return;
      }
      const r = result.report;
      this.followCaret = -1;
      if (r.error) {
        this.invalid = true;
        this.notice = r.error;
        return;
      }
      if (width > 0) {
        if (!result.pixels) {
          throw new Error('无法生成预览页面');
        }
        const item: PreviewPage = { report: r, pixels: result.pixels, decoded: false };
        this.cache.put(item, this.page);
        this.display(item, false);
      } else {
        // Avoid pinning an out-of-date bitmap while writing without a preview.
        this.pixels = undefined;
        this.displayReport(r);
      }
      const elapsed = r.layoutMs + r.renderMs;
      this.timing = elapsed === 0 ? '< 1 ms' : elapsed.toString() + ' ms';
    } catch (e) {
      if (request === this.previews.current()) {
        this.invalid = true;
        this.notice = { message: (e as Error).message || '排版失败', line: 0, column: 0, start: 0, end: 0 };
      }
    } finally {
      this.busy = false;
    }
  }

  private leavePreview(): void {
    this.zoom = 1;
    this.followCaret = -1;
    this.pixels = undefined;
    // An outstanding bitmap must not replace the cleared image. Finish
    // checking any pending edits with the cheaper diagnostics-only request.
    if (this.previews.hasWork()) {
      this.schedule(0);
    }
  }

  private changeMode(mode: Mode): void {
    this.selectedMode = true;
    if (this.mode === mode) {
      return;
    }
    this.followCaret = this.mode === Mode.Edit && mode !== Mode.Edit ? this.editor.port.start : -1;
    this.mode = mode;
    if (mode === Mode.Edit) {
      this.leavePreview();
    }
    if (mode === Mode.Preview) {
      this.suggestions = [];
      this.findOpen = false;
      this.getUIContext().getFocusController().clearFocus();
    }
    if (mode !== Mode.Edit && this.docKey) {
      this.schedule(0);
    }
  }

  private revealEditor(): boolean {
    if (this.mode !== Mode.Preview) {
      return false;
    }
    this.changeMode(this.wide ? Mode.Split : Mode.Edit);
    return true;
  }

  private jump(d: Notice | null = this.notice): void {
    if (d && d.line > 0) {
      this.revealEditor();
      this.editor.port.select(d.start, d.end);
    }
  }

  private async inspect(): Promise<Report> {
    this.suggestions = [];
    this.getUIContext().getFocusController().clearFocus();
    const revision = this.revision;
    const result = await this.typeset(this.editor.text, this.page, 0, Operation.Inspect);
    if (revision !== this.revision || !this.alive) {
      throw new Error('文稿已有更新，请重新打开目录');
    }
    return result.report;
  }

  private goPage(number: number): void {
    this.requestedPage = number;
    if (this.mode === Mode.Edit) {
      this.changeMode(this.wide ? Mode.Split : Mode.Preview);
    } else {
      this.schedule(0);
    }
    this.followCaret = -1;
  }

  private goSection(entry: Section): void {
    if (this.mode !== Mode.Edit || entry.start === null) {
      this.goPage(entry.page);
    }
    if (this.mode !== Mode.Preview && entry.start !== null) {
      this.editor.port.select(entry.start, entry.start);
    }
  }

  private exportChoices(): MenuElement[] {
    const items: MenuElement[] = [
      { value: '导出 PDF', action: () => this.exportFile(Output.Pdf) }
    ];
    if (this.projectPath) {
      items.push({ value: '导出完整工程 ZIP', action: () => this.exportFile(Output.Project) });
    }
    items.push({ value: this.projectPath ? '仅导出 main.typ' : '导出 .typ 源文件',
      action: () => this.exportFile(Output.Source) });
    return items;
  }

  private async exportFile(kind: Output): Promise<void> {
    if (this.exporting || this.locked || !this.draft) {
      return;
    }
    const source = this.editor.text;
    const name = this.title;
    const revision = this.revision;
    this.exporting = true;
    try {
      let done: boolean;
      if (kind === Output.Source) {
        done = await this.files.exportSource(this.projectPath ? 'main.typ' : name, source);
      } else {
        const pdf = kind === Output.Pdf;
        const output = await this.typeset(source, 1, 0, pdf ? Operation.Pdf : Operation.ExportProject);
        const error = output.report.error;
        if (error || output.data.byteLength === 0) {
          if (pdf && this.revision === revision && error) {
            this.notice = error;
            this.invalid = true;
          }
          this.toast(pdf ? '排版失败，请先修正文稿' : (error?.message || '无法导出工程'));
          return;
        }
        done = await this.files.exportFile(pdf ? name.replace(/\.(typ|zip)$/i, '.pdf') : name, output.data);
      }
      if (done) {
        this.toast(kind === Output.Pdf ? 'PDF 已导出' : (kind === Output.Project ? '工程已导出' : '源文件已导出'));
      }
    } catch (e) {
      this.toast(e instanceof DocumentError ? e.message : '无法导出，请检查文件位置与剩余空间');
      console.error('Export failed');
    } finally {
      this.exporting = false;
    }
  }

  private openFind(): void {
    this.suggestions = [];
    this.revealEditor();
    this.editingName = false;
    this.findOpen = true;
    this.match = '';
    setTimeout(() => this.getUIContext().getFocusController().requestFocus('find'), 40);
  }

  private shortcut(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down || !event.getModifierKeyState?.(['Ctrl']) || this.locked || this.showLibrary) {
      return false;
    }
    if (event.keyCode === KeyCode.KEYCODE_S) {
      this.flush().then((ok: boolean) => this.toast(ok ? '已保存到本地文稿' : '保存失败'));
    } else if (event.keyCode === KeyCode.KEYCODE_F) {
      this.openFind();
    } else if (event.keyCode === KeyCode.KEYCODE_O) {
      this.switchDraft('import');
    } else if (event.keyCode === KeyCode.KEYCODE_N) {
      this.switchDraft('new', '未命名');
    } else if (event.keyCode === KeyCode.KEYCODE_E) {
      this.exportFile(Output.Pdf);
    } else if (event.keyCode === KeyCode.KEYCODE_SPACE && !this.editingName && !this.findOpen) {
      this.complete();
    } else if (event.keyCode === KeyCode.KEYCODE_Z && !this.editingName && !this.findOpen) {
      this.editor.undo(event.getModifierKeyState?.(['Shift']) === true);
    } else if (event.keyCode === KeyCode.KEYCODE_Y && !this.editingName && !this.findOpen) {
      this.editor.undo(true);
    } else {
      return false;
    }
    return true;
  }

  @Builder
  private modes() {
    TabSegmentButtonV2({
      items: this.wide ? this.wideModes : this.narrowModes,
      selectedIndex: this.wide ? this.mode : (this.mode === Mode.Preview ? 1 : 0),
      $selectedIndex: (index: number) => {
        this.changeMode(this.wide ? index : (index === 0 ? Mode.Edit : Mode.Preview));
      },
      itemFontSize: LengthMetrics.fp(14),
      itemSelectedFontSize: LengthMetrics.fp(14),
      itemSelectedFontWeight: FontWeight.Bold,
      itemMinHeight: LengthMetrics.vp(34),
      buttonPadding: LengthMetrics.vp(3),
      itemBorderRadius: LengthMetrics.vp(22),
      buttonBorderRadius: LengthMetrics.vp(24)
    }).id('视图切换').width(this.wide ? 232 : 176)
  }

  @Builder
  private navigation() {
    if (this.docKey && !this.locked) {
      DocumentNavigator({
        wide: this.wide,
        inspect: () => this.inspect(),
        feedback: (text: string) => this.toast(text),
        section: (entry: Section) => this.goSection(entry),
        issue: (item: Notice) => this.jump(item),
        insert: (text: string) => {
          this.revealEditor();
          this.editor.insert(text);
        },
        page: (number: number) => this.goPage(number)
      })
    }
  }

  @Builder
  private fileTitle() {
    Column({ space: 2 }) {
      Text(this.title).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).id('文稿名称')
        .accessibilityDescription('点按重命名文稿')
        .onClick(() => {
          this.nextTitle = this.title.replace(/\.(typ|zip)$/i, '');
          this.editingName = true;
          this.findOpen = false;
          setTimeout(() => this.getUIContext().getFocusController().requestFocus('title'), 40);
        })
      Row({ space: 4 }) {
        if (this.saving === '已保存') {
          SymbolGlyph($r('sys.symbol.checkmark_circle')).fontSize(12).fontColor([$r('app.color.accent')])
            .accessibilityLevel('no')
        }
        Text((this.projectPath ? 'main.typ · ' : '') + this.saving).fontSize(12)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          .fontColor(this.saving.includes('失败') ? $r('app.color.error') : $r('app.color.secondary'))
      }.width('100%').id('保存状态').onClick(() => this.flush())
    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
  }

  @Builder
  private header() {
    Column() {
      Row({ space: 10 }) {
        ToolIcon({ icon: $r('sys.symbol.folder'), label: '文稿库', title: true, action: () => this.library() })
        if (this.editingName) {
          TextInput({ text: this.nextTitle }).id('title').layoutWeight(1).height(42).fontSize(16)
            .backgroundColor($r('app.color.glass')).keyboardAppearance(KeyboardAppearance.IMMERSIVE)
            .maxLength(64).enterKeyType(EnterKeyType.Done)
            .onChange((value: string) => this.nextTitle = value)
            .onSubmit(() => this.switchDraft('rename'))
          ToolIcon({ icon: $r('sys.symbol.checkmark'), label: '确认名称', title: true, selected: true,
            action: () => this.switchDraft('rename') })
          ToolIcon({ icon: $r('sys.symbol.xmark'), label: '取消', title: true,
            action: () => this.editingName = false })
        } else {
          this.fileTitle()
          if (this.wide && this.docKey) {
            this.modes()
            Blank().width(2)
            this.navigation()
          }
          ToolIcon({ icon: $r('sys.symbol.magnifyingglass'), label: '查找替换', title: true, selected: this.findOpen,
            action: () => {
              if (this.findOpen) { this.findOpen = false; } else { this.openFind(); }
            } })
          Button(this.exporting ? '导出中' : '导出', { type: ButtonType.Capsule }).id('导出')
            .height(42).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.on_action'))
            .backgroundColor($r('app.color.action')).padding({ left: 18, right: 18 })
            .enabled(!this.exporting && !this.locked && !!this.docKey)
            .bindMenu(this.exportChoices(), studioSurfaces.menu())
        }
      }.width('100%').height(this.wide ? 64 : 58)
      if (!this.wide && this.docKey) {
        Row() {
          this.modes()
          Blank()
          this.navigation()
        }.width('100%').height(50)
      }
    }.width('100%').height('100%').padding({ left: 16, right: 16 })
  }

  @Builder
  private fileOffer() {
    Row({ space: 8 }) {
      Column({ space: 3 }) {
        Text(offeredName(this.offered)).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('仅导入可信文件，原文件保持不变').fontSize(12).fontColor($r('app.color.secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button('导入副本').height(34).fontSize(13).fontColor($r('app.color.on_action')).backgroundColor($r('app.color.action'))
        .padding({ left: 12, right: 12 }).onClick(() => this.switchDraft('offered', '', '', this.offered))
      ToolIcon({ icon: $r('sys.symbol.xmark'), label: '取消导入', action: () => this.offered = '' })
    }.width('100%').padding({ left: 16, right: 6, top: 10, bottom: 10 })
    .backgroundColor($r('app.color.surface')).enabled(!this.locked)
  }

  @Builder
  private searchBar() {
    Row({ space: 6 }) {
      TextInput({ text: this.findText, placeholder: '查找' }).id('find').height(40).layoutWeight(1)
        .fontSize(14).backgroundColor($r('app.color.glass')).keyboardAppearance(KeyboardAppearance.IMMERSIVE)
        .onChange((text: string) => {
          this.findText = text;
          this.match = '';
        }).onSubmit(() => this.find(false))
      TextInput({ text: this.replacement, placeholder: '替换为' }).id('replace').height(40).layoutWeight(1)
        .fontSize(14).backgroundColor($r('app.color.glass')).keyboardAppearance(KeyboardAppearance.IMMERSIVE)
        .onChange((text: string) => this.replacement = text).onSubmit(() => this.find(true))
      Button(this.match || '下一个').fontColor($r('app.color.accent')).fontSize(14).height(40)
        .padding({ left: 4, right: 4 }).backgroundColor(Color.Transparent).onClick(() => this.find(false))
      Button('替换').fontColor($r('app.color.accent')).fontSize(14).height(40)
        .padding({ left: 4, right: 4 }).backgroundColor(Color.Transparent).onClick(() => this.find(true))
      ToolIcon({ icon: $r('sys.symbol.xmark'), label: '关闭查找', tonal: true, action: () => this.findOpen = false })
    }.width('100%').height(50).padding({ left: 16, right: 12 })
  }

  @Builder
  private actions() {
    EditorToolbar({
      canUndo: this.canUndo, canRedo: this.canRedo, completing: this.completing,
      undo: (redo: boolean) => this.editor.undo(redo),
      complete: () => this.complete(),
      insert: (prefix: string, suffix: string) => this.editor.insert(prefix, suffix)
    })
  }

  @Builder
  private status() {
    Row({ space: 6 }) {
      if (this.notice) {
        SymbolGlyph($r('sys.symbol.exclamationmark_circle')).fontSize(16)
          .fontColor([this.invalid ? $r('app.color.error') : $r('app.color.secondary')])
        Text((this.notice.line > 0 ? this.notice.line + ':' + this.notice.column + '  ' : '') + this.notice.message)
          .fontSize(12).fontColor(this.invalid ? $r('app.color.error') : $r('app.color.secondary'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        if (this.notice.line) {
          Text('定位').fontColor($r('app.color.accent')).fontWeight(FontWeight.Medium).fontSize(13)
        }
      } else {
        Text(this.count + ' 字符').fontSize(12).fontColor($r('app.color.secondary'))
        Blank()
        if (this.pages > 0) {
          Text(this.pages + ' 页').fontSize(12).fontColor($r('app.color.secondary'))
          Text('·').fontSize(12).fontColor($r('app.color.secondary'))
        }
        Text(this.busy ? '排版中…' : this.timing).fontSize(12).fontColor($r('app.color.accent'))
      }
    }.width('100%').id('排版状态').constraintSize({ minHeight: this.notice ? 38 : 26 })
    .padding({ top: 4, bottom: 5, left: 22, right: 22 })
    .backgroundColor(this.invalid ? $r('app.color.danger_fill') : Color.Transparent)
    .onClick(() => this.jump())
  }

  @Builder
  private librarySheet() {
    LibrarySheet({
      drafts: $drafts, query: $query, archived: this.archived, current: this.draft?.key || '', locked: this.locked,
      close: () => this.showLibrary = false,
      showArchive: () => this.library(!this.archived),
      archive: (item: Draft) => this.archive(item),
      open: (key: string, name?: string, template?: string) => this.switchDraft(key, name, template)
    })
  }

  @Builder
  private workspace() {
    Row({ space: this.mode === Mode.Split ? 4 : 0 }) {
      Tabs({ barPosition: BarPosition.End }) {
        TabContent() {
          Column() {
            ForEach([this.docKey], (_key: string) => {
              SourcePane({ initial: this.editor.text, port: this.editor.port, changed: (value: string) => this.editor.edit(value) })
                .layoutWeight(1).width('100%')
                .backgroundColor($r('app.color.paper')).borderRadius(22).clip(true)
            }, (key: string) => key)
            if (this.suggestions.length > 0) {
              CompletionBar({ suggestions: $suggestions, accept: (item: Suggestion) => this.accept(item) })
            }
          }.width('100%').height('100%')
          .padding({ left: 8, right: 8, top: 8, bottom: 64 })
        }.tabBar(this.actions())
      }.vertical(false).barOverlap(true).barHeight(50).scrollable(false).animationDuration(0)
      .barWidth(dockWidth(this.mode === Mode.Split ? (this.viewWidth - 4) / 2 : this.viewWidth))
      .attributeModifier(this.dock).layoutWeight(1).height('100%')
      .visibility(this.mode === Mode.Preview ? Visibility.None : Visibility.Visible)
      if (this.mode !== Mode.Edit) {
        PageView({ pixels: $pixels, ratio: this.ratio, page: this.page, count: this.pages, zoom: this.zoom,
          decoded: (page: number) => this.cache.didDecode(page),
          locate: (x: number, y: number) => this.locate(x, y),
          busy: this.busy, invalid: this.invalid, navigate: (page: number, zoom: number) => {
            this.requestedPage = page;
            this.zoom = zoom;
            this.schedule(0);
          } }).layoutWeight(1).height('100%')
      }
    }.width('100%').layoutWeight(1).enabled(!this.locked)
  }

  build() {
    Stack() {
      LightCanvas()
      Navigation(this.paths) {
        Column() {
          if (this.offered) {
            this.fileOffer()
          }
          if (this.findOpen) {
            this.searchBar()
          }
          if (this.docKey) {
            this.workspace()
            this.status()
          } else {
            Column({ space: 16 }) {
              if (this.fault) {
                Text(this.fault).fontColor($r('app.color.secondary')).fontSize(14)
                Button('重试').fontColor($r('app.color.on_action')).backgroundColor($r('app.color.action'))
                  .onClick(() => this.restore())
              } else {
                LoadingProgress().color($r('app.color.accent')).width(36).height(36)
              }
            }.justifyContent(FlexAlign.Center).layoutWeight(1).width('100%').padding(20)
          }
        }.width('100%').height('100%').padding({ top: this.wide ? 64 : 108 })
      }
      .mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
      .title({ builder: this.header, height: this.wide ? 64 : 108 },
        { barStyle: BarStyle.STACK, backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE })
      .width('100%').height('100%').backgroundColor(Color.Transparent)
    }.width('100%').height('100%')
    .onAreaChange((_old: Area, area: Area) => {
      const width = Number(area.width);
      if (width < 100 || width === this.viewWidth) {
        return;
      }
      this.viewWidth = width;
      this.wide = width >= 720;
      if (this.wide && !this.selectedMode) {
        this.mode = Mode.Split;
      } else if (!this.wide && this.mode === Mode.Split) {
        this.mode = Mode.Edit;
        this.leavePreview();
        this.selectedMode = false;
      }
      if (this.docKey && this.mode !== Mode.Edit) {
        this.schedule(180);
      }
    })
    .bindSheet($$this.showLibrary, this.librarySheet(), studioSurfaces.panelOptions('84%', this.wide))
    .onKeyPreIme((event: KeyEvent) => this.shortcut(event))
  }
}
