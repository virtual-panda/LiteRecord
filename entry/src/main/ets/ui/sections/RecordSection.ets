import { SettingsRow, SettingsToggleRow } from '../components/SettingsRow';
import { SectionDivider, SettingsSection } from '../components/SettingsSection';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';

/**
 * 分组：录制。
 *
 * 录制范围由系统录屏授权弹窗决定，应用无法在此更改，因此只做说明；
 * 触摸点由系统绘制，应用无法开关，这里只提供引导入口。
 *
 * 「画面跟随旋转」并入「视频」分组的「录制方向」：
 * 它本质上是「画布怎么摆」，和分辨率是同一条链上的两个量，放在一起才解释得清。
 */
@ComponentV2
export struct RecordSection {
  @Require
  @Param vm: SettingsViewModel;
  @Event onOpenTouchGuide: () => void = () => {
  };

  build() {
    SettingsSection({ title: $r('app.string.index_section_record') }) {
      SettingsRow({
        icon: $r('app.media.icon_screen'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_record_scope'),
        subtitle: $r('app.string.index_record_scope_desc')
      })

      SectionDivider()

      SettingsToggleRow({
        icon: $r('app.media.icon_cursor'),
        tint: $r('app.color.tint_purple'),
        title: $r('app.string.index_show_mouse_pointer'),
        subtitle: $r('app.string.index_show_mouse_pointer_desc'),
        isOn: this.vm.showCursor,
        onToggle: (value: boolean): void => {
          this.vm.showCursor = value;
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_touch'),
        tint: $r('app.color.tint_orange'),
        title: $r('app.string.index_touch_guide'),
        subtitle: $r('app.string.index_touch_guide_desc'),
        showChevron: true,
        onRowClick: (): void => {
          this.onOpenTouchGuide();
        }
      })
    }
  }
}
