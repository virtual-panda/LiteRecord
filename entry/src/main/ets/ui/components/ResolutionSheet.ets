import { CHOICE_COUNT, ResolutionChoice } from '../../app/ResolutionRules';
import { SettingsViewModel } from '../viewmodel/SettingsViewModel';
import { SheetCard } from './SheetCard';

/**
 * 分辨率弹层：常用分辨率列表 + （选中「自定义」时才展开的）比例与尺寸。
 *
 * 1. **默认路径上不要出现「数学题」**。绝大多数用户只想点一个数字就走，
 *    所以前五项是固定档位，比例、高度这些需要理解的东西全部收进「自定义」。
 * 2. **宽不给输入**。宽度是「高度 × 比例」的结果，让它可输入等于让用户
 *    同时改两个互相约束的量；这里只用纯文本展示（无边框、无底色，
 *    免得看起来像个可点的输入框）。
 * 3. **所有宽高只有一个口径**：列表、行上、预览卡都由 `vm.choiceSizeAt()` 出数，
 *    竖屏下 1920 档一律显示 1080 × 1920。
 *
 * 标题栏与「完成」按钮由 OptionSheet 统一提供，本组件只输出内容。
 */
@ComponentV2
export struct ResolutionSheet {
  @Require
  @Param vm: SettingsViewModel;

