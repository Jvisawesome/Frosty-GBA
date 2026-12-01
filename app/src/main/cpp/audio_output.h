#pragma once
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <vector>

namespace rp {

// Lock-free single-producer / single-consumer ring of interleaved stereo int16 frames.
class StereoRing {
public:
    explicit StereoRing(size_t capacityFrames);
    size_t write(const int16_t* frames, size_t count);   // producer (emu thread)
    size_t read(int16_t* frames, size_t count);          // consumer (audio thread)
    size_t available() const;                            // frames ready to read
    size_t capacity() const { return capacity_; }
    void clear();
    void skip(size_t frames);                            // consumer side: drop oldest frames

private:
    std::vector<int16_t> buf_;
    size_t capacity_;
    std::atomic<size_t> head_{0};  // total frames written
    std::atomic<size_t> tail_{0};  // total frames read
};

// Linear resampler with dynamic rate control: nudges the ratio by up to +/-0.5%
// based on buffer fill, so the emulator clock and the audio clock never drift
// apart (no crackles, no growing latency).
class Resampler {
public:
    void configure(double inRate, double outRate);
    // Resamples `frames` stereo frames into `out` (cleared first) using `ratioAdjust`.
    void process(const int16_t* in, size_t frames, double ratioAdjust, std::vector<int16_t>& out);
    void reset();

private:
    double step_ = 1.0;   // input frames consumed per output frame
    double pos_ = 0.0;    // fractional position into [prev, current...]
    int16_t prevL_ = 0, prevR_ = 0;
};

class AudioOutput {
public:
    AudioOutput();
    ~AudioOutput();

    bool open(double coreSampleRate);   // starts the stream
    // The game changed the GBA's output rate (e.g. 32 kHz -> 65 kHz). Emulator thread only.
    void setInputRate(double coreSampleRate);
    void close();
    void pause(bool paused);
    void setMuted(bool muted) { muted_.store(muted); }
    void setVolume(float v) { volume_.store(v); }

    // Called from the emulator thread with the core's raw output.
    void push(const int16_t* frames, size_t count);
    void clear();

    int sampleRate() const { return outRate_; }
    size_t bufferedFrames() const { return ring_->available(); }   // for diagnostics
    double inputRate() const { return inRate_.load(); }

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    std::unique_ptr<StereoRing> ring_;
    Resampler resampler_;
    std::vector<int16_t> scratch_;
    std::atomic<double> inRate_{32768.0};
    std::atomic<int> outRate_{48000};
    std::atomic<size_t> targetFill_{2400};
    std::atomic<bool> pendingReconfigure_{false};
    std::atomic<bool> muted_{false};
    std::atomic<float> volume_{1.0f};
    std::mutex streamMutex_;

    friend struct AudioCallbacks;
public:
    // Used by the platform callback (consumer side).
    void render(int16_t* out, size_t frames);
    void onStreamError();
};

}  // namespace rp
