#pragma once
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>

struct ANativeWindow;

namespace rp {

enum class Filter : int { Nearest = 0, Bilinear = 1, SharpBilinear = 2 };

struct VideoSettings {
    Filter filter = Filter::SharpBilinear;
    bool integerScale = false;
    bool frameBlend = false;     // LCD ghosting; some games rely on it for transparency
    bool colorCorrect = false;   // approximate the darker, less saturated original LCD
};

struct Rect {
    int x = 0, y = 0, w = 0, h = 0;  // window pixels, origin top-left
};

// OpenGL ES 3 renderer. Every method except setSettings/setViewport must be
// called on the emulator thread (it owns the GL context).
class Renderer {
public:
    Renderer();
    ~Renderer();

    bool attach(ANativeWindow* window);
    void detach();
    bool hasSurface() const;
    void releaseCurrent();             // unbinds the context from the calling thread

    void setSettings(const VideoSettings& s);
    void setViewport(const Rect& r);   // area the game may occupy (empty = whole window)
    void setAspect(float aspect);      // display aspect ratio of the game image

    void upload(const void* data, unsigned width, unsigned height, size_t pitch, bool xrgb8888);
    void draw();   // draws the latest frame and presents it

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    mutable std::mutex settingsMutex_;
    VideoSettings settings_;
    Rect viewport_;
    float aspect_ = 1.5f;
};

}  // namespace rp
