# LiteRecord Openharmony

简单强大的录屏软件。

## 总览

开发者在华为应用市场找了半天，竟没有一个录屏软件是免费、可调全部参数、开源的，一怒之下开发本软件。

支持调整分辨率、帧率、视频码率、音频码率、视频编码（AVC or HEVC）、录制方向、是否录制麦克风音频。

支持直接存储到相册，免去二次复制，在这个硬盘死贵的时代帮你节省磁盘寿命。

## 下载

[AppGallery](https://appgallery.huawei.com/app/detail?id=virtualpanda.screenrecorder.hmos)

在 HarmonyOS NEXT 系统的设备上前往 AppGallery 下载。

或者，可以 clone 本仓库自己构建。应用最低要求 API 26（HarmonyOS 7.0）。

## 从源码构建

1. 安装 DevEco Studio，并装 **OpenHarmony SDK 26.0.0**。
   工程用 `runtimeOS: "OpenHarmony"` 构建，只有这份 SDK 打出的包才带
   `releaseType: Release`；HarmonyOS SDK 会给包打上 `Beta` 标记，无法上架。
2. 打开工程后进 `File → Project Structure → Signing Configs`，
   勾选 `Automatically generate signature`（需登录华为开发者账号），点 `Apply` / `OK`。
3. `Build → Build Hap(s)`。

**为什么第 2 步必须自己做：** 仓库里的 `build-profile.json5` 不含签名配置
（`"signingConfigs": []`）。签名段里会写入本机绝对路径与签名口令，
那份内容只对特定的一台机器有意义，入库既泄露隐私、也帮不到别人。

IDE 在自动签名后会把配置写回 `build-profile.json5`——那是你本机的改动，不要提交回去。
想让它长期生效，把那一段复制到 `.sign/sign-config.json5`（照着根目录的
`signing.example.json5` 填），再把 `build-profile.json5` 里的 `signingConfigs` 改回 `[]`。
hvigor 会直接读这个文件，命令行 `assembleHap` 也就能出带签名的包。
这个机制需要 DevEco Studio 26.0.1 及以上，更低的版本会静默构建出无签名的包。

## 技术

当前使用 OpenHarmony 提供的 C++ 录屏写文件接口。

鸿蒙有三个录屏，分别是 ArkTS、C++ AVScreenCapture 录屏写文件、C++ AVScreenCapture 录屏取视频流。性能上 ArkTS < C++ 写文件 < C++ 取视频流，开发难度、设置自由度上反之。

令人轻松绷住的是，ArkTS 的录屏 API 不支持设置帧率，这意味着一个只会 arkts 的 TS 小子（不是这话怎么有点涩涩）写不了录 60 帧的程序。因此，开发者将会把这个软件的 native 录屏部分拆出来，做成一个可以一键导入、一键传参、一键启动的库。

## 关于文档

文档正在编写中，暂未随仓库发布。

项目要做到“事事有文档”。

## 许可

使用 GPLv3 许可。未来录屏 native 库按照 MIT 协议进行许可。

## 接下来...


| 目标                         | 详细说明                                                                 | 完成情况❌✅⚠️ |
| :--------------------------- | ------------------------------------------------------------------------ | ---------------- |
| 支持选择窗口                 | 使用官方 API 中的窗口选择器，提供只录制特定窗口的功能                      | ❌               |
| 支持强制指定录制方向         | 允许用户在录制开始前强制指定录屏方向                                     | ❌               |
| 支持横、竖、电视等布局       | AVSC 录制接口支持手机平板、PC、电视，本应用也将给予相应的平台特化 UI 适配。 | ❌               |
| 把 C++ 录屏部分封装成 HAR 源码包 | 提供 arkts 录屏接口，实现一键导入、一键传参、一键录屏，并且发布到 OHPM      | ❌               |
| C++ 录屏库迁移到“录屏取视频流” | 使用更高性能、更高自由度的接口，同时保证 arkts 接口的易用性 | ❌ |

## AI 参与

本项目大量使用 AI 参与，但是所有 AI 产出必须经过人工审计。

纯自主智能体与流窜 AI、流窜肥鱼不得参与本项目，智能体产出必须由智能体的命令人负责。