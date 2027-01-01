// Small helpers for the Enhanced mode: JSON, decompression and the graphics pack.
#pragma once
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <map>
#include <string>
#include <utility>
#include <vector>

namespace e3d {

using Bytes = std::vector<uint8_t>;

// A tiny read-only JSON value. Missing members read as "null", never as an error.
class Json {
public:
    enum Type { Null, Bool, Number, String, Array, Object };
    Type type = Null;
    double number = 0;
    std::string text;
    std::vector<Json> items;
    std::vector<std::pair<std::string, Json>> members;

    static bool parse(const char* data, size_t size, Json& out);

    const Json& operator[](const char* key) const;
    const Json& operator[](size_t i) const;
    const Json& operator[](int i) const { return (*this)[static_cast<size_t>(i)]; }
    size_t size() const { return type == Object ? members.size() : items.size(); }
    bool is(Type t) const { return type == t; }
    float f(float fallback = 0) const { return type == Number ? static_cast<float>(number) : fallback; }
    int i(int fallback = 0) const { return type == Number ? static_cast<int>(number) : fallback; }
    int64_t l(int64_t fallback = 0) const { return type == Number ? static_cast<int64_t>(number) : fallback; }
    bool b(bool fallback = false) const { return type == Bool ? number != 0 : fallback; }
};

bool readFile(const std::string& path, Bytes& out);
// Expands one block of a graphics pack (mode 0 stored, 1 brotli, 20 brotli of 20 byte planes).
bool expandBlock(const uint8_t* data, size_t size, int mode, uint8_t* out, size_t expected);
bool expandLzfse(const uint8_t* data, size_t size, uint8_t* out, size_t expected);
Bytes decodeBase64(const std::string& s);

struct Image {
    int width = 0, height = 0;
    Bytes rgba;
};

// An installed graphics pack: a directory of (partly compressed) files.
class Pack {
public:
    explicit Pack(std::string root) : root_(std::move(root)) {}
    bool valid() const;
    bool has(const std::string& name) const;
    bool read(const std::string& name, Bytes& out) const;   // expands compressed files
    bool json(const std::string& name, Json& out) const;
    bool image(const std::string& name, Image& out, int maxSide = 0) const;
    const std::string& root() const { return root_; }

private:
    std::string root_;
};

// Unpacks the downloaded parts, in order, into `root`. Only the files the
// Enhanced mode uses are written. Nothing counts as installed until finish().
class PackInstaller {
public:
    PackInstaller(std::string root, std::string generation);
    ~PackInstaller();
    bool addPart(const std::string& file, int64_t expandedBytes);
    bool finish();
    const std::string& error() const { return error_; }

private:
    struct Entry {
        std::string path;
        int64_t size = 0;
        uint32_t stored = 0;
    };
    bool feed(const uint8_t* data, size_t size);
    bool parseDirectory();
    bool openNext();
    bool fail(const std::string& why);

    std::string root_, generation_, error_;
    Bytes head_;
    size_t want_ = 12;
    int stage_ = 0;   // 0 magic, 1 directory, 2 stored sizes, 3 payloads
    std::vector<Entry> entries_;
    size_t index_ = 0;
    uint32_t left_ = 0;
    FILE* out_ = nullptr;
};

}  // namespace e3d
