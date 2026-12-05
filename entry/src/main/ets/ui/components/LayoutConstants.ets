/**
 * 设置页的布局尺寸（vp）。
 *
 * 这些常量被分组容器、设置行、码率行、弹层共用，所以从页面里抽出来统一维护，
 * 避免每个组件各自硬编码一套。数值对齐 design/settings-prototype.html。
 */

/** 分组列表左右留白 */
export const SECTION_MARGIN: number = 12;
/** 卡片圆角 */
export const CARD_RADIUS: number = 16;
/** 分组标题与说明文字的左右缩进（相对卡片外沿） */
export const SECTION_TITLE_INSET: number = 16;

/** 行左右内边距 */
export const ROW_PADDING_H: number = 14;
/** 行上下内边距 */
export const ROW_PADDING_V: number = 9;

/** 图标色块：外框尺寸、圆角，以及内部图标本身的绘制尺寸 */
export const ICON_BOX_SIZE: number = 32;
export const ICON_BOX_RADIUS: number = 9;
export const ICON_GLYPH_SIZE: number = 19;
/** 图标色块与文字之间的间距 */
export const ROW_ICON_GAP: number = 12;

/** 文字缩进：行内边距 + 色块宽 + 间距，分隔线也对齐到这条线 */
export const TEXT_INSET: number = ROW_PADDING_H + ICON_BOX_SIZE + ROW_ICON_GAP;
/** 设置行的最小高度 */
export const ROW_MIN_HEIGHT: number = 58;

/** 色块背景的不透明度：用同一份 tint 叠一层低透明度底色，避免为每种颜色再配一个背景色 */
export const ICON_BOX_BG_OPACITY: number = 0.14;

/** 首页大卡片的固定高度（vp）。两列网格里标题占一行、值占一行，96 是能同时容下两者的最小高度 */
export const QUICK_CARD_HEIGHT: number = 100;
/** 大卡片之间的横纵间距（vp） */
export const QUICK_CARD_GAP: number = 10;
/**
 * 通知授权提示条的高度（vp）：卡片高的三分之一取整。
 *
 * 提示条横跨一整行（两张卡片的宽度），纵向只占三分之一张卡片——
 * 它是一条提示，不该占掉卡片流里的一格。
 */
export const NOTIFY_BAR_HEIGHT: number = Math.round(QUICK_CARD_HEIGHT / 3);
/** 大卡片内边距（vp） */
export const QUICK_CARD_PADDING: number = 14;
/** 卡片流面板（盖住头部用的那块底板）顶部圆角 */
export const PANEL_RADIUS: number = 20;

/** 顶部提示条的固定高度（vp） */
export const HINT_BAR_HEIGHT: number = 72;
/** 主录制按钮（大圆）直径（vp） */
export const MAIN_BUTTON_SIZE: number = 110;
/** 主按钮内的图标尺寸（vp） */
export const MAIN_BUTTON_GLYPH: number = 44;
