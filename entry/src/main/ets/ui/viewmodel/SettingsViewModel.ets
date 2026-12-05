import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { RecordingOptions, VideoCodec } from '../../recorder/RecordingTypes';
import { RecorderFileName } from '../../app/RecorderFileName';
import { RecorderOptionsStore, RecorderSettings } from '../../app/RecorderOptionsStore';
import {
  AUDIO_BITRATE,
  CHANNEL_COUNTS,
  CODEC_LABELS,
  DEFAULT_FRAME_RATE_INDEX,
  FRAME_RATES,
  KBPS_TO_BPS,
  MBPS_TO_BPS,
  SAMPLE_RATE_LABELS,
  SAMPLE_RATES,
  SAVE_LOCATION_SELECTABLE,
  UNIT_FPS,
  VIDEO_BITRATE,
  channelLabels,
  formatInteger,
  formatTenth,
  matchIndex,
  matchSaveLocation,
  normalizeBitrate,
  normalizeIntegerBitrate,
  normalizeSliderValue,
  orientationLabels,
  ratioLabels,
  saveLocationLabels,
  truncateToTenth
} from '../../app/RecorderOptionRules';
import {
  CHOICE_COUNT,
  CanvasSize,
  DEFAULT_CHOICE,
  DEFAULT_LONG_EDGE,
  DEFAULT_ORIENTATION,
  DisplayMetrics,
  RATIO_4_3,
  RATIO_DEVICE,
  RATIO_16_9,
  RatioSpec,
  RecordOrientation,
  ResolutionChoice,
  choiceLongEdge,
  choiceSize,
  deviceRatioLabel,
  heightFromLongEdge,
  isLandscapeCanvas,
  isLegalHeight,
  legalHeightsNear,
  longEdgeFromHeight,
  normalizeLongEdge,
  ratioOf,
  readDisplay,
  widthForHeight
} from '../../app/ResolutionRules';
import {
  SheetOption,
  SheetTarget,
  buildSheetOptions,
  frameRateOptions,
  orientationOptions,
  sheetTitleOf
} from '../../app/RecorderSheetSpec';

/**
 * 「关闭中」状态的最长等待时间（ms）。
 *
 * 只是兜底：正常路径由 `onDisappear` 收尾，但如果退场动画被打断/回调丢失，
 * 不能让 `sheetClosing` 永远为 true —— 那会让所有入口都变成"只排队不开"。
 * 600ms 足以覆盖退场动画。
 */
const SHEET_CLOSE_GUARD_MS: number = 600;

/** 参数自动保存的防抖窗口（ms）：滑块、输入框会连续触发，攒一下再写 */
const AUTOSAVE_DEBOUNCE_MS: number = 300;

const DOMAIN: number = 0x0000;
const TAG: string = 'SettingsViewModel';

/**
 * 设置页的状态与参数逻辑（应用层）。
 *
 * 13 项设置集中在本类，字段用 @Trace 标注；子组件只接一个 `@Param vm`，
 * 直接读 `vm.xxx`、直接写 `vm.xxx = y`。@Trace 把刷新粒度精确到字段，
 * 改一个开关不会让整页重绘。
 *
 * 职责只有三件：参数取值、合法性校验、界面单位与库单位的换算。
 * 本类不持有 RecorderSession，也不做录制控制：那是页面（编排层）的职责。
 */
@ObservedV2
export class SettingsViewModel {
  // ------------------------------------------------------------------
  // 设置项（与 RecordingOptions 的字段一一对应，只是单位换成界面单位）
  // ------------------------------------------------------------------

  /**
   * 分辨率 = 长宽比 + 长边。**不含方向**。
   *
   * 短边由比例推导（长边 × 短:长），所以没有单独的「宽/高」字段：
   * 宽高是「方向把长边摆在横向还是纵向」之后才出现的概念，
   * 存成宽高会让换方向时必须交换两个数，很容易漏掉一处。
   *
   * 注意：`ratioIndex` / `longEdge` 只服务于**自定义**模式。选常用档位时，
   * 这两项会被写成该档位的等价值（作为切到自定义时的起点），真正生效的是 `choice`。
   */
  @Trace ratioIndex: number = RATIO_16_9;
  @Trace longEdge: number = DEFAULT_LONG_EDGE;

  /**
   * 自定义模式**专用**的比例，与 `ratioIndex` 分开存。
   *
   * `ratioIndex` 是「此刻生效的比例」，选常用档位时会被改写成档位对应的比例；
   * 这个字段只在用户于自定义里改比例时更新，并且要持久化——
   * 否则用户上次在自定义里选过 4:3，下次选个常用档位再进自定义，
   * 那个 4:3 就被档位比例冲掉了。
   */
  @Trace customRatioIndex: number = RATIO_16_9;

  /**
   * 当前选中的分辨率项（5 个常用档位 + 自定义）。
   *
   * 引入 `choice` 而不是「用 ratioIndex + longEdge 反推选中项」，
   * 是因为近似档位（1920 + 设备比例）的 short 边要取整，
   * 反推时永远对不上严格比例，会出现「明明是 1080p，列表却一个都没选中」。
   */
  @Trace choice: ResolutionChoice = DEFAULT_CHOICE;

