import { CARD_RADIUS } from './LayoutConstants';

/**
 * 弹层里的卡片容器。
 *
 * 弹层占据大半个屏幕后，内容如果还是平铺，视觉上会和主页的卡片语言脱节。
 * 这里复用主页同一套度量（白/深灰底 + 16vp 圆角 + clip），
 * 让「设置页 → 弹层」是同一个层级的延续，而不是另一套 UI。
 *
 * 内容由调用的尾随闭包决定；内边距也交给调用方——
 * 选项列表需要行内分隔线通到卡片边缘，码率卡片则需要四周统一的 16vp。
 */
@ComponentV2
export struct SheetCard {
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .backgroundColor($r('app.color.sheet_card_bg'))
    .borderRadius(CARD_RADIUS)
    .clip(true)
  }
}
