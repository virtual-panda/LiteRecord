/*
 * napi 桥接层：把 ScreenCaptureToFile 暴露给 ArkTS。
 *
 * ArkTS 侧使用方式：
 *   import screenCapture from 'libentry.so';
 *   screenCapture.setStopCallback((reason) => { ... });   // 可选，感知外部停止
 *   screenCapture.startScreenCaptureToFile({ fd, width, height, frameRate });
 *   screenCapture.setMicrophoneEnabled(false);            // 可选，运行时开关麦克风
 *   screenCapture.stopScreenCapture();
 */
#include <cstddef>
#include <cstdint>

#include "napi/native_api.h"
#include "hilog/log.h"

#include "ScreenCaptureToFile.h"

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "ScreenCaptureNative"

#ifndef EXTERN_C_START
#define EXTERN_C_START extern "C" {
#endif
#ifndef EXTERN_C_END
#define EXTERN_C_END }
#endif

namespace {

/**
 * 跨线程回调句柄。native 工作线程不能直接调用 JS 函数，
 * 必须经 threadsafe function 调度回 ArkTS 线程。
 */
napi_threadsafe_function g_stopTsfn = nullptr;

int32_t ReadInt32Property(napi_env env, napi_value object, const char *name, int32_t defaultValue)
{
    bool hasProperty = false;
    if (napi_has_named_property(env, object, name, &hasProperty) != napi_ok || !hasProperty) {
        return defaultValue;
    }
    napi_value value = nullptr;
    if (napi_get_named_property(env, object, name, &value) != napi_ok) {
        return defaultValue;
    }
    napi_valuetype type = napi_undefined;
    napi_typeof(env, value, &type);
    if (type != napi_number) {
        return defaultValue;
    }
    int32_t result = defaultValue;
    if (napi_get_value_int32(env, value, &result) != napi_ok) {
        return defaultValue;
    }
    return result;
}

bool ReadBoolProperty(napi_env env, napi_value object, const char *name, bool defaultValue)
{
    bool hasProperty = false;
    if (napi_has_named_property(env, object, name, &hasProperty) != napi_ok || !hasProperty) {
        return defaultValue;
    }
    napi_value value = nullptr;
    if (napi_get_named_property(env, object, name, &value) != napi_ok) {
        return defaultValue;
    }
    napi_valuetype type = napi_undefined;
    napi_typeof(env, value, &type);
    if (type != napi_boolean) {
        return defaultValue;
    }
    bool result = defaultValue;
    if (napi_get_value_bool(env, value, &result) != napi_ok) {
        return defaultValue;
    }
    return result;
}

napi_value GetUndefined(napi_env env)
{
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    return undefined;
}

napi_value StartScreenCaptureToFile(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_value result = nullptr;
    napi_valuetype type = napi_undefined;
    if (argc < 1 || napi_typeof(env, args[0], &type) != napi_ok || type != napi_object) {
        OH_LOG_ERROR(LOG_APP, "参数错误，需要 startScreenCaptureToFile(options)");
        napi_create_int32(env, AV_SCREEN_CAPTURE_ERR_INVALID_VAL, &result);
        return result;
    }

    napi_value object = args[0];
    screencapture::CaptureOptions options;
    options.fd = ReadInt32Property(env, object, "fd", -1);
    options.width = ReadInt32Property(env, object, "width", 0);
    options.height = ReadInt32Property(env, object, "height", 0);
    options.frameRate = ReadInt32Property(env, object, "frameRate", options.frameRate);
    options.videoBitrate = ReadInt32Property(env, object, "videoBitrate", options.videoBitrate);
    options.videoCodec = ReadInt32Property(env, object, "videoCodec", options.videoCodec);
    options.audioSampleRate = ReadInt32Property(env, object, "audioSampleRate", options.audioSampleRate);
    options.audioChannelCount = ReadInt32Property(env, object, "audioChannelCount", options.audioChannelCount);
    options.audioBitrate = ReadInt32Property(env, object, "audioBitrate", options.audioBitrate);
    options.micEnabled = ReadBoolProperty(env, object, "micEnabled", options.micEnabled);
    options.showCursor = ReadBoolProperty(env, object, "showCursor", options.showCursor);
    options.followRotation = ReadBoolProperty(env, object, "followRotation", options.followRotation);
    options.stretchToFill = ReadBoolProperty(env, object, "stretchToFill", options.stretchToFill);
    options.pickWindow = ReadBoolProperty(env, object, "pickWindow", options.pickWindow);

    int32_t ret = screencapture::ScreenCaptureToFile::GetInstance().Start(options);
    napi_create_int32(env, ret, &result);
    return result;
}

napi_value StopScreenCapture(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    int32_t ret = screencapture::ScreenCaptureToFile::GetInstance().Stop();
    napi_create_int32(env, ret, &result);
    return result;
}

napi_value IsScreenCapturing(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    bool running = screencapture::ScreenCaptureToFile::GetInstance().IsRunning();
    napi_get_boolean(env, running, &result);
    return result;
}

napi_value PauseScreenCapture(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    int32_t ret = screencapture::ScreenCaptureToFile::GetInstance().Pause();
    napi_create_int32(env, ret, &result);
    return result;
}

napi_value ResumeScreenCapture(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    int32_t ret = screencapture::ScreenCaptureToFile::GetInstance().Resume();
    napi_create_int32(env, ret, &result);
    return result;
}

napi_value IsScreenCapturePaused(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    bool paused = screencapture::ScreenCaptureToFile::GetInstance().IsPaused();
    napi_get_boolean(env, paused, &result);
    return result;
}

napi_value SetMicrophoneEnabled(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_value result = nullptr;
    napi_valuetype type = napi_undefined;
    if (argc < 1 || napi_typeof(env, args[0], &type) != napi_ok || type != napi_boolean) {
        OH_LOG_ERROR(LOG_APP, "setMicrophoneEnabled 需要传入 boolean");
        napi_create_int32(env, AV_SCREEN_CAPTURE_ERR_INVALID_VAL, &result);
        return result;
    }
    bool enabled = true;
    napi_get_value_bool(env, args[0], &enabled);

    int32_t ret = screencapture::ScreenCaptureToFile::GetInstance().SetMicEnabled(enabled);
    napi_create_int32(env, ret, &result);
    return result;
}

/** threadsafe function 的 JS 侧执行体，运行在 ArkTS 线程 */
void CallJsStopCallback(napi_env env, napi_value jsCallback, void *context, void *data)
{
    (void)context;
    // data 由调用方 new 出来，这里负责释放
    auto *reasonPtr = static_cast<int32_t *>(data);
    int32_t reason = reasonPtr != nullptr ? *reasonPtr : 0;
    delete reasonPtr;

    if (env == nullptr || jsCallback == nullptr) {
        return;
    }
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    napi_value argv[1] = { nullptr };
    napi_create_int32(env, reason, &argv[0]);
    napi_call_function(env, undefined, jsCallback, 1, argv, nullptr);
}

napi_value SetStopCallback(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_valuetype type = napi_undefined;
    if (argc < 1 || napi_typeof(env, args[0], &type) != napi_ok || type != napi_function) {
        OH_LOG_ERROR(LOG_APP, "setStopCallback 需要传入一个函数");
        return GetUndefined(env);
    }

    // 重复注册时释放旧的句柄，以最后一次为准
    if (g_stopTsfn != nullptr) {
        napi_release_threadsafe_function(g_stopTsfn, napi_tsfn_release);
        g_stopTsfn = nullptr;
    }

    napi_value resourceName = nullptr;
    napi_create_string_utf8(env, "ScreenCaptureStopCallback", NAPI_AUTO_LENGTH, &resourceName);
    napi_status status = napi_create_threadsafe_function(
        env, args[0], nullptr, resourceName,
        0, 1, nullptr, nullptr, nullptr,
        CallJsStopCallback, &g_stopTsfn);
    if (status != napi_ok) {
        OH_LOG_ERROR(LOG_APP, "创建 threadsafe function 失败, status=%{public}d", status);
        g_stopTsfn = nullptr;
        return GetUndefined(env);
    }

    screencapture::ScreenCaptureToFile::GetInstance().SetStopCallback([](int32_t reason) {
        if (g_stopTsfn == nullptr) {
            return;
        }
        auto *payload = new int32_t(reason);
        napi_status callStatus = napi_call_threadsafe_function(g_stopTsfn, payload, napi_tsfn_nonblocking);
        if (callStatus != napi_ok) {
            // 未成功入队时需自行释放，否则泄漏
            delete payload;
            OH_LOG_WARN(LOG_APP, "napi_call_threadsafe_function 失败, status=%{public}d", callStatus);
        }
    });

    return GetUndefined(env);
}

} // namespace

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        { "startScreenCaptureToFile", nullptr, StartScreenCaptureToFile,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "stopScreenCapture", nullptr, StopScreenCapture,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "isScreenCapturing", nullptr, IsScreenCapturing,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "pauseScreenCapture", nullptr, PauseScreenCapture,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "resumeScreenCapture", nullptr, ResumeScreenCapture,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "isScreenCapturePaused", nullptr, IsScreenCapturePaused,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "setMicrophoneEnabled", nullptr, SetMicrophoneEnabled,
          nullptr, nullptr, nullptr, napi_default, nullptr },
        { "setStopCallback", nullptr, SetStopCallback,
          nullptr, nullptr, nullptr, napi_default, nullptr },
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module screenCaptureModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = nullptr,
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterScreenCaptureModule(void)
{
    napi_module_register(&screenCaptureModule);
}
