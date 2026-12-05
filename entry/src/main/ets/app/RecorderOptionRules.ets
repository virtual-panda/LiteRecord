import { SaveLocation } from '../recorder/RecordingTypes';

/**
 * 录屏参数在界面上的取值规则（示例应用层）。
 *
 * 不属于录屏库：库只接受以 bit/s 为单位的原始数值，不关心界面上用 Mbps 还是 kbps，
 * 也不负责把用户输入收敛到合法区间。这里集中存放「界面单位 + 取值范围 + 规整函数」，
 * 让设置页只负责取值和摆布局。
 */

/** 码率在界面上的单位与取值范围：滑块与手动输入共用同一套约束 */
export interface BitrateSpec {
  /** 滑块下限（界面单位） */
  min: number;
  /** 滑块上限（界面单位） */
  max: number;
  /** 滑块步长（视频为 1 Mbps，挡位吸附到个位） */
  step: number;
  /** 界面单位，如 Mbps / kbps */
  unit: string;
}

export const SAMPLE_RATES: number[] = [48000, 44100, 32000, 16000];
export const SAMPLE_RATE_LABELS: ResourceStr[] = ['48000 Hz', '44100 Hz', '32000 Hz', '16000 Hz'];
export const CHANNEL_COUNTS: number[] = [1, 2];
/** 帧率只提供固定几档，避免出现系统无法满足的取值 */
export const FRAME_RATES: number[] = [15, 24, 30, 45, 60];
export const DEFAULT_FRAME_RATE_INDEX: number = 2;
export const CODEC_LABELS: ResourceStr[] = ['H.264 / AAC / MP4', 'H.265 / AAC / MP4'];
/**
 * 保存位置的**全量**枚举顺序，只用于持久化与传给录屏库，不代表界面上可选的项。
 * 新增保存位置时改这里；是否对用户开放由 SAVE_LOCATION_SELECTABLE 决定。
 */
export const SAVE_LOCATION_VALUES: SaveLocation[] =
  [SaveLocation.ALBUM, SaveLocation.DOWNLOAD, SaveLocation.APP_SANDBOX];

/**
 * 界面上允许用户选择的保存位置。
 *
 * **暂不含 APP_SANDBOX**：录屏落在应用私有目录后，用户无法通过文件管理器、相册
 * 或系统分享访问到它，等于数据被锁在应用内。在给出「沙箱文件导出」能力之前，
 * 先隐藏这个入口——库本身仍然完整支持该模式（见 `SaveLocation.APP_SANDBOX`），
 * 应用只是不再把「用户可能永久拿不回来」的选项摆到他面前。
 *
 * 未来作为调试型功能重新开放时，本数组加回 APP_SANDBOX、`saveLocationLabels()`
 * 补一条文案即可，其余逻辑不用动。
 *
 * 注意：`saveLocationIndex` 的语义是**本数组的下标**，不是 SAVE_LOCATION_VALUES 的下标。
 */
export const SAVE_LOCATION_SELECTABLE: SaveLocation[] = [SaveLocation.ALBUM, SaveLocation.DOWNLOAD];
/** 帧率文案单位 */
export const UNIT_FPS: string = 'FPS';

/**
 * 视频码率范围（Mbps）。
 *
 * AVScreenCapture 写文件模式无法自定义码控参数，实测该机型码率超过 30Mbps 时
 * OH_AVScreenCapture_Init 会以 OPERATE_NOT_PERMIT(2) 失败。对手机/平板录屏而言
 * 25Mbps 已足够，故以此为上限。
 */
export const VIDEO_BITRATE: BitrateSpec = { min: 1, max: 25, step: 1, unit: 'Mbps' };
/** 音频码率范围（kbps）：挡位与自定义输入都按整数收敛 */
export const AUDIO_BITRATE: BitrateSpec = { min: 16, max: 320, step: 1, unit: 'kbps' };
/**
 * 音频码率的固定挡位。
 *
 * 只列常见取值，覆盖语音（64）到高质量音乐（320）；
 * 没覆盖到的值走弹层里的自定义输入框，不给滑块——
 * 音频码率的合理区间很窄，滑块精度反而不如直接输数字。
 */
export const AUDIO_BITRATE_PRESETS: number[] = [64, 96, 128, 160, 192, 256, 320];
export const MBPS_TO_BPS: number = 1000000;
export const KBPS_TO_BPS: number = 1000;

