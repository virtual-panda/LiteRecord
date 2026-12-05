/*
 * 屏幕录制（C/C++）核心实现。
 *
 * 采用 AVScreenCapture 的录屏写文件模式（OH_CAPTURE_FILE）。
 * 相较 ArkTS 侧 AVScreenCaptureRecorder，额外具备：
 *   - OH_AVScreenCapture_SetMaxVideoFrameRate()  设置最大帧率（须在启动之后调用）
 *   - OH_AVScreenCapture_ShowCursor()            控制是否录制光标
 *   - OH_AVScreenCapture_SetCanvasRotation()     锁定方向时让画面保持正向（须在启动之前调用）
 *   - OH_AVScreenCapture_StrategyForCanvasFollowRotation()
 *                                                跟随屏幕旋转时互换虚拟屏宽高
 *   - OH_AVScreenCapture_StrategyForFillMode()   画面塞进画布时拉伸还是保持比例
 *
 * 注意 OH_AVScreenCapture_ResizeCanvas() 只支持取码流，本类走的是存文件模式，用不了。
 *
 * 文件 fd 由 ArkTS 侧创建并传入，本类只负责写入，不负责关闭。
 */
#ifndef SCREEN_RECORDER_SCREEN_CAPTURE_TO_FILE_H
#define SCREEN_RECORDER_SCREEN_CAPTURE_TO_FILE_H

#include <cstdint>
#include <functional>
#include <mutex>

#include <multimedia/player_framework/native_avscreen_capture.h>
#include <multimedia/player_framework/native_avscreen_capture_base.h>
#include <multimedia/player_framework/native_avscreen_capture_errors.h>

namespace screencapture {

/** 视频编码格式，数值与 ArkTS 侧 VideoCodec 枚举保持一致 */
enum VideoCodec : int32_t {
    VIDEO_CODEC_H264 = 0,
    VIDEO_CODEC_H265 = 1
};

/** 录屏被外部结束的原因，数值与 ArkTS 侧 RecorderStopReason 枚举保持一致 */
enum StopReason : int32_t {
    STOP_REASON_UNKNOWN = 0,
    STOP_REASON_CANCELED = 1,
    STOP_REASON_STOPPED_BY_USER = 2,
    STOP_REASON_USER_SWITCHED = 3
};

/** 录屏参数，未显式指定的项使用结构体默认值 */
struct CaptureOptions {
    /** 已创建且可写的 MP4 文件 fd，由 ArkTS 侧传入 */
    int32_t fd = -1;
    int32_t width = 0;
    int32_t height = 0;
    /** 最大帧率，上限由系统能力决定（当前最高 60） */
    int32_t frameRate = 30;
    int32_t videoBitrate = 10000000;
    /** 见 VideoCodec */
    int32_t videoCodec = VIDEO_CODEC_H264;
    int32_t audioSampleRate = 48000;
    int32_t audioChannelCount = 2;
    int32_t audioBitrate = 96000;
    /** 是否同时录制麦克风（内录始终开启） */
    bool micEnabled = false;
    /** 是否录制鼠标光标 */
    bool showCursor = true;
    /**
     * 画布（虚拟屏）的宽高是否随屏幕旋转互换。
     *
     * true：跟随屏幕旋转，转屏后虚拟屏宽高自动互换，输出及时跟随；
     * false：画布锁定为启动时下发的 width × height，转屏不改变输出尺寸。
     *
     * 对应 OH_AVScreenCapture_StrategyForCanvasFollowRotation()（API 20+）。
     */
    bool followRotation = false;
    /**
     * 画面塞进画布时的填充模式。
     *
     * true：拉伸铺满（画面比例与画布不一致时会被拉伸变形）；
     * false：保持比例，多余处留黑边（系统默认）。
     *
     * 对应 OH_AVScreenCapture_StrategyForFillMode()（API 20+）。
     */
    bool stretchToFill = true;
    /**
     * 录制前是否让系统弹出「选择窗口」而非直接录整屏。
     *
     * 开启后调用 OH_AVScreenCapture_SetPickerMode(WINDOW_ONLY)，
     * 下一次 StartScreenRecording 触发的系统选择器只列窗口。
     * 这样用户只录某个应用，不必把整个桌面录进去（隐私与体积都更好）。
     *
     * 对应 OH_AVScreenCapture_SetPickerMode()（API 22+）。
     */
    bool pickWindow = false;
};

/**
 * 录屏被外部（录屏胶囊、系统）结束时的通知，入参为 StopReason。
 * 注意：主动调用 Stop() 不会触发该回调。
 */
using StopCallback = std::function<void(int32_t reason)>;

/**
 * 录屏单例。同一时刻仅允许一个录制会话。
 */
class ScreenCaptureToFile {
public:
    static ScreenCaptureToFile &GetInstance();

