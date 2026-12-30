import { CodeViewController, CodeViewIntegration, SyntaxRule } from '@hxa-atpc/autocompletecodeview';
import { EditorPort } from '../model/EditorSession';

// Bound the number of RichEditor spans. Large files keep native text input
// but bypass the full-document regular expression and span refresh.
function plainMode(text: string): boolean {
  if (text.length > 12000) {
    return true;
  }
  const marker = /[#=$*\x60\n]/g;
  let count = 0;
  while (marker.test(text)) {
    if (++count > 400) {
      return true;
    }
  }
  return false;
}

@Component
export struct SourcePane {
  initial: string = '';
  port: EditorPort = new EditorPort();
  changed: (value: string) => void = () => {};
  private rich: RichEditorController = new RichEditorController();
  private area: TextAreaController | undefined = undefined;
  private code: CodeViewController = new CodeViewController();
  private syntax: CodeViewIntegration = new CodeViewIntegration(this.code, null);
  private setting: boolean = false;
  private timer: number = -1;
  @State private simple: boolean = false;
  @State private plainText: string = '';

  aboutToAppear(): void {
    this.port.start = 0;
    this.port.end = 0;
    this.simple = plainMode(this.initial);
    if (canIUse('SystemCapability.ArkUI.ArkUI.Full')) {
      this.area = new TextAreaController();
    }
    if (this.simple) {
      this.plainText = this.initial;
    }
    this.port.select = (start: number, end: number) => this.select(start, end);
    this.port.replace = (value: string) => this.setSource(value);
    this.code.appearance.fontSize = 15;
    this.syntax.setTextColor($r('app.color.ink'));
    this.syntax.setTypeface('monospace');
    const rules: SyntaxRule[] = [
      { regex: /^=+\s+.+$/gm, color: $r('app.color.accent') },
      { regex: /#[a-zA-Z_][\w-]*/g, color: $r('app.color.control') },
      { regex: /"[^"\n]*"/g, color: $r('app.color.string_literal') },
      { regex: /\$[^$\n]+\$/g, color: $r('app.color.math') },
      { regex: /\/\/[^\n]*/g, color: $r('app.color.secondary') }
    ];
    this.syntax.setSyntaxRules(rules);
    this.syntax.setUpdateDelayTime(200);
  }

  aboutToDisappear(): void {
    clearTimeout(this.timer);
    this.code.destroy();
    this.port.select = () => {};
    this.port.replace = () => {};
  }

  private setSource(text: string): void {
    if (this.simple || plainMode(text)) {
      if (!this.simple) {
        this.syntax.cancelHighlighterRender();
      }
      this.plainText = text;
      this.simple = true;
      return;
    }
    this.setting = true;
    try {
      this.syntax.cancelHighlighterRender();
      this.code.setText(text);
      this.syntax.reHighlightSyntax();
    } finally {
      this.setting = false;
    }
  }

  private select(start: number, end: number): void {
    clearTimeout(this.timer);
    this.port.start = start;
    this.port.end = end;
    this.timer = setTimeout(() => {
      this.getUIContext().getFocusController().requestFocus(this.simple ? 'plainSource' : 'source');
      if (this.simple) {
        if (start === end) {
          this.area?.caretPosition(start);
        } else {
          this.area?.setTextSelection(start, end, { menuPolicy: MenuPolicy.HIDE });
        }
      } else if (start === end) {
        this.rich.setCaretOffset(start);
      } else {
        this.rich.setSelection(start, end, { menuPolicy: MenuPolicy.HIDE });
      }
    }, 32);
  }

  private readCommitted(): void {
    if (this.setting || this.simple || !this.code.isModified()) {
      return;
    }
    // onDidChange covers paste, selection replacement, cut and native undo,
    // which are not all IME commits. Style-only updates do not edit the source.
    let text = '';
    for (const item of this.rich.getSpans()) {
      const value = (item as RichEditorTextSpanResult).value;
      if (typeof value === 'string') {
        text += value;
      }
    }
    if (text === this.code.getText()) {
      return;
    }
    this.code.setTextSnapshot(text);
    this.changed(text);
    if (plainMode(text)) {
      this.syntax.cancelHighlighterRender();
      const caret = Math.max(0, this.rich.getCaretOffset());
      this.simple = true;
      this.plainText = text;
      this.select(caret, caret);
    } else {
      this.syntax.highlighter.scheduleDelayedRehighlight();
    }
  }

  build() {
    Column() {
      if (this.simple) {
        TextArea({ text: this.plainText, controller: this.area, placeholder: '开始写作…' })
          .id('plainSource').width('100%').height('100%').padding({ top: 16, left: 16, right: 16, bottom: 22 })
          .keyboardAppearance(KeyboardAppearance.IMMERSIVE)
          .fontFamily('monospace').fontSize(15).lineHeight(23).borderRadius(0)
          .fontColor($r('app.color.ink')).backgroundColor($r('app.color.paper'))
          .caretColor($r('app.color.accent')).enableAutoFill(false)
          .onTextSelectionChange((a: number, b: number) => {
            this.port.start = a;
            this.port.end = b;
          })
          .onChange((value: string) => {
            if (value !== this.plainText) {
              this.plainText = value;
              this.changed(value);
            }
          })
      } else {
        RichEditor({ controller: this.rich })
          .id('source').width('100%').height('100%')
          .keyboardAppearance(KeyboardAppearance.IMMERSIVE)
          .padding({ top: 16, bottom: 22, left: 16, right: 16 })
          .backgroundColor($r('app.color.paper')).caretColor($r('app.color.accent'))
          .placeholder('开始写作…', { fontColor: $r('app.color.secondary') })
          .onReady(() => {
            this.setting = true;
            this.code.bindEditor(this.rich, null);
            this.setSource(this.initial);
            this.rich.setCaretOffset(0);
          })
          .onDidChange(() => this.readCommitted())
          .onSelectionChange((range: RichEditorRange) => {
            if (!this.setting && range.start !== undefined && range.end !== undefined && range.start >= 0) {
              this.port.start = range.start;
              this.port.end = range.end;
            }
          })
      }
    }.width('100%').height('100%')
  }
}
