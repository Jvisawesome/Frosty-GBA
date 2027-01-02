// The camera, map streaming, poses and draw order follow superdream's Renderer.swift,
// Region.swift, Grove.swift, Horizon.swift, Wind.swift and EmeraldProfile.swift.
// Copyright 2026 Anshu Chimala and the superdream enhancement contributors,
// PolyForm Noncommercial 1.0.0. Rewritten in C++ for OpenGL ES, with changes. See NOTICE.md.
#include "world.h"

#include <GLES3/gl3.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <map>
#include <mutex>
#include <set>
#include <thread>
#include <unordered_map>

#include "../log.h"
#include "data.h"
#include "shaders.h"

namespace e3d {

namespace {

// ------------------------------------------------------------------- maths

struct V2 { float x = 0, y = 0; };
struct V3 { float x = 0, y = 0, z = 0; };
struct V4 { float x = 0, y = 0, z = 0, w = 0; };
V2 operator+(V2 a, V2 b) { return {a.x + b.x, a.y + b.y}; }
V2 operator-(V2 a, V2 b) { return {a.x - b.x, a.y - b.y}; }
V2 operator*(V2 a, float s) { return {a.x * s, a.y * s}; }
V3 operator+(V3 a, V3 b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
V3 operator-(V3 a, V3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
V3 operator*(V3 a, float s) { return {a.x * s, a.y * s, a.z * s}; }
float dot(V2 a, V2 b) { return a.x * b.x + a.y * b.y; }
float dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
float length(V2 a) { return std::sqrt(dot(a, a)); }
float length(V3 a) { return std::sqrt(dot(a, a)); }
V3 normalize(V3 a) { return a * (1 / std::max(1e-9f, length(a))); }
V3 cross(V3 a, V3 b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
float smooth(float a, float b, float v) {
    const float t = std::clamp((v - a) / (b - a), 0.f, 1.f);
    return t * t * (3 - 2 * t);
}

struct Mat {   // rows
    V4 r[4];
    void store(float* out) const {   // as the columns GL expects
        for (int i = 0; i < 4; ++i) {
            out[i] = r[i].x; out[4 + i] = r[i].y; out[8 + i] = r[i].z; out[12 + i] = r[i].w;
        }
    }
};
Mat operator*(const Mat& a, const Mat& b) {
    Mat m;
    for (int i = 0; i < 4; ++i) {
        const V4 k = a.r[i];
        m.r[i] = {k.x * b.r[0].x + k.y * b.r[1].x + k.z * b.r[2].x + k.w * b.r[3].x,
                  k.x * b.r[0].y + k.y * b.r[1].y + k.z * b.r[2].y + k.w * b.r[3].y,
                  k.x * b.r[0].z + k.y * b.r[1].z + k.z * b.r[2].z + k.w * b.r[3].z,
                  k.x * b.r[0].w + k.y * b.r[1].w + k.z * b.r[2].w + k.w * b.r[3].w};
    }
    return m;
}
struct Basis { V3 x, y, z; };
Basis facing(V3 eye, V3 focus) {
    Basis b;
    b.z = normalize(eye - focus);
    b.x = normalize(cross({0, 1, 0}, b.z));
    b.y = cross(b.z, b.x);
    return b;
}
Mat lookAt(V3 eye, const Basis& b) {
    return {{{b.x.x, b.x.y, b.x.z, -dot(b.x, eye)},
             {b.y.x, b.y.y, b.y.z, -dot(b.y, eye)},
             {b.z.x, b.z.y, b.z.z, -dot(b.z, eye)},
             {0, 0, 0, 1}}};
}

// The four sides of a view. Anything wholly outside one of them is not drawn.
struct Planes {
    V4 p[4];
    explicit Planes(const Mat& m) {
        const V4 w = m.r[3];
        for (int i = 0; i < 4; ++i) {
            const V4 a = m.r[i / 2];
            const float s = i % 2 ? -1.f : 1.f;
            p[i] = {w.x + s * a.x, w.y + s * a.y, w.z + s * a.z, w.w + s * a.w};
        }
    }
    bool sees(float x, float z, float r, float low, float high) const {
        for (const V4& q : p)
            if (q.x * x + q.z * z + q.w + (std::fabs(q.x) + std::fabs(q.z)) * r +
                    std::max(q.y * low, q.y * high) < 0)
                return false;
        return true;
    }
};

double now() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

std::string fileOf(int id) { return std::to_string(id & 255) + "." + std::to_string(id >> 8); }

constexpr int kTown = 0x900, kRoute101 = 0x1000;
constexpr int kVertex = 20;   // bytes
constexpr int kShadowSize = 2048;
constexpr int kWindCells = 48;
constexpr float kWindCell = 0.75f;
constexpr float kCloud = 0.46f;
const V2 kWindWay{0.8853f, -0.4651f};

// ------------------------------------------------------------------ assets

struct Link { int id; V2 at; };

struct Chunk {
    uint32_t vertex = 0, start = 0;   // bytes in the two buffers
    uint32_t count = 0;
    bool wide = false;                // 32-bit indices
    int material = 0, tex = 0, look = 0;
    bool soil = false;
    float x = 0, z = 0, radius = 0, top = 0;         // bounds
    float px = 0, pz = 0, yaw = 0, scale = 1, y = 0; // placement
};

struct Mesh {
    Bytes vertices, indices;   // emptied once the GPU has them
    GLuint vbo = 0, ibo = 0;
    size_t sentV = 0, sentI = 0, sizeV = 0, sizeI = 0;
};

// Painted grass, ground and trees of one outdoor map.
struct Plants {
    struct Cell { int kind; float x, z; int first, count; float low, high; };
    struct Tree { int kind, palette; V3 at; float size; };
    V4 rect;
    int w = 0, h = 0;
    bool soil = true;
    std::set<int> ground, gone, leafy, stones;
    std::vector<Cell> cells;
    std::vector<Tree> trees;
    Bytes tufts, field;
    std::vector<float> rooted;
    GLuint tuftBuffer = 0, fieldTex = 0, treeTex = 0;
};

struct Asset {
    enum State { Queued, Loaded, Ready, Failed };
    State state = Queued;       // guarded by the queue's lock until Loaded, then by the GL thread
    double used = 0;
    size_t cost = 0;
    Mesh mesh;

    // maps
    int id = 0, width = 20, height = 20;
    bool indoor = false;
    V2 home;
    std::vector<Link> links;
    std::vector<V2> doors;
    std::vector<Chunk> chunks;
    int reliefRate = 0;
    std::vector<int> reliefTiles;
    Bytes relief;
    std::unique_ptr<Plants> plants;

    // people and objects
    struct Part { uint32_t vertex, stride, start, count; int poses, tex, material; };
    std::vector<Part> parts;
    std::vector<Image> images;
    std::vector<GLuint> textures;

    float ground(V2 p) const {
        if (!reliefRate) return 0;
        const int x = static_cast<int>(std::lround(p.x)), z = static_cast<int>(std::lround(p.y));
        if (x < 0 || x >= width || z < 0) return 0;
        const auto it = std::lower_bound(reliefTiles.begin(), reliefTiles.end(), x + z * width);
        if (it == reliefTiles.end() || *it != x + z * width) return 0;
        const int n = reliefRate + 1, k = static_cast<int>(it - reliefTiles.begin());
        if (relief.size() < static_cast<size_t>(k + 1) * n * n) return 0;
        const float u = (p.x - x + 0.5f) * reliefRate, v = (p.y - z + 0.5f) * reliefRate;
        const int i = std::clamp(static_cast<int>(u), 0, reliefRate - 1), j = std::clamp(static_cast<int>(v), 0, reliefRate - 1);
        auto at = [&](int a, int b) { return relief[k * n * n + b * n + a] / 255.f; };
        const float a = u - i, b = v - j;
        return (at(i, j) * (1 - a) + at(i + 1, j) * a) * (1 - b) + (at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a) * b;
    }
};
using AssetPtr = std::shared_ptr<Asset>;

// Shared by all maps: seven trees and bushes, four tufts of grass.
struct PlantKit {
    struct Kind {
        int base = 0, strokes = 0, solid[3] = {};
        float hearts[28] = {};
        size_t vertices = 0, indices[3] = {};
    };
    std::vector<Kind> kinds;
    int blades = 0;
    size_t grassVertices[4] = {}, grassIndices[3] = {};
    Bytes data;
    GLuint buffer = 0;
    std::set<std::string> maps;
    bool ok = false;
};

struct Packet {   // header, then LZFSE data
    Json head;
    Bytes data;
    bool load(const Pack& pack, const std::string& name) {
        Bytes raw;
        if (!pack.read("grove/" + name + ".bin", raw) || raw.size() < 16) return false;
        uint64_t n;
        memcpy(&n, raw.data(), 8);
        if (!n || n >= raw.size() - 8) return false;
        if (!Json::parse(reinterpret_cast<const char*>(&raw[8]), n, head)) return false;
        const int64_t size = head["bytes"].l();
        if (size < 1 || size > (64 << 20)) return false;
        data.resize(static_cast<size_t>(size));
        return expandLzfse(&raw[8 + n], raw.size() - 8 - n, data.data(), data.size());
    }
    // The offset of a table with at least `count` rows, or -1.
    int64_t at(const std::string& name, size_t stride, size_t count) const {
        const Json& span = head["table"][name.c_str()];
        const int64_t from = span[0].l(-1), rows = span[1].l(-1);
        if (from < 0 || from % 4 || rows < static_cast<int64_t>(count) ||
            from + rows * static_cast<int64_t>(stride) > static_cast<int64_t>(data.size()))
            return -1;
        return from;
    }
};

float halfFloat(uint16_t h) {
    const int e = (h >> 10) & 31, m = h & 1023;
    const float v = e ? std::ldexp(1.f + m / 1024.f, e - 15) : std::ldexp(m / 1024.f, -14);
    return h & 0x8000 ? -v : v;
}

// Keeps only the geometry that is drawn, with small indices where they fit.
struct Packer {
    const Bytes& from;
    Mesh& mesh;
    std::map<std::pair<uint32_t, uint32_t>, uint32_t> spans;   // vertices already copied
    std::map<std::tuple<uint32_t, uint32_t, uint32_t>, std::tuple<uint32_t, uint32_t, bool>> seen;

    // `keep` may drop triangles by looking at their vertices.
    template <class Keep>
    bool add(uint32_t vertex, uint32_t vertexBytes, uint32_t start, uint32_t count, Chunk& c, Keep keep) {
        if (uint64_t(vertex) + vertexBytes > from.size() || uint64_t(start) + uint64_t(count) * 4 > from.size() ||
            count % 3 || start % 4)
            return false;
        std::vector<uint32_t> index(count);
        memcpy(index.data(), &from[start], count * 4);
        const uint32_t total = vertexBytes / kVertex;
        uint32_t low = UINT32_MAX, high = 0;
        size_t kept = 0;
        for (size_t i = 0; i + 2 < index.size(); i += 3) {
            const uint32_t a = index[i], b = index[i + 1], d = index[i + 2];
            if (a >= total || b >= total || d >= total) return false;
            if (!keep(&from[vertex + a * kVertex], &from[vertex + b * kVertex], &from[vertex + d * kVertex])) continue;
            index[kept] = a; index[kept + 1] = b; index[kept + 2] = d;
            kept += 3;
            low = std::min({low, a, b, d});
            high = std::max({high, a, b, d});
        }
        c.count = static_cast<uint32_t>(kept);
        if (!kept) return true;
        const auto span = std::make_pair(vertex + low * kVertex, (high - low + 1) * kVertex);
        auto it = spans.find(span);
        if (it == spans.end()) {
            it = spans.emplace(span, static_cast<uint32_t>(mesh.vertices.size())).first;
            mesh.vertices.insert(mesh.vertices.end(), from.begin() + span.first, from.begin() + span.first + span.second);
        }
        c.vertex = it->second;
        c.wide = high - low > 65535;
        c.start = static_cast<uint32_t>(mesh.indices.size());
        const size_t each = c.wide ? 4 : 2;
        mesh.indices.resize(mesh.indices.size() + ((kept * each + 3) & ~size_t(3)));
        uint8_t* out = &mesh.indices[c.start];
        for (size_t i = 0; i < kept; ++i) {
            const uint32_t v = index[i] - low;
            if (c.wide) memcpy(out + i * 4, &v, 4);
            else { const uint16_t s = static_cast<uint16_t>(v); memcpy(out + i * 2, &s, 2); }
        }
        return true;
    }

    // Many trees share one mesh, so remember what was copied.
    bool share(uint32_t vertex, uint32_t vertexBytes, uint32_t start, uint32_t count, Chunk& c) {
        const auto key = std::make_tuple(vertex, start, count);
        const auto it = seen.find(key);
        if (it != seen.end()) {
            std::tie(c.vertex, c.start, c.wide) = it->second;
            c.count = count;
            return true;
        }
        if (!add(vertex, vertexBytes, start, count, c, [](auto*, auto*, auto*) { return true; })) return false;
        seen[key] = std::make_tuple(c.vertex, c.start, c.wide);
        return true;
    }
};

const char* propOf(int graphic) {
    switch (graphic) {
        case 59: return "item";
        case 82: return "sapling";
        case 86: return "smash";
        case 87: return "boulder";
        default: return nullptr;
    }
}

// People without a model of their own borrow the closest one.
int costumeOf(int graphic) {
    switch (graphic) {
        case 10: return 8;
        case 11: return 7;
        case 28: return 24;
        case 32: return 47;
        case 45: return 26;
        case 48: return 116;
        case 59: return -1;
        case 88: return 0;
        case 94: return 93;
        case 100: case 216: case 235: return 0;
        case 101: return 1;
        case 102: return 63;
        case 103: return 2;
        case 104: return 3;
        case 105: case 217: case 236: return 89;
        case 106: return 90;
        case 107: return 91;
        case 108: return 92;
        case 109: return 93;
        default: return -1;
    }
}

}  // namespace

// ==================================================================== World

struct World::Impl {
    std::unique_ptr<Pack> pack;
    PlantKit kit;
    std::set<std::string> people, props;   // models in the pack

    // ---- background loading
    std::vector<std::thread> workers;
    std::mutex lock;
    std::condition_variable wake;
    bool quit = false;
    std::deque<std::pair<std::string, AssetPtr>> jobs;
    std::deque<AssetPtr> loaded;
    std::unordered_map<std::string, AssetPtr> assets;
    int planWanted = -1;
    bool planDone = false;

    struct Place { int id; V2 at; bool near; };
    struct Plan { int id = -1; std::vector<Place> places; };
    Plan plan, nextPlan;
    std::map<int, AssetPtr> metaCache;   // links and sizes only; used by the planner

    // ---- state of the field
    FieldState state;
    bool fresh = false, showing = false;
    int map = -1, held = 0;
    V2 position;
    struct Pose { V2 at; float yaw = 0, phase = 0, weight = 0, lift = 0; int graphic = -1; bool seen = false; };
    std::map<int, Pose> poses;
    uint8_t windowMask[240 * 160];
    bool windows = false;
    struct Track { V2 at; float strength = 0; };
    Track tracks[8];
    int nextTrack = 0;
    V2 lastTrack;
    float company = 0;
    V2 companyAt;
    int companyId = -1;

    // ---- wind
    struct Gust { V2 low, lowSpeed, crown, crownSpeed; };
    std::vector<Gust> wind;
    V2 anchor;
    int windBase[2] = {0, 0};
    bool windStarted = false;
    double clock0 = now(), last = 0;
    float time = 0, step = 0;

    // ---- GL
    bool glReady = false, glFailed = false;
    size_t linked = 0;   // programs compiled so far
    struct Program {
        GLuint id = 0;
        std::unordered_map<std::string, GLint> places;
        GLint at(const char* name) {
            const auto it = places.find(name);
            if (it != places.end()) return it->second;
            return places[name] = glGetUniformLocation(id, name);
        }
    };
    Program field, cast, water, nature, soil, tuft, leaf, leafCast, sprite, post, window, mark;
    GLuint vao = 0, quad = 0, frameBuffer = 0, listBuffer = 0;
    GLuint shadowTex = 0, shadowFbo = 0, windTex = 0, maskTex = 0, white = 0;
    GLuint msFbo = 0, msColor = 0, msDepth = 0, outFbo = 0, outTex = 0;
    int targetW = 0, targetH = 0, samples = 0;
    std::vector<GLuint> townTex;
    GLuint seaTex = 0, bakeTex = 0;
    std::vector<Image> townImages;
    Image seaImage;
    Bytes bake;
    bool texturesLoaded = false;   // guarded by lock until uploaded
    bool texturesReady = false;
    std::map<int, GLuint> spriteTex;
    V2 shadowSpan;
    float share = 1, castShare = 1;
    int64_t drawn = 0, drawnCast = 0;
    int draws = 0;

    // ------------------------------------------------------------- loading

    void work() {
        std::unique_lock<std::mutex> l(lock);
        while (!quit) {
            if (planWanted >= 0) {
                const int id = planWanted;
                planWanted = -1;
                l.unlock();
                Plan p = makePlan(id);
                l.lock();
                nextPlan = std::move(p);
                planDone = true;
                continue;
            }
            if (!jobs.empty()) {
                auto job = jobs.front();
                jobs.pop_front();
                l.unlock();
                const bool ok = load(job.first, *job.second);
                l.lock();
                job.second->state = ok ? Asset::Loaded : Asset::Failed;
                if (!ok) LOGW("Enhanced: could not load %s", job.first.c_str());
                loaded.push_back(job.second);
                continue;
            }
            wake.wait(l);
        }
    }

    void start(const std::string& root) {
        stop();
        pack.reset(new Pack(root));
        quit = false;
        // Shared art first: nothing can be drawn without it.
        workers.emplace_back([this] {
            loadShared();
            work();
        });
        workers.emplace_back([this] {
            {   // Maps need to know which plants exist.
                std::unique_lock<std::mutex> l(lock);
                wake.wait(l, [this] { return quit || sharedReady; });
            }
            work();
        });
    }
    bool sharedReady = false;

    void stop() {
        {
            std::lock_guard<std::mutex> l(lock);
            quit = true;
        }
        wake.notify_all();
        for (auto& t : workers) t.join();
        workers.clear();
        jobs.clear();
        loaded.clear();
        metaCache.clear();
        sharedReady = texturesLoaded = planDone = false;
        planWanted = -1;
        plan = nextPlan = Plan();
        pack.reset();
        map = -1;
        poses.clear();
        showing = false;
    }

    void loadShared() {
        Json list;
        if (pack->json("grove/maps.json", list))
            for (const Json& j : list.items) kit.maps.insert(j.text);
        kit.ok = loadKit();
        if (!kit.ok) LOGW("Enhanced: no painted plants in this pack");
        {
            std::lock_guard<std::mutex> l(lock);
            sharedReady = true;
        }
        wake.notify_all();
        Image sea;
        pack->image("strandArena/t1.png", sea, 1024);
        Bytes light;
        pack->read("sun.bin", light);
        std::vector<Image> images(11);
        for (int i = 1; i <= 10; ++i) {
            pack->image("t" + std::to_string(i) + ".png", images[i], 2048);
            std::lock_guard<std::mutex> l(lock);
            if (quit) return;
        }
        std::lock_guard<std::mutex> l(lock);
        seaImage = std::move(sea);
        bake = std::move(light);
        townImages = std::move(images);
        texturesLoaded = true;
    }

    bool loadKit() {
        Packet p;
        if (!p.load(*pack, "plants")) return false;
        kit.blades = p.head["blades"].i();
        if (kit.blades < 7 || kit.blades > 9362) return false;
        static const int grassTriangles[] = {5, 3, 1}, leafTriangles[] = {5, 4, 2};
        for (int i = 0; i < 4; ++i) {
            const int64_t at = p.at("tv" + std::to_string(i), 48, kit.blades * 7);
            if (at < 0) return false;
            kit.grassVertices[i] = static_cast<size_t>(at);
        }
        for (int i = 0; i < 3; ++i) {
            const int64_t at = p.at("ti" + std::to_string(i), 2, kit.blades * grassTriangles[i] * 3);
            if (at < 0) return false;
            kit.grassIndices[i] = static_cast<size_t>(at);
        }
        const Json& kinds = p.head["kinds"];
        for (size_t k = 0; k < kinds.size() && k < 32; ++k) {
            PlantKit::Kind kind;
            kind.base = kinds[k]["base"].i(-1);
            kind.strokes = kinds[k]["strokes"].i();
            if (kind.base < 0 || kind.strokes < 1 || kind.base + 7 * kind.strokes > 65536) return false;
            const Json& clusters = kinds[k]["clusters"];
            for (size_t c = 0; c < 7 && c < clusters.size(); ++c)
                for (size_t i = 0; i < 4; ++i) kind.hearts[c * 4 + i] = clusters[c][i].f();
            const int64_t v = p.at("lv" + std::to_string(k), 16, kind.base + 7 * kind.strokes);
            if (v < 0) return false;
            kind.vertices = static_cast<size_t>(v);
            for (int i = 0; i < 3; ++i) {
                kind.solid[i] = kinds[k]["solid"][i].i(-1);
                if (kind.solid[i] < 0) return false;
                const int64_t at = p.at("li" + std::to_string(k) + "abc"[i], 2,
                                        kind.solid[i] + static_cast<size_t>(kind.strokes) * leafTriangles[i] * 3);
                if (at < 0) return false;
                kind.indices[i] = static_cast<size_t>(at);
            }
            kit.kinds.push_back(kind);
        }
        kit.data = std::move(p.data);
        return !kit.kinds.empty();
    }

    std::unique_ptr<Plants> loadPlants(const std::string& key) {
        if (!kit.ok || !kit.maps.count(key)) return nullptr;
        Packet p;
        if (!p.load(*pack, key)) return nullptr;
        std::unique_ptr<Plants> g(new Plants);
        g->w = p.head["w"].i();
        g->h = p.head["h"].i();
        if (g->w < 1 || g->h < 1 || g->w > 4096 || g->h > 4096) return nullptr;
        g->rect = {p.head["x0"].f(), p.head["z0"].f(), g->w / 8.f, g->h / 8.f};
        g->soil = p.head["soil"].b(true);
        for (auto& list : {std::make_pair("ground", &g->ground), std::make_pair("gone", &g->gone),
                           std::make_pair("leafy", &g->leafy), std::make_pair("stones", &g->stones)})
            for (const Json& j : p.head[list.first].items) list.second->insert(j.i());
        const size_t layer = static_cast<size_t>(g->w) * g->h * 4;
        g->field.resize(layer * 3);
        for (int i = 0; i < 3; ++i) {
            const int64_t at = p.at("field" + std::to_string(i), 1, layer);
            if (at < 0) return nullptr;
            memcpy(&g->field[layer * i], &p.data[at], layer);
        }
        const int64_t tufts = p.head["table"]["tufts"][1].l();
        const int64_t at = p.at("tufts", 24, 0);
        if (at < 0) return nullptr;
        g->tufts.assign(p.data.begin() + at, p.data.begin() + at + tufts * 24);
        for (const Json& c : p.head["cells"].items) {
            Plants::Cell cell{c[0].i(-1), c[1].f(), c[2].f(), c[3].i(-1), c[4].i(), c[5].f(), c[6].f()};
            if (cell.kind < 0 || cell.kind > 3 || cell.first < 0 || cell.count < 1 || cell.first + cell.count > tufts)
                return nullptr;
            g->cells.push_back(cell);
        }
        const Json& place = p.head["place"];
        const int64_t push = p.at("push", 2, 28 * place.size());
        if (push < 0 || place.size() > 65536) return nullptr;
        g->rooted.resize((place.size() + 255) / 256 * 256 * 36);
        for (size_t i = 0; i < place.size(); ++i) {
            const Json& t = place[i];
            Plants::Tree tree{t[0].i(-1), t[1].i(), {t[2].f(), t[3].f(), t[4].f()}, t[5].f()};
            if (tree.kind < 0 || tree.kind >= static_cast<int>(kit.kinds.size()) || tree.palette < 0 || tree.palette > 4)
                return nullptr;
            g->trees.push_back(tree);
            float* row = &g->rooted[i * 36];
            row[0] = tree.at.x; row[1] = tree.at.y; row[2] = tree.at.z; row[3] = tree.size;
            for (int k = 0; k < 28; ++k) {
                uint16_t h;
                memcpy(&h, &p.data[push + (28 * i + k) * 2], 2);
                row[4 + k] = halfFloat(h);
            }
            row[32] = tree.kind < 5 ? static_cast<float>(tree.palette) : 5.f;
            row[33] = t[6].f();
        }
        return g;
    }

    static bool greenGrass(const Bytes& b, uint32_t vertex, uint32_t start, uint32_t count) {
        const uint32_t n = std::min<uint32_t>(count, 60);
        uint32_t green = 0;
        for (uint32_t i = 0; i < n; ++i) {
            uint32_t v;
            memcpy(&v, &b[start + 4 * (i * (count / n))], 4);
            const uint64_t at = uint64_t(vertex) + uint64_t(v) * kVertex + 14;
            if (at + 3 > start) return false;
            const float r = b[at], g = b[at + 1], bl = b[at + 2];
            if (g > 1.02f * r && g > 1.3f * bl) ++green;
        }
        return green * 2 > n;
    }

    void readMeta(const Json& j, Asset& a) {
        a.width = j["width"].i(20);
        a.height = j["height"].i(20);
        a.indoor = j["indoor"].b();
        a.home = {j["at"][0].f(), j["at"][1].f()};
        for (const Json& l : j["links"].items) a.links.push_back({l["id"].i(), {l["x"].f(), l["z"].f()}});
        for (const Json& d : j["buildings"].items)
            if (d.size() >= 2) a.doors.push_back({d[0].f(), d[1].f()});
        const Json& r = j["relief"];
        if (r.is(Json::Object)) {
            a.relief = decodeBase64(r["heights"].text);
            std::vector<std::pair<int, int>> order;
            for (const Json& t : r["tiles"].items) order.push_back({t.i(), static_cast<int>(order.size())});
            a.reliefRate = r["rate"].i();
            const size_t each = static_cast<size_t>(a.reliefRate + 1) * (a.reliefRate + 1);
            if (a.reliefRate < 1 || a.reliefRate > 16 || a.relief.size() < order.size() * each) {
                a.reliefRate = 0;
            } else {
                std::sort(order.begin(), order.end());
                Bytes sorted;
                for (const auto& o : order) {
                    a.reliefTiles.push_back(o.first);
                    sorted.insert(sorted.end(), a.relief.begin() + o.second * each, a.relief.begin() + (o.second + 1) * each);
                }
                a.relief.swap(sorted);
            }
        }
    }

    bool load(const std::string& key, Asset& a) {
        const char kind = key[0];
        const std::string name = key.substr(2);
        if (kind == 'p') return loadActor("humans/" + name, a, 1024);
        if (kind == 'o') return loadActor("props/" + name, a, 512);
        if (kind == 'r' && a.id == kTown) return loadTown(a);
        const std::string stem = (kind == 'r' ? "regions/" : kind == 'f' ? "far/" : "far/base/") + name;
        Json j;
        Bytes b;
        if (!pack->json(stem + ".json", j)) return false;
        readMeta(j, a);
        if (!pack->read(stem + ".bin", b) || static_cast<int64_t>(b.size()) != j["bytes"].l()) return false;
        if (kind == 'r' && !a.indoor) a.plants = loadPlants(name);
        Packer packer{b, a.mesh, {}, {}};
        for (const Json& c : j["chunks"].items) {
            Chunk k;
            k.material = c["material"].i();
            const int64_t vertex = c["vertex"].l(-1), start = c["start"].l(-1), count = c["count"].l();
            if (vertex < 0 || start <= vertex || (start - vertex) % kVertex || count < 3 ||
                start + count * 4 > static_cast<int64_t>(b.size()))
                return false;
            if (a.plants && (k.material == 2 || k.material == 5)) continue;   // drawn as plants
            const uint32_t v = static_cast<uint32_t>(vertex), s = static_cast<uint32_t>(start), n = static_cast<uint32_t>(count);
            if (a.plants && k.material == 6 && greenGrass(b, v, s, n)) continue;
            k.tex = c["tex"].i();
            k.px = k.x = c["x"].f();
            k.pz = k.z = c["z"].f();
            k.radius = c["radius"].f();
            k.y = c["y"].f();
            k.top = c["top"].f() + k.y;
            k.yaw = c["yaw"].f();
            k.scale = c["scale"].f(1);
            k.look = a.plants ? 1 : 0;
            k.soil = a.plants && a.plants->soil && k.material == 1;
            if (!packer.share(v, s - v, s, n, k)) return false;
            a.chunks.push_back(k);
        }
        sortChunks(a);
        return !a.chunks.empty();
    }

    // Leaves last, and as few changes of state as possible.
    static void sortChunks(Asset& a) {
        auto order = [](const Chunk& c) {
            return std::make_tuple(c.material == 2, c.soil, c.material >= 48, c.material, c.tex, c.look, c.vertex);
        };
        std::stable_sort(a.chunks.begin(), a.chunks.end(),
                         [&](const Chunk& x, const Chunk& y) { return order(x) < order(y); });
    }

    // Littleroot is part of the first scene of the pack, not a region of its own.
    bool loadTown(Asset& a) {
        Json j;
        Bytes b;
        if (!pack->json("scene.json", j) || !pack->read("scene.bin", b)) return false;
        a.links.push_back({kRoute101, {0, -20}});
        a.doors = {{5, 8}, {14, 8}, {7, 16}};
        a.plants = loadPlants("town");
        Packer packer{b, a.mesh, {}, {}};
        int number = -1;
        for (const Json& c : j["chunks"].items) {
            ++number;
            Chunk k;
            k.material = c["material"].i();
            if (c["actor"].i() || k.material == 10 || k.material == 11 || c["far"].f() < -0.5f) continue;
            k.tex = c["tex"].i();
            if (k.tex > 10) k.tex = 0;
            if (a.plants) {
                if (a.plants->gone.count(number)) continue;
                k.soil = a.plants->ground.count(number) > 0;
                k.look = a.plants->stones.count(number) ? 3
                         : k.material == 5 || a.plants->leafy.count(number) ? 2 : 1;
            }
            const float l = c["left"].f(), r = c["right"].f(), n = c["near"].f(), f = c["far"].f();
            k.x = (l + r) / 2;
            k.z = (n + f) / 2;
            k.radius = std::max(std::fabs(r - l), std::fabs(f - n)) / 2;
            k.top = c["top"].f();
            const bool planted = a.plants != nullptr, hedges = planted && k.look == 2 && k.material == 5;
            auto gone = [&](const uint8_t* v) {
                return planted && (v[17] == 1 || (hedges && v[15] * v[15] > 2 * v[14] * v[14]));
            };
            if (!packer.add(static_cast<uint32_t>(c["vertex"].l()), static_cast<uint32_t>(c["stride"].l()),
                            static_cast<uint32_t>(c["start"].l()), static_cast<uint32_t>(c["count"].l()), k,
                            [&](auto* x, auto* y, auto* z) { return !(gone(x) || gone(y) || gone(z)); }))
                return false;
            if (k.count) a.chunks.push_back(k);
        }
        sortChunks(a);
        return !a.chunks.empty();
    }

    bool loadActor(const std::string& dir, Asset& a, int side) {
        Json j;
        Bytes b;
        if (!pack->json(dir + "/scene.json", j) || !pack->read(dir + "/scene.bin", b)) return false;
        for (const Json& c : j["chunks"].items) {
            Asset::Part p{static_cast<uint32_t>(c["vertex"].l()), static_cast<uint32_t>(c["stride"].l()),
                          static_cast<uint32_t>(c["start"].l()), static_cast<uint32_t>(c["count"].l()),
                          c["poses"].i(1), c["tex"].i(), c["material"].i()};
            if (p.poses < 1 || uint64_t(p.vertex) + uint64_t(p.stride) * p.poses > b.size() ||
                uint64_t(p.start) + uint64_t(p.count) * 4 > b.size())
                return false;
            a.parts.push_back(p);
        }
        // Vertices and indices stay in one block, exactly as in the file.
        a.mesh.vertices = b;
        a.mesh.indices.swap(b);
        const int textures = j["textures"].i(1);
        a.images.resize(std::clamp(textures, 1, 16));
        for (size_t i = 1; i < a.images.size(); ++i)
            pack->image(dir + "/t" + std::to_string(i) + ".png", a.images[i], side);
        return !a.parts.empty();
    }

    // ------------------------------------------------------------ planning

    AssetPtr meta(int id) {
        auto it = metaCache.find(id);
        if (it != metaCache.end()) return it->second;
        AssetPtr a;
        if (id == kTown) {
            a = std::make_shared<Asset>();
            a->links.push_back({kRoute101, {0, -20}});
        } else {
            Json j;
            if (pack->json("regions/" + fileOf(id) + ".json", j)) {
                a = std::make_shared<Asset>();
                readMeta(j, *a);
            }
        }
        return metaCache[id] = a;
    }

    // Where the maps around this one stand. Some connections of the game contradict
    // each other in space; the first map to claim a place keeps it.
    Plan makePlan(int id) {
        Plan p;
        p.id = id;
        const AssetPtr own = meta(id);
        if (!own) return p;
        p.places.push_back({id, {0, 0}, true});
        for (const Link& l : own->links) p.places.push_back({l.id, l.at, true});
        if (own->indoor) return p;
        for (size_t next = 0; next < p.places.size() && p.places.size() < 24; ++next) {
            const Place from = p.places[next];
            const AssetPtr m = meta(from.id);
            if (!m) continue;
            for (const Link& l : m->links) {
                const V2 at = from.at + l.at;
                const AssetPtr t = meta(l.id);
                if (!t || at.x >= own->width + 27 || at.x + t->width <= -27 || at.y >= own->height + 18 ||
                    at.y + t->height <= -50)
                    continue;
                bool free = true;
                for (const Place& q : p.places) {
                    const AssetPtr o = meta(q.id);
                    if (q.id == l.id || (o && at.x + t->width > q.at.x && q.at.x + o->width > at.x &&
                                         at.y + t->height > q.at.y && q.at.y + o->height > at.y)) {
                        free = false;
                        break;
                    }
                }
                if (free) p.places.push_back({l.id, at, false});
            }
        }
        return p;
    }

    AssetPtr want(const std::string& key, int id = 0, bool urgent = false) {
        auto it = assets.find(key);
        if (it == assets.end()) {
            AssetPtr a = std::make_shared<Asset>();
            a->id = id;
            it = assets.emplace(key, a).first;
            std::lock_guard<std::mutex> l(lock);
            if (urgent) jobs.emplace_front(key, a);
            else jobs.emplace_back(key, a);
            wake.notify_one();
        }
        it->second->used = last;
        return it->second;
    }
    AssetPtr have(const std::string& key) {
        const auto it = assets.find(key);
        if (it == assets.end() || it->second->state != Asset::Ready) return nullptr;
        it->second->used = last;
        return it->second;
    }

    // Returns false when this map isn't in the pack.
    void followPlan(int id) {
        bool ready = false;
        {
            std::lock_guard<std::mutex> l(lock);
            if (planDone && nextPlan.id == id) {
                plan = std::move(nextPlan);
                nextPlan = Plan();
                planDone = false;
                ready = true;
            } else if (plan.id != id && planWanted != id && !(planDone && nextPlan.id == id)) {
                planWanted = id;
                planDone = false;
            }
        }
        if (!ready && plan.id != id) {
            wake.notify_one();
            // Until the new plan is there, go on with the old one seen from the new map.
            for (const Place& p : plan.places)
                if (p.id == id) {
                    const V2 shift = p.at;
                    for (Place& q : plan.places) q.at = q.at - shift;
                    std::stable_partition(plan.places.begin(), plan.places.end(), [&](const Place& q) { return q.id == id; });
                    return;
                }
            plan.places = {{id, {0, 0}, true}};
        }
    }

    void request() {
        bool first = true;
        for (const Place& p : plan.places) {
            if (p.near) want("r:" + fileOf(p.id), p.id, first);
            first = false;
        }
        if (!plan.places.empty() && plan.id == map) {
            bool outside = plan.places.size() > 1;
            if (const AssetPtr a = have("r:" + fileOf(map))) outside = !a->indoor;
            if (outside) want("b:" + fileOf(map), map);
            for (const Place& p : plan.places)
                if (!p.near || p.id != map) want("f:" + fileOf(p.id), p.id);
        }
    }

    // ----------------------------------------------------------- GL set-up

    static GLuint compile(GLenum type, const char* src, const char* name) {
        GLuint s = glCreateShader(type);
        glShaderSource(s, 1, &src, nullptr);
        glCompileShader(s);
        GLint ok = 0;
        glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[2048] = "";
            glGetShaderInfoLog(s, sizeof(log), nullptr, log);
            LOGE("Enhanced shader %s: %s", name, log);
            glDeleteShader(s);
            return 0;
        }
        return s;
    }

    bool link(Program& p, const char* vs, const char* fs, const char* name) {
        const GLuint v = compile(GL_VERTEX_SHADER, vs, name), f = compile(GL_FRAGMENT_SHADER, fs, name);
        if (!v || !f) return false;
        p.id = glCreateProgram();
        p.places.clear();
        glAttachShader(p.id, v);
        glAttachShader(p.id, f);
        glLinkProgram(p.id);
        glDeleteShader(v);
        glDeleteShader(f);
        GLint ok = 0;
        glGetProgramiv(p.id, GL_LINK_STATUS, &ok);
        if (!ok) {
            char log[2048] = "";
            glGetProgramInfoLog(p.id, sizeof(log), nullptr, log);
            LOGE("Enhanced program %s: %s", name, log);
            return false;
        }
        const GLuint block = glGetUniformBlockIndex(p.id, "Frame");
        if (block != GL_INVALID_INDEX) glUniformBlockBinding(p.id, block, 0);
        glUseProgram(p.id);
        // One texture unit for each role, in every program.
        static const char* units[] = {"uPaint", "uShadow", "uWind", "uSea", "uBake", "uField", "uTrees", "uImage", "uGame", "uMask"};
        for (int i = 0; i < 10; ++i) glUniform1i(p.at(units[i]), i);
        return true;
    }
    enum Unit { Paint, Shadow, WindMap, Sea, Bake, Field, Trees, ImageUnit, Game, Mask };
    static void bind(int unit, GLuint tex, GLenum target = GL_TEXTURE_2D) {
        glActiveTexture(GL_TEXTURE0 + unit);
        glBindTexture(target, tex);
    }
    static void filter(GLenum target, GLint low, GLint high, GLint wrap) {
        glTexParameteri(target, GL_TEXTURE_MIN_FILTER, low);
        glTexParameteri(target, GL_TEXTURE_MAG_FILTER, high);
        glTexParameteri(target, GL_TEXTURE_WRAP_S, wrap);
        glTexParameteri(target, GL_TEXTURE_WRAP_T, wrap);
    }

    bool initGL() {
        if (glReady) return true;
        if (glFailed) return false;
        glFailed = true;
        // Compiling takes a phone a moment the first time. One program a frame, so the
        // original picture, the sound and the buttons go on meanwhile.
        struct Source { Program* program; const char *vs, *fs, *name; };
        const Source sources[] = {
            {&field, kFieldVS, kFieldFS, "field"}, {&cast, kFieldVS, kCastFS, "cast"},
            {&water, kFieldVS, kWaterFS, "water"}, {&nature, kFieldVS, kNatureFS, "nature"},
            {&soil, kFieldVS, kSoilFS, "soil"}, {&tuft, kTuftVS, kFlatFS, "tuft"},
            {&leaf, kLeafVS, kLeafFS, "leaf"}, {&leafCast, kLeafVS, kDepthFS, "leaf shadow"},
            {&sprite, kSpriteVS, kSpriteFS, "sprite"}, {&post, kPostVS, kPostFS, "post"},
            {&window, kPostVS, kWindowFS, "window"},
            {&mark, kMarkVS, kMarkFS, "mark"}};
        constexpr size_t programs = sizeof(sources) / sizeof(sources[0]);
        if (linked < programs) {
            const Source& from = sources[linked];
            if (!link(*from.program, from.vs, from.fs, from.name)) return false;
            glFailed = false;
            if (++linked < programs) return false;
            glFailed = true;
        }
        glGenVertexArrays(1, &vao);
        glGenBuffers(1, &quad);
        const float corners[] = {-1, -1, 1, -1, -1, 1, 1, 1};
        glBindBuffer(GL_ARRAY_BUFFER, quad);
        glBufferData(GL_ARRAY_BUFFER, sizeof(corners), corners, GL_STATIC_DRAW);
        glGenBuffers(1, &frameBuffer);
        glGenBuffers(1, &listBuffer);

        glActiveTexture(GL_TEXTURE0);
        glGenTextures(1, &shadowTex);
        glBindTexture(GL_TEXTURE_2D, shadowTex);
        glTexStorage2D(GL_TEXTURE_2D, 1, GL_DEPTH_COMPONENT24, kShadowSize, kShadowSize);
        filter(GL_TEXTURE_2D, GL_LINEAR, GL_LINEAR, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL);
        glGenFramebuffers(1, &shadowFbo);
        glBindFramebuffer(GL_FRAMEBUFFER, shadowFbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, shadowTex, 0);
        const GLenum none = GL_NONE;
        glDrawBuffers(1, &none);
        glReadBuffer(GL_NONE);
        const bool whole = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        if (!whole) {
            LOGE("Enhanced: no shadow map");
            return false;
        }
        glGenTextures(1, &windTex);
        glBindTexture(GL_TEXTURE_2D, windTex);
        glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA16F, kWindCells, kWindCells);
        filter(GL_TEXTURE_2D, GL_LINEAR, GL_LINEAR, GL_REPEAT);
        glGenTextures(1, &maskTex);
        glBindTexture(GL_TEXTURE_2D, maskTex);
        glTexStorage2D(GL_TEXTURE_2D, 1, GL_R8, 240, 160);
        filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_CLAMP_TO_EDGE);
        const uint8_t one[4] = {255, 255, 255, 255};
        glGenTextures(1, &white);
        glBindTexture(GL_TEXTURE_2D, white);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, one);
        filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_CLAMP_TO_EDGE);
        glFailed = false;
        glReady = true;
        return true;
    }

    static GLuint upload(const Image& i, bool srgb, GLint wrap) {
        if (!i.width) return 0;
        GLuint t = 0;
        glGenTextures(1, &t);
        bind(Paint, t);
        int levels = 1;
        for (int s = std::max(i.width, i.height); s > 1; s /= 2) ++levels;
        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        glTexStorage2D(GL_TEXTURE_2D, levels, srgb ? GL_SRGB8_ALPHA8 : GL_RGBA8, i.width, i.height);
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, i.width, i.height, GL_RGBA, GL_UNSIGNED_BYTE, i.rgba.data());
        glGenerateMipmap(GL_TEXTURE_2D);
        filter(GL_TEXTURE_2D, GL_LINEAR_MIPMAP_LINEAR, GL_LINEAR, wrap);
        static const bool anisotropic = [] {
            const char* e = reinterpret_cast<const char*>(glGetString(GL_EXTENSIONS));
            return e && strstr(e, "GL_EXT_texture_filter_anisotropic");
        }();
        if (anisotropic) glTexParameterf(GL_TEXTURE_2D, 0x84FE, 4.f);
        return t;
    }

    void uploadShared() {
        if (texturesReady) return;
        {
            std::lock_guard<std::mutex> l(lock);
            if (!texturesLoaded) return;
        }
        townTex.assign(townImages.size(), 0);
        // Sheets 6 and 7 hold leaves, whose colours are stored without a curve.
        for (size_t i = 1; i < townImages.size(); ++i) townTex[i] = upload(townImages[i], !leafSheet(i), GL_CLAMP_TO_EDGE);
        seaTex = upload(seaImage, true, GL_REPEAT);
        if (bake.size() >= 384u * 384 * 4) {
            glGenTextures(1, &bakeTex);
            bind(Paint, bakeTex);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, 384, 384);
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 384, 384, GL_RGBA, GL_UNSIGNED_BYTE, bake.data());
            filter(GL_TEXTURE_2D, GL_LINEAR, GL_LINEAR, GL_CLAMP_TO_EDGE);
        }
        if (kit.ok) {
            glGenBuffers(1, &kit.buffer);
            glBindBuffer(GL_ARRAY_BUFFER, kit.buffer);
            glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(kit.data.size()), kit.data.data(), GL_STATIC_DRAW);
        }
        townImages.clear();
        seaImage = Image();
        bake = Bytes();
        texturesReady = true;
    }
    std::set<size_t> leafSheets{6, 7};
    bool leafSheet(size_t i) const { return leafSheets.count(i) > 0; }

    // Hands finished assets to the GPU, a slice at a time while the game is being shown.
    void uploadAssets(size_t budget) {
        glBindVertexArray(vao);
        while (budget) {
            AssetPtr a;
            {
                std::lock_guard<std::mutex> l(lock);
                while (!loaded.empty() && loaded.front()->state == Asset::Failed) loaded.pop_front();
                if (loaded.empty()) return;
                a = loaded.front();
            }
            Mesh& m = a->mesh;
            if (!m.vbo) {
                m.sizeV = m.vertices.size();
                m.sizeI = m.indices.size();
                glGenBuffers(1, &m.vbo);
                glGenBuffers(1, &m.ibo);
                glBindBuffer(GL_ARRAY_BUFFER, m.vbo);
                glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(m.sizeV), nullptr, GL_STATIC_DRAW);
                glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, m.ibo);
                glBufferData(GL_ELEMENT_ARRAY_BUFFER, static_cast<GLsizeiptr>(m.sizeI), nullptr, GL_STATIC_DRAW);
                a->cost = m.sizeV + m.sizeI;
            }
            auto send = [&](GLenum target, GLuint buffer, const Bytes& from, size_t& sent) {
                const size_t n = std::min(budget, from.size() - sent);
                if (!n) return;
                glBindBuffer(target, buffer);
                glBufferSubData(target, static_cast<GLintptr>(sent), static_cast<GLsizeiptr>(n), &from[sent]);
                sent += n;
                budget -= n;
            };
            send(GL_ARRAY_BUFFER, m.vbo, m.vertices, m.sentV);
            send(GL_ELEMENT_ARRAY_BUFFER, m.ibo, m.indices, m.sentI);
            if (m.sentV < m.sizeV || m.sentI < m.sizeI) return;
            m.vertices = Bytes();
            m.indices = Bytes();
            for (size_t i = 0; i < a->images.size(); ++i) {
                a->textures.push_back(upload(a->images[i], true, GL_REPEAT));
                a->cost += a->images[i].rgba.size();
                budget -= std::min(budget, a->images[i].rgba.size());
            }
            a->images.clear();
            if (Plants* g = a->plants.get()) uploadPlants(*g, *a);
            a->state = Asset::Ready;
            std::lock_guard<std::mutex> l(lock);
            loaded.pop_front();
        }
    }

    void uploadPlants(Plants& g, Asset& a) {
        glGenBuffers(1, &g.tuftBuffer);
        glBindBuffer(GL_ARRAY_BUFFER, g.tuftBuffer);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(g.tufts.size()), g.tufts.data(), GL_STATIC_DRAW);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        glGenTextures(1, &g.fieldTex);
        bind(Field, g.fieldTex, GL_TEXTURE_2D_ARRAY);
        glTexStorage3D(GL_TEXTURE_2D_ARRAY, 1, GL_RGBA8, g.w, g.h, 3);
        glTexSubImage3D(GL_TEXTURE_2D_ARRAY, 0, 0, 0, 0, g.w, g.h, 3, GL_RGBA, GL_UNSIGNED_BYTE, g.field.data());
        filter(GL_TEXTURE_2D_ARRAY, GL_LINEAR, GL_LINEAR, GL_CLAMP_TO_EDGE);
        if (!g.trees.empty()) {
            glGenTextures(1, &g.treeTex);
            bind(Trees, g.treeTex);
            const int rows = static_cast<int>(g.rooted.size() / (256 * 36));
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA32F, 256 * 9, rows);
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 256 * 9, rows, GL_RGBA, GL_FLOAT, g.rooted.data());
            filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_CLAMP_TO_EDGE);
        }
        a.cost += g.tufts.size() + g.field.size() + g.rooted.size() * 4;
        g.tufts = Bytes();
        g.field = Bytes();
        g.rooted = {};
    }

    static void freeAsset(Asset& a) {
        if (a.mesh.vbo) glDeleteBuffers(1, &a.mesh.vbo);
        if (a.mesh.ibo) glDeleteBuffers(1, &a.mesh.ibo);
        for (GLuint t : a.textures) if (t) glDeleteTextures(1, &t);
        if (Plants* g = a.plants.get()) {
            if (g->tuftBuffer) glDeleteBuffers(1, &g->tuftBuffer);
            if (g->fieldTex) glDeleteTextures(1, &g->fieldTex);
            if (g->treeTex) glDeleteTextures(1, &g->treeTex);
        }
    }

    void evict() {
        constexpr size_t kBudget = 512u << 20;
        size_t total = 0;
        for (const auto& a : assets) total += a.second->cost;
        while (total > kBudget) {
            auto oldest = assets.end();
            for (auto it = assets.begin(); it != assets.end(); ++it)
                if (it->second->state == Asset::Ready && it->second->used < last - 2 &&
                    (oldest == assets.end() || it->second->used < oldest->second->used))
                    oldest = it;
            if (oldest == assets.end()) return;
            total -= oldest->second->cost;
            freeAsset(*oldest->second);
            assets.erase(oldest);
        }
    }

    // ----------------------------------------------------- state of the game

    bool update(const GbaMemory& memory) {
        if (!pack) return false;
        const double t = now() - clock0;
        step = static_cast<float>(std::clamp(t - last, 0.0, 0.1));
        last = t;
        time = static_cast<float>(std::fmod(t, 4096.0));

        FieldState s = readField(memory);
        if (!initGL()) {
            fresh = s.valid && !glFailed;
            return false;
        }
        uploadShared();
        uploadAssets(showing ? (8u << 20) : (64u << 20));
        if (!s.valid) {
            // Transitions drop out of the field for a moment. Keep everything loaded.
            fresh = showing = false;
            poses.clear();
            return false;
        }
        if (map >= 0 && s.map != map && showing && held < 2) {
            // At the border of a map its number can change one frame before the coordinates.
            for (const Place& p : plan.places) {
                if (p.id != s.map) continue;
                const V2 expected = position - p.at;
                if (length(expected - V2{s.player.x, s.player.z}) > 3) {
                    ++held;
                    return true;
                }
            }
        }
        held = 0;
        if (s.map != map) {
            V2 moved{};
            bool connected = false;
            for (const Place& p : plan.places)
                if (p.id == s.map) { moved = p.at; connected = true; }
            if (connected && showing) {
                // The same land, counted from another corner.
                anchor = anchor + moved;
                for (auto& k : tracks) k.at = k.at - moved;
                lastTrack = lastTrack - moved;
                position = position - moved;
                std::map<int, Pose> kept;
                if (poses.count(255)) {
                    kept[255] = poses[255];
                    kept[255].at = kept[255].at - moved;
                }
                poses.swap(kept);
            } else {
                poses.clear();
                windStarted = false;
                for (auto& k : tracks) k.strength = 0;
            }
            map = s.map;
        }
        followPlan(map);
        request();
        evict();

        state = std::move(s);
        position = {state.player.x, state.player.z};
        windows = readWindows(memory, windowMask);
        follow(state.player);
        for (const Actor& a : state.actors) follow(a);
        for (auto it = poses.begin(); it != poses.end();) {
            if (!it->second.seen) it = poses.erase(it);
            else { it->second.seen = false; ++it; }
        }
        readSprites(memory);
        followMarks(memory);
        fresh = true;

        const AssetPtr here = have("r:" + fileOf(map));
        const bool can = texturesReady && here &&
                         (map == kTown || (here->width == state.width && here->height == state.height)) &&
                         person(state.player.graphic, true);
        if (!can) showing = false;
        else if (!showing) {
            showing = true;
            shadowSpan = {};
        }
        return can;
    }

    void follow(const Actor& a) {
        const bool known = poses.count(a.id) > 0;
        Pose& p = poses[a.id];
        const V2 at{a.x, a.z};
        static const float angles[] = {0, 0, 3.14159265f, -1.57079633f, 1.57079633f};
        const float face = angles[a.face >= 1 && a.face <= 4 ? a.face : 1];
        if (!known || p.graphic != a.graphic) {
            const Pose old = p;
            p = Pose();
            p.yaw = known ? old.yaw : face;
            p.at = at;
            p.graphic = a.graphic;
        }
        const V2 d = at - p.at;
        const float r = length(d);
        const bool moving = r > 0.0001f && r < 0.8f;
        const float goal = moving && a.id == 255 ? std::atan2(d.x, d.y) : face;
        const float off = std::atan2(std::sin(goal - p.yaw), std::cos(goal - p.yaw));
        p.yaw += off * 0.48f;
        if (moving) p.phase += r * 4.38f / 0.84f;
        p.weight += ((moving ? 1.f : 0.f) - p.weight) * (moving ? 0.36f : 0.2f);
        p.at = at;
        const bool leap = a.action >= 12 && a.action <= 15;
        const float arc = leap ? std::sin(3.14159265f * std::clamp(a.progress, 0.f, 1.f)) * 0.55f : 0.f;
        float ground = groundAt(at);
        if (leap) {   // from the upper edge to where the feet will land
            static const V2 ways[] = {{0, 1}, {0, -1}, {-1, 0}, {1, 0}};
            const V2 way = ways[a.action - 12];
            const float k = std::clamp(a.progress, 0.f, 1.f);
            const float from = groundAt(at - way * (2 * k)), to = groundAt(at + way * (2 * (1 - k)));
            ground = from + (to - from) * k;
        }
        p.lift = arc + ground;
        p.seen = true;

        if (a.id == 255) {
            for (auto& k : tracks) k.strength = std::max(0.f, k.strength - step * 0.7f);
            if (length(at - lastTrack) > 0.34f) {
                tracks[nextTrack] = {at, 0.95f};
                nextTrack = (nextTrack + 1) % 8;
                lastTrack = at;
            }
        }
    }

    float groundAt(V2 p) {
        for (const Place& q : plan.places) {
            const auto it = assets.find("r:" + fileOf(q.id));
            if (it == assets.end() || it->second->state != Asset::Ready || !it->second->reliefRate) continue;
            const V2 l = p - q.at;
            if (l.x > -0.5f && l.y > -0.5f && l.x < it->second->width - 0.5f && l.y < it->second->height - 0.5f)
                return it->second->ground(l);
        }
        return 0;
    }

    // The model for a graphic of the game; null while it loads or if there is none.
    AssetPtr person(int graphic, bool urgent = false) {
        if (const char* prop = propOf(graphic)) {
            want(std::string("o:") + prop, 0, urgent);
            return have(std::string("o:") + prop);
        }
        for (int g : {graphic, costumeOf(graphic)}) {
            if (g < 0) continue;
            const std::string key = "p:" + std::to_string(g);
            const auto it = assets.find(key);
            if (it != assets.end() && it->second->state == Asset::Failed) continue;
            if (it == assets.end() && !pack->has("humans/" + std::to_string(g) + "/scene.json")) {
                AssetPtr none = std::make_shared<Asset>();
                none->state = Asset::Failed;
                assets[key] = none;
                continue;
            }
            want(key, 0, urgent);
            return have(key);
        }
        return nullptr;
    }
    bool modelled(int graphic) {
        if (propOf(graphic)) return true;
        for (int g : {graphic, costumeOf(graphic)}) {
            if (g < 0) continue;
            const auto it = assets.find("p:" + std::to_string(g));
            if (it == assets.end() || it->second->state != Asset::Failed) return true;
        }
        return false;
    }

    struct Flat { V2 at; float lift; int width, height; GLuint tex; };
    std::vector<Flat> flats;
    void readSprites(const GbaMemory& memory) {
        flats.clear();
        for (const Actor& a : state.actors) {
            person(a.graphic);
            if (a.sprite < 0 || modelled(a.graphic)) continue;
            SpriteImage img;
            if (!readSprite(memory, a.sprite, img)) continue;
            GLuint& t = spriteTex[a.id & 63];
            if (!t) glGenTextures(1, &t);
            bind(Paint, t);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            glTexImage2D(GL_TEXTURE_2D, 0, GL_SRGB8_ALPHA8, img.width, img.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, img.rgba.data());
            filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_CLAMP_TO_EDGE);
            flats.push_back({{a.x, a.z}, groundAt({a.x, a.z}), img.width, img.height, t});
        }
    }

    // ------------------------------------------ encounter grass and ledges
    struct Marks {
        std::vector<GroundMark> tiles;
        GLuint buffer = 0;
        int count = 0;
        bool known = false, built = false;
        double looked = -10;
    };
    std::map<int, Marks> marks;

    void followMarks(const GbaMemory& memory) {
        for (auto it = marks.begin(); it != marks.end();) {
            bool near = false;
            for (const Place& p : plan.places) near = near || p.id == it->first;
            if (near) { ++it; continue; }
            if (it->second.buffer) glDeleteBuffers(1, &it->second.buffer);
            it = marks.erase(it);
        }
        int built = 0;
        for (const Place& p : plan.places) {
            if (!p.near && p.id != map) continue;
            const AssetPtr land = have("r:" + fileOf(p.id));
            if (!land || land->indoor) continue;
            Marks& k = marks[p.id];
            const bool here = p.id == map;
            // Grass can be cut, so look again now and then.
            if (!k.known || (here && clockNow() - k.looked > 0.7)) {
                std::vector<GroundMark> tiles;
                k.looked = clockNow();
                if (readMarks(memory, p.id, here, tiles) || !k.known) {
                    const bool same = k.known && tiles.size() == k.tiles.size() &&
                        std::equal(tiles.begin(), tiles.end(), k.tiles.begin(), [](const GroundMark& a, const GroundMark& b) {
                            return a.kind == b.kind && a.x == b.x && a.z == b.z;
                        });
                    if (!same) {
                        k.tiles.swap(tiles);
                        k.built = false;
                    }
                }
                k.known = true;
            }
            if (!k.built && built++ == 0) buildMarks(k, *land);
        }
    }
    double clockNow() const { return now() - clock0; }

    struct MarkPoint { float a[4], b[4], c[4]; };
    static void buildMarks(Marks& k, const Asset& land) {
        std::vector<MarkPoint> out;
        auto tri = [&](const MarkPoint& a, const MarkPoint& b, const MarkPoint& c) {
            out.push_back(a);
            out.push_back(b);
            out.push_back(c);
        };
        auto shade = [](V3 c, float f) { return c * f; };
        for (const GroundMark& t : k.tiles) {
            const int seed = t.x * 31 + t.z * 977;
            if (t.kind != GroundMark::Ledge) {
                const bool tall = t.kind == GroundMark::LongGrass;
                // Two rows of fans, as in the tile of the original game.
                for (int fan = 0; fan < 9; ++fan) {
                    const float fx = t.x + (fan % 3 - 1) * 0.33f + 0.12f * (lattice(seed, fan, 1) - 0.5f) + (fan / 3 % 2 ? 0.07f : -0.07f);
                    const float fz = t.z + (fan / 3 - 1) * 0.33f + 0.12f * (lattice(seed, fan, 2) - 0.5f);
                    const float ground = land.ground({fx, fz}), turn = 6.2832f * lattice(seed, fan, 3);
                    const float size = (tall ? 1.15f : 0.84f) * (0.86f + 0.28f * lattice(seed, fan, 4));
                    for (int b = 0; b < 6; ++b) {
                        const float way = turn + b * 1.0472f + 0.4f * lattice(seed + b, fan, 5), lean = b == 0 ? 0.03f : 0.17f + 0.13f * lattice(seed + b, fan, 6);
                        const float high = size * (b == 0 ? 1.f : 0.72f + 0.25f * lattice(seed + b, fan, 7)), wide = 0.062f;
                        const V2 go{std::cos(way), std::sin(way)};
                        // Broad blades that face the camera, which always looks north.
                        const V2 side{1, 0};
                        const V3 foot{0.010f, 0.085f, 0.060f}, body{0.018f, 0.235f, 0.120f}, tip{0.330f, 0.640f, 0.190f};
                        auto at = [&](float u, float s) {
                            const float w = wide * (u < 0.5f ? 0.75f + 0.5f * u : 2.f * (1 - u)) * s;
                            const float d = lean * u * u;
                            const V3 c = u < 0.55f ? foot + (body + foot * -1.f) * (u / 0.55f) : body + (tip + body * -1.f) * ((u - 0.55f) / 0.45f);
                            return MarkPoint{{fx + go.x * (0.05f + d) + side.x * w, ground + high * u, fz + go.y * (0.05f + d) + side.y * w, std::max(u, 0.001f)},
                                             {go.x * 0.3f, 0.9f, go.y * 0.3f, ground}, {c.x, c.y, c.z, 0}};
                        };
                        const MarkPoint p[] = {at(0, -1), at(0, 1), at(0.5f, -1), at(0.5f, 1), at(1, 0)};
                        tri(p[0], p[1], p[2]);
                        tri(p[2], p[1], p[3]);
                        tri(p[2], p[3], p[4]);
                    }
                }
                continue;
            }
            // A kerb of pale stones on a face of bare earth, along the edge one hops down from.
            V2 down{static_cast<float>(t.dx), static_cast<float>(t.dz)};
            const float n = length(down);
            down = down * (1 / n);
            const V2 along{-down.y, down.x};
            const V2 middle{static_cast<float>(t.x), static_cast<float>(t.z)};
            const float reach = n > 1.1f ? 0.72f : 0.5f;
            const float upper = land.ground(middle - down * 0.42f);
            constexpr int kStones = 3;
            for (int i = 0; i < kStones; ++i) {
                const float l = lattice(seed, i, 11), from = -reach + 2 * reach * i / kStones + 0.012f, to = -reach + 2 * reach * (i + 1) / kStones - 0.012f;
                const float rise = 0.38f + 0.06f * l, out1 = 0.03f * (lattice(seed, i, 12) - 0.5f);
                // Cross-section, from the upper ground over the stone to the lower ground.
                struct Rib { float d, y; V3 c; };
                const V3 stone = shade({0.86f, 0.70f, 0.47f}, 0.9f + 0.2f * l), edge = shade(stone, 0.72f), earth{0.33f, 0.155f, 0.070f}, deep{0.145f, 0.062f, 0.040f};
                const float low = land.ground(middle + down * 0.46f);
                const float top = std::max(upper, low) + rise;
                const Rib ribs[] = {{-0.16f, std::min(upper, low) - 0.05f, edge}, {-0.15f, top - 0.05f, stone}, {-0.09f, top, stone}, {0.06f + out1, top, stone},
                                    {0.12f + out1, top - 0.05f, stone}, {0.13f + out1, top - 0.14f, edge}, {0.10f, top - 0.15f, deep}, {0.17f, low + 0.08f, earth}, {0.27f, low - 0.05f, deep}};
                constexpr int kRibs = sizeof(ribs) / sizeof(*ribs);
                auto put = [&](int rib, float s, V3 normal) {
                    const float inset = rib >= 1 && rib <= 4 ? 0.012f : 0;
                    const float a = s < 0 ? from + inset : to - inset;
                    const V2 w = middle + along * a + down * ribs[rib].d;
                    return MarkPoint{{w.x, ribs[rib].y, w.y, 0}, {normal.x, normal.y, normal.z, 0}, {ribs[rib].c.x, ribs[rib].c.y, ribs[rib].c.z, 0}};
                };
                for (int r = 0; r + 1 < kRibs; ++r) {
                    const float dd = ribs[r + 1].d - ribs[r].d, dy = ribs[r + 1].y - ribs[r].y;
                    V3 normal{-dy * down.x, dd, -dy * down.y};
                    normal = normal * (1 / std::max(1e-4f, length(normal)));
                    tri(put(r, -1, normal), put(r, 1, normal), put(r + 1, -1, normal));
                    tri(put(r + 1, -1, normal), put(r, 1, normal), put(r + 1, 1, normal));
                }
                for (float s : {-1.f, 1.f}) {   // the ends of a stone
                    const V3 normal{along.x * s, 0, along.y * s};
                    for (int r = 1; r + 1 < kRibs; ++r) tri(put(0, s, normal), put(r, s, normal), put(r + 1, s, normal));
                }
            }
        }
        if (!k.buffer) glGenBuffers(1, &k.buffer);
        glBindBuffer(GL_ARRAY_BUFFER, k.buffer);
        glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(out.size() * sizeof(MarkPoint)), out.data(), GL_STATIC_DRAW);
        k.count = static_cast<int>(out.size());
        k.built = true;
    }

    void drawMarks() {
        if (!mark.id) return;
        bool begun = false;
        for (const Place& p : plan.places) {
            const auto it = marks.find(p.id);
            if (it == marks.end() || !it->second.built || !it->second.count) continue;
            if (!begun) {
                begun = true;
                glUseProgram(mark.id);
                attributes(3);
            }
            glBindBuffer(GL_ARRAY_BUFFER, it->second.buffer);
            for (int i = 0; i < 3; ++i) glVertexAttribPointer(i, 4, GL_FLOAT, GL_FALSE, sizeof(MarkPoint), offset(16 * i));
            glUniform2f(mark.at("uSeat"), p.at.x, p.at.y);
            glDrawArrays(GL_TRIANGLES, 0, it->second.count);
            ++draws;
        }
    }

    // ---------------------------------------------------------------- wind

    static float lattice(int i, int j, int k) {
        uint32_t h = uint32_t(i) * 73856093u ^ uint32_t(j) * 19349663u ^ uint32_t(k) * 83492791u;
        h ^= h >> 15; h *= 0x2c1b3c6du; h ^= h >> 12; h *= 0x297a2d39u; h ^= h >> 15;
        return static_cast<float>(h >> 8) / 16777216.f;
    }
    static float noise(float x, float y, int k) {
        const float i = std::floor(x), j = std::floor(y);
        float u = x - i, v = y - j;
        u = u * u * (3 - 2 * u);
        v = v * v * (3 - 2 * v);
        const int a = static_cast<int>(i), b = static_cast<int>(j);
        return (lattice(a, b, k) * (1 - u) + lattice(a + 1, b, k) * u) * (1 - v) +
               (lattice(a, b + 1, k) * (1 - u) + lattice(a + 1, b + 1, k) * u) * v;
    }
    static V2 gust(V2 p, float t) {
        constexpr float U = 3.6f;
        const float c = p.x * kWindWay.y - p.y * kWindWay.x;
        const float a = dot(p, kWindWay) + 3.4f * (noise(c * 0.21f, t * 0.05f + 3, 91) - 0.5f);
        const float s = a - U * t;
        const int k = static_cast<int>(std::floor(s / 18));
        float g = 0;
        for (int n = k - 1; n <= k + 1; ++n) {
            const float w = 3 + 3 * lattice(n, 1, 92), q = s - (n + 0.5f + 0.5f * (lattice(n, 2, 92) - 0.5f)) * 18;
            const float e = q / ((q > 0 ? 0.30f : 0.80f) * w);
            if (e * e > 12) continue;
            g = std::max(g, std::exp(-e * e) * (0.50f + 0.60f * lattice(n, 3, 92)) *
                                (0.35f + 0.65f * smooth(0.25f, 0.60f, noise(c * 0.17f + n * 7.3f, n * 3.1f, 93))));
        }
        g *= 0.62f + 0.70f * noise((a - U * 0.94f * t) * 0.62f, c * 1.05f, 94);
        const float calm = 0.05f + 0.22f * noise((a - 1.3f * t) * 0.33f, c * 0.45f + t * 0.13f, 95);
        const float side = noise((a - 2.2f * t) * 0.5f, c * 0.6f + t * 0.21f, 96) - 0.5f;
        const float push = std::min(1.f, g + calm), across = side * (0.22f + 0.75f * g);
        return {kWindWay.x * push - kWindWay.y * across, kWindWay.y * push + kWindWay.x * across};
    }

    // Every cell is a spring that the gusts pull on. Grass answers soon, crowns late.
    void stepWind() {
        constexpr int n = kWindCells;
        if (wind.size() != n * n) { wind.assign(n * n, Gust()); windStarted = false; }
        const V2 at = position + anchor + V2{0, -5};
        const int bx = static_cast<int>(std::floor(at.x / kWindCell)) - n / 2, by = static_cast<int>(std::floor(at.y / kWindCell)) - n / 2;
        const int steps = std::clamp(static_cast<int>(std::ceil(step * 120)), 1, 6);
        const float h = std::min(step, 0.05f) / steps;
        constexpr float w = 2 * 3.14159265f * 1.25f, k = 2 * 3.14159265f * 0.42f;
        std::vector<float> px(n * n * 4);
        for (int j = by; j < by + n; ++j)
            for (int i = bx; i < bx + n; ++i) {
                const int slot = ((j % n + n) % n) * n + (i % n + n) % n;
                Gust& g = wind[slot];
                const V2 force = gust({(i + 0.5f) * kWindCell, (j + 0.5f) * kWindCell}, time);
                const bool entered = !windStarted || i < windBase[0] || i >= windBase[0] + n || j < windBase[1] || j >= windBase[1] + n;
                if (entered) g = {force, {}, force, {}};
                for (int s = 0; s < steps; ++s) {
                    g.lowSpeed = g.lowSpeed + ((force - g.low) * (w * w) - g.lowSpeed * (2 * 0.33f * w)) * h;
                    g.low = g.low + g.lowSpeed * h;
                    g.crownSpeed = g.crownSpeed + ((force - g.crown) * (k * k) - g.crownSpeed * (2 * 0.24f * k)) * h;
                    g.crown = g.crown + g.crownSpeed * h;
                }
                float* o = &px[slot * 4];
                o[0] = g.low.x; o[1] = g.low.y; o[2] = g.crown.x; o[3] = g.crown.y;
            }
        windBase[0] = bx;
        windBase[1] = by;
        windStarted = true;
        bind(WindMap, windTex);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, n, n, GL_RGBA, GL_FLOAT, px.data());
    }

    // ------------------------------------------------------------- drawing

    struct FrameData {
        float clip[16], sun[16];
        V4 player, eye, contacts[4], air, window, tracks[8];
    };
    static_assert(sizeof(FrameData) == 128 + 16 * 16, "std140 layout");
    struct Camera { Mat clip, sun; V3 eye; };

    Camera aim(const Asset& here, float aspect) {
        V2 pos = position;
        auto lane = [&](float x, float y, float width) {
            return (1 - smooth(width, width + 3.55f, std::fabs(pos.x - x))) * (1 - smooth(0.25f, 4.8f, std::fabs(pos.y - y)));
        };
        // Look down more steeply beside a house, so it can't hide the player.
        float blocking = here.indoor ? 0.57f : 0.f;
        for (const V2& d : here.doors) blocking = std::max(blocking, lane(d.x, d.y - 3.1f, 2.3f));
        const float tilt = 0.76f + 0.326f * blocking;
        const float scale = std::sqrt(std::clamp(1.05f / aspect, 0.97f, 2.22f));
        const float radius = (here.indoor ? 11.9f : 13.6f) * scale;
        float offset = std::clamp(((here.width * 0.5f - 0.5f) - pos.x) * 0.11f, -0.78f, 0.78f) * std::min(1.f, aspect);
        for (const Link& l : here.links) {   // no jerk at the border to the next map
            if (l.at.x < 0 && l.at.y == 0) offset *= smooth(0, 5, pos.x);
            if (l.at.x > 0 && l.at.y == 0) offset *= smooth(0, 5, here.width - 1 - pos.x);
        }
        const V3 target{pos.x + offset, 0.96f, pos.y - 0.64f};
        Camera c;
        c.eye = target + V3{0, radius * std::sin(tilt), radius * std::cos(tilt)};
        const float t = 1 / (0.38f * scale);
        constexpr float near = 0.5f, far = 250;
        const Mat proj{{{t / aspect, 0, 0, 0}, {0, t, 0, 0},
                        {0, 0, -(far + near) / (far - near), -2 * far * near / (far - near)}, {0, 0, -1, 0}}};
        const Basis b = facing(c.eye, target);
        c.clip = proj * lookAt(c.eye, b);

        // Fit the shadow map around what the camera sees of the ground.
        const V3 toSun{32.4f, 20, 8.6f};
        const Basis s = facing(toSun, {});
        V2 low{1e9f, 1e9f}, high{-1e9f, -1e9f};
        for (int i = 0; i < 4; ++i) {
            const V3 ray = normalize(b.x * ((i & 1 ? 1 : -1) * aspect / t) + b.y * ((i & 2 ? 1 : -1) / t) - b.z);
            for (float level : {5.f, -1.f}) {
                const float reach = ray.y < -0.05f ? std::clamp((level - c.eye.y) / ray.y, 0.f, 60.f) : 60.f;
                const V3 p = c.eye + ray * reach - toSun;
                const V2 q{dot(s.x, p), dot(s.y, p)};
                low = {std::min(low.x, q.x), std::min(low.y, q.y)};
                high = {std::max(high.x, q.x), std::max(high.y, q.y)};
            }
        }
        const V3 hero = V3{std::round(pos.x), 0, std::round(pos.y) - 2} - toSun;
        const float h3[2] = {dot(s.x, hero), dot(s.y, hero)}, depth = std::round(dot(s.z, hero) / 4) * 4;
        const float lo[2] = {low.x, low.y}, hi[2] = {high.x, high.y}, limit[2] = {38, 33};
        float middle[2], span[2] = {shadowSpan.x, shadowSpan.y};
        for (int i = 0; i < 2; ++i) {
            const float need = hi[i] - lo[i] + 1.2f;
            middle[i] = (lo[i] + hi[i]) / 2;
            if (need > span[i] || need < span[i] - 3) span[i] = std::min(limit[i], std::ceil(need / 1.5f) * 1.5f);
            if (need > limit[i]) middle[i] = std::min(hi[i] - limit[i] / 2, std::max(lo[i] + limit[i] / 2, h3[i]));
            const float texel = span[i] / kShadowSize, hop = std::max(1.f, std::floor(1 / texel)) * texel;
            middle[i] = std::round(middle[i] / hop) * hop;   // whole texels, so edges don't crawl
        }
        shadowSpan = {span[0], span[1]};
        // Depth runs from -1 to 1 over 72 tiles.
        const float l = length(toSun);
        const Mat ortho{{{2 / span[0], 0, 0, -2 * middle[0] / span[0]}, {0, 2 / span[1], 0, -2 * middle[1] / span[1]},
                         {0, 0, -2 / 72.f, 2 * (depth + l) / 72.f - 1}, {0, 0, 0, 1}}};
        c.sun = ortho * lookAt(toSun, s);
        return c;
    }

    void target(int w, int h) {
        if (w == targetW && h == targetH) return;
        dropTarget();
        targetW = w;
        targetH = h;
        GLint most = 0;
        glGetIntegerv(GL_MAX_SAMPLES, &most);
        samples = std::min(4, static_cast<int>(most));
        glGenRenderbuffers(1, &msColor);
        glBindRenderbuffer(GL_RENDERBUFFER, msColor);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_SRGB8_ALPHA8, w, h);
        glGenRenderbuffers(1, &msDepth);
        glBindRenderbuffer(GL_RENDERBUFFER, msDepth);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH_COMPONENT24, w, h);
        glGenFramebuffers(1, &msFbo);
        glBindFramebuffer(GL_FRAMEBUFFER, msFbo);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, msColor);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, msDepth);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) LOGE("Enhanced: incomplete target");
        glGenTextures(1, &outTex);
        bind(ImageUnit, outTex);
        glTexStorage2D(GL_TEXTURE_2D, 1, GL_SRGB8_ALPHA8, w, h);
        filter(GL_TEXTURE_2D, GL_LINEAR, GL_LINEAR, GL_CLAMP_TO_EDGE);
        glGenFramebuffers(1, &outFbo);
        glBindFramebuffer(GL_FRAMEBUFFER, outFbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, outTex, 0);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) LOGE("Enhanced: incomplete copy");
    }
    void dropTarget() {
        if (msFbo) glDeleteFramebuffers(1, &msFbo);
        if (outFbo) glDeleteFramebuffers(1, &outFbo);
        if (msColor) glDeleteRenderbuffers(1, &msColor);
        if (msDepth) glDeleteRenderbuffers(1, &msDepth);
        if (outTex) glDeleteTextures(1, &outTex);
        msFbo = outFbo = msColor = msDepth = outTex = 0;
        targetW = targetH = 0;
    }

    static const void* offset(size_t n) { return reinterpret_cast<const void*>(n); }
    static void attributes(int count) {   // the first `count` arrays, one value a vertex
        for (int i = 0; i < 8; ++i) {
            if (i < count) glEnableVertexAttribArray(i);
            else glDisableVertexAttribArray(i);
            glVertexAttribDivisor(i, 0);
        }
    }
    static void meshAt(GLuint vbo, size_t a, size_t b, bool person) {
        glBindBuffer(GL_ARRAY_BUFFER, vbo);
        glVertexAttribPointer(0, 3, GL_SHORT, GL_FALSE, kVertex, offset(a));
        glVertexAttribPointer(1, 2, GL_SHORT, GL_FALSE, kVertex, offset(a + 6));
        glVertexAttribPointer(2, 4, GL_UNSIGNED_BYTE, GL_FALSE, kVertex, offset(a + 10));
        glVertexAttribPointer(3, 4, GL_UNSIGNED_BYTE, GL_FALSE, kVertex, offset(a + 14));
        glVertexAttribPointer(4, 1, GL_UNSIGNED_SHORT, GL_FALSE, kVertex, offset(a + 18));
        if (person) {
            glVertexAttribPointer(5, 3, GL_SHORT, GL_FALSE, kVertex, offset(b));
            glVertexAttribPointer(6, 4, GL_UNSIGNED_BYTE, GL_FALSE, kVertex, offset(b + 10));
        }
    }

    struct Part { AssetPtr map; V2 at; bool full; };

    void drawChunks(const Part& part, const Planes& planes, bool casting) {
        const Asset& a = *part.map;
        const bool town = a.id == kTown && part.full;
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, a.mesh.ibo);
        Program* now = nullptr;
        size_t vertexAt = SIZE_MAX;
        int tex = -1;
        for (const Chunk& c : a.chunks) {
            const int m = c.material;
            if (casting && (m == 1 || m == 6 || m == 7 || m == 48 || m == 49)) continue;
            const float x = part.at.x + c.x, z = part.at.y + c.z;
            if (!planes.sees(x, z, c.radius + 0.3f, -1, c.top + 0.2f)) continue;
            Program* p = casting ? &cast : c.soil ? &soil : m == 48 || m == 49 ? &water : m >= 44 && m <= 46 ? &nature : &field;
            if (p != now) {
                now = p;
                glUseProgram(p->id);
                tex = -1;
                if (p == &soil) {
                    const V4& r = a.plants->rect;
                    bind(Field, a.plants->fieldTex, GL_TEXTURE_2D_ARRAY);
                    glUniform4f(p->at("uSeat"), part.at.x, part.at.y, 0, town ? 1 : 0);
                    glUniform4f(p->at("uRect"), r.x, r.y, r.z, r.w);
                } else if (p == &water) {
                    glUniform2f(p->at("uHome"), a.home.x - part.at.x, a.home.y - part.at.y);
                } else if (p == &field) {
                    glUniform4f(p->at("uPlace"), part.at.x, part.at.y, town ? 1 : 0, 0);
                }
            }
            if ((p == &field || p == &cast) && c.tex != tex) {
                tex = c.tex;
                bind(Paint, tex > 0 && tex < static_cast<int>(townTex.size()) && townTex[tex] ? townTex[tex] : white);
            }
            if (c.vertex != vertexAt) {
                vertexAt = c.vertex;
                meshAt(a.mesh.vbo, c.vertex, 0, false);
            }
            glUniform4f(p->at("uPose"), part.at.x + c.px, part.at.y + c.pz, c.yaw, 0);
            glUniform4f(p->at("uMotion"), c.y, c.scale, 0, 0);
            glUniform4i(p->at("uKind"), m, c.tex > 0 ? 1 : 0, 0, casting ? 1 : 0);
            if (p == &field) glUniform1i(p->at("uLook"), c.look);
            glDrawElements(GL_TRIANGLES, static_cast<GLsizei>(c.count), c.wide ? GL_UNSIGNED_INT : GL_UNSIGNED_SHORT, offset(c.start));
            ++draws;
        }
    }

    void drawPeople(const Planes& planes, bool casting) {
        Program& p = casting ? cast : field;
        glUseProgram(p.id);
        attributes(7);
        if (!casting) {
            glUniform4f(p.at("uPlace"), 0, 0, 0, 0);
            glUniform1i(p.at("uLook"), 0);
        }
        for (const auto& it : poses) {
            const Pose& pose = it.second;
            if (!planes.sees(pose.at.x, pose.at.y, 0.9f, -0.2f, 2.2f + pose.lift)) continue;
            const AssetPtr a = person(pose.graphic);
            if (!a) continue;
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, a->mesh.ibo);
            for (const Asset::Part& part : a->parts) {
                size_t from = part.vertex, to = part.vertex;
                float blend = 0;
                if (part.poses > 2) {
                    // Pose 0 stands. The others are one cycle of two steps.
                    const int n = part.poses - 1;
                    const float cycle = pose.phase / 6.2831853f, at = (cycle - std::floor(cycle)) * n;
                    const int k = static_cast<int>(at) % n;
                    if (pose.weight < 0.97f) {
                        to += size_t(part.stride) * (1 + static_cast<int>(std::lround(at)) % n);
                        blend = pose.weight;
                    } else {
                        from += size_t(part.stride) * (1 + k);
                        to += size_t(part.stride) * (1 + (k + 1) % n);
                        blend = at - std::floor(at);
                    }
                }
                const GLuint t = part.tex > 0 && part.tex < static_cast<int>(a->textures.size()) ? a->textures[part.tex] : 0;
                bind(Paint, t ? t : white);
                meshAt(a->mesh.vbo, from, to, true);
                const bool thing = propOf(pose.graphic) != nullptr;
                glUniform4f(p.at("uPose"), pose.at.x, pose.at.y, thing ? 0 : pose.yaw, blend);
                glUniform4f(p.at("uMotion"), pose.lift, 1, thing ? 0 : 1 - pose.weight, 0);
                glUniform4i(p.at("uKind"), part.material, t ? 1 : 0, 1 + (it.first & 255), casting ? 1 : 0);
                glDrawElements(GL_TRIANGLES, static_cast<GLsizei>(part.count), GL_UNSIGNED_INT, offset(part.start));
                ++draws;
            }
        }
        attributes(5);
    }

    void drawPlants(const Part& part, const Planes& planes, V3 eye, bool casting) {
        const Plants* g = part.map->plants.get();
        if (!g || !part.full || !kit.buffer) return;
        const V4 rect = g->rect;
        const V2 from = V2{eye.x, eye.z} - part.at;
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, kit.buffer);
        if (!casting) {
            std::vector<const Plants::Cell*> cells;
            for (const auto& c : g->cells)
                if (planes.sees(c.x + part.at.x, c.z + part.at.y, 2.7f, c.low, c.high)) cells.push_back(&c);
            // Near things first; they hide the rest.
            std::sort(cells.begin(), cells.end(), [&](auto* a, auto* b) {
                const V2 p = V2{a->x, a->z} - from, q = V2{b->x, b->z} - from;
                return dot(p, p) < dot(q, q);
            });
            glUseProgram(tuft.id);
            glUniform4f(tuft.at("uSeat"), part.at.x, part.at.y, 0, 0);
            glUniform4f(tuft.at("uRect"), rect.x, rect.y, rect.z, rect.w);
            glUniform4f(tuft.at("uMore"), 0, 0, share, 0);
            attributes(8);
            for (int i = 3; i < 8; ++i) glVertexAttribDivisor(i, 1);
            int kind = -1;
            for (const auto* c : cells) {
                if (kind != c->kind) {
                    kind = c->kind;
                    glBindBuffer(GL_ARRAY_BUFFER, kit.buffer);
                    for (int i = 0; i < 3; ++i)
                        glVertexAttribPointer(i, 4, GL_FLOAT, GL_FALSE, 48, offset(kit.grassVertices[kind] + 16 * i));
                    glBindBuffer(GL_ARRAY_BUFFER, g->tuftBuffer);
                }
                const float near = std::max(0.f, length(eye - V3{c->x + part.at.x, 0, c->z + part.at.y}) - 3.2f);
                const int level = near < 13 ? 0 : near < 25 ? 1 : 2, each = level == 0 ? 5 : level == 1 ? 3 : 1;
                const float keep = share * (1 - 0.45f * smooth(13, 24, near) - 0.31f * smooth(24, 38, near));
                const int strokes = std::clamp(static_cast<int>(std::ceil(kit.blades * keep)), 1, kit.blades);
                const size_t first = static_cast<size_t>(c->first) * 24;
                glVertexAttribPointer(3, 4, GL_UNSIGNED_SHORT, GL_FALSE, 24, offset(first));
                for (int i = 0; i < 4; ++i)
                    glVertexAttribPointer(4 + i, 4, GL_UNSIGNED_BYTE, GL_FALSE, 24, offset(first + 8 + 4 * i));
                glDrawElementsInstanced(GL_TRIANGLES, strokes * each * 3, GL_UNSIGNED_SHORT, offset(kit.grassIndices[level]), c->count);
                drawn += int64_t(strokes) * each * c->count;
                ++draws;
            }
            for (int i = 3; i < 8; ++i) glVertexAttribDivisor(i, 0);
        }
        if (g->trees.empty()) { attributes(5); return; }

        Program& p = casting ? leafCast : leaf;
        glUseProgram(p.id);
        bind(Trees, g->treeTex);
        glUniform4f(p.at("uSeat"), part.at.x, part.at.y, 0, 0);
        glUniform1i(p.at("uCasting"), casting ? 1 : 0);
        attributes(5);
        glVertexAttribDivisor(4, 1);
        const float north = -0.5f, south = part.map->height + 0.2f;
        auto crownKeep = [&](float q) {
            return std::clamp(share * (1 - 0.38f * smooth(8, 15, q) - 0.42f * smooth(16, 27, q) - 0.13f * smooth(27, 42, q)), 0.03f, 1.f);
        };
        static const int triangles[] = {5, 4, 2};
        for (size_t k = 0; k < kit.kinds.size(); ++k) {
            const PlantKit::Kind& kind = kit.kinds[k];
            std::vector<uint16_t> lists[6];   // near, middle, far; the same for crowns that may open
            float most[6] = {};
            for (size_t i = 0; i < g->trees.size(); ++i) {
                const Plants::Tree& t = g->trees[i];
                if (t.kind != static_cast<int>(k) || (part.map->id != kTown && (t.at.z < north || t.at.z > south))) continue;
                const float x = t.at.x + part.at.x, z = t.at.z + part.at.y;
                if (!planes.sees(x, z, 3.4f * t.size, t.at.y, t.at.y + 5.2f * t.size)) continue;
                if (casting) { lists[2].push_back(static_cast<uint16_t>(i)); continue; }
                const float q = length(eye - V3{x, 1, z});
                const int level = (q < 12 ? 0 : q < 23 ? 1 : 2) + (length(V2{x, z} - position) < 12 ? 3 : 0);
                lists[level].push_back(static_cast<uint16_t>(i));
                most[level] = std::max(most[level], crownKeep(q));
            }
            bool bound = false;
            for (int n = 0; n < 6; ++n) {
                if (lists[n].empty()) continue;
                if (!bound) {
                    bound = true;
                    glBindBuffer(GL_ARRAY_BUFFER, kit.buffer);
                    glVertexAttribPointer(0, 3, GL_SHORT, GL_FALSE, 16, offset(kind.vertices));
                    glVertexAttribPointer(1, 3, GL_BYTE, GL_FALSE, 16, offset(kind.vertices + 6));
                    glVertexAttribPointer(2, 3, GL_BYTE, GL_FALSE, 16, offset(kind.vertices + 9));
                    glVertexAttribPointer(3, 4, GL_UNSIGNED_BYTE, GL_FALSE, 16, offset(kind.vertices + 12));
                    glUniform4fv(p.at("uHearts"), 7, kind.hearts);
                    glUniform4f(p.at("uMore"), static_cast<float>(kind.base), static_cast<float>(kind.strokes), share, 0.05f * castShare);
                }
                const int level = n % 3;
                glUniform1i(p.at("uOpens"), n > 2 ? 1 : 0);
                glBindBuffer(GL_ARRAY_BUFFER, listBuffer);
                glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(lists[n].size() * 2), lists[n].data(), GL_STREAM_DRAW);
                glVertexAttribPointer(4, 1, GL_UNSIGNED_SHORT, GL_FALSE, 2, nullptr);
                const float part01 = casting ? 0.05f * castShare : most[n];
                const int leaves = std::min(kind.strokes, static_cast<int>(std::ceil(kind.strokes * part01)));
                const int count = kind.solid[level] + leaves * triangles[level] * 3;
                glDrawElementsInstanced(GL_TRIANGLES, count, GL_UNSIGNED_SHORT, offset(kind.indices[level]), static_cast<GLsizei>(lists[n].size()));
                (casting ? drawnCast : drawn) += int64_t(count) / 3 * static_cast<int64_t>(lists[n].size());
                ++draws;
            }
        }
        glVertexAttribDivisor(4, 0);
    }

    void settle() {
        auto ease = [](float& share, int64_t made, float most) {
            if (made <= 0) return;
            const float fit = std::clamp(share * most / made, 0.15f, 1.f);
            if (fit < share || fit > share * 1.04f) share += (fit - share) * (fit < share ? 0.25f : 0.04f);
        };
        ease(share, drawn, 950000);
        ease(castShare, drawnCast, 280000);
        drawn = drawnCast = 0;
        draws = 0;
    }

    // The person the player faces. Crowns open for both of them.
    void findCompany() {
        const auto hero = poses.find(255);
        if (hero == poses.end()) return;
        const V2 ahead{std::sin(hero->second.yaw), std::cos(hero->second.yaw)};
        int best = -1;
        float rank = 1e9f;
        for (const auto& p : poses) {
            if (p.first == 255) continue;
            const V2 d = p.second.at - hero->second.at;
            const float r = length(d);
            if (r >= 3) continue;
            const float v = r - 0.9f * dot(d, ahead) / std::max(r, 0.01f);
            if (v < rank) { rank = v; best = p.first; }
        }
        if (companyId != best && company < 0.02f) companyId = best;
        const auto other = poses.find(companyId);
        if (other != poses.end()) companyAt = other->second.at;
        company += ((companyId >= 0 && companyId == best ? 1.f : 0.f) - company) * (1 - std::exp(-7 * step));
    }

    void draw(const View& view, GLuint game, bool swap, float scale) {
        const AssetPtr here = have("r:" + fileOf(map));
        if (!here || view.width < 2 || view.height < 2) return;
        settle();
        const int w = std::max(2, static_cast<int>(view.width * scale)), h = std::max(2, static_cast<int>(view.height * scale));
        const float aspect = static_cast<float>(view.width) / view.height;
        if (!here->indoor) stepWind();
        findCompany();
        const Camera camera = aim(*here, aspect);

        FrameData f{};
        camera.clip.store(f.clip);
        camera.sun.store(f.sun);
        f.player = {position.x, position.y, time, aspect};
        f.eye = {camera.eye.x, camera.eye.y, camera.eye.z, 0.5f};
        const Pose hero = poses.count(255) ? poses[255] : Pose();
        std::vector<std::pair<float, const Pose*>> others;
        for (const auto& p : poses)
            if (p.first != 255) others.push_back({length(p.second.at - position), &p.second});
        std::sort(others.begin(), others.end(), [](auto& a, auto& b) { return a.first < b.first; });
        auto contact = [&](const Pose& p) {
            const float off = std::max(0.f, p.lift - groundAt(p.at));
            return V4{p.at.x, p.at.y, 1 / (0.35f * 0.35f), 0.71f / (1 + 4 * off)};
        };
        f.contacts[0] = contact(hero);
        for (size_t i = 0; i < 2 && i < others.size(); ++i) f.contacts[1 + i] = contact(*others[i].second);
        f.contacts[3] = {companyAt.x, companyAt.y, 1e9f, company};
        f.air = {anchor.x, anchor.y, time, here->indoor ? 0 : kCloud};
        f.window = {1 / (kWindCell * kWindCells), here->indoor ? 0.f : 1.f, 0, 0};
        for (int i = 0; i < 8; ++i) f.tracks[i] = {tracks[i].at.x, tracks[i].at.y, tracks[i].strength, 0.5f};
        glBindBuffer(GL_UNIFORM_BUFFER, frameBuffer);
        glBufferData(GL_UNIFORM_BUFFER, sizeof(f), &f, GL_STREAM_DRAW);
        glBindBufferBase(GL_UNIFORM_BUFFER, 0, frameBuffer);

        // What is there to draw: full maps, or their light versions while those load and far away.
        std::vector<Part> parts;
        for (const Place& p : plan.places) {
            const AssetPtr full = p.near || p.id == map ? have("r:" + fileOf(p.id)) : nullptr;
            if (full) parts.push_back({full, p.at, true});
            else if (const AssetPtr light = have("f:" + fileOf(p.id))) parts.push_back({light, p.at, false});
        }
        const AssetPtr base = here->indoor ? nullptr : have("b:" + fileOf(map));

        glBindVertexArray(vao);
        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LESS);
        glDepthMask(GL_TRUE);
        glDisable(GL_BLEND);
        glDisable(GL_CULL_FACE);
        glDisable(GL_SCISSOR_TEST);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        bind(WindMap, windTex);
        bind(Sea, seaTex ? seaTex : white);
        bind(Bake, bakeTex ? bakeTex : white);

        // Shadows
        bind(Shadow, 0);
        glBindFramebuffer(GL_FRAMEBUFFER, shadowFbo);
        glViewport(0, 0, kShadowSize, kShadowSize);
        glClear(GL_DEPTH_BUFFER_BIT);
        glEnable(GL_POLYGON_OFFSET_FILL);
        glPolygonOffset(1.1f, 2.f);
        const Planes light(camera.sun);
        attributes(5);
        for (const Part& p : parts) if (p.full) drawChunks(p, light, true);
        for (const Part& p : parts) drawPlants(p, light, camera.eye, true);
        drawPeople(light, true);
        glDisable(GL_POLYGON_OFFSET_FILL);

        // The scene
        target(w, h);
        glBindFramebuffer(GL_FRAMEBUFFER, msFbo);
        glViewport(0, 0, w, h);
        if (here->indoor) glClearColor(0.012f, 0.013f, 0.02f, 1);
        else glClearColor(0.55f, 0.75f, 0.89f, 1);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        bind(Shadow, shadowTex);
        const Planes sides(camera.clip);
        drawPeople(sides, false);
        for (const Part& p : parts) drawChunks(p, sides, false);
        if (base) drawChunks({base, {0, 0}, false}, sides, false);
        drawMarks();
        for (const Part& p : parts) drawPlants(p, sides, camera.eye, false);
        drawFlats();
        attributes(1);

        // Out of the multisampled target, then into the window
        glBindFramebuffer(GL_READ_FRAMEBUFFER, msFbo);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, outFbo);
        glBlitFramebuffer(0, 0, w, h, 0, 0, w, h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
        glBindFramebuffer(GL_READ_FRAMEBUFFER, msFbo);
        const GLenum drop[] = {GL_COLOR_ATTACHMENT0, GL_DEPTH_ATTACHMENT};
        glInvalidateFramebuffer(GL_READ_FRAMEBUFFER, 2, drop);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glDisable(GL_DEPTH_TEST);
        glViewport(view.x, view.y, view.width, view.height);
        glUseProgram(post.id);
        bind(ImageUnit, outTex);
        glUniform4f(post.at("uTint"), state.tint[0], state.tint[1], state.tint[2], state.white);
        glBindBuffer(GL_ARRAY_BUFFER, quad);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, nullptr);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

        if (windows && game) {
            // The cartridge's own text boxes and menus, over the scene.
            bind(Mask, maskTex);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 240, 160, GL_RED, GL_UNSIGNED_BYTE, windowMask);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            glViewport(view.textX, view.textY, view.textWidth, view.textHeight);
            glUseProgram(window.id);
            bind(Game, game);
            glUniform1i(window.at("uSwap"), swap ? 1 : 0);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }
        glActiveTexture(GL_TEXTURE0);
        glBindVertexArray(0);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        glViewport(0, 0, view.windowWidth, view.windowHeight);
    }

    void drawFlats() {
        if (flats.empty()) return;
        glUseProgram(sprite.id);
        attributes(1);
        glBindBuffer(GL_ARRAY_BUFFER, quad);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, nullptr);
        for (const Flat& s : flats) {
            bind(Paint, s.tex);
            glUniform4f(sprite.at("uPose"), s.at.x, s.at.y, s.width / 16.f, s.height / 16.f);
            glUniform4f(sprite.at("uMotion"), s.lift, 1, 0, 0);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }
    }

    void releaseGL(bool alive) {
        if (alive) {
            for (auto& a : assets) freeAsset(*a.second);
            for (auto& m : marks) if (m.second.buffer) glDeleteBuffers(1, &m.second.buffer);
            dropTarget();
            for (Program* p : {&field, &cast, &water, &nature, &soil, &tuft, &leaf, &leafCast, &sprite, &post, &window, &mark})
                if (p->id) glDeleteProgram(p->id);
            for (GLuint t : townTex) if (t) glDeleteTextures(1, &t);
            for (auto& s : spriteTex) glDeleteTextures(1, &s.second);
            for (GLuint* t : {&seaTex, &bakeTex, &shadowTex, &windTex, &maskTex, &white}) if (*t) glDeleteTextures(1, t);
            for (GLuint* b : {&quad, &frameBuffer, &listBuffer, &kit.buffer}) if (*b) glDeleteBuffers(1, b);
            if (shadowFbo) glDeleteFramebuffers(1, &shadowFbo);
            if (vao) glDeleteVertexArrays(1, &vao);
        }
        for (Program* p : {&field, &cast, &water, &nature, &soil, &tuft, &leaf, &leafCast, &sprite, &post, &window, &mark}) *p = Program();
        seaTex = bakeTex = shadowTex = windTex = maskTex = white = quad = frameBuffer = listBuffer = shadowFbo = vao = 0;
        msFbo = outFbo = msColor = msDepth = outTex = 0;
        targetW = targetH = 0;
        kit = PlantKit();
        townTex.clear();
        spriteTex.clear();
        flats.clear();
        marks.clear();
        assets.clear();
        glReady = glFailed = texturesReady = showing = false;
        linked = 0;
        wind.clear();
    }
};

