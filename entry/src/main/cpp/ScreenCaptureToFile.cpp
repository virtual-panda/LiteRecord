#include "ScreenCaptureToFile.h"

#include <string>
#include <thread>
#include <utility>

#include <hilog/log.h>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "LiteRecordCapture"

namespace screencapture {

namespace {
constexpr int32_t kDefaultFrameRate = 30;
}

ScreenCaptureToFile &ScreenCaptureToFile::GetInstance()
{
    static ScreenCaptureToFile instance;
    return instance;
}

OH_VideoCodecFormat ScreenCaptureToFile::ToCodecFormat(int32_t codec)
{
    // 若当前 SDK 未定义 OH_H265，编译报错时改成 OH_VideoCodecFormat::OH_HEVC 或直接返回 OH_H264。
    return codec == VIDEO_CODEC_H265
        ? OH_VideoCodecFormat::OH_H265
        : OH_VideoCodecFormat::OH_H264;
}

int32_t ScreenCaptureToFile::Start(const CaptureOptions &options)
{
    std::lock_guard<std::mutex> lock(mutex_);

    if (capture_ != nullptr) {
        OH_LOG_WARN(LOG_APP, "已存在录屏实例，正在释放旧实例");
        OH_AVScreenCapture_StopScreenRecording(capture_);
        OH_AVScreenCapture_Release(capture_);
        capture_ = nullptr;
    }
    if (options.fd <= 0) {
        OH_LOG_ERROR(LOG_APP, "非法文件 fd: %{public}d", options.fd);
        return AV_SCREEN_CAPTURE_ERR_INVALID_VAL;
    }

    capture_ = OH_AVScreenCapture_Create();
    if (capture_ == nullptr) {
        OH_LOG_ERROR(LOG_APP, "OH_AVScreenCapture_Create 失败");
        return AV_SCREEN_CAPTURE_ERR_BASE;
    }
    frameRate_ = options.frameRate > 0 ? options.frameRate : kDefaultFrameRate;
    showCursor_ = options.showCursor;
    followRotation_ = options.followRotation;
    stretchToFill_ = options.stretchToFill;
    pickWindow_ = options.pickWindow;

    // ---- 音频：内录为必填项；麦克风按需，两者同时启用时采样参数必须一致 ----
    OH_AudioCaptureInfo micCapInfo = {
        .audioSampleRate = options.audioSampleRate,
        .audioChannels = options.audioChannelCount,
        .audioSource = OH_MIC
    };
    OH_AudioCaptureInfo innerCapInfo = {
        .audioSampleRate = options.audioSampleRate,
        .audioChannels = options.audioChannelCount,
        .audioSource = OH_ALL_PLAYBACK
    };
    OH_AudioEncInfo audioEncInfo = {
        .audioBitrate = options.audioBitrate,
        .audioCodecformat = OH_AudioCodecFormat::OH_AAC_LC
    };
    OH_AudioInfo audioInfo = {
        .micCapInfo = micCapInfo,
        .innerCapInfo = innerCapInfo,
        .audioEncInfo = audioEncInfo
    };

    // ---- 视频 ----
    OH_VideoCaptureInfo videoCapInfo = {
        .videoFrameWidth = options.width,
        .videoFrameHeight = options.height,
        .videoSource = OH_VIDEO_SOURCE_SURFACE_RGBA
    };
    OH_VideoEncInfo videoEncInfo = {
        .videoCodec = ToCodecFormat(options.videoCodec),
        .videoBitrate = options.videoBitrate,
        .videoFrameRate = frameRate_
    };
    OH_VideoInfo videoInfo = {
        .videoCapInfo = videoCapInfo,
        .videoEncInfo = videoEncInfo
    };

    // ---- 输出文件：url 必须是 fd://<fd> 形式 ----
    std::string url = "fd://" + std::to_string(options.fd);
    OH_RecorderInfo recorderInfo = {
        .url = const_cast<char *>(url.c_str()),
        .fileFormat = OH_ContainerFormatType::CFT_MPEG_4
    };

    OH_AVScreenCaptureConfig config = {};
    config.captureMode = OH_CAPTURE_HOME_SCREEN;
    config.dataType = OH_CAPTURE_FILE;
    config.audioInfo = audioInfo;
    config.videoInfo = videoInfo;
    config.recorderInfo = recorderInfo;

    OH_AVScreenCapture_SetMicrophoneEnabled(capture_, options.micEnabled);
    OH_AVScreenCapture_SetErrorCallback(capture_, OnError, this);
    OH_AVScreenCapture_SetStateCallback(capture_, OnStateChange, this);

    // ---- 录屏策略与画布旋转 ----
    // 两者官方都要求「在录屏启动之前」下发，放在 STATE_STARTED 回调里不保证生效。
    // 策略属于增强能力：失败只影响「跟随旋转」与「拉伸」的语义，不应阻断录制。
    ApplyCaptureStrategy();
    int32_t rotationRet = OH_AVScreenCapture_SetCanvasRotation(capture_, !followRotation_);
    OH_LOG_INFO(LOG_APP, "SetCanvasRotation(%{public}d) ret=%{public}d", !followRotation_, rotationRet);

    int32_t ret = OH_AVScreenCapture_Init(capture_, config);
    if (ret != AV_SCREEN_CAPTURE_ERR_OK) {
        OH_LOG_ERROR(LOG_APP, "OH_AVScreenCapture_Init 失败: %{public}d", ret);
        OH_AVScreenCapture_Release(capture_);
        capture_ = nullptr;
        return ret;
    }

    ret = OH_AVScreenCapture_StartScreenRecording(capture_);
    if (ret != AV_SCREEN_CAPTURE_ERR_OK) {
        OH_LOG_ERROR(LOG_APP, "OH_AVScreenCapture_StartScreenRecording 失败: %{public}d", ret);
        OH_AVScreenCapture_Release(capture_);
        capture_ = nullptr;
        return ret;
    }

    running_ = true;
    OH_LOG_INFO(LOG_APP,
                "录屏已启动: fd=%{public}d, %{public}dx%{public}d, fps=%{public}d, codec=%{public}d, "
                "followRotation=%{public}d, stretchToFill=%{public}d, pickWindow=%{public}d",
                options.fd, options.width, options.height, frameRate_, options.videoCodec,
                options.followRotation, options.stretchToFill, options.pickWindow);
    return AV_SCREEN_CAPTURE_ERR_OK;
}

int32_t ScreenCaptureToFile::Stop()
{
    std::lock_guard<std::mutex> lock(mutex_);
    if (capture_ == nullptr) {
        running_ = false;
        return AV_SCREEN_CAPTURE_ERR_OK;
    }
    int32_t ret = OH_AVScreenCapture_StopScreenRecording(capture_);
    OH_AVScreenCapture_Release(capture_);
    capture_ = nullptr;
    running_ = false;
    OH_LOG_INFO(LOG_APP, "录屏已停止, ret=%{public}d", ret);
    return ret;
}

bool ScreenCaptureToFile::IsRunning()
{
    std::lock_guard<std::mutex> lock(mutex_);
    return running_;
}

bool ScreenCaptureToFile::IsPaused()
{
    std::lock_guard<std::mutex> lock(mutex_);
    return paused_;
}

int32_t ScreenCaptureToFile::Pause()
{
    std::lock_guard<std::mutex> lock(mutex_);
    if (capture_ == nullptr) {
        OH_LOG_WARN(LOG_APP, "Pause: 当前没有录制会话");
        return AV_SCREEN_CAPTURE_ERR_OPERATE_NOT_PERMIT;
    }
    int32_t ret = OH_AVScreenCapture_PauseScreenCapture(capture_);
    if (ret == AV_SCREEN_CAPTURE_ERR_OK) {
        paused_ = true;
    }
    OH_LOG_INFO(LOG_APP, "PauseScreenCapture ret=%{public}d", ret);
    return ret;
}

int32_t ScreenCaptureToFile::Resume()
{
    std::lock_guard<std::mutex> lock(mutex_);
    if (capture_ == nullptr) {
        OH_LOG_WARN(LOG_APP, "Resume: 当前没有录制会话");
        return AV_SCREEN_CAPTURE_ERR_OPERATE_NOT_PERMIT;
    }
    int32_t ret = OH_AVScreenCapture_ResumeScreenCapture(capture_);
    if (ret == AV_SCREEN_CAPTURE_ERR_OK) {
        paused_ = false;
    }
    OH_LOG_INFO(LOG_APP, "ResumeScreenCapture ret=%{public}d", ret);
    return ret;
}

int32_t ScreenCaptureToFile::SetMicEnabled(bool enabled)
{
    std::lock_guard<std::mutex> lock(mutex_);
    if (capture_ == nullptr) {
        OH_LOG_WARN(LOG_APP, "SetMicEnabled: 当前没有录制会话");
        return AV_SCREEN_CAPTURE_ERR_OPERATE_NOT_PERMIT;
    }
    OH_AVScreenCapture_SetMicrophoneEnabled(capture_, enabled);
    OH_LOG_INFO(LOG_APP, "SetMicrophoneEnabled(%{public}d)", enabled);
    return AV_SCREEN_CAPTURE_ERR_OK;
}

void ScreenCaptureToFile::SetStopCallback(StopCallback callback)
{
    std::lock_guard<std::mutex> lock(mutex_);
    stopCallback_ = std::move(callback);
}

void ScreenCaptureToFile::OnStateChange(OH_AVScreenCapture *capture,
                                        OH_AVScreenCaptureStateCode stateCode,
                                        void *userData)
{
    auto *self = static_cast<ScreenCaptureToFile *>(userData);
    if (self == nullptr) {
        return;
    }
    switch (stateCode) {
        case OH_SCREEN_CAPTURE_STATE_STARTED:
            OH_LOG_INFO(LOG_APP, "录屏状态: STARTED");
            self->ApplyRuntimeOptions(capture);
            break;
        case OH_SCREEN_CAPTURE_STATE_CANCELED:
            // 用户在授权弹窗中选择「不允许」
            self->ReleaseAsync(STOP_REASON_CANCELED);
            break;
        case OH_SCREEN_CAPTURE_STATE_STOPPED_BY_USER:
            // 用户点击录屏胶囊中的停止按钮
            self->ReleaseAsync(STOP_REASON_STOPPED_BY_USER);
            break;
        case OH_SCREEN_CAPTURE_STATE_STOPPED_BY_USER_SWITCHES:
            self->ReleaseAsync(STOP_REASON_USER_SWITCHED);
            break;
        // 暂停/恢复：胶囊里点暂停走的是 BY_USER，应用侧调 Pause() 走的是 BY_APP。
        // 两条路径都要记下来，否则 IsPaused() 会与实际状态脱节。
        case OH_SCREEN_CAPTURE_STATE_PAUSED_BY_USER:
        case OH_SCREEN_CAPTURE_STATE_PAUSED_BY_APP: {
            std::lock_guard<std::mutex> lock(self->mutex_);
            self->paused_ = true;
            OH_LOG_INFO(LOG_APP, "录屏状态: 已暂停, stateCode=%{public}d", stateCode);
            break;
        }
        case OH_SCREEN_CAPTURE_STATE_RESUMED_BY_USER:
        case OH_SCREEN_CAPTURE_STATE_RESUMED_BY_APP: {
            std::lock_guard<std::mutex> lock(self->mutex_);
            self->paused_ = false;
            OH_LOG_INFO(LOG_APP, "录屏状态: 已恢复, stateCode=%{public}d", stateCode);
            break;
        }
        case OH_SCREEN_CAPTURE_STATE_MIC_UNAVAILABLE:
            OH_LOG_WARN(LOG_APP, "麦克风不可用");
            break;
        case OH_SCREEN_CAPTURE_STATE_INTERRUPTED_BY_OTHER:
        case OH_SCREEN_CAPTURE_STATE_STOPPED_BY_CALL:
            OH_LOG_WARN(LOG_APP, "录屏被中断, stateCode=%{public}d", stateCode);
            break;
        default:
            OH_LOG_INFO(LOG_APP, "录屏状态变更: %{public}d", stateCode);
            break;
    }
}

void ScreenCaptureToFile::OnError(OH_AVScreenCapture *capture, int32_t errorCode, void *userData)
{
    (void)capture;
    (void)userData;
    OH_LOG_ERROR(LOG_APP, "录屏错误: errorCode=%{public}d", errorCode);
}

void ScreenCaptureToFile::ApplyRuntimeOptions(OH_AVScreenCapture *capture)
{
    if (capture == nullptr) {
        return;
    }
    // 以下接口都要求「录屏启动之后」调用才生效，放在 Init 之前无效。
    // SetCanvasRotation / SetCaptureStrategy 属于「启动之前」的接口，固定放在 Start() 里。
    int32_t ret = OH_AVScreenCapture_SetMaxVideoFrameRate(capture, frameRate_);
    OH_LOG_INFO(LOG_APP, "SetMaxVideoFrameRate(%{public}d) ret=%{public}d", frameRate_, ret);
    OH_AVScreenCapture_ShowCursor(capture, showCursor_);
}

int32_t ScreenCaptureToFile::ApplyCaptureStrategy()
{
    if (capture_ == nullptr) {
        return AV_SCREEN_CAPTURE_ERR_INVALID_VAL;
    }
    OH_AVScreenCapture_CaptureStrategy *strategy = OH_AVScreenCapture_CreateCaptureStrategy();
    if (strategy == nullptr) {
        OH_LOG_ERROR(LOG_APP, "CreateCaptureStrategy 失败，回落到系统默认策略");
        return AV_SCREEN_CAPTURE_ERR_BASE;
    }

    // 跟随屏幕旋转：转屏后自动互换虚拟屏宽高。关闭时虚拟屏保持启动时的宽高，
    // 再配合 SetCanvasRotation(true) 就是「锁定方向」。
    int32_t followRet = OH_AVScreenCapture_StrategyForCanvasFollowRotation(strategy, followRotation_);

    OH_AVScreenCapture_FillMode mode = stretchToFill_
        ? OH_AVScreenCapture_FillMode::OH_SCREENCAPTURE_FILLMODE_SCALE_TO_FILL
        : OH_AVScreenCapture_FillMode::OH_SCREENCAPTURE_FILLMODE_ASPECT_SCALE_FIT;
    int32_t fillRet = OH_AVScreenCapture_StrategyForFillMode(strategy, mode);

    // 允许暂停：默认是 false，不显式打开的话系统胶囊里根本不会出现暂停按钮。
    // 这是 API 26 才有的策略项，失败只影响「能否暂停」，不阻断录制。
    int32_t pauseRet = OH_AVScreenCapture_StrategyForPause(strategy, true);

    // 录屏开始后弹系统 Picker，让用户选某个窗口（Phone/Tablet 需 API 23+）。
    // 走策略项而不是手动 PresentPicker：后者在 Start 之前调会返回
    // OPERATE_NOT_PERMIT(2)，在 STARTED 之后调又和系统弹出的时机冲突。
    int32_t pickerRet = OH_AVScreenCapture_StrategyForPickerPopUp(strategy, pickWindow_);

    int32_t setRet = OH_AVScreenCapture_SetCaptureStrategy(capture_, strategy);
    OH_AVScreenCapture_ReleaseCaptureStrategy(strategy);

    OH_LOG_INFO(LOG_APP,
                "captureStrategy follow=%{public}d(ret=%{public}d) stretch=%{public}d(ret=%{public}d) "
                "pause=%{public}d(ret=%{public}d) picker=%{public}d(ret=%{public}d) set=%{public}d",
                followRotation_, followRet, stretchToFill_, fillRet, true, pauseRet,
                pickWindow_, pickerRet, setRet);
    return setRet;
}

void ScreenCaptureToFile::ReleaseAsync(int32_t reason)
{
    // 状态回调运行在系统线程上，此处同步调用 Release 可能阻塞或引发异常，因此另起线程
    std::thread([this, reason]() {
        StopCallback callback;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            if (capture_ != nullptr) {
                OH_AVScreenCapture_StopScreenRecording(capture_);
                OH_AVScreenCapture_Release(capture_);
                capture_ = nullptr;
            }
            running_ = false;
            callback = stopCallback_;
        }
        OH_LOG_INFO(LOG_APP, "录屏资源已异步释放, reason=%{public}d", reason);
        // 在锁外触发通知，避免回调里再访问本对象时死锁
        if (callback) {
            callback(reason);
        }
    }).detach();
}

} // namespace screencapture
