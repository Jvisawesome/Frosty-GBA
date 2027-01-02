#include "emulator.h"

#include <chrono>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <future>

#include "libretro.h"
#include "log.h"

#ifdef __ANDROID__
#include <android/log.h>
#endif

namespace rp {

using Clock = std::chrono::steady_clock;

// ------------------------------------------------------------ trampolines

static bool envTrampoline(unsigned cmd, void* data) {
    return Emulator::instance().environment(cmd, data);
}
static void videoTrampoline(const void* data, unsigned w, unsigned h, size_t pitch) {
    Emulator::instance().videoRefresh(data, w, h, pitch);
}
static void audioSampleTrampoline(int16_t l, int16_t r) {
    int16_t f[2] = {l, r};
    Emulator::instance().audioBatch(f, 1);
}
static size_t audioBatchTrampoline(const int16_t* data, size_t frames) {
    return Emulator::instance().audioBatch(data, frames);
}
static void inputPollTrampoline() {}
static int16_t inputStateTrampoline(unsigned port, unsigned device, unsigned index, unsigned id) {
    return Emulator::instance().inputState(port, device, index, id);
}
static bool rumbleTrampoline(unsigned port, enum retro_rumble_effect effect, uint16_t strength) {
    return Emulator::instance().setRumble(port, effect, strength);
}

static void coreLog(enum retro_log_level level, const char* fmt, ...) {
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    size_t n = strlen(buf);
    while (n && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) buf[--n] = 0;
    switch (level) {
        case RETRO_LOG_ERROR: LOGE("[core] %s", buf); break;
        case RETRO_LOG_WARN: LOGW("[core] %s", buf); break;
        case RETRO_LOG_INFO: LOGI("[core] %s", buf); break;
        default: LOGD("[core] %s", buf); break;
    }
}

// ---------------------------------------------------------------- helpers

static uint32_t crc32(const std::vector<uint8_t>& data) {
    uint32_t table[256];
    for (uint32_t i = 0; i < 256; ++i) {
        uint32_t c = i;
        for (int k = 0; k < 8; ++k) c = (c >> 1) ^ ((c & 1) ? 0xEDB88320u : 0);
        table[i] = c;
    }
    uint32_t crc = ~0u;
    for (uint8_t b : data) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
    return ~crc;
}

Emulator& Emulator::instance() {
    static Emulator e;
    return e;
}

bool Emulator::readFile(const std::string& path, std::vector<uint8_t>& out) {
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) return false;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (size < 0) {
        fclose(f);
        return false;
    }
    out.resize(static_cast<size_t>(size));
    size_t got = size ? fread(out.data(), 1, out.size(), f) : 0;
    fclose(f);
    return got == out.size();
}

bool Emulator::writeFileAtomic(const std::string& path, const void* data, size_t size) {
    // Write to a temp file and rename, so a crash mid-write never corrupts a save.
    std::string tmp = path + ".tmp";
    FILE* f = fopen(tmp.c_str(), "wb");
    if (!f) return false;
    bool ok = fwrite(data, 1, size, f) == size;
    ok = (fflush(f) == 0) && ok;
    fclose(f);
    if (!ok || rename(tmp.c_str(), path.c_str()) != 0) {
        remove(tmp.c_str());
        return false;
    }
    return true;
}

static std::string stripExtension(const std::string& path) {
    size_t slash = path.find_last_of('/');
    size_t dot = path.find_last_of('.');
    std::string name = path.substr(slash == std::string::npos ? 0 : slash + 1);
    if (dot != std::string::npos && (slash == std::string::npos || dot > slash)) {
        name = path.substr(slash == std::string::npos ? 0 : slash + 1,
                           dot - (slash == std::string::npos ? 0 : slash + 1));
    }
    return name;
}

// -------------------------------------------------------------- lifecycle

