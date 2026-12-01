#pragma once

#ifdef __ANDROID__
#include <android/log.h>
#define RP_TAG "RetroPocket"
#define LOGD(...) __android_log_print(ANDROID_LOG_DEBUG, RP_TAG, __VA_ARGS__)
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, RP_TAG, __VA_ARGS__)
#define LOGW(...) __android_log_print(ANDROID_LOG_WARN, RP_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, RP_TAG, __VA_ARGS__)
#else
#include <cstdio>
#define LOGD(...) (std::fprintf(stderr, "D: " __VA_ARGS__), std::fputc('\n', stderr))
#define LOGI(...) (std::fprintf(stderr, "I: " __VA_ARGS__), std::fputc('\n', stderr))
#define LOGW(...) (std::fprintf(stderr, "W: " __VA_ARGS__), std::fputc('\n', stderr))
#define LOGE(...) (std::fprintf(stderr, "E: " __VA_ARGS__), std::fputc('\n', stderr))
#endif
