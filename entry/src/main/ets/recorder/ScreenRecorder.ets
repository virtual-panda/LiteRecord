import { abilityAccessCtrl, common, Permissions, Want, WantAgent, wantAgent } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import screenCapture from 'libentry.so';
import {
  RecorderObserver,
  RecorderState,
  RecorderStopReason,
  RecordingOptions,
  SaveLocation
} from './RecordingTypes';
import { OutputFile, RecorderFileHelper } from './RecorderFileHelper';

const DOMAIN: number = 0x0000;
const TAG: string = 'ScreenRecorder';

/**
 * 屏幕录制器。
 *
 * 职责边界：只负责「录制」与「写文件」。
 * 参数取值由调用者全权管理，库不做兜底、不保存、不记忆任何参数。
 *
 * 典型用法：
 * ```ts
 * const recorder = new ScreenRecorder();
 * const path = await recorder.start(context, {
 *   frameWidth: 1080, frameHeight: 2340, videoBitrate: 8000000, frameRate: 30,
 *   videoCodec: VideoCodec.H264, showCursor: true, followRotation: true, stretchToFill: false,
 *   audioSampleRate: 48000, audioChannelCount: 2, audioBitrate: 96000,
 *   micEnabled: true, fileName: 'demo.mp4',
 *   saveLocation: SaveLocation.APP_SANDBOX, keepBackgroundRunning: true
 * });
 * await recorder.stop();
 * ```
 *
 * 使用前提（由调用方负责）：
 * 1. 在 module.json5 中声明 ohos.permission.MICROPHONE；
 * 2. 若 keepBackgroundRunning 为 true，还需声明 ohos.permission.KEEP_BACKGROUND_RUNNING，
 *    并在 abilities 中配置 backgroundModes: ["audioRecording"]。
 */
export class ScreenRecorder {
  private outputFile?: OutputFile;
  private abilityContext?: common.UIAbilityContext;
  private observer?: RecorderObserver;
  private state: RecorderState = RecorderState.IDLE;
  private lastOutputPath: string = '';
  private backgroundRunning: boolean = false;

  // ------------------------------------------------------------------
  // 查询接口
  // ------------------------------------------------------------------

  /** 当前录屏状态 */
  getState(): RecorderState {
    return this.state;
  }

  /** 是否处于录制中 */
  isRecording(): boolean {
    return this.state === RecorderState.RECORDING;
  }

  /** 最近一次录制的输出文件绝对路径，未录制过时返回空字符串 */
  getOutputPath(): string {
    return this.lastOutputPath;
  }

  // ------------------------------------------------------------------
  // 主要接口
  // ------------------------------------------------------------------

