import { AUDIO_BITRATE, AUDIO_BITRATE_PRESETS } from '../../app/RecorderOptionRules';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';
import { SheetCard } from './SheetCard';

/**
 * 音频码率弹层内容：固定挡位卡片 + 自定义输入卡片。
 *
 * 交互约定：
 * - 挡位是从常见取值里挑出来的固定列表，点一下立即生效；
 * - 弹层不因选中而关闭——下面还有自定义输入框，用户可能先比一下挡位再改数值；
 * - 自定义值精确到个位，超出 16–320 一律收敛到边界，小数直接舍去。
 *
 * 当前值不在挡位列表里时（用户自定义过），列表不会有选中项，
 * 但顶部「当前码率」仍然显示实际值。
 *
 * 标题栏与「完成」按钮由 OptionSheet 统一提供，本组件只输出内容。
 */
@ComponentV2
export struct AudioBitrateSheet {
  @Require
  @Param vm: SettingsViewModel;

  private isPresetSelected(kbps: number): boolean {
    return kbps === this.vm.audioBitrateKbps;
  }

  @Builder
  buildPresetList() {
    Column() {
      ForEach(AUDIO_BITRATE_PRESETS, (item: number, index: number) => {
        Row() {
          Text(`${item} ${AUDIO_BITRATE.unit}`)
            .fontSize(16)
            .fontColor(this.isPresetSelected(item)
              ? $r('sys.color.ohos_id_color_emphasize')
              : $r('sys.color.ohos_id_color_text_primary'))
            .layoutWeight(1)

          if (this.isPresetSelected(item)) {
            Image($r('app.media.icon_check'))
              .width(18)
              .height(18)
              .fillColor($r('sys.color.ohos_id_color_emphasize'))
          }
        }
        .width('100%')
        .height(50)
        .padding({ left: 16, right: 16 })
        .onClick(() => {
          this.vm.applyAudioPreset(item);
        })

        if (index < AUDIO_BITRATE_PRESETS.length - 1) {
          Row() {
            Divider()
              .width('100%')
              .strokeWidth(0.5)
              .color($r('app.color.settings_divider'))
          }
          .width('100%')
          .padding({ left: 16 })
        }
      }, (item: number) => `${item}_${this.isPresetSelected(item)}`)
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
  }

  build() {
    Column({ space: 12 }) {
      SheetCard() {
        Column() {
          Row() {
            Text($r('app.string.index_bitrate_current'))
              .fontSize(14)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))

            Blank()

            Text(this.vm.audioBitrateLabel())
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('sys.color.ohos_id_color_emphasize'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
          .padding({ left: 16, right: 16, top: 16, bottom: 12 })
        }
        .width('100%')

        this.buildPresetList()
      }

      SheetCard() {
        Column() {
          Text($r('app.string.index_bitrate_custom'))
            .fontSize(16)
            .fontColor($r('sys.color.ohos_id_color_text_primary'))
            .width('100%')

          Row({ space: 10 }) {
            TextInput({ text: this.vm.audioBitrateText })
              .type(InputType.Number)
              .layoutWeight(1)
              .height(44)
              .fontSize(16)
              .textAlign(TextAlign.Start)
              .borderRadius(10)
              .backgroundColor($r('app.color.settings_page_bg'))
              .onChange((text: string) => {
                this.vm.onAudioText(text);
              })
              .onSubmit(() => {
                this.vm.commitAudioText();
              })
              .onBlur(() => {
                this.vm.commitAudioText();
              })

            Text(AUDIO_BITRATE.unit)
              .fontSize(14)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .width(42)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ top: 12 })
        }
        .width('100%')
        .padding(16)
      }

      Text($r('app.string.index_audio_bitrate_hint'))
        .fontSize(12)
        .fontColor($r('sys.color.ohos_id_color_text_tertiary'))
        .lineHeight(18)
        .width('100%')
        .padding({ left: 6, right: 6, top: 2 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