  /**
   * 常用分辨率的一行。
   *
   * 用 Checkbox 做**单选**：点击已选中项时 onChange 会回传 false，
   * 这里无视该值、照样再选一次，保证「永远有且只有一项被选中」。
   */
  @Builder
  buildChoiceRow(choice: ResolutionChoice) {
    Row({ space: 12 }) {
      Checkbox({ name: `resolution_${choice}`, group: 'resolution_choice' })
        .select(this.vm.isChoiceSelected(choice))
        .selectedColor($r('sys.color.ohos_id_color_emphasize'))
        .width(22)
        .height(22)
        .onChange((_value: boolean) => {
          this.vm.selectChoice(choice);
        })

      Text(this.vm.choiceLabel(choice))
        .fontSize(16)
        .fontColor(this.vm.isChoiceSelected(choice)
          ? $r('sys.color.ohos_id_color_emphasize')
          : $r('sys.color.ohos_id_color_text_primary'))
        .layoutWeight(1)

      if (this.vm.isFollowSystem(choice)) {
        Text($r('app.string.index_resolution_follow_system'))
          .fontSize(11)
          .fontColor($r('sys.color.ohos_id_color_emphasize'))
          .height(20)
          .padding({ left: 7, right: 7 })
          .borderRadius(4)
          .border({ width: 1, color: $r('sys.color.ohos_id_color_emphasize'), radius: 4 })
      }
    }
    .width('100%')
    .height(54)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.vm.selectChoice(choice);
    })
  }

  @Builder
  buildPreviewCard() {
    SheetCard() {
      Column() {
        Row() {
          Text($r('app.string.index_resolution'))
            .fontSize(14)
            .fontColor($r('sys.color.ohos_id_color_text_secondary'))

          Blank()

          Text(this.vm.resolutionLabel())
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.ohos_id_color_emphasize'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 16, bottom: 16 })
    }
  }

  @Builder
  buildChoiceCard() {
    Column() {
      Text($r('app.string.index_resolution_common'))
        .fontSize(12)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .width('100%')
        .padding({ left: 6, bottom: 8 })

      SheetCard() {
        Column() {
          ForEach(this.vm.choiceList(), (choice: ResolutionChoice, index: number) => {
            this.buildChoiceRow(choice)

            if (index < CHOICE_COUNT - 1) {
              Divider()
                .color($r('app.color.settings_divider'))
                .margin({ left: 16 })
            }
          }, (choice: ResolutionChoice) => `${choice}_${this.vm.isChoiceSelected(choice)}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /**
   * 长宽比选项行。
   *
   * 没有用胶囊这类自绘控件：选中态要另配一份浅色底，等于给主题适配挖坑；
   * 这里沿用选项列表的行 + 对勾，系统色一套就够。
   */
  @Builder
  buildRatioRow(index: number) {
    Row() {
      Text(this.vm.ratioOptionLabel(index))
        .fontSize(16)
        .fontColor(this.vm.ratioIndex === index
          ? $r('sys.color.ohos_id_color_emphasize')
          : $r('sys.color.ohos_id_color_text_primary'))
        .layoutWeight(1)

      if (this.vm.ratioIndex === index) {
        Image($r('app.media.icon_check'))
          .width(18)
          .height(18)
          .fillColor($r('sys.color.ohos_id_color_emphasize'))
      }
    }
    .width('100%')
    .height(48)
    .onClick(() => {
      this.vm.applyRatio(index);
    })
  }

  @Builder
  buildRatioCard() {
    Column() {
      Text($r('app.string.index_ratio'))
        .fontSize(12)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .width('100%')
        .padding({ left: 6, bottom: 8 })

      SheetCard() {
        Column() {
          // 16:9 / 4:3 / 遵循设备（真实比例）——顺序与 RATIO_* 常量一致
          ForEach([0, 1, 2], (index: number) => {
            this.buildRatioRow(index)

            if (index < 2) {
              Divider()
                .color($r('app.color.settings_divider'))
            }
          }, (index: number) => `${index}_${this.vm.ratioIndex === index}`)
        }
        .width('100%')
        .padding({ left: 18, right: 18 })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  /** 推荐高度胶囊：只描边不填底，深浅色都不需要额外配色 */
  @Builder
  buildSuggestChip(height: number) {
    Text(`${height}`)
      .fontSize(14)
      .fontColor($r('sys.color.ohos_id_color_emphasize'))
      .height(30)
      .padding({ left: 14, right: 14 })
      .borderRadius(15)
      .border({ width: 1, color: $r('sys.color.ohos_id_color_emphasize'), radius: 15 })
      .margin({ right: 8 })
      .onClick(() => {
        this.vm.applySuggestedHeight(height);
      })
  }

  /**
   * 宽 × 高。
   *
   * 宽是纯文本（无边框、无底色、无点击态）——它是算出来的，不可编辑；
   * 高是输入框，因为用户在某个方向下对「高度」有直觉，对「宽度」没有。
   */
  @Builder
  buildSizeCard() {
    SheetCard() {
      Column() {
        // 提示放在输入框**上方**：键盘弹出时下方内容会被挡住，
        // 而「为什么标红」「按哪个比例算的」恰恰是输入过程中最该看到的信息。
        if (this.vm.showHeightError()) {
          Text($r('app.string.index_resolution_invalid',
            this.vm.resolutionInvalidWidthLabel(), this.vm.ratioName()))
            .fontSize(12)
            .fontColor($r('sys.color.ohos_id_color_warning'))
            .lineHeight(17)
            .width('100%')
            .padding({ top: 14 })

          // 附近没有合法值时（例如数值已经超出编码器上限）不显示这一行，
          // 免得只剩一个标题悬在那里
          if (this.vm.suggestedHeights().length > 0) {
            Row() {
              Text($r('app.string.index_resolution_suggest'))
                .fontSize(12)
                .fontColor($r('sys.color.ohos_id_color_text_secondary'))
                .margin({ right: 8 })

              ForEach(this.vm.suggestedHeights(), (height: number) => {
                this.buildSuggestChip(height)
              }, (height: number) => `${height}`)
            }
            .width('100%')
            .margin({ top: 8 })
            .alignItems(VerticalAlign.Center)
          }
        }

        Row({ space: 10 }) {
          Column({ space: 6 }) {
            Text($r('app.string.index_resolution_width'))
              .fontSize(12)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .width('100%')

            Row() {
              Text(this.vm.resolutionWidthLabel())
                .fontSize(16)
                .fontColor($r('sys.color.ohos_id_color_text_primary'))
            }
            .width('100%')
            .height(44)
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('×')
            .fontSize(14)
            .fontColor($r('sys.color.ohos_id_color_text_tertiary'))
            .margin({ top: 18 })

          Column({ space: 6 }) {
            Text($r('app.string.index_resolution_height'))
              .fontSize(12)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .width('100%')

            TextInput({ text: this.vm.resolutionHeightText })
              .type(InputType.Number)
              .fontSize(16)
              .height(44)
              .width('100%')
              .borderRadius(10)
              .backgroundColor($r('app.color.settings_page_bg'))
              .border({
                width: this.vm.showHeightError() ? 1 : 0,
                color: $r('sys.color.ohos_id_color_warning'),
                radius: 10
              })
              .onChange((text: string) => {
                this.vm.onResolutionHeightText(text);
              })
              .onSubmit(() => {
                this.vm.commitResolutionHeight();
              })
              .onBlur(() => {
                this.vm.commitResolutionHeight();
              })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ top: 14, bottom: 16 })
        .alignItems(VerticalAlign.Top)
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
    }
  }

  @Builder
  buildStretchCard() {
    SheetCard() {
      Column() {
        Row() {
          Column({ space: 2 }) {
            Text($r('app.string.index_stretch_fill'))
              .fontSize(16)
              .fontColor($r('sys.color.ohos_id_color_text_primary'))

            Text($r('app.string.index_stretch_fill_desc'))
              .fontSize(12)
              .fontColor($r('sys.color.ohos_id_color_text_secondary'))
              .lineHeight(17)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: this.vm.stretchToFill })
            .selectedColor($r('sys.color.ohos_id_color_emphasize'))
            .onChange((value: boolean) => {
              this.vm.stretchToFill = value;
            })
        }
        .width('100%')
        .padding({ top: 14, bottom: 14 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
    }
  }

  build() {
    Column({ space: 12 }) {
      this.buildPreviewCard()
      this.buildChoiceCard()

      // 只有「自定义」才展开比例与尺寸：常用档位下这两块是纯噪音
      if (this.vm.customMode()) {
        this.buildRatioCard()
        this.buildSizeCard()
      }

      this.buildStretchCard()

      Text($r('app.string.index_resolution_hint'))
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