bool Emulator::init(const std::string& systemDir, const std::string& saveDir) {
    systemDir_ = systemDir;
    saveDir_ = saveDir;
    if (inited_) return true;
    if (retro_api_version() != RETRO_API_VERSION) {
        LOGE("libretro API mismatch");
        return false;
    }
    retro_set_environment(envTrampoline);
    retro_set_video_refresh(videoTrampoline);
    retro_set_audio_sample(audioSampleTrampoline);
    retro_set_audio_sample_batch(audioBatchTrampoline);
    retro_set_input_poll(inputPollTrampoline);
    retro_set_input_state(inputStateTrampoline);
    retro_init();

    retro_system_info info{};
    retro_get_system_info(&info);
    LOGI("Core: %s %s", info.library_name, info.library_version);
    inited_ = true;
    return true;
}

bool Emulator::loadGame(const std::string& romPath) {
    if (!inited_) return false;
    unloadGame();

    std::lock_guard<std::mutex> lock(coreMutex_);
    if (!readFile(romPath, romData_) || romData_.empty()) {
        LOGE("Could not read ROM %s", romPath.c_str());
        return false;
    }
    romPath_ = romPath;
    retro_game_info game{};
    game.path = romPath_.c_str();
    game.data = romData_.data();
    game.size = romData_.size();
    pixelFormat8888_ = false;
    memory_ = {};
    const uint32_t crc = crc32(romData_);
    emerald_ = e3d::supportsRom(romData_, crc, enhanceProblem_);
    LOGI("ROM: %zu bytes, CRC32 %08X, 3D %s %s", romData_.size(), crc, emerald_ ? "yes" : "no", enhanceProblem_.c_str());
    if (!retro_load_game(&game)) {
        LOGE("Core rejected ROM %s", romPath.c_str());
        romData_.clear();
        return false;
    }
    sramPath_ = saveDir_ + "/" + stripExtension(romPath) + ".srm";
    loadSram();
    updateAvInfo();
    memory_.save = static_cast<const uint8_t*>(retro_get_memory_data(RETRO_MEMORY_SAVE_RAM));
    memory_.saveSize = static_cast<uint32_t>(retro_get_memory_size(RETRO_MEMORY_SAVE_RAM));
    renderer_.setEnhancedMemory(emerald_ ? memory_ : e3d::GbaMemory());
    if (emerald_ && !memory_.complete()) enhanceProblem_ = "The emulator core did not share the game's memory.";
    loaded_ = true;
    audio_.open(coreSampleRate_);
    paused_ = false;
    return true;
}

std::vector<uint8_t> Emulator::romCopy() {
    std::lock_guard<std::mutex> lock(coreMutex_);
    return romData_;
}

void Emulator::unloadGame() {
    if (!loaded_) return;
    stop();
    std::lock_guard<std::mutex> lock(coreMutex_);
    writeSram(true);
    renderer_.releaseEnhanced();   // it reads the game's memory
    memory_ = {};
    retro_unload_game();
    loaded_ = false;
    romData_.clear();
    romData_.shrink_to_fit();
    sramShadow_.clear();
    audio_.close();
    {
        std::lock_guard<std::mutex> frameLock(frameMutex_);
        lastFrame_.clear();
        frameW_ = frameH_ = 0;
    }
}

void Emulator::updateAvInfo() {
    retro_system_av_info av{};
    retro_get_system_av_info(&av);
    if (av.timing.fps > 1.0) coreFps_ = av.timing.fps;
    if (av.timing.sample_rate > 1.0) coreSampleRate_ = av.timing.sample_rate;
    float aspect = av.geometry.aspect_ratio;
    if (!(aspect > 0.1f && aspect < 10.f) && av.geometry.base_height)
        aspect = static_cast<float>(av.geometry.base_width) / av.geometry.base_height;
    if (aspect > 0.1f && aspect < 10.f) renderer_.setAspect(aspect);
    lastAspectW_ = lastAspectH_ = 0;   // re-derive from the first real frame
    LOGI("AV: %ux%u @ %.4f fps, %.0f Hz", av.geometry.base_width, av.geometry.base_height,
         coreFps_, coreSampleRate_);
}

// ------------------------------------------------------------------- SRAM

