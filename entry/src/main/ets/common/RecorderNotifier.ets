import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { dataSharePredicates } from '@kit.ArkData';
import { I18nUtil } from './I18nUtil';

const DOMAIN: number = 0x0000;
const TAG: string = 'RecorderNotifier';

/**
 * 固定通知 ID：同一场录制只会留一条提示。
 * 用递增 ID 的话，连着录几段就会在通知中心堆一摞，用户还得逐条清。
 */
const SAVED_NOTIFY_ID: number = 1001;

/**
 * 通知图标边长（px）。
 *
 * 系统建议 128×128，且 `largeIcon` 的像素总字节数不能超过 192KB——
 * 256×256 的 RGBA 就是 262KB，会直接不生效。128 是安全值。
 */
const THUMB_SIZE: number = 128;

/** 缩略图重试次数与间隔（ms）：媒体库索引新建资产是异步的，一次查不到很正常 */
const THUMB_RETRY_TIMES: number = 4;
const THUMB_RETRY_INTERVAL_MS: number = 250;

/**
 * 录制结束通知。
 *
 * 只做一件事：告诉「已经离开应用」的用户录制结束了，点一下能回到应用。
 *
 * 几个刻意的取舍：
 * - **不申请权限**。这里只查询授权状态，没授权就静默跳过。
 *   授权时机交给 onboarding（用户在那里已经看过说明，弹窗才不突兀）。
 * - **不指向系统图库**。`WantAgent` 只允许拉起自己的 bundleName/abilityName，
 *   指向别的应用在系统层面就被拒绝了；点通知回到本应用是唯一可靠的行为。
 * - **不携带文件路径**。通知栏是公开区域，把相册 uri 写进去没有必要，
 *   用户回到应用后，状态条已经告诉了他保存位置。
 */
export class RecorderNotifier {
  /**
   * 发布「录制已保存」通知。
   *
   * 失败一律吞掉并记日志：通知是锦上添花，不能因为它发不出去
   * 就影响录制结束这条主流程。
   */
  static async publishSaved(context: common.UIAbilityContext,
    thumbnail?: image.PixelMap): Promise<void> {
    try {
      const enabled: boolean = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        hilog.info(DOMAIN, TAG, '%{public}s', 'notification disabled, skip');
        return;
      }

      const title: string = I18nUtil.getString(context, $r('app.string.notify_saved_title'));
      const text: string = I18nUtil.getString(context, $r('app.string.notify_saved_text'));
      const agent: WantAgent = await RecorderNotifier.buildAgent(context);

      const request: notificationManager.NotificationRequest = {
        id: SAVED_NOTIFY_ID,
        // 不指定的话默认走 OTHER_TYPES —— 那是静默渠道，只会折叠进「更多通知」，
        // 用户根本看不到横幅。录制结束属于「用户主动触发的任务完成」，
        // 归到服务提醒才配得上它的重要程度。
        // 服务提醒：录制结束属于「用户主动触发的任务完成」，语义正当。
        // 左侧封面（overlayIcon）不采用，理由见下方 largeIcon 处。
        notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: {
            title: title,
            text: text
          }
        },
        wantAgent: agent
      };

      // 只有真的拿到图才设这个字段：传 undefined 会让 publish 直接报
      // "largeIcon must be object"，连纯文字通知都发不出去。
      //
      // 封面固定用 largeIcon（右下角），不用 overlayIcon（左侧、微信那种）：
      // overlayIcon 只在 SOCIAL_COMMUNICATION 渠道生效，而录屏借用社交通讯渠道
      // 有被判定「通知分类滥用」的风险；而且系统会把图标裁成圆形，观感并不更好。
      // 合规优先于位置，所以接受右下角。
      if (thumbnail !== undefined) {
        request.largeIcon = thumbnail;
      }

      // 先撤掉同 ID 的旧通知再发：对已存在的通知做"更新"时，
      // `largeIcon` 这类静态字段不会被刷新，表现出来就是「有通知、没封面」。
      //
      // ⚠️ 必须单独兜住：通知栏里没有旧通知时，cancel 会抛
      // "The notification does not exist"。它和下面的 publish 在同一个 try 里，
      // 不隔离的话整条通知都发不出去——真机上就是这条把发布吃掉的。
      try {
        await notificationManager.cancel(SAVED_NOTIFY_ID);
      } catch (cancelError) {
        hilog.info(DOMAIN, TAG, 'no stale notification to cancel: %{public}s',
          (cancelError as BusinessError).message);
      }

