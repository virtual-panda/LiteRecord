import {
  CARD_RADIUS,
  QUICK_CARD_HEIGHT,
  QUICK_CARD_PADDING
} from './LayoutConstants';
import { SettingsIcon } from './SettingsIcon';

/**
 * 首页卡片流里的单张卡片。
 *
 * 与 {@link SettingsRow} 的分工：
 * - `SettingsRow` 是「一行一个设置」的列表形态，横向塞得下标题、副标题、当前值和箭头；
 * - 本组件是「一格一个设置」的网格形态，纵向用两行（图标 + 值 / 标题）换横向空间，
 *   所以**没有副标题**——网格卡片宽度不够，副标题只会被省略号吃掉。
 *
 * 两种形态共用一套外壳，靠 `isToggle` 切换右侧控件：
 * 值卡右侧显示当前值（大字，卡片的主角），开关卡右侧显示 Toggle。
 *
 * 开关卡整卡**不可点**：跟 SettingsToggleRow 同一条原则——整卡点击与拨开关是两个动作，
 * 混在一起必然误触，所以只有 Toggle 自身响应。
 *
 * `pending`（录制中被改过）：卡片保持可点、可改，只是把值染成提示色，
 * 并在标题右侧加一行小字「下次生效」。**不做置灰**——录制中调参数是为了下一次录制，
 * 禁掉只会挡路；不提示又会让用户误以为这一路正在生效。
 */
@ComponentV2
export struct QuickCard {
  @Require
  @Param icon: Resource;
  /** 语义色，取自 app.color.tint_* */
  @Require
  @Param tint: ResourceColor;
  @Require
  @Param title: ResourceStr;
  /** 当前值文案；开关卡与跳转卡不需要传 */
  @Param value: string = '';
  /** 是否为开关卡 */
  @Param isToggle: boolean = false;
  @Param isOn: boolean = false;
  /** 无当前值、只表示「点进去」的卡片（日志、源码、触摸点引导） */
  @Param showChevron: boolean = false;
  /** 录制中被改过：值染成提示色，并显示「下次生效」 */
  @Param pending: boolean = false;
  @Event onCardClick: () => void = () => {
  };
  @Event onToggle: (value: boolean) => void = (value: boolean) => {
  };

  /**
   * 值字号按长度降级。
   *
   * 卡片内容宽约 140vp，19 号字只够放 7 个字符；
   * `1920 × 1080` 这种就得降到 14，否则一定会被省略号切掉尾巴。
   * 之所以不统一用小字号：多数值（30 fps、相册、AVC）本来就短，
   * 统一下调会让卡片失去「一眼看到当前配置」的作用。
   */
  private valueFontSize(): number {
    const len: number = this.value.length;
    if (len <= 7) {
      return 19;
    }
    if (len <= 10) {
      return 16;
    }
    return 14;
  }

  private valueColor(): ResourceColor {
    if (this.pending) {
      return $r('app.color.pending_hint');
    }
    return $r('sys.color.ohos_id_color_text_primary');
  }

  @Builder
  buildValueArea() {
    if (this.isToggle) {
      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor($r('sys.color.ohos_id_color_emphasize'))
        .onChange((value: boolean): void => {
          this.onToggle(value);
        })
    } else if (this.showChevron) {
      Image($r('app.media.icon_more'))
        .width(16)
        .height(16)
        .fillColor($r('sys.color.ohos_id_color_text_tertiary'))
    } else if (this.value.length > 0) {
      Text(this.value)
        .fontSize(this.valueFontSize())
        .fontWeight(FontWeight.Medium)
        .fontColor(this.valueColor())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
        .layoutWeight(1)
        .margin({ left: 8 })
    }
  }

  @Builder
  buildFooter() {
    Row({ space: 6 }) {
      Text(this.title)
        .fontSize(13)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.pending) {
        Text($r('app.string.index_pending_hint'))
          .fontSize(10)
          .fontColor($r('app.color.pending_hint'))
          .maxLines(1)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Row() {
        SettingsIcon({ icon: this.icon, tint: this.tint })

        Blank()

        this.buildValueArea()
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Blank()

      this.buildFooter()
    }
    .width('100%')
    .height(QUICK_CARD_HEIGHT)
    .padding(QUICK_CARD_PADDING)
    .backgroundColor($r('app.color.settings_card_bg'))
    .borderRadius(CARD_RADIUS)
    // 开关卡不绑整卡点击：否则点卡片空白处也会拨开关，跟 SettingsToggleRow 的约定不一致
    .onClick(() => {
      if (this.isToggle) {
        return;
      }
      this.onCardClick();
    })
  }
}
