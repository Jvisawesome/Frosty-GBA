// JNI entry points for com.jvisawesome.retropocket.NativeBridge
#include <jni.h>

#include <mutex>
#include <vector>
#include <string>

#include "emulator.h"
#ifdef RP_BATTLES
#include "enhanced/battle.h"
#endif
#include "enhanced/data.h"
#include "log.h"

#ifdef __ANDROID__
#include <android/native_window_jni.h>
#endif

using rp::Emulator;

namespace {

JavaVM* gVm = nullptr;
jclass gBridgeClass = nullptr;
jmethodID gOnRumble = nullptr;
ANativeWindow* gWindow = nullptr;
std::mutex gWindowMutex;

std::string toString(JNIEnv* env, jstring s) {
    if (!s) return {};
    const char* c = env->GetStringUTFChars(s, nullptr);
    std::string out(c ? c : "");
    if (c) env->ReleaseStringUTFChars(s, c);
    return out;
}

// Attaches the emulation thread to the JVM once, and detaches it automatically
// when the thread exits (ART aborts if a native thread exits while attached).
struct ThreadEnv {
    JNIEnv* env = nullptr;
    ~ThreadEnv() {
        if (env && gVm) gVm->DetachCurrentThread();
    }
    JNIEnv* get() {
        if (!env && gVm) {
#ifdef __ANDROID__
            gVm->AttachCurrentThread(&env, nullptr);
#else
            gVm->AttachCurrentThread(reinterpret_cast<void**>(&env), nullptr);
#endif
        }
        return env;
    }
};
thread_local ThreadEnv tEnv;

void dispatchRumble(float level) {
    JNIEnv* env = tEnv.get();
    if (!env || !gBridgeClass || !gOnRumble) return;
    env->CallStaticVoidMethod(gBridgeClass, gOnRumble, static_cast<jfloat>(level));
    if (env->ExceptionCheck()) env->ExceptionClear();
}

}  // namespace

extern "C" {

JNIEXPORT jint JNI_OnLoad(JavaVM* vm, void*) {
    gVm = vm;
    JNIEnv* env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) return JNI_ERR;
    jclass cls = env->FindClass("com/jvisawesome/retropocket/NativeBridge");
    if (cls) {
        gBridgeClass = static_cast<jclass>(env->NewGlobalRef(cls));
        gOnRumble = env->GetStaticMethodID(cls, "onRumble", "(F)V");
        env->DeleteLocalRef(cls);
    }
    if (env->ExceptionCheck()) env->ExceptionClear();
    Emulator::instance().onRumble = dispatchRumble;
    return JNI_VERSION_1_6;
}

#define BRIDGE(name) Java_com_jvisawesome_retropocket_NativeBridge_##name

JNIEXPORT jboolean JNICALL BRIDGE(nativeInit)(JNIEnv* env, jclass, jstring systemDir,
                                              jstring saveDir) {
    return Emulator::instance().init(toString(env, systemDir), toString(env, saveDir));
}

JNIEXPORT jboolean JNICALL BRIDGE(nativeLoadGame)(JNIEnv* env, jclass, jstring path) {
    Emulator& e = Emulator::instance();
    if (!e.loadGame(toString(env, path))) return JNI_FALSE;
    e.start();
    return JNI_TRUE;
}

JNIEXPORT void JNICALL BRIDGE(nativeUnloadGame)(JNIEnv*, jclass) {
    Emulator::instance().unloadGame();
}

JNIEXPORT void JNICALL BRIDGE(nativeSetSurface)(JNIEnv* env, jclass, jobject surface) {
    std::lock_guard<std::mutex> lock(gWindowMutex);
    ANativeWindow* next = nullptr;
#ifdef __ANDROID__
    if (surface) next = ANativeWindow_fromSurface(env, surface);
#endif
    Emulator::instance().setSurface(next);  // blocks until the GL thread has switched
#ifdef __ANDROID__
    if (gWindow) ANativeWindow_release(gWindow);
#endif
    gWindow = next;
}

