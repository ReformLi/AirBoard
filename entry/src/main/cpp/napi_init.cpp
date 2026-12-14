#include "napi/native_api.h"
#include <hilog/log.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avscreen_capture.h>
#include <multimedia/player_framework/native_avscreen_capture_base.h>
#include <multimedia/player_framework/native_avscreen_capture_errors.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <vector>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0xA1B0
#define LOG_TAG "AirBoardCapture"

namespace {
OH_AVScreenCapture *g_capture = nullptr;
bool g_running = false;
int32_t g_width = 0;
int32_t g_height = 0;
int32_t g_lastError = 0;
std::mutex g_frameMutex;
std::vector<uint8_t> g_frame;
std::mutex g_stateMutex;

void OnScreenCaptureError(OH_AVScreenCapture *capture, int32_t errorCode, void *userData)
{
    (void)capture;
    (void)userData;
    std::lock_guard<std::mutex> lock(g_stateMutex);
    g_lastError = errorCode;
    g_running = false;
    OH_LOG_ERROR(LOG_APP, "screen capture error: %{public}d", errorCode);
}

void OnBufferAvailable(OH_AVScreenCapture *capture, OH_AVBuffer *buffer,
                       OH_AVScreenCaptureBufferType bufferType, int64_t timestamp, void *userData)
{
    (void)capture;
    (void)userData;
    (void)timestamp;
    if (buffer == nullptr) {
        return;
    }
    if (bufferType == OH_SCREEN_CAPTURE_BUFFERTYPE_VIDEO) {
        OH_AVCodecBufferAttr attr;
        int32_t attrRet = OH_AVBuffer_GetBufferAttr(buffer, &attr);
        OH_LOG_INFO(LOG_APP, "video buffer received, attrRet=%{public}d size=%{public}d",
                    attrRet, attr.size);
        if (attrRet == 0 && attr.size > 0) {
            uint8_t *src = OH_AVBuffer_GetAddr(buffer);
            const int32_t width = g_width;
            const int32_t height = g_height;
            if (src != nullptr && width > 0 && height > 0) {
                const size_t dstRowBytes = static_cast<size_t>(width) * 4;
                const size_t totalBytes = dstRowBytes * static_cast<size_t>(height);
                const size_t srcRowBytes = std::max(dstRowBytes, static_cast<size_t>(attr.size) / static_cast<size_t>(height));
                std::lock_guard<std::mutex> lock(g_frameMutex);
                g_frame.resize(totalBytes);
                for (int32_t row = 0; row < height; row++) {
                    const size_t copyBytes = std::min(dstRowBytes, srcRowBytes);
                    std::memcpy(g_frame.data() + static_cast<size_t>(row) * dstRowBytes,
                                src + static_cast<size_t>(row) * srcRowBytes, copyBytes);
                }
            }
        }
    } else {
        OH_LOG_INFO(LOG_APP, "non video buffer type=%{public}d", static_cast<int32_t>(bufferType));
    }
    OH_AVBuffer_Destroy(buffer);
}

void ReleaseCapture()
{
    OH_AVScreenCapture *capture = g_capture;
    g_capture = nullptr;
    bool wasRunning = g_running;
    g_running = false;
    if (capture != nullptr) {
        if (wasRunning) {
            OH_AVScreenCapture_StopScreenCapture(capture);
        }
        OH_AVScreenCapture_Release(capture);
    }
    std::lock_guard<std::mutex> lock(g_frameMutex);
    g_frame.clear();
}

bool StartCapture(int32_t width, int32_t height)
{
    ReleaseCapture();
    {
        std::lock_guard<std::mutex> lock(g_stateMutex);
        g_width = width;
        g_height = height;
        g_lastError = 0;
    }
    OH_AVScreenCapture *capture = OH_AVScreenCapture_Create();
    if (capture == nullptr) {
        OH_LOG_ERROR(LOG_APP, "failed to create screen capture instance");
        return false;
    }
    OH_AVScreenCapture_SetErrorCallback(capture, OnScreenCaptureError, nullptr);
    OH_AVScreenCapture_SetDataCallback(capture, OnBufferAvailable, nullptr);
    OH_AVScreenCapture_SetCanvasRotation(capture, false);

    OH_AudioCaptureInfo micCapInfo;
    micCapInfo.audioSampleRate = 0;
    micCapInfo.audioChannels = 0;
    micCapInfo.audioSource = OH_SOURCE_DEFAULT;

    OH_AudioCaptureInfo innerCapInfo;
    innerCapInfo.audioSampleRate = 0;
    innerCapInfo.audioChannels = 0;
    innerCapInfo.audioSource = OH_ALL_PLAYBACK;

    OH_AudioEncInfo audioEncInfo;
    audioEncInfo.audioBitrate = 96000;
    audioEncInfo.audioCodecformat = OH_AAC_LC;

    OH_AudioInfo audioInfo;
    audioInfo.micCapInfo = micCapInfo;
    audioInfo.innerCapInfo = innerCapInfo;
    audioInfo.audioEncInfo = audioEncInfo;

    OH_VideoCaptureInfo videoCapInfo;
    videoCapInfo.videoFrameWidth = width;
    videoCapInfo.videoFrameHeight = height;
    videoCapInfo.videoSource = OH_VIDEO_SOURCE_SURFACE_RGBA;

    OH_VideoEncInfo videoEncInfo;
    videoEncInfo.videoCodec = OH_H264;
    videoEncInfo.videoBitrate = 10000000;
    videoEncInfo.videoFrameRate = 30;

    OH_VideoInfo videoInfo;
    videoInfo.videoCapInfo = videoCapInfo;
    videoInfo.videoEncInfo = videoEncInfo;

    OH_AVScreenCaptureConfig config{};
    config.captureMode = OH_CAPTURE_HOME_SCREEN;
    config.dataType = OH_ORIGINAL_STREAM;
    config.audioInfo = audioInfo;
    config.videoInfo = videoInfo;

    int32_t ret = OH_AVScreenCapture_Init(capture, config);
    if (ret != AV_SCREEN_CAPTURE_ERR_OK) {
        OH_LOG_ERROR(LOG_APP, "screen capture init failed: %{public}d", ret);
        std::lock_guard<std::mutex> lock(g_stateMutex);
        g_lastError = ret;
        OH_AVScreenCapture_Release(capture);
        return false;
    }
    ret = OH_AVScreenCapture_StartScreenCapture(capture);
    if (ret != AV_SCREEN_CAPTURE_ERR_OK) {
        OH_LOG_ERROR(LOG_APP, "screen capture start failed: %{public}d", ret);
        std::lock_guard<std::mutex> lock(g_stateMutex);
        g_lastError = ret;
        OH_AVScreenCapture_Release(capture);
        return false;
    }
    g_capture = capture;
    g_running = true;
    OH_LOG_INFO(LOG_APP, "screen capture started at %{public}dx%{public}d", width, height);
    return true;
}

napi_value StartCaptureCallback(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t width = 0;
    int32_t height = 0;
    if (argc < 2) {
        napi_value result = nullptr;
        napi_get_boolean(env, false, &result);
        return result;
    }
    napi_get_value_int32(env, args[0], &width);
    napi_get_value_int32(env, args[1], &height);
    napi_value result = nullptr;
    napi_get_boolean(env, StartCapture(width, height), &result);
    return result;
}

napi_value StopCaptureCallback(napi_env env, napi_callback_info info)
{
    (void)env;
    (void)info;
    ReleaseCapture();
    OH_LOG_INFO(LOG_APP, "screen capture stopped");
    return nullptr;
}

napi_value ReadFrameCallback(napi_env env, napi_callback_info info)
{
    (void)info;
    std::lock_guard<std::mutex> lock(g_frameMutex);
    if (g_frame.empty()) {
        napi_value nullValue = nullptr;
        napi_get_null(env, &nullValue);
        return nullValue;
    }
    void *data = nullptr;
    napi_value arrayBuffer = nullptr;
    if (napi_create_arraybuffer(env, g_frame.size(), &data, &arrayBuffer) != napi_ok || data == nullptr) {
        napi_value nullValue = nullptr;
        napi_get_null(env, &nullValue);
        return nullValue;
    }
    std::memcpy(data, g_frame.data(), g_frame.size());
    return arrayBuffer;
}

napi_value IsRunningCallback(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    napi_get_boolean(env, g_running, &result);
    return result;
}

napi_value GetLastErrorCallback(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    std::lock_guard<std::mutex> lock(g_stateMutex);
    napi_create_int32(env, g_lastError, &result);
    return result;
}

napi_value GetFrameWidthCallback(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    napi_create_int32(env, g_width, &result);
    return result;
}

napi_value GetFrameHeightCallback(napi_env env, napi_callback_info info)
{
    (void)info;
    napi_value result = nullptr;
    napi_create_int32(env, g_height, &result);
    return result;
}

napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        {"startCapture", nullptr, StartCaptureCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopCapture", nullptr, StopCaptureCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"readFrame", nullptr, ReadFrameCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"isRunning", nullptr, IsRunningCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getLastError", nullptr, GetLastErrorCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getFrameWidth", nullptr, GetFrameWidthCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getFrameHeight", nullptr, GetFrameHeightCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
} // namespace

static napi_module airBoardCaptureModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "airboard_capture",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterAirBoardCaptureModule(void)
{
    napi_module_register(&airBoardCaptureModule);
}