  /**
   * 开始录屏。
   * @param context UIAbility 上下文，用于文件授权、运行时权限与后台长时任务
   * @param options 录屏参数，全部字段必填
   * @param observer 状态与错误回调，可选
   * @returns 录制输出文件的绝对路径
   */
  async start(context: common.UIAbilityContext,
    options: RecordingOptions,
    observer?: RecorderObserver): Promise<string> {
    if (this.state !== RecorderState.IDLE) {
      throw new Error(`ScreenRecorder 忙，当前状态: ${this.state}`);
    }
    this.abilityContext = context;
    this.observer = observer;
    this.emitState(RecorderState.STARTING);

    try {
      // 1. 需要麦克风时先申请运行时权限（用户拒绝不阻断录屏，仅无麦克风声音）
      if (options.micEnabled) {
        await this.ensureMicPermission(context);
      }

      // 2. 创建输出文件，fd 的所有权始终留在 ArkTS 侧
      const output: OutputFile = await this.createOutputFile(context, options);
      this.outputFile = output;
      this.lastOutputPath = output.path;

      // 3. 先注册外部停止回调再启动，避免漏掉极早的停止事件
      screenCapture.setStopCallback((nativeReason: number) => {
        this.handleExternallyStopped(nativeReason);
      });

      // 4. 按需申请后台长时任务
      if (options.keepBackgroundRunning) {
        await this.startBackgroundTask(context);
      }

      // 5. 原样下发全部参数
      const ret: number = screenCapture.startScreenCaptureToFile({
        fd: output.file.fd,
        width: options.frameWidth,
        height: options.frameHeight,
        frameRate: options.frameRate,
        videoBitrate: options.videoBitrate,
        videoCodec: options.videoCodec,
        audioSampleRate: options.audioSampleRate,
        audioChannelCount: options.audioChannelCount,
        audioBitrate: options.audioBitrate,
        micEnabled: options.micEnabled,
        showCursor: options.showCursor,
        followRotation: options.followRotation,
        stretchToFill: options.stretchToFill,
        pickWindow: options.pickWindow
      });
      if (ret !== 0) {
        throw new Error(`native 录屏启动失败, errCode=${ret}`);
      }

      this.emitState(RecorderState.RECORDING);
      return this.lastOutputPath;
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG, `start failed: ${err.message}`);
      await this.releaseInternal();
      this.emitState(RecorderState.IDLE);
      throw new Error(`启动录屏失败: ${err.message}`);
    }
  }

  /**
   * 停止录屏并释放全部资源。停止后可通过 {@link getOutputPath} 获取文件路径。
   */
  async stop(): Promise<void> {
    if (this.state !== RecorderState.RECORDING) {
      hilog.warn(DOMAIN, TAG, `stop ignored, current state: ${this.state}`);
      return;
    }
    this.emitState(RecorderState.STOPPING);
    try {
      screenCapture.stopScreenCapture();
    } catch (error) {
      hilog.error(DOMAIN, TAG, `stopScreenCapture failed: ${(error as BusinessError).message}`);
    }
    await this.releaseInternal();
    this.emitState(RecorderState.IDLE);
  }

  /**
   * 录制过程中动态开关麦克风（同步接口）。
   */
  setMicEnabled(enable: boolean): void {
    if (this.state !== RecorderState.RECORDING) {
      hilog.warn(DOMAIN, TAG, 'setMicEnabled ignored, 当前没有录制会话');
      return;
    }
    try {
      screenCapture.setMicrophoneEnabled(enable);
    } catch (error) {
      hilog.error(DOMAIN, TAG,
        `setMicrophoneEnabled(${enable}) failed: ${(error as BusinessError).message}`);
    }
  }

  // ------------------------------------------------------------------
  // 内部实现
  // ------------------------------------------------------------------

  /** 按需申请麦克风运行时权限（ohos.permission.MICROPHONE 属于 user_grant 权限） */
  private async ensureMicPermission(context: common.UIAbilityContext): Promise<void> {
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const permissions: Permissions[] = ['ohos.permission.MICROPHONE'];
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      const granted: boolean = result.authResults.length > 0 && result.authResults[0] === 0;
      if (!granted) {
        hilog.warn(DOMAIN, TAG, 'microphone permission denied, 录制将不包含麦克风声音');
      }
    } catch (error) {
      hilog.error(DOMAIN, TAG, `request microphone permission failed: ${(error as BusinessError).message}`);
    }
  }

  private async createOutputFile(context: common.UIAbilityContext,
    options: RecordingOptions): Promise<OutputFile> {
    // 相册模式：fd 由调用方在 SaveButton 授权窗口内创建并传入，库直接复用
    if (options.providedOutput !== undefined) {
      return options.providedOutput;
    }
    if (options.saveLocation === SaveLocation.ALBUM) {
      throw new Error('保存到相册时必须通过 SaveButton 预先创建媒体资源并传入 providedOutput');
    }
    if (options.saveLocation === SaveLocation.DOWNLOAD) {
      return RecorderFileHelper.createInDownload(context, options.fileName);
    }
    return RecorderFileHelper.createInSandbox(context, options.fileName);
  }

  /** native 侧被外部停止后的清理，回调已由 threadsafe function 调度回 ArkTS 线程 */
  private handleExternallyStopped(nativeReason: number): void {
    const reason: RecorderStopReason = ScreenRecorder.toStopReason(nativeReason);
    hilog.info(DOMAIN, TAG, `录屏被外部停止, reason=${reason}`);
    this.stopBackgroundTask()
      .then(() => {
        this.closeOutputFile();
        this.emitState(RecorderState.IDLE);
        this.observer?.onStopped?.(reason);
      })
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, `外部停止清理失败: ${error.message}`);
        this.closeOutputFile();
        this.emitState(RecorderState.IDLE);
        this.observer?.onStopped?.(reason);
      });
  }

  private static toStopReason(nativeReason: number): RecorderStopReason {
    switch (nativeReason) {
      case 1:
        return RecorderStopReason.CANCELED;
      case 2:
        return RecorderStopReason.STOPPED_BY_USER;
      case 3:
        return RecorderStopReason.USER_SWITCHED;
      default:
        return RecorderStopReason.UNKNOWN;
    }
  }

  private async releaseInternal(): Promise<void> {
    await this.stopBackgroundTask();
    this.closeOutputFile();
  }

  private closeOutputFile(): void {
    const output = this.outputFile;
    this.outputFile = undefined;
    if (!output) {
      return;
    }
    try {
      fileIo.closeSync(output.file.fd);
    } catch (error) {
      hilog.error(DOMAIN, TAG, `close file failed: ${(error as BusinessError).message}`);
    }
  }

  /**
   * 申请后台长时任务。
   *
   * 录屏即使只录系统内音，退到后台后也必须持有 audioRecording 长时任务，
   * 否则几秒内就会被系统挂起或终止。这里申请失败即抛错，
   * 避免调用方误以为"后台录制可用"，却在切后台后才发现被中断。
   */
  private async startBackgroundTask(context: common.UIAbilityContext): Promise<void> {
    const want: Want = {
      bundleName: context.abilityInfo.bundleName,
      abilityName: context.abilityInfo.name
    };
    const agentInfo: wantAgent.WantAgentInfo = {
      wants: [want],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    try {
      const agent: WantAgent = await wantAgent.getWantAgent(agentInfo);
      await backgroundTaskManager.startBackgroundRunning(context,
        backgroundTaskManager.BackgroundMode.AUDIO_RECORDING, agent);
      this.backgroundRunning = true;
      hilog.info(DOMAIN, TAG, 'background running task started');
    } catch (error) {
      const err = error as BusinessError;
      hilog.error(DOMAIN, TAG,
        `startBackgroundRunning failed, code: ${err.code}, message: ${err.message}`);
      throw new Error(
        `申请后台长时任务失败(code=${err.code})，请检查：` +
        '1) module.json5 的 abilities 中是否配置了 backgroundModes: ["audioRecording"]；' +
        '2) 是否声明了 ohos.permission.KEEP_BACKGROUND_RUNNING。');
    }
  }

  private async stopBackgroundTask(): Promise<void> {
    const context = this.abilityContext;
    if (!this.backgroundRunning || !context) {
      return;
    }
    this.backgroundRunning = false;
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      hilog.info(DOMAIN, TAG, 'background running task stopped');
    } catch (error) {
      hilog.error(DOMAIN, TAG, `stopBackgroundRunning failed: ${(error as BusinessError).message}`);
    }
  }

  private emitState(state: RecorderState): void {
    this.state = state;
    this.observer?.onStateChange?.(state);
  }
}
