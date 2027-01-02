#include "data.h"

#include <sys/stat.h>

#include <algorithm>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <thread>

#include <brotli/decode.h>
extern "C" {
#include "lzfse.h"
}

#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_NO_STDIO
#include "stb_image.h"

namespace e3d {

// ------------------------------------------------------------------- JSON

namespace {
const Json kNull;

struct Reader {
    const char* p;
    const char* end;
    int depth = 0;

    void space() {
        while (p < end && (*p == ' ' || *p == '\n' || *p == '\r' || *p == '\t')) ++p;
    }
    bool word(const char* w) {
        size_t n = strlen(w);
        if (static_cast<size_t>(end - p) < n || memcmp(p, w, n) != 0) return false;
        p += n;
        return true;
    }
    bool string(std::string& out) {
        if (p >= end || *p != '"') return false;
        ++p;
        while (p < end && *p != '"') {
            if (*p == '\\') {
                if (++p >= end) return false;
                switch (*p) {
                    case 'n': out += '\n'; break;
                    case 't': out += '\t'; break;
                    case 'r': out += '\r'; break;
                    case 'b': out += '\b'; break;
                    case 'f': out += '\f'; break;
                    case 'u':   // Only names and credits use these; keep them readable.
                        if (end - p < 5) return false;
                        out += '?';
                        p += 4;
                        break;
                    default: out += *p;
                }
                ++p;
            } else {
                const char* s = p;
                while (p < end && *p != '"' && *p != '\\') ++p;
                out.append(s, p);
            }
        }
        if (p >= end) return false;
        ++p;
        return true;
    }
    bool value(Json& v) {
        if (++depth > 64) return false;
        bool ok = inner(v);
        --depth;
        return ok;
    }
    bool inner(Json& v) {
        space();
        if (p >= end) return false;
        switch (*p) {
            case '{': {
                v.type = Json::Object;
                ++p;
                space();
                if (p < end && *p == '}') { ++p; return true; }
                while (true) {
                    space();
                    v.members.emplace_back();
                    auto& m = v.members.back();
                    if (!string(m.first)) return false;
                    space();
                    if (p >= end || *p++ != ':') return false;
                    if (!value(m.second)) return false;
                    space();
                    if (p >= end) return false;
                    if (*p == ',') { ++p; continue; }
                    return *p++ == '}';
                }
            }
            case '[': {
                v.type = Json::Array;
                ++p;
                space();
                if (p < end && *p == ']') { ++p; return true; }
                while (true) {
                    v.items.emplace_back();
                    if (!value(v.items.back())) return false;
                    space();
                    if (p >= end) return false;
                    if (*p == ',') { ++p; continue; }
                    return *p++ == ']';
                }
            }
            case '"': v.type = Json::String; return string(v.text);
            case 't': v.type = Json::Bool; v.number = 1; return word("true");
            case 'f': v.type = Json::Bool; return word("false");
            case 'n': return word("null");
            default: {
                char buf[40];
                size_t n = 0;
                while (p < end && n < sizeof(buf) - 1 && (strchr("+-.eE", *p) || (*p >= '0' && *p <= '9')))
                    buf[n++] = *p++;
                if (!n) return false;
                buf[n] = 0;
                char* stop = nullptr;
                v.type = Json::Number;
                v.number = strtod(buf, &stop);
                return *stop == 0;
            }
        }
    }
};
}  // namespace

bool Json::parse(const char* data, size_t size, Json& out) {
    out = Json();
    Reader r{data, data + size};
    if (!r.value(out)) return false;
    r.space();
    return r.p == r.end;
}

const Json& Json::operator[](const char* key) const {
    for (const auto& m : members)
        if (m.first == key) return m.second;
    return kNull;
}

const Json& Json::operator[](size_t i) const { return i < items.size() ? items[i] : kNull; }

// ------------------------------------------------------------------ bytes

bool readFile(const std::string& path, Bytes& out) {
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) return false;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    bool ok = size >= 0;
    if (ok) {
        out.resize(static_cast<size_t>(size));
        ok = fread(out.data(), 1, out.size(), f) == out.size();
    }
    fclose(f);
    return ok;
}

