import { bundleManager, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SheetTarget } from '../../app/RecorderSheetSpec';
import { SettingsRow } from '../components/SettingsRow';
import { SectionDivider, SettingsSection } from '../components/SettingsSection';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';

/**
 * 分组：其他。
 *
 * 「查看源码」要拉起外部浏览器，属于外部交互，所以通过 @Event 上抛给页面，
 * 本组件不直接持有 UIAbilityContext。
 */
@ComponentV2
export struct OthersSection {
  @Require
  @Param vm: SettingsViewModel;
  @Event onOpenSourceCode: () => void = () => {
  };

  /**
   * 版本号在运行时从应用包信息读取，不再写进文案。
   *
   * 原先 `index_about_desc` 硬编码了「版本 0.1.0」，每次发版都要同步改三份语言文件，
   * 漏改就会出现「设置里是新版本、关于页还显示旧版本」。现在版本号只有
   * AppScope/app.json5 一个真源，文案里用 %s 占位。
   */
  @Local aboutDesc: ResourceStr = '';

  aboutToAppear(): void {
    let version: string = '-';
    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      version = info.versionName;
    } catch (error) {
      // 读不到就显示占位符，总比把错误信息或空白摆给用户好
      console.error(`[OthersSection] read version failed: ${(error as BusinessError).message}`);
    }

    // 用 resourceManager 显式做占位符替换（官方明确支持 %s 等格式符）；
    // 拿不到 context 时退回 $r 的隐式格式化，格式化失败则只显示版本号本身。
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      this.aboutDesc = $r('app.string.index_about_desc', version);
      return;
    }
    try {
      this.aboutDesc = context.resourceManager.getStringSync(
        $r('app.string.index_about_desc').id, version);
    } catch (error) {
      this.aboutDesc = version;
      console.error(`[OthersSection] format version failed: ${(error as BusinessError).message}`);
    }
  }

  build() {
    SettingsSection({ title: $r('app.string.index_section_others') }) {
      SettingsRow({
        icon: $r('app.media.icon_log'),
        tint: $r('app.color.tint_teal'),
        title: $r('app.string.index_log_entry'),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.LOG);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_code'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_source_code'),
        showChevron: true,
        onRowClick: (): void => {
          this.onOpenSourceCode();
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_info'),
        tint: $r('app.color.tint_gray'),
        title: $r('app.string.index_about'),
        subtitle: this.aboutDesc
      })
    }
  }
}
