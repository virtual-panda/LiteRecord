/**
 * 应用前后台可见性。
 *
 * 只服务于「录制结束要不要发通知」这一个判断：用户就在应用里的时候，
 * 底部状态条已经把「已保存」说清楚了，再弹一条系统通知属于重复打扰；
 * 只有他退到别的应用、靠系统胶囊停掉录制时，通知才是唯一能触达的信息。
 *
 * 用静态字段而不是 AppStorage：这里只需要读，不需要驱动界面刷新。
 */
export class AppVisibility {
  /** 进程刚起来时视为前台，否则首次录制结束时会被误判成后台而发通知 */
  private static foreground: boolean = true;

  static setForeground(value: boolean): void {
    AppVisibility.foreground = value;
  }

  static isForeground(): boolean {
    return AppVisibility.foreground;
  }
}