static uint32_t le32(const uint8_t* p) {
    return p[0] | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
}

bool expandBlock(const uint8_t* data, size_t size, int mode, uint8_t* out, size_t expected) {
    if (mode == 0) {
        if (size != expected) return false;
        memcpy(out, data, size);
        return true;
    }
    if (mode != 1 && mode != 20) return false;
    Bytes planes;
    uint8_t* to = out;
    if (mode == 20) {
        planes.resize(expected);
        to = planes.data();
    }
    size_t n = expected;
    if (BrotliDecoderDecompress(size, data, &n, to) != BROTLI_DECODER_RESULT_SUCCESS || n != expected)
        return false;
    if (mode == 20) {
        // 20 planes, one for each byte of a vertex, each holding differences to the
        // vertex before. The rest follows as it is.
        const size_t rows = expected / 20;
        for (size_t k = 0; k < 20; ++k) {
            const uint8_t* s = planes.data() + k * rows;
            uint8_t* d = out + k;
            uint8_t v = 0;
            for (size_t i = 0; i < rows; ++i, d += 20) *d = v = static_cast<uint8_t>(v + s[i]);
        }
        memcpy(out + rows * 20, planes.data() + rows * 20, expected - rows * 20);
    }
    return true;
}

bool expandLzfse(const uint8_t* data, size_t size, uint8_t* out, size_t expected) {
    // One spare byte tells an exact fit from a cut-off stream.
    Bytes room(expected + 1);
    if (lzfse_decode_buffer(room.data(), room.size(), data, size, nullptr) != expected) return false;
    memcpy(out, room.data(), expected);
    return true;
}

Bytes decodeBase64(const std::string& s) {
    auto at = [](char c) -> int {
        if (c >= 'A' && c <= 'Z') return c - 'A';
        if (c >= 'a' && c <= 'z') return c - 'a' + 26;
        if (c >= '0' && c <= '9') return c - '0' + 52;
        return c == '+' ? 62 : c == '/' ? 63 : -1;
    };
    Bytes out;
    out.reserve(s.size() * 3 / 4);
    uint32_t acc = 0;
    int bits = 0;
    for (char c : s) {
        int v = at(c);
        if (v < 0) continue;
        acc = (acc << 6) | static_cast<uint32_t>(v);
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out.push_back(static_cast<uint8_t>(acc >> bits));
        }
    }
    return out;
}

// ------------------------------------------------------------------- pack

bool Pack::has(const std::string& name) const {
    struct stat st {};
    return stat((root_ + "/" + name).c_str(), &st) == 0 && S_ISREG(st.st_mode);
}

bool Pack::valid() const { return has("installed.json") && has("scene.json") && has("grove/plants.bin"); }

bool Pack::read(const std::string& name, Bytes& out) const {
    Bytes raw;
    if (!readFile(root_ + "/" + name, raw)) return false;
    if (raw.size() < 18 || memcmp(raw.data(), "SDBLOCK1", 8) != 0) {
        out.swap(raw);
        return true;
    }
    constexpr size_t kBlock = 4u << 20;
    const size_t size = le32(&raw[8]);
    if (size > (512u << 20)) return false;
    struct Block { size_t from, length, to, count; int mode; };
    std::vector<Block> blocks;
    size_t at = 12, done = 0;
    while (done < size) {
        if (raw.size() - at < 5) return false;
        const size_t count = std::min(kBlock, size - done), length = le32(&raw[at + 1]);
        const int mode = raw[at];
        at += 5;
        if (length > raw.size() - at) return false;
        blocks.push_back({at, length, done, count, mode});
        at += length;
        done += count;
    }
    out.resize(size);
    std::atomic<size_t> next{0};
    std::atomic<bool> ok{true};
    auto work = [&] {
        for (size_t i; (i = next++) < blocks.size() && ok;) {
            const Block& b = blocks[i];
            if (!expandBlock(&raw[b.from], b.length, b.mode, &out[b.to], b.count)) ok = false;
        }
    };
    std::vector<std::thread> helpers;
    for (size_t i = 1; i < std::min<size_t>(3, blocks.size()); ++i) helpers.emplace_back(work);
    work();
    for (auto& t : helpers) t.join();
    return ok;
}

