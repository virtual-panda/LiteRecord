import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { OnboardingStore } from '../../onboarding/OnboardingStore';
import { SafeAreaState } from '../../common/SafeAreaState';

const DOMAIN: number = 0x0000;
const TAG: string = 'Onboarding';

/** 页面切换淡入淡出时长（ms） */
const TRANSITION_DURATION: number = 300;
/**
 * 底栏的**最小**高度（vp）。
 *
 * 两屏内容不同（隐私页多一个复选框行与「不同意」按钮），
 * 用同一个下限能让主按钮在两屏之间纵向对齐，切换时不跳。
 *
 * 注意是 minHeight 不是 height：系统字号放大到极端档位时按钮会变高，
 * 固定高度会把按钮文字裁掉。
 */
const FOOTER_MIN_HEIGHT: number = 176;

/** 欢迎页的一条产品特性 */
interface Feature {
  icon: Resource;
  title: Resource;
  desc: Resource;
}

/** 隐私政策的单个小节 */
interface PrivacySection {
  icon: Resource;
  title: Resource;
  content: Resource;
  /** 为 true 时该小节渲染成可点击的链接行 */
  link: boolean;
}

/** 隐私协议全文地址（需要使用PPB构建隐私协议HTML，后续将PPB包含进项目utils） */
const PRIVACY_POLICY_URL: string = 'https://asset-huawei-ag-cn.virtualpanda.work/literecord/privacy.html';

/**
 * 首次启动引导页
 *
 * 用于引导用户了解功能、查看隐私政策
 * 用户同意后写入持久化标记，后续启动直接进入主页面。
 *
 * 布局约定：
 * - 欢迎页与隐私页是两屏独立的全屏页面，同一时刻只渲染其中一屏，通过 transition 做整屏淡入淡出，
 *   点击「开始使用」时不再有位移闪跳，也不会有不可见层拦截触摸。
 * - 两屏共用同一套「图标 + 标题 + 内容 + 指示器 + 底栏」骨架，底栏只给最小高度，
 *   切换时主按钮纵向位置不跳。
 * - **整页是一个 Scroll**：图标、标题、条目、底栏都在同一块可滚动内容里，
 *   超出一屏就整体滚动，任何一档字号都看不到被裁切的内容。
 *   （条目区单独套一个布局权重为 1 的 Scroll、底栏钉在屏底的做法不成立：
 *   字号放大到极端档位时底栏会把可视高度挤压到几乎为零，条目区只剩一条缝。）
 */
// 状态管理 V2：组件内状态使用 @Local，不再使用 V1 的 @State。
@Entry
@ComponentV2
struct Onboarding {
  private welcomeFeatures: Feature[] = [
    {
      icon: $r('app.media.icon_start_recording'),
      title: $r('app.string.onboarding_feature1_title'),
      desc: $r('app.string.onboarding_feature1_desc')
    },
    {
      icon: $r('app.media.icon_layers'),
      title: $r('app.string.onboarding_feature2_title'),
      desc: $r('app.string.onboarding_feature2_desc')
    },
    {
      icon: $r('app.media.icon_shield'),
      title: $r('app.string.onboarding_feature3_title'),
      desc: $r('app.string.onboarding_feature3_desc')
    }
  ];
  private sections: PrivacySection[] = [
    {
      icon: $r('app.media.icon_device'),
      title: $r('app.string.onboarding_privacy_s1_title'),
      content: $r('app.string.onboarding_privacy_s1_content'),
      link: false
    },
    {
      icon: $r('app.media.icon_permission'),
      title: $r('app.string.onboarding_privacy_s2_title'),
      content: $r('app.string.onboarding_privacy_s2_content'),
      link: false
    },
    {
      icon: $r('app.media.icon_shield'),
      title: $r('app.string.onboarding_privacy_s3_title'),
      content: $r('app.string.onboarding_privacy_s3_content'),
      link: false
    },
    {
      icon: $r('app.media.icon_link'),
      title: $r('app.string.onboarding_privacy_s4_title'),
      content: $r('app.string.onboarding_privacy_s4_content'),
      link: true
    }
  ];

