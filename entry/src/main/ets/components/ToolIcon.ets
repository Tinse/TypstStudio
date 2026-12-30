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
export function ToolIcon($$: ToolOptions) {
  if ($$.title) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($$.icon).fontSize(20).fontWeight(FontWeight.Medium)
        .fontColor([$$.selected ? $r('app.color.accent') : $r('sys.color.icon_primary')])
    }.width(42).height(42).padding(0).id($$.label).buttonStyle(ButtonStyleMode.NORMAL)
    .attributeModifier(new TitleLight()).enabled($$.active !== false)
    .accessibilityText($$.label).onClick(() => $$.action())
  } else {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($$.icon).fontSize(18).fontWeight(FontWeight.Medium)
        .fontColor([$$.selected ? $r('app.color.accent') : $r('app.color.ink')])
    }.width(40).height(40).padding(0).id($$.label)
    .enabled($$.active !== false)
    .backgroundColor($$.tonal ? $r('app.color.field') : Color.Transparent)
    .accessibilityText($$.label).onClick(() => $$.action())
  }
}