bool Pack::json(const std::string& name, Json& out) const {
    Bytes b;
    return read(name, b) && Json::parse(reinterpret_cast<const char*>(b.data()), b.size(), out);
}

bool Pack::image(const std::string& name, Image& out, int maxSide) const {
    Bytes b;
    if (!read(name, b)) return false;
    int w = 0, h = 0, n = 0;
    stbi_uc* px = stbi_load_from_memory(b.data(), static_cast<int>(b.size()), &w, &h, &n, 4);
    if (!px) return false;
    out.rgba.assign(px, px + size_t(w) * h * 4);
    stbi_image_free(px);
    while (maxSide && std::max(w, h) > maxSide && w > 1 && h > 1) {
        const int hw = w / 2, hh = h / 2;
        Bytes half(size_t(hw) * hh * 4);
        for (int y = 0; y < hh; ++y)
            for (int x = 0; x < hw; ++x)
                for (int c = 0; c < 4; ++c) {
                    const uint8_t* s = &out.rgba[(size_t(y) * 2 * w + x * 2) * 4 + c];
                    half[(size_t(y) * hw + x) * 4 + c] =
                        static_cast<uint8_t>((s[0] + s[4] + s[w * 4] + s[w * 4 + 4] + 2) / 4);
                }
        out.rgba.swap(half);
        w = hw;
        h = hh;
    }
    out.width = w;
    out.height = h;
    return true;
}

// -------------------------------------------------------------- installer

static bool wanted(const std::string& p) {
    static const char* dirs[] = {"regions/", "humans/", "grove/", "far/", "props/", "dex/", "rescue/"};
    for (const char* d : dirs)
        if (p.compare(0, strlen(d), d) == 0) return true;
    const size_t slash = p.find('/');
    if (slash != std::string::npos && slash > 5 && p.compare(slash - 5, 6, "Arena/") == 0) return true;   // battles
    return p == "scene.json" || p == "scene.bin" || p == "sun.bin" ||
           (p.find('/') == std::string::npos && p.size() > 5 && p[0] == 't' &&
            p.compare(p.size() - 4, 4, ".png") == 0);
}

// The catalogue is pinned by hash, but a path is still never allowed to leave the folder.
static bool safePath(const std::string& p) {
    if (p.empty() || p[0] == '/' || p.find("..") != std::string::npos) return false;
    for (char c : p)
        if (!(isalnum(static_cast<unsigned char>(c)) || c == '.' || c == '_' || c == '-' || c == '/'))
            return false;
    return true;
}

static void makeDirs(const std::string& file) {
    for (size_t i = 1; i < file.size(); ++i)
        if (file[i] == '/') mkdir(file.substr(0, i).c_str(), 0755);
}

PackInstaller::PackInstaller(std::string root, std::string generation)
    : root_(std::move(root)), generation_(std::move(generation)) {
    remove((root_ + "/installed.json").c_str());
}

PackInstaller::~PackInstaller() {
    if (out_) fclose(out_);
}

bool PackInstaller::fail(const std::string& why) {
    if (error_.empty()) error_ = why;
    return false;
}