void Emulator::loadSram() {
    void* mem = retro_get_memory_data(RETRO_MEMORY_SAVE_RAM);
    size_t size = retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
    if (!mem || !size) return;
    std::vector<uint8_t> file;
    if (readFile(sramPath_, file) && !file.empty()) {
        memcpy(mem, file.data(), std::min(size, file.size()));
        LOGI("Loaded save (%zu bytes)", file.size());
    }
    sramShadow_.assign(static_cast<uint8_t*>(mem), static_cast<uint8_t*>(mem) + size);
}

void Emulator::writeSram(bool force) {
    void* mem = retro_get_memory_data(RETRO_MEMORY_SAVE_RAM);
    size_t size = retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
    if (!mem || !size) return;
    bool changed = sramShadow_.size() != size || memcmp(sramShadow_.data(), mem, size) != 0;
    if (!changed && !force) return;
    if (!changed) {
        // Nothing new; don't create an empty save file for games without saves.
        FILE* f = fopen(sramPath_.c_str(), "rb");
        if (!f) return;
        fclose(f);
    }
    if (writeFileAtomic(sramPath_, mem, size)) {
        sramShadow_.assign(static_cast<uint8_t*>(mem), static_cast<uint8_t*>(mem) + size);
    } else {
        LOGE("Failed to write save %s", sramPath_.c_str());
    }
}

void Emulator::flushSave() {
    if (!loaded_) return;
    runSync([this] { writeSram(false); });
}

// ----------------------------------------------------------------- thread

void Emulator::start() {
    if (!loaded_ || running_) return;
    running_ = true;
    thread_ = std::thread(&Emulator::threadMain, this);
}

void Emulator::stop() {
    if (!running_) return;
    {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        running_ = false;
    }
    cmdCv_.notify_all();
    if (thread_.joinable()) thread_.join();
    drainCommands();  // anything queued after the loop exited
}

void Emulator::setPaused(bool paused) {
    {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        paused_ = paused;
    }
    audio_.pause(paused);
    cmdCv_.notify_all();
    if (paused) flushSave();
}

void Emulator::setFastForward(bool enabled, float speed) {
    ffSpeed_ = speed;
    fastForward_ = enabled;
    audio_.setMuted(enabled);
    if (!enabled) audio_.clear();
}

void Emulator::runSync(const std::function<void()>& fn) {
    if (!running_ || std::this_thread::get_id() == thread_.get_id()) {
        std::lock_guard<std::mutex> lock(coreMutex_);
        fn();
        return;
    }
    auto done = std::make_shared<std::promise<void>>();
    std::future<void> f = done->get_future();
    {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        commands_.push_back([fn, done] {
            fn();
            done->set_value();
        });
    }
    cmdCv_.notify_all();
    f.wait();
}

void Emulator::drainCommands() {
    std::deque<std::function<void()>> pending;
    {
        std::lock_guard<std::mutex> lock(cmdMutex_);
        pending.swap(commands_);
    }
    for (auto& c : pending) c();
}

