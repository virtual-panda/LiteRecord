import { VIDEO_BITRATE } from '../../app/RecorderOptionRules';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';
import { SheetCard } from './SheetCard';

/**
 * 视频码率弹层内容：当前值 + 滑块卡片 + 自定义卡片。
 *
 * 交互约定：
 * - 滑块吸附到 1 Mbps 的整数挡位；
 * - 勾选「自定义码率」后滑块置灰（enabled=false + 降到 38% 不透明度），
 *   输入框接管取值，精确到 0.1 Mbps，多余小数按项目既有规则直接舍去；
 * - 取消勾选不会把自定义值写回滑块，用户上次拖到的挡位原样保留。
 *
 * 布局约定：每组控件各占一张卡片，输入框单独铺满一行
 * （FIT_CONTENT 下勾选、输入框、单位会被挤在同一行）。
 *
 * 标题栏与「完成」按钮由 OptionSheet 统一提供，本组件只输出内容。
 */
@ComponentV2
export struct VideoBitrateSheet {
  @Require
  @Param vm: SettingsViewModel;

  build() {
    Column({ space: 12 }) {
      SheetCard() {
        Column() {
          Row() {
            Text($r('app.string.index_bitrate_current'))
              .fontSize(14)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))

            Blank()

            Text(this.vm.videoBitrateLabel())
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('sys.color.ohos_id_color_emphasize'))
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)

          Slider({
            value: this.vm.videoSliderMbps,
            min: VIDEO_BITRATE.min,
            max: VIDEO_BITRATE.max,
            step: VIDEO_BITRATE.step
          })
            .width('100%')
            .trackThickness(4)
            .blockSize({ width: 22, height: 22 })
            .enabled(!this.vm.videoCustomEnabled)
            .opacity(this.vm.videoCustomEnabled ? 0.38 : 1)
            .margin({ top: 14, left: -6, right: -6 })
            .onChange((value: number) => {
              this.vm.onVideoSlider(value);
            })

          Row() {
            Text(`${VIDEO_BITRATE.min}`)
              .fontSize(12)
              .fontColor($r('sys.color.ohos_id_color_text_tertiary'))

            Blank()

            Text(`${VIDEO_BITRATE.max} ${VIDEO_BITRATE.unit}`)
              .fontSize(12)
              .fontColor($r('sys.color.ohos_id_color_text_tertiary'))
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 16, bottom: 14 })
      }

      SheetCard() {
        Column() {
          Row({ space: 6 }) {
            Checkbox({ name: 'video_bitrate_custom', group: 'video_bitrate' })
              .select(this.vm.videoCustomEnabled)
              .selectedColor($r('sys.color.ohos_id_color_emphasize'))
              .width(22)
              .height(22)
              .onChange((value: boolean) => {
                this.vm.onVideoCustomToggle(value);
              })

            Text($r('app.string.index_bitrate_custom'))
              .fontSize(16)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 10 }) {
            TextInput({ text: this.vm.videoCustomText })
              .type(InputType.NUMBER_DECIMAL)
              .layoutWeight(1)
              .height(44)
              .fontSize(16)
              .textAlign(TextAlign.Start)
              .borderRadius(10)
              .backgroundColor($r('app.color.settings_page_bg'))
              .enabled(this.vm.videoCustomEnabled)
              .opacity(this.vm.videoCustomEnabled ? 1 : 0.38)
              .onChange((text: string) => {
                this.vm.onVideoCustomText(text);
              })
              .onSubmit(() => {
                this.vm.commitVideoCustom();
              })
              .onBlur(() => {
                this.vm.commitVideoCustom();
              })

            Text(VIDEO_BITRATE.unit)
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

      Text($r('app.string.index_video_bitrate_hint'))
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
