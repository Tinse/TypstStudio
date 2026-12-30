import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

// Navigation content and TabContent must not paint another opaque layer over
// the system material. Build the three materials once for the whole editor.
class StudioSurfaces {
  supported: boolean = false;
  button?: uiMaterial.ImmersiveMaterial;
  bar?: uiMaterial.ImmersiveMaterial;
  panel?: uiMaterial.ImmersiveMaterial;
  private checked: boolean = false;

  prepare(): void {
    if (this.checked) {
      return;
    }
    this.checked = true;
    if (deviceInfo.apiAvailable('26.0.0') && canIUse('SystemCapability.ArkUI.ArkUI.Full')) {
      try {
        const info = uiMaterial.getMaterialInfo();
        const supported = uiMaterial.isImmersiveMaterialSupported();
        console.info('StudioLight state=' + info.state + ' supported=' + supported +
          ' level=' + uiMaterial.getGlobalMaterialLevel());
        if (!supported || info.state === uiMaterial.MaterialState.DISABLE) {
          return;
        }
        this.button = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THIN, colorInvert: true, interactive: true, lightEffect: {}
        });
        this.bar = new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.REGULAR, lightEffect: {}
        });
        this.panel = new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THICK });
        this.supported = true;
      } catch (e) {
        console.warn('StudioLight using the standard theme');
      }
    }
  }

  // Keep apiAvailable as its own guard: the 26.0.0 checker cannot
  // narrow systemMaterial availability inside a compound condition.
  private applyPanel(options: SheetOptions | MenuOptions): boolean {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.supported) {
        options.systemMaterial = this.panel;
        return true;
      }
    }
    return false;
  }

  // Keep this name distinct from any @Builder. ArkUI wraps calls to a
  // same-named builder as content, dropping the actual sheet options.
  panelOptions(height: Length, wide: boolean, onDisappear?: () => void): SheetOptions {
    const options: SheetOptions = {
      showClose: false, onDisappear: onDisappear, preferType: wide ? SheetType.SIDE : SheetType.BOTTOM,
      maskColor: $r('app.color.scrim')
    };
    if (!wide) {
      options.dragBar = true;
      options.detents = [height, SheetSize.LARGE];
    }
    if (!this.applyPanel(options)) {
      options.backgroundColor = $r('app.color.chrome');
    }
    return options;
  }

  menu(): MenuOptions {
    const options: MenuOptions = { placement: Placement.BottomRight };
    this.applyPanel(options);
    return options;
  }
}

export const studioSurfaces = new StudioSurfaces();

// Attach only inside the system Navigation title, never to buttons in the document.
export class TitleLight implements AttributeModifier<ButtonAttribute> {
  applyNormalAttribute(button: ButtonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (studioSurfaces.supported) {
        button.systemMaterial(studioSurfaces.button);
        return;
      }
    }
    button.backgroundColor($r('app.color.glass'))
      .shadow({ radius: 9, offsetY: 2, color: $r('app.color.shadow') });
  }
}

export class DockLight implements AttributeModifier<TabsAttribute> {
  applyNormalAttribute(tabs: TabsAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (studioSurfaces.supported) {
        tabs.barFloatingStyle({
          barSideMargin: 14, barBottomMargin: 6,
          maskHeight: 84, maskColor: $r('app.color.light_mask'), systemMaterial: studioSurfaces.bar
        });
        return;
      }
    }
    tabs.barBackgroundBlurStyle(BlurStyle.NONE).barBackgroundColor(Color.Transparent);
  }
}

export class FallbackDock implements AttributeModifier<RowAttribute> {
  applyNormalAttribute(row: RowAttribute): void {
    if (!studioSurfaces.supported) {
      row.borderRadius(26).backgroundColor($r('app.color.chrome'))
        .border({ width: 0.5, color: $r('app.color.rule'), radius: 26 })
        .shadow({ radius: 12, color: $r('app.color.shadow'), offsetY: 3 });
    }
  }
}

// A single toolbar in a default floating tab would be only 168 vp wide.
export function dockWidth(width: number): number {
  return Math.min(564, Math.max(1, width - (width < 360 ? 16 : 28)));
}

// Expand the nodes that actually draw the colors. The controls remain
// in the system safe area, including when the input method is visible.
@Builder
export function LightCanvas() {
  Stack({ alignContent: Alignment.Top }) {
    Column().width('100%').height('100%').backgroundColor($r('app.color.canvas'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    Column().width('100%').height(214)
      .linearGradient({ direction: GradientDirection.Right,
        colors: [[$r('app.color.jade'), 0], [$r('app.color.haze'), 0.55], [$r('app.color.sky'), 1]] })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
    Column().width('100%').height(214)
      .linearGradient({ direction: GradientDirection.Bottom,
        colors: [[$r('app.color.fade'), 0.16], [$r('app.color.canvas'), 1]] })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
}
