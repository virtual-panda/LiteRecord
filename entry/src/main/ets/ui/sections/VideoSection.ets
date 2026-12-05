import { SheetTarget } from '../../app/RecorderSheetSpec';
import { SettingsRow } from '../components/SettingsRow';
import { SectionDivider, SettingsSection } from '../components/SettingsSection';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';

/**
 * 分组：视频。
 *
 * 四项都收敛成同一种「选择行」形态：点开弹层再改。
 * 码率的滑块、自定义勾选与输入框都在弹层里，行上只保留当前值与入口，
 * 避免首页被控件撑乱。
 */
@ComponentV2
export struct VideoSection {
  @Require
  @Param vm: SettingsViewModel;

  build() {
    SettingsSection({
      title: $r('app.string.index_section_video'),
      note: $r('app.string.index_frame_rate_hint')
    }) {
      SettingsRow({
        icon: $r('app.media.icon_aspect'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_resolution'),
        value: this.vm.resolutionLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.RESOLUTION);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_rotate'),
        tint: $r('app.color.tint_teal'),
        title: $r('app.string.index_record_orientation'),
        subtitle: $r('app.string.index_orientation_desc'),
        value: this.vm.orientationLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.ORIENTATION);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_speed'),
        tint: $r('app.color.tint_amber'),
        title: $r('app.string.index_video_bitrate'),
        subtitle: $r('app.string.index_video_bitrate_desc'),
        value: this.vm.videoBitrateLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.VIDEO_BITRATE);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_framerate'),
        tint: $r('app.color.tint_green'),
        title: $r('app.string.index_frame_rate'),
        value: this.vm.frameRateLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.FRAME_RATE);
        }
      })
    }
  }
}