  /** false 显示欢迎页，true 显示隐私页 */
  @Local showPrivacy: boolean = false;
  @Local agreed: boolean = false;
  @Local submitting: boolean = false;
  /** 四向安全区（px），来自 EntryAbility 的实时测量；@Trace 变化会自动刷新本页 */
  @Local safeArea: SafeAreaState = SafeAreaState.connect();

  private safeTopVp(): number {
    return this.getUIContext().px2vp(this.safeArea.top);
  }

  private safeBottomVp(): number {
    return this.getUIContext().px2vp(this.safeArea.bottom);
  }

  private safeLeftVp(): number {
    return this.getUIContext().px2vp(this.safeArea.left);
  }

  private safeRightVp(): number {
    return this.getUIContext().px2vp(this.safeArea.right);
  }

  build() {
    // 同一时刻只渲染一屏，配合 transition 做整屏淡入淡出：
    // 避免两屏叠加时不可见的一屏拦截触摸事件
    Stack() {
      if (this.showPrivacy) {
        this.buildPrivacyScreen()
      } else {
        this.buildWelcomeScreen()
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      top: this.safeTopVp(),
      bottom: this.safeBottomVp(),
      left: this.safeLeftVp(),
      right: this.safeRightVp()
    })
  }

  // ------------------------------------------------------------------
  // 第一屏：欢迎（全屏）
  // ------------------------------------------------------------------

