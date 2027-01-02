#pragma once
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>

#include "enhanced/field.h"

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

    // Enhanced mode: the overworld in 3D, from a graphics pack in `root` (empty = off).
    // Takes effect with the next frame. `memory` must stay valid until it is replaced.
    void setEnhanced(const std::string& root);
    void reloadModels() { modelsChanged_ = true; }   // the player's own models are different now
    void setEnhancedMemory(const e3d::GbaMemory& memory);
    void setEnhancedViewport(const Rect& r);   // empty = the same area as the 2D picture
    void stepEnhanced();      // after every emulated frame, drawn or not: follows battles
    void releaseEnhanced();   // frees everything; no thread may be drawing
    bool halfRate() const;    // every other picture, evenly, looks better than late ones now and then
    void noteLateFrame();     // lowers the 3D resolution when frames keep coming too late
    enum class Enhanced : int { Off = 0, Flat = 1, Loading = 2, Showing = 3 };
    Enhanced enhancedState() const { return static_cast<Enhanced>(enhancedState_.load()); }

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    mutable std::mutex settingsMutex_;
    VideoSettings settings_;
    Rect viewport_;
    float aspect_ = 1.5f;
    std::string enhancedRoot_;
    Rect enhancedViewport_;
    e3d::GbaMemory memory_;
    std::atomic<int> enhancedState_{0};
    std::atomic<bool> modelsChanged_{false};
};

}  // namespace rp
