import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { SaveLocation, VideoCodec } from '../recorder/RecordingTypes';

const DOMAIN: number = 0x0000;
const TAG: string = 'RecorderOptionsStore';

/**
 * 需要持久化的参数子集。
 *
 * 与 RecordingOptions 的唯一差别是不含 fileName——
 * 每次录制都应生成新文件，恢复旧文件名会导致历史文件被覆盖。
 */
export interface RecorderSettings {
  frameWidth: number;
  frameHeight: number;
  /** 画布宽高是否随屏幕旋转互换 */
  followRotation: boolean;
  /** 画面是否拉伸铺满画布 */
  stretchToFill: boolean;
  /** 长宽比下标：0 = 16:9，1 = 4:3，2 = 遵循设备 */
  ratioIndex: number;
  /**
   * **自定义模式下专用的**长宽比下标，与 `ratioIndex` 分开存。
   *
   * 选常用档位时 `ratioIndex` 会被改写成该档位对应的比例（16:9 或设备），
   * 共用会让用户上次在自定义里选的 4:3 被冲掉。拆开后，
   * 「进自定义时恢复哪个比例」才有稳定的来源。
   */
  customRatioIndex: number;
  /** 长边（px），短边由比例推导 */
  longEdge: number;
  /** 录制方向：0 = 自动，1 = 横屏，2 = 竖屏 */
  orientation: number;
  /**
   * 分辨率选择项：0 跟随系统 / 1 1080p16:9 / 2 720p16:9 /
   * 3 1080p设备比例 / 4 720p设备比例 / 5 自定义。
   *
   * 存「选了哪一项」而不是「宽高是多少」：常用档位的短边是近似取整的，
   * 用宽高反推永远对不上严格比例，会让列表一项都选不中。
   */
  choice: number;
  videoBitrate: number;
  frameRate: number;
  videoCodec: VideoCodec;
  showCursor: boolean;
  audioSampleRate: number;
  audioChannelCount: number;
  audioBitrate: number;
  micEnabled: boolean;
  saveLocation: SaveLocation;
  keepBackgroundRunning: boolean;
  /**
   * 录制前是否让系统弹窗口选择器。
   *
   * 加这个字段时**没有**递增 VERSION：旧数据里它不存在，校验按「可缺省」放行、
   * 读取时回落 false。递增版本号会让所有老用户的分辨率、码率一起被重置，
   * 为了一个新增开关付这个代价不值得。
   */
  pickWindow: boolean;
}

/** 落盘结构。带版本号，参数结构变更时递增 VERSION，旧数据会自动失效并被丢弃。 */
interface PersistedData {
  version: number;
  settings: RecorderSettings;
}

/**
 * 参数持久化（示例应用层）。
 *
 * 注意：这**不属于录屏库**。库只负责录制与写文件，参数由调用者全权管理，
 * 因此持久化策略也应由调用者决定——这里演示最简单的一种：
 * 把 RecorderSettings 序列化后存进首选项，下次进入时读回来。
 *
 * 容错设计（很重要）：
 * 1. 带版本号——RecordingOptions 的结构变更后，旧数据直接作废，不会把界面参数污染成 undefined；
 * 2. 读取时做完整性校验——任一字段缺失或类型不符都视为脏数据并丢弃。
 */
export class RecorderOptionsStore {
  private static readonly STORE_NAME: string = 'screen_recorder_settings';
  private static readonly KEY_SETTINGS: string = 'recorder_settings';
  private static readonly VERSION: number = 4;

  /** 保存设置 */
  static async save(context: common.Context, settings: RecorderSettings): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: RecorderOptionsStore.STORE_NAME });
      const data: PersistedData = {
        version: RecorderOptionsStore.VERSION,
        settings: settings
      };
      await store.put(RecorderOptionsStore.KEY_SETTINGS, JSON.stringify(data));
      // 必须 flush，否则仅停留在内存，应用被回收后数据丢失
      await store.flush();
    } catch (error) {
      hilog.error(DOMAIN, TAG, `save failed: ${(error as BusinessError).message}`);
    }
  }

  /**
   * 读取上次保存的设置。
   * @returns 未保存过、版本不匹配或数据不完整时返回 undefined
   */
  static async load(context: common.Context): Promise<RecorderSettings | undefined> {
    try {
      const store = await preferences.getPreferences(context, { name: RecorderOptionsStore.STORE_NAME });
      const raw = await store.get(RecorderOptionsStore.KEY_SETTINGS, '') as string;
      if (raw === '') {
        return undefined;
      }
      const data = JSON.parse(raw) as PersistedData;
      if (data.version !== RecorderOptionsStore.VERSION) {
        hilog.warn(DOMAIN, TAG,
          `版本不匹配(${data.version} != ${RecorderOptionsStore.VERSION})，丢弃旧数据`);
        return undefined;
      }
      if (!RecorderOptionsStore.isComplete(data.settings)) {
        hilog.warn(DOMAIN, TAG, '持久化数据不完整，丢弃以免污染界面状态');
        return undefined;
      }
      return data.settings;
    } catch (error) {
      hilog.error(DOMAIN, TAG, `load failed: ${(error as BusinessError).message}`);
      return undefined;
    }
  }

  /** 清空已保存的设置，回到应用自己定义的初始值 */
  static async clear(context: common.Context): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: RecorderOptionsStore.STORE_NAME });
      await store.delete(RecorderOptionsStore.KEY_SETTINGS);
      await store.flush();
    } catch (error) {
      hilog.error(DOMAIN, TAG, `clear failed: ${(error as BusinessError).message}`);
    }
  }

  /** 完整性校验：任一字段缺失或类型不符都视为脏数据 */
  private static isComplete(settings: RecorderSettings | undefined): boolean {
    if (settings === undefined || settings === null) {
      return false;
    }
    return typeof settings.frameWidth === 'number'
      && typeof settings.frameHeight === 'number'
      && typeof settings.followRotation === 'boolean'
      && typeof settings.stretchToFill === 'boolean'
      && typeof settings.ratioIndex === 'number'
      && typeof settings.customRatioIndex === 'number'
      && typeof settings.longEdge === 'number'
      && typeof settings.orientation === 'number'
      && typeof settings.choice === 'number'
      && typeof settings.videoBitrate === 'number'
      && typeof settings.frameRate === 'number'
      && typeof settings.videoCodec === 'number'
      && typeof settings.showCursor === 'boolean'
      && typeof settings.audioSampleRate === 'number'
      && typeof settings.audioChannelCount === 'number'
      && typeof settings.audioBitrate === 'number'
      && typeof settings.micEnabled === 'boolean'
      && typeof settings.saveLocation === 'string'
      && typeof settings.keepBackgroundRunning === 'boolean'
      // 旧版本没有 pickWindow，允许缺省
      && (settings.pickWindow === undefined || typeof settings.pickWindow === 'boolean');
  }
}
