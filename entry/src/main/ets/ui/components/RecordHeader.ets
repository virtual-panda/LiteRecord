import { SaveLocation } from '../../recorder/RecordingTypes';
import { SAVE_LOCATION_SELECTABLE } from '../../app/RecorderOptionRules';
import {
  HINT_BAR_HEIGHT,
  MAIN_BUTTON_GLYPH,
  MAIN_BUTTON_SIZE,
  SECTION_MARGIN
} from './LayoutConstants';

/** 提示条圆角 */
const HINT_BAR_RADIUS: number = 20;

/**
 * 主按钮与提示条之间的固定留白（vp）。
 *
 * 与下方 Blank 分担「大圆上下的呼吸感」：这里给固定值，剩余空间才归下面的 Blank。
 * 若把两者都交给 Blank，大圆会被推到底部贴着卡片流，顶部空一大片，
 * 视觉重心整个坠下去。
 */
const MAIN_BUTTON_TOP_GAP: number = 72;

/**
 * 首页顶部：提示条 + 主录制按钮。
 *
 * 设计意图是「封面」而不是「工具栏」：
 * - 提示条贴顶，空闲时是当前参数的速览（用户改完参数，抬头就能确认自己将会录成什么样）；
 * - 主按钮居中偏下，尺寸足够大，是整个页面的视觉重心；
 * - 滚动时由页面把 `alpha` 调低，本组件只负责跟着变淡，不自己判断滚动位置。
 *
 * **提示条不展示录制状态。** 录屏在跑的时候系统实况窗已经在播报时长，
 * 应用内再复述一遍是重复信息，还会把「参数速览」这个真正有用的东西挤掉。
 * 所以提示条只有两种内容：参数速览，与刚停止后维持 3 秒的「已保存」。
 *
 * 录制中的状态交给主按钮：它变红、换成停止图标，点一下就是停止。
 * 这样「我正在录」和「怎么停」是同一个东西，不需要用户在两处之间建立联系。
 *
 * 主按钮在「保存位置＝相册」且空闲时必须是 SaveButton 安全控件：
 * 相册直存依赖用户真实点击才能拿到媒体库写入授权，普通 Button 拿不到。
 */
@ComponentV2
export struct RecordHeader {
  /** 是否正在录制 */
  @Param recording: boolean = false;
  /** 是否处于启动/停止的过渡态 */
  @Param busy: boolean = false;
  /** 空闲态的参数速览，如「1920 × 1080 · 30 fps · 10.0 Mbps · 相册」 */
  @Param summary: string = '';
  /** 刚结束的提示文案；非空时优先于速览显示，页面在 3 秒后清空 */
  @Param savedText: string = '';
  /**
   * 头部整体亮度，由页面按滚动距离设置。
   *
   * 用的是 `brightness` 而不是 `opacity`：前者只压明暗、不改透明度，
   * 头部会像被蒙上一层黑纱那样逐渐沉下去，形状不会提前"漏光"。
   * 1 为原样，0 为全黑。
   */
  @Param dim: number = 1;
  /** 顶部安全区（vp）：头部铺满整个高度，提示条必须自己让开状态栏与挖孔 */
  @Param topInset: number = 0;
  /** 页面标题，居中放在最上方 */
  @Param title: ResourceStr = '';
  /**
   * 紧凑档：横屏等矮屏时启用。
   *
   * 常规档的内容总高约 347vp（标题 41 + 提示条 72 + 留白 72 + 大圆 110 + 内边距），
   * 而矮屏只分到 250vp，原样排会直接溢出。紧凑档把每一段等比压小，
   * 保证「标题 + 提示条 + 大圆」三件套在 250vp 里仍然完整。
   */
  @Param compact: boolean = false;
  /** 保存位置下标，决定主按钮是安全控件还是普通按钮 */
  @Param saveLocationIndex: number = 0;
  /** 主按钮点击：空闲开始录制，录制中停止录制 */
  @Event onMainClick: () => void = () => {
  };
  /** 安全控件点击（相册直存授权结果上抛） */
  @Event onAlbumClick: (result: SaveButtonOnClickResult) => void = (result: SaveButtonOnClickResult) => {
    console.info(`SaveButton result: ${result}`);
  };

  private currentSaveLocation(): SaveLocation {
    return SAVE_LOCATION_SELECTABLE[this.saveLocationIndex];
  }

