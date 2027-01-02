#include "battle.h"

#ifdef __ANDROID__
#include <android/log.h>
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "RetroPocket", __VA_ARGS__)
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "RetroPocket", __VA_ARGS__)
#else
#include <cstdio>
#define LOGE(...) (fprintf(stderr, __VA_ARGS__), fputc('\n', stderr))
#define LOGI(...) LOGE(__VA_ARGS__)
#endif
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#define GL_GLEXT_PROTOTYPES_NONE
#include <GLES2/gl2ext.h>
#include <sys/stat.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <mutex>
#include <set>
#include <thread>
#include <vector>

#include "battle_shaders.h"
#include "data.h"

namespace e3d {

// ------------------------------------------------------------- the 2D overlay

static void coverSprite(const GbaMemory& m, int slot, uint8_t value, uint8_t* mask) {
    if (slot < 0 || slot >= 64) return;
    const uint32_t at = 0x02020630 + 68 * slot;
    const unsigned flags = m.byte(at + 62);
    if (!(flags & 1) || (flags & 4)) return;
    SpriteImage image;
    if (!readSprite(m, slot, image)) return;
    int left = m.half(at + 2) & 511, top = m.byte(at);
    if (left >= 240) left -= 512;
    if (top >= 160) top -= 256;
    for (int y = 0; y < image.height; ++y)
        for (int x = 0; x < image.width; ++x) {
            const int u = left + x, v = top + y;
            if (u >= 0 && u < 240 && v >= 0 && v < 160 && image.rgba[4 * (y * image.width + x) + 3]) mask[v * 240 + u] = value;
        }
}

namespace {
std::mutex folderLock;
std::string folder;
}  // namespace

void setPackFolder(const std::string& root) {
    std::lock_guard<std::mutex> hold(folderLock);
    folder = root;
}

uint8_t* readPackFile(const char* path, size_t* size) {
    std::string root, name = path;
    {
        std::lock_guard<std::mutex> hold(folderLock);
        root = folder;
    }
    if (name.compare(0, root.size() + 1, root + "/") == 0) name.erase(0, root.size() + 1);
    else root.clear();   // a place of its own, such as the player's models
    Bytes bytes;
    if (!Pack(root).read(name, bytes)) return nullptr;
    auto* out = static_cast<uint8_t*>(malloc(bytes.size() + 1));
    if (!out) return nullptr;
    memcpy(out, bytes.data(), bytes.size());
    *size = bytes.size();
    return out;
}

float battleRoom(const View& v) {
    if (v.height < 1 || v.textHeight < 1) return 1;
    // The box covers the lowest 48 of the 160 lines.
    const float top = static_cast<float>(v.textY - v.y) + 0.3f * static_cast<float>(v.textHeight);
    return std::max(0.5f, std::min(1.f, 1 - top / static_cast<float>(v.height)));
}

void readBattleWindows(const GbaMemory& m, uint8_t* mask) {
    // The level-up numbers have a layer of their own.
    const uint32_t script = m.word(0x02024214);
    uint8_t numbers[240 * 160];
    const bool levelUp = m.word(0x03005d04) == 0x0803e019 && script >= 0x08000000 && m.byte(script) == 0x6c && readWindows(m, numbers, 1);
    readWindows(m, mask);
    for (int i = 0; levelUp && i < 240 * 160; ++i) mask[i] |= numbers[i];
    const unsigned count = std::min(4u, m.byte(0x0202406c));
    for (unsigned i = 0; i < count; ++i) {
        const int box = static_cast<int>(m.byte(0x03005d70 + i));   // gHealthboxSpriteIds
        if (box >= 64) continue;
        const uint8_t value = i & 1 ? 128 : count > 2 ? 64 : 255;
        coverSprite(m, box, value, mask);
        // The right half hangs on the left one.
        const int other = static_cast<int>(m.half(0x02020630 + 68 * box + 6) & 0xff);
        if (other < 64) coverSprite(m, other, value, mask);
    }
}

// --------------------------------------------------------------------- maths

namespace {
struct Mat4 {
    float m[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};
};
Mat4 from(const float* p) {
    Mat4 r;
    memcpy(r.m, p, 64);
    return r;
}
Mat4 operator*(const Mat4& a, const Mat4& b) {
    Mat4 r;
    for (int c = 0; c < 4; ++c)
        for (int i = 0; i < 4; ++i) {
            float s = 0;
            for (int k = 0; k < 4; ++k) s += a.m[k * 4 + i] * b.m[c * 4 + k];
            r.m[c * 4 + i] = s;
        }
    return r;
}
Mat4 inverse(const Mat4& a) {
    double w[4][8];
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c) {
            w[r][c] = a.m[c * 4 + r];
            w[r][c + 4] = r == c;
        }
    for (int c = 0; c < 4; ++c) {
        int p = c;
        for (int r = c + 1; r < 4; ++r)
            if (std::fabs(w[r][c]) > std::fabs(w[p][c])) p = r;
        for (int k = 0; k < 8; ++k) std::swap(w[c][k], w[p][k]);
        const double d = w[c][c] != 0 ? w[c][c] : 1;
        for (int k = 0; k < 8; ++k) w[c][k] /= d;
        for (int r = 0; r < 4; ++r) {
            if (r == c) continue;
            const double f = w[r][c];
            for (int k = 0; k < 8; ++k) w[r][k] -= f * w[c][k];
        }
    }
    Mat4 r;
    for (int i = 0; i < 4; ++i)
        for (int c = 0; c < 4; ++c) r.m[c * 4 + i] = static_cast<float>(w[i][c + 4]);
    return r;
}
void mul(const Mat4& a, const float* v, float* out) {
    for (int i = 0; i < 4; ++i) out[i] = a.m[i] * v[0] + a.m[4 + i] * v[1] + a.m[8 + i] * v[2] + a.m[12 + i] * v[3];
}

struct SceneBlock {   // std140, shared by every generated shader
    float clip[16], sun[16], player[4], eye[4], contacts[16], source[4], impulse[4], tint[4], tracks[32], fronts[12],
        direction[4], dojo[4], tide[4], bather[4], sea[4];
};

constexpr float kMiddle[2] = {10, 15};   // the lane's middle, about which floors are enlarged

// The same view of a floor enlarged k times.
SceneBlock enlarged(const SceneBlock& f, float k) {
    if (k == 1) return f;
    SceneBlock r = f;
    Mat4 grow;
    grow.m[0] = grow.m[5] = grow.m[10] = k;
    grow.m[12] = kMiddle[0] * (1 - k);
    grow.m[14] = kMiddle[1] * (1 - k);
    memcpy(r.clip, (from(f.clip) * grow).m, 64);
    memcpy(r.sun, (from(f.sun) * grow).m, 64);
    auto inside = [&](float* p) {
        p[0] = (p[0] - kMiddle[0]) / k + kMiddle[0];
        p[1] /= k;
        p[2] = (p[2] - kMiddle[1]) / k + kMiddle[1];
    };
    auto mark = [&](float* p) {
        p[0] = (p[0] - kMiddle[0]) / k + kMiddle[0];
        p[1] = (p[1] - kMiddle[1]) / k + kMiddle[1];
    };
    inside(r.eye);
    for (int i = 0; i < 4; ++i) {
        mark(r.contacts + 4 * i);
        r.contacts[4 * i + 2] *= k * k;
    }
    inside(r.source);
    r.impulse[3] /= k;
    for (int i = 0; i < 8; ++i) {
        mark(r.tracks + 4 * i);
        r.tracks[4 * i + 3] /= k;
    }
    for (int i = 0; i < 3; ++i) inside(r.fronts + 4 * i);
    r.sea[0] = k;
    return r;
}

const char* kScreenVS = R"GLSL(#version 300 es
out highp vec2 vUv;
void main() {
    vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0);
    vUv = p*0.5+0.5;
    gl_Position = vec4(p, 0.0, 1.0);
}
)GLSL";

const char* kSkyVS = R"GLSL(#version 300 es
uniform mat4 uBack;
out highp vec3 vRay;
void main() {
    vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0);
    vec4 a = uBack*vec4(p, 0.0, 1.0), b = uBack*vec4(p, 0.5, 1.0);
    vRay = b.xyz/b.w-a.xyz/a.w;
    gl_Position = vec4(p, 0.99999, 1.0);
}
)GLSL";

const char* kInkVS = R"GLSL(#version 300 es
uniform mat4 uView;
layout(location=0) in vec3 aPosition;
layout(location=1) in vec4 aColor;
layout(location=2) in vec4 aBrush;
out vec4 vColor;
out vec4 vBrush;
void main() {
    vec4 c = uView*vec4(aPosition, 1.0);
    gl_Position = vec4(c.xy, 2.0*c.z-c.w, c.w);
    vColor = aColor;
    vBrush = aBrush;
}
)GLSL";

const char* kShadeFS = R"GLSL(#version 300 es
precision mediump float;
void main() {}
)GLSL";

// Scenery writes how far it lies behind the two fighters into its alpha, up to this much. Creatures write 1.
#define SOFT "0.4"

const char* kHalfFS = R"GLSL(#version 300 es
precision highp float;
in vec2 vUv;
uniform sampler2D uImage;
layout(location=0) out vec4 oColor;
void main() {
    // Sharp things carry no weight, so they cannot bleed into the blur.
    vec2 px = 1.0/vec2(textureSize(uImage, 0));
    vec4 sum = vec4(0.0);
    vec3 plain = vec3(0.0);
    for (int i = 0; i < 4; i++) {
        vec4 c = textureLod(uImage, vUv+px*(vec2(i&1, i>>1)-0.5), 0.0);
        float b = c.a > )GLSL" SOFT R"GLSL(+0.02 ? 0.0 : min(1.0, c.a/)GLSL" SOFT R"GLSL();
        plain += c.rgb;
        sum += vec4(c.rgb, 1.0)*b;
    }
    oColor = vec4(sum.a > 0.001 ? sum.rgb/sum.a : plain*0.25, sum.a*0.25);
}
)GLSL";

