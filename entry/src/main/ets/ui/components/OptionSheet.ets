import { SheetOption, SheetTarget } from '../../app/RecorderSheetSpec';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';
import { AudioBitrateSheet } from './AudioBitrateSheet';
import { ResolutionSheet } from './ResolutionSheet';
import { SectionDivider } from './SettingsSection';
import { SheetCard } from './SheetCard';
import { SheetHeader } from './SheetHeader';
import { VideoBitrateSheet } from './VideoBitrateSheet';

/** 下拉降层：松手时位移超过这个值（vp）就关闭，否则弹回原位 */
const PULL_DISMISS: number = 96;
/** 位移上限：拖得再远也不超过它，免得把面板拉穿屏幕 */
const PULL_MAX: number = 320;

/**
 * 弹层的内容容器，高度固定为九成屏。
 *
 * `FIT_CONTENT` 只给到约四分之一屏高，码率弹层里的滑块、勾选、输入框会被压在
 * 同一条横线里；九成屏高下顶部露出状态栏与一小截设置页，标题独占一行、
 * 每组控件各占一张卡片，内容超长时可滚动。
 *
 * 按 vm.sheetTarget 路由到三类形态：
 * - 固定选项列表（帧率 / 采样率 / 声道 / 编码 / 保存位置 / 录制方向）；
 * - 只读日志；
 * - 编辑型弹层（分辨率、两个码率），各有自己的控件，不在本组件里铺列表。
 *
 * 标题栏由本组件统一提供：三类形态都需要标题，
 * 只有编辑型弹层才额外给「完成」按钮（列表点一下就已经生效并关闭）。
 */
@ComponentV2
export struct OptionSheet {
  @Require
  @Param vm: SettingsViewModel;
  @Param logs: string[] = [];
  /** 请求关闭弹层：由页面把 sheetVisible 置 false */
  @Event onRequestClose: () => void = () => {
  };

  /**
   * 下拉降层时的位移（vp）。
   *
   * 面板整体跟着手指下移，松手过阈值就关、不过就弹回。
   * 注意这是**自己接管**的行为：bindSheet 只在拖那条小杆时才会跟着走，
   * 手指按在内容区下拉时它完全不动（真机实测过），所以这里用
   * `onScrollFrameBegin` 把「已到顶后的下拉位移」截下来自己消费。
   */
  @Local dragY: number = 0;
  private scroller: Scroller = new Scroller();
  /**
   * 手指是否还按在面板上。
   *
   * 必须要有这个判据：松手后 `edgeEffect(Spring)` 会让内容往回弹，
   * 那些回弹帧的 offset 也是负的，若照单全收就会把已经归零的 dragY 又顶上去，
   * 表现为「面板停在半截、不弹回」（真机复现过，残留过 68px）。
   */
  private touching: boolean = false;

  /**
   * 把「已到顶 + 手指继续下拉」的位移截下来。
   *
   * 判断「是否在顶部」必须查 `scroller.currentOffset()` 的**绝对**偏移。
   * `onScroll` 回调给的 `yOffset` 是**本帧增量**，不是绝对位置——
   * 拿它当绝对量会把「滚到最底部后继续下拉」（增量为负）误判成「在顶部」，
   * 结果内容明明在中间，面板却跟着手指一起下沉（真机复现过）。
   *
   * @returns true 表示这段位移已被消费，Scroll 本体不该再滚。
   */
  private consumePull(offset: number): boolean {
    if (!this.touching || offset >= 0) {
      return false;
    }
    if (this.scroller.currentOffset().yOffset > 0) {
      return false;
    }
    this.dragY = Math.min(PULL_MAX, this.dragY - offset);
    return true;
  }

  /** 松手结算：过阈值直接关，否则弹回原位 */
  private settlePull(): void {
    if (this.dragY <= 0) {
      return;
    }
    if (this.dragY > PULL_DISMISS) {
      // 直接把弹层关掉：面板会随 bindSheet 的退场动画一起消失，
      // 这里再把 dragY 归零反而会看到"先弹回、再消失"的回头一跳
      this.onRequestClose();
      return;
    }
    // 只给「归位」这一下加动画。拖拽过程必须实时跟手，
    // 所以不能用 .animation() 修饰符（那会让每一帧都延迟 220ms）。
    this.getUIContext().animateTo({ duration: 220, curve: Curve.FastOutSlowIn }, () => {
      this.dragY = 0;
    });
  }

  /** 把拖拽状态清干净（位移归零、视为没有手指按着） */
  private resetPull(): void {
    this.dragY = 0;
    this.touching = false;
  }

  aboutToAppear(): void {
    this.resetPull();
  }

  /**
   * 弹层被重新打开时清零位移。
   *
   * 手势关闭时 `dragY` 会停在大于阈值的位置（刻意不归零，避免"先弹回再消失"的
   * 回头一跳）。如果组件实例被复用，下次打开就会带着这段偏移出现，
   * 表现为「弹层刚浮上来又往下沉一截」——快速点击入口时能踩到。
   */
  @Monitor('vm.sheetOpenSeq')
  onSheetReopened(): void {
    this.resetPull();
  }

