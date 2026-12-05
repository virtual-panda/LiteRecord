import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'OnboardingStore';

/**
 * 隐私政策版本号。
 *
 * 合规要求：隐私政策内容发生实质变更时，必须让用户重新阅读并再次确认。
 * 因此把版本号一并落盘——读取时版本不一致即视为「未同意」，引导页会重新展示。
 * 修改隐私政策文案后，记得同步递增此值。
 */
export const PRIVACY_POLICY_VERSION: number = 1;

/** 落盘的同意记录 */
interface AgreementRecord {
  version: number;
  agreedAt: number;
}

/**
 * 首次启动引导 / 隐私协议的持久化存储。
 *
 * 只做一件事：记住用户是否已同意「当前版本」的隐私政策。
 * 读取失败一律按「未同意」处理，宁可多展示一次，也不放过合规确认。
 */
export class OnboardingStore {
  private static readonly STORE_NAME: string = 'screen_recorder_legal';
  private static readonly KEY_AGREEMENT: string = 'privacy_agreement';

  /** 当前版本的隐私政策是否已被用户同意 */
  static async isAgreed(context: common.Context): Promise<boolean> {
    try {
      const store = await preferences.getPreferences(context, { name: OnboardingStore.STORE_NAME });
      const raw = await store.get(OnboardingStore.KEY_AGREEMENT, '') as string;
      if (raw === '') {
        return false;
      }
      const record = JSON.parse(raw) as AgreementRecord;
      return record.version === PRIVACY_POLICY_VERSION && typeof record.agreedAt === 'number';
    } catch (error) {
      hilog.error(DOMAIN, TAG, `isAgreed failed: ${(error as BusinessError).message}`);
      return false;
    }
  }

  /** 记录用户已同意当前版本的隐私政策 */
  static async markAgreed(context: common.Context): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: OnboardingStore.STORE_NAME });
      const record: AgreementRecord = {
        version: PRIVACY_POLICY_VERSION,
        agreedAt: Date.now()
      };
      await store.put(OnboardingStore.KEY_AGREEMENT, JSON.stringify(record));
      // 必须 flush，否则仅停留在内存，应用被回收后同意状态丢失
      await store.flush();
    } catch (error) {
      hilog.error(DOMAIN, TAG, `markAgreed failed: ${(error as BusinessError).message}`);
    }
  }

  /** 清空同意记录，下次启动将重新展示引导页（用于用户撤回同意或调试） */
  static async clear(context: common.Context): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: OnboardingStore.STORE_NAME });
      await store.delete(OnboardingStore.KEY_AGREEMENT);
      await store.flush();
    } catch (error) {
      hilog.error(DOMAIN, TAG, `clear failed: ${(error as BusinessError).message}`);
    }
  }
}