const char* kBlurFS = R"GLSL(#version 300 es
precision highp float;
in vec2 vUv;
uniform sampler2D uImage;
uniform float uReach;
layout(location=0) out vec4 oColor;
void main() {
    vec4 middle = textureLod(uImage, vUv, 0.0);
    vec2 px = 1.0/vec2(textureSize(uImage, 0));
    if (middle.a < 0.004) { oColor = vec4(middle.rgb, 1.0); return; }
    float reach = uReach*middle.a;
    vec4 far = vec4(0.0);
    for (int i = 0; i < 19; i++) {
        float r = i == 0 ? 0.0 : i < 7 ? 0.5 : 1.0;
        float a = i < 7 ? 1.0472*float(i) : 0.5236*float(i)+0.2618;
        vec4 s = textureLod(uImage, vUv+px*uReach*r*vec2(cos(a), sin(a)), 0.0);
        float w = clamp(min(reach, uReach*s.a)-uReach*r+1.0, 0.0, 1.0)*clamp(4.0*s.a, 0.0, 1.0);
        far += vec4(s.rgb, 1.0)*w;
    }
    oColor = vec4(far.a > 0.01 ? far.rgb/far.a : middle.rgb, 1.0);
}
)GLSL";

// Bends the picture around a hit, softens what is far away and draws the creatures' key line.
const char* kLensFS = R"GLSL(#version 300 es
precision highp float;
in vec2 vUv;
uniform sampler2D uImage, uFar;
uniform vec4 uWave, uRipple[4], uTint;
uniform float uSoft;
layout(location=0) out vec4 oColor;
void main() {
    vec2 uv = vec2(vUv.x, 1.0-vUv.y), size = vec2(textureSize(uImage, 0));
    if (uRipple[3].w > 0.0) {
        vec2 metric = vec2(uRipple[3].z, 1.0), axis = uRipple[3].xy, side = vec2(-axis.y, axis.x);
        for (int i = 0; i < 3; i++) {
            vec4 crest = uRipple[i];
            if (crest.w <= 0.0) continue;
            vec2 relative = (uv-crest.xy)*metric/crest.z;
            float y = dot(relative, side), band = (dot(relative, axis)+0.36*y*y)/0.16;
            uv += (axis+0.72*y*side)*(0.13*crest.w*crest.z*sin(2.0*band)*exp2(-band*band-y*y))/metric;
        }
    }
    if (uWave.w > 0.0) {
        vec2 offset = uv-uWave.xy;
        float r = length(offset*vec2(size.x/size.y, 1.0));
        float band = (r-uWave.z)/max(0.006, 0.19*uWave.z);
        uv += offset*(0.062*uWave.w*band*exp2(-band*band)/max(0.001, r));
    }
    uv.y = 1.0-uv.y;
    vec4 surface = textureLod(uImage, uv, 0.0);
    vec3 c = surface.rgb;
    if (surface.a > 0.004 && surface.a < )GLSL" SOFT R"GLSL(+0.02) c = mix(c, textureLod(uFar, uv, 0.0).rgb, uSoft*smoothstep(0.0, 0.16, surface.a));
    if (surface.a > 0.45) {
        vec2 px = 1.8/1870.0*max(size.x, size.y)/size;
        float coverage = min(min(textureLod(uImage, uv+px, 0.0).a, textureLod(uImage, uv-px, 0.0).a),
                             min(textureLod(uImage, uv+vec2(px.x, -px.y), 0.0).a, textureLod(uImage, uv+vec2(-px.x, px.y), 0.0).a));
        coverage = max(coverage, 1.0-surface.a);
        coverage = 1.0-smoothstep(0.5, 0.94, surface.a-coverage);
        c = mix(c*vec3(0.31, 0.34, 0.41), c, coverage);
    }
    c = mix(1.055*pow(max(c, vec3(1e-5)), vec3(1.0/2.4))-0.055, c*12.92, step(c, vec3(0.0031308)));
    oColor = vec4(mix(c*uTint.rgb, vec3(1.0), uTint.a), 1.0);
}
)GLSL";

const char* kOverlayFS = R"GLSL(#version 300 es
precision highp float;
in vec2 vUv;
uniform sampler2D uGame, uMask;
uniform int uSwap;
uniform float uPart;
layout(location=0) out vec4 oColor;
void main() {
    vec2 at = vec2(vUv.x, 1.0-vUv.y), size = vec2(240.0, 160.0);
    if (abs(texture(uMask, at).r-uPart) > 0.2) discard;
    vec2 t = at*size, e = floor(t+0.5);
    t = e+clamp((t-e)/max(fwidth(t), vec2(1e-5)), -0.5, 0.5);
    vec3 c = texture(uGame, t/size).rgb;
    oColor = vec4(uSwap > 0 ? c.bgr : c, 1.0);
}
)GLSL";

enum Unit { Paint, Shadow, Probes, Picture, Far, Spare, Game, Mask };
constexpr int kVertex = 20, kSkin = 8, kShadowSize = 2048;

struct Chunk {
    uint32_t vertex = 0, start = 0, stride = 0, count = 0;
    int skin = -1, poses = 1, tex = 0, material = 0;
    uint32_t actor = 0;
    // Large scenery in pieces, so that only those in the picture are drawn.
    struct Piece { uint32_t start, count; float low[3], high[3]; };
    std::vector<Piece> pieces;
};
struct Model {
    std::vector<Chunk> chunks;
    Bytes bytes, probes;
    std::vector<Image> images;
    bool ok = false;
    // on the GPU
    GLuint buffer = 0;
    std::vector<GLuint> textures;
    size_t sent = 0, painted = 0;
    bool ready = false;
    uint64_t used = 0;
};
struct Program {
    GLuint id = 0;
    bool failed = false;
    std::map<std::string, GLint> places;
    GLint at(const char* name) {
        const auto it = places.find(name);
        if (it != places.end()) return it->second;
        return places[name] = glGetUniformLocation(id, name);
    }
};
const char* textOf(const std::string& name) {
    size_t a = 0, b = sizeof(kBattleShaders) / sizeof(*kBattleShaders);
    while (a < b) {
        const size_t m = (a + b) / 2;
        const int c = strcmp(kBattleShaders[m].name, name.c_str());
        if (!c) return kBattleShaders[m].text;
        if (c < 0) a = m + 1;
        else b = m;
    }
    return nullptr;
}
const void* offset(size_t n) { return reinterpret_cast<const void*>(n); }
void bind(int unit, GLuint tex, GLenum target = GL_TEXTURE_2D) {
    glActiveTexture(GL_TEXTURE0 + unit);
    glBindTexture(target, tex);
}
void filter(GLenum target, GLint low, GLint high, GLint wrap) {
    glTexParameteri(target, GL_TEXTURE_MIN_FILTER, low);
    glTexParameteri(target, GL_TEXTURE_MAG_FILTER, high);
    glTexParameteri(target, GL_TEXTURE_WRAP_S, wrap);
    glTexParameteri(target, GL_TEXTURE_WRAP_T, wrap);
}
bool isScenery(const Chunk& c) { return c.actor == 0; }

int16_t coordinate(const uint8_t* v, int axis) {
    int16_t x;
    memcpy(&x, v + 2 * axis, 2);
    return x;
}

// The heaps of leaves in the meadow are thousands of finely cut balls. Gives each of them only as many
// faces as can be seen from where battles are watched. Vertices keep their look; only faces change.
void thin(const Bytes& bytes, const Chunk& c, std::vector<uint32_t>& faces) {
    const uint32_t points = c.stride / kVertex;
    std::vector<uint32_t> root(points);
    for (uint32_t i = 0; i < points; ++i) root[i] = i;
    auto find = [&](uint32_t i) {
        while (root[i] != i) i = root[i] = root[root[i]];
        return i;
    };
    for (size_t i = 0; i < faces.size(); i += 3)
        for (int k = 1; k < 3; ++k) {
            const uint32_t a = find(faces[i]), b = find(faces[i + k]);
            if (a != b) root[std::max(a, b)] = std::min(a, b);
        }
    // Vertices at one place belong together, even where a seam keeps two of them.
    const uint8_t* base = bytes.data() + c.vertex;
    {
        std::vector<std::pair<uint64_t, uint32_t>> spots(points);
        for (uint32_t i = 0; i < points; ++i) {
            uint64_t at = 0;
            memcpy(&at, base + size_t(i) * kVertex, 6);
            spots[i] = {at, i};
        }
        std::sort(spots.begin(), spots.end());
        for (uint32_t i = 1; i < points; ++i)
            if (spots[i].first == spots[i - 1].first) {
                const uint32_t a = find(spots[i].second), b = find(spots[i - 1].second);
                if (a != b) root[std::max(a, b)] = std::min(a, b);
            }
    }
    struct Ball { int low[3] = {32767, 32767, 32767}, high[3] = {-32768, -32768, -32768}; uint32_t faces = 0; float cells = 0; };
    std::vector<Ball> balls(points);
    for (uint32_t i = 0; i < points; ++i) {
        Ball& b = balls[find(i)];
        for (int a = 0; a < 3; ++a) {
            const int x = coordinate(base + size_t(i) * kVertex, a);
            b.low[a] = std::min(b.low[a], x);
            b.high[a] = std::max(b.high[a], x);
        }
    }
    for (size_t i = 0; i < faces.size(); i += 3) ++balls[find(faces[i])].faces;
    for (Ball& b : balls) {
        if (b.faces < 200 || b.faces > 1200) continue;   // trunks and hills stay as they are
        const float x = (b.low[0] + b.high[0]) / 1536.f - 10, z = (b.low[2] + b.high[2]) / 1536.f - 15;
        const float size = std::max({b.high[0] - b.low[0], b.high[1] - b.low[1], b.high[2] - b.low[2]}) / 768.f;
        if (size > 4) continue;
        // The camera stands within some nine units of the middle.
        const float away = std::max(3.f, std::sqrt(x * x + z * z));
        b.cells = std::clamp(3.2f + 15.f * size / away, 4.f, 9.f);
    }
    // One of the vertices of every cell stands for all in it.
    struct Key { uint32_t ball, cell, vertex; };
    std::vector<Key> keys;
    keys.reserve(points);
    for (uint32_t i = 0; i < points; ++i) {
        const uint32_t r = find(i);
        const Ball& b = balls[r];
        if (b.cells <= 0) continue;
        uint32_t cell = 0;
        for (int a = 0; a < 3; ++a) {
            const int span = std::max(1, std::max({b.high[0] - b.low[0], b.high[1] - b.low[1], b.high[2] - b.low[2]}));
            cell = cell * 16 + static_cast<uint32_t>((coordinate(base + size_t(i) * kVertex, a) - b.low[a]) * b.cells / (span + 1) + 0.5f);
        }
        keys.push_back({r, cell, i});
    }
    std::sort(keys.begin(), keys.end(), [](const Key& a, const Key& b) {
        return a.ball != b.ball ? a.ball < b.ball : a.cell != b.cell ? a.cell < b.cell : a.vertex < b.vertex;
    });
    std::vector<uint32_t> stand(points);
    for (uint32_t i = 0; i < points; ++i) stand[i] = i;
    for (size_t i = 0; i < keys.size();) {
        size_t j = i;
        double mean[3] = {0, 0, 0};
        for (; j < keys.size() && keys[j].ball == keys[i].ball && keys[j].cell == keys[i].cell; ++j)
            for (int a = 0; a < 3; ++a) mean[a] += coordinate(base + size_t(keys[j].vertex) * kVertex, a);
        uint32_t best = keys[i].vertex;
        double least = 1e18;
        for (size_t k = i; k < j; ++k) {
            double d = 0;
            for (int a = 0; a < 3; ++a) {
                const double e = coordinate(base + size_t(keys[k].vertex) * kVertex, a) - mean[a] / double(j - i);
                d += e * e;
            }
            if (d < least) least = d, best = keys[k].vertex;
        }
        for (; i < j; ++i) stand[keys[i].vertex] = best;
    }
    size_t out = 0;
    for (size_t i = 0; i < faces.size(); i += 3) {
        const uint32_t a = stand[faces[i]], b = stand[faces[i + 1]], d = stand[faces[i + 2]];
        if (a == b || b == d || a == d) continue;
        faces[out++] = a;
        faces[out++] = b;
        faces[out++] = d;
    }
    faces.resize(out);
}