  /** 编辑型弹层是「边改边看」的，需要显式的完成按钮 */
  private isEditTarget(): boolean {
    return this.vm.sheetTarget === SheetTarget.VIDEO_BITRATE ||
      this.vm.sheetTarget === SheetTarget.AUDIO_BITRATE ||
      this.vm.sheetTarget === SheetTarget.RESOLUTION;
  }

  @Builder
  buildOptionList() {
    SheetCard() {
      Column() {
        ForEach(this.vm.sheetOptions, (item: SheetOption, index: number) => {
          Row() {
            Column({ space: 2 }) {
              Text(item.label)
                .fontSize(16)
                .fontColor(item.selected
                  ? $r('sys.color.ohos_id_color_emphasize')
                  : $r('sys.color.ohos_id_color_text_primary'))
                .width('100%')

              if (item.hint !== undefined) {
                Text(item.hint)
                  .fontSize(12)
                  .fontColor($r('sys.color.ohos_id_color_text_secondary'))
                  .lineHeight(17)
                  .width('100%')
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (item.selected) {
              Image($r('app.media.icon_check'))
                .width(18)
                .height(18)
                .fillColor($r('sys.color.ohos_id_color_emphasize'))
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 56 })
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.vm.applySheetIndex(index);
          })

          if (index < this.vm.sheetOptions.length - 1) {
            SectionDivider()
          }
        }, (item: SheetOption, index: number) => `${index}_${item.selected}`)
      }
      .width('100%')
      .padding({ top: 2, bottom: 2 })
    }
  }

  @Builder
  buildLogList() {
    SheetCard() {
      Column() {
        if (this.logs.length === 0) {
          Text($r('app.string.index_log_empty'))
            .fontSize(14)
            .fontColor($r('sys.color.ohos_id_color_text_tertiary'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 24, bottom: 24 })
        } else {
          ForEach(this.logs, (line: string) => {
            Text(line)
              .fontSize(13)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .lineHeight(20)
              .width('100%')
              .padding({ top: 3, bottom: 3 })
          }, (line: string, index: number) => `${index}_${line}`)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(16)
    }
  }

  /**
   * 自绘拖拽条。
   *
   * 系统的 dragBar 在大尺寸弹层上几乎不可见，而这条横杆是用户判断
   * 「这是一张可以下拉关闭的浮层」的唯一视觉线索，所以自己画一条：
   * 36×4、圆角、40% 不透明度的次级文字色——够看见，但不抢标题的注意力。
   */
  @Builder
  buildDragBar() {
    Row() {
      Row() {
      }
      .width(36)
      .height(4)
      .borderRadius(2)
      .backgroundColor($r('sys.color.ohos_id_color_text_tertiary'))
      .opacity(0.4)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 10, bottom: 2 })
  }

  build() {
    Column() {
      this.buildDragBar()

      if (this.isEditTarget()) {
        SheetHeader({
          title: this.vm.sheetTitle,
          actionText: $r('app.string.index_sheet_done'),
          onAction: (): void => {
            this.onRequestClose();
          }
        })
      } else {
        SheetHeader({ title: this.vm.sheetTitle })
      }

      Scroll(this.scroller) {
        Column() {
          if (this.vm.sheetTarget === SheetTarget.VIDEO_BITRATE) {
            VideoBitrateSheet({ vm: this.vm })
          } else if (this.vm.sheetTarget === SheetTarget.AUDIO_BITRATE) {
            AudioBitrateSheet({ vm: this.vm })
          } else if (this.vm.sheetTarget === SheetTarget.RESOLUTION) {
            ResolutionSheet({ vm: this.vm })
          } else if (this.vm.sheetTarget === SheetTarget.LOG) {
            this.buildLogList()
          } else {
            this.buildOptionList()
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, bottom: 28 })
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      // 边缘弹性：滑到底/到顶后还能再拉一段、松手弹回（评论区那种手感）。
      // `alwaysEnabled` 让内容不足一屏时也有回弹，否则短弹层会像"卡死"一样拉不动。
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onScrollFrameBegin((offset: number) => {
        // 到顶后继续下拉：这段位移不给 Scroll，改成让面板整体下移
        if (this.consumePull(offset)) {
          return { offsetRemain: 0 };
        }
        return { offsetRemain: offset };
      })
    }
    .width('100%')
    .height('100%')
    // 背景色与圆角必须自己画：bindSheet 的容器是透明的（见 Index.ets），
    // 只有这样面板下移时才会整块跟着走，而不是"内容浮起来、底下留一块白"。
    .backgroundColor($r('app.color.sheet_page_bg'))
    .borderRadius({ topLeft: 24, topRight: 24 })
    .offset({ y: this.dragY })
    // 触摸状态挂在外层：Scroll 内部会消费掉部分触摸，靠它拿不到可靠的 Up
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.touching = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.touching = false;
        this.settlePull();
      }
    })
  }
}
