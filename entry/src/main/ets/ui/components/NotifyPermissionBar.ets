import { common } from '@kit.AbilityKit';
import { NotificationPermission } from '../../common/NotificationPermission';
import { CARD_RADIUS, NOTIFY_BAR_HEIGHT, QUICK_CARD_GAP } from './LayoutConstants';

/** 提示条左侧内边距（vp） */
const BAR_PADDING_LEFT: number = 12;
/** 提示条右侧内边距（vp）：比左侧小，抵消关闭按钮命中区自带的留白 */
const BAR_PADDING_RIGHT: number = 4;
/** 图标与文字的间距（vp） */
const BAR_ITEM_GAP: number = 8;
/** 提示条里的图标边长（vp） */
const BAR_GLYPH_SIZE: number = 16;

/**
 * 卡片流顶部的「开启通知权限」提示条。
 *
 * 只在**未授权**时出现，横跨一整行（两张卡片的宽度），
 * 高度是卡片高的三分之一——它是一条提示，不是一张卡片，不该占一格。
 *
 * 两种点击是两个动作，不能混：
 * - 点条本身 = 申请授权（系统弹窗必须由真实点击触发）；
 * - 点 X = 永久关掉这条提示，以后不再出现。
 *
 * 状态自己管：授权结果与「是否已关闭」都落盘（见 {@link NotificationPermission}），
 * 页面只需要把它摆在卡片流顶部。
 */
@ComponentV2
export struct NotifyPermissionBar {
  @Local visible: boolean = false;

  aboutToAppear(): void {
    this.refresh();
  }

  private hostContext(): common.Context | undefined {
    try {
      return this.getUIContext().getHostContext();
    } catch (error) {
      return undefined;
    }
  }

  /** 未授权且没被关掉过才出现 */
  private async refresh(): Promise<void> {
    const context: common.Context | undefined = this.hostContext();
    if (context === undefined) {
      return;
    }
    const dismissed: boolean = await NotificationPermission.isBannerDismissed(context);
    if (dismissed) {
      this.visible = false;
      return;
    }
    this.visible = !(await NotificationPermission.isGranted());
  }

  private async onBarClick(): Promise<void> {
    const context: common.Context | undefined = this.hostContext();
    if (context === undefined) {
      return;
    }
    const granted: boolean = await NotificationPermission.request(context as common.UIAbilityContext);
    if (granted) {
      this.visible = false;
    }
  }

  private async onCloseClick(): Promise<void> {
    // 先收界面再落盘：落盘失败最多是下次启动又出现一次，界面卡住更糟
    this.visible = false;
    const context: common.Context | undefined = this.hostContext();
    if (context === undefined) {
      return;
    }
    await NotificationPermission.dismissBanner(context);
  }

  build() {
    if (this.visible) {
      Row({ space: BAR_ITEM_GAP }) {
        Image($r('app.media.icon_info'))
          .width(BAR_GLYPH_SIZE)
          .height(BAR_GLYPH_SIZE)
          .fillColor($r('sys.color.ohos_id_color_warning'))

        Text($r('app.string.notify_permission_bar_text'))
          .fontSize(12)
          .fontColor($r('sys.color.ohos_id_color_text_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        // 关闭按钮的命中区给固定边长：16vp 的图标本身太小，拇指按不准。
        // 不能写 height('100%')——父容器没有显式高度时，百分比会把整条撑满剩余空间。
        Row() {
          Image($r('app.media.icon_close'))
            .width(BAR_GLYPH_SIZE)
            .height(BAR_GLYPH_SIZE)
            .fillColor($r('sys.color.ohos_id_color_text_secondary'))
        }
        .width(NOTIFY_BAR_HEIGHT)
        .height(NOTIFY_BAR_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .accessibilityText($r('app.string.notify_permission_bar_close'))
        .onClick(() => {
          this.onCloseClick();
        })
      }
      .width('100%')
      // 一行放得下就是三分之一张卡片高；文案折行时往上长，不截断
      .constraintSize({ minHeight: NOTIFY_BAR_HEIGHT })
      .alignItems(VerticalAlign.Center)
      .padding({ left: BAR_PADDING_LEFT, right: BAR_PADDING_RIGHT })
      .backgroundColor($r('app.color.notify_bar_bg'))
      .borderRadius(CARD_RADIUS)
      .margin({ bottom: QUICK_CARD_GAP })
      .onClick(() => {
        this.onBarClick();
      })
    }
  }
}
