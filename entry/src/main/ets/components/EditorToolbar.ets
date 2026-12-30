import { LengthMetrics } from '@kit.ArkUI';
import { Suggestion } from '../model/Typesetter';
import { FallbackDock } from './Surfaces';
import { ToolIcon } from './ToolIcon';

@Component
export struct CompletionBar {
  @Link suggestions: Suggestion[];
  accept: (item: Suggestion) => void = () => {};

  build() {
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
}

interface ToolbarOptions {
  canUndo: boolean;
  canRedo: boolean;
  completing: boolean;
  undo: (redo: boolean) => void;
  complete: () => void;
  insert: (prefix: string, suffix: string) => void;
}

const fallbackDock: FallbackDock = new FallbackDock();

@Builder
function snippet(options: ToolbarOptions, label: string, name: string, before: string, after: string = '') {
  Button(label, { type: ButtonType.Capsule }).fontSize(15).fontFamily('monospace').height(40)
    .fontColor($r('app.color.ink')).backgroundColor(Color.Transparent)
    .id('插入' + name).accessibilityText('插入' + name)
    .constraintSize({ minWidth: 40 }).padding({ left: 9, right: 9 }).onClick(() => options.insert(before, after))
}

@Builder
export function EditorToolbar($$: ToolbarOptions) {
  Row() {
    ToolIcon({ icon: $r('sys.symbol.undo'), label: '撤销', active: $$.canUndo, action: () => $$.undo(false) })
    ToolIcon({ icon: $r('sys.symbol.redo'), label: '重做', active: $$.canRedo, action: () => $$.undo(true) })
    Divider().vertical(true).height(18).color($r('app.color.rule')).margin({ left: 2, right: 8 })
    Scroll() {
      Row({ space: 2 }) {
        Button($$.completing ? '…' : '补全').fontSize(14).height(36).id('代码补全')
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
          .backgroundColor($r('app.color.selection')).padding({ left: 13, right: 13 })
          .enabled(!$$.completing).onClick(() => $$.complete())
        snippet($$, 'H₁', '一级标题', '= ')
        snippet($$, 'H₂', '二级标题', '== ')
        snippet($$, '$ $', '数学公式', '$ ', ' $')
        snippet($$, '*', '粗体', '*', '*')
        snippet($$, '#', '井号', '#')
        snippet($$, '[ ]', '方括号', '[', ']')
        snippet($$, '( )', '圆括号', '(', ')')
        snippet($$, '→', '两个空格', '  ')
        snippet($$, '列表', '列表项', '- ')
        snippet($$, '分页', '分页符', '\n#pagebreak()\n')
      }
    }.layoutWeight(1).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    .align(Alignment.Start).fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(12) })
    .id('快捷输入')
  }.id('编辑工具栏').width('100%').height(50)
  .padding({ left: 8, right: 10 }).attributeModifier(fallbackDock)
}
