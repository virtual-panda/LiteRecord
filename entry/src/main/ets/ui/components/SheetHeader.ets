/**
 * 弹层标题栏：左标题 + 右侧动作文字。
 *
 * 弹层改为全屏尺寸后标题是一屏里最高层级的信息，因此字号提到 20fp、
 * 与内容之间留足呼吸空间；右侧动作按钮放大点击热区，但用负外边距
 * 抵消内边距，保证文字仍然视觉贴右。
 *
 * 只有需要「改完再关」的弹层（两个码率）才给动作按钮；
 * 从固定列表里选一项的弹层选中即关闭，不需要额外按钮。
 */
@ComponentV2
export struct SheetHeader {
  @Require
  @Param title: ResourceStr;
  /** 右侧动作文案，不传则不显示按钮 */
  @Param actionText: ResourceStr | undefined = undefined;
  @Event onAction: () => void = () => {
  };

  build() {
    Row() {
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.actionText !== undefined) {
        Text(this.actionText)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.ohos_id_color_emphasize'))
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .margin({ right: -10 })
          .onClick(() => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: 20, right: 20, top: 10, bottom: 16 })
  }
}
