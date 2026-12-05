import { display } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

/**
 * 分辨率与录制方向的纯数学规则（示例应用层）。
 *
 * 核心模型：
 * - 分辨率只描述**一组边长**：长边 + 长宽比，短边由比例推导，本身不含方向；
 * - 录制方向决定这组边长**怎么摆进画布**：横屏 = 长边当宽，竖屏 = 长边当高；
 * - 画布尺寸 = 最终输出视频的分辨率，与真实屏幕尺寸是两件事，
 *   系统按 FillMode 把屏幕内容塞进画布（拉伸或保持比例留黑）。
 *
 * 短边必须是整数：编码器只接受整数像素，`宽 = 高 × 比例` 一旦除不尽，
 * 得到的宽就是小数。这里不做四舍五入（四舍五入会悄悄破坏用户指定的长宽比），
 * 而是判定非法并给出就近的合法高度，由用户确认后套用。
 */

/** 长宽比，已化简为互质的整数对（longSide > shortSide） */
export interface RatioSpec {
  longSide: number;
  shortSide: number;
}

/** 画布尺寸，即输出视频的像素宽高 */
export interface CanvasSize {
  width: number;
  height: number;
}

/**
 * 屏幕度量（px）。
 *
 * `width` / `height` 是**当前朝向**下的值（旋转后两者互换）；
 * `longSide` / `shortSide` 与朝向无关，用于「遵循设备」比例的计算。
 */
export interface DisplayMetrics {
  width: number;
  height: number;
  longSide: number;
  shortSide: number;
}

/** 长宽比枚举下标：16:9 */
export const RATIO_16_9: number = 0;
/** 长宽比枚举下标：4:3 */
export const RATIO_4_3: number = 1;
/** 长宽比枚举下标：遵循设备（真实比例，如 347 : 153） */
export const RATIO_DEVICE: number = 2;
export const RATIO_COUNT: number = 3;

/** 短边低于这个值基本不可用（文字会糊成一团） */
export const MIN_SIDE: number = 240;
/** 长边高于这个值超出常见编码器能力，Init 会失败 */
export const MAX_SIDE: number = 4320;

/**
 * 分辨率的选择项。
 *
 * 前五项是「常用分辨率」，直接对应一组固定的**长边**，用户不需要理解比例；
 * 只有 `CUSTOM` 才把比例与高度交到用户手里。这样默认路径上不会出现
 * 「改比例 → 高度变非法 → 标红」这种第一次使用就撞上的坑。
 *
 * 顺序即列表顺序：跟随系统置顶，其余按长边从大到小，自定义垫底。
 */
export enum ResolutionChoice {
  /** 设备原始分辨率（长边 = 屏幕长边，比例 = 屏幕真实比例） */
  FOLLOW_SYSTEM = 0,
  /** 1920 长边 + 16:9 */
  FHD_16_9 = 1,
  /** 1280 长边 + 16:9 */
  HD_16_9 = 2,
  /** 1920 长边 + 设备比例（近似 1080p，短边随设备比例变化） */
  FHD_DEVICE = 3,
  /** 1280 长边 + 设备比例（近似 720p） */
  HD_DEVICE = 4,
  /** 自定义：比例 + 高度由用户输入 */
  CUSTOM = 5
}

export const CHOICE_COUNT: number = 6;
/** 默认选「跟随系统」：不选任何档位时，最贴近设备原生表现 */
export const DEFAULT_CHOICE: ResolutionChoice = ResolutionChoice.FOLLOW_SYSTEM;

/** 自定义模式下的默认长边 */
export const DEFAULT_LONG_EDGE: number = 1920;

/**
 * 录制方向。
 *
 * 与分辨率**解耦**：分辨率给出边长，方向只决定画布怎么摆。
 */
export enum RecordOrientation {
  /** 跟随屏幕：按启动时的屏幕朝向摆画布，转屏时宽高互换 */
  AUTO = 0,
  /** 横屏：长边当宽，画布横置 */
  LANDSCAPE = 1,
  /** 竖屏：长边当高，画布竖置 */
  PORTRAIT = 2
}

