import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { OnboardingStore } from '../onboarding/OnboardingStore';
import { SafeAreaState } from '../common/SafeAreaState';
import { AppVisibility } from '../common/AppVisibility';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  /** 主窗口引用：深浅色切换时需要重新设置系统栏图标颜色 */
  private mainWindow?: window.Window;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  async onWindowStageCreate(windowStage: window.WindowStage): Promise<void> {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    // 沉浸式布局必须在这里做，且要在 loadContent 之前：
    // 否则应用窗口从状态栏下方开始，状态栏区域根本不属于应用，
    // 它和页面底色、导航条会呈现三种颜色，整屏看起来像被切成三块。
    try {
      const win: window.Window = await windowStage.getMainWindow();
      this.mainWindow = win;

      // 顺序必须对齐官方《应用沉浸式效果》：**先开全屏，再量避让区**。
      // 反过来（全屏前量）时窗口还没铺到导航条下，TYPE_NAVIGATION_INDICATOR
      // 会返回 0，页面拿到的 bottom 留白就是 0，列表最后一项会被导航条盖住。
      await win.setWindowLayoutFullScreen(true);
      await win.setWindowSystemBarEnable(['status', 'navigation']);

      this.publishSafeArea(win);

      await this.applySystemBarColor(win,
        this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      this.watchAvoidArea(win);
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set immersive window. Cause: %{public}s',
        JSON.stringify(error));
    }

    // 先判定是否已同意隐私政策，再决定首页，避免先显示主页面再跳转造成的闪屏。
    // 读取失败按「未同意」处理，确保合规确认不会被跳过。
    const agreed: boolean = await OnboardingStore.isAgreed(this.context);
    const page: string = agreed ? 'ui/pages/Index' : 'ui/pages/Onboarding';
    windowStage.loadContent(page, (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content: %{public}s', page);
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  /**
   * 让状态栏与导航条透明、图标颜色跟着深浅色走。
   *
   * 窗口全屏后，这两个系统栏会浮在页面之上，所以背景必须透明，
   * 否则又会在顶部/底部贴出两条与页面不同色的实心条。
   * 图标颜色不能写死：浅色页面配深色图标、深色页面配浅色图标，否则会看不见。
   */
  /**
   * 设置系统栏的**文字/图标**颜色，不碰背景。
   *
   * 刻意不设 `statusBarColor` / `navigationBarColor`：
   * 官方《应用沉浸式效果》说明「状态栏和导航区域默认是透明的，透传应用界面背景色」，
   * 手动再设 `#00000000` 反而会干扰系统对底色的判断。
   *
   * 关于底部手势条（那条小横条）：它的颜色是系统按背景亮度统一绘制的，
   * 上面这些字段改不动它。实测深色下是 (30,30,30) 压在 (0,0,0) 上、
   * 浅色下是 (224,225,227) 压在 (242,243,245) 上，
   * 与华为系统设置页逐像素一致——属于系统既定表现，不是本应用的问题。
   */
  private async applySystemBarColor(win: window.Window, isDark: boolean): Promise<void> {
    const contentColor: string = isDark ? '#FFFFFF' : '#000000';
    try {
      await win.setWindowSystemBarProperties({
        statusBarContentColor: contentColor,
        navigationBarContentColor: contentColor,
        // 三键导航时用：浅色图标 / 深色图标。
        // 手势导航下对手势条无效，保留是为了兼顾三键导航的设备。
        isStatusBarLightIcon: isDark,
        isNavigationBarLightIcon: isDark
      });
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set system bar. Cause: %{public}s', JSON.stringify(error));
    }
  }

  /**
   * 把四向实际安全区（px）写进共享状态，供页面按方向避让。
   *
   * 窗口一旦全屏，页面就从 y=0 开始排版，系统不会再帮忙让出状态栏——
   * 标题会直接画到状态栏底下（在挖孔屏上就是被药丸压住）。
   *
   * 六个来源按轴合并，取「覆盖到该边的最大值」：
   * - 上：状态栏（TYPE_SYSTEM.topRect）与异形屏挖孔（TYPE_CUTOUT.topRect）取大值，
   *   多数机型两者一致，但居中大药丸的机器上挖孔更高；
   * - 下：手势导航条（TYPE_NAVIGATION_INDICATOR.bottomRect）；
   * - 左右：**只在横屏下有意义**——转屏后药丸从顶部跑到侧边，
   *   topRect 归零、leftRect/rightRect 才有值。只算上下会让横屏的侧边被压住。
   *   竖屏下挖孔的 left/rightRect 为 0，取值自然归零，不必按方向特判。
   *
   * `uitest dumpLayout` 报的 bounds 是安全区坐标系，不反映真实绘制位置，
   * 只能靠这里量到的像素值。
   */
  private publishSafeArea(win: window.Window): void {
    try {
      const state: SafeAreaState = SafeAreaState.connect();

      const systemArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const cutoutArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);

      // 挖孔逐边取值，**不要看 visible**：官方《沉浸式窗口》示例代码直接判 rect 尺寸，
      // 实测某些机型横屏时药丸的 rect 有值但 visible 语义不一致，用 visible 会把药丸漏掉。
      // 每边取「系统栏 + 挖孔」的较大者，谁占的空间大就避让谁。
      state.top = Math.max(
        systemArea.topRect.top + systemArea.topRect.height,
        cutoutArea.topRect.height > 0 ? cutoutArea.topRect.top + cutoutArea.topRect.height : 0
      );
      state.bottom = Math.max(
        navArea.visible ? navArea.bottomRect.height : 0,
        cutoutArea.bottomRect.height > 0 ? cutoutArea.bottomRect.height : 0
      );
      state.left = cutoutArea.leftRect.width > 0 ? cutoutArea.leftRect.width : 0;
      state.right = cutoutArea.rightRect.width > 0 ? cutoutArea.rightRect.width : 0;

      hilog.info(DOMAIN, 'testTag',
        'safeArea top=%{public}d bottom=%{public}d left=%{public}d right=%{public}d',
        state.top, state.bottom, state.left, state.right);
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'Failed to get avoid area. Cause: %{public}s',
        JSON.stringify(error));
    }
  }

  /**
   * 监听避让区变化（旋转、分屏、折叠屏、流转时上下/左右高度都会变）。
   *
   * 这是横屏能正确避让的关键：转屏后系统不会重新触发 aboutToAppear，
   * 页面侧只在进入时读一次安全区的话，拿到的永远是竖屏的旧值。
   * 这里一有变化就重算四向并写回共享状态，页面的 @Trace 字段随之刷新。
   */
  private watchAvoidArea(win: window.Window): void {
    try {
      win.on('avoidAreaChange', (data: window.AvoidAreaOptions) => {
        if (data.type === window.AvoidAreaType.TYPE_SYSTEM
          || data.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR
          || data.type === window.AvoidAreaType.TYPE_CUTOUT) {
          this.publishSafeArea(win);
        }
      });
    } catch (error) {
      hilog.error(DOMAIN, 'testTag', 'Failed to watch avoid area. Cause: %{public}s',
        JSON.stringify(error));
    }
  }

  /** 深浅色切换后系统栏图标颜色要重新计算，否则浅底配白图标会看不见 */
  onConfigurationUpdate(newConfig: Configuration): void {
    if (this.mainWindow === undefined) {
      return;
    }
    // 用 newConfig 而不是 this.context.config：后者在回调里可能还是旧值
    this.applySystemBarColor(this.mainWindow,
      newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
    // 录制结束时用它判断「用户是不是就在应用里」：在的话不必再发系统通知
    AppVisibility.setForeground(true);
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
    AppVisibility.setForeground(false);
  }
}