  @Builder
  buildWelcomeScreen() {
    Column() {
      Scroll() {
        Column() {
          this.buildScreenHeader($r('app.string.onboarding_welcome_title'),
            $r('app.string.onboarding_welcome_subtitle'))

          this.buildFeatureList(this.welcomeFeatures)

          // 吃掉剩余高度：内容不足一屏时把指示器与底栏顶到底部，
          // 超过一屏时 Blank 收为 0，整块内容一起滚动。
          Blank()

          this.buildIndicator(0)

          this.buildWelcomeFooter()
        }
        .width('100%')
        // 只给下限、不写死高度：内容比一屏矮时撑满（底栏贴底），
        // 比一屏高时按内容自然增长（可滚动）。
        .constraintSize({ minHeight: '100%' })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      // 与设置页同一套手感：到顶/到底还能再拉一段、松手弹回
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    // 整屏淡入淡出：出现/消失均由系统按 transition 播放，无需叠加两屏
    .transition(TransitionEffect.OPACITY.animation({ duration: TRANSITION_DURATION, curve: Curve.EaseInOut }))
  }

  // ------------------------------------------------------------------
  // 第二屏：隐私（全屏）
  // ------------------------------------------------------------------

  @Builder
  buildPrivacyScreen() {
    Column() {
      Scroll() {
        Column() {
          this.buildScreenHeader($r('app.string.onboarding_privacy_title'),
            $r('app.string.onboarding_privacy_subtitle'))

          // 静态条目列表抽成无状态子组件，避免 submitting 变化时整屏重建这些行
          PrivacySectionList({
            sections: this.sections,
            onOpenLink: () => this.openPrivacyPolicy()
          })

          Blank()

          this.buildIndicator(1)

          this.buildPrivacyFooter()
        }
        .width('100%')
        .constraintSize({ minHeight: '100%' })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    // 整屏淡入淡出，与欢迎页一致
    .transition(TransitionEffect.OPACITY.animation({ duration: TRANSITION_DURATION, curve: Curve.EaseInOut }))
  }

  // ------------------------------------------------------------------
  // 公共骨架：头部 / 内容区 / 指示器 / 条目行
  // ------------------------------------------------------------------

  /**
   * 统一头部：应用图标 + 标题 + 副标题。
   *
   * 两页共用同一尺寸与间距，保证切换时头部不跳动。
   */
  @Builder
  buildScreenHeader(title: Resource, subtitle: Resource) {
    Column() {
      Image($r('app.media.foreground'))
        .width(96)
        .height(96)
        .margin({ top: 48, bottom: 20 })

      Text(title)
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .width('100%')
        .textAlign(TextAlign.Center)
        // 极端字号下长标题会顶到屏幕边缘，左右留一点余量
        .padding({ left: 24, right: 24 })

      Text(subtitle)
        .fontSize(14)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32, top: 8 })
    }
    .width('100%')
  }

  /**
   * 欢迎页特性列表。
   *
   * 不自带 Scroll / layoutWeight：它已经是整页滚动内容的一部分，
   * 这里再套一层滚动容器会导致「手指落在条目上时滚不动外层的头部和底栏」。
   */
  @Builder
  buildFeatureList(features: Feature[]) {
    Column({ space: 20 }) {
      ForEach(features, (feature: Feature) => {
        this.buildFeatureRow(feature.icon, feature.title, feature.desc, false, () => {
        })
      }, (feature: Feature) => feature.title.id.toString())
    }
    .width('100%')
    .padding({ left: 32, right: 32, top: 16, bottom: 16 })
  }

  /**
   * 统一的功能/隐私条目行：图标 + 标题 + 描述。
   *
   * 两页统一使用 32vp 图标、标题 15 号、描述 12 号与相同的间距，
   * 使内容区几何完全一致。emphasized 为 true 时描述呈现高亮并可点击（如“查看全文”）。
   */
  @Builder
  buildFeatureRow(icon: Resource, title: Resource, desc: Resource, emphasized: boolean, onClick: () => void) {
    Row({ space: 16 }) {
      Image(icon)
        .width(32)
        .height(32)
        .fillColor($r('sys.color.ohos_id_color_emphasize'))

      Column({ space: 4 }) {
        Text(title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .width('100%')

        Row({ space: 4 }) {
          Text(desc)
            .fontSize(12)
            .fontColor(emphasized
              ? $r('sys.color.ohos_id_color_emphasize')
              : $r('sys.color.ohos_id_color_text_secondary'))
            .lineHeight(19)
          if (emphasized) {
            Image($r('app.media.icon_more'))
              .width(14)
              .height(14)
              .fillColor($r('sys.color.ohos_id_color_emphasize'))
          }
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .onClick(onClick)
  }

  /** 两屏共用的页指示点：active 为当前页索引 */
  @Builder
  buildIndicator(active: number) {
    Row({ space: 8 }) {
      ForEach([0, 1], (index: number) => {
        Row()
          .width(index === active ? 20 : 8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(index === active
            ? $r('sys.color.ohos_id_color_emphasize')
            : $r('sys.color.ohos_id_color_text_tertiary'))
      }, (index: number) => index.toString())
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: 8 })
  }

  // ------------------------------------------------------------------
  // 底部操作区（两屏各一份，随整屏一起淡入淡出）
  // ------------------------------------------------------------------

  @Builder
  buildWelcomeFooter() {
    Column({ space: 12 }) {
      // 与隐私页复选框行等高，保证两屏主按钮纵向位置一致
      Row()
        .width('100%')
        .height(24)

      Button($r('app.string.onboarding_welcome_button'))
        .width('100%')
        // minHeight 而非 height：字号放大到极端档位时按钮跟着变高，不裁字
        .constraintSize({ minHeight: 46 })
        .fontSize(16)
        .onClick(() => {
          this.goToPrivacy();
        })
    }
    .width('100%')
    .constraintSize({ minHeight: FOOTER_MIN_HEIGHT })
    .justifyContent(FlexAlign.Start)
    .padding({ left: 24, right: 24, top: 12, bottom: 24 })
  }

  @Builder
  buildPrivacyFooter() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Checkbox()
          .select(this.agreed)
          .selectedColor($r('sys.color.ohos_id_color_emphasize'))
          .onChange((value: boolean) => {
            this.agreed = value;
          })
        Text($r('app.string.onboarding_privacy_agree_label'))
          .fontSize(12)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 24 })
      .alignItems(VerticalAlign.Center)

      Button($r('app.string.onboarding_privacy_agree_button'))
        .width('100%')
        .constraintSize({ minHeight: 46 })
        .fontSize(16)
        .enabled(this.agreed && !this.submitting)
        .onClick(() => {
          this.onAgree();
        })

      Button($r('app.string.onboarding_privacy_disagree_button'))
        .width('100%')
        .constraintSize({ minHeight: 42 })
        .fontSize(14)
        .fontColor($r('sys.color.ohos_id_color_text_secondary'))
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.onDisagree();
        })
    }
    .width('100%')
    .constraintSize({ minHeight: FOOTER_MIN_HEIGHT })
    .justifyContent(FlexAlign.Start)
    .padding({ left: 24, right: 24, top: 12, bottom: 24 })
  }

