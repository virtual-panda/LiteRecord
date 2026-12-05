import { BusinessError } from '@kit.BasicServicesKit';
import { OutputFile } from './RecorderFileHelper';

/**
 * 录屏运行状态。
 */
export enum RecorderState {
  /** 空闲，可以开始录制 */
  IDLE = 'idle',
  /** 正在启动（申请文件、初始化实例） */
  STARTING = 'starting',
  /** 正在录制 */
  RECORDING = 'recording',
  /** 正在停止并释放资源 */
  STOPPING = 'stopping'
}

/**
 * 输出文件的保存位置策略。
 */
export enum SaveLocation {
  /**
   * 应用沙箱 filesDir/videos，无需任何授权。
   *
   * 库**完整支持**这个模式，应用层暂时不开放时也不删。
   * 本应用目前不把它摆到用户面前：文件落在私有目录后，用户无法通过文件管理器、
   * 相册或系统分享拿到它，等于数据被锁在应用里。等应用侧具备「沙箱文件导出」
   * 能力后再重新开放（开放开关在 app/RecorderOptionRules.ets 的
   * SAVE_LOCATION_SELECTABLE，库这一侧不需要改动）。
   */
  APP_SANDBOX = 'appSandbox',
  /** 系统 Download/<包名> 目录，会弹出一次系统目录授权框 */
  DOWNLOAD = 'download',
  /**
   * 系统相册（媒体库）。
   *
   * 媒体库写入权限不由应用常驻申请，而是由 SaveButton 在用户点击时临时授予，
   * 因此该模式必须配合 providedOutput 使用：调用方需在 SaveButton 的点击回调中
   * 先创建媒体资源并把 fd 传进来，库自身无法创建相册文件。
   */
  ALBUM = 'album'
}

/**
 * 视频编码格式。
 */
export enum VideoCodec {
  H264 = 0,
  H265 = 1
}

/**
 * 录屏被外部结束的原因。
 */
export enum RecorderStopReason {
  UNKNOWN = 0,
  /** 用户在录屏授权弹窗中选择「不允许」 */
  CANCELED = 1,
  /** 用户点击录屏胶囊中的停止按钮 */
  STOPPED_BY_USER = 2,
  /** 用户账号切换 */
  USER_SWITCHED = 3
}

/**
 * 录屏参数。
 *
 * 全部字段均为必填：库不做任何兜底，也不保存这些参数，
 * 取值完全由调用者管理。如需默认值或持久化，请在应用层自行处理。
 */
export interface RecordingOptions {
  /** 视频宽度（px），建议 64 的倍数 */
  frameWidth: number;
  /** 视频高度（px） */
  frameHeight: number;
  /** 视频编码码率（bit/s），取值范围 [10000, 100000000] */
  videoBitrate: number;
  /** 最大帧率（fps），上限由系统能力决定（当前最高 60） */
  frameRate: number;
  /** 视频编码格式 */
  videoCodec: VideoCodec;
  /** 是否在录制画面中显示鼠标指针（触摸点由系统控制，应用无法设置） */
  showCursor: boolean;
  /**
   * 画布（虚拟屏）的宽高是否随屏幕旋转互换。
   *
   * `true`：跟随屏幕旋转，转屏后画布宽高互换（1080×1920 ↔ 1920×1080），
   *   输出分辨率会在录制中途变化；
   * `false`：画布锁定为 {@link frameWidth} × {@link frameHeight}，
   *   转屏不改变输出尺寸，画面由系统旋转到正向（配合 FillMode 决定留黑还是拉伸）。
   */
  followRotation: boolean;
  /**
   * 画面塞进画布时的填充模式。
   *
   * `true`：拉伸铺满，画面比例与画布不一致时会变形；
   * `false`：保持比例，多余处留黑边（系统默认）。
   */
  stretchToFill: boolean;
  /** 音频采样率（Hz），常用 48000 / 44100 */
  audioSampleRate: number;
  /** 音频声道数，1（单声道）/ 2（立体声） */
  audioChannelCount: number;
  /** 音频码率（bit/s） */
  audioBitrate: number;
  /** 是否开启麦克风录制（内录音频始终开启） */
  micEnabled: boolean;
  /** 输出文件名，必须以 .mp4 结尾 */
  fileName: string;
  /** 输出位置策略 */
  saveLocation: SaveLocation;
  /** 是否申请后台长时任务，保证切到后台后继续录制（需 KEEP_BACKGROUND_RUNNING 权限） */
  keepBackgroundRunning: boolean;
  /**
   * 录制前是否弹「选择窗口」而非直接录整屏。
   *
   * 开启后系统选择器只列窗口，用户只录某个应用，不必把整个桌面录进去。
   * 关闭时走系统默认（整屏）。
   */
  pickWindow: boolean;
  /**
   * 由调用方预先创建好的输出文件。
   *
   * 仅相册模式必须提供：相册写入权限是 SaveButton 安全控件临时授予的，
   * 媒体资源必须在该授权时效内由调用方创建，库无法自行创建。
   * 提供后库不再调用 {@link RecorderFileHelper} 创建文件，而是直接使用该 fd，
   * 并负责在录制结束后关闭它。非相册模式可省略。
   */
  providedOutput?: OutputFile;
}

/**
 * 录屏过程回调。全部为可选，按需订阅。
 */
export interface RecorderObserver {
  /** 状态发生变化（idle / starting / recording / stopping） */
  onStateChange?: (state: RecorderState) => void;
  /** 录屏被外部结束（用户点胶囊停止、取消授权、账号切换等） */
  onStopped?: (reason: RecorderStopReason) => void;
  /** 录屏过程中发生错误 */
  onError?: (error: BusinessError) => void;
}
