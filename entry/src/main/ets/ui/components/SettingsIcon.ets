import { ICON_BOX_BG_OPACITY, ICON_BOX_RADIUS, ICON_BOX_SIZE, ICON_GLYPH_SIZE } from './LayoutConstants';

/**
 * 设置行左侧的多彩圆角图标。
 *
 * 原型的做法是「14% 透明度的同色底 + 高饱和的图标」，这里用两层叠出来：
 * 底层 Column 涂 tint 再整体降到 14% 不透明度，上层 Image 用同一个 tint 着色。
 * 这样每种语义色只需要一个 app.color.tint_*，不用再配一份浅色背景。
 *
 * 图标仍是 SVG + fillColor（见 AGENTS.md），不内联 path、不写死颜色。
 */
@ComponentV2
export struct SettingsIcon {
  @Require
  @Param icon: Resource;
  /** 语义色，取自 app.color.tint_* */
  @Require
  @Param tint: ResourceColor;

  build() {
    Stack() {
      Column()
        .width(ICON_BOX_SIZE)
        .height(ICON_BOX_SIZE)
        .borderRadius(ICON_BOX_RADIUS)
        .backgroundColor(this.tint)
        .opacity(ICON_BOX_BG_OPACITY)

      Image(this.icon)
        .width(ICON_GLYPH_SIZE)
        .height(ICON_GLYPH_SIZE)
        .fillColor(this.tint)
    }
    .width(ICON_BOX_SIZE)
    .height(ICON_BOX_SIZE)
    .borderRadius(ICON_BOX_RADIUS)
  }
}
