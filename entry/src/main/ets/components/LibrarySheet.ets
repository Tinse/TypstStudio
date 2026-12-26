import { Draft } from '../model/Documents';
import { ToolIcon } from './ToolIcon';

@Component
export struct LibrarySheet {
  @Link drafts: Draft[];
  @Link query: string;
  @Prop archived: boolean = false;
  @Prop current: string = '';
  @Prop locked: boolean = false;
  close: () => void = () => {};
  showArchive: () => void = () => {};
  archive: (draft: Draft) => void = () => {};
  open: (key: string, name?: string, template?: string) => void = () => {};
  @State private compact: boolean = false;
  private date: Intl.DateTimeFormat = new Intl.DateTimeFormat('zh-CN', {
    year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false
  });

  private filtered(): Draft[] {
    const term = this.query.trim().toLowerCase();
    return term ? this.drafts.filter((item: Draft) => item.label.toLowerCase().includes(term)) : this.drafts;
  }

  @Builder
  private templateCard(name: string, template: string, icon: Resource, tint: Resource, surface: Resource) {
    Button({ type: ButtonType.Normal }) {
      if (this.compact) {
        Text(name).fontSize(14).fontWeight(FontWeight.Medium).fontColor(tint)
      } else {
        Column({ space: 8 }) {
          SymbolGlyph(icon).fontSize(23).fontColor([tint]).accessibilityLevel('no')
          Text(name).fontSize(14).fontWeight(FontWeight.Medium).fontColor(tint)
        }
      }
    }.height(this.compact ? 38 : 80).padding(0).borderRadius(18).layoutWeight(1)
    .backgroundColor(surface).id('新建' + name).accessibilityText('新建' + name)
    .onClick(() => this.open('new', template ? name : '未命名', template))
  }

  @Builder
  private headerArea() {
    Row({ space: 8 }) {
      Text(this.archived ? '已归档' : '本地文稿').fontSize(23).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink')).layoutWeight(1)
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 5 }) {
          SymbolGlyph(this.archived ? $r('sys.symbol.arrow_left') : $r('sys.symbol.archivebox'))
            .fontSize(16).fontColor([$r('app.color.accent')]).accessibilityLevel('no')
          Text(this.archived ? '返回文稿' : '已归档').fontSize(14).fontColor($r('app.color.accent'))
        }
      }.height(40).padding({ left: 10, right: 10 }).id('切换归档')
      .backgroundColor(Color.Transparent).onClick(() => this.showArchive())
      ToolIcon({ icon: $r('sys.symbol.xmark'), label: '关闭文稿库', tonal: true, action: () => this.close() })
    }.width('100%')
    Search({ value: this.query, placeholder: this.archived ? '搜索已归档文稿' : '搜索本地文稿' })
      .id('文稿搜索').height(42).width('100%').textFont({ size: 15 }).placeholderFont({ size: 15 })
      .borderRadius(22).backgroundColor($r('app.color.field'))
      .keyboardAppearance(KeyboardAppearance.IMMERSIVE).onChange((text: string) => this.query = text)
    if (!this.archived && !this.query) {
      Row({ space: 10 }) {
        this.templateCard('空白文稿', '', $r('sys.symbol.plus'), $r('app.color.accent'), $r('app.color.selection'))
        this.templateCard('课堂笔记', 'note.typ', $r('sys.symbol.book'), $r('app.color.cool'), $r('app.color.cool_fill'))
        this.templateCard('实验报告', 'report.typ', $r('sys.symbol.doc_text'), $r('app.color.lilac'),
          $r('app.color.lilac_fill'))
      }.width('100%')
    }
  }

  @Builder
  private draftRow(item: Draft) {
    Row({ space: 8 }) {
      Row({ space: 12 }) {
        SymbolGlyph(item.project ? $r('sys.symbol.folder') : $r('sys.symbol.doc_plaintext'))
          .fontSize(22).fontColor([item.project ? $r('app.color.cool') : $r('app.color.accent')])
          .accessibilityLevel('no')
        Column({ space: 4 }) {
          Text(item.label).fontSize(16).fontWeight(this.current === item.key ? FontWeight.Bold : FontWeight.Medium)
            .fontColor($r('app.color.ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.date.format(new Date(item.modified))).fontSize(12).fontColor($r('app.color.secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.layoutWeight(1).padding({ top: 12, bottom: 12 }).accessibilityGroup(true)
      .onClick(() => {
        if (this.archived) { this.archive(item); } else { this.open(item.key); }
      })
      if (this.current === item.key) {
        SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(21).fontColor([$r('app.color.accent')])
          .margin({ right: 14 }).accessibilityText('当前文稿')
      } else {
        Button(this.archived ? '恢复' : '归档').fontSize(13).height(40)
          .fontColor(this.archived ? $r('app.color.accent') : $r('app.color.secondary'))
          .backgroundColor(Color.Transparent).padding({ left: 12, right: 12 })
          .accessibilityDescription(item.label).onClick(() => this.archive(item))
      }
    }.padding({ left: 14, right: 4 }).width('100%')
  }

  @Builder
  private draftList() {
    if (this.filtered().length === 0) {
      Column({ space: 12 }) {
        SymbolGlyph(this.query ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.archivebox'))
          .fontSize(30).fontColor([$r('app.color.marker')])
        Text(this.query ? '找不到匹配的文稿' : (this.archived ? '还没有归档文稿' : '新建或导入第一份文稿'))
          .fontSize(15).fontColor($r('app.color.secondary'))
      }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
    } else {
      List() {
        ListItemGroup({ style: ListItemGroupStyle.CARD }) {
          ForEach(this.filtered(), (item: Draft) => {
            ListItem() {
              this.draftRow(item)
            }.backgroundColor(this.current === item.key ? $r('app.color.selection') : Color.Transparent)
          }, (item: Draft) => (this.archived ? 'a-' : 'd-') + item.key + item.modified)
        }.width('100%').margin(0).padding(0).backgroundColor($r('app.color.tile')).borderRadius(20).clip(true)
        .divider({ strokeWidth: 0.5, startMargin: 48, endMargin: 16, color: $r('app.color.rule') })
      }.layoutWeight(1).width('100%').id('本地文稿列表').borderRadius(20).clip(true)
    }
  }

  @Builder
  private footerArea() {
    if (!this.archived) {
      Row({ space: 12 }) {
        Button('工程 ZIP').id('导入工程').fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent')).backgroundColor($r('app.color.selection'))
          .height(44).layoutWeight(1).accessibilityDescription('导入含 main.typ 的工程')
          .onClick(() => this.open('project'))
        Button('导入 .typ').id('导入文稿').fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.on_action')).backgroundColor($r('app.color.action'))
          .height(44).layoutWeight(1).onClick(() => this.open('import'))
      }.width('100%')
    }
    if (!this.compact) {
      Text(this.archived ? '归档会保留原文，恢复后可继续编辑。' : '仅导入可信文件的副本。工程 ZIP 需包含 main.typ。')
        .textAlign(TextAlign.Center).width('100%').fontSize(12).fontColor($r('app.color.secondary'))
    }
  }

  build() {
    Column({ space: this.compact ? 8 : 14 }) {
      this.headerArea()
      this.draftList()
      this.footerArea()
    }.width('100%').height('100%').enabled(!this.locked)
    .padding({ left: 16, right: 16, top: this.compact ? 8 : 10, bottom: this.compact ? 30 : 24 })
    .onAreaChange((_old: Area, area: Area) => {
      this.compact = Number(area.height) < 510;
    })
  }
}
