import { TitleLight } from './Surfaces';

export interface ToolOptions {
  icon: Resource;
  label: string;
  active?: boolean;
  selected?: boolean;
  title?: boolean;
  tonal?: boolean;
  action: () => void;
}

@Builder
export function ToolIcon(options: ToolOptions) {
  if (options.title) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(options.icon).fontSize(20).fontWeight(FontWeight.Medium)
        .fontColor([options.selected ? $r('app.color.accent') : $r('sys.color.icon_primary')])
    }.width(42).height(42).padding(0).id(options.label).buttonStyle(ButtonStyleMode.NORMAL)
    .attributeModifier(new TitleLight()).enabled(options.active !== false)
    .accessibilityText(options.label).onClick(() => options.action())
  } else {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(options.icon).fontSize(18).fontWeight(FontWeight.Medium)
        .fontColor([options.selected ? $r('app.color.accent') : $r('app.color.ink')])
    }.width(40).height(40).padding(0).id(options.label)
    .enabled(options.active !== false)
    .backgroundColor(options.tonal ? $r('app.color.field') : Color.Transparent)
    .accessibilityText(options.label).onClick(() => options.action())
  }
}