  /** 录制方向：只决定画布怎么摆，与分辨率解耦 */
  @Trace orientation: RecordOrientation = DEFAULT_ORIENTATION;

  /** 是否把画面拉伸铺满画布；关掉则保持比例、多余处留黑边 */
  @Trace stretchToFill: boolean = true;

  /**
   * 分辨率弹层里「高度」输入框的文本缓冲。
   *
   * 与 `videoCustomText` 同一套思路：输入过程中可能非法，非法值**不写回** longEdge，
   * 所以界面允许暂时停在红色状态，松手时再收敛。
   */
  @Trace resolutionHeightText: string = '';

  /**
   * 视频码率有两个来源，分开存：
   * - 未启用自定义：滑块值（整数 Mbps）就是最终值；
   * - 启用自定义：滑块置灰，输入框里的值（1 位小数）才是最终值。
   *
   * 分开存的好处是来回切换「自定义」时两边互不污染，
   * 取消勾选就回到用户上次拖到的挡位，而不是被自定义值覆盖。
   */
  @Trace videoSliderMbps: number = 10;
  @Trace videoCustomEnabled: boolean = false;
  @Trace videoCustomText: string = '10.0';

  @Trace frameRateIndex: number = DEFAULT_FRAME_RATE_INDEX;
  @Trace showCursor: boolean = true;

  @Trace micEnabled: boolean = false;
  @Trace sampleRateIndex: number = 0;
  @Trace channelIndex: number = 1;
  /** 音频码率（kbps，整数），与弹层里的自定义输入框保持同步 */
  @Trace audioBitrateKbps: number = 96;
  @Trace audioBitrateText: string = '96';

  @Trace codecIndex: number = 0;
  @Trace saveLocationIndex: number = 0;
  @Trace keepBackgroundRunning: boolean = true;

  /** 录制前是否弹窗口选择器（只录某个应用，而不是整屏） */
  @Trace pickWindow: boolean = false;

  // ------------------------------------------------------------------
  // 底部弹层状态
  // ------------------------------------------------------------------

  @Trace sheetVisible: boolean = false;
  @Trace sheetTarget: SheetTarget = SheetTarget.NONE;
  @Trace sheetTitle: ResourceStr = '';
  @Trace sheetOptions: SheetOption[] = [];

  /**
   * 弹层的「打开序号」，每次 `openSheet` 真正执行时自增。
   *
   * 目前只服务于 `OptionSheet` 的 `@Monitor`：弹层每次重新显示时把下拉位移清零，
   * 否则手势关闭留下的偏移会让新面板一浮上来就"陷"下去一截。
   */
  @Trace sheetOpenSeq: number = 0;

  /**
   * 关闭动画是否还在进行。
   *
   * bindSheet 的消失带退场动画，这段时间里它仍占着状态：此时再把 `sheetVisible`
   * 置 true 不会让它重新展开，只会让「意图」与「实际」脱节——
   * 一旦脱节，之后所有入口都会变成 `true → true`（值没变化），**点什么都打不开**。
   * 所以关闭途中收到的打开请求必须先记下来，等 `finishSheetClose()` 再兑现。
   */
  @Trace sheetClosing: boolean = false;

  /** 关闭动画期间用户点的入口，等关完再打开；`NONE` 表示没有积压 */
  @Trace pendingSheetTarget: SheetTarget = SheetTarget.NONE;

  /** 进入「关闭中」的时间戳，仅用于超时兜底，不参与渲染 */
  private sheetClosingAt: number = 0;

  // ------------------------------------------------------------------
  // 自动持久化
  // ------------------------------------------------------------------

  /**
   * 落盘用的上下文，由页面在 `restore()` 时注入。
   * 未注入（页面还没拿到 context）时不做自动保存，避免把半初始化状态写进去。
   */
  private persistContext?: common.Context;

  /** 防抖定时器 id；-1 表示没有待执行的写入 */
  private autosaveTimer: number = -1;

  /**
   * 是否正在回填持久化数据。
   *
   * `applySettings()` 会连续改十几个 @Trace 字段，每个都会触发下面的 @Monitor；
   * 回填期间一律不落盘——既没必要，也可能把「回填到一半」的状态写回去。
   */
  private restoring: boolean = false;

  // ------------------------------------------------------------------
  // 录制中被改动的字段（用于卡片上的「下次录制生效」提示）
  // ------------------------------------------------------------------

  /** 是否处于「记录改动」状态：进入录制时开，退出录制时关 */
  private capturePending: boolean = false;

  /**
   * 本次录制期间被改动过的字段名（不带 `vm.` 前缀）。
   *
   * 只用于界面提示，不落盘：录制一结束就清空——那时提示「下次录制生效」
   * 已经没有意义了，下一次录制就是「下次」。
   */
  @Trace pendingFields: string[] = [];