// Sorts the faces of large scenery into squares of the ground.
void divide(const Bytes& bytes, Chunk& c, std::vector<uint32_t>& faces) {
    constexpr float kSquare = 2.5f;
    const uint8_t* base = bytes.data() + c.vertex;
    struct Face { uint32_t square, at; };
    std::vector<Face> order(faces.size() / 3);
    for (size_t i = 0; i < order.size(); ++i) {
        float x = 0, z = 0;
        for (int k = 0; k < 3; ++k) {
            const uint8_t* v = base + size_t(faces[3 * i + k]) * kVertex;
            x += coordinate(v, 0) / 2304.f;
            z += coordinate(v, 2) / 2304.f;
        }
        order[i] = {static_cast<uint32_t>(std::floor(z / kSquare) + 64) * 256 + static_cast<uint32_t>(std::floor(x / kSquare) + 64), static_cast<uint32_t>(i)};
    }
    std::stable_sort(order.begin(), order.end(), [](const Face& a, const Face& b) { return a.square < b.square; });
    std::vector<uint32_t> sorted(faces.size());
    for (size_t i = 0; i < order.size(); ++i) {
        if (!i || order[i].square != order[i - 1].square)
            c.pieces.push_back({static_cast<uint32_t>(3 * i), 0, {1e9f, 1e9f, 1e9f}, {-1e9f, -1e9f, -1e9f}});
        Chunk::Piece& p = c.pieces.back();
        for (int k = 0; k < 3; ++k) {
            const uint32_t v = sorted[3 * i + k] = faces[3 * order[i].at + k];
            for (int a = 0; a < 3; ++a) {
                const float x = coordinate(base + size_t(v) * kVertex, a) / 768.f;
                p.low[a] = std::min(p.low[a], x);
                p.high[a] = std::max(p.high[a], x);
            }
        }
        p.count += 3;
    }
    faces.swap(sorted);
}

// Keeps what is drawn of the scenery and lets go of the rest.
void lighten(Model& m, bool meadow) {
    Bytes out;
    std::vector<uint32_t> faces, place;
    auto append = [&](const void* data, size_t size) {
        const size_t at = out.size();
        out.resize(at + size);
        memcpy(out.data() + at, data, size);
        return static_cast<uint32_t>(at);
    };
    for (Chunk& c : m.chunks) {
        if (!isScenery(c)) {
            const uint32_t v = append(m.bytes.data() + c.vertex, size_t(c.stride) * c.poses);
            const uint32_t s = append(m.bytes.data() + c.start, size_t(c.count) * 4);
            if (c.skin >= 0) c.skin = static_cast<int>(append(m.bytes.data() + c.skin, size_t(c.stride) / kVertex * kSkin));
            c.vertex = v;
            c.start = s;
            continue;
        }
        faces.resize(c.count);
        memcpy(faces.data(), m.bytes.data() + c.start, size_t(c.count) * 4);
        if (meadow && c.count > 300000) thin(m.bytes, c, faces);
        if (faces.size() > 30000) divide(m.bytes, c, faces);
        // Only vertices still in use, in the order of their use.
        place.assign(c.stride / kVertex, ~0u);
        Bytes vertices;
        uint32_t next = 0;
        for (uint32_t& f : faces) {
            if (place[f] == ~0u) {
                place[f] = next++;
                const uint8_t* from = m.bytes.data() + c.vertex + size_t(f) * kVertex;
                vertices.insert(vertices.end(), from, from + kVertex);
            }
            f = place[f];
        }
        c.vertex = append(vertices.data(), vertices.size());
        c.stride = static_cast<uint32_t>(vertices.size());
        c.start = append(faces.data(), faces.size() * 4);
        c.count = static_cast<uint32_t>(faces.size());
        c.poses = 1;
        c.skin = -1;
    }
    m.bytes.swap(out);
}
}  // namespace

// -------------------------------------------------------------------- drawing

struct Battle::Impl {
    std::string root;
    std::thread worker;
    std::mutex lock;
    std::condition_variable wake;
    bool stopping = false;
    std::deque<std::string> wanted;
    std::set<std::string> asked;
    std::map<std::string, std::shared_ptr<Model>> loaded;   // handed over by the worker
    std::map<std::string, std::shared_ptr<Model>> models;

    SdBattle now{};
    std::vector<SdInk> ink;
    std::string arena;       // "" for the meadow
    uint64_t clock = 0;
    bool glReady = false;
    std::map<std::string, Program> programs;
    // Shaders are built in a second GL context, so the picture never waits for them.
    struct Work { std::string name; GLuint id; };
    std::thread builder;
    std::mutex buildLock;
    std::condition_variable buildWake;
    std::deque<std::string> toBuild;
    std::vector<Work> built;
    std::set<std::string> building;
    bool buildStop = false, buildAside = false;
    EGLDisplay display = EGL_NO_DISPLAY;
    EGLContext side = EGL_NO_CONTEXT;
    EGLSurface sideSurface = EGL_NO_SURFACE;
    GLuint vao = 0, blank = 0, sceneBuffer[2] = {0, 0}, boneBuffer = 0, inkBuffer = 0, white = 0, probes = 0, maskTex = 0;
    GLuint shadowTex = 0, shadowFbo = 0, stillTex = 0, stillFbo = 0;
    std::string stillFor;     // whose unmoving shadows `stillTex` holds
    float stillSun[16] = {};
    bool shown = false;       // this battle has been on screen: never fall back to the flat picture
    SceneBlock plain{}, wide{};
    float blur[2][4] = {};    // for things as they are, and for the enlarged floor

    // Fits the resolution to what the phone can draw in time.
    bool timers = false;
    GLuint queries[4] = {0, 0, 0, 0};
    unsigned asked4 = 0, answered = 0;
    float busy = 0;           // milliseconds of the GPU for a picture
    int sinceChange = 0;
    float pixels = 1.7e6f;
    PFNGLFRAMEBUFFERTEXTURE2DMULTISAMPLEEXTPROC attachMultisampled = nullptr;
    PFNGLRENDERBUFFERSTORAGEMULTISAMPLEEXTPROC storeMultisampled = nullptr;
    GLuint msFbo = 0, msColor = 0, msDepth = 0, outFbo = 0, outTex = 0, halfFbo[2] = {0, 0}, halfTex[2] = {0, 0};
    int targetW = 0, targetH = 0;
    bool eased = false;
    float band[2] = {0, 0};
    uint8_t mask[240 * 160];

