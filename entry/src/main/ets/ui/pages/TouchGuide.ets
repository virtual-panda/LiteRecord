import { SafeAreaState } from '../../common/SafeAreaState';

/**
 * 「如何显示触摸位置」引导页。
 *
 * OHOS 不支持应用开关触摸点显示：触摸位置由系统在「开发者选项」中绘制，
 * 录屏时也由系统决定是否叠加，应用只能把用户引导过去，因此单独设一页。
 *
 * 引导内容为文字步骤，示意图留待后续补充。
 * 状态管理 V2：本页没有可变状态，只做展示。
 */
@Entry
@ComponentV2
struct TouchGuide {
  /** 四向安全区（px），来自 EntryAbility 的实时测量；@Trace 变化会自动刷新本页 */
  @Local safeArea: SafeAreaState = SafeAreaState.connect();

  private safeTopVp(): number {
    return this.getUIContext().px2vp(this.safeArea.top);
  }

  private safeLeftVp(): number {
    return this.getUIContext().px2vp(this.safeArea.left);
  }

  private safeRightVp(): number {
    return this.getUIContext().px2vp(this.safeArea.right);
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景层单独越过上下安全区：窗口是全屏的，系统栏透明浮在页面之上，
      // 不铺满的话顶部状态栏与底部导航条会各露出一条异色。
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.settings_page_bg'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        this.buildNavBar()

        // 正文区：显示开启「显示触摸」的操作步骤
        Scroll() {
          Column() {
            Text($r('app.string.index_touch_guide_steps'))
              .width('100%')
              .fontSize(16)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
              .lineHeight(26)
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: 24, bottom: 24 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.Top)
      }
      .width('100%')
      .height('100%')
      // 与设置页一致：内容整体延伸，让正文能滚到导航条下方；
      // 顶部由导航栏自己 padding 让出状态栏
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .width('100%')
    .height('100%')
  }

  /** 标题栏：返回键 + 居中标题 */
  @Builder
  buildNavBar() {
    Row() {
      Row() {
        Image($r('app.media.icon_more'))
          .width(18)
          .height(18)
          .fillColor($r('sys.color.ohos_id_color_text_primary'))
          // 复用的 icon_more 是右箭头，旋转 180° 作为返回键
          .rotate({ angle: 180 })
      }
      .width(40)
      .height(40)
      .justifyContent(FlexAlign.Center)
      .borderRadius(20)
      .onClick(() => {
        this.back();
      })

      Text($r('app.string.index_touch_guide_title'))
        .fontSize(19)
        .fontWeight(FontWeight.Medium)
        .layoutWeight(1)
        .textAlign(TextAlign.Center)

      // 与返回键等宽的占位，保证标题居中
      Row()
        .width(40)
        .height(40)
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    // 内容层已延伸到状态栏下方，标题栏自己让出来（横屏时连左右挖孔一起让）
    .padding({
      left: 8 + this.safeLeftVp(),
      right: 8 + this.safeRightVp(),
      top: this.safeTopVp()
    })
    .alignItems(VerticalAlign.Center)
  }

  private back(): void {
    this.getUIContext().getRouter().back()
  }
}