// ----------------------------------------------------------------------
// 带 i18n 资源的静态数据
//
// 这些文案来自 $r()，必须在**调用时**求值，不能写成模块顶层常量
// （模块加载早于 UI 上下文就绪）。因此统一用函数返回。
// ----------------------------------------------------------------------

/** 长宽比文案，顺序与 RATIO_16_9 / RATIO_4_3 / RATIO_DEVICE 一致 */
export function ratioLabels(): ResourceStr[] {
  return [
    '16 : 9',
    '4 : 3',
    $r('app.string.index_ratio_device')
  ];
}

/** 录制方向文案，顺序与 RecordOrientation 一致（自动 / 横屏 / 竖屏） */
export function orientationLabels(): ResourceStr[] {
  return [
    $r('app.string.index_orientation_auto'),
    $r('app.string.index_orientation_landscape'),
    $r('app.string.index_orientation_portrait')
  ];
}

/** 声道数文案，顺序与 CHANNEL_COUNTS 一一对应 */
export function channelLabels(): ResourceStr[] {
  return [
    $r('app.string.index_channel_mono'),
    $r('app.string.index_channel_stereo')
  ];
}

/** 保存位置文案，顺序与 SAVE_LOCATION_SELECTABLE 一一对应 */
export function saveLocationLabels(): ResourceStr[] {
  return [
    $r('app.string.index_save_album'),
    $r('app.string.index_save_download')
  ];
}

// ----------------------------------------------------------------------
// 纯函数：码率取值规整
//
// 需求：以 Mbps / kbps 为单位，精确到小数点后 1 位，超出的小数位直接舍去（不四舍五入）。
// ----------------------------------------------------------------------

/** 舍去第 1 位以外的所有小数位 */
export function truncateToTenth(value: number): number {
  if (isNaN(value) || value <= 0) {
    return 0;
  }
  return Math.floor(value * 10) / 10;
}

/** 把任意输入收敛到 [min, max] 并保留 1 位小数；非法输入回落到下限 */
export function normalizeBitrate(value: number, spec: BitrateSpec): number {
  if (isNaN(value)) {
    return spec.min;
  }
  if (value < spec.min) {
    return spec.min;
  }
  if (value > spec.max) {
    return spec.max;
  }
  return truncateToTenth(value);
}

/**
 * 整数码率的规整（音频用）。
 *
 * 音频码率在界面上精确到个位，多余小数同样直接舍去——
 * 与视频「舍去第 1 位以外小数」保持同一套规则，不做四舍五入。
 */
export function normalizeIntegerBitrate(value: number, spec: BitrateSpec): number {
  if (isNaN(value)) {
    return spec.min;
  }
  if (value < spec.min) {
    return spec.min;
  }
  if (value > spec.max) {
    return spec.max;
  }
  return Math.floor(value);
}

/**
 * 滑块回调值的规整。
 *
 * 滑块按 step 累加后可能带浮点噪声（如 9.999999999999998），
 * 直接截断会得到 9.9，因此先归整到百万分之一再截断。
 */
export function normalizeSliderValue(value: number, spec: BitrateSpec): number {
  const stable: number = Math.round(value * 1000000) / 1000000;
  return normalizeBitrate(stable, spec);
}

/** 按 1 位小数格式化，用于回填输入框 */
export function formatTenth(value: number): string {
  return value.toFixed(1);
}

/** 整数格式化，用于回填音频码率输入框 */
export function formatInteger(value: number): string {
  return `${Math.floor(value)}`;
}

// ----------------------------------------------------------------------
// 纯函数：把持久化的数值/枚举还原成选项下标
// ----------------------------------------------------------------------

/** 在取值数组中定位目标值，找不到时回退到默认下标 */
export function matchIndex(values: number[], target: number, fallback: number): number {
  for (let i = 0; i < values.length; i++) {
    if (values[i] === target) {
      return i;
    }
  }
  return fallback;
}

/**
 * 按保存位置枚举定位其在「可选列表」中的下标。
 *
 * 不在可选列表里的值（例如旧版本存的 APP_SANDBOX）一律回退到默认的相册：
 * 否则用户会被留在一个界面上根本改不掉的保存位置。
 */
export function matchSaveLocation(location: SaveLocation): number {
  for (let i = 0; i < SAVE_LOCATION_SELECTABLE.length; i++) {
    if (SAVE_LOCATION_SELECTABLE[i] === location) {
      return i;
    }
  }
  return 0;
}