bool PackInstaller::addPart(const std::string& file, int64_t expandedBytes) {
    if (!error_.empty()) return false;
    FILE* f = fopen(file.c_str(), "rb");
    if (!f) return fail("A downloaded part is missing");
    constexpr int64_t kBlock = 4 << 20;
    Bytes in, block;
    bool ok = true;
    for (int64_t left = expandedBytes; left > 0 && ok;) {
        uint8_t h[5];
        const size_t count = static_cast<size_t>(std::min(kBlock, left));
        ok = fread(h, 1, 5, f) == 5;
        const uint32_t length = ok ? le32(h + 1) : 0;
        ok = ok && length > 0 && length <= count;
        if (!ok) break;
        in.resize(length);
        block.resize(count);
        ok = fread(in.data(), 1, length, f) == length &&
             expandBlock(in.data(), length, h[0], block.data(), count);
        if (!ok) break;
        if (!feed(block.data(), count)) {
            fclose(f);
            return false;
        }
        left -= static_cast<int64_t>(count);
    }
    ok = ok && fgetc(f) == EOF;
    fclose(f);
    return ok || fail("A downloaded part is damaged");
}

bool PackInstaller::parseDirectory() {
    Json dir;
    if (!Json::parse(reinterpret_cast<const char*>(head_.data()), head_.size(), dir))
        return fail("The pack's list of files can't be read");
    if (dir["generation"].text != generation_) return fail("This is a different graphics pack");
    for (const Json& e : dir["files"].items) {
        Entry entry{e["path"].text, e["bytes"].l(), 0};
        if (!safePath(entry.path)) return fail("The pack contains an invalid file name");
        entries_.push_back(std::move(entry));
    }
    return !entries_.empty() || fail("The pack is empty");
}

bool PackInstaller::openNext() {
    if (out_) {
        const bool ok = fclose(out_) == 0;
        out_ = nullptr;
        if (!ok) return fail("Not enough storage");
    }
    if (index_ >= entries_.size()) return true;
    const Entry& e = entries_[index_];
    left_ = e.stored;
    if (wanted(e.path)) {
        const std::string path = root_ + "/" + e.path;
        makeDirs(path);
        out_ = fopen(path.c_str(), "wb");
        if (!out_) return fail("Couldn't write " + e.path);
    }
    return true;
}

bool PackInstaller::feed(const uint8_t* p, size_t n) {
    while (n) {
        if (stage_ < 3) {
            const size_t take = std::min(n, want_ - head_.size());
            head_.insert(head_.end(), p, p + take);
            p += take;
            n -= take;
            if (head_.size() < want_) return true;
            if (stage_ == 0) {
                if (memcmp(head_.data(), "SDREAM02", 8) != 0) return fail("Unknown pack format");
                want_ = le32(&head_[8]);
                if (!want_ || want_ > (8u << 20)) return fail("Unknown pack format");
            } else if (stage_ == 1) {
                if (!parseDirectory()) return false;
                want_ = entries_.size() * 4;
            } else {
                for (size_t i = 0; i < entries_.size(); ++i) entries_[i].stored = le32(&head_[i * 4]);
                if (!openNext()) return false;
            }
            ++stage_;
            head_.clear();
            continue;
        }
        if (index_ >= entries_.size()) return fail("The pack is longer than expected");
        const size_t take = std::min<size_t>(n, left_);
        if (out_ && fwrite(p, 1, take, out_) != take) return fail("Not enough storage");
        p += take;
        n -= take;
        left_ -= static_cast<uint32_t>(take);
        if (!left_) {
            ++index_;
            if (!openNext()) return false;
        }
    }
    return true;
}

bool PackInstaller::finish() {
    if (!error_.empty()) return false;
    if (stage_ != 3 || index_ != entries_.size()) return fail("The pack is incomplete");
    const std::string path = root_ + "/installed.json", tmp = path + ".tmp";
    FILE* f = fopen(tmp.c_str(), "wb");
    if (!f) return fail("Not enough storage");
    bool ok = fprintf(f, "{\"generation\":\"%s\"}", generation_.c_str()) > 0;
    ok = fclose(f) == 0 && ok;
    return (ok && rename(tmp.c_str(), path.c_str()) == 0) || fail("Not enough storage");
}

}  // namespace e3d
