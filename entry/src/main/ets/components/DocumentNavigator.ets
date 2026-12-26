import { LengthMetrics, SegmentButtonV2Items, TabSegmentButtonV2 } from '@kit.ArkUI';
import { studioSurfaces, TitleLight } from './Surfaces';
import { Notice, Report, Section } from '../model/Typesetter';
import { ToolIcon } from './ToolIcon';

enum NavigationTab { Contents, Issues, Resources }

// Resource paths have already passed the engine's project-path validation.
function reference(path: string): string {
  const suffix = path.slice(path.lastIndexOf('.') + 1).toLowerCase();
  const quoted = '"' + path + '"';
  if (['jpg', 'jpeg', 'png', 'svg', 'gif', 'webp', 'pdf'].includes(suffix)) {
    return '#image(' + quoted + ', width: 100%)';
  }
  if (suffix === 'typ') {
    return '#include ' + quoted;
  }
  if (suffix === 'bib') {
    return '#bibliography(' + quoted + ')';
  }
  return quoted;
}

@Component
export struct DocumentNavigator {
  @Prop wide: boolean = false;
  inspect: () => Promise<Report> = () => Promise.reject(new Error('尚未打开文稿'));
  section: (entry: Section) => void = () => {};
  issue: (entry: Notice) => void = () => {};
  page: (page: number) => void = () => {};
  feedback: (text: string) => void = () => {};
  insert: (text: string) => void = () => {};
  @State private open: boolean = false;
  @State private loading: boolean = false;
  @State private sections: Section[] = [];
  @State private issues: Notice[] = [];
  @State private moreSections: boolean = false;
  @State private moreIssues: boolean = false;
  @State private panel: NavigationTab = NavigationTab.Contents;
  @State private resources: string[] = [];
  @State private pages: number = 0;
  @State private target: string = '';
  @State private filter: string = '';
  private active: boolean = true;
  private light: TitleLight = new TitleLight();
  private tabs: SegmentButtonV2Items = new SegmentButtonV2Items([{ text: '文稿目录' }, { text: '诊断' }]);

  aboutToDisappear(): void {
    this.active = false;
  }

  private async load(): Promise<void> {
    if (this.loading) {
      return;
    }
    this.loading = true;
    try {
      const request: Promise<Report> = this.inspect();
      const report = await request;
      if (!this.active) {
        return;
      }
      if (!report.index) {
        throw new Error(report.error?.message || '无法获取目录');
      }
      this.target = this.filter = '';
      this.pages = report.pages;
      this.sections = report.index.sections;
      this.issues = report.index.issues;
      this.moreSections = report.index.moreSections;
      this.moreIssues = report.index.moreIssues;
      this.resources = report.index.resources;
      this.panel = report.error !== null || (!this.sections.length && this.issues.length > 0) ?
        NavigationTab.Issues : NavigationTab.Contents;
      const issues = '诊断 ' + this.issues.length + (this.moreIssues ? '+' : '');
      this.tabs = this.resources.length ?
        new SegmentButtonV2Items([{ text: '文稿目录' }, { text: issues }, { text: '附件 ' + this.resources.length }]) :
        new SegmentButtonV2Items([{ text: '文稿目录' }, { text: issues }]);
      this.open = true;
    } catch (e) {
      if (this.active) {
        this.feedback((e as Error).message);
      }
    } finally {
      this.loading = false;
    }
  }

  private filtered(): Section[] {
    const term = this.filter.trim().toLowerCase();
    return term ? this.sections.filter((row: Section) => row.title.toLowerCase().includes(term)) : this.sections;
  }

  private pageNumber(): number {
    const target = Number(this.target);
    return Number.isInteger(target) && target > 0 && target <= this.pages ? target : 0;
  }

  private go(): void {
    const number = this.pageNumber();
    if (number > 0) {
      this.open = false;
      this.page(number);
    }
  }

  @Builder
  private sectionList() {
    if (this.pages > 0) {
      Row({ space: 8 }) {
        Search({ placeholder: '搜索标题', value: this.filter }).id('搜索标题')
          .textFont({ size: 14 }).placeholderFont({ size: 14 }).layoutWeight(1)
          .borderRadius(22).height(42).backgroundColor($r('app.color.field'))
          .keyboardAppearance(KeyboardAppearance.IMMERSIVE)
          .onChange((value: string) => this.filter = value)
        TextInput({ placeholder: '页码', text: this.target }).id('页码').width(66).height(42)
          .type(InputType.Number).fontSize(14).borderRadius(22).backgroundColor($r('app.color.field'))
          .textAlign(TextAlign.Center).padding({ left: 4, right: 4 })
          .keyboardAppearance(KeyboardAppearance.IMMERSIVE)
          .enterKeyType(EnterKeyType.Go).maxLength(7)
          .onChange((value: string) => this.target = value).onSubmit(() => this.go())
        Text('/ ' + this.pages).fontSize(13).fontColor($r('app.color.secondary'))
        Button('跳转').fontSize(14).height(40).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.action')).fontColor($r('app.color.on_action'))
          .padding({ left: 14, right: 14 }).enabled(this.pageNumber() > 0).onClick(() => this.go())
      }.width('100%')
    }

    if (!this.filtered().length) {
      Text(this.filter ? '未找到匹配的标题' : (this.pages ? '用「= 标题」为文稿添加章节' : '修正排版错误后即可查看目录'))
        .fontSize(14).fontColor($r('app.color.secondary')).margin({ top: 22 })
    }
    List() {
      ListItemGroup({ style: ListItemGroupStyle.CARD }) {
        ForEach(this.filtered(), (entry: Section, i: number) => {
          ListItem() {
            Row({ space: 10 }) {
              if (entry.level > 1) {
                Row().width(5).height(5).borderRadius(3).backgroundColor($r('app.color.marker')).accessibilityLevel('no')
              }
              Text(entry.title || '无文本标题').fontSize(entry.level === 1 ? 16 : 15)
                .fontWeight(entry.level === 1 ? FontWeight.Bold : FontWeight.Regular)
                .fontColor($r('app.color.ink')).layoutWeight(1).maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('第 ' + entry.page + ' 页').fontSize(13).fontColor($r('app.color.accent'))
            }.width('100%').constraintSize({ minHeight: 54 })
            .padding({ left: 14 + Math.min(4, entry.level - 1) * 12, right: 14, top: 10, bottom: 10 })
            .onClick(() => {
              this.open = false;
              this.section(entry);
            })
          }
        }, (entry: Section, i: number) => i + '/' + entry.page + '/' + entry.start + '/' + entry.title)
      }.width('100%').margin(0).padding(0).borderRadius(20).backgroundColor($r('app.color.tile'))
      .divider({ strokeWidth: 0.5, startMargin: 14, endMargin: 14, color: $r('app.color.rule') })
    }.layoutWeight(1).width('100%')
    Text(this.moreSections ? '列出前 256 个标题，可输入页码跳转到其他页面。' : '点按标题可在当前视图中跳到对应章节。')
      .width('100%').fontSize(12).fontColor($r('app.color.secondary'))
  }

