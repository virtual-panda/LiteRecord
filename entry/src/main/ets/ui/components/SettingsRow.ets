import { ROW_ICON_GAP, ROW_MIN_HEIGHT, ROW_PADDING_H, ROW_PADDING_V } from './LayoutConstants';
import { SettingsIcon } from './SettingsIcon';

/**
 * 设置行（可点击 / 只展示当前值）。
 *
 * 结构对齐原型：左侧多彩圆角色块图标 + 主标题/副标题，右侧当前值 + 箭头。
 * 尺寸与内边距全部走 LayoutConstants，新增一项设置只需要传几个参数。
 *
 * 注意：可变状态不放在这里。本组件只接「当前值」（value）和点击回调，
 * 值的真值源在 SettingsViewModel 里，由调用方传进来。
 *
 * 按压反馈只给可点击的行（以 showChevron 判定）：说明行没有动作，
 * 给它闪一下底色反而会误导用户。
 */
@ComponentV2
export struct SettingsRow {
  @Require
  @Param icon: Resource;
  /** 语义色，取自 app.color.tint_* */
  @Require
  @Param tint: ResourceColor;
  @Require
  @Param title: ResourceStr;
  /** 副标题，不需要时不传 */
  @Param subtitle: ResourceStr | undefined = undefined;
  /** 右侧当前值文案，不需要时不传 */
  @Param value: ResourceStr | undefined = undefined;
  /** 是否显示行尾箭头（纯说明行不显示） */
  @Param showChevron: boolean = false;
  @Event onRowClick: () => void = () => {
  };

  @Local pressed: boolean = false;

  @Builder
  buildLeading() {
    Row({ space: ROW_ICON_GAP }) {
      SettingsIcon({ icon: this.icon, tint: this.tint })

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(15)
          .width('100%')

        if (this.subtitle !== undefined) {
          Text(this.subtitle)
            .fontSize(12)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
            .lineHeight(17)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Row({ space: 8 }) {
      this.buildLeading()

      if (this.value !== undefined) {
        Text(this.value)
          .fontSize(14)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 150 })
      }

      if (this.showChevron) {
        Image($r('app.media.icon_more'))
          .width(16)
          .height(16)
          .fillColor($r('sys.color.ohos_id_color_text_tertiary'))
      }
    }
    .width('100%')
    .constraintSize({ minHeight: ROW_MIN_HEIGHT })
    .padding({ left: ROW_PADDING_H, right: ROW_PADDING_H, top: ROW_PADDING_V, bottom: ROW_PADDING_V })
    .backgroundColor(this.pressed ? $r('app.color.settings_row_pressed') : Color.Transparent)
    .onTouch((event: TouchEvent) => {
      if (!this.showChevron) {
        return;
      }
      this.pressed = event.type === TouchType.Down;
    })
    .onClick(() => {
      this.pressed = false;
      this.onRowClick();
    })
  }
}

/**
 * 开关行：图标 + 主标题（+ 副标题） + 右侧 Toggle。
 *
 * 与 SettingsRow 分开而不是用参数切换形态，是因为开关行的点击语义不同——
 * 整行点击不应该误触开关，只有 Toggle 自身响应，因此也不做整行按压反馈。
 */
@ComponentV2
export struct SettingsToggleRow {
  @Require
  @Param icon: Resource;
  /** 语义色，取自 app.color.tint_* */
  @Require
  @Param tint: ResourceColor;
  @Require
  @Param title: ResourceStr;
  @Param subtitle: ResourceStr | undefined = undefined;
  @Param isOn: boolean = false;
  @Event onToggle: (value: boolean) => void = (value: boolean) => {
  };

  @Builder
  buildLeading() {
    Row({ space: ROW_ICON_GAP }) {
      SettingsIcon({ icon: this.icon, tint: this.tint })

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(15)
          .width('100%')

        if (this.subtitle !== undefined) {
          Text(this.subtitle)
            .fontSize(12)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))
            .lineHeight(17)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Row() {
      this.buildLeading()

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor($r('sys.color.ohos_id_color_emphasize'))
        .onChange((value: boolean) => {
          this.onToggle(value);
        })
    }
    .width('100%')
    .constraintSize({ minHeight: ROW_MIN_HEIGHT })
    .padding({ left: ROW_PADDING_H, right: ROW_PADDING_H, top: ROW_PADDING_V, bottom: ROW_PADDING_V })
  }
}