void Emulator::threadMain() {
    LOGI("Emulation thread started");
    auto next = Clock::now();
    auto lastPresent = Clock::now();
    auto lastSramCheck = Clock::now();
    auto fpsWindow = Clock::now();
    int fpsFrames = 0;
    bool wasPaused = false;
    int skipped = 0;

    while (true) {
        {
            std::unique_lock<std::mutex> lock(cmdMutex_);
            cmdCv_.wait(lock, [this] { return !running_ || !paused_ || !commands_.empty(); });
            if (!running_) break;
        }
        drainCommands();
        if (paused_) {
            wasPaused = true;
            continue;
        }
        if (wasPaused) {
            // Coming back from a pause: restart pacing and the FPS window from now.
            next = fpsWindow = Clock::now();
            fpsFrames = 0;
            wasPaused = false;
        }

        const bool ff = fastForward_.load();
        const float speed = ffSpeed_.load();

        retro_run();
        renderer_.stepEnhanced();
        ++fpsFrames;

        auto now = Clock::now();
        // During fast-forward, present at most ~60 times a second; the GPU work
        // for frames nobody can see is wasted battery.
        if (!ff || now - lastPresent >= std::chrono::milliseconds(16)) {
            // The 3D view costs more than the 2D picture. If it can't keep up, drop a
            // picture now and then rather than slowing down the game and its sound.
            const bool scene = renderer_.enhancedState() == Renderer::Enhanced::Showing;
            if (!ff && scene && !skipped && renderer_.halfRate()) {
                ++skipped;
            } else if (!ff && scene && now - next > std::chrono::milliseconds(20) && skipped < 2) {
                ++skipped;
                renderer_.noteLateFrame();
            } else {
                skipped = 0;
                renderer_.draw();
                lastPresent = now;
            }
        }

        // Frame pacing against the core's real refresh rate (59.73 Hz for GBA).
        const auto frameDur = std::chrono::duration_cast<Clock::duration>(
            std::chrono::duration<double>(1.0 / (coreFps_ * (ff ? std::max(speed, 1.0f) : 1.0f))));
        if (ff && speed <= 0.f) {
            next = Clock::now();
        } else {
            next += frameDur;
            now = Clock::now();
            if (next < now - frameDur * 4) {
                next = now;  // fell far behind (e.g. app was backgrounded): resync
                if (renderer_.enhancedState() == Renderer::Enhanced::Showing) renderer_.noteLateFrame();
            } else if (next > now) {
                std::this_thread::sleep_until(next);
            }
        }

        now = Clock::now();
        if (now - fpsWindow >= std::chrono::seconds(1)) {
            double secs = std::chrono::duration<double>(now - fpsWindow).count();
            fps_ = static_cast<float>(fpsFrames / secs);
            fpsFrames = 0;
            fpsWindow = now;
        }
        if (now - lastSramCheck >= std::chrono::seconds(5)) {
            writeSram(false);  // cheap memcmp; only writes when the game saved
            lastSramCheck = now;
        }
    }
    LOGI("Emulation thread stopped");
}

// --------------------------------------------------------- public actions

void Emulator::setSurface(ANativeWindow* window) {
    runSync([this, window] {
        if (window) {
            renderer_.attach(window);
            renderer_.draw();  // show the last frame immediately (e.g. while paused)
        } else {
            renderer_.detach();
        }
        // If this ran on a non-emulation thread, let go of the GL context so the
        // emulation thread can make it current later.
        if (std::this_thread::get_id() != thread_.get_id()) renderer_.releaseCurrent();
    });
}

bool Emulator::saveState(const std::string& path) {
    if (!loaded_) return false;
    bool ok = false;
    runSync([&] {
        size_t size = retro_serialize_size();
        std::vector<uint8_t> buf(size);
        ok = size && retro_serialize(buf.data(), size) && writeFileAtomic(path, buf.data(), size);
    });
    return ok;
}

bool Emulator::loadState(const std::string& path) {
    if (!loaded_) return false;
    std::vector<uint8_t> buf;
    if (!readFile(path, buf) || buf.empty()) return false;
    bool ok = false;
    runSync([&] { ok = retro_unserialize(buf.data(), buf.size()); });
    if (ok) audio_.clear();
    return ok;
}

void Emulator::reset() {
    if (!loaded_) return;
    runSync([] { retro_reset(); });
}

void Emulator::setOption(const std::string& key, const std::string& value) {
    {
        std::lock_guard<std::mutex> lock(optionsMutex_);
        optionOverrides_[key] = value;
    }
    optionsDirty_ = true;
}

std::string Emulator::getOption(const std::string& key) {
    std::lock_guard<std::mutex> lock(optionsMutex_);
    auto it = optionOverrides_.find(key);
    if (it != optionOverrides_.end()) return it->second;
    auto d = optionDefaults_.find(key);
    return d != optionDefaults_.end() ? d->second : std::string();
}

// ---------------------------------------------------------- libretro side