  /**
   * 只有「空闲且保存到相册」才走安全控件。
   * `busy` 时也不能用：正在启动/停止的那几秒，再点一次没有意义。
   */
  private needsSaveButton(): boolean {
    return !this.recording && !this.busy && this.currentSaveLocation() === SaveLocation.ALBUM;
  }

  private barBackground(): ResourceColor {
    if (this.savedText.length > 0) {
      return $r('app.color.hint_bar_saved_bg');
    }
    return $r('app.color.settings_card_bg');
  }

  private barTextColor(): ResourceColor {
    if (this.savedText.length > 0) {
      return $r('app.color.tint_green');
    }
    return $r('sys.color.ohos_id_color_text_secondary');
  }

  private barHeight(): number {
    return this.compact ? 56 : HINT_BAR_HEIGHT;
  }

  private buttonSize(): number {
    return this.compact ? 80 : MAIN_BUTTON_SIZE;
  }

  private glyphSize(): number {
    return this.compact ? 32 : MAIN_BUTTON_GLYPH;
  }

  private topGap(): number {
    return this.compact ? 16 : MAIN_BUTTON_TOP_GAP;
  }

  @Builder
  buildHintBar() {
    Text(this.savedText.length > 0 ? this.savedText : this.summary)
      .fontSize(13)
      .fontColor(this.barTextColor())
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .width('100%')
      .height(this.barHeight())
      .padding({ left: 18, right: 18 })
      .backgroundColor(this.barBackground())
      .borderRadius(HINT_BAR_RADIUS)
      .textAlign(TextAlign.Start)
  }

  /** 录制中：红色停止按钮。外形与空闲态完全一致，只换颜色与图标 */
  @Builder
  buildStopButton() {
    Button() {
      Image($r('app.media.icon_stop_recording'))
        .width(this.glyphSize())
        .height(this.glyphSize())
    }
    .width(this.buttonSize())
    .height(this.buttonSize())
    .backgroundColor($r('app.color.tint_red'))
    .borderRadius(this.buttonSize() / 2)
    .shadow({ radius: 16, color: '#33000000', offsetX: 0, offsetY: 6 })
    .onClick(() => {
      this.onMainClick();
    })
  }

  @Builder
  buildMainButton() {
    if (this.recording) {
      this.buildStopButton()
    } else if (this.needsSaveButton()) {
      // 安全控件对 margin/shadow 支持受限，尺寸与投影交给外层 Row 承载
      Row() {
        SaveButton({
          icon: SaveIconStyle.FULL_FILLED,
          buttonType: ButtonType.Circle
        })
          .setIcon($r('app.media.icon_start_recording'))
          .iconSize({ width: this.glyphSize(), height: this.glyphSize() })
          .iconColor(Color.White)
          .width(this.buttonSize())
          .height(this.buttonSize())
          .backgroundColor($r('app.color.tint_blue'))
          .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
            this.onAlbumClick(result);
          })
      }
      .width(this.buttonSize())
      .height(this.buttonSize())
      .borderRadius(this.buttonSize() / 2)
      .shadow({ radius: 16, color: '#33000000', offsetX: 0, offsetY: 6 })
    } else {
      Button() {
        Image($r('app.media.icon_start_recording'))
          .width(this.glyphSize())
          .height(this.glyphSize())
      }
      .width(this.buttonSize())
      .height(this.buttonSize())
      .backgroundColor($r('app.color.tint_blue'))
      .borderRadius(this.buttonSize() / 2)
      .shadow({ radius: 16, color: '#33000000', offsetX: 0, offsetY: 6 })
      .onClick(() => {
        this.onMainClick();
      })
    }
  }

  build() {
    Column() {
      // 标题兜住画面顶部。没有它时，顶部只剩一条提示条、下面一大片空白，
      // 视觉重量全压在底部的大圆和卡片上，重心会明显往下坠。
      Text(this.title)
        .fontSize(this.compact ? 16 : 19)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ top: this.compact ? 2 : 4, bottom: this.compact ? 6 : 12 })

      this.buildHintBar()

      // 主按钮上方是固定留白，剩下的空间交给末尾的 Blank：
      // 大圆因此落在「头部中线偏下」，而不是贴着卡片流。
      if (!this.busy) {
        Column() {
          this.buildMainButton()
        }
        .margin({ top: this.topGap() })
      }

      Blank()
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SECTION_MARGIN,
      right: SECTION_MARGIN,
      top: this.topInset + 12,
      bottom: 28
    })
    .brightness(this.dim)
  }
}
