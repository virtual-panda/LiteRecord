import { AppStorageV2 } from '@kit.ArkUI';

/**
 * 四向安全区（px）：窗口全屏后由 EntryAbility 量好，页面按它避让系统栏与挖孔。
 * 页面读取时用 getUIContext().px2vp() 转成 vp，因为全局 px2vp 已废弃（API 18）；
 * Ability 侧虽能经 windowStage.getMainWindowSync().getUIContext() 拿到 UIContext，
 * 但 publishSafeArea 的时机（loadContent 之前、avoidAreaChange 回调）上下文不明确，
 * 那里转换不可靠，所以共享状态只存 px，转换统一交给页面。
 */
@ObservedV2
export class SafeAreaState {
  @Trace top: number = 0;
  @Trace bottom: number = 0;
  @Trace left: number = 0;
  @Trace right: number = 0;

  /**
   * 取共享实例：EntryAbility 与页面各调一次，拿到的是同一个对象。
   * 任何一处改 @Trace 字段，另一处的 UI 都会刷新。
   */
  static connect(): SafeAreaState {
    return AppStorageV2.connect<SafeAreaState>(SafeAreaState, () => new SafeAreaState())!;
  }
}