bool Emulator::environment(unsigned cmd, void* data) {
    switch (cmd) {
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            static_cast<retro_log_callback*>(data)->log = coreLog;
            return true;

        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
            *static_cast<const char**>(data) = systemDir_.c_str();
            return true;

        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *static_cast<const char**>(data) = saveDir_.c_str();
            return true;

        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
            auto fmt = *static_cast<const retro_pixel_format*>(data);
            if (fmt == RETRO_PIXEL_FORMAT_RGB565) {
                pixelFormat8888_ = false;
                return true;
            }
            if (fmt == RETRO_PIXEL_FORMAT_XRGB8888) {
                pixelFormat8888_ = true;
                return true;
            }
            return false;
        }

        case RETRO_ENVIRONMENT_SET_MEMORY_MAPS: {
            auto* maps = static_cast<const retro_memory_map*>(data);
            memory_ = {};
            for (unsigned i = 0; maps && i < maps->num_descriptors; ++i) {
                const retro_memory_descriptor& m = maps->descriptors[i];
                if (!m.ptr) continue;
                auto* p = static_cast<const uint8_t*>(m.ptr) + m.offset;
                if (m.start == 0x02000000 && m.len >= 0x40000) memory_.ewram = p;
                if (m.start == 0x03000000 && m.len >= 0x8000) memory_.iwram = p;
                if (m.start == 0x04000000 && m.len >= 0x400) memory_.io = p;
                if (m.start == 0x05000000 && m.len >= 0x400) memory_.palette = p;
                if (m.start == 0x06000000 && m.len >= 0x18000) memory_.vram = p;
                if (m.start == 0x07000000 && m.len >= 0x400) memory_.oam = p;
                if (m.start == 0x08000000) {
                    memory_.rom = p;
                    memory_.romSize = static_cast<uint32_t>(m.len);
                }
            }
            // The core may announce this again once the game is running.
            if (loaded_) {
                memory_.save = static_cast<const uint8_t*>(retro_get_memory_data(RETRO_MEMORY_SAVE_RAM));
                memory_.saveSize = static_cast<uint32_t>(retro_get_memory_size(RETRO_MEMORY_SAVE_RAM));
                renderer_.setEnhancedMemory(emerald_ ? memory_ : e3d::GbaMemory());
            }
            return true;
        }

        // We report no "core options v1/v2" support, so the core falls back to
        // SET_VARIABLES, where each value string is "Description; default|other|...".
        case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
            return false;

        case RETRO_ENVIRONMENT_SET_VARIABLES: {
            std::lock_guard<std::mutex> lock(optionsMutex_);
            for (auto* v = static_cast<const retro_variable*>(data); v && v->key; ++v) {
                if (!v->value) continue;
                std::string s(v->value);
                size_t semi = s.find("; ");
                if (semi == std::string::npos) continue;
                std::string values = s.substr(semi + 2);
                optionDefaults_[v->key] = values.substr(0, values.find('|'));
            }
            return true;
        }

        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            auto* var = static_cast<retro_variable*>(data);
            if (!var || !var->key) return false;
            std::lock_guard<std::mutex> lock(optionsMutex_);
            auto it = optionOverrides_.find(var->key);
            if (it == optionOverrides_.end()) {
                it = optionDefaults_.find(var->key);
                if (it == optionDefaults_.end()) {
                    var->value = nullptr;
                    return false;
                }
            }
            var->value = it->second.c_str();
            return true;
        }

        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
            *static_cast<bool*>(data) = optionsDirty_.exchange(false);
            return true;

        case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            if (cmd == RETRO_ENVIRONMENT_GET_CAN_DUPE && data) *static_cast<bool*>(data) = true;
            return true;

        case RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE:
            static_cast<retro_rumble_interface*>(data)->set_rumble_state = rumbleTrampoline;
            return true;

        case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: {
            auto* av = static_cast<const retro_system_av_info*>(data);
            if (av->timing.fps > 1.0) coreFps_ = av->timing.fps;
            // Games can switch the GBA sound resolution at runtime (Pokemon games do),
            // which changes the core's sample rate. The resampler must follow it.
            if (av->timing.sample_rate > 1.0 && av->timing.sample_rate != coreSampleRate_) {
                coreSampleRate_ = av->timing.sample_rate;
                audio_.setInputRate(coreSampleRate_);
            }
            float aspect = av->geometry.aspect_ratio;
            if (aspect <= 0.f && av->geometry.base_height)
                aspect = static_cast<float>(av->geometry.base_width) / av->geometry.base_height;
            renderer_.setAspect(aspect);
            return true;
        }

        case RETRO_ENVIRONMENT_SET_GEOMETRY: {
            auto* g = static_cast<const retro_game_geometry*>(data);
            float aspect = g->aspect_ratio;
            if (aspect <= 0.f && g->base_height)
                aspect = static_cast<float>(g->base_width) / g->base_height;
            renderer_.setAspect(aspect);
            return true;
        }

        case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
        case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
        case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
        case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
            return true;

        default:
            return false;
    }
}

