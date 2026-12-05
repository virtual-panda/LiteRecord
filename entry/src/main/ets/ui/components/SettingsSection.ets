import { CARD_RADIUS, SECTION_MARGIN, SECTION_TITLE_INSET, TEXT_INSET } from './LayoutConstants';

/**
 * 设置分组：分组标题 + 圆角卡片 + 可选的补充说明。
 *
 * 卡片是这版视觉的基础：白/深灰底 + 16vp 圆角，内容裁进圆角里。
 * 卡片内容通过 @BuilderParam 由调用方塞进来（尾随闭包），
 * 分组容器只管「外面那层」——留白、标题样式、卡片底色、说明文字位置。
 *
 * 说明文字必须在卡片**之外**（它是分组的附属信息，不属于卡片内容），
 * 所以做成独立的 note 参数，而不是让调用方塞进 content。
 *
 * 标题与说明按原型对齐到卡片外沿缩进 16vp，而不是对齐行内文字——
 * 层级上标题属于「分组」，不属于「行」。
 */
@ComponentV2
export struct SettingsSection {
  @Require
  @Param title: ResourceStr;
  /** 分组下方的补充说明，不需要时不传 */
  @Param note: ResourceStr | undefined = undefined;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      Text(this.title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .width('100%')
        .padding({ left: SECTION_TITLE_INSET, right: SECTION_TITLE_INSET, top: 16, bottom: 7 })

      Column() {
        this.content()
      }
      .width('100%')
      .backgroundColor($r('app.color.settings_card_bg'))
      .borderRadius(CARD_RADIUS)
      .clip(true)

      if (this.note !== undefined) {
        Text(this.note)
          .fontSize(12)
          .fontColor($r('sys.color.ohos_id_color_text_tertiary'))
          .lineHeight(17)
          .width('100%')
          .padding({ left: SECTION_TITLE_INSET, right: SECTION_TITLE_INSET, top: 8 })
      }
    }
    .width('100%')
    .padding({ left: SECTION_MARGIN, right: SECTION_MARGIN })
  }
}

/**
 * 行间分隔线。
 *
 * 用外层 Row 的 padding 做左缩进：Divider 自身 width('100%') 再加 margin 会溢出父容器，
 * 只有把缩进交给父容器，分隔线才会正好从文字起始位置延伸到卡片右边缘。
 */
@ComponentV2
export struct SectionDivider {
  build() {
    Row() {
      Divider()
        .width('100%')
        .strokeWidth(0.5)
        .color($r('app.color.settings_divider'))
    }
    .width('100%')
    .padding({ left: TEXT_INSET })
  }
}
