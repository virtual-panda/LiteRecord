import { SaveLocation } from '../../recorder/RecordingTypes';
import { RecorderSession } from '../../recorder/RecorderSession';
import { SAVE_LOCATION_SELECTABLE } from '../../app/RecorderOptionRules';

/** 悬浮录制按钮直径（vp），对齐 design/settings-prototype.html */
const FAB_SIZE: number = 64;
/** 悬浮按钮内图标尺寸（vp）：与原型 28px 图标一致 */
const FAB_ICON_SIZE: number = 28;
/** 悬浮按钮与屏幕右边缘、底部手势区之间的间距（vp） */
const FAB_MARGIN_RIGHT: number = 20;
const FAB_MARGIN_BOTTOM: number = 36;

/**
 * 悬浮录制按钮。
 *
 * 抽成独立 @ComponentV2：RecorderSession.phase 是 @Trace，只在本组件内被读取，
 * 录制状态开始/停止等跳变时仅刷新本按钮，不会连带触发设置页整页重绘。
 *
 * 本组件只负责「形态 + 图标/颜色」的展示与点击触发：
 * - 形态判定读取 session 的 phase 与传入的 saveLocationIndex；
 * - 真正的录制逻辑（建档、组装参数、session.start/stop、日志）仍由父组件持有，
 *   这里通过 @Event 上抛点击，避免把整个页面的状态依赖下沉进来。
 *
 * 两个形态：
 * - 空闲且保存位置=相册：渲染 SaveButton 安全控件（必须由用户真实点击授予
 *   媒体库写入权限），在其点击回调里创建相册资源并拿到 fd 再开始录制；
 * - 其他情况（录制中/处理中/非相册保存位置）：渲染普通按钮。
 */
@ComponentV2
export struct RecordFab {
  /** 录屏状态中心单例：phase 为 @Trace，被本组件读取后仅在组件内刷新 */
  private session: RecorderSession = RecorderSession.get();
  /** 保存位置下标，决定按钮形态（相册走安全控件，其余走普通按钮） */
  @Param saveLocationIndex: number = 0;
  /**
   * 右侧额外边距（vp）：横屏时避让侧边挖孔。
   * 竖屏通常为 0，由 EntryAbility 量出的安全区换算后传入。
   */
  @Param extraRightMargin: number = 0;
  /** 普通按钮点击，上抛给父组件做开始/停止切换 */
  @Event onToggleClick: () => void = () => {};
  /** SaveButton 安全控件点击，把授权结果上抛给父组件 */
  @Event onAlbumClick: (result: SaveButtonOnClickResult) => void = (result: SaveButtonOnClickResult) => {
    console.info(`SaveButton result: ${result}`);
  };

  build() {
    if (this.session.isRecording() || this.session.isBusy() ||
      this.currentSaveLocation() !== SaveLocation.ALBUM) {
      this.buildNormalFab()
    } else {
      this.buildAlbumSaveFab()
    }
  }

  /** 非相册形态：普通圆形按钮，负责开始/停止/忙碌三态 */
  @Builder
  buildNormalFab() {
    Button() {
      Image(this.buttonIcon())
        .width(FAB_ICON_SIZE)
        .height(FAB_ICON_SIZE)
    }
    .width(FAB_SIZE)
    .height(FAB_SIZE)
    .fontSize(13)
    .fontColor(Color.White)
    .backgroundColor(this.buttonColor())
    .borderRadius(FAB_SIZE / 2)
    .shadow({ radius: 12, color: '#33000000', offsetX: 0, offsetY: 4 })
    .margin({
      right: FAB_MARGIN_RIGHT + this.extraRightMargin,
      bottom: FAB_MARGIN_BOTTOM
    })
    .onClick(() => {
      this.onToggleClick();
    })
  }

  /**
   * 相册形态：SaveButton 安全控件。
   *
   * 只有用户在空闲态点击它并授权成功时，才走相册直存路线；
   * 授权失败则记录日志并中止，不创建空资源（日志由父组件在 onAlbumClick 中处理）。
   *
   * 外观对齐普通录制按钮：
   * - 不传 text，安全控件只绘制已配置的元素，避免圆形按钮里出现「保存」字样；
   * - 用 setIcon 换成与普通按钮一致的图标；该接口需 ACL 授权
   *   ohos.permission.CUSTOMIZE_SAVE_BUTTON，未授权时会回落到系统默认图标。
   *
   * 用外层 Row 承载 margin 与投影：安全控件对 margin/shadow 等通用属性支持受限，
   * 把定位与投影交给普通容器更稳，既能避免按钮贴死屏幕边缘，
   * 也能保持与普通按钮一致的圆形投影。
   */
  @Builder
  buildAlbumSaveFab() {
    Row() {
      SaveButton({
        icon: SaveIconStyle.FULL_FILLED,
        buttonType: ButtonType.Circle
      })
        .setIcon($r('app.media.icon_start_recording'))
        .iconSize({ width: FAB_ICON_SIZE, height: FAB_ICON_SIZE })
        .iconColor(Color.White)
        .width(FAB_SIZE)
        .height(FAB_SIZE)
        .backgroundColor($r('app.color.tint_blue'))
        .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
          this.onAlbumClick(result);
        })
    }
    .width(FAB_SIZE)
    .height(FAB_SIZE)
    .borderRadius(FAB_SIZE / 2)
    .shadow({ radius: 12, color: '#33000000', offsetX: 0, offsetY: 4 })
    .margin({
      right: FAB_MARGIN_RIGHT + this.extraRightMargin,
      bottom: FAB_MARGIN_BOTTOM
    })
  }

  /** 当前选中的保存位置：下标语义与设置页一致，都指向 SAVE_LOCATION_SELECTABLE */
  private currentSaveLocation(): SaveLocation {
    return SAVE_LOCATION_SELECTABLE[this.saveLocationIndex];
  }

  // 「是否忙碌」「是否在录」都只问 session，页面不自己拼条件
  private buttonIcon(): ResourceStr {
    if (this.session.isRecording()) {
      return $r('app.media.icon_stop_recording');
    }
    return this.session.isBusy() ? $r('app.string.index_btn_busy') : $r('app.media.icon_start_recording');
  }

  private buttonColor(): ResourceColor {
    if (this.session.isRecording()) {
      return $r('app.color.tint_red');
    }
    return this.session.isBusy() ? $r('app.color.tint_gray') : $r('app.color.tint_blue');
  }
}
