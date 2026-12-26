import { LengthMetrics, SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI';
import { DockLight, dockWidth, FallbackDock, LightCanvas, studioSurfaces } from '../components/Surfaces';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { KeyCode } from '@kit.InputKit';
import { Documents, Draft, offeredName } from '../model/Documents';
import { History } from '../model/History';
import { PageCache, PreviewPage } from '../model/PageCache';
import { Layout, Notice, Report, Section, Suggestion, Operation, layout } from '../model/Typesetter';
import { LibrarySheet } from '../components/LibrarySheet';
import { DocumentNavigator } from '../components/DocumentNavigator';
import { EditorPort, SourcePane } from '../components/SourcePane';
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
  private fallbackDock: FallbackDock = new FallbackDock();
  private files: Documents = new Documents(this.getUIContext().getHostContext() as common.UIAbilityContext);
  private draft: Draft | undefined;
  private port: EditorPort = new EditorPort();
  private history: History = new History();
  private cache: PageCache = new PageCache();
  private trimming: boolean = false;
  private text: string = '';
  private revision: number = 0;
  private saved: number = -1;
  private saveTimer: number = -1;
  private previewTimer: number = -1;
  private request: number = 0;
  private pending: boolean = false;
  private alive: boolean = true;
  private zoom: number = 1;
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
  @State private requestedPage: number = 1;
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

  onPageHide(): void {
    this.cache.clear();
    this.flush();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.getUIContext().getHostContext()?.eventHub.off('studio.trim', this.trimMemory);
    this.cache.clear();
    clearTimeout(this.previewTimer);
    this.request++;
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
    if (this.mode === Mode.Preview) {
      this.changeMode(this.wide ? Mode.Split : Mode.Edit);
      return true;
    }
    return false;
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
      console.error('Open draft failed', (e as Error).message);
    } finally {
      this.locked = false;
    }
  }

  private opened(draft: Draft, text: string): void {
    this.fault = '';
    this.draft = draft;
    this.title = draft.label;
    this.projectPath = this.files.projectPath(draft);
    this.text = text;
    this.docKey = draft.key;
    this.count = text.length;
    this.history = new History();
    this.canUndo = this.canRedo = false;
    this.port = new EditorPort();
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
      await this.files.save(current, this.text);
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
      if (!(await this.flush())) {
        this.toast('当前文稿未保存，已暂停切换');
        return;
      }
      if (key === 'new') {
        const text = await this.template(template);
        this.opened(await this.files.create(title, text), text);
      } else if (key === 'project') {
        const project = await this.files.importProject();
        if (project) {
          this.opened(project.draft, project.text);
          this.toast('正在编辑 main.typ，附件可在目录中查看');
        }
      } else if (key === 'import' || key === 'offered') {
        const file = key === 'offered' ? await this.files.importOffered(uri) : await this.files.importTyp();
        if (file) {
          this.opened(await this.files.create(file.name, file.text), file.text);
          if (key === 'offered' && this.offered === uri) {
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
      if (key === 'project') {
        this.toast((e as Error).message || '无法导入工程');
      } else {
        this.toast(key === 'import' || key === 'offered' ?
          '导入失败，请检查文件权限、UTF-8 编码和 2 MiB 限制' : '无法操作文稿，请检查存储空间');
      }
      console.error('Draft operation failed', (e as Error).message);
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

  private edit(next: string, discrete: boolean = false, historyMove: boolean = false): void {
    if (this.text === next) {
      return;
    }
    if (!historyMove) {
      this.history.remember(this.text, next, this.port.start, discrete);
    }
    this.canUndo = this.history.canUndo();
    this.canRedo = this.history.canRedo();
    this.text = next;
    this.suggestions = [];
    this.followCaret = -1;
    this.count = next.length;
    this.revision++;
    this.cache.clear();
    this.saving = '待保存';
    this.match = '';
    if (discrete) {
      this.port.replace(next);
    }
    clearTimeout(this.saveTimer);
    this.saveTimer = setTimeout(() => this.flush(), 650);
    this.schedule(this.count > 12000 ? 650 : 250);
  }

  private undo(redo: boolean): void {
    const item = this.history.move(redo, this.text, this.port.start);
    if (item) {
      this.edit(item.text, true, true);
      this.port.select(item.caret, item.caret);
    }
  }

  private insert(prefix: string, suffix: string = ''): void {
    const a = Math.max(0, Math.min(this.port.start, this.text.length));
    const b = Math.max(a, Math.min(this.port.end, this.text.length));
    const content = this.text.slice(a, b);
    this.edit(this.text.slice(0, a) + prefix + content + suffix + this.text.slice(b), true);
    this.port.select(a + prefix.length, b + prefix.length);
  }

  private find(replace: boolean): void {
    const term = this.findText;
    if (!term) {
      return;
    }
    let from = this.port.end;
    if (replace && this.text.slice(this.port.start, this.port.end) === term) {
      const pos = this.port.start;
      this.edit(this.text.slice(0, pos) + this.replacement + this.text.slice(this.port.end), true);
      from = pos + this.replacement.length;
      this.port.select(from, from);
    }
    let where = this.text.indexOf(term, from);
    if (where < 0) {
      where = this.text.indexOf(term);
    }
    if (where < 0) {
      this.match = '无匹配';
      return;
    }
    this.match = '';
    this.port.select(where, where + term.length);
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
    const caret = this.port.end;
    const mode = this.mode;
    this.completing = true;
    this.suggestions = [];
    try {
      const result = await this.typeset(this.text, 1, 0, Operation.Complete, caret);
      if (!this.alive || revision !== this.revision || this.port.end !== caret || this.mode !== mode) {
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
    if (this.port.end !== this.completionEnd) {
      this.toast('光标已移动，请重新补全');
      return;
    }
    const start = this.completionStart;
    const value = this.text.slice(0, start) + item.insert + this.text.slice(this.completionEnd);
    this.edit(value, true);
    this.port.select(start + item.caret, start + item.end);
  }

  private async locate(x: number, y: number): Promise<void> {
    if (this.locating || this.invalid || this.busy || this.previewRevision !== this.revision) {
      return;
    }
    const request = this.request;
    this.locating = true;
    try {
      const result = await this.typeset(this.text, this.page, 0, Operation.Locate, 0, x, y);
      if (!this.alive || request !== this.request || this.mode === Mode.Edit) {
        return;
      }
      const pos = result.report.position;
      if (pos === null) {
        this.toast('请长按页面中的正文');
        return;
      }
      if (this.mode === Mode.Preview) {
        this.changeMode(this.wide ? Mode.Split : Mode.Edit);
      }
      this.port.select(pos, pos);
    } catch (e) {
      this.toast('暂时无法定位源码');
    } finally {
      this.locating = false;
    }
  }

  private schedule(delay: number): void {
    this.request++;
    this.pending = false;
    this.notice = null;
    this.invalid = false;
    this.timing = '待排版';
    clearTimeout(this.previewTimer);
    this.previewTimer = setTimeout(() => {
      this.pending = true;
      this.preview();
    }, delay);
  }

  private display(item: PreviewPage, cached: boolean): void {
    this.pixels = item.pixels;
    this.previewRevision = this.revision;
    const r = item.report;
    this.ratio = r.width / r.height;
    this.page = this.requestedPage = r.page;
    this.pages = r.pages;
    this.notice = r.warning;
    if (cached) {
      this.timing = '已缓存';
    }
  }

  private async preview(): Promise<void> {
    if (!this.alive || this.busy || !this.pending || !this.docKey) {
      return;
    }
    this.pending = false;
    this.busy = true;
    const request = this.request;
    const vp = this.mode === Mode.Split ? this.viewWidth * 0.5 : this.viewWidth;
    const width = this.mode === Mode.Edit ? 0 :
      Math.max(640, Math.min(1920, Math.round(this.getUIContext().vp2px(vp - 24) * this.zoom)));
    try {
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
      const result = await this.typeset(this.text, this.requestedPage, width,
        caret > 0 ? Operation.FollowCaret : Operation.Layout, Math.max(0, caret));
      if (request !== this.request || !this.alive) {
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
        this.page = this.requestedPage = r.page;
        this.pages = r.pages;
        this.notice = r.warning;
      }
      const elapsed = r.layoutMs + r.renderMs;
      this.timing = elapsed === 0 ? '< 1 ms' : elapsed.toString() + ' ms';
    } catch (e) {
      if (request === this.request) {
        this.invalid = true;
        this.notice = { message: (e as Error).message || '排版失败', line: 0, column: 0, start: 0, end: 0 };
      }
    } finally {
      this.busy = false;
      if (this.pending && this.alive) {
        this.preview();
      }
    }
  }


  private changeMode(mode: Mode): void {
    this.selectedMode = true;
    if (this.mode === mode) {
      return;
    }
    this.followCaret = this.mode === Mode.Edit && mode !== Mode.Edit ? this.port.start : -1;
    this.mode = mode;
    if (mode === Mode.Edit) {
      this.zoom = 1;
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

  private jump(d: Notice | null = this.notice): void {
    if (d && d.line > 0) {
      if (this.mode === Mode.Preview) {
        this.changeMode(this.wide ? Mode.Split : Mode.Edit);
      }
      this.port.select(d.start, d.end);
    }
  }

  private async inspect(): Promise<Report> {
    this.suggestions = [];
    this.getUIContext().getFocusController().clearFocus();
    const revision = this.revision;
    const result = await this.typeset(this.text, this.page, 0, Operation.Inspect);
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
      this.port.select(entry.start, entry.start);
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
    const source = this.text;
    const name = this.title;
    const revision = this.revision;
    this.exporting = true;
    try {
      let done = false;
      if (kind === Output.Project) {
        const output = await this.typeset(source, 1, 0, Operation.ExportProject);
        if (output.report.error || output.data.byteLength === 0) {
          this.toast(output.report.error?.message || '无法导出工程');
          return;
        }
        done = await this.files.exportFile(name, output.data);
      } else if (kind === Output.Pdf) {
        const output = await this.typeset(source, 1, 0, Operation.Pdf);
        if (output.report.error || output.data.byteLength === 0) {
          if (this.revision === revision && output.report.error) {
            this.notice = output.report.error;
            this.invalid = true;
          }
          this.toast('排版失败，请先修正文稿');
          return;
        }
        done = await this.files.exportFile(name.replace(/\.(typ|zip)$/i, '.pdf'), output.data);
      } else {
        done = await this.files.exportSource(this.projectPath ? 'main.typ' : name, source);
      }
      if (done) {
        this.toast(kind === Output.Pdf ? 'PDF 已导出' : (kind === Output.Project ? '工程已导出' : '源文件已导出'));
      }
    } catch (e) {
      this.toast('无法导出，请检查文件位置与剩余空间');
      console.error('Export failed', (e as Error).message);
    } finally {
      this.exporting = false;
    }
  }

  private openFind(): void {
    this.suggestions = [];
    if (this.mode === Mode.Preview) {
      this.changeMode(this.wide ? Mode.Split : Mode.Edit);
    }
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
      this.undo(event.getModifierKeyState?.(['Shift']) === true);
    } else if (event.keyCode === KeyCode.KEYCODE_Y && !this.editingName && !this.findOpen) {
      this.undo(true);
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
          if (this.mode === Mode.Preview) {
            this.changeMode(this.wide ? Mode.Split : Mode.Edit);
          }
          this.insert(text);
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
  private snippet(label: string, name: string, before: string, after: string = '') {
    Button(label, { type: ButtonType.Capsule }).fontSize(15).fontFamily('monospace').height(40)
      .fontColor($r('app.color.ink')).backgroundColor(Color.Transparent)
      .id('插入' + name).accessibilityText('插入' + name)
      .constraintSize({ minWidth: 40 }).padding({ left: 9, right: 9 }).onClick(() => this.insert(before, after))
  }

  @Builder
  private completions() {
    Row() {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.suggestions, (item: Suggestion) => {
            Button(item.label).fontSize(14).height(36)
              .fontFamily('monospace').fontColor($r('app.color.accent'))
              .backgroundColor($r('app.color.selection')).padding({ left: 14, right: 14 })
              .onClick(() => this.accept(item))
          }, (item: Suggestion, index: number) => index.toString() + item.label + item.insert)
        }
      }.layoutWeight(1).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start)
      ToolIcon({ icon: $r('sys.symbol.xmark'), label: '关闭补全', action: () => this.suggestions = [] })
    }.width('100%').height(46).padding({ left: 16, right: 12 })
  }

  @Builder
  private actions() {
    Row() {
      ToolIcon({ icon: $r('sys.symbol.undo'), label: '撤销', active: this.canUndo, action: () => this.undo(false) })
      ToolIcon({ icon: $r('sys.symbol.redo'), label: '重做', active: this.canRedo, action: () => this.undo(true) })
      Divider().vertical(true).height(18).color($r('app.color.rule')).margin({ left: 2, right: 8 })
      Scroll() {
        Row({ space: 2 }) {
          Button(this.completing ? '…' : '补全').fontSize(14).height(36).id('代码补全')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
            .backgroundColor($r('app.color.selection')).padding({ left: 13, right: 13 })
            .enabled(!this.completing).onClick(() => this.complete())
          this.snippet('H₁', '一级标题', '= ')
          this.snippet('H₂', '二级标题', '== ')
          this.snippet('$ $', '数学公式', '$ ', ' $')
          this.snippet('*', '粗体', '*', '*')
          this.snippet('#', '井号', '#')
          this.snippet('[ ]', '方括号', '[', ']')
          this.snippet('( )', '圆括号', '(', ')')
          this.snippet('→', '两个空格', '  ')
          this.snippet('列表', '列表项', '- ')
          this.snippet('分页', '分页符', '\n#pagebreak()\n')
        }
      }.layoutWeight(1).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      .align(Alignment.Start).fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(12) })
      .id('快捷输入')
    }.id('编辑工具栏').width('100%').height(50)
    .padding({ left: 8, right: 10 }).attributeModifier(this.fallbackDock)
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
              SourcePane({ initial: this.text, port: this.port, changed: (value: string) => this.edit(value) })
                .layoutWeight(1).width('100%')
                .backgroundColor($r('app.color.paper')).borderRadius(22).clip(true)
            }, (key: string) => key)
            if (this.suggestions.length > 0) {
              this.completions()
            }
          }.width('100%').height('100%')
          .padding({ left: 8, right: 8, top: 8, bottom: 64 })
        }.tabBar(this.actions())
      }.vertical(false).barOverlap(true).barHeight(50).scrollable(false).animationDuration(0)
      .barWidth(dockWidth(this.mode === Mode.Split ? (this.viewWidth - 4) / 2 : this.viewWidth))
      .attributeModifier(this.dock).layoutWeight(1).height('100%')
      .visibility(this.mode === Mode.Preview ? Visibility.None : Visibility.Visible)
      if (this.mode !== Mode.Edit) {
        PageView({ pixels: $pixels, ratio: this.ratio, page: this.page, count: this.pages,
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
        this.zoom = 1;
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