  /**
   * 参数一变就排一次保存。
   *
   * 保存时机是「改了就存」，不依赖退出：`aboutToDisappear` 只在页面被正常销毁时回调，
   * 从多任务列表划掉应用、系统回收进程、`aa force-stop` 都不会走到那里。
   *
   * 监听的路径 = `buildSettings()` 的全部输入。新增设置项时必须同步加到这行，
   * 否则那一项不会自动保存（只会等退出时的兜底）。
   */
  @Monitor('ratioIndex', 'longEdge', 'choice', 'customRatioIndex', 'orientation',
    'stretchToFill', 'videoSliderMbps', 'videoCustomEnabled', 'videoCustomText',
    'frameRateIndex', 'showCursor', 'micEnabled', 'sampleRateIndex', 'channelIndex',
    'audioBitrateKbps', 'codecIndex', 'saveLocationIndex', 'keepBackgroundRunning', 'pickWindow')
  onSettingsChanged(monitor: IMonitor): void {
    this.schedulePersist();
    // 录制中改的参数不会影响正在写的那一路，只会在下一次录制生效。
    // 页面据此在对应卡片上提示「下次录制生效」，所以要把「哪些字段被动过」记下来。
    if (!this.capturePending) {
      return;
    }
    const next: string[] = this.pendingFields.slice();
    monitor.dirty.forEach((path: string) => {
      const field: string = path.substring(path.lastIndexOf('.') + 1);
      if (!next.includes(field)) {
        next.push(field);
      }
    });
    this.pendingFields = next;
  }

  /**
   * 开始记录「录制中被改动的字段」。
   *
   * 由页面在进入录制时调用、退出录制时清空。放在 ViewModel 而不是页面，
   * 是为了复用上面那行 @Monitor 的完整路径列表——页面上再抄一份必然漏项，
   * 而漏项不会报错，只会表现为「这张卡片不提示下次生效」。
   */
  beginPendingCapture(): void {
    this.capturePending = true;
    this.pendingFields = [];
  }

  endPendingCapture(): void {
    this.capturePending = false;
    this.pendingFields = [];
  }

  /** 某个卡片对应的字段里，是否有在本次录制中被改过的 */
  isPending(fields: string[]): boolean {
    return fields.some((field: string) => this.pendingFields.includes(field));
  }

  /** 防抖排队：窗口内多次改动只落盘最后一次 */
  private schedulePersist(): void {
    if (this.restoring || this.persistContext === undefined) {
      return;
    }
    if (this.autosaveTimer !== -1) {
      clearTimeout(this.autosaveTimer);
    }
    this.autosaveTimer = setTimeout(() => {
      this.autosaveTimer = -1;
      this.persistNow();
    }, AUTOSAVE_DEBOUNCE_MS);
  }

  /**
   * 立即落盘，并取消待执行的防抖任务。
   *
   * 用于「退出页面」「开始录制」这类要求此刻状态已经写下去的时刻——
   * 它们不能等 300ms，否则进程随时可能被回收。
   *
   * @returns 写入完成时 resolve；调用方可以 await 或 `.catch` 记日志。
   *   未注入上下文（页面还没拿到 context）时直接 resolve。
   */
  flushPersist(): Promise<void> {
    if (this.autosaveTimer !== -1) {
      clearTimeout(this.autosaveTimer);
      this.autosaveTimer = -1;
    }
    const context: common.Context | undefined = this.persistContext;
    if (context === undefined) {
      return Promise.resolve();
    }
    return RecorderOptionsStore.save(context, this.buildSettings());
  }

