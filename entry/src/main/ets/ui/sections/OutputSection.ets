import { SheetTarget } from '../../app/RecorderSheetSpec';
import { SettingsRow, SettingsToggleRow } from '../components/SettingsRow';
import { SectionDivider, SettingsSection } from '../components/SettingsSection';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';

/**
 * 分组：输出。
 */
@ComponentV2
export struct OutputSection {
  @Require
  @Param vm: SettingsViewModel;

  build() {
    SettingsSection({ title: $r('app.string.index_section_output') }) {
      SettingsRow({
        icon: $r('app.media.icon_chip'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_video_codec'),
        value: this.vm.codecLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.CODEC);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_folder'),
        tint: $r('app.color.tint_green'),
        title: $r('app.string.index_save_location'),
        value: this.vm.saveLocationLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.SAVE_LOCATION);
        }
      })

      SectionDivider()

      SettingsToggleRow({
        icon: $r('app.media.icon_clock'),
        tint: $r('app.color.tint_purple'),
        title: $r('app.string.index_background_recording'),
        subtitle: $r('app.string.index_background_recording_desc'),
        isOn: this.vm.keepBackgroundRunning,
        onToggle: (value: boolean): void => {
          this.vm.keepBackgroundRunning = value;
        }
      })
    }
  }
}
