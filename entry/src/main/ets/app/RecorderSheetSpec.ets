import { FRAME_RATES, UNIT_FPS, orientationLabels } from './RecorderOptionRules';

/**
 * 设置页底部弹层的规格（示例应用层）。
 *
 * 这里只放「弹层长什么样」的纯数据与纯函数：标题、选项列表。
 * 具体选中哪一项、点完之后写回哪个 @Local，仍然由页面自己决定——
 * 那部分和页面状态强相关，不适合下沉。
 */

/** 底部弹层里的一项 */
export interface SheetOption {
  label: ResourceStr;
  selected: boolean;
  /**
   * 选项下方的补充说明（可选）。
   *
   * 只有「录制方向」用得上：三个档位的差别是「转屏后画布会不会变」，
   * 光看「横屏 / 竖屏」猜不出来，必须有一句话解释。
   */
  hint?: ResourceStr;
}

/** 底部弹层当前编辑的对象 */
export enum SheetTarget {
  NONE = 0,
  /** 分辨率 */
  RESOLUTION = 1,
  /** 帧率档位 */
  FRAME_RATE = 2,
  /** 采样率 */
  SAMPLE_RATE = 3,
  /** 声道数 */
  CHANNEL = 4,
  /** 视频编码 */
  CODEC = 5,
  /** 保存位置 */
  SAVE_LOCATION = 6,
  /** 录制日志（只读） */
  LOG = 7,
  /** 视频码率（滑块 + 自定义输入） */
  VIDEO_BITRATE = 8,
  /** 音频码率（固定挡位 + 自定义输入） */
  AUDIO_BITRATE = 9,
  /** 录制方向（固定选项列表） */
  ORIENTATION = 10
}

/** 弹层标题。只读的日志弹层也复用这里，所以 LOG 也要给出标题。 */
export function sheetTitleOf(target: SheetTarget): ResourceStr {
  switch (target) {
    case SheetTarget.RESOLUTION:
      return $r('app.string.index_resolution');
    case SheetTarget.FRAME_RATE:
      return $r('app.string.index_frame_rate');
    case SheetTarget.SAMPLE_RATE:
      return $r('app.string.index_sample_rate');
    case SheetTarget.CHANNEL:
      return $r('app.string.index_channel_count');
    case SheetTarget.CODEC:
      return $r('app.string.index_video_codec');
    case SheetTarget.SAVE_LOCATION:
      return $r('app.string.index_save_location');
    case SheetTarget.LOG:
      return $r('app.string.index_log_entry');
    case SheetTarget.VIDEO_BITRATE:
      return $r('app.string.index_video_bitrate');
    case SheetTarget.AUDIO_BITRATE:
      return $r('app.string.index_audio_bitrate');
    case SheetTarget.ORIENTATION:
      return $r('app.string.index_record_orientation');
    default:
      return '';
  }
}

/**
 * 按标签数组生成选项列表。
 *
 * 六个弹层原本各自写了一遍 `labels.map((label, index) => ({ label, selected: index === x }))`，
 * 收敛到这一个函数后，新增弹层只需要提供标签数组和当前下标。
 */
export function buildSheetOptions(labels: ResourceStr[], selectedIndex: number): SheetOption[] {
  const options: SheetOption[] = [];
  for (let i = 0; i < labels.length; i++) {
    const option: SheetOption = { label: labels[i], selected: i === selectedIndex };
    options.push(option);
  }
  return options;
}

/** 帧率选项：标签是「数值 + 单位」，所以单独生成一次标签数组 */
export function frameRateOptions(selectedIndex: number): SheetOption[] {
  const labels: ResourceStr[] = [];
  for (let i = 0; i < FRAME_RATES.length; i++) {
    labels.push(`${FRAME_RATES[i]} ${UNIT_FPS}`);
  }
  return buildSheetOptions(labels, selectedIndex);
}

/**
 * 录制方向选项：每个档位都带一句「转屏后会发生什么」。
 *
 * 「横屏 / 竖屏」只说明画布怎么摆，用户真正关心的是「转屏幕时视频会不会跟着变」，
 * 光看标签答不出来，所以每个档位都配一句说明。
 */
export function orientationOptions(selectedIndex: number): SheetOption[] {
  const labels: ResourceStr[] = orientationLabels();
  const hints: ResourceStr[] = [
    $r('app.string.index_orientation_auto_hint'),
    $r('app.string.index_orientation_landscape_hint'),
    $r('app.string.index_orientation_portrait_hint')
  ];
  const options: SheetOption[] = [];
  for (let i = 0; i < labels.length; i++) {
    const option: SheetOption = {
      label: labels[i],
      selected: i === selectedIndex,
      hint: i < hints.length ? hints[i] : undefined
    };
    options.push(option);
  }
  return options;
}