  /** 防抖到期后的写盘；失败只记日志，不打断交互 */
  private persistNow(): void {
    const context: common.Context | undefined = this.persistContext;
    if (context === undefined) {
      return;
    }
    RecorderOptionsStore.save(context, this.buildSettings())
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, `persist failed: ${error.message}`);
      });
  }

  // ------------------------------------------------------------------
  // 带 i18n 的静态数据：构造时求值一次，避免每次渲染都新建数组
  // ------------------------------------------------------------------

  /**
   * 屏幕度量，构造时量一次。
   *
   * 界面展示（行上的「1080 × 1920」、弹层里的宽高）用这份缓存，避免每次 build 都走一次
   * display 同步查询；真正下发参数时（buildSettings）会重新读一次，
   * 保证「跟随屏幕」用的是录制启动那一刻的朝向。
   */
  private metrics: DisplayMetrics = readDisplay();

  private readonly ratioLabelList: ResourceStr[] = ratioLabels();
  private readonly orientationLabelList: ResourceStr[] = orientationLabels();
  private readonly channelLabelList: ResourceStr[] = channelLabels();
  private readonly saveLocationLabelList: ResourceStr[] = saveLocationLabels();

  constructor() {
    // 让自定义字段从一开始就与默认档位对齐。
    // 少了这一步，默认的「跟随系统」只是 choice 上的标记，ratioIndex / longEdge
    // 还停在 16:9 + 1920，用户点「自定义」时会从设备原始分辨率骤然跳到 1080 × 1920。
    this.selectChoice(this.choice);
  }

  /**
   * 重新量一次屏幕。
   *
   * 展示用缓存和下发用实测必须同口径，否则「跟随屏幕」会出现
   * 「界面写 1080 × 1920、实际录出 1920 × 1080」这种对不上的情况：
   * 缓存是页面创建那一刻量的，之后用户完全可能已经转过屏。
   * 打开分辨率 / 方向弹层前重新量一次，让弹层里的宽高与方向提示
   * 对齐「现在这一刻」的朝向。
   *
   * 设备比例下长边与朝向无关（longSide 恒为较长的一边），重测不改变结果。
   */
  refreshMetrics(): void {
    this.metrics = readDisplay();
    this.syncResolutionHeight();
  }

  // ------------------------------------------------------------------
  // 展示用的派生值
  // ------------------------------------------------------------------

  /** 当前长宽比（已化简） */
  private ratio(): RatioSpec {
    return ratioOf(this.ratioIndex, this.metrics);
  }

  /** 当前方向下画布是否横置 */
  private landscapeNow(): boolean {
    return isLandscapeCanvas(this.orientation, this.metrics);
  }

  /**
   * 当前选择项在当前方向下的实际画布尺寸。
   *
   * 一律走 `choiceSize()`：常用档位、跟随系统、自定义三种来源的宽高都在那里算，
   * 这里再自己拼一套必然会和列表对不上。
   */
  private currentSize(): CanvasSize {
    return choiceSize(this.choice, this.ratioIndex, this.longEdge, this.metrics, this.landscapeNow());
  }

  /** 指定选择项在当前方向下的尺寸（列表渲染用） */
  choiceSizeAt(choice: ResolutionChoice): CanvasSize {
    return choiceSize(choice, this.ratioIndex, this.longEdge, this.metrics, this.landscapeNow());
  }

  /**
   * 行上展示的实际输出分辨率。
   *
   * 显示的是「画布」而不是「预设」：用户选了 1920 的长边 + 竖屏，
   * 这里就应该是 1080 × 1920，否则行上和实际录出来的视频对不上。
   */
  resolutionLabel(): string {
    const size: CanvasSize = this.currentSize();
    return `${size.width} × ${size.height}`;
  }

  /** 当前长宽比文案 */
  ratioLabel(): ResourceStr {
    return this.ratioLabelList[this.ratioIndex];
  }

  /** 当前录制方向文案 */
  orientationLabel(): ResourceStr {
    return this.orientationLabelList[this.orientation];
  }

  /** 当前帧率文案 */
  frameRateLabel(): string {
    return `${FRAME_RATES[this.frameRateIndex]} ${UNIT_FPS}`;
  }

  /** 当前采样率文案 */
  sampleRateLabel(): ResourceStr {
    return SAMPLE_RATE_LABELS[this.sampleRateIndex];
  }

  /** 当前声道数文案 */
  channelLabel(): ResourceStr {
    return this.channelLabelList[this.channelIndex];
  }

  /** 当前保存位置文案 */
  saveLocationLabel(): ResourceStr {
    return this.saveLocationLabelList[this.saveLocationIndex];
  }

  /** 当前编码格式文案 */
  codecLabel(): ResourceStr {
    return CODEC_LABELS[this.codecIndex];
  }

  // ------------------------------------------------------------------
  // 分辨率：常用档位 + 自定义
  // ------------------------------------------------------------------

  /** 是否处于「自定义」：只有这时才暴露长宽比与高度输入 */
  customMode(): boolean {
    return this.choice === ResolutionChoice.CUSTOM;
  }

  /**
   * 档位在列表里的文案。
   *
   * 显示的是**该档位在当前方向下的实际宽高**，和行上、预览卡同口径：
   * 竖屏下 1920 档就写 1080 × 1920，而不是 1920 × 1080——
   * 否则用户选了「1920 × 1080」却录出竖屏，会以为没生效。
   */
  choiceLabel(choice: ResolutionChoice): ResourceStr {
    if (choice === ResolutionChoice.CUSTOM) {
      return $r('app.string.index_resolution_custom');
    }
    const size: CanvasSize = this.choiceSizeAt(choice);
    return `${size.width} × ${size.height}`;
  }

  /** 列表顺序：跟随系统置顶，其余按长边从大到小，自定义垫底 */
  choiceList(): ResolutionChoice[] {
    return [
      ResolutionChoice.FOLLOW_SYSTEM,
      ResolutionChoice.FHD_16_9,
      ResolutionChoice.HD_16_9,
      ResolutionChoice.FHD_DEVICE,
      ResolutionChoice.HD_DEVICE,
      ResolutionChoice.CUSTOM
    ];
  }

  isChoiceSelected(choice: ResolutionChoice): boolean {
    return this.choice === choice;
  }

  /** 是否要给这一项挂「跟随系统」徽标 */
  isFollowSystem(choice: ResolutionChoice): boolean {
    return choice === ResolutionChoice.FOLLOW_SYSTEM;
  }

  /**
   * 选中一个档位。
   *
   * 选常用档位时把等价的「比例 + 长边」写回当前字段，作为切到自定义时的起点；
   * 但**不动 `customRatioIndex`**——用户上次在自定义里选的比例要留着，
   * 下次进自定义仍然恢复成那个（见 `selectChoice(CUSTOM)` 分支）。
   */
  selectChoice(choice: ResolutionChoice): void {
    this.choice = choice;
    if (choice === ResolutionChoice.CUSTOM) {
      // 恢复用户上次在自定义里选的比例，再按该比例收敛长边
      this.ratioIndex = this.customRatioIndex;
      this.normalizeResolution();
      return;
    }
    const wide16x9: boolean = choice === ResolutionChoice.FHD_16_9 || choice === ResolutionChoice.HD_16_9;
    this.ratioIndex = wide16x9 ? RATIO_16_9 : RATIO_DEVICE;
    const long: number = choiceLongEdge(choice);
    this.longEdge = long > 0 ? long : this.metrics.longSide;
    this.syncResolutionHeight();
  }

  /**
   * 长宽比选项文案。
   *
   * 「遵循设备」要带上真实比例（如 347 : 153），
   * 否则用户不知道那到底是 16:9 还是别的什么。
   */
  ratioOptionLabel(index: number): ResourceStr {
    if (index === RATIO_DEVICE) {
      return $r('app.string.index_ratio_device_full', deviceRatioLabel(this.metrics));
    }
    return this.ratioLabelList[index];
  }

  /**
   * 当前比例的展示名，如 `16 : 9` / `4 : 3` / `347 : 153`。
   *
   * 用在「宽度不是整数」的提示里：不写清楚按哪个比例算的，
   * 用户刚切过比例时会怀疑检查器还停在旧比例上。
   */
  ratioName(): string {
    const ratio: RatioSpec = this.ratio();
    return `${ratio.longSide} : ${ratio.shortSide}`;
  }

  /** 当前方向下的高度（宽由它按比例算出来） */
  private currentHeight(): number {
    return heightFromLongEdge(this.longEdge, this.ratio(), this.landscapeNow());
  }

  /** 把 longEdge 换算成当前方向的高度并回填输入框 */
  private syncResolutionHeight(): void {
    this.resolutionHeightText = `${this.currentHeight()}`;
  }

  /**
   * 只读的宽度展示值。
   *
   * 这个数不给用户编辑：宽度是「高度 × 比例」的结果，
   * 让它可输入等于让用户同时改两个互相约束的量。
   */
  resolutionWidthLabel(): string {
    return `${this.currentSize().width}`;
  }

  /**
   * 高度输入是否非法。
   *
   * 判定标准只有一条：代回长宽比后宽度必须是整数（并且两侧都在编码器范围内）。
   * 这里刻意**不做四舍五入**——悄悄改一个像素就等于悄悄改了用户指定的长宽比。
   */
  resolutionHeightInvalid(): boolean {
    const parsed: number = Number(this.resolutionHeightText);
    if (!Number.isInteger(parsed) || parsed <= 0) {
      return true;
    }
    return !isLegalHeight(parsed, this.ratio(), this.landscapeNow());
  }

  /**
   * 是否要把输入框标红并给推荐值。
   *
   * 与 `resolutionHeightInvalid()` 的区别只看一条：**空输入不算错**。
   * 用户清空重输的瞬间会经过空串，若按非法处理，红框和推荐值会闪一下，
   * 像是操作出了问题。空输入交给 `commitResolutionHeight()` 静默回填即可。
   */
  showHeightError(): boolean {
    if (this.resolutionHeightText.length === 0) {
      return false;
    }
    return this.resolutionHeightInvalid();
  }

  /** 非法输入时用于提示的宽度值（保留 1 位小数，让用户看出差在哪） */
  resolutionInvalidWidthLabel(): string {
    const parsed: number = Number(this.resolutionHeightText);
    if (!Number.isInteger(parsed) || parsed <= 0) {
      return '—';
    }
    return formatTenth(widthForHeight(parsed, this.ratio(), this.landscapeNow()));
  }

  /** 输入过程中的即时写入：只有合法值才落到 longEdge */
  onResolutionHeightText(text: string): void {
    this.resolutionHeightText = text;
    const parsed: number = Number(text);
    if (!Number.isInteger(parsed) || parsed <= 0) {
      return;
    }
    if (!isLegalHeight(parsed, this.ratio(), this.landscapeNow())) {
      return;
    }
    this.longEdge = longEdgeFromHeight(parsed, this.ratio(), this.landscapeNow());
  }

  /** 输入结束仍是非法值时不保留脏数据，回落到上一个合法高度 */
  commitResolutionHeight(): void {
    if (this.resolutionHeightInvalid()) {
      this.syncResolutionHeight();
    }
  }

  /** 就近的合法高度，供非法输入时推荐（最多两个） */
  suggestedHeights(): number[] {
    const parsed: number = Number(this.resolutionHeightText);
    if (!Number.isInteger(parsed) || parsed <= 0) {
      return [];
    }
    return legalHeightsNear(parsed, this.ratio(), this.landscapeNow());
  }

  /** 点「推荐值」直接套用 */
  applySuggestedHeight(height: number): void {
    this.longEdge = longEdgeFromHeight(height, this.ratio(), this.landscapeNow());
    this.syncResolutionHeight();
  }

  /** 切换长宽比（仅自定义模式可见）：同时记进「自定义专用比例」 */
  applyRatio(index: number): void {
    this.ratioIndex = index;
    this.customRatioIndex = index;
    this.normalizeResolution();
  }

  /**
   * 把长边收敛到当前比例下的合法值。
   *
   * **不再对「遵循设备」做特殊处理**：以前会把它钉死在设备长边，
   * 连带把高度输入置灰、让常用档位失效。现在设备比例就是一种普通比例，
   * 长边照样能改，只是合法值的间隔更大（本机 347:153 下是 694 的倍数）。
   */
  private normalizeResolution(): void {
    this.longEdge = normalizeLongEdge(this.longEdge, this.ratio());
    this.syncResolutionHeight();
  }

  // ------------------------------------------------------------------
  // 底部弹层
  // ------------------------------------------------------------------

  openSheet(target: SheetTarget): void {
    // 退场动画还没走完：先记下来，等 onDisappear 收尾时再真正打开。
    // 直接置 true 不会让 bindSheet 重新展开，反而把状态卡死（所有入口都点不动）。
    if (this.sheetClosing) {
      // 兜底：万一 onDisappear 因为动画被打断而没来，不能让弹层永远打不开。
      // 600ms 足够覆盖退场动画，超过就认为关闭早已结束，直接放行。
      if (Date.now() - this.sheetClosingAt < SHEET_CLOSE_GUARD_MS) {
        this.pendingSheetTarget = target;
        return;
      }
      this.sheetClosing = false;
    }
    // 分辨率与方向的展示依赖屏幕朝向，打开前重测一次，避免展示与实际下发不一致
    if (target === SheetTarget.RESOLUTION || target === SheetTarget.ORIENTATION) {
      this.refreshMetrics();
    }
    this.sheetTarget = target;
    this.sheetTitle = sheetTitleOf(target);
    this.sheetOptions = this.hasOptionList(target) ? this.sheetOptionsFor(target) : [];
    this.sheetOpenSeq++;
    this.sheetVisible = true;
  }

  /**
   * 统一关闭入口。
   *
   * 所有关闭路径（点「完成」、选中列表项、手势降层）都要走这里，
   * 因为必须把 `sheetClosing` 立起来，`openSheet` 才知道该不该排队。
   */
  closeSheet(): void {
    if (!this.sheetVisible) {
      return;
    }
    this.sheetClosing = true;
    this.sheetClosingAt = Date.now();
    this.sheetVisible = false;
  }

  /**
   * 关闭动画结束时由页面调用（`onDisappear`）。
   *
   * 这是「弹层真的关掉了」的唯一可靠信号，所以在这里：
   * 1. 无条件把状态同步成「已关闭」；
   * 2. 兑现关闭期间积压的打开请求——用户那一下点击不能白点。
   */
  finishSheetClose(): void {
    this.sheetVisible = false;
    this.sheetClosing = false;
    const pending: SheetTarget = this.pendingSheetTarget;
    if (pending !== SheetTarget.NONE) {
      this.pendingSheetTarget = SheetTarget.NONE;
      this.openSheet(pending);
    }
  }

  /**
   * 只有「从固定列表里挑一项」的弹层需要选项。
   * 日志是只读内容，两个码率弹层各有自己的控件，都不走选项列表。
   */
  private hasOptionList(target: SheetTarget): boolean {
    switch (target) {
      case SheetTarget.FRAME_RATE:
      case SheetTarget.SAMPLE_RATE:
      case SheetTarget.CHANNEL:
      case SheetTarget.CODEC:
      case SheetTarget.SAVE_LOCATION:
      case SheetTarget.ORIENTATION:
        return true;
      default:
        return false;
    }
  }

  /**
   * 每个弹层的选项列表。
   *
   * 「当前选中哪一项」由本类自己提供，
   * 「标签 + 选中标记」的拼装交给 buildSheetOptions，
   * 避免每个分支各写一遍结构完全相同的 map。
   */
  private sheetOptionsFor(target: SheetTarget): SheetOption[] {
    switch (target) {
      case SheetTarget.FRAME_RATE:
        return frameRateOptions(this.frameRateIndex);
      case SheetTarget.SAMPLE_RATE:
        return buildSheetOptions(SAMPLE_RATE_LABELS, this.sampleRateIndex);
      case SheetTarget.CHANNEL:
        return buildSheetOptions(this.channelLabelList, this.channelIndex);
      case SheetTarget.CODEC:
        return buildSheetOptions(CODEC_LABELS, this.codecIndex);
      case SheetTarget.SAVE_LOCATION:
        return buildSheetOptions(this.saveLocationLabelList, this.saveLocationIndex);
      case SheetTarget.ORIENTATION:
        return orientationOptions(this.orientation as number);
      default:
        return [];
    }
  }

  /** 选中即写回对应状态，并关闭弹层 */
  applySheetIndex(index: number): void {
    switch (this.sheetTarget) {
      case SheetTarget.FRAME_RATE:
        this.frameRateIndex = index;
        break;
      case SheetTarget.SAMPLE_RATE:
        this.sampleRateIndex = index;
        break;
      case SheetTarget.CHANNEL:
        this.channelIndex = index;
        break;
      case SheetTarget.CODEC:
        this.codecIndex = index;
        break;
      case SheetTarget.SAVE_LOCATION:
        this.saveLocationIndex = index;
        break;
      case SheetTarget.ORIENTATION:
        this.applyOrientation(index);
        break;
      default:
        break;
    }
    this.closeSheet();
  }

  /**
   * 换方向。
   *
   * 长边不变、比例不变，所以分辨率本身没动；变的只是「长边摆在横向还是纵向」，
   * 于是弹层里的高度会跟着宽高互换 —— 这是解耦后的正常表现，不是 bug。
   */
  private applyOrientation(index: number): void {
    this.orientation = this.toOrientation(index);
    this.syncResolutionHeight();
  }

  /** number → RecordOrientation，越界一律回落到自动 */
  private toOrientation(index: number): RecordOrientation {
    switch (index) {
      case 1:
        return RecordOrientation.LANDSCAPE;
      case 2:
        return RecordOrientation.PORTRAIT;
      default:
        return RecordOrientation.AUTO;
    }
  }

  // ------------------------------------------------------------------
  // 视频码率：滑块（整数挡位）+ 自定义输入（1 位小数）
  // ------------------------------------------------------------------

  /** 最终生效值（Mbps）：自定义优先，文本非法时回落到滑块挡位 */
  videoBitrateValue(): number {
    if (!this.videoCustomEnabled) {
      return this.videoSliderMbps;
    }
    const parsed: number = Number.parseFloat(this.videoCustomText);
    return isNaN(parsed) ? this.videoSliderMbps : normalizeBitrate(parsed, VIDEO_BITRATE);
  }

  /** 行内与弹层展示用：整数不带小数，自定义值保留 1 位 */
  videoBitrateLabel(): string {
    const value: number = this.videoBitrateValue();
    const text: string = Number.isInteger(value) ? `${value}` : formatTenth(value);
    return `${text} ${VIDEO_BITRATE.unit}`;
  }

  /** 滑块吸附到整数挡位；未启用自定义时同步输入框，便于切换时接着改 */
  onVideoSlider(value: number): void {
    const next: number = normalizeSliderValue(value, VIDEO_BITRATE);
    this.videoSliderMbps = next;
    if (!this.videoCustomEnabled) {
      this.videoCustomText = formatTenth(next);
    }
  }

  /** 勾选自定义时把当前挡位带进输入框；取消勾选则回落到滑块值 */
  onVideoCustomToggle(enabled: boolean): void {
    if (enabled) {
      this.videoCustomText = formatTenth(this.videoSliderMbps);
    }
    this.videoCustomEnabled = enabled;
  }

  onVideoCustomText(text: string): void {
    this.videoCustomText = text;
  }

  /** 输入结束：收敛到 [min, max] 并保留 1 位小数（多余位数舍去） */
  commitVideoCustom(): void {
    if (!this.videoCustomEnabled) {
      return;
    }
    const parsed: number = Number.parseFloat(this.videoCustomText);
    const next: number = isNaN(parsed) ? this.videoSliderMbps : normalizeBitrate(parsed, VIDEO_BITRATE);
    this.videoCustomText = formatTenth(next);
  }

  // ------------------------------------------------------------------
  // 音频码率：固定挡位 + 自定义整数输入
  // ------------------------------------------------------------------

  /** 音频码率展示文案 */
  audioBitrateLabel(): string {
    return `${this.audioBitrateKbps} ${AUDIO_BITRATE.unit}`;
  }

  /** 点固定挡位：立即生效，弹层保持打开，方便继续对比或改自定义值 */
  applyAudioPreset(kbps: number): void {
    const next: number = normalizeIntegerBitrate(kbps, AUDIO_BITRATE);
    this.audioBitrateKbps = next;
    this.audioBitrateText = formatInteger(next);
  }

  onAudioText(text: string): void {
    this.audioBitrateText = text;
    const parsed: number = Number.parseFloat(text);
    if (!isNaN(parsed)) {
      this.audioBitrateKbps = normalizeIntegerBitrate(parsed, AUDIO_BITRATE);
    }
  }

  /** 输入结束：收敛成 16–320 的整数并回填 */
  commitAudioText(): void {
    const parsed: number = Number.parseFloat(this.audioBitrateText);
    const next: number = isNaN(parsed) ? this.audioBitrateKbps : normalizeIntegerBitrate(parsed, AUDIO_BITRATE);
    this.audioBitrateKbps = next;
    this.audioBitrateText = formatInteger(next);
  }

  // ------------------------------------------------------------------
  // 持久化与参数组装（全部属于应用层职责）
  // ------------------------------------------------------------------

  /** 从各状态组装出可持久化的设置（不含 fileName） */
  buildSettings(): RecorderSettings {
    const size: CanvasSize = this.resolveSize();
    const settings: RecorderSettings = {
      frameWidth: size.width,
      frameHeight: size.height,
      followRotation: this.orientation === RecordOrientation.AUTO,
      stretchToFill: this.stretchToFill,
      choice: this.choice as number,
      ratioIndex: this.ratioIndex,
      customRatioIndex: this.customRatioIndex,
      longEdge: this.longEdge,
      orientation: this.orientation as number,
      videoBitrate: Math.round(this.videoBitrateValue() * MBPS_TO_BPS),
      frameRate: FRAME_RATES[this.frameRateIndex],
      videoCodec: this.codecIndex === 1 ? VideoCodec.H265 : VideoCodec.H264,
      showCursor: this.showCursor,
      audioSampleRate: SAMPLE_RATES[this.sampleRateIndex],
      audioChannelCount: CHANNEL_COUNTS[this.channelIndex],
      audioBitrate: Math.round(this.audioBitrateKbps * KBPS_TO_BPS),
      micEnabled: this.micEnabled,
      saveLocation: SAVE_LOCATION_SELECTABLE[this.saveLocationIndex],
      keepBackgroundRunning: this.keepBackgroundRunning,
      pickWindow: this.pickWindow
    };
    return settings;
  }

  /** 在设置之上补一个本次录制的文件名，得到库需要的完整参数 */
  buildOptions(): RecordingOptions {
    const settings: RecorderSettings = this.buildSettings();
    const options: RecordingOptions = {
      frameWidth: settings.frameWidth,
      frameHeight: settings.frameHeight,
      followRotation: settings.followRotation,
      stretchToFill: settings.stretchToFill,
      videoBitrate: settings.videoBitrate,
      frameRate: settings.frameRate,
      videoCodec: settings.videoCodec,
      showCursor: settings.showCursor,
      audioSampleRate: settings.audioSampleRate,
      audioChannelCount: settings.audioChannelCount,
      audioBitrate: settings.audioBitrate,
      micEnabled: settings.micEnabled,
      saveLocation: settings.saveLocation,
      keepBackgroundRunning: settings.keepBackgroundRunning,
      pickWindow: settings.pickWindow,
      fileName: RecorderFileName.generate()
    };
    return options;
  }

  /**
   * 把当前选择项解析成实际下发的画布宽高。
   *
   * 这里**重新读一次**屏幕而不是用构造时的缓存：「跟随系统」的语义是
   * 「按录制启动那一刻的屏幕」，缓存可能是几分钟前（甚至是另一种朝向）的量测值。
   */
  private resolveSize(): CanvasSize {
    const metrics: DisplayMetrics = readDisplay();
    return choiceSize(this.choice, this.ratioIndex, this.longEdge, metrics,
      isLandscapeCanvas(this.orientation, metrics));
  }

  /**
   * 把持久化的设置回填到各字段。
   *
   * 数据完整性已由 RecorderOptionsStore 校验（版本号 + 字段类型），
   * 能走到这里说明 saved 的每个字段都是有效值。
   */
  applySettings(saved: RecorderSettings): void {
    // 码率按界面单位还原并重新收敛（历史数据可能超出当前上下限）
    const mbps: number = normalizeBitrate(truncateToTenth(saved.videoBitrate / MBPS_TO_BPS), VIDEO_BITRATE);
    // 带小数的历史值（0.1 Mbps 精度）自动落到「自定义」，整数则回到滑块挡位
    this.videoCustomEnabled = Math.abs(mbps - Math.round(mbps)) > 0.0001;
    this.videoSliderMbps = Math.round(mbps);
    this.videoCustomText = formatTenth(mbps);

    const kbps: number = normalizeIntegerBitrate(saved.audioBitrate / KBPS_TO_BPS, AUDIO_BITRATE);
    this.audioBitrateKbps = kbps;
    this.audioBitrateText = formatInteger(kbps);

    this.frameRateIndex = matchIndex(FRAME_RATES, saved.frameRate, DEFAULT_FRAME_RATE_INDEX);
    this.showCursor = saved.showCursor;
    this.micEnabled = saved.micEnabled;
    this.keepBackgroundRunning = saved.keepBackgroundRunning;
    // 旧数据没有这个字段，按关闭处理
    this.pickWindow = saved.pickWindow === true;
    this.codecIndex = saved.videoCodec === VideoCodec.H265 ? 1 : 0;
    this.sampleRateIndex = matchIndex(SAMPLE_RATES, saved.audioSampleRate, 0);
    this.channelIndex = matchIndex(CHANNEL_COUNTS, saved.audioChannelCount, 1);
    this.saveLocationIndex = matchSaveLocation(saved.saveLocation);

    // 分辨率与方向：屏幕可能已经换过（折叠屏、外接屏），重新量一次再收敛
    this.metrics = readDisplay();
    this.choice = this.toChoice(saved.choice);
    this.customRatioIndex = this.toRatio(saved.customRatioIndex);
    // 自定义模式下「生效比例」永远取自自定义专用比例，避免两者被写岔
    this.ratioIndex = this.choice === ResolutionChoice.CUSTOM
      ? this.customRatioIndex
      : this.toRatio(saved.ratioIndex);
    this.longEdge = saved.longEdge;
    this.orientation = this.toOrientation(saved.orientation);
    this.stretchToFill = saved.stretchToFill;
    this.normalizeResolution();
  }

  /** number → ResolutionChoice，越界回落到默认档位 */
  private toChoice(index: number): ResolutionChoice {
    if (Number.isInteger(index) && index >= 0 && index < CHOICE_COUNT) {
      return index as ResolutionChoice;
    }
    return DEFAULT_CHOICE;
  }

  /** number → 长宽比下标，越界回落到 16:9 */
  private toRatio(index: number): number {
    if (index === RATIO_DEVICE) {
      return RATIO_DEVICE;
    }
    if (index === RATIO_4_3) {
      return RATIO_4_3;
    }
    return RATIO_16_9;
  }

  /**
   * 读取上次保存的设置；有恢复动作时返回 true。
   *
   * 顺带把上下文注入进来：此后任何参数变化都会自动落盘，
   * 页面不需要在退出时再额外调用一次保存（退出时仍会调 `flushPersist()`
   * 兜一次，把防抖窗口里还没写的那一次补上）。
   */
  async restore(context: common.Context): Promise<boolean> {
    this.persistContext = context;
    const saved: RecorderSettings | undefined = await RecorderOptionsStore.load(context);
    if (saved === undefined) {
      return false;
    }
    this.restoring = true;
    try {
      this.applySettings(saved);
    } finally {
      this.restoring = false;
    }
    return true;
  }
}