JNIEXPORT void JNICALL BRIDGE(nativeSetViewport)(JNIEnv*, jclass, jint x, jint y, jint w,
                                                 jint h) {
    Emulator::instance().renderer().setViewport({x, y, w, h});
}

JNIEXPORT void JNICALL BRIDGE(nativeSetPaused)(JNIEnv*, jclass, jboolean paused) {
    Emulator::instance().setPaused(paused);
}

JNIEXPORT void JNICALL BRIDGE(nativeSetButtons)(JNIEnv*, jclass, jint mask) {
    Emulator::instance().setButtons(static_cast<uint16_t>(mask));
}

JNIEXPORT void JNICALL BRIDGE(nativeSetFastForward)(JNIEnv*, jclass, jboolean enabled,
                                                    jfloat speed) {
    Emulator::instance().setFastForward(enabled, speed);
}

JNIEXPORT jboolean JNICALL BRIDGE(nativeSaveState)(JNIEnv* env, jclass, jstring path) {
    return Emulator::instance().saveState(toString(env, path));
}

JNIEXPORT jboolean JNICALL BRIDGE(nativeLoadState)(JNIEnv* env, jclass, jstring path) {
    return Emulator::instance().loadState(toString(env, path));
}

JNIEXPORT void JNICALL BRIDGE(nativeReset)(JNIEnv*, jclass) { Emulator::instance().reset(); }

JNIEXPORT void JNICALL BRIDGE(nativeFlushSave)(JNIEnv*, jclass) {
    Emulator::instance().flushSave();
}

JNIEXPORT void JNICALL BRIDGE(nativeSetOption)(JNIEnv* env, jclass, jstring key, jstring value) {
    Emulator::instance().setOption(toString(env, key), toString(env, value));
}

JNIEXPORT jstring JNICALL BRIDGE(nativeGetOption)(JNIEnv* env, jclass, jstring key) {
    return env->NewStringUTF(Emulator::instance().getOption(toString(env, key)).c_str());
}

JNIEXPORT void JNICALL BRIDGE(nativeSetVideo)(JNIEnv*, jclass, jint filter, jboolean integer,
                                              jboolean blend, jboolean color) {
    rp::VideoSettings s;
    s.filter = static_cast<rp::Filter>(filter < 0 || filter > 2 ? 2 : filter);
    s.integerScale = integer;
    s.frameBlend = blend;
    s.colorCorrect = color;
    Emulator::instance().renderer().setSettings(s);
}

JNIEXPORT void JNICALL BRIDGE(nativeSetVolume)(JNIEnv*, jclass, jfloat volume) {
    Emulator::instance().audio().setVolume(volume);
}

// Returns [width, height, pixels (ARGB)...] or null if no frame has been drawn yet.
JNIEXPORT jintArray JNICALL BRIDGE(nativeGetFrame)(JNIEnv* env, jclass) {
    std::vector<uint32_t> px;
    unsigned w = 0, h = 0;
    if (!Emulator::instance().copyLastFrame(px, w, h)) return nullptr;
    jintArray arr = env->NewIntArray(static_cast<jsize>(px.size() + 2));
    if (!arr) return nullptr;
    jint dims[2] = {static_cast<jint>(w), static_cast<jint>(h)};
    env->SetIntArrayRegion(arr, 0, 2, dims);
    env->SetIntArrayRegion(arr, 2, static_cast<jsize>(px.size()), reinterpret_cast<const jint*>(px.data()));
    return arr;
}

// ---- Enhanced mode

JNIEXPORT jboolean JNICALL BRIDGE(nativeCanEnhance)(JNIEnv*, jclass) {
    return Emulator::instance().canEnhance();
}

JNIEXPORT jstring JNICALL BRIDGE(nativeEnhanceProblem)(JNIEnv* env, jclass) {
    return env->NewStringUTF(Emulator::instance().enhanceProblem().c_str());
}

JNIEXPORT void JNICALL BRIDGE(nativeSetEnhanced)(JNIEnv* env, jclass, jstring root) {
    Emulator::instance().renderer().setEnhanced(toString(env, root));
}