    // ---- loading
    void run() {
        for (;;) {
            std::string name;
            {
                std::unique_lock<std::mutex> hold(lock);
                wake.wait(hold, [&] { return stopping || !wanted.empty(); });
                if (stopping) return;
                name = wanted.front();
                wanted.pop_front();
            }
            auto m = std::make_shared<Model>();
            m->ok = load(name, *m);
            if (!m->ok) LOGE("Battle: can't load %s", name.c_str());
            std::lock_guard<std::mutex> hold(lock);
            loaded[name] = m;
        }
    }
    bool load(const std::string& name, Model& m) const {
        const Pack pack(root);
        Json scene;
        if (!pack.json(name + "/scene.json", scene) || !pack.read(name + "/scene.bin", m.bytes)) return false;
        const Json& list = scene["chunks"];
        for (size_t i = 0; i < list.size(); ++i) {
            const Json& j = list[i];
            Chunk c;
            c.vertex = static_cast<uint32_t>(j["vertex"].l());
            c.start = static_cast<uint32_t>(j["start"].l());
            c.stride = static_cast<uint32_t>(j["stride"].l());
            c.count = static_cast<uint32_t>(j["count"].l());
            c.skin = j["skin"].i(-1);
            c.poses = std::max(1, j["poses"].i(1));
            c.tex = j["tex"].i();
            c.material = j["material"].i();
            c.actor = static_cast<uint32_t>(j["actor"].l());
            // Never let a damaged file point outside its own bytes.
            const uint64_t size = m.bytes.size(), verts = static_cast<uint64_t>(c.stride) * c.poses;
            if (c.stride == 0 || c.stride % kVertex || c.vertex + verts > size || c.start + 4ull * c.count > size ||
                (c.skin >= 0 && c.skin + static_cast<uint64_t>(c.stride) / kVertex * kSkin > size) || c.start % 4) return false;
            const uint32_t points = c.stride / kVertex;
            const uint8_t* at = m.bytes.data() + c.start;
            for (uint32_t k = 0; k < c.count; ++k) {
                uint32_t v;
                memcpy(&v, at + 4 * k, 4);
                if (v >= points) return false;
            }
            m.chunks.push_back(c);
        }
        const int count = std::min(64, scene["textures"].i());
        m.images.resize(std::max(1, count));
        for (int i = 1; i < count; ++i) pack.image(name + "/t" + std::to_string(i) + ".png", m.images[i], name.find("Arena") != std::string::npos ? 2048 : 1024);
        if (name == "rescue") pack.read("rescue/meadow.bin", m.probes);
        if (name == "rescue" || name.find("Arena") != std::string::npos) {
            // The meadow has an older floor of its own that nothing draws.
            if (meadowIsClean(m))
                m.chunks.erase(std::remove_if(m.chunks.begin(), m.chunks.end(), [](const Chunk& c) { return c.actor == 0 && c.material == 1; }), m.chunks.end());
            lighten(m, name == "rescue");
        }
        return !m.chunks.empty();
    }
    std::shared_ptr<Model> model(const std::string& name) {
        const auto it = models.find(name);
        if (it != models.end()) {
            it->second->used = clock;
            return it->second;
        }
        std::lock_guard<std::mutex> hold(lock);
        const auto in = loaded.find(name);
        if (in != loaded.end()) {
            auto m = in->second;
            loaded.erase(in);
            asked.erase(name);
            m->used = clock;
            return models[name] = m;
        }
        if (asked.insert(name).second) {
            wanted.push_back(name);
            wake.notify_one();
        }
        return nullptr;
    }
    // A few megabytes a frame, so that neither picture nor sound stutters.
    bool send(Model& m) {
        if (m.ready || !m.ok) return m.ready;
        if (!m.buffer) {
            glGenBuffers(1, &m.buffer);
            glBindBuffer(GL_ARRAY_BUFFER, m.buffer);
            glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(m.bytes.size()), nullptr, GL_STATIC_DRAW);
            m.textures.assign(m.images.size(), 0);
        }
        if (m.sent < m.bytes.size()) {
            const size_t n = std::min<size_t>(6u << 20, m.bytes.size() - m.sent);
            glBindBuffer(GL_ARRAY_BUFFER, m.buffer);
            glBufferSubData(GL_ARRAY_BUFFER, static_cast<GLintptr>(m.sent), static_cast<GLsizeiptr>(n), m.bytes.data() + m.sent);
            m.sent += n;
            return false;
        }
        if (m.painted < m.images.size()) {
            Image& i = m.images[m.painted];
            if (i.width) {
                GLuint& t = m.textures[m.painted];
                glGenTextures(1, &t);
                bind(Paint, t);
                glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
                glTexImage2D(GL_TEXTURE_2D, 0, GL_SRGB8_ALPHA8, i.width, i.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, i.rgba.data());
                filter(GL_TEXTURE_2D, GL_LINEAR_MIPMAP_LINEAR, GL_LINEAR, GL_REPEAT);
                glGenerateMipmap(GL_TEXTURE_2D);
            }
            i = Image();
            ++m.painted;
            return false;
        }
        if (m.probes.size() == 80 * 80 * 16 * 4 && probes) {
            bind(Probes, probes, GL_TEXTURE_3D);
            glTexSubImage3D(GL_TEXTURE_3D, 0, 0, 0, 0, 80, 80, 16, GL_RGBA, GL_UNSIGNED_BYTE, m.probes.data());
        }
        Bytes().swap(m.bytes);
        Bytes().swap(m.probes);
        return m.ready = true;
    }
    void forget(Model& m) {
        if (m.buffer) glDeleteBuffers(1, &m.buffer);
        for (GLuint t : m.textures)
            if (t) glDeleteTextures(1, &t);
    }

    // ---- programs, kept on disk once built: the long ones take a phone a while
    static GLuint compile(GLenum type, const char* text, const char* name) {
        const GLuint s = glCreateShader(type);
        glShaderSource(s, 1, &text, nullptr);
        glCompileShader(s);
        GLint ok = 0;
        glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[2048] = "";
            glGetShaderInfoLog(s, sizeof(log), nullptr, log);
            LOGE("Battle shader %s: %s", name, log);
        }
        return s;
    }
    static uint64_t hash(uint64_t h, const char* s) {
        for (; s && *s; ++s) h = (h ^ static_cast<uint8_t>(*s)) * 1099511628211ull;
        return h;
    }
    std::string cachePath(const char* vs, const char* fs) const {
        uint64_t h = hash(1469598103934665603ull, vs);
        h = hash(h, fs);
        h = hash(h, reinterpret_cast<const char*>(glGetString(GL_RENDERER)));
        h = hash(h, reinterpret_cast<const char*>(glGetString(GL_VERSION)));
        char name[32];
        snprintf(name, sizeof(name), "%016llx", static_cast<unsigned long long>(h));
        return root + ".shaders/" + name;
    }
    // The finished program, or 0. Runs on either context.
    GLuint build(const char* vs, const char* fs, const char* name) const {
        if (!vs || !fs) {
            LOGE("Battle: no shader %s", name);
            return 0;
        }
        const GLuint id = glCreateProgram();
        GLint ok = 0, formats = 0;
        glGetIntegerv(GL_NUM_PROGRAM_BINARY_FORMATS, &formats);
        const std::string path = formats ? cachePath(vs, fs) : "";
        Bytes kept;
        if (formats && readFile(path, kept) && kept.size() > 4) {
            GLenum format;
            memcpy(&format, kept.data(), 4);
            glProgramBinary(id, format, kept.data() + 4, static_cast<GLsizei>(kept.size() - 4));
            glGetProgramiv(id, GL_LINK_STATUS, &ok);
            while (glGetError()) {}
        }
        if (!ok) {
            const GLuint v = compile(GL_VERTEX_SHADER, vs, name), f = compile(GL_FRAGMENT_SHADER, fs, name);
            glAttachShader(id, v);
            glAttachShader(id, f);
            if (formats) glProgramParameteri(id, GL_PROGRAM_BINARY_RETRIEVABLE_HINT, GL_TRUE);
            glLinkProgram(id);
            glDeleteShader(v);
            glDeleteShader(f);
            glGetProgramiv(id, GL_LINK_STATUS, &ok);
            GLint size = 0;
            if (ok && formats) glGetProgramiv(id, GL_PROGRAM_BINARY_LENGTH, &size);
            if (size > 0) {
                Bytes out(static_cast<size_t>(size) + 4);
                GLenum format = 0;
                glGetProgramBinary(id, size, nullptr, &format, out.data() + 4);
                memcpy(out.data(), &format, 4);
                mkdir((root + ".shaders").c_str(), 0755);
                const std::string draft = path + ".tmp";
                if (FILE* file = fopen(draft.c_str(), "wb")) {
                    const bool whole = fwrite(out.data(), 1, out.size(), file) == out.size();
                    if (fclose(file) == 0 && whole) rename(draft.c_str(), path.c_str());
                    else remove(draft.c_str());
                }
            }
        }
        if (!ok) {
            char log[2048] = "";
            glGetProgramInfoLog(id, sizeof(log), nullptr, log);
            LOGE("Battle program %s: %s", name, log);
            glDeleteProgram(id);
            return 0;
        }
        return id;
    }
    static void adopt(Program& p) {
        const char* blocks[] = {"SceneBlock", "BoneBlock"};
        for (int i = 0; i < 2; ++i) {
            const GLuint b = glGetUniformBlockIndex(p.id, blocks[i]);
            if (b != GL_INVALID_INDEX) glUniformBlockBinding(p.id, b, static_cast<GLuint>(1 + i));
        }
        glUseProgram(p.id);
        static const char* units[] = {"uPaint", "uShadow", "uProbes", "uImage", "uFar", "uSpare", "uGame", "uMask"};
        for (int i = 0; i < 8; ++i) glUniform1i(p.at(units[i]), i);
    }
    // One of the fixed names, or v_ or c_ (shadows) + arena_material_actor.
    Program& program(const std::string& name) { return programs[name]; }
    bool have(const std::string& name) {
        const auto it = programs.find(name);
        return it != programs.end() && it->second.id && !it->second.failed;
    }
    static void sources(const std::string& n, const char*& vs, const char*& fs) {
        vs = kScreenVS;
        if (n == "sky") vs = kSkyVS, fs = textOf("s_sky");
        else if (n == "ink") vs = kInkVS, fs = textOf("i_ink");
        else if (n == "half") fs = kHalfFS;
        else if (n == "blur") fs = kBlurFS;
        else if (n == "lens") fs = kLensFS;
        else if (n == "overlay") fs = kOverlayFS;
        else {
            vs = textOf(n);
            fs = n[0] == 'c' ? kShadeFS : textOf("f" + n.substr(1));
        }
    }
    // The generated shaders of scenery and sky, with the distance behind the fighters as their alpha.
    static std::string softened(const std::string& name, const char* fs) {
        std::string t = fs;
        const bool sky = name == "sky";
        if (!sky && (name[0] != 'v' || name.size() < 2 || name.compare(name.size() - 2, 2, "_0") != 0)) return t;
        const size_t line = t.find('\n') + 1, end = t.rfind('}');
        t.insert(end, sky ? "oColor.a = " SOFT ";\n"
                          : "float soft_ = clamp((dot(vWorld.xz, uBlur.xy)-uBlur.z)*uBlur.w, 0.0, 1.0);\noColor.a = " SOFT "*soft_*soft_*(3.0-2.0*soft_);\n");
        if (!sky) t.insert(line, "uniform highp vec4 uBlur;\n");
        return t;
    }
    void startBuilder() {
        display = eglGetCurrentDisplay();
        const EGLContext here = eglGetCurrentContext();
        EGLint id = 0, count = 0;
        EGLConfig config = nullptr;
        eglQueryContext(display, here, EGL_CONFIG_ID, &id);
        const EGLint pick[] = {EGL_CONFIG_ID, id, EGL_NONE};
        if (!eglChooseConfig(display, pick, &config, 1, &count) || count < 1) return;
        const EGLint version[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
        side = eglCreateContext(display, config, here, version);
        if (side == EGL_NO_CONTEXT) return;
        EGLint kinds = 0;
        eglGetConfigAttrib(display, config, EGL_SURFACE_TYPE, &kinds);
        if (kinds & EGL_PBUFFER_BIT) {
            const EGLint tiny[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
            sideSurface = eglCreatePbufferSurface(display, config, tiny);
        }
        // Without a surface this needs EGL_KHR_surfaceless_context, which nearly every phone has.
        buildStop = false;
        buildAside = true;
        builder = std::thread([this] {
            if (!eglMakeCurrent(display, sideSurface, sideSurface, side)) {
                std::lock_guard<std::mutex> hold(buildLock);
                buildAside = false;
                return;
            }
            for (;;) {
                std::string name;
                {
                    std::unique_lock<std::mutex> hold(buildLock);
                    buildWake.wait(hold, [&] { return buildStop || !toBuild.empty(); });
                    if (buildStop) break;
                    name = toBuild.front();
                    toBuild.pop_front();
                }
                const char *vs = nullptr, *fs = nullptr;
                sources(name, vs, fs);
                const std::string text = fs ? softened(name, fs) : std::string();
                const GLuint made = build(vs, fs ? text.c_str() : nullptr, name.c_str());
                glFinish();   // visible to the other context from here on
                std::lock_guard<std::mutex> hold(buildLock);
                built.push_back({name, made});
            }
            eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
            eglReleaseThread();
        });
    }
    void stopBuilder() {
        {
            std::lock_guard<std::mutex> hold(buildLock);
            buildStop = true;
        }
        buildWake.notify_all();
        if (builder.joinable()) builder.join();
        if (sideSurface != EGL_NO_SURFACE) eglDestroySurface(display, sideSurface);
        if (side != EGL_NO_CONTEXT) eglDestroyContext(display, side);
        sideSurface = EGL_NO_SURFACE;
        side = EGL_NO_CONTEXT;
        buildAside = false;
        toBuild.clear();
        building.clear();
        built.clear();
    }
    // Asks for the missing programs. True when none is missing.
    bool prepare(const std::vector<std::string>& names) {
        bool all = true, aside;
        std::vector<Work> done;
        {
            std::lock_guard<std::mutex> hold(buildLock);
            done.swap(built);
            aside = buildAside;
            for (const Work& w : done) building.erase(w.name);
        }
        for (const Work& w : done) {
            Program& p = programs[w.name];
            p.id = w.id;
            p.failed = !w.id;
            if (w.id) adopt(p);
        }
        for (const std::string& n : names) {
            Program& p = programs[n];
            if (p.id || p.failed) continue;
            all = false;
            if (aside) {
                std::lock_guard<std::mutex> hold(buildLock);
                if (building.insert(n).second) toBuild.push_back(n);
                buildWake.notify_one();
                continue;
            }
            const char *vs = nullptr, *fs = nullptr;
            sources(n, vs, fs);
            const std::string text = fs ? softened(n, fs) : std::string();
            p.id = build(vs, fs ? text.c_str() : nullptr, n.c_str());
            p.failed = !p.id;
            if (p.id) adopt(p);
            return false;
        }
        return all;
    }

    std::string key(bool cast, int material, int kind) const {
        return std::string(cast ? "c_" : "v_") + (arena.empty() ? "meadow" : arena) + "_" + std::to_string(material) + "_" + std::to_string(kind);
    }
    static int classOf(const SdActor& a) {
        return a.slot >= 401 && a.slot <= 403 ? 401 : a.creature ? 256 : 410;
    }
    static int materialOf(const SdActor& a) { return a.slot >= 401 && a.slot <= 403 ? 12 : 8; }
    bool floorPart(const Chunk& c, bool clean) const {
        if (!isScenery(c)) return false;
        if (arena.empty()) return c.material == 0 || c.material == 10 || c.material == 11 || (!clean && c.material == 1);
        return true;
    }

    bool setup() {
        if (glReady) return true;
        glGenVertexArrays(1, &vao);
        glGenVertexArrays(1, &blank);
        glGenBuffers(2, sceneBuffer);
        glGenBuffers(1, &boneBuffer);
        glGenBuffers(1, &inkBuffer);
        glGenTextures(1, &white);
        bind(Paint, white);
        const uint32_t dot = 0xffffffff;
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, &dot);
        filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_REPEAT);
        glGenTextures(1, &probes);
        bind(Probes, probes, GL_TEXTURE_3D);
        const Bytes even(80 * 80 * 16 * 4, 127);
        glTexImage3D(GL_TEXTURE_3D, 0, GL_RGBA8, 80, 80, 16, 0, GL_RGBA, GL_UNSIGNED_BYTE, even.data());
        filter(GL_TEXTURE_3D, GL_LINEAR, GL_LINEAR, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_3D, GL_TEXTURE_WRAP_R, GL_CLAMP_TO_EDGE);
        glGenTextures(1, &maskTex);
        bind(Mask, maskTex);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, 240, 160, 0, GL_RED, GL_UNSIGNED_BYTE, nullptr);
        filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_CLAMP_TO_EDGE);
        glGenTextures(1, &shadowTex);
        bind(Shadow, shadowTex);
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
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) LOGE("Battle: incomplete shadow");
        glGenTextures(1, &stillTex);
        bind(Spare, stillTex);
        glTexStorage2D(GL_TEXTURE_2D, 1, GL_DEPTH_COMPONENT24, kShadowSize, kShadowSize);
        filter(GL_TEXTURE_2D, GL_NEAREST, GL_NEAREST, GL_CLAMP_TO_EDGE);
        glGenFramebuffers(1, &stillFbo);
        glBindFramebuffer(GL_FRAMEBUFFER, stillFbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, stillTex, 0);
        glDrawBuffers(1, &none);
        glReadBuffer(GL_NONE);
        stillFor.clear();
        const char* able = reinterpret_cast<const char*>(glGetString(GL_EXTENSIONS));
        if (able && strstr(able, "GL_EXT_multisampled_render_to_texture")) {
            attachMultisampled = reinterpret_cast<PFNGLFRAMEBUFFERTEXTURE2DMULTISAMPLEEXTPROC>(eglGetProcAddress("glFramebufferTexture2DMultisampleEXT"));
            storeMultisampled = reinterpret_cast<PFNGLRENDERBUFFERSTORAGEMULTISAMPLEEXTPROC>(eglGetProcAddress("glRenderbufferStorageMultisampleEXT"));
        }
        timers = able && strstr(able, "GL_EXT_disjoint_timer_query");
        if (timers) glGenQueries(4, queries);
        asked4 = answered = 0;
        startBuilder();
        return glReady = true;
    }

    void dropTarget() {
        for (GLuint* f : {&msFbo, &outFbo, &halfFbo[0], &halfFbo[1]}) if (*f) glDeleteFramebuffers(1, f);
        for (GLuint* r : {&msColor, &msDepth}) if (*r) glDeleteRenderbuffers(1, r);
        for (GLuint* t : {&outTex, &halfTex[0], &halfTex[1]}) if (*t) glDeleteTextures(1, t);
        msFbo = outFbo = msColor = msDepth = outTex = halfFbo[0] = halfFbo[1] = halfTex[0] = halfTex[1] = 0;
        targetW = targetH = 0;
    }
    void target(int w, int h) {
        if (w == targetW && h == targetH) return;
        dropTarget();
        targetW = w;
        targetH = h;
        GLint most = 0;
        glGetIntegerv(GL_MAX_SAMPLES, &most);
        const int samples = std::min(4, static_cast<int>(most));
        auto picture = [&](GLuint& fbo, GLuint& tex, int width, int height) {
            glGenTextures(1, &tex);
            bind(Picture, tex);
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_SRGB8_ALPHA8, width, height);
            filter(GL_TEXTURE_2D, GL_LINEAR, GL_LINEAR, GL_CLAMP_TO_EDGE);
            glGenFramebuffers(1, &fbo);
            glBindFramebuffer(GL_FRAMEBUFFER, fbo);
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
        };
        picture(halfFbo[0], halfTex[0], (w + 1) / 2, (h + 1) / 2);
        picture(halfFbo[1], halfTex[1], (w + 1) / 2, (h + 1) / 2);
        picture(outFbo, outTex, w, h);
        glGenRenderbuffers(1, &msDepth);
        glBindRenderbuffer(GL_RENDERBUFFER, msDepth);
        if (attachMultisampled && storeMultisampled) {
            // The phone smooths edges within its tile memory. Nothing larger ever reaches main memory.
            storeMultisampled(GL_RENDERBUFFER, samples, GL_DEPTH_COMPONENT24, w, h);
            attachMultisampled(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, outTex, 0, samples);
            glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, msDepth);
            if (glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE) return;
            glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, 0);
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, outTex, 0);
        }
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH_COMPONENT24, w, h);
        glGenRenderbuffers(1, &msColor);
        glBindRenderbuffer(GL_RENDERBUFFER, msColor);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_SRGB8_ALPHA8, w, h);
        glGenFramebuffers(1, &msFbo);
        glBindFramebuffer(GL_FRAMEBUFFER, msFbo);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, msColor);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, msDepth);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) LOGE("Battle: incomplete target");
    }

    // Reads how long earlier pictures took, and chooses the size of the next ones.
    void adapt() {
        while (timers && answered < asked4) {
            GLuint ready = 0, ns = 0;
            glGetQueryObjectuiv(queries[answered % 4], GL_QUERY_RESULT_AVAILABLE, &ready);
            if (!ready) break;
            glGetQueryObjectuiv(queries[answered++ % 4], GL_QUERY_RESULT, &ns);
            GLint disjoint = 0;
            glGetIntegerv(GL_GPU_DISJOINT_EXT, &disjoint);
            const float ms = static_cast<float>(ns) * 1e-6f;
            if (!disjoint && ms > 0.05f && ms < 500) busy = busy > 0 ? busy + (ms - busy) * 0.15f : ms;
        }
        if (++sinceChange < 24 || busy <= 0) return;
        const bool over = busy > 12.f, under = busy < 7.f && sinceChange > 180;
        if (!over && !under) return;
        const float want = std::clamp(pixels * std::clamp(9.5f / busy, 0.45f, 1.25f), kFewest, 2.4e6f);
        if (std::fabs(want / pixels - 1) > 0.08f) {
            pixels = want;
            busy = 0;
        }
        sinceChange = 0;
    }
    static constexpr float kFewest = 0.45e6f;
    // Without a clock on the GPU: the game noticed that pictures come late.
    void late() {
        if (timers && busy > 0) return;
        if (sinceChange < 24) return;
        pixels = std::max(kFewest, pixels * 0.75f);
        sinceChange = 0;
    }
    bool struggling() const { return pixels <= kFewest * 1.1f && busy > 15; }

    bool update(const SdBattle& b) {
        ++clock;
        const SdInk* strokes = b.ink;
        now = b;
        ink.assign(strokes, strokes + std::max(0, b.inkCount));
        now.ink = nullptr;
        const char* name = b.arena < 0 ? "" : sd_arena_name(b.arena);
        std::string place = name ? name : "";
        const size_t tail = place.find("Arena");
        if (tail != std::string::npos) place.resize(tail);
        if (place != arena) eased = shown = false;
        arena = place;
        if (!setup()) return false;

        std::vector<std::shared_ptr<Model>> need;
        bool all = true;
        auto want = [&](const std::string& n) {
            auto m = model(n);
            if (!m) all = false;
            else if (!m->ok) {}   // drawn without it
            else need.push_back(m);
        };
        want("rescue");
        if (!arena.empty()) want(arena + "Arena");
        for (int i = 0; i < b.actorCount; ++i) want(path(b.actors[i]));
        for (auto& m : need)
            if (!m->ready) {
                send(*m);
                all = all && m->ready;
                break;
            }
        for (auto& m : need) all = all && m->ready;
        // Forget what has not been on screen for a while.
        for (auto it = models.begin(); models.size() > 8 && it != models.end();) {
            if (it->first != "rescue" && clock - it->second->used > 600) {
                forget(*it->second);
                it = models.erase(it);
            } else ++it;
        }

        std::vector<std::string> names = {"ink", "half", "blur", "lens", "overlay", "sky"}, later;
        const auto floor = models.find(arena.empty() ? "rescue" : arena + "Arena");
        const bool floorReady = floor != models.end() && floor->second->ready;
        if (floor != models.end()) {
            const bool clean = meadowIsClean(*floor->second);
            for (const Chunk& c : floor->second->chunks) {
                if (!floorPart(c, clean)) continue;
                names.push_back(key(false, c.material, 0));
                if (castsHere(c.material)) names.push_back(key(true, c.material, 0));
            }
        }
        for (int i = 0; i < 2; ++i) names.push_back(key(i, 8, 256));
        for (int k = 0; k < b.actorCount; ++k)
            for (int i = 0; i < 2; ++i) names.push_back(key(i, materialOf(b.actors[k]), classOf(b.actors[k])));
        // Whoever may still come on: a ball, a trainer.
        for (int i = 0; i < 2; ++i) {
            later.push_back(key(i, 12, 401));
            later.push_back(key(i, 8, 410));
        }
        const bool built = prepare(names);
        if (built) prepare(later);
        if (built && all) shown = true;
        // Once the fight is on screen it stays there. Someone new appears as soon as they are loaded.
        return shown && floorReady && have("lens") && have("half") && have("blur") && have("overlay");
    }
    // Ahead of the first battle: what all of them share.
    void warm() {
        ++clock;
        shown = false;
        if (!setup()) return;
        if (!model("rescue")) return;
        if (!send(*models["rescue"])) return;
        std::vector<std::string> names = {"ink", "half", "blur", "lens", "overlay", "sky"};
        const std::string was = arena;
        arena.clear();
        for (int m : {0, 10, 11})
            for (int i = 0; i < 2; ++i)
                if (!i || castsHere(m)) names.push_back(key(i, m, 0));
        for (int i = 0; i < 2; ++i) {
            names.push_back(key(i, 8, 256));
            names.push_back(key(i, 8, 410));
            names.push_back(key(i, 12, 401));
        }
        arena = was;
        prepare(names);
    }
    static bool meadowIsClean(const Model& m) {
        for (const Chunk& c : m.chunks)
            if (c.actor == 0 && (c.material == 10 || c.material == 11)) return true;
        return false;
    }
    bool castsHere(int material) const {
        if (material == 1 || material == 6 || material == 7 || material == 10) return false;
        if (material == 14 || material == 41) return arena != "league" && material != 41;
        return true;
    }
    static std::string path(const SdActor& a) { return std::string(a.path, strnlen(a.path, sizeof(a.path))); }

    void arrays(const Model& m, const Chunk& c, int pose, int next) {
        glBindBuffer(GL_ARRAY_BUFFER, m.buffer);
        const size_t a = c.vertex + static_cast<size_t>(pose) * c.stride, b = c.vertex + static_cast<size_t>(next) * c.stride;
        glVertexAttribPointer(0, 3, GL_SHORT, GL_FALSE, kVertex, offset(a));
        glVertexAttribPointer(1, 2, GL_SHORT, GL_FALSE, kVertex, offset(a + 6));
        glVertexAttribPointer(2, 4, GL_UNSIGNED_BYTE, GL_FALSE, kVertex, offset(a + 10));
        glVertexAttribPointer(3, 4, GL_UNSIGNED_BYTE, GL_FALSE, kVertex, offset(a + 14));
        glVertexAttribPointer(4, 1, GL_UNSIGNED_SHORT, GL_FALSE, kVertex, offset(a + 18));
        glVertexAttribPointer(5, 3, GL_SHORT, GL_FALSE, kVertex, offset(b));
        glVertexAttribPointer(6, 4, GL_UNSIGNED_BYTE, GL_FALSE, kVertex, offset(b + 10));
        for (int i = 0; i < 7; ++i) glEnableVertexAttribArray(i);
        for (int i = 7; i < 9; ++i) {
            if (c.skin >= 0) {
                glEnableVertexAttribArray(i);
                glVertexAttribPointer(i, 4, GL_UNSIGNED_BYTE, GL_FALSE, kSkin, offset(c.skin + 4 * (i - 7)));
            } else {
                glDisableVertexAttribArray(i);
                glVertexAttrib4f(i, 0, 0, 0, 0);
            }
        }
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, m.buffer);
    }
    void mesh(const Model& m, const Chunk& c, int pose, int next) {
        arrays(m, c, pose, next);
        glDrawElements(GL_TRIANGLES, static_cast<GLsizei>(c.count), GL_UNSIGNED_INT, offset(c.start));
    }
    static bool inPicture(const float* clip, const Chunk::Piece& p) {
        // Outside when all corners lie beyond the same side.
        int out[5] = {0, 0, 0, 0, 0};
        for (int i = 0; i < 8; ++i) {
            const float v[3] = {i & 1 ? p.high[0] : p.low[0], i & 2 ? p.high[1] : p.low[1], i & 4 ? p.high[2] : p.low[2]};
            float q[4];
            for (int k = 0; k < 4; ++k) q[k] = clip[k] * v[0] + clip[4 + k] * v[1] + clip[8 + k] * v[2] + clip[12 + k];
            out[0] += q[0] < -q[3];
            out[1] += q[0] > q[3];
            out[2] += q[1] < -q[3];
            out[3] += q[1] > q[3];
            out[4] += q[3] < 0.01f;
        }
        for (int n : out) if (n == 8) return false;
        return true;
    }
    std::vector<std::pair<float, const Chunk::Piece*>> order;

    size_t drawn = 0;   // faces in the last picture
    void drawFloor(bool cast) {
        const auto it = models.find(arena.empty() ? "rescue" : arena + "Arena");
        if (it == models.end() || !it->second->ready) return;
        const Model& m = *it->second;
        const bool clean = meadowIsClean(m);
        glBindBufferBase(GL_UNIFORM_BUFFER, 1, sceneBuffer[arena.empty() ? 0 : 1]);
        for (const Chunk& c : m.chunks) {
            if (!floorPart(c, clean) || (cast && !castsHere(c.material))) continue;
            const std::string k = key(cast, c.material, 0);
            if (!have(k)) continue;
            Program& p = program(k);
            glUseProgram(p.id);
            const GLuint t = c.tex < static_cast<int>(m.textures.size()) ? m.textures[c.tex] : 0;
            bind(Paint, t ? t : white);
            glUniform1f(p.at("draw_.uTextured"), t ? 1.f : 0.f);
            if (!cast) glUniform4fv(p.at("uBlur"), 1, blur[arena.empty() ? 0 : 1]);
            if (cast || c.pieces.empty()) {
                mesh(m, c, 0, 0);
                drawn += c.count / 3;
                continue;
            }
            arrays(m, c, 0, 0);
            order.clear();
            const SceneBlock& f = arena.empty() ? plain : wide;   // only arenas are enlarged
            for (const Chunk::Piece& q : c.pieces)
                if (inPicture(f.clip, q)) {
                    const float x = (q.low[0] + q.high[0]) / 2 - f.eye[0], z = (q.low[2] + q.high[2]) / 2 - f.eye[2];
                    order.push_back({x * x + z * z, &q});
                }
            // What is near hides the rest.
            std::sort(order.begin(), order.end(), [](auto& a, auto& b) { return a.first < b.first; });
            for (auto& q : order) {
                glDrawElements(GL_TRIANGLES, static_cast<GLsizei>(q.second->count), GL_UNSIGNED_INT, offset(c.start + 4ull * q.second->start));
                drawn += q.second->count / 3;
            }
        }
    }

    void drawActors(bool cast) {
        glBindBufferBase(GL_UNIFORM_BUFFER, 1, sceneBuffer[0]);
        for (int i = 0; i < now.actorCount; ++i) {
            const SdActor& a = now.actors[i];
            const auto it = models.find(path(a));
            if (it == models.end() || !it->second->ready) continue;
            const Model& m = *it->second;
            const std::string k = key(cast, materialOf(a), classOf(a));
            if (!have(k)) continue;
            Program& p = program(k);
            glUseProgram(p.id);
            glBindBuffer(GL_UNIFORM_BUFFER, boneBuffer);
            glBufferData(GL_UNIFORM_BUFFER, sizeof(a.palette), a.palette, GL_STREAM_DRAW);
            glBindBufferBase(GL_UNIFORM_BUFFER, 2, boneBuffer);
            for (const Chunk& c : m.chunks) {
                if (c.actor != a.actor) continue;
                int pose = 0, next = 0;
                float blend = 0, flash = a.flash;
                if (c.poses > 1) {
                    if (a.slot == 410 || a.slot == 8135) {
                        pose = std::max(0, std::min(c.poses - 2, static_cast<int>(a.phase)));
                        blend = a.phase - pose;
                        next = pose + 1;
                    }
                    flash = 1 - a.weight;
                }
                float action[4] = {a.action[0], a.action[1], a.action[2], a.action[3]};
                float expression[4] = {0, 0, 0, 0};
                if (a.bones > 0 && c.skin >= 0) {
                    const bool eyes = (c.actor == 277 && c.tex == 2) || (c.actor == 280 && c.tex == 4) ||
                                      (c.actor == 283 && c.tex == 6) || (c.actor == 288 && c.tex == 7);
                    action[0] = eyes ? a.eyes[0] : 0;
                    action[1] = eyes ? a.eyes[1] : 0;
                    action[2] = 0;
                    action[3] = 1;
                }
                if (c.tex > 0 && c.tex < a.faceCount && c.tex < SdMaxFaces) {
                    const float* f = a.faces[c.tex];
                    if (f[0] == 0) expression[0] = f[1], expression[1] = f[2];
                    else action[0] = f[1], action[1] = f[2], action[3] = 2;
                }
                if (a.shine > 0) expression[3] = a.shine, action[2] = a.tall;
                if (a.drop != 0) expression[2] = a.drop;
                glUniform4f(p.at("draw_.uPose"), a.x, a.z, a.yaw, blend);
                glUniform4f(p.at("draw_.uMotion"), a.lift, a.scale, a.tilt, flash);
                glUniform4fv(p.at("draw_.uAction"), 1, action);
                glUniform4fv(p.at("draw_.uExpression"), 1, expression);
                const GLuint t = c.tex < static_cast<int>(m.textures.size()) ? m.textures[c.tex] : 0;
                drawn += c.count / 3;
                glUniform1f(p.at("draw_.uTextured"), t ? 1.f : 0.f);
                bind(Paint, t ? t : white);
                mesh(m, c, pose, next);
            }
        }
    }

    // Vertical size of one unit, leaving out what only shifts the picture.
    static float tall(const float* c) {
        const float n = c[3] * c[3] + c[7] * c[7] + c[11] * c[11], d = (c[1] * c[3] + c[5] * c[7] + c[9] * c[11]) / std::max(1e-9f, n);
        const float x = c[1] - d * c[3], y = c[5] - d * c[7], z = c[9] - d * c[11];
        return std::sqrt(x * x + y * y + z * z);
    }
    // Where the blur behind the two begins. Follows superdream's MeadowFocus.
    struct Focus { float axis[2], from, reach; };
    Focus focus(int h) {
        Focus f{};
        const float* c = now.clip;
        float ax = c[3], az = c[11];
        const float n = std::max(1e-6f, std::sqrt(ax * ax + az * az));
        ax /= n;
        az /= n;
        const float a = now.foes[0] * ax + now.foes[1] * az, b = now.foes[2] * ax + now.foes[3] * az;
        const float low = std::min(a, b), high = std::max(a, b);
        if (!eased || std::hypot(band[0] - low, band[1] - high) > 12) band[0] = low, band[1] = high, eased = true;
        band[0] = std::min(band[0] + (low - band[0]) * 0.12f, low + 2);
        band[1] = std::max(band[1] + (high - band[1]) * 0.12f, high - 2);
        float near = 1e9f;
        for (int i = 0; i < 2; ++i)
            near = std::min(near, c[3] * now.foes[2 * i] + c[7] * 0.5f + c[11] * now.foes[2 * i + 1] + c[15]);
        near = std::max(near, 0.1f);
        const float tile = tall(c) / near * static_cast<float>(h) * 0.5f;
        f.axis[0] = ax, f.axis[1] = az, f.from = band[1];
        f.reach = 0.0048f * tile;
        return f;
    }
    static void screen() { glDrawArrays(GL_TRIANGLES, 0, 3); }

    void draw(const View& view, const GbaMemory* memory, GLuint game, bool swap, float most) {
        if (view.width < 2 || view.height < 2) return;
        adapt();
        const float scale = most < 0 ? -most : std::min(1.f, std::sqrt(pixels / (static_cast<float>(view.width) * view.height)));
        const int w = std::max(2, static_cast<int>(view.width * scale)), h = std::max(2, static_cast<int>(view.height * scale));
        const bool timed = timers && asked4 - answered < 4;
        if (timed) glBeginQuery(GL_TIME_ELAPSED_EXT, queries[asked4 % 4]);
        drawn = 0;
        // The fight goes above the text box, and the scene simply continues behind the box.
        if (memory) {
            const float room = battleRoom(view);
            for (int c = 0; c < 4; ++c) now.clip[4 * c + 1] = now.clip[4 * c + 1] * room + (1 - room) * now.clip[4 * c + 3];
        }
        SceneBlock& scene = plain;
        memcpy(scene.clip, now.clip, 64);
        memcpy(scene.sun, now.light, 64);
        memcpy(scene.player, now.player, 16);
        memcpy(scene.eye, now.eye, 16);
        memcpy(scene.contacts, now.contacts, 64);
        memcpy(scene.source, now.source, 16);
        memcpy(scene.impulse, now.impulse, 16);
        memcpy(scene.tint, now.tint, 16);
        memcpy(scene.tracks, now.tracks, 128);
        memcpy(scene.fronts, now.fronts, 48);
        memcpy(scene.direction, now.direction, 16);
        memcpy(scene.dojo, now.dojo, 16);
        memcpy(scene.tide, now.tide, 16);
        memcpy(scene.bather, now.bather, 16);
        memcpy(scene.sea, now.sea, 16);
        wide = enlarged(scene, now.spread);
        const Focus f = focus(h);
        // Where softness begins behind the further one, and how fast it grows.
        for (int i = 0; i < 2; ++i) {
            const float k = i ? now.spread : 1;   // the floor's own places are not enlarged yet
            const float middle = kMiddle[0] * f.axis[0] + kMiddle[1] * f.axis[1];
            blur[i][0] = f.axis[0] * k;
            blur[i][1] = f.axis[1] * k;
            blur[i][2] = f.from + 1.6f - middle * (1 - k);
            blur[i][3] = 1 / (9 - 1.6f);
        }
        const SceneBlock* both[2] = {&scene, &wide};
        for (int i = 0; i < 2; ++i) {
            glBindBuffer(GL_UNIFORM_BUFFER, sceneBuffer[i]);
            glBufferData(GL_UNIFORM_BUFFER, sizeof(SceneBlock), both[i], GL_STREAM_DRAW);
        }
        target(w, h);
        glBindVertexArray(vao);
        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LEQUAL);
        glDepthMask(GL_TRUE);
        glDisable(GL_BLEND);
        glDisable(GL_CULL_FACE);
        glDisable(GL_SCISSOR_TEST);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        bind(Probes, probes, GL_TEXTURE_3D);

        // Shadows. Those of the scenery hardly ever change, so they are kept.
        bind(Shadow, 0);
        bind(Spare, 0);
        glViewport(0, 0, kShadowSize, kShadowSize);
        glEnable(GL_POLYGON_OFFSET_FILL);
        glPolygonOffset(1.1f, 2.f);
        const float* sun = arena.empty() ? plain.sun : wide.sun;
        const bool moving = arena == "turbine";
        const std::string place = arena + (floorCasts() ? "" : "?");
        if (!moving && (stillFor != place || memcmp(stillSun, sun, 64))) {
            glBindFramebuffer(GL_FRAMEBUFFER, stillFbo);
            glClear(GL_DEPTH_BUFFER_BIT);
            drawFloor(true);
            stillFor = place;
            memcpy(stillSun, sun, 64);
        }
        if (!moving) {
            glBindFramebuffer(GL_READ_FRAMEBUFFER, stillFbo);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, shadowFbo);
            glBlitFramebuffer(0, 0, kShadowSize, kShadowSize, 0, 0, kShadowSize, kShadowSize, GL_DEPTH_BUFFER_BIT, GL_NEAREST);
            glBindFramebuffer(GL_FRAMEBUFFER, shadowFbo);
        } else {
            glBindFramebuffer(GL_FRAMEBUFFER, shadowFbo);
            glClear(GL_DEPTH_BUFFER_BIT);
            drawFloor(true);
        }
        drawActors(true);
        glDisable(GL_POLYGON_OFFSET_FILL);

        // The scene
        glBindFramebuffer(GL_FRAMEBUFFER, msFbo ? msFbo : outFbo);
        glViewport(0, 0, w, h);
        if (arena == "league") glClearColor(0.003f, 0.002f, 0.008f, 0);
        else glClearColor(0.52f, 0.78f, 1.f, 0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        bind(Shadow, shadowTex);
        drawActors(false);
        drawFloor(false);
        if (arena != "league" && have("sky")) {
            glBindVertexArray(blank);
            Program& p = program("sky");
            glUseProgram(p.id);
            glUniformMatrix4fv(p.at("uBack"), 1, GL_FALSE, inverse(from(now.clip)).m);
            screen();
        }
        if (!ink.empty() && have("ink")) {
            glBindVertexArray(vao);
            for (int i = 0; i < 9; ++i) glDisableVertexAttribArray(i);
            Program& p = program("ink");
            glUseProgram(p.id);
            glUniformMatrix4fv(p.at("uView"), 1, GL_FALSE, now.clip);
            glBindBuffer(GL_ARRAY_BUFFER, inkBuffer);
            glBufferData(GL_ARRAY_BUFFER, static_cast<GLsizeiptr>(ink.size() * sizeof(SdInk)), ink.data(), GL_STREAM_DRAW);
            glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, sizeof(SdInk), offset(0));
            glVertexAttribPointer(1, 4, GL_FLOAT, GL_FALSE, sizeof(SdInk), offset(16));
            glVertexAttribPointer(2, 4, GL_FLOAT, GL_FALSE, sizeof(SdInk), offset(32));
            for (int i = 0; i < 3; ++i) glEnableVertexAttribArray(i);
            glDepthMask(GL_FALSE);
            glEnable(GL_BLEND);
            // Alpha is the creatures' matte for the key line: strokes over it hide the line too.
            glBlendFuncSeparate(GL_ONE, GL_ONE_MINUS_SRC_ALPHA, GL_ZERO, GL_ONE_MINUS_SRC_ALPHA);
            glDrawArrays(GL_TRIANGLES, 0, static_cast<GLsizei>(ink.size()));
            glDisable(GL_BLEND);
            glDepthMask(GL_TRUE);
        }

        const GLenum drop[] = {GL_DEPTH_ATTACHMENT, GL_COLOR_ATTACHMENT0};
        if (msFbo) {
            glInvalidateFramebuffer(GL_FRAMEBUFFER, 1, drop);
            glBindFramebuffer(GL_READ_FRAMEBUFFER, msFbo);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, outFbo);
            glBlitFramebuffer(0, 0, w, h, 0, 0, w, h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
            glInvalidateFramebuffer(GL_READ_FRAMEBUFFER, 2, drop);
        } else {
            glInvalidateFramebuffer(GL_FRAMEBUFFER, 1, drop);
        }

        // The lens
        glBindVertexArray(blank);
        glDisable(GL_DEPTH_TEST);
        bind(Picture, outTex);
        glViewport(0, 0, (w + 1) / 2, (h + 1) / 2);
        glBindFramebuffer(GL_FRAMEBUFFER, halfFbo[0]);
        Program& half = program("half");
        glUseProgram(half.id);
        screen();
        glBindFramebuffer(GL_FRAMEBUFFER, halfFbo[1]);
        bind(Picture, halfTex[0]);
        Program& blur = program("blur");
        glUseProgram(blur.id);
        glUniform1f(blur.at("uReach"), f.reach);
        screen();

        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glViewport(view.x, view.y, view.width, view.height);
        bind(Picture, outTex);
        bind(Far, halfTex[1]);
        Program& lens = program("lens");
        glUseProgram(lens.id);
        glUniform1f(lens.at("uSoft"), 1);
        bend(lens, static_cast<float>(w) / h);
        float tint[4] = {1, 1, 1, 0};
        if (memory) fades(*memory, tint);
        glUniform4fv(lens.at("uTint"), 1, tint);
        screen();

        if (memory && game) {
            readBattleWindows(*memory, mask);
            bind(Mask, maskTex);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 240, 160, GL_RED, GL_UNSIGNED_BYTE, mask);
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
            glViewport(view.textX, view.textY, view.textWidth, view.textHeight);
            Program& over = program("overlay");
            glUseProgram(over.id);
            bind(Game, game);
            glUniform1i(over.at("uSwap"), swap ? 1 : 0);
            glUniform1f(over.at("uPart"), 1);
            screen();
            // Two against two has four HP boxes. They go smaller into the upper corners, or they'd hide who they belong to.
            const bool pairs = std::min(4u, memory->byte(0x0202406c)) > 2;
            const float k = pairs ? 0.66f : 1;
            const int bw = static_cast<int>(static_cast<float>(view.textWidth) * k), bh = static_cast<int>(static_cast<float>(view.textHeight) * k);
            const int topOfText = view.textY + view.textHeight, topOfView = std::max(topOfText, view.y + view.height);
            glViewport(view.textX, topOfView - bh, bw, bh);
            glUniform1f(over.at("uPart"), 0.5f);
            screen();
            if (pairs) {
                // The player's two begin at line 60 of the game's picture. Here they face the others at the top.
                glViewport(view.textX + view.textWidth - bw, topOfView - bh + bh * 57 / 160, bw, bh);
                glUniform1f(over.at("uPart"), 0.25f);
                screen();
            }
        }
        if (timed) {
            glEndQuery(GL_TIME_ELAPSED_EXT);
            ++asked4;
        }
        glActiveTexture(GL_TEXTURE0);
        glBindVertexArray(0);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        glViewport(0, 0, view.windowWidth, view.windowHeight);
    }
    // Everything that throws the scenery's shadows can be drawn by now.
    bool floorCasts() {
        const auto it = models.find(arena.empty() ? "rescue" : arena + "Arena");
        if (it == models.end() || !it->second->ready) return false;
        for (const Chunk& c : it->second->chunks)
            if (floorPart(c, true) && castsHere(c.material) && !have(key(true, c.material, 0))) return false;
        return true;
    }

    // The game darkens or whitens all of its palettes as battles begin and end. Single ones also
    // differ for other reasons, such as leftovers of the field or a flashing move.
    static void fades(const GbaMemory& m, float* tint) {
        float light = 0, white = 1;
        int seen = 0;
        for (int p = 0; p < 32; ++p) {
            int full = 0, shown = 0;
            for (int i = 1; i < 16; ++i) {
                const unsigned a = m.half(0x02037714 + 2 * (16 * p + i)), b = m.half(0x02037b14 + 2 * (16 * p + i));
                for (int c = 0; c < 3; ++c) {
                    full += (a >> (5 * c)) & 31;
                    shown += (b >> (5 * c)) & 31;
                }
            }
            if (full < 250) continue;
            ++seen;
            light = std::max(light, static_cast<float>(shown) / static_cast<float>(full));
            if (full < 1100) white = std::min(white, static_cast<float>(shown - full) / static_cast<float>(31 * 45 - full));
        }
        if (!seen) return;
        for (int c = 0; c < 3; ++c) tint[c] = light > 0.97f ? 1 : light;
        tint[3] = white < 0.03f ? 0 : std::min(1.f, white);
    }

    void bend(Program& p, float metric) {
        float wave[4] = {0, 0, 0, 0}, ripple[16] = {0};
        const Mat4 clip = from(now.clip);
        const float* c = now.clip;
        const float fy = tall(c);
        const float lens = 0.5f * fy;
        if (now.direction[3] > 0) {
            const float axis[4] = {now.direction[0], 0, now.direction[2], 0};
            float d[4];
            mul(clip, axis, d);
            const float nx = d[0] * metric, ny = -d[1], n = std::max(1e-6f, std::sqrt(nx * nx + ny * ny));
            ripple[12] = nx / n, ripple[13] = ny / n, ripple[14] = metric, ripple[15] = 1;
            for (int i = 0; i < 3; ++i) {
                const float at[4] = {now.fronts[4 * i], now.fronts[4 * i + 1], now.fronts[4 * i + 2], 1};
                float q[4];
                mul(clip, at, q);
                if (q[3] <= 0) continue;
                ripple[4 * i] = 0.5f + 0.5f * q[0] / q[3];
                ripple[4 * i + 1] = 0.5f - 0.5f * q[1] / q[3];
                ripple[4 * i + 2] = lens / q[3];
                ripple[4 * i + 3] = now.fronts[4 * i + 3];
            }
        }
        if (now.source[3] > 0 && now.source[3] < 14) {
            const float at[4] = {now.source[0], now.source[1], now.source[2], 1};
            const float u = (now.source[3] - 1) / 13, radius = (0.165f + 0.68f * u * (2 - u)) * now.impulse[3];
            float q[4];
            mul(clip, at, q);
            if (q[3] > 0) {
                wave[0] = 0.5f + 0.5f * q[0] / q[3];
                wave[1] = 0.5f - 0.5f * q[1] / q[3];
                wave[2] = radius * lens / q[3];
                wave[3] = (1 - u) * (1 - u) * lens / q[3];
            }
        }
        glUniform4fv(p.at("uWave"), 1, wave);
        glUniform4fv(p.at("uRipple"), 4, ripple);
    }

    void releaseGL(bool alive) {
        stopBuilder();
        if (alive) {
            for (auto& m : models) forget(*m.second);
            for (auto& p : programs) if (p.second.id) glDeleteProgram(p.second.id);
            dropTarget();
            if (timers) glDeleteQueries(4, queries);
            for (GLuint* t : {&white, &probes, &maskTex, &shadowTex, &stillTex}) if (*t) glDeleteTextures(1, t);
            for (GLuint* b : {&sceneBuffer[0], &sceneBuffer[1], &boneBuffer, &inkBuffer}) if (*b) glDeleteBuffers(1, b);
            for (GLuint* v : {&vao, &blank}) if (*v) glDeleteVertexArrays(1, v);
            if (shadowFbo) glDeleteFramebuffers(1, &shadowFbo);
            if (stillFbo) glDeleteFramebuffers(1, &stillFbo);
        }
        models.clear();
        programs.clear();
        msFbo = outFbo = msColor = msDepth = outTex = halfFbo[0] = halfFbo[1] = halfTex[0] = halfTex[1] = 0;
        stillTex = stillFbo = 0;
        stillFor.clear();
        shown = timers = false;
        busy = 0;
        white = probes = maskTex = shadowTex = shadowFbo = vao = blank = boneBuffer = inkBuffer = sceneBuffer[0] = sceneBuffer[1] = 0;
        targetW = targetH = 0;
        glReady = false;
    }
    void stop() {
        {
            std::lock_guard<std::mutex> hold(lock);
            stopping = true;
        }
        wake.notify_all();
        if (worker.joinable()) worker.join();
        stopping = false;
        wanted.clear();
        asked.clear();
        loaded.clear();
    }
};