  @Builder
  private diagnostics() {
    if (!this.issues.length) {
      Text('没有排版错误或警告').fontSize(14).fontColor($r('app.color.secondary')).margin({ top: 22 })
    }
    List({ space: 8 }) {
      ForEach(this.issues, (item: Notice) => {
        ListItem() {
          Column({ space: 6 }) {
            Text((item.warning ? '警告' : '错误') +
              (item.line ? '  ·  第 ' + item.line + ' 行，第 ' + item.column + ' 列' : ''))
              .fontSize(13).fontColor(item.warning ? $r('app.color.string_literal') : $r('app.color.error'))
            Text(item.message).fontSize(15).fontColor($r('app.color.ink'))
          }.alignItems(HorizontalAlign.Start).width('100%').borderRadius(12)
          .padding(16).backgroundColor(item.warning ? $r('app.color.tile') : $r('app.color.danger_fill'))
          .onClick(() => {
            if (item.line > 0) {
              this.open = false;
              this.issue(item);
            }
          })
        }
      }, (_item: Notice, i: number) => i.toString())
    }.layoutWeight(1).width('100%')
    Text(this.moreIssues ? '列出前 32 条诊断。点按带行号的条目定位源码。' : '点按带行号的条目定位源码。')
      .width('100%').fontSize(12).fontColor($r('app.color.secondary'))
  }

  @Builder
  private resourceList() {
    List() {
      ListItemGroup({ style: ListItemGroupStyle.CARD }) {
        ForEach(this.resources, (path: string) => {
          ListItem() {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.doc')).fontSize(20).fontColor([$r('app.color.accent')])
              Column({ space: 6 }) {
                Text(path).fontSize(15).fontColor($r('app.color.ink')).maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(reference(path)).fontFamily('monospace').fontSize(12).fontColor($r('app.color.secondary'))
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Button('插入').fontSize(14).height(36)
                .fontColor($r('app.color.accent')).backgroundColor($r('app.color.selection'))
                .onClick(() => {
                  this.open = false;
                  this.insert(reference(path));
                })
            }.width('100%').padding({ top: 12, bottom: 12, left: 14, right: 12 })
          }
        }, (path: string) => path)
      }.width('100%').margin(0).padding(0).borderRadius(20).backgroundColor($r('app.color.tile'))
      .divider({ strokeWidth: 0.5, startMargin: 14, endMargin: 14, color: $r('app.color.rule') })
    }.layoutWeight(1).width('100%')
    Text('附件为只读副本。「插入」会在 main.typ 的光标处添加上方代码。')
      .fontSize(12).width('100%').fontColor($r('app.color.secondary'))
  }

  @Builder
  private sheet() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        TabSegmentButtonV2({
          items: this.tabs, selectedIndex: this.panel,
          $selectedIndex: (index: number) => this.panel = index,
          itemMinHeight: LengthMetrics.vp(34), itemFontSize: LengthMetrics.fp(14),
          itemSelectedFontSize: LengthMetrics.fp(14), itemSelectedFontWeight: FontWeight.Bold,
          itemBorderRadius: LengthMetrics.vp(22), buttonBorderRadius: LengthMetrics.vp(24),
          buttonPadding: LengthMetrics.vp(3)
        }).layoutWeight(1).id('文稿面板')
        ToolIcon({ icon: $r('sys.symbol.xmark'), label: '关闭目录', tonal: true, action: () => this.open = false })
      }.width('100%')
      if (this.panel === NavigationTab.Issues) {
        this.diagnostics()
      } else if (this.panel === NavigationTab.Resources) {
        this.resourceList()
      } else {
        this.sectionList()
      }
    }.width('100%').height('100%').padding({ left: 16, right: 16, top: 14, bottom: 24 })
  }

  build() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(17).fontColor([$r('sys.color.icon_primary')])
        Text(this.loading ? '读取中' : '目录').fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
      }
    }.id('文稿目录').buttonStyle(ButtonStyleMode.NORMAL).height(40)
    .padding({ left: 15, right: 15 }).attributeModifier(this.light)
    .enabled(!this.loading).accessibilityText('文稿目录').onClick(() => this.load())
    .bindSheet($$this.open, this.sheet(), studioSurfaces.panelOptions('58%', this.wide, () => {
      this.sections = [];
      this.issues = [];
      this.resources = [];
    }))
  }
}
