cmake_minimum_required(VERSION 3.5.0)
project(ScreenRecorder)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

include_directories(${NATIVERENDER_ROOT_PATH})

# 产物为 libentry.so，与 napi_init.cpp 中 nm_modname 以及 types/libentry.so 保持一致。
# 若后续需要「录屏转码流」模式，需追加 libnative_buffer.so / libnative_media_core.so。
add_library(entry SHARED
    napi_init.cpp
    ScreenCaptureToFile.cpp)

target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
    libnative_avscreen_capture.so)
