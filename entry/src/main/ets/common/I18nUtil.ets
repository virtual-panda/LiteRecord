import { common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';

/**
 * i18n 辅助工具。
 *
 * 使用约定：
 * - 固定文案：在组件中直接写 $r('app.string.xxx')，随系统语言自动切换；
 * - 运行时拼接文案（日志、带参数的提示等）：先把文案定义成带 %s/%d 占位符的
 *   string 资源，再通过本工具解析成字符串。
 *
 * 新增语言：复制 resources/zh_CN（或 en_US）目录为对应语言/地区码，
 * 并翻译其中 string.json 的 value，key 与 base 保持一致。
 */
export class I18nUtil {
  /**
   * 把 string 资源解析为字符串，可携带格式化参数（对应资源中的 %s / %d）。
   * 解析失败时返回空字符串，不影响调用方主流程。
   */
  static getString(context: common.Context, resource: Resource,
    arg1?: string | number, arg2?: string | number): string {
    const manager: resourceManager.ResourceManager = context.resourceManager;
    const resId: number = resource.id;
    try {
      if (arg1 !== undefined && arg2 !== undefined) {
        return manager.getStringSync(resId, arg1, arg2);
      }
      if (arg1 !== undefined) {
        return manager.getStringSync(resId, arg1);
      }
      return manager.getStringSync(resId);
    } catch (error) {
      return '';
    }
  }
}
