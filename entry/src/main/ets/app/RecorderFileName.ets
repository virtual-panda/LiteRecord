/**
 * 录制文件名生成（示例应用层）。
 *
 * 不属于录屏库：库只负责录制与写文件，文件名由调用者决定。
 * 本示例按录屏开始时的时间戳来生成文件名，
 * 可根据实际需求调整。
 */
export class RecorderFileName {
  /** 生成形如 ScreenRecord_20261011_153012.mp4 的文件名 */
  static generate(): string {
    const now = new Date();
    const pad = (value: number): string => value < 10 ? `0${value}` : `${value}`;
    const stamp: string = `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}` +
      `_${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
    return `ScreenRecord_${stamp}.mp4`;
  }
}
