import { bundleManager, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { RecorderObserver, RecorderState, RecorderStopReason, RecordingOptions } from '../../recorder/RecordingTypes';
import { RecorderSession } from '../../recorder/RecorderSession';
import { OutputFile, RecorderFileHelper } from '../../recorder/RecorderFileHelper';
import { RecorderFileName } from '../../app/RecorderFileName';
import { readDisplay } from '../../app/ResolutionRules';
import { SheetTarget } from '../../app/RecorderSheetSpec';
import { I18nUtil } from '../../common/I18nUtil';
import { AbilityLauncher } from '../../common/AbilityLauncher';
import { SafeAreaState } from '../../common/SafeAreaState';
import { AppVisibility } from '../../common/AppVisibility';
import { RecorderNotifier } from '../../common/RecorderNotifier';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';
import { OptionSheet } from '../components/OptionSheet';
import { QuickCard } from '../components/QuickCard';
import { NotifyPermissionBar } from '../components/NotifyPermissionBar';
import { RecordHeader } from '../components/RecordHeader';
import { RecordFab } from '../views/RecordFab';
import { PANEL_RADIUS, QUICK_CARD_GAP, SECTION_MARGIN } from '../components/LayoutConstants';

/** 「其他」分组里「查看源码」跳转的地址 */
const SOURCE_CODE_URL: string = 'https://asset-huawei-ag-cn.virtualpanda.work/literecord/source.zip';
/** 日志面板最多保留的行数 */
const MAX_LOG_LINES: number = 30;

/** 备用录制按钮出现的滚动阈值（vp） */
const THRESHOLD_LOW: number = 160;

/**
 * 允许触摸穿透到头部的高度比例。
 *
 * 头部高度里，标题 + 提示条约占 40%，大圆在其下。滚过 40% 之后，
 * 卡片流已盖到接近大圆顶部，再往下就不该让触摸漏过去了。
 */
const HEADER_HIT_THROUGH_RATIO: number = 0.4;

/** 「已保存」提示停留时长（ms） */
const SAVED_HINT_MS: number = 3000;

/**
 * 首页：封面式头部 + 设置卡片流。
 *
 * 首页与设置页是同一屏：录屏是单一任务流，一屏之内三件事按重要性排——
 * 我要录成什么样（卡片流）、现在能不能录（大圆）、已经在录多久（提示条）。
 *
 * 布局是「头部置底固定 + 卡片流在上层滚动」：
 * - 底层放头部（标题 / 提示条 / 大圆），它不参与任何滚动，
 *   所以下拉、上滑、回弹都不会带动它；
 * - 上层是全屏 Scroll，内容顶部留一块与头部等高的空白：
 *   首屏时卡片落在头部下方，往上滚时空白被吃掉，卡片流升起来盖住头部。
 *
 * 1. **头部必须在底层**。放到上层会挡住卡片，「被盖住」的层叠感就没了；
 *    放进 Scroll 再用 translate 反向补偿也不成立——补偿跑在 JS 线程，
 *    永远慢渲染一帧，表现为头部和内容互相拉扯、松手再弹一下。
 * 2. **Scroll 必须设 `HitTestMode.Transparent`**。它自己照常响应滚动，
 *    但不阻塞下层的头部——否则全屏 Scroll 会把触摸全部吃掉，底层的大圆永远点不到。
 *    官方文档的原文是「只有上层节点的 HitTestMode 设置为 Transparent 时，
 *    下层节点才能响应触摸测试」。
 */
@Entry
@ComponentV2
struct Index {
  /** 设置项状态中心。@Trace 字段自观察，无需 @Local 包裹 */
  private vm: SettingsViewModel = new SettingsViewModel();

  /** 录屏状态中心：进程内单例，作为「是否正在录制」的唯一真值 */
  @Local session: RecorderSession = RecorderSession.get();

  /** 缓存上下文：aboutToDisappear 阶段 getUIContext() 可能已失效，缓存可保证退出时保存仍可用 */
  private cachedContext?: common.Context;

  /** 最近一次录制产物的路径（录制成功后写入） */
  @Local outputPath: string = '';
  @Local logs: string[] = [];

  /**
   * 四向安全区（px），来自 EntryAbility 的实时测量。
   *
   * 窗口全屏后页面从 y=0 开始排版，内容必须自己让开系统栏与挖孔，
   * 否则提示条会被状态栏压住。横屏后挖孔会从顶部转到侧边，所以四向都要留。
   */
  @Local safeArea: SafeAreaState = SafeAreaState.connect();

  // ------------------------------------------------------------------
  // 首页布局状态
  // ------------------------------------------------------------------

  private scroller: Scroller = new Scroller();
  /** 右下角备用录制按钮：空闲态滚动过阈值后出现，录制中常驻 */
  @Local fabVisible: boolean = false;
  /**
   * 上层 Scroll 是否把触摸放给底层头部。
   *
   * `HitTestMode.Transparent` 是**无条件穿透**的：它不判断那个位置此刻有没有被卡片盖住。
   * 所以滚下去之后，点卡片之间的缝隙，照样会打在底层那颗已经看不见的大圆上。
   * 因此一旦头部基本被盖住，就要把 Scroll 切回 `Default`，让它独占触摸。
   */
  @Local headerHitThrough: boolean = true;
  /**
   * 头部亮度（1 原样 / 0 全黑）。
   *
   * 头部在底层、会被卡片流盖住，但盖住之前那段过渡如果保持全亮，
   * 露出的半截像是被"硬切"掉。这里让亮度跟着覆盖进度一起降，
   * 视觉上就是「越滚越沉下去」，而不是突然消失。
   */
  @Local headerDim: number = 1;
  /** 头部区域总高度（vp），由屏幕高度推出来 */
  @Local headerHeight: number = 400;
  /** 刚结束时的提示文案，非空期间提示条显示它 */
  @Local savedText: string = '';

  private savedTimerId: number = -1;

  private safeTopVp(): number {
    return this.getUIContext().px2vp(this.safeArea.top);
  }

  private safeBottomVp(): number {
    return this.getUIContext().px2vp(this.safeArea.bottom);
  }

  private safeRightVp(): number {
    return this.getUIContext().px2vp(this.safeArea.right);
  }

  async aboutToAppear(): Promise<void> {
    this.headerHeight = this.headerHeightFor(this.measureScreenHeight());

    // 一次性清理历史遗留的通知渠道（社交通讯 / 其他），
    // 否则设置页会同时列出三个开关，用户容易关错那一个。
    RecorderNotifier.removeLegacySlots();

    const context: common.Context | undefined = this.resolveContext();
    if (context === undefined) {
      this.appendLog(this.resolveText($r('app.string.index_log_no_context_restore')));
      return;
    }
    const restored: boolean = await this.vm.restore(context);
    if (restored) {
      this.appendLog(this.resolveText($r('app.string.index_log_settings_restored')));
    }
  }

  aboutToDisappear(): void {
    if (this.savedTimerId !== -1) {
      clearTimeout(this.savedTimerId);
      this.savedTimerId = -1;
    }
    if (this.session.isRecording()) {
      this.session.stop().catch((error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_stop_on_exit_failed'), error.message));
      });
    }
    // 把防抖窗口里还没写的那一次补上。
    // 注意：这里**不是**唯一的保存时机——参数一变就会自动落盘（见 SettingsViewModel），
    // 因为进程被划掉/回收时本方法不会回调。
    this.vm.flushPersist()
      .catch((error: BusinessError) => {
        console.error(`保存参数失败: ${error.message}`);
      });
  }

  // ------------------------------------------------------------------
  // 头部高度与滚动
  // ------------------------------------------------------------------

  private measureScreenHeight(): number {
    try {
      return this.getUIContext().px2vp(readDisplay().height);
    } catch (error) {
      console.error(`measure screen failed: ${(error as BusinessError).message}`);
      return 780;
    }
  }

  /**
   * 屏幕高度 -> 「这块屏够不够高」的判定。
   *
   * **返回值不再用于设置头部高度**：头部已改成自然高度（见类注释），
   * 这里只留一个阈值判断，供 RecordHeader 的 compact 档决定是否压缩尺寸。
   */
  private headerHeightFor(screenHeightVp: number): number {
    if (screenHeightVp < 500) {
      return 250;
    }
    const raw: number = screenHeightVp * 0.55;
    return raw > 430 ? 430 : raw;
  }

  private onScrolled(): void {
    const y: number = this.scroller.currentOffset().yOffset;

    // 头部还露出大半时，允许触摸穿透（大圆要能点）；
    // 一旦卡片流盖到接近大圆的位置，就收回穿透——否则隔着卡片点缝隙，
    // 会命中那个早已看不见的按钮，属于「按到了不存在的东西」。
    const through: boolean = y < this.headerHeight * HEADER_HIT_THROUGH_RATIO;
    if (through !== this.headerHitThrough) {
      this.headerHitThrough = through;
    }

    // 蒙版：亮度随覆盖进度线性下降，滚满一个头部高度时恰好全黑。
    // 只在小幅变化时才写入，避免每一帧都触发重绘（阈值 0.01，肉眼分不出台阶）。
    const progress: number = y <= 0 ? 0 : Math.min(1, y / this.headerHeight);
    const targetDim: number = Math.round((1 - progress) * 100) / 100;
    if (Math.abs(targetDim - this.headerDim) >= 0.01) {
      this.headerDim = targetDim;
    }


    this.syncFabVisibility();
  }

  // ------------------------------------------------------------------
  // 录制状态副作用：计时与「已保存」提示
  // ------------------------------------------------------------------

  @Monitor('session.phase')
  onPhaseChanged(): void {
    if (this.session.phase === RecorderState.RECORDING) {
      // 录制中改的参数只对下一次生效，开始记录「动了哪些字段」，卡片据此提示
      this.vm.beginPendingCapture();
    } else {
      this.vm.endPendingCapture();
    }
    // 必须在这里同步备用按钮：录制中主按钮仍在，但用户可能已滚过阈值
    this.syncFabVisibility();
  }

  /** 备用按钮的两种出现理由：录制中（主按钮已隐藏），或空闲但已滚过阈值（主按钮已淡出） */
  private syncFabVisibility(): void {
    const scrolledPast: boolean = this.scroller.currentOffset().yOffset > THRESHOLD_LOW;
    const next: boolean = this.session.isRecording() || this.session.isBusy() || scrolledPast;
    if (next !== this.fabVisible) {
      this.fabVisible = next;
    }
  }

  /**
   * 录制结束后，只有在用户已经离开应用时才发系统通知。
   *
   * 他要是就在应用里，底部状态条已经把「已保存」说清楚了，再弹一条属于重复打扰；
   * 而退到别的应用、靠系统胶囊停掉录制时，通知是唯一能触达他的东西。
   */
  private publishSavedNotification(): void {
    if (AppVisibility.isForeground()) {
      return;
    }
    const context: common.Context | undefined = this.resolveContext();
    if (context === undefined) {
      return;
    }
    const uri: string = this.session.getOutputPath();
    // 抽帧 + 发布都放进异步：取一帧可能要几百毫秒，不能卡在停止回调里
    this.deliverSavedNotification(context as common.UIAbilityContext, uri)
      .catch((error: BusinessError) => {
        console.error(`publish notification failed: ${error.message}`);
      });
  }

  /** 先取视频首帧当图标，再发通知；取不到就退化成纯文字通知 */
  private async deliverSavedNotification(context: common.UIAbilityContext,
    uri: string): Promise<void> {
    const thumbnail: image.PixelMap | undefined = await RecorderNotifier.loadThumbnail(context, uri);
    await RecorderNotifier.publishSaved(context, thumbnail);
  }

  private showSavedHint(): void {
    if (this.savedTimerId !== -1) {
      clearTimeout(this.savedTimerId);
    }
    this.savedText = this.resolveText($r('app.string.index_saved_hint'));
    this.savedTimerId = setTimeout(() => {
      this.savedText = '';
      this.savedTimerId = -1;
    }, SAVED_HINT_MS);
  }

  /** 空闲态提示条里的一行参数速览 */
  private summaryText(): string {
    return `${this.vm.resolutionLabel()} · ${this.vm.frameRateLabel()} · ` +
      `${this.vm.videoBitrateLabel()} · ${this.shortSaveLocation()}`;
  }

  /**
   * 卡片里的编码只取视频那一段。
   *
   * 完整标签是「H.264 / AAC / MP4」——三段写在弹层选项里刚好，
   * 塞进半屏宽的卡片只会被省略号切成「H.264 / AAC ...」，
   * 而这张卡的标题就是「视频编码」，用户要确认的也正是那一段。
   * 容器格式与音频编码在弹层里完整可见。
   */
  private shortCodec(): string {
    const full: string = this.textOf(this.vm.codecLabel());
    const parts: string[] = full.split('/');
    return parts.length > 0 ? parts[0].trim() : full;
  }

  /**
   * 卡片/速览里的保存位置去掉括号后缀。
   *
   * `saveLocationLabels()` 里的「相册（推荐）」是给弹层用的完整文案——
   * 那里的选项有整行宽度，需要说清为什么推荐；卡片只有半行，
   * 括号部分会把「相册」本身挤成省略号，等于把最重要的信息丢了。
   */
  private shortSaveLocation(): string {
    const full: string = this.textOf(this.vm.saveLocationLabel());
    const cut: number = full.search(/[（(]/);
    return cut > 0 ? full.substring(0, cut) : full;
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // 内层 Stack 专门负责「头部在底、卡片流在上」的层叠关系
      Stack({ alignContent: Alignment.TopStart }) {
        // 底层：头部固定在这里，**不参与任何滚动**
        Column() {
          RecordHeader({
            recording: this.session.isRecording(),
            busy: this.session.isBusy(),
            summary: this.summaryText(),
            savedText: this.savedText,
            title: $r('app.string.index_title'),
            compact: this.headerHeight < 320,
            dim: this.headerDim,
            topInset: this.safeTopVp(),
            saveLocationIndex: this.vm.saveLocationIndex,
            onMainClick: (): void => {
              this.toggleRecording();
            },
            onAlbumClick: (result: SaveButtonOnClickResult): void => {
              this.onAlbumSaveClick(result);
            }
          })
        }
        .width('100%')
        .height(this.headerHeight)

        // 上层：卡片流全屏滚动。
        // 内容顶部留出与头部等高的空白，首屏时卡片落在头部下方；
        // 往上滚时空白被吃掉，卡片流升起来把头部盖住。
        //
        // `HitTestMode.Transparent` 是这套结构能成立的关键：
        // Scroll 自身照常响应滚动，但**不阻塞**下层的头部——
        // 空白区域的点击才能穿透到大圆上。
        // 官方文档明确「只有上层节点设为 Transparent，下层节点才能响应触摸测试」。
        Scroll(this.scroller) {
          Column() {
            Column()
              .width('100%')
              .height(this.headerHeight)

            Column() {
              // 未授权通知时的提示条：横跨一整行，自己管出现与消失
              NotifyPermissionBar()

              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Start }) {
                this.buildVideoCards()
                this.buildAudioCards()
                this.buildBehaviorCards()
                this.buildOtherCards()
              }
              .width('100%')

              Text(this.aboutLine())
                .fontSize(11)
                .fontColor($r('sys.color.ohos_id_color_text_tertiary'))
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ top: 18 })
            }
            .width('100%')
            .padding({
              top: 18,
              left: SECTION_MARGIN,
              right: SECTION_MARGIN,
              bottom: this.safeBottomVp() + 120
            })
            .backgroundColor($r('app.color.settings_page_bg'))
            .borderRadius({ topLeft: PANEL_RADIUS, topRight: PANEL_RADIUS })
          }
          .width('100%')
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        // 透传只在头部还看得见时开放；滚深之后收回，避免点缝隙命中已隐藏的按钮
        .hitTestBehavior(this.headerHitThrough ? HitTestMode.Transparent : HitTestMode.Default)
        .onDidScroll(() => {
          this.onScrolled();
        })
      }
      .width('100%')
      .height('100%')

      if (this.fabVisible) {
        RecordFab({
          saveLocationIndex: this.vm.saveLocationIndex,
          extraRightMargin: this.safeRightVp(),
          onToggleClick: (): void => {
            this.toggleRecording();
          },
          onAlbumClick: (result: SaveButtonOnClickResult): void => {
            this.onAlbumSaveClick(result);
          }
        })
        .transition(TransitionEffect.OPACITY.animation({ duration: 180 }))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.settings_page_bg'))
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const heightVp: number = newArea.height as number;
      if (heightVp > 0) {
        this.headerHeight = this.headerHeightFor(heightVp);
      }
    })
    .bindSheet(this.vm.sheetVisible, this.buildSheetContent(), {
      height: '90%',
      dragBar: false,
      showClose: false,
      backgroundColor: Color.Transparent,
      onDisappear: () => {
        this.vm.finishSheetClose();
      }
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM, SafeAreaEdge.TOP])
  }

  // ------------------------------------------------------------------
  // 卡片流
  // ------------------------------------------------------------------
  // 每张卡片外面包一层 48.5% 宽的 Column：Flex 靠 SpaceBetween 自然分出约 3% 的列间距，
  // 不用再算像素。一行两张，奇数项时最后一张自然靠左。

  @Builder
  buildVideoCards() {
    Column() {
      QuickCard({
        icon: $r('app.media.icon_aspect'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_resolution'),
        value: this.vm.resolutionLabel(),
        pending: this.vm.isPending(['choice', 'ratioIndex', 'longEdge', 'customRatioIndex', 'stretchToFill', 'resolutionHeightText']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.RESOLUTION);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_framerate'),
        tint: $r('app.color.tint_green'),
        title: $r('app.string.index_frame_rate'),
        value: this.vm.frameRateLabel(),
        pending: this.vm.isPending(['frameRateIndex']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.FRAME_RATE);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_speed'),
        tint: $r('app.color.tint_amber'),
        title: $r('app.string.index_video_bitrate'),
        value: this.vm.videoBitrateLabel(),
        pending: this.vm.isPending(['videoSliderMbps', 'videoCustomEnabled', 'videoCustomText']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.VIDEO_BITRATE);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_rotate'),
        tint: $r('app.color.tint_teal'),
        title: $r('app.string.index_record_orientation'),
        value: this.textOf(this.vm.orientationLabel()),
        pending: this.vm.isPending(['orientation', 'stretchToFill']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.ORIENTATION);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_chip'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_video_codec'),
        value: this.shortCodec(),
        pending: this.vm.isPending(['codecIndex']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.CODEC);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_folder'),
        tint: $r('app.color.tint_green'),
        title: $r('app.string.index_save_location'),
        value: this.shortSaveLocation(),
        pending: this.vm.isPending(['saveLocationIndex']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.SAVE_LOCATION);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })
  }

  @Builder
  buildAudioCards() {
    Column() {
      QuickCard({
        icon: $r('app.media.icon_mic'),
        tint: $r('app.color.tint_red'),
        title: $r('app.string.index_record_microphone'),
        isToggle: true,
        isOn: this.vm.micEnabled,
        pending: this.vm.isPending(['micEnabled']),
        onToggle: (value: boolean): void => {
          this.vm.micEnabled = value;
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_wave'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_sample_rate'),
        value: this.textOf(this.vm.sampleRateLabel()),
        pending: this.vm.isPending(['sampleRateIndex']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.SAMPLE_RATE);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_speaker'),
        tint: $r('app.color.tint_purple'),
        title: $r('app.string.index_channel_count'),
        value: this.textOf(this.vm.channelLabel()),
        pending: this.vm.isPending(['channelIndex']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.CHANNEL);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_speed'),
        tint: $r('app.color.tint_teal'),
        title: $r('app.string.index_audio_bitrate'),
        value: this.vm.audioBitrateLabel(),
        pending: this.vm.isPending(['audioBitrateKbps', 'audioBitrateText']),
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.AUDIO_BITRATE);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })
  }

  @Builder
  buildBehaviorCards() {
    Column() {
      QuickCard({
        icon: $r('app.media.icon_cursor'),
        tint: $r('app.color.tint_purple'),
        title: $r('app.string.index_show_mouse_pointer'),
        isToggle: true,
        isOn: this.vm.showCursor,
        pending: this.vm.isPending(['showCursor']),
        onToggle: (value: boolean): void => {
          this.vm.showCursor = value;
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_clock'),
        tint: $r('app.color.tint_purple'),
        title: $r('app.string.index_background_recording'),
        isToggle: true,
        isOn: this.vm.keepBackgroundRunning,
        pending: this.vm.isPending(['keepBackgroundRunning']),
        onToggle: (value: boolean): void => {
          this.vm.keepBackgroundRunning = value;
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_layers'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_pick_window'),
        isToggle: true,
        isOn: this.vm.pickWindow,
        pending: this.vm.isPending(['pickWindow']),
        onToggle: (value: boolean): void => {
          this.vm.pickWindow = value;
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_touch'),
        tint: $r('app.color.tint_orange'),
        title: $r('app.string.index_touch_guide'),
        showChevron: true,
        onCardClick: (): void => {
          this.openTouchGuide();
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })

    Column() {
      QuickCard({
        icon: $r('app.media.icon_log'),
        tint: $r('app.color.tint_teal'),
        title: $r('app.string.index_log_entry'),
        showChevron: true,
        onCardClick: (): void => {
          this.vm.openSheet(SheetTarget.LOG);
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })
  }

  @Builder
  buildOtherCards() {
    Column() {
      QuickCard({
        icon: $r('app.media.icon_code'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_source_code'),
        showChevron: true,
        onCardClick: (): void => {
          this.openSourceCode();
        }
      })
    }
    .width('48.5%')
    .margin({ bottom: QUICK_CARD_GAP })
  }

  @Builder
  buildSheetContent() {
    OptionSheet({
      vm: this.vm,
      logs: this.logs,
      onRequestClose: (): void => {
        // 走统一关闭入口：只有它会把 sheetClosing 立起来，让关闭途中的点击排队
        this.vm.closeSheet();
      }
    })
  }

  /** 版本号来自应用包信息，不写死在文案里，避免发版时三份语言文件对不上 */
  private aboutLine(): string {
    let version: string = '-';
    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      version = info.versionName;
    } catch (error) {
      console.error(`read version failed: ${(error as BusinessError).message}`);
    }
    return `LiteRecord ${version}`;
  }

  // ------------------------------------------------------------------
  // 页面级副作用：相册授权、路由跳转、外部浏览器
  // ------------------------------------------------------------------

  private onAlbumSaveClick(result: SaveButtonOnClickResult): void {
    if (this.session.isRecording() || this.session.isBusy()) {
      return;
    }
    if (result !== SaveButtonOnClickResult.SUCCESS) {
      this.appendLog(this.resolveText($r('app.string.index_log_album_auth_failed')));
      return;
    }
    this.startAlbumRecording();
  }

  private openTouchGuide(): void {
    this.getUIContext().getRouter().pushUrl({ url: 'ui/pages/TouchGuide' })
      .catch((error: BusinessError) => {
        console.error(`pushUrl failed: ${error.message}`);
      });
  }

  private openSourceCode(): void {
    const context: common.UIAbilityContext =
      this.getUIContext().getHostContext()! as common.UIAbilityContext;
    AbilityLauncher.openUrl(context, SOURCE_CODE_URL);
  }

  // ------------------------------------------------------------------
  // 录制控制
  // ------------------------------------------------------------------

  private toggleRecording(): void {
    if (this.session.isRecording()) {
      this.stopRecording();
    } else {
      this.startRecording();
    }
  }

  private startRecording(): void {
    const context: common.Context | undefined = this.resolveContext();
    if (context === undefined) {
      this.appendLog(this.resolveText($r('app.string.index_log_context_unavailable')));
      return;
    }
    this.appendLog(this.resolveText($r('app.string.index_log_starting')));

    const options: RecordingOptions = this.vm.buildOptions();
    // 参数由应用层管理：开始录制这一下把当前状态强制落一次盘（不等防抖）
    this.vm.flushPersist()
      .catch((error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_save_failed'), error.message));
      });

    this.session.start(context as common.UIAbilityContext, options, this.createObserver())
      .then((path: string) => {
        this.outputPath = path;
        this.appendLog(this.resolveText($r('app.string.index_log_recording_path'), path));
      })
      .catch((error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_start_failed'), error.message));
      });
  }

  /**
   * 相册直存：在 SaveButton 授权窗口内先创建媒体资源、拿到 fd，
   * 再把该 fd 传给录屏器。库侧通过 options.providedOutput 复用这个 fd。
   */
  private async startAlbumRecording(): Promise<void> {
    const context: common.Context | undefined = this.resolveContext();
    if (context === undefined) {
      this.appendLog(this.resolveText($r('app.string.index_log_context_unavailable')));
      return;
    }
    this.appendLog(this.resolveText($r('app.string.index_log_starting')));

    let output: OutputFile;
    try {
      output = await RecorderFileHelper.createInAlbum(context as common.UIAbilityContext,
        RecorderFileName.generate());
    } catch (error) {
      this.appendLog(this.resolveText($r('app.string.index_log_album_create_failed'),
        (error as BusinessError).message));
      return;
    }

    const options: RecordingOptions = this.vm.buildOptions();
    options.providedOutput = output;

    this.vm.flushPersist()
      .catch((error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_save_failed'), error.message));
      });

    this.session.start(context as common.UIAbilityContext, options, this.createObserver())
      .then((path: string) => {
        this.outputPath = path;
        this.appendLog(this.resolveText($r('app.string.index_log_recording_path'), path));
      })
      .catch((error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_start_failed'), error.message));
        this.cleanupAlbumResource(context as common.UIAbilityContext, output);
      });
  }

  /** 相册资源未进入有效录制时回收它，避免在相册里留下空白视频 */
  private cleanupAlbumResource(context: common.UIAbilityContext, output: OutputFile): void {
    // fd 已由录屏库在失败路径里关闭，这里只删除媒体库资源
    RecorderFileHelper.deleteInAlbum(context, output.path)
      .catch((error: BusinessError) => {
        console.error(`delete album asset failed: ${error.message}`);
      });
  }

  private stopRecording(): void {
    this.appendLog(this.resolveText($r('app.string.index_log_stopping')));
    this.session.stop()
      .then(() => {
        this.appendLog(this.resolveText($r('app.string.index_log_saved'), this.session.getOutputPath()));
      })
      .catch((error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_stop_failed'), error.message));
      });
  }

  /**
   * 只订阅事件（停止原因/错误）用于写日志与「已保存」提示。
   * 状态不再走回调：页面从 session.phase 读，session 内部已经常驻订阅了状态变化。
   */
  private createObserver(): RecorderObserver {
    return {
      onStopped: (reason: RecorderStopReason) => {
        const reasonText: string = this.resolveText(this.stopReasonLabel(reason));
        this.appendLog(this.resolveText($r('app.string.index_log_stopped_externally'), reasonText));
        // 取消不提示「已保存」：那次录制本来就没留下可用文件
        if (reason !== RecorderStopReason.CANCELED) {
          this.showSavedHint();
          this.publishSavedNotification();
        }
      },
      onError: (error: BusinessError) => {
        this.appendLog(this.resolveText($r('app.string.index_log_error'), error.code, error.message));
      }
    };
  }

  // ------------------------------------------------------------------
  // 上下文与日志
  // ------------------------------------------------------------------

  /**
   * 缓存式获取上下文。
   * getUIContext().getHostContext() 在 aboutToDisappear 阶段可能已失效，
   * 缓存首次拿到的实例可保证退出时保存参数仍然可用。
   */
  private resolveContext(): common.Context | undefined {
    if (this.cachedContext !== undefined) {
      return this.cachedContext;
    }
    try {
      const context = this.getUIContext().getHostContext();
      if (context !== undefined) {
        this.cachedContext = context;
      }
      return context;
    } catch (error) {
      console.error(`获取 Context 失败: ${(error as BusinessError).message}`);
      return undefined;
    }
  }

  /** 把带占位符的 string 资源解析成字符串（用于日志等运行时拼接场景） */
  private resolveText(resource: Resource, arg1?: string | number, arg2?: string | number): string {
    const context: common.Context | undefined = this.resolveContext();
    if (context === undefined) {
      return '';
    }
    return I18nUtil.getString(context, resource, arg1, arg2);
  }

  /** ResourceStr 转 string：卡片的值只接受纯文本，资源要先落到当前语言 */
  private textOf(value: ResourceStr): string {
    if (typeof value === 'string') {
      return value;
    }
    return this.resolveText(value as Resource);
  }

  private stopReasonLabel(reason: RecorderStopReason): Resource {
    switch (reason) {
      case RecorderStopReason.CANCELED:
        return $r('app.string.index_stop_reason_canceled');
      case RecorderStopReason.STOPPED_BY_USER:
        return $r('app.string.index_stop_reason_capsule');
      case RecorderStopReason.USER_SWITCHED:
        return $r('app.string.index_stop_reason_user_switched');
      default:
        return $r('app.string.index_stop_reason_unknown');
    }
  }

  private appendLog(message: string): void {
    const time: string = this.formatTime(new Date());
    const next: string[] = this.logs.concat(`[${time}] ${message}`);
    this.logs = next.length > MAX_LOG_LINES ? next.slice(next.length - MAX_LOG_LINES) : next;
  }

  private formatTime(date: Date): string {
    const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
    return `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`;
  }
}
