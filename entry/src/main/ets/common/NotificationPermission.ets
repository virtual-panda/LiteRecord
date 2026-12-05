import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'NotificationPermission';

/**
 * 通知授权的申请，以及「提示条还要不要出现」的持久化。
 *
 * 与 {@link RecorderNotifier} 的分工：那边只管发通知、从不申请权限；
 * 授权必须由用户的一次真实点击触发（系统弹窗的时机不能由应用挑），
 * 所以单独放在这里，由首页的提示条调用。
 *
 * 两个需要落盘的标记：
 * - `banner_dismissed`：用户点了 X 关掉提示条，**永久**不再出现；
 * - `prompt_declined`：普通授权弹窗已经被关掉过一次。系统规定用户拒绝之后
 *   `requestEnableNotification` 不会再弹窗，只能改用
 *   `openNotificationSettingsWithResult` 拉起半模态的通知设置页。
 */
export class NotificationPermission {
  private static readonly STORE_NAME: string = 'screen_recorder_notification';
  private static readonly KEY_BANNER_DISMISSED: string = 'banner_dismissed';
  private static readonly KEY_PROMPT_DECLINED: string = 'prompt_declined';

  /** 应用当前是否已获得通知授权 */
  static async isGranted(): Promise<boolean> {
    try {
      return await notificationManager.isNotificationEnabled();
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'isNotificationEnabled failed: %{public}s', (error as BusinessError).message);
      // 查不到就当未授权：提示条多出现一次没有代价，漏掉则用户永远拿不到通知
      return false;
    }
  }

  /** 提示条是否已被用户永久关闭 */
  static async isBannerDismissed(context: common.Context): Promise<boolean> {
    return await NotificationPermission.readFlag(context, NotificationPermission.KEY_BANNER_DISMISSED);
  }

  /** 用户点了 X：永久关闭提示条 */
  static async dismissBanner(context: common.Context): Promise<void> {
    await NotificationPermission.writeFlag(context, NotificationPermission.KEY_BANNER_DISMISSED, true);
  }

  /**
   * 用户点了提示条：申请通知授权。
   *
   * @returns 本次操作之后是否已授权（提示条据此收起）
   */
  static async request(context: common.UIAbilityContext): Promise<boolean> {
    if (await NotificationPermission.isGranted()) {
      return true;
    }

    const declined: boolean =
      await NotificationPermission.readFlag(context, NotificationPermission.KEY_PROMPT_DECLINED);

    if (!declined) {
      // 第一次：弹系统授权窗。它的文案不可自定义，也只能在隐私政策同意之后调用。
      try {
        await notificationManager.requestEnableNotification(context);
      } catch (error) {
        // 1600004 = 用户拒绝，1600013 = 弹窗已经在屏幕上。两种都只是「这次没成」，
        // 真实状态以随后的 isGranted() 为准。
        hilog.info(DOMAIN, TAG, 'requestEnableNotification failed: %{public}s',
          (error as BusinessError).message);
      }
      const granted: boolean = await NotificationPermission.isGranted();
      if (!granted) {
        // 系统对同一个应用只给这一次弹窗机会，之后必须走半模态设置页
        await NotificationPermission.writeFlag(context, NotificationPermission.KEY_PROMPT_DECLINED, true);
      }
      return granted;
    }

    // 已经关掉过一次普通授权窗：改拉半模态的通知设置页，用户在里面自己打开开关。
    try {
      await notificationManager.openNotificationSettingsWithResult(context);
    } catch (error) {
      // 1600018 = 设置页已经在屏幕上
      hilog.info(DOMAIN, TAG, 'openNotificationSettingsWithResult failed: %{public}s',
        (error as BusinessError).message);
    }
    // 半模态关掉后以系统查询为准：返回值里的 notificationEnabled 是可缺省字段，
    // 拿它判断会与真实开关状态出现分歧。
    return await NotificationPermission.isGranted();
  }

  private static async readFlag(context: common.Context, key: string): Promise<boolean> {
    try {
      const store = await preferences.getPreferences(context, { name: NotificationPermission.STORE_NAME });
      return (await store.get(key, false)) as boolean;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'read %{public}s failed: %{public}s', key, (error as BusinessError).message);
      return false;
    }
  }

  private static async writeFlag(context: common.Context, key: string, value: boolean): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: NotificationPermission.STORE_NAME });
      await store.put(key, value);
      // 必须 flush，否则仅停留在内存，应用被回收后标记丢失
      await store.flush();
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'write %{public}s failed: %{public}s', key, (error as BusinessError).message);
    }
  }
}
