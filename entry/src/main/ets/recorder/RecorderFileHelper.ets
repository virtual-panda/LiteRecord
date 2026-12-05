import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';

/**
 * 录制输出文件句柄。
 */
export interface OutputFile {
  /** 已打开的文件对象，录制结束后需要 closeSync 释放 */
  file: fileIo.File;
  /** 文件绝对路径；相册资源此处为媒体库 uri */
  path: string;
  /** 文件名（含 .mp4 后缀） */
  fileName: string;
}

/**
 * 录屏文件工具：负责创建输出文件并返回可写入的 fd。
 *
 * AVScreenCaptureRecorder 只支持 MP4 容器，因此文件后缀固定为 .mp4。
 */
export class RecorderFileHelper {
  /**
   * 在应用沙箱 filesDir/videos 下创建文件，不需要任何权限。
   */
  static createInSandbox(context: common.Context, fileName: string): OutputFile {
    const dir: string = `${context.filesDir}/videos`;
    if (!fileIo.accessSync(dir)) {
      fileIo.mkdirSync(dir);
    }
    const path: string = `${dir}/${fileName}`;
    const file = fileIo.openSync(path,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    return { file: file, path: path, fileName: fileName };
  }

  /**
   * 在系统 Download/<包名> 目录下创建文件，会触发一次系统目录授权弹窗。
   */
  static async createInDownload(context: common.UIAbilityContext, fileName: string): Promise<OutputFile> {
    const options = new picker.DocumentSaveOptions();
    // 设为 DOWNLOAD 后，返回的是目录 URI，newFileNames / fileSuffixChoices 均不生效
    options.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    const documentViewPicker = new picker.DocumentViewPicker(context);
    const uris = await documentViewPicker.save(options);
    const dirUri: string = uris[0];
    // 新文件尚不存在，必须先把 FileUri 转成真实 path 再打开
    const path: string = new fileUri.FileUri(`${dirUri}/${fileName}`).path;
    const file = fileIo.openSync(path,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    return { file: file, path: path, fileName: fileName };
  }

  /**
   * 在系统相册中创建一个视频资源并打开。
   *
   * 必须由 SaveButton 的点击回调触发：媒体库写入权限由安全控件临时授予，
   * 且 createAsset 需要在授权时效内（API 20 之后为 1 分钟）完成调用。
   * 拿到 uri 后即可持续写入，写入过程不受授权时效限制。
   */
  static async createInAlbum(context: common.UIAbilityContext, fileName: string): Promise<OutputFile> {
    const helper = photoAccessHelper.getPhotoAccessHelper(context);
    const options: photoAccessHelper.CreateOptions = {
      title: fileName.replace(/\.mp4$/i, '')
    };
    const uri: string = await helper.createAsset(photoAccessHelper.PhotoType.VIDEO, 'mp4', options);
    const file = fileIo.openSync(uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
    return { file: file, path: uri, fileName: fileName };
  }

  /**
   * 删除媒体库中的资源，用于录制未成功时回收已创建的空白资源。
   * 该操作会触发系统确认弹窗；调用方需容忍失败（例如授权已过期）。
   */
  static async deleteInAlbum(context: common.UIAbilityContext, uri: string): Promise<void> {
    await photoAccessHelper.MediaAssetChangeRequest.deleteAssets(context, [uri]);
  }
}
