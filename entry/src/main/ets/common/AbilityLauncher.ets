import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

const TAG: string = 'AbilityLauncher';

/**
 * 拉起外部能力的工具（示例应用层）。
 *
 * 目前只有「用系统浏览器打开链接」一种用法，抽出来的目的是让页面不必关心
 * Want 的拼装细节和 showDefaultPicker 参数。
 */
export class AbilityLauncher {
  /**
   * 用系统浏览器（或用户选择的其他可浏览应用）打开链接。
   * 设备上装了多个浏览器时，通过 showDefaultPicker 弹出选择框让用户自行选择。
   */
  static openUrl(context: common.UIAbilityContext, url: string): void {
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: url,
      parameters: {
        'ohos.ability.params.showDefaultPicker': true
      }
    };
    context.startAbility(want)
      .then(() => {
        console.info(`${TAG}: start ability successfully, url: ${url}`);
      })
      .catch((err: BusinessError) => {
        console.error(`${TAG}: failed to start ability. Code: ${err.code}, message: ${err.message}`);
      });
  }
}
