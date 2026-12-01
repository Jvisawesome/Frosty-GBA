#include "audio_output.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <thread>

#include "log.h"

#ifdef __ANDROID__
#include <aaudio/AAudio.h>
#endif

namespace rp {

// ---------------------------------------------------------------- StereoRing

StereoRing::StereoRing(size_t capacityFrames)
    : buf_(capacityFrames * 2), capacity_(capacityFrames) {}

size_t StereoRing::available() const {
    return head_.load(std::memory_order_acquire) - tail_.load(std::memory_order_acquire);
}

size_t StereoRing::write(const int16_t* frames, size_t count) {
    size_t head = head_.load(std::memory_order_relaxed);
    size_t tail = tail_.load(std::memory_order_acquire);
    size_t space = capacity_ - (head - tail);
    count = std::min(count, space);
    for (size_t i = 0; i < count; ++i) {
        size_t idx = ((head + i) % capacity_) * 2;
        buf_[idx] = frames[i * 2];
        buf_[idx + 1] = frames[i * 2 + 1];
    }
    head_.store(head + count, std::memory_order_release);
    return count;
}

size_t StereoRing::read(int16_t* frames, size_t count) {
    size_t tail = tail_.load(std::memory_order_relaxed);
    size_t head = head_.load(std::memory_order_acquire);
    count = std::min(count, head - tail);
    for (size_t i = 0; i < count; ++i) {
        size_t idx = ((tail + i) % capacity_) * 2;
        frames[i * 2] = buf_[idx];
        frames[i * 2 + 1] = buf_[idx + 1];
    }
    tail_.store(tail + count, std::memory_order_release);
    return count;
}

void StereoRing::skip(size_t frames) {  // consumer side only
    size_t tail = tail_.load(std::memory_order_relaxed);
    size_t head = head_.load(std::memory_order_acquire);
    tail_.store(tail + std::min(frames, head - tail), std::memory_order_release);
}

void StereoRing::clear() {  // consumer side only
    tail_.store(head_.load(std::memory_order_acquire), std::memory_order_release);
}

// ----------------------------------------------------------------- Resampler

void Resampler::configure(double inRate, double outRate) {
    step_ = inRate / outRate;
    reset();
}

void Resampler::reset() {
    pos_ = 0.0;
    prevL_ = prevR_ = 0;
}

void Resampler::process(const int16_t* in, size_t frames, double ratioAdjust,
                        std::vector<int16_t>& out) {
    out.clear();
    if (frames == 0) return;
    const double step = step_ / ratioAdjust;
    out.reserve(static_cast<size_t>(frames / step) * 2 + 8);

    // Sample k: k == 0 is the last frame of the previous batch, k >= 1 is in[k-1].
    auto sampleL = [&](size_t k) { return k == 0 ? prevL_ : in[(k - 1) * 2]; };
    auto sampleR = [&](size_t k) { return k == 0 ? prevR_ : in[(k - 1) * 2 + 1]; };

    double p = pos_;
    const double limit = static_cast<double>(frames);
    while (p < limit) {
        size_t k = static_cast<size_t>(p);
        float f = static_cast<float>(p - k);
        float l = sampleL(k) + (sampleL(k + 1) - sampleL(k)) * f;
        float r = sampleR(k) + (sampleR(k + 1) - sampleR(k)) * f;
        out.push_back(static_cast<int16_t>(std::lrintf(l)));
        out.push_back(static_cast<int16_t>(std::lrintf(r)));
        p += step;
    }
    pos_ = p - limit;
    prevL_ = in[(frames - 1) * 2];
    prevR_ = in[(frames - 1) * 2 + 1];
}

// --------------------------------------------------------------- AudioOutput

namespace {
std::atomic<bool> gFlushRequested{false};
}

#ifdef __ANDROID__

struct AudioOutput::Impl {
    AAudioStream* stream = nullptr;
};

static aaudio_data_callback_result_t dataCallback(AAudioStream*, void* user, void* data,
                                                  int32_t numFrames) {
    static_cast<AudioOutput*>(user)->render(static_cast<int16_t*>(data),
                                            static_cast<size_t>(numFrames));
    return AAUDIO_CALLBACK_RESULT_CONTINUE;
}

static void errorCallback(AAudioStream*, void* user, aaudio_result_t error) {
    // Headphones unplugged, BT switched, etc. The stream must be reopened, but
    // never from inside the callback thread.
    if (error == AAUDIO_ERROR_DISCONNECTED) {
        std::thread([user] { static_cast<AudioOutput*>(user)->onStreamError(); }).detach();
    }
}

static AAudioStream* openStream(AudioOutput* owner, bool exclusive) {
    AAudioStreamBuilder* b = nullptr;
    if (AAudio_createStreamBuilder(&b) != AAUDIO_OK) return nullptr;
    AAudioStreamBuilder_setDirection(b, AAUDIO_DIRECTION_OUTPUT);
    AAudioStreamBuilder_setPerformanceMode(b, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
    AAudioStreamBuilder_setSharingMode(b, exclusive ? AAUDIO_SHARING_MODE_EXCLUSIVE
                                                    : AAUDIO_SHARING_MODE_SHARED);
    AAudioStreamBuilder_setFormat(b, AAUDIO_FORMAT_PCM_I16);
    AAudioStreamBuilder_setChannelCount(b, 2);
    AAudioStreamBuilder_setUsage(b, AAUDIO_USAGE_GAME);
    AAudioStreamBuilder_setContentType(b, AAUDIO_CONTENT_TYPE_MUSIC);
    AAudioStreamBuilder_setDataCallback(b, dataCallback, owner);
    AAudioStreamBuilder_setErrorCallback(b, errorCallback, owner);
    AAudioStream* s = nullptr;
    aaudio_result_t r = AAudioStreamBuilder_openStream(b, &s);
    AAudioStreamBuilder_delete(b);
    return r == AAUDIO_OK ? s : nullptr;
}

#else  // Host build (used for desktop testing): a fake device thread that drains audio.

struct AudioOutput::Impl {
    std::thread thread;
    std::atomic<bool> running{false};
};

#endif

// The ring is allocated once (1 s at up to 96 kHz) so it is never freed while the
// emulator thread is writing to it, even if the stream is reopened.
AudioOutput::AudioOutput() : impl_(new Impl), ring_(new StereoRing(96000)) {}

AudioOutput::~AudioOutput() { close(); }

bool AudioOutput::open(double coreSampleRate) {
    std::lock_guard<std::mutex> lock(streamMutex_);
    inRate_ = coreSampleRate > 0 ? coreSampleRate : 32768.0;

#ifdef __ANDROID__
    if (impl_->stream) return true;
    AAudioStream* s = openStream(this, true);
    if (!s) s = openStream(this, false);
    if (!s) {
        LOGE("AAudio: could not open output stream");
        return false;
    }
    outRate_ = AAudioStream_getSampleRate(s);
    int32_t burst = AAudioStream_getFramesPerBurst(s);
    AAudioStream_setBufferSizeInFrames(s, burst * 2);
    // Target ~50 ms of buffered audio: low latency but safe against scheduling hiccups.
    targetFill_ = std::max<size_t>(static_cast<size_t>(outRate_ * 0.05), burst * 4);
    pendingReconfigure_ = true;  // applied on the emulator thread in push()
    impl_->stream = s;
    if (AAudioStream_requestStart(s) != AAUDIO_OK) {
        LOGE("AAudio: requestStart failed");
    }
    LOGI("AAudio: %d Hz, burst %d, %s", outRate_.load(), burst,
         AAudioStream_getSharingMode(s) == AAUDIO_SHARING_MODE_EXCLUSIVE ? "exclusive" : "shared");
    return true;
#else
    if (impl_->running) return true;
    outRate_ = 48000;
    targetFill_ = 2400;
    pendingReconfigure_ = true;
    impl_->running = true;
    impl_->thread = std::thread([this] {
        std::vector<int16_t> tmp(480 * 2);
        auto next = std::chrono::steady_clock::now();
        while (impl_->running) {
            render(tmp.data(), 480);
            next += std::chrono::milliseconds(10);   // exactly 48 kHz, like a real device clock
            std::this_thread::sleep_until(next);
        }
    });
    return true;
#endif
}

void AudioOutput::close() {
    std::lock_guard<std::mutex> lock(streamMutex_);
#ifdef __ANDROID__
    if (impl_->stream) {
        AAudioStream_requestStop(impl_->stream);
        AAudioStream_close(impl_->stream);
        impl_->stream = nullptr;
    }
#else
    if (impl_->running) {
        impl_->running = false;
        impl_->thread.join();
    }
#endif
}

void AudioOutput::pause(bool paused) {
    std::lock_guard<std::mutex> lock(streamMutex_);
#ifdef __ANDROID__
    if (!impl_->stream) return;
    if (paused) {
        AAudioStream_requestPause(impl_->stream);
    } else {
        gFlushRequested = true;  // drop stale audio from before the pause
        AAudioStream_requestStart(impl_->stream);
    }
#else
    (void)paused;
#endif
}

void AudioOutput::onStreamError() {
    LOGW("AAudio: stream disconnected, reopening");
    double rate = inRate_;
    close();
    open(rate);
}

void AudioOutput::clear() { gFlushRequested = true; }

void AudioOutput::setInputRate(double coreSampleRate) {
    if (coreSampleRate <= 0 || coreSampleRate == inRate_.load()) return;
    LOGI("Audio: core rate changed %.0f -> %.0f Hz", inRate_.load(), coreSampleRate);
    inRate_ = coreSampleRate;
    pendingReconfigure_ = true;   // applied at the next push(), on this same thread
    gFlushRequested = true;       // drop audio converted at the old rate; restart at target latency
}

void AudioOutput::push(const int16_t* frames, size_t count) {
    StereoRing* ring = ring_.get();
    if (count == 0) return;
    if (pendingReconfigure_.exchange(false)) resampler_.configure(inRate_, outRate_);

    size_t fill = ring->available();
#ifdef RP_AUDIO_DEBUG
    static size_t inTotal = 0, outTotal = 0, dropped = 0;
    static auto t0 = std::chrono::steady_clock::now();
    inTotal += count;
    if (std::chrono::steady_clock::now() - t0 >= std::chrono::seconds(1)) {
        fprintf(stderr, "dbg: in=%zu/s out=%zu/s dropped=%zu fill=%zu\n", inTotal, outTotal, dropped, fill);
        inTotal = outTotal = dropped = 0;
        t0 = std::chrono::steady_clock::now();
    }
    if (fill > targetFill_ * 3) dropped += count;
    outTotal += static_cast<size_t>(count * (outRate_ / inRate_.load()));
#endif
    // Way too much buffered (e.g. right after a stall): skip this batch to recover latency.
    if (fill > targetFill_ * 3) return;

    double direction = (static_cast<double>(targetFill_) - static_cast<double>(fill)) /
                       static_cast<double>(targetFill_);
    direction = std::clamp(direction, -1.0, 1.0);
    const double kMaxDeviation = 0.005;  // +/-0.5% pitch change: inaudible
    resampler_.process(frames, count, 1.0 + kMaxDeviation * direction, scratch_);
    ring->write(scratch_.data(), scratch_.size() / 2);
}

void AudioOutput::render(int16_t* out, size_t frames) {
    StereoRing* ring = ring_.get();
    if (gFlushRequested.exchange(false)) ring->clear();
    // Far too much queued (startup burst, a stall, a rate switch): jump back to the
    // target latency at once instead of lagging behind the picture for seconds.
    size_t queued = ring->available();
    size_t target = targetFill_.load();
    if (queued > target * 2) ring->skip(queued - target);
    size_t got = ring->read(out, frames);
    if (got < frames) std::memset(out + got * 2, 0, (frames - got) * 2 * sizeof(int16_t));

    if (muted_.load()) {
        std::memset(out, 0, frames * 2 * sizeof(int16_t));
        return;
    }
    float vol = volume_.load();
    if (vol < 0.999f) {
        for (size_t i = 0; i < frames * 2; ++i) out[i] = static_cast<int16_t>(out[i] * vol);
    }
}

}  // namespace rp