      await notificationManager.publish(request);
      hilog.info(DOMAIN, TAG, '%{public}s', 'saved notification published');
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'publish failed: %{public}s', (error as BusinessError).message);
    }
  }

  /**
   * 取刚录完那段视频的缩略图，作为通知图标。
   *
   * **不能直接 `fs.open` 相册 uri**：真机实测报 `Operation not permitted`，
   * 那是媒体库的 URI 授权模型，不是普通文件路径。改成向媒体库要缩略图
   * （`PhotoAsset.getThumbnail`），既不用申请 `READ_IMAGEVIDEO`，
   * 也不用把整个视频读一遍——它本来就在系统里生成好了。
   *
   * 失败返回 `undefined` 而不是抛异常：没有封面就退化成纯文字通知，
   * 不能因为它让整条通知发不出去。
   */
  static async loadThumbnail(context: common.UIAbilityContext,
    uri: string): Promise<image.PixelMap | undefined> {
    if (uri.length === 0) {
      return undefined;
    }
    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    const size: image.Size = { width: THUMB_SIZE, height: THUMB_SIZE };

    // 必须重试：媒体库对新建资产的索引是**异步**的。
    // 真机证据：录制结束时拿到的 uri 是 /Photo/9915/，而同一时刻查询只返回 9910~9914，
    // 刚录的那条还不在结果里。等一两百毫秒就能查到，不重试的话永远拿不到封面。
    for (let attempt = 0; attempt < THUMB_RETRY_TIMES; attempt++) {
      let result: photoAccessHelper.FetchResult<photoAccessHelper.PhotoAsset> | undefined = undefined;
      try {
        const options: photoAccessHelper.FetchOptions = {
          fetchColumns: [],
          predicates: new dataSharePredicates.DataSharePredicates()
        };
        result = await helper.getAssets(options);
        const assets: photoAccessHelper.PhotoAsset[] = await result.getAllObjects();

        for (const asset of assets) {
          if (asset.uri !== uri) {
            continue;
          }
          return await asset.getThumbnail(size);
        }
      } catch (error) {
        hilog.error(DOMAIN, TAG, 'thumbnail attempt %{public}d failed: %{public}s',
          attempt, (error as BusinessError).message);
      } finally {
        if (result !== undefined) {
          result.close();
        }
      }
      await RecorderNotifier.sleep(THUMB_RETRY_INTERVAL_MS);
    }

    hilog.error(DOMAIN, TAG, 'no asset matched after retries, target=%{public}s', uri);
    return undefined;
  }

  private static sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }

  /**
   * 清理历史遗留的通知渠道。
   *
   * 三个渠道都是我们自己在不同版本里创建出来的，不是系统分配的：
   * - `SOCIAL_COMMUNICATION`：试「左侧封面（overlayIcon）」那版留下的，已弃用；
   * - `OTHER_TYPES`：最早没设 `notificationSlotType` 时的默认渠道，已弃用；
   * - `SERVICE_INFORMATION`：当前在用，保留。
   *
   * 留在设置页会让用户看到三个开关，容易误关掉正确的那一个。
   * 渠道不存在时 `removeSlot` 会抛错，属于正常情况，静默即可。
   */
  static async removeLegacySlots(): Promise<void> {
    const stale: notificationManager.SlotType[] = [
      notificationManager.SlotType.SOCIAL_COMMUNICATION,
      notificationManager.SlotType.OTHER_TYPES
    ];
    for (const slotType of stale) {
      try {
        await notificationManager.removeSlot(slotType);
        hilog.info(DOMAIN, TAG, 'removed legacy slot: %{public}d', slotType);
      } catch (error) {
        // 渠道本来就不存在，或系统不允许删除，都不影响功能
        hilog.info(DOMAIN, TAG, 'skip removing slot %{public}d: %{public}s',
          slotType, (error as BusinessError).message);
      }
    }
  }

  /** 点击通知回到本应用（只能是自己的 Ability） */
  private static async buildAgent(context: common.UIAbilityContext): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: context.abilityInfo.bundleName,
        abilityName: context.abilityInfo.name
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      // 每次用同一份 WantAgent，避免重复创建导致点击行为不一致
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    return await wantAgent.getWantAgent(info);
  }
}