void Emulator::videoRefresh(const void* data, unsigned width, unsigned height, size_t pitch) {
    // data == nullptr means "same frame as before" (dupe); nothing to upload.
    if (!data) return;
    renderer_.upload(data, width, height, pitch, pixelFormat8888_);
    // GBA and Game Boy pixels are square, so the picture's shape is simply the frame's
    // shape. (Right after loading, the core can report 0x0, which would otherwise leave
    // the previous game's shape in place, e.g. a Game Boy game stretched to 3:2.)
    if (width != lastAspectW_ || height != lastAspectH_) {
        lastAspectW_ = width;
        lastAspectH_ = height;
        renderer_.setAspect(static_cast<float>(width) / height);
    }

    // Keep a packed copy (~75 KB for GBA) so the UI can grab a screenshot at any time.
    const size_t bpp = pixelFormat8888_ ? 4 : 2;
    const size_t row = width * bpp;
    std::lock_guard<std::mutex> lock(frameMutex_);
    lastFrame_.resize(row * height);
    const uint8_t* src = static_cast<const uint8_t*>(data);
    for (unsigned y = 0; y < height; ++y) memcpy(&lastFrame_[y * row], src + y * pitch, row);
    frameW_ = width;
    frameH_ = height;
    frame8888_ = pixelFormat8888_;
}

bool Emulator::copyLastFrame(std::vector<uint32_t>& out, unsigned& width, unsigned& height) {
    std::lock_guard<std::mutex> lock(frameMutex_);
    if (!frameW_ || !frameH_ || lastFrame_.empty()) return false;
    width = frameW_;
    height = frameH_;
    const size_t n = static_cast<size_t>(width) * height;
    out.resize(n);
    if (frame8888_) {
        const uint32_t* p = reinterpret_cast<const uint32_t*>(lastFrame_.data());
        for (size_t i = 0; i < n; ++i) out[i] = 0xFF000000u | (p[i] & 0x00FFFFFFu);
    } else {
        const uint16_t* p = reinterpret_cast<const uint16_t*>(lastFrame_.data());
        for (size_t i = 0; i < n; ++i) {
            uint32_t r = (p[i] >> 11) & 0x1F, g = (p[i] >> 5) & 0x3F, b = p[i] & 0x1F;
            r = (r << 3) | (r >> 2);
            g = (g << 2) | (g >> 4);
            b = (b << 3) | (b >> 2);
            out[i] = 0xFF000000u | (r << 16) | (g << 8) | b;
        }
    }
    return true;
}

size_t Emulator::audioBatch(const int16_t* data, size_t frames) {
    if (!fastForward_.load(std::memory_order_relaxed)) audio_.push(data, frames);
    return frames;
}

int16_t Emulator::inputState(unsigned port, unsigned device, unsigned index, unsigned id) {
    if (port != 0 || device != RETRO_DEVICE_JOYPAD) return 0;
    uint16_t mask = buttons_.load(std::memory_order_relaxed);
    if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return static_cast<int16_t>(mask);
    return id < 16 ? static_cast<int16_t>((mask >> id) & 1) : 0;
}

bool Emulator::setRumble(unsigned port, unsigned effect, uint16_t strength) {
    float level = strength / 65535.0f;
    if (level != lastRumble_) {
        lastRumble_ = level;
        if (onRumble) onRumble(level);
    }
    return true;
}

}  // namespace rp
