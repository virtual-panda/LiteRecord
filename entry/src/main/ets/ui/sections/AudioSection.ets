import { SheetTarget } from '../../app/RecorderSheetSpec';
import { SettingsRow, SettingsToggleRow } from '../components/SettingsRow';
import { SectionDivider, SettingsSection } from '../components/SettingsSection';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';

/**
 * 分组：音频。
 *
 * 采样率 / 声道数 / 音频码率是音频编码器参数，系统内录音频始终开启，
 * 这三项对系统内音同样生效，因此不随麦克风开关禁用。
 *
 * 音频码率走「固定挡位 + 自定义整数」的弹层，不像视频那样给滑块：
 * 合理区间窄，直接挑挡位比拖动更省事。
 */
@ComponentV2
export struct AudioSection {
  @Require
  @Param vm: SettingsViewModel;

  build() {
    SettingsSection({
      title: $r('app.string.index_section_audio'),
      note: $r('app.string.index_note_mic')
    }) {
      SettingsToggleRow({
        icon: $r('app.media.icon_mic'),
        tint: $r('app.color.tint_red'),
        title: $r('app.string.index_record_microphone'),
        subtitle: $r('app.string.index_record_microphone_desc'),
        isOn: this.vm.micEnabled,
        onToggle: (value: boolean): void => {
          this.vm.micEnabled = value;
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_wave'),
        tint: $r('app.color.tint_blue'),
        title: $r('app.string.index_sample_rate'),
        value: this.vm.sampleRateLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.SAMPLE_RATE);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_speaker'),
        tint: $r('app.color.tint_purple'),
        title: $r('app.string.index_channel_count'),
        value: this.vm.channelLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.CHANNEL);
        }
      })

      SectionDivider()

      SettingsRow({
        icon: $r('app.media.icon_speed'),
        tint: $r('app.color.tint_teal'),
        title: $r('app.string.index_audio_bitrate'),
        value: this.vm.audioBitrateLabel(),
        showChevron: true,
        onRowClick: (): void => {
          this.vm.openSheet(SheetTarget.AUDIO_BITRATE);
        }
      })
    }
  }
}