export const ORIENTATION_COUNT: number = 3;
export const DEFAULT_ORIENTATION: RecordOrientation = RecordOrientation.AUTO;

/**
 * 每个「常用分辨率」档位的长边。
 *
 * 返回 -1 表示「不由档位决定」（跟随系统取设备长边，自定义取用户输入）。
 */
export function choiceLongEdge(choice: ResolutionChoice): number {
  switch (choice) {
    case ResolutionChoice.FHD_16_9:
    case ResolutionChoice.FHD_DEVICE:
      return 1920;
    case ResolutionChoice.HD_16_9:
    case ResolutionChoice.HD_DEVICE:
      return 1280;
    default:
      return -1;
  }
}

/** 档位对应的比例；自定义时由 `ratioIndex` 决定，故这里也接收它 */
export function choiceRatio(choice: ResolutionChoice, ratioIndex: number,
  metrics: DisplayMetrics): RatioSpec {
  switch (choice) {
    case ResolutionChoice.FHD_16_9:
    case ResolutionChoice.HD_16_9:
      return { longSide: 16, shortSide: 9 };
    case ResolutionChoice.FOLLOW_SYSTEM:
    case ResolutionChoice.FHD_DEVICE:
    case ResolutionChoice.HD_DEVICE:
      return ratioOf(RATIO_DEVICE, metrics);
    default:
      return ratioOf(ratioIndex, metrics);
  }
}

/** 求最大公约数（欧几里得） */
export function gcd(a: number, b: number): number {
  let x: number = Math.abs(Math.round(a));
  let y: number = Math.abs(Math.round(b));
  while (y !== 0) {
    const rest: number = x % y;
    x = y;
    y = rest;
  }
  return x === 0 ? 1 : x;
}

/**
 * 读取当前屏幕度量。
 *
 * 查询失败时回退到 1080×2340（常见竖屏手机），保证界面仍可用，
 * 不要让一次 display 查询失败把整页设置拖垮。
 */
export function readDisplay(): DisplayMetrics {
  try {
    const info: display.Display = display.getDefaultDisplaySync();
    const longSide: number = Math.max(info.width, info.height);
    const shortSide: number = Math.min(info.width, info.height);
    return { width: info.width, height: info.height, longSide: longSide, shortSide: shortSide };
  } catch (error) {
    console.error(`getDefaultDisplaySync failed: ${(error as BusinessError).message}`);
    return { width: 1080, height: 2340, longSide: 2340, shortSide: 1080 };
  }
}

/** 按长宽比下标取化简后的比例 */
export function ratioOf(ratioIndex: number, metrics: DisplayMetrics): RatioSpec {
  if (ratioIndex === RATIO_DEVICE) {
    const divisor: number = gcd(metrics.longSide, metrics.shortSide);
    return {
      longSide: Math.max(1, Math.round(metrics.longSide / divisor)),
      shortSide: Math.max(1, Math.round(metrics.shortSide / divisor))
    };
  }
  if (ratioIndex === RATIO_4_3) {
    return { longSide: 4, shortSide: 3 };
  }
  return { longSide: 16, shortSide: 9 };
}

/** 设备真实长宽比的展示文案，如 `347 : 153` */
export function deviceRatioLabel(metrics: DisplayMetrics): string {
  const ratio: RatioSpec = ratioOf(RATIO_DEVICE, metrics);
  return `${ratio.longSide} : ${ratio.shortSide}`;
}

/**
 * 这个方向下画布是否横置。
 *
 * 自动方向取「启动时的屏幕朝向」：display 的宽大于高即为横向。
 */
export function isLandscapeCanvas(orientation: RecordOrientation, metrics: DisplayMetrics): boolean {
  switch (orientation) {
    case RecordOrientation.LANDSCAPE:
      return true;
    case RecordOrientation.PORTRAIT:
      return false;
    default:
      return metrics.width > metrics.height;
  }
}

