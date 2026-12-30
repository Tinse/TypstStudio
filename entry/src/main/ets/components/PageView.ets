import { image } from '@kit.ImageKit';
import { DockLight, dockWidth, FallbackDock } from './Surfaces';
import { ToolIcon } from './ToolIcon';

@Component
export struct PageView {
  @Prop @Watch('resetPosition') page: number = 1;
  @Prop count: number = 0;
  @Prop ratio: number = 0.707;
  @Prop busy: boolean = false;
  @Prop invalid: boolean = false;
  @Link pixels: image.PixelMap | undefined;
  navigate: (page: number, zoom: number) => void = () => {};
  decoded: (page: number) => void = () => {};
  locate: (x: number, y: number) => void = () => {};
  @State private widthVp: number = 320;
  @Prop zoom: number = 1;
  private dock: DockLight = new DockLight();
  private fallbackDock: FallbackDock = new FallbackDock();
  private scroll: Scroller = new Scroller();

  private resize(level: number): void {
    if (level !== this.zoom) {
      this.navigate(this.page, level);
    }
  }

  private resetPosition(): void {
    if (this.pixels) {
      this.scroll.scrollTo({ xOffset: 0, yOffset: 0 });
    }
  }

  private turn(delta: number): void {
    this.navigate(this.page + delta, this.zoom);
  }

  @Builder
  private pageActions() {
    Row() {
      ToolIcon({ icon: $r('sys.symbol.chevron_left'), label: '上一页',
        active: this.page > 1 && !this.invalid && !this.busy, action: () => this.turn(-1) })
      Text((this.count ? this.page : 0) + ' / ' + this.count).fontSize(14).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink')).margin({ left: 3, right: 3 }).id('当前页')
      ToolIcon({ icon: $r('sys.symbol.chevron_right'), label: '下一页',
        active: this.page < this.count && !this.invalid && !this.busy, action: () => this.turn(1) })
      Blank()
      ToolIcon({ icon: $r('sys.symbol.minus'), label: '缩小', active: this.zoom > 1,
        action: () => this.resize(this.zoom - 0.5) })
      Text(this.zoom === 1 ? '适宽' : Math.round(100 * this.zoom) + '%')
        .fontSize(14).fontColor($r('app.color.accent')).textAlign(TextAlign.Center).width(52).height(40)
        .id('适宽').accessibilityDescription('恢复为适宽比例')
        .onClick(() => this.resize(1))
      ToolIcon({ icon: $r('sys.symbol.plus'), label: '放大', active: this.zoom < 3,
        action: () => this.resize(this.zoom + 0.5) })
    }.padding({ left: 8, right: 8 }).height(50).id('预览工具栏')
    .width('100%').attributeModifier(this.fallbackDock)
  }

  build() {
    Tabs({ barPosition: BarPosition.End }) {
      TabContent() {
        Stack({ alignContent: Alignment.Top }) {
          if (this.pixels) {
            Scroll(this.scroll) {
              Column() {
                Image(this.pixels)
                  .id('预览页面')
                  .width((this.widthVp - 24) * this.zoom)
                  .height((this.widthVp - 24) * this.zoom / this.ratio)
                  .objectFit(ImageFit.Contain).backgroundColor(Color.White)
                  .onComplete((event) => {
                    if (event?.loadingStatus === 1) {
                      this.decoded(this.page);
                    }
                  })
                  .borderRadius(6).shadow({ radius: 12, color: $r('app.color.shadow'), offsetY: 4 })
                  .accessibilityText('第 ' + this.page + ' 页')
                  .gesture(GestureGroup(GestureMode.Exclusive,
                    LongPressGesture({ duration: 450 }).onAction((event: GestureEvent) => {
                      const finger = event.fingerList[0];
                      const width = (this.widthVp - 24) * this.zoom;
                      if (finger && width > 0) {
                        this.locate(finger.localX / width, finger.localY * this.ratio / width);
                      }
                    }),
                    TapGesture({ count: 2 }).onAction(() => this.resize(this.zoom === 1 ? 2 : 1))
                  ))
              }.padding({ top: 10, left: 12, right: 12, bottom: 70 })
            }.width('100%').height('100%').scrollable(ScrollDirection.FREE)
            .align(Alignment.TopStart).scrollBar(BarState.Auto)
            if (this.invalid) {
              Text('上一次成功的预览').fontSize(12).fontColor($r('app.color.error'))
                .backgroundColor($r('app.color.danger_fill')).borderRadius(18)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 }).margin({ top: 10 })
            }
          } else {
            Column({ space: 12 }) {
              if (this.busy) {
                LoadingProgress().width(30).height(30).color($r('app.color.accent'))
              }
              Text(this.invalid ? '修正错误后即可预览' : '正在排版…')
                .fontSize(14).fontColor($r('app.color.secondary'))
            }.justifyContent(FlexAlign.Center).height('100%')
          }
        }.height('100%').width('100%').clip(true)
        .onAreaChange((_old: Area, area: Area) => {
          if (Number(area.width) > 80) {
            this.widthVp = Number(area.width);
          }
        })
      }.tabBar(this.pageActions())
    }.vertical(false).barOverlap(true).barHeight(50).scrollable(false).animationDuration(0)
    .barWidth(dockWidth(this.widthVp)).attributeModifier(this.dock).width('100%').height('100%')
  }
}