    /**
     * 开始录制。
     * @return OH_AVSCREEN_CAPTURE_ErrCode，AV_SCREEN_CAPTURE_ERR_OK(0) 表示成功
     */
    int32_t Start(const CaptureOptions &options);

    /** 停止录制并释放实例，可重复调用 */
    int32_t Stop();

    bool IsRunning();

    /** 当前是否处于暂停（由系统胶囊或应用侧暂停触发） */
    bool IsPaused();

    /**
     * 暂停 / 恢复录制。
     *
     * 注意：**系统录屏胶囊里的暂停按钮不经过这里**——那是系统直接控制底层捕获，
     * 本类只会收到 OH_SCREEN_CAPTURE_STATE_PAUSED_BY_USER 状态回调。
     * 这两个方法留给应用侧主动控制，当前 UI 未使用。
     *
     * @return OH_AVSCREEN_CAPTURE_ErrCode，0 表示成功
     */
    int32_t Pause();
    int32_t Resume();

    /** 录制过程中动态开关麦克风，@return 0 表示成功 */
    int32_t SetMicEnabled(bool enabled);

    /**
     * 注册「被外部停止」的回调。
     * 回调在 native 工作线程上触发，调用方需自行保证线程安全
     * （例如通过 napi threadsafe function 切回 ArkTS 线程）。
     */
    void SetStopCallback(StopCallback callback);

private:
    ScreenCaptureToFile() = default;
    ~ScreenCaptureToFile() = default;
    ScreenCaptureToFile(const ScreenCaptureToFile &) = delete;
    ScreenCaptureToFile &operator=(const ScreenCaptureToFile &) = delete;

    /** 状态回调：必须在启动之后的回调里配置运行时参数 */
    static void OnStateChange(OH_AVScreenCapture *capture,
                              OH_AVScreenCaptureStateCode stateCode,
                              void *userData);
    static void OnError(OH_AVScreenCapture *capture, int32_t errorCode, void *userData);

    /** int32_t(VideoCodec) -> OH_VideoCodecFormat */
    static OH_VideoCodecFormat ToCodecFormat(int32_t codec);

    /** 仅在 OH_SCREEN_CAPTURE_STATE_STARTED 之后调用才生效 */
    void ApplyRuntimeOptions(OH_AVScreenCapture *capture);


    /**
     * 下发录屏策略（跟随旋转 / 填充模式）。
     * 官方要求 SetCaptureStrategy 在录屏启动之前调用，因此必须在 Init 之前执行。
     */
    int32_t ApplyCaptureStrategy();

    /** 外部（胶囊/系统）停止后的异步释放，不能在回调线程内直接 Release */
    void ReleaseAsync(int32_t reason);

    std::mutex mutex_;
    OH_AVScreenCapture *capture_ = nullptr;
    StopCallback stopCallback_;
    int32_t frameRate_ = 30;
    bool showCursor_ = true;
    bool followRotation_ = false;
    bool stretchToFill_ = true;
    bool running_ = false;
    /** 本次录制是否要在启动后弹出窗口选择器 */
    bool pickWindow_ = false;
    /** 是否处于暂停。由状态回调维护，Pause()/Resume() 也会同步更新 */
    bool paused_ = false;
};

} // namespace screencapture

#endif // SCREEN_RECORDER_SCREEN_CAPTURE_TO_FILE_H
