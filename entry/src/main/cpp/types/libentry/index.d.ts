/**
 * 屏幕录制 Native 模块（基于 AVScreenCapture 的录屏写文件模式）。
 *
 * 支持帧率、光标、画面旋转、填充模式等 ArkTS 侧未开放的参数。
 *
 * 说明：本文件是 native 模块的边界声明，枚举类参数统一使用 number。
 * 原因是 ArkTS 的枚举属于标称类型，跨模块的同值枚举之间不能互相赋值。
 * 各 number 参数的取值含义见字段注释；ArkTS 侧的对应枚举定义在
 * entry/src/main/ets/recorder/RecordingTypes.ets 中。
 */

/** 录屏参数，未提供的字段使用 native 侧默认值 */
export interface NativeCaptureOptions {
  /** 已创建并具备写权限的 MP4 文件描述符，由 ArkTS 侧通过 fileIo.openSync 获得 */
  fd: number;
  /** 视频宽度（px） */
  width: number;
  /** 视频高度（px） */
  height: number;
  /** 最大帧率，缺省 30，受系统能力限制（当前上限 60） */
  frameRate?: number;
  /** 视频码率（bit/s），缺省 10000000 */
  videoBitrate?: number;
  /**
   * 视频编码格式，缺省 0。
   * 0 = H.264，1 = H.265（对应 ArkTS 侧 VideoCodec 枚举）
   */
  videoCodec?: number;
  /** 音频采样率（Hz），缺省 48000 */
  audioSampleRate?: number;
  /** 音频声道数，缺省 2 */
  audioChannelCount?: number;
  /** 音频码率（bit/s），缺省 96000 */
  audioBitrate?: number;
  /** 是否录制麦克风，缺省 true（内录始终开启） */
  micEnabled?: boolean;
  /** 是否录制光标，缺省 true */
  showCursor?: boolean;
  /**
   * 画布（虚拟屏）宽高是否随屏幕旋转互换，缺省 false。
   *
   * true：跟随屏幕旋转，转屏后画布宽高互换，输出及时跟随；
   * false：画布锁定为 width × height，转屏不改变输出尺寸（画面由系统旋转到正向）。
   */
  followRotation?: boolean;
  /**
   * 画面塞进画布时的填充模式，缺省 true。
   *
   * true：拉伸铺满（比例不一致时画面会变形）；
   * false：保持比例，多余处留黑边。
   */
  stretchToFill?: boolean;
  /**
   * 录制前是否弹「选择窗口」，缺省 false。
   *
   * true 时下一次系统选择器只列窗口（对应 OH_CAPTURE_PICKER_MODE_WINDOW_ONLY），
   * 用户只录某个应用；false 走系统默认的整屏录制。
   */
  pickWindow?: boolean;
}

/**
 * 开始录屏。
 *
 * @returns AVScreenCapture 错误码，0（AV_SCREEN_CAPTURE_ERR_OK）表示成功
 */
export const startScreenCaptureToFile: (options: NativeCaptureOptions) => number;

/**
 * 停止录屏并释放 native 侧资源，可重复调用。
 *
 * 注意：文件 fd 的所有权在 ArkTS 侧，停止后仍需调用 fileIo.close() 关闭。
 * 主动调用本接口不会触发 setStopCallback 注册的回调。
 *
 * @returns AVScreenCapture 错误码，0 表示成功
 */
export const stopScreenCapture: () => number;

/** 当前是否正在录屏 */
export const isScreenCapturing: () => boolean;

/**
 * 暂停 / 恢复录制。
 *
 * 注意：**系统录屏胶囊里的暂停不经过这里**——那是系统直接控制底层捕获。
 * 这两个接口留给应用侧主动控制，当前 UI 未使用。
 *
 * @returns AVScreenCapture 错误码，0 表示成功
 */
export const pauseScreenCapture: () => number;
export const resumeScreenCapture: () => number;

/** 当前是否处于暂停（含胶囊暂停） */
export const isScreenCapturePaused: () => boolean;

/**
 * 录制过程中动态开关麦克风。
 *
 * @returns AVScreenCapture 错误码，0 表示成功
 */
export const setMicrophoneEnabled: (enabled: boolean) => number;

/**
 * 注册「被外部停止」的回调（用户点击录屏胶囊、取消授权、账号切换等）。
 *
 * 回调由 native 工作线程经 threadsafe function 调度回 ArkTS 线程执行，
 * 可在其中放心更新 UI 状态。重复注册以最后一次为准。
 *
 * @param callback reason 取值：0 = 未知，1 = 用户取消授权，
 *                 2 = 用户点击录屏胶囊停止，3 = 账号切换
 *                 （对应 ArkTS 侧 RecorderStopReason 枚举）
 */
export const setStopCallback: (callback: (reason: number) => void) => void;