JNIEXPORT void JNICALL BRIDGE(nativeSetEnhancedViewport)(JNIEnv*, jclass, jint x, jint y, jint w, jint h) {
    Emulator::instance().renderer().setEnhancedViewport({x, y, w, h});
}

JNIEXPORT jint JNICALL BRIDGE(nativeEnhancedState)(JNIEnv*, jclass) {
    return static_cast<jint>(Emulator::instance().renderer().enhancedState());
}

// The player's own Pokemon models. All four belong to one background thread.
JNIEXPORT jboolean JNICALL BRIDGE(nativeModelsOpen)(JNIEnv* env, jclass, jstring root, jstring own) {
#ifdef RP_BATTLES
    const std::string pack = toString(env, root);
    e3d::setPackFolder(pack);
    const std::vector<uint8_t> rom = Emulator::instance().romCopy();   // it knows everybody's name
    return sd_models_open((pack + "/").c_str(), toString(env, own).c_str(), rom.data(), static_cast<int32_t>(rom.size()), e3d::readPackFile) != 0;
#else
    return false;
#endif
}

JNIEXPORT jstring JNICALL BRIDGE(nativeModelsMatch)(JNIEnv* env, jclass, jstring path) {
    char keys[512] = "";
#ifdef RP_BATTLES
    sd_models_match(toString(env, path).c_str(), keys, sizeof keys);
#endif
    return env->NewStringUTF(keys);
}

// "1" or "2" as in superdream.h, or what went wrong.
JNIEXPORT jstring JNICALL BRIDGE(nativeModelsConvert)(JNIEnv* env, jclass, jbyteArray data, jstring key) {
    char why[512] = "This phone can't convert models.";
#ifdef RP_BATTLES
    std::vector<uint8_t> glb(static_cast<size_t>(env->GetArrayLength(data)));
    env->GetByteArrayRegion(data, 0, static_cast<jsize>(glb.size()), reinterpret_cast<jbyte*>(glb.data()));
    const int done = sd_models_convert(glb.data(), static_cast<int32_t>(glb.size()), toString(env, key).c_str(), why, sizeof why);
    if (done) return env->NewStringUTF(done == 2 ? "2" : "1");
#endif
    return env->NewStringUTF(why);
}

JNIEXPORT jint JNICALL BRIDGE(nativeModelsClose)(JNIEnv* env, jclass, jstring own) {
#ifdef RP_BATTLES
    const int count = sd_models_close(toString(env, own).c_str());
    Emulator::instance().renderer().reloadModels();
    return count;
#else
    return 0;
#endif
}

// Unpacking a graphics pack: begin, add every downloaded part in order, finish.
// Each step returns null, or what went wrong.
JNIEXPORT jlong JNICALL BRIDGE(nativePackBegin)(JNIEnv* env, jclass, jstring root, jstring generation) {
    return reinterpret_cast<jlong>(new e3d::PackInstaller(toString(env, root), toString(env, generation)));
}

JNIEXPORT jstring JNICALL BRIDGE(nativePackAdd)(JNIEnv* env, jclass, jlong handle, jstring file, jlong size) {
    auto* p = reinterpret_cast<e3d::PackInstaller*>(handle);
    return p->addPart(toString(env, file), size) ? nullptr : env->NewStringUTF(p->error().c_str());
}

// Also frees the installer, finished or not.
JNIEXPORT jstring JNICALL BRIDGE(nativePackEnd)(JNIEnv* env, jclass, jlong handle, jboolean complete) {
    auto* p = reinterpret_cast<e3d::PackInstaller*>(handle);
    const std::string why = complete && !p->finish() ? p->error() : std::string();
    delete p;
    return why.empty() ? nullptr : env->NewStringUTF(why.c_str());
}

JNIEXPORT jfloat JNICALL BRIDGE(nativeGetFps)(JNIEnv*, jclass) {
    return Emulator::instance().fps();
}

}  // extern "C"