World::World() : impl_(new Impl) {}
World::~World() { impl_->stop(); }

void World::open(const std::string& root) {
    impl_->stop();
    if (!root.empty() && Pack(root).valid()) impl_->start(root);
}
void World::close() { impl_->stop(); }
bool World::isOpen() const { return impl_->pack != nullptr; }
bool World::update(const GbaMemory& memory) { return impl_->update(memory); }
void World::draw(const View& v, unsigned game, bool swap, float scale) { impl_->draw(v, game, swap, scale); }
bool World::loading() const { return impl_->pack && impl_->fresh && !impl_->showing; }
std::string World::status() const {
    size_t bytes = 0, ready = 0;
    for (const auto& a : impl_->assets) {
        bytes += a.second->cost;
        ready += a.second->state == Asset::Ready;
    }
    return "map " + fileOf(std::max(0, impl_->map)) + ", " + std::to_string(ready) + "/" +
           std::to_string(impl_->assets.size()) + " assets, " + std::to_string(bytes >> 20) + " MB, " +
           std::to_string(impl_->draws) + " draws, " + std::to_string(impl_->drawn / 1000) + "k plant triangles";
}
void World::releaseGL(bool alive) {
    // Workers hold references to assets, so they go first.
    impl_->stop();
    impl_->releaseGL(alive);
}

}  // namespace e3d