  // ------------------------------------------------------------------
  // 逻辑
  // ------------------------------------------------------------------

  /** 全屏交叉淡入淡出切到隐私页 */
  private goToPrivacy(): void {
    this.getUIContext().animateTo({ duration: TRANSITION_DURATION, curve: Curve.EaseInOut }, () => {
      this.showPrivacy = true;
    });
  }

  private async onAgree(): Promise<void> {
    if (!this.agreed || this.submitting) {
      return;
    }
    this.submitting = true;
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      hilog.error(DOMAIN, TAG, 'context unavailable, cannot persist agreement');
      this.submitting = false;
      return;
    }
    await OnboardingStore.markAgreed(context);
    this.getUIContext().getRouter().replaceUrl({ url: 'ui/pages/Index' })
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, `replaceUrl failed: ${error.message}`);
        this.submitting = false;
      });
  }

  /** 用系统浏览器打开隐私协议全文 */
  private openPrivacyPolicy(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: PRIVACY_POLICY_URL,
      parameters: {
        'ohos.ability.params.showDefaultPicker': true
      }
    };
    context.startAbility(want)
      .catch((error: BusinessError) => {
        hilog.error(DOMAIN, TAG, `openPrivacyPolicy failed: ${error.message}`);
      });
  }

  private onDisagree(): void {
    this.getUIContext().showAlertDialog({
      title: $r('app.string.onboarding_privacy_disagree_dialog_title'),
      message: $r('app.string.onboarding_privacy_disagree_dialog_message'),
      primaryButton: {
        value: $r('app.string.onboarding_privacy_disagree_dialog_cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: $r('app.string.onboarding_privacy_disagree_dialog_confirm'),
        fontColor: $r('sys.color.ohos_id_color_warning'),
        action: () => {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
          context.terminateSelf();
        }
      }
    });
  }
}

/**
 * 隐私协议条目列表（无状态子组件）。
 *
 * 数据在父组件 build 时通过构造参数传入，@Param 引用在本组件生命周期内保持不变：
 * 因此父组件因 submitting/agreed 变化而重建时，本组件不会随之重建，
 * 从而把「点同意按钮」这类高频状态更新的重渲染范围收敛到父组件的底栏按钮，
 * 避免整屏静态条目反复走 build / diff。
 *
 * 根节点是 Column 而不是 Scroll：滚动由父页面那一整块统一负责，
 * 嵌套滚动会让「手指落在条目上」与「手指落在头部/底栏上」滚的不是同一个容器。
 */
@ComponentV2
struct PrivacySectionList {
  @Param sections: PrivacySection[] = [];
  @Event onOpenLink: () => void = () => {
  };

  build() {
    Column({ space: 20 }) {
      ForEach(this.sections, (section: PrivacySection) => {
        this.buildSectionRow(section)
      }, (section: PrivacySection) => section.title.id.toString())
    }
    .width('100%')
    .padding({ left: 32, right: 32, top: 16, bottom: 16 })
  }

  @Builder
  buildSectionRow(section: PrivacySection) {
    Row({ space: 16 }) {
      Image(section.icon)
        .width(32)
        .height(32)
        .fillColor($r('sys.color.ohos_id_color_emphasize'))

      Column({ space: 4 }) {
        Text(section.title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .width('100%')

        Row({ space: 4 }) {
          Text(section.content)
            .fontSize(12)
            .fontColor(section.link
              ? $r('sys.color.ohos_id_color_emphasize')
              : $r('sys.color.ohos_id_color_text_secondary'))
            .lineHeight(19)
          if (section.link) {
            Image($r('app.media.icon_more'))
              .width(14)
              .height(14)
              .fillColor($r('sys.color.ohos_id_color_emphasize'))
          }
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .onClick(() => {
      if (section.link) {
        this.onOpenLink();
      }
    })
  }
}