/** 由长边与比例推导短边（调用前必须先通过 legalLongEdge 校验） */
export function shortEdgeOf(longEdge: number, ratio: RatioSpec): number {
  return Math.round(longEdge * ratio.shortSide / ratio.longSide);
}

/** 组装画布尺寸：方向决定长边当宽还是当高 */
export function canvasSize(longEdge: number, ratio: RatioSpec, landscape: boolean): CanvasSize {
  const shortEdge: number = shortEdgeOf(longEdge, ratio);
  if (landscape) {
    return { width: longEdge, height: shortEdge };
  }
  return { width: shortEdge, height: longEdge };
}

/**
 * 「近似」档位的短边：按比例算出小数后**圆到最近的偶数**。
 *
 * 和严格档位的区别：16:9 的 1920 能整除，但设备比例（本机 347:153）算出来是
 * 846.57 这种小数。这类档位本身就是「贴近设备比例的 1080p」，短边允许取整；
 * 取偶数是因为 4:2:0 子采样要求边长是偶数，奇数会边缘发绿或被 Init 拒绝。
 */
export function approxShortEdge(longEdge: number, ratio: RatioSpec): number {
  const raw: number = longEdge * ratio.shortSide / ratio.longSide;
  return Math.max(2, Math.round(raw / 2) * 2);
}

/** 近似档位的画布尺寸 */
export function approxCanvasSize(longEdge: number, ratio: RatioSpec, landscape: boolean): CanvasSize {
  const shortEdge: number = approxShortEdge(longEdge, ratio);
  if (landscape) {
    return { width: longEdge, height: shortEdge };
  }
  return { width: shortEdge, height: longEdge };
}

/**
 * 任一选择项在当前方向下的实际画布尺寸。
 *
 * **列表、行上、弹层预览三处都只从这里取数**，口径只留一份，
 * 否则很容易出现「列表写 1920 × 1080、行上写 1080 × 1920」的分裂。
 */
export function choiceSize(choice: ResolutionChoice, ratioIndex: number, longEdge: number,
  metrics: DisplayMetrics, landscape: boolean): CanvasSize {
  const ratio: RatioSpec = choiceRatio(choice, ratioIndex, metrics);
  if (choice === ResolutionChoice.CUSTOM) {
    return canvasSize(normalizeLongEdge(longEdge, ratio), ratio, landscape);
  }
  if (choice === ResolutionChoice.FOLLOW_SYSTEM) {
    return canvasSize(metrics.longSide, ratio, landscape);
  }
  const long: number = choiceLongEdge(choice);
  if (choice === ResolutionChoice.FHD_DEVICE || choice === ResolutionChoice.HD_DEVICE) {
    return approxCanvasSize(long, ratio, landscape);
  }
  return canvasSize(long, ratio, landscape);
}

/**
 * 形状是否成立：宽度必须是整数，且宽高都得是**偶数**。
 *
 * 偶数这一条不能省：编码器按 4:2:0 做色度子采样，奇数边长要么被 Init 直接拒绝，
 * 要么录出来边缘发绿。实测 16:9 竖屏取高度 2160 会算出 1215（奇数），
 * 只校验「整数」是拦不住的。
 */
function isShapeLegal(height: number, ratio: RatioSpec, landscape: boolean): boolean {
  if (!Number.isInteger(height) || height <= 0) {
    return false;
  }
  const width: number = widthForHeight(height, ratio, landscape);
  if (!Number.isInteger(width)) {
    return false;
  }
  return width % 2 === 0 && height % 2 === 0;
}

/**
 * 当前方向下「高度」的合法步长。
 *
 * 先按比例算出「宽度是整数」的最小步长（16:9 横屏是 9、竖屏是 16），
 * 再往上找第一个满足「宽高皆偶数」的倍数：
 * - 16:9 横屏 → 18（width = 16h/9 恒为偶数，但 h 必须是偶数）
 * - 16:9 竖屏 → 32（width = 9h/16，h 要是 16 的倍数，还要求 h/16 为偶数）
 *
 * 推导写死不划算（「遵循设备」的比例是运行期算出来的），所以直接小步试算。
 */
