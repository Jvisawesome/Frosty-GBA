#pragma once
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "audio_output.h"
#include "renderer.h"

struct ANativeWindow;

namespace rp {

// Button bits use the libretro joypad IDs, so the Kotlin side sends
// (1 << RETRO_DEVICE_ID_JOYPAD_x) directly.
enum Button : uint16_t {
    BTN_B = 1 << 0,
    BTN_SELECT = 1 << 2,
    BTN_START = 1 << 3,
    BTN_UP = 1 << 4,
    BTN_DOWN = 1 << 5,
    BTN_LEFT = 1 << 6,
    BTN_RIGHT = 1 << 7,
    BTN_A = 1 << 8,
    BTN_L = 1 << 10,
    BTN_R = 1 << 11,
};

class Emulator {
public:
    static Emulator& instance();

    bool init(const std::string& systemDir, const std::string& saveDir);
    bool loadGame(const std::string& romPath);
    void unloadGame();
    bool isLoaded() const { return loaded_; }
    // The game whose overworld can be shown in 3D: English Emerald.
    // Why an Emerald game can't be shown in 3D; empty for other games.
    const std::string& enhanceProblem() const { return enhanceProblem_; }
    std::vector<uint8_t> romCopy();   // of the loaded game
    bool canEnhance() const { return loaded_ && emerald_ && memory_.complete(); }

    void start();   // starts the emulation thread
    void stop();    // stops it (game stays loaded)

    void setPaused(bool paused);
    void setButtons(uint16_t mask) { buttons_.store(mask, std::memory_order_relaxed); }
    void setFastForward(bool enabled, float speed);  // speed <= 0 means unlimited

    bool saveState(const std::string& path);
    bool loadState(const std::string& path);
    void reset();
    void flushSave();

    void setOption(const std::string& key, const std::string& value);
    std::string getOption(const std::string& key);

    void setSurface(ANativeWindow* window);  // nullptr when the surface is destroyed
    Renderer& renderer() { return renderer_; }
    AudioOutput& audio() { return audio_; }

    float fps() const { return fps_.load(); }
    // Copies the most recent frame as 0xAARRGGBB pixels. Returns false if none yet.
    bool copyLastFrame(std::vector<uint32_t>& out, unsigned& width, unsigned& height);
    std::function<void(float)> onRumble;

    // libretro callbacks (static trampolines forward here)
    bool environment(unsigned cmd, void* data);
    void videoRefresh(const void* data, unsigned width, unsigned height, size_t pitch);
    size_t audioBatch(const int16_t* data, size_t frames);
    int16_t inputState(unsigned port, unsigned device, unsigned index, unsigned id);
    bool setRumble(unsigned port, unsigned effect, uint16_t strength);

private:
    Emulator() = default;
    void threadMain();
    // Runs `fn` on the emulation thread (or inline if it isn't running) and waits.
    void runSync(const std::function<void()>& fn);
    void drainCommands();
    void loadSram();
    void writeSram(bool force);
    void updateAvInfo();

    static bool writeFileAtomic(const std::string& path, const void* data, size_t size);
    static bool readFile(const std::string& path, std::vector<uint8_t>& out);

    // core state
    bool inited_ = false;
    std::atomic<bool> loaded_{false};
    std::string systemDir_, saveDir_, sramPath_;
    std::vector<uint8_t> romData_;

    e3d::GbaMemory memory_;   // the core's own memory, read by the 3D view
    bool emerald_ = false;
    std::string enhanceProblem_;
    std::string romPath_;
    std::vector<uint8_t> sramShadow_;
    double coreFps_ = 59.7275;
    double coreSampleRate_ = 32768.0;
    bool pixelFormat8888_ = false;

    // options
    std::mutex optionsMutex_;
    std::map<std::string, std::string> optionDefaults_;
    std::map<std::string, std::string> optionOverrides_;
    std::string optionScratch_;
    std::atomic<bool> optionsDirty_{false};

    // thread + commands
    std::thread thread_;
    std::atomic<bool> running_{false};
    std::atomic<bool> paused_{false};
    std::mutex cmdMutex_;
    std::condition_variable cmdCv_;
    std::deque<std::function<void()>> commands_;
    std::mutex coreMutex_;  // serializes core access when the thread is not running

    // runtime
    std::atomic<uint16_t> buttons_{0};
    std::atomic<bool> fastForward_{false};
    std::atomic<float> ffSpeed_{3.0f};
    std::atomic<float> fps_{0.0f};
    float lastRumble_ = 0.0f;

    // last frame, kept for screenshots (save-state thumbnails, library covers)
    std::mutex frameMutex_;
    std::vector<uint8_t> lastFrame_;
    unsigned frameW_ = 0, frameH_ = 0;
    unsigned lastAspectW_ = 0, lastAspectH_ = 0;
    bool frame8888_ = false;

    Renderer renderer_;
    AudioOutput audio_;
};

}  // namespace rp
