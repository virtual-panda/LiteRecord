import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  RecorderObserver,
  RecorderState,
  RecorderStopReason,
  RecordingOptions
} from './RecordingTypes';
import { ScreenRecorder } from './ScreenRecorder';

/**
 * 录屏状态中心（进程内单例）。
 *
 * 状态提升到进程级单例，作为「是否正在录制」的唯一真值：
 * ScreenRecorder 的状态是「每个实例自己的」，而持有实例的页面会随生命周期重建。
 * 页面一旦重建，新实例默认 IDLE，就会出现「UI 显示未开始、native 其实还在录」的双源不一致。
 *
 * 职责边界：
 * 1. 唯一持有 ScreenRecorder 实例，唯一允许调用 start / stop；
 * 2. 不持有任何录制参数，参数仍由调用方在 start 时原样传入；
 * 3. 只对外暴露状态与派生判断，外加一个纯透传的事件回调（停止原因 / 错误）。
 *
 * 状态流转（唯一写入点见 createObserver）：
 * IDLE -> STARTING -> RECORDING -> STOPPING -> IDLE。
 * 外部停止（用户点胶囊停止等）与启动失败都会收敛回 IDLE，不会残留中间态。
 */
@ObservedV2
export class RecorderSession {
  private static instance?: RecorderSession;

  /** 进程内单例 */
  static get(): RecorderSession {
    if (RecorderSession.instance === undefined) {
      RecorderSession.instance = new RecorderSession();
    }
    return RecorderSession.instance;
  }

  /**
   * 当前录制状态，唯一真值。
   *
   * @Trace 使其被 @ComponentV2 组件读取时具备刷新能力。
   * 只允许 RecorderSession 内部写入，外部请勿直接赋值。
   */
  @Trace phase: RecorderState = RecorderState.IDLE;

  private recorder: ScreenRecorder = new ScreenRecorder();
  /** 调用方传入的事件回调，仅用于转发停止原因与错误，不参与状态 */
  private eventObserver?: RecorderObserver;

  // ------------------------------------------------------------------
  // 状态查询：UI 只读这里，不自己拼条件
  // ------------------------------------------------------------------

  /** 是否正在录制 */
  isRecording(): boolean {
    return this.phase === RecorderState.RECORDING;
  }

  /** 是否处于启动/停止的中间态（此期间不允许再次点击） */
  isBusy(): boolean {
    return this.phase === RecorderState.STARTING || this.phase === RecorderState.STOPPING;
  }

  /** 是否可以开始录制 */
  canStart(): boolean {
    return this.phase === RecorderState.IDLE;
  }

  /** 最近一次录制的输出文件绝对路径，未录制过时为空字符串 */
  getOutputPath(): string {
    return this.recorder.getOutputPath();
  }

  // ------------------------------------------------------------------
  // 唯一入口
  // ------------------------------------------------------------------

  /**
   * 开始录制。
   * @param context UIAbility 上下文，用于文件授权、运行时权限与后台长时任务
   * @param options 录屏参数，全部字段必填
   * @param observer 可选的事件回调，只接收停止原因与错误；状态请读 {@link phase}
   * @returns 录制输出文件的绝对路径
   */
  async start(context: common.UIAbilityContext,
    options: RecordingOptions,
    observer?: RecorderObserver): Promise<string> {
    if (!this.canStart()) {
      throw new Error(`RecorderSession 非空闲，当前状态: ${this.phase}`);
    }
    this.eventObserver = observer;
    return this.recorder.start(context, options, this.createObserver());
  }

  /** 停止录制并释放资源；未在录制时忽略 */
  async stop(): Promise<void> {
    if (!this.isRecording()) {
      return;
    }
    return this.recorder.stop();
  }

  // ------------------------------------------------------------------
  // 内部：把 ScreenRecorder 的通知收敛到自己的状态上
  // ------------------------------------------------------------------

  /**
   * 常驻的 observer。由 session 持有而非页面持有，
   * 因此页面重建/销毁都不会中断状态流。
   */
  private createObserver(): RecorderObserver {
    return {
      onStateChange: (state: RecorderState) => {
        this.phase = state;
      },
      onStopped: (reason: RecorderStopReason) => {
        this.eventObserver?.onStopped?.(reason);
      },
      onError: (error: BusinessError) => {
        this.eventObserver?.onError?.(error);
      }
    };
  }
}