export function heightStep(ratio: RatioSpec, landscape: boolean): number {
  const base: number = landscape ? ratio.shortSide : ratio.longSide;
  for (let multiple = 1; multiple <= 64; multiple++) {
    const candidate: number = base * multiple;
    if (isShapeLegal(candidate, ratio, landscape)) {
      return candidate;
    }
  }
  return base;
}

/** 由高度反推宽度（可能得到小数，仅在合法时调用） */
export function widthForHeight(height: number, ratio: RatioSpec, landscape: boolean): number {
  const widthPart: number = landscape ? ratio.longSide : ratio.shortSide;
  const heightPart: number = landscape ? ratio.shortSide : ratio.longSide;
  return height * widthPart / heightPart;
}

/** 高度是否合法：宽是整数且宽高都是偶数，并且两侧都在编码器可接受范围内 */
export function isLegalHeight(height: number, ratio: RatioSpec, landscape: boolean): boolean {
  if (!isShapeLegal(height, ratio, landscape)) {
    return false;
  }
  if (height % heightStep(ratio, landscape) !== 0) {
    return false;
  }
  const width: number = widthForHeight(height, ratio, landscape);
  return Math.min(width, height) >= MIN_SIDE && Math.max(width, height) <= MAX_SIDE;
}

/**
 * 就近的合法高度，供「输入不合法」时推荐。
 *
 * 返回 [向下取整, 向上取整] 两个值（去重、过滤掉越界的），
 * 空数组表示附近没有可用值（例如比例本身超出范围）。
 */
export function legalHeightsNear(height: number, ratio: RatioSpec, landscape: boolean): number[] {
  const step: number = heightStep(ratio, landscape);
  if (!Number.isFinite(height) || height <= 0) {
    return [];
  }
  const lower: number = Math.floor(height / step) * step;
  const upper: number = lower + step;
  const result: number[] = [];
  if (lower > 0 && isLegalHeight(lower, ratio, landscape)) {
    result.push(lower);
  }
  if (upper !== lower && isLegalHeight(upper, ratio, landscape)) {
    result.push(upper);
  }
  return result;
}

/** 高度 → 长边：横屏时高度是短边，需要按比例放大 */
export function longEdgeFromHeight(height: number, ratio: RatioSpec, landscape: boolean): number {
  if (!landscape) {
    return height;
  }
  return Math.round(height * ratio.longSide / ratio.shortSide);
}

/** 长边 → 当前方向下的高度：竖屏时高度就是长边 */
export function heightFromLongEdge(longEdge: number, ratio: RatioSpec, landscape: boolean): number {
  if (!landscape) {
    return longEdge;
  }
  return shortEdgeOf(longEdge, ratio);
}

/** 长边是否可用（决定预设档位与「遵循设备」是否越界） */
export function isLegalLongEdge(longEdge: number, ratio: RatioSpec): boolean {
  if (!Number.isInteger(longEdge) || longEdge <= 0) {
    return false;
  }
  if (longEdge % ratio.longSide !== 0) {
    return false;
  }
  return isLegalHeight(heightFromLongEdge(longEdge, ratio, true), ratio, true);
}

/**
 * 把任意长边收敛到最近的合法值，用于回填历史/异常数据。
 * 找不到合法值时回退到默认档位。
 */
export function normalizeLongEdge(longEdge: number, ratio: RatioSpec): number {
  if (isLegalLongEdge(longEdge, ratio)) {
    return longEdge;
  }
  const step: number = ratio.longSide;
  const lower: number = Math.max(step, Math.floor(longEdge / step) * step);
  const upper: number = lower + step;
  if (isLegalLongEdge(upper, ratio)) {
    return upper;
  }
  if (isLegalLongEdge(lower, ratio)) {
    return lower;
  }
  return DEFAULT_LONG_EDGE;
}