Battle::Battle() : impl_(new Impl) {}
Battle::~Battle() { impl_->stop(); }
void Battle::open(const std::string& root) {
    impl_->stop();
    impl_->root = root;
    if (!root.empty()) impl_->worker = std::thread([d = impl_.get()] { d->run(); });
}
void Battle::warm() { if (!impl_->root.empty()) impl_->warm(); }
void Battle::close() { impl_->stop(); impl_->root.clear(); }
bool Battle::update(const SdBattle& b) { return !impl_->root.empty() && impl_->update(b); }
void Battle::draw(const View& v, const GbaMemory* m, unsigned game, bool swap, float scale) { impl_->draw(v, m, game, swap, scale); }
void Battle::late() { impl_->late(); }
bool Battle::struggling() const { return impl_->struggling(); }
void Battle::releaseGL(bool alive) { impl_->releaseGL(alive); }
std::string Battle::status() const {
    size_t ready = 0;
    for (const auto& m : impl_->models) ready += m.second->ready;
    return (impl_->arena.empty() ? "meadow" : impl_->arena) + ", " + std::to_string(ready) + "/" + std::to_string(impl_->models.size()) +
           " models, " + std::to_string(impl_->programs.size()) + " programs, " + std::to_string(impl_->ink.size() / 3) + " strokes, " + std::to_string(impl_->drawn / 1000) + "k faces, " +
           std::to_string(impl_->targetW) + "x" + std::to_string(impl_->targetH) + ", " + std::to_string(impl_->busy).substr(0, 5) + " ms";
}

}  // namespace e3d
