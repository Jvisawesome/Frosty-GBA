#include "renderer.h"

#include <algorithm>
#include <chrono>
#include <cmath>

#include "enhanced/world.h"
#include "log.h"

#ifdef __ANDROID__
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include <android/native_window.h>
#endif

namespace rp {

void Renderer::setSettings(const VideoSettings& s) {
    std::lock_guard<std::mutex> lock(settingsMutex_);
    settings_ = s;
}

void Renderer::setViewport(const Rect& r) {
    std::lock_guard<std::mutex> lock(settingsMutex_);
    viewport_ = r;
}

void Renderer::setAspect(float aspect) {
    std::lock_guard<std::mutex> lock(settingsMutex_);
    if (aspect > 0.1f) aspect_ = aspect;
}

void Renderer::setEnhanced(const std::string& root) {
    std::lock_guard<std::mutex> lock(settingsMutex_);
    enhancedRoot_ = root;
}

void Renderer::setEnhancedMemory(const e3d::GbaMemory& memory) {
    std::lock_guard<std::mutex> lock(settingsMutex_);
    memory_ = memory;
}

void Renderer::setEnhancedViewport(const Rect& r) {
    std::lock_guard<std::mutex> lock(settingsMutex_);
    enhancedViewport_ = r;
}

#ifdef __ANDROID__

namespace {

const char* kVertexShader = R"(#version 300 es
layout(location = 0) in vec2 aPos;
out vec2 vUV;
void main() {
    // Frame row 0 is the top of the picture.
    vUV = vec2(aPos.x * 0.5 + 0.5, 0.5 - aPos.y * 0.5);
    gl_Position = vec4(aPos, 0.0, 1.0);
}
)";

const char* kFragmentShader = R"(#version 300 es
precision highp float;
in vec2 vUV;
out vec4 outColor;

uniform sampler2D uCur;
uniform sampler2D uPrev;
uniform vec2 uTexSize;     // game image size in texels
uniform vec2 uOutSize;     // on-screen size in pixels
uniform int uFilter;       // 0 nearest, 1 bilinear, 2 sharp bilinear
uniform float uBlend;      // 0 = off, 0.5 = average with previous frame
uniform int uSwizzle;      // 1 when the texture holds BGRA (XRGB8888 frames)
uniform int uColor;        // 1 = LCD color correction

vec3 fetch(sampler2D t, vec2 uv) {
    vec3 c = texture(t, uv).rgb;
    return uSwizzle == 1 ? c.bgr : c;
}

// Pixels stay crisp, but each one is resized by a whole number and only the
// leftover fraction at the pixel edges is blended. No shimmering at odd scales.
vec2 sharpUV(vec2 uv) {
    vec2 scale = max(floor(uOutSize / uTexSize), vec2(1.0));
    vec2 texel = uv * uTexSize;
    vec2 base = floor(texel);
    vec2 offset = fract(texel) - 0.5;
    vec2 edge = 0.5 - 0.5 / scale;
    vec2 blended = (offset - clamp(offset, -edge, edge)) * scale + 0.5;
    return (base + blended) / uTexSize;
}

vec3 lcdCorrect(vec3 c) {
    vec3 lin = pow(c, vec3(2.2));
    mat3 m = mat3(0.80, 0.10, 0.08,    // column 0: contribution of red
                  0.16, 0.70, 0.14,    // column 1: contribution of green
                  0.04, 0.20, 0.78);   // column 2: contribution of blue
    return pow(clamp(m * lin, 0.0, 1.0), vec3(1.0 / 2.0));
}

void main() {
    vec2 uv = (uFilter == 2) ? sharpUV(vUV) : vUV;
    vec3 c = fetch(uCur, uv);
    if (uBlend > 0.0) c = mix(c, fetch(uPrev, uv), uBlend);
    if (uColor == 1) c = lcdCorrect(c);
    outColor = vec4(c, 1.0);
}
)";

GLuint compile(GLenum type, const char* src) {
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[1024];
        glGetShaderInfoLog(s, sizeof(log), nullptr, log);
        LOGE("Shader compile failed: %s", log);
        glDeleteShader(s);
        return 0;
    }
    return s;
}

}  // namespace

struct Renderer::Impl {
    EGLDisplay display = EGL_NO_DISPLAY;
    EGLConfig config = nullptr;
    EGLContext context = EGL_NO_CONTEXT;
    EGLSurface surface = EGL_NO_SURFACE;

    GLuint program = 0, vbo = 0, vao = 0;
    GLuint tex[2] = {0, 0};
    int cur = 0;
    unsigned texW = 0, texH = 0;
    bool texIs8888 = false;
    bool hasFrame = false;
    Filter appliedFilter = Filter::Nearest;
    bool filterApplied = false;

    // Enhanced mode
    e3d::World world;
    std::string worldRoot;
    float worldScale = 1.f;
    int worldPixels = 0;   // size of the area the scale was chosen for
    int lateFrames = 0;
    double lateSince = 0;

    GLint uTexSize = -1, uOutSize = -1, uFilter = -1, uBlend = -1, uSwizzle = -1, uColor = -1;

    bool initDisplay() {
        if (display != EGL_NO_DISPLAY) return context != EGL_NO_CONTEXT || initContext();
        display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        if (!eglInitialize(display, nullptr, nullptr)) {
            LOGE("eglInitialize failed");
            display = EGL_NO_DISPLAY;
            return false;
        }
        const EGLint attribs[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
                                  EGL_SURFACE_TYPE,    EGL_WINDOW_BIT,
                                  EGL_RED_SIZE,        8,
                                  EGL_GREEN_SIZE,      8,
                                  EGL_BLUE_SIZE,       8,
                                  EGL_DEPTH_SIZE,      0,
                                  EGL_NONE};
        EGLint n = 0;
        if (!eglChooseConfig(display, attribs, &config, 1, &n) || n < 1) {
            LOGE("eglChooseConfig failed");
            return false;
        }
        return initContext();
    }

    bool initContext() {
        const EGLint ctxAttribs[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
        context = eglCreateContext(display, config, EGL_NO_CONTEXT, ctxAttribs);
        if (context == EGL_NO_CONTEXT) {
            LOGE("eglCreateContext failed");
            return false;
        }
        return true;
    }

    bool initGL() {
        if (program) return true;
        GLuint vs = compile(GL_VERTEX_SHADER, kVertexShader);
        GLuint fs = compile(GL_FRAGMENT_SHADER, kFragmentShader);
        if (!vs || !fs) return false;
        program = glCreateProgram();
        glAttachShader(program, vs);
        glAttachShader(program, fs);
        glLinkProgram(program);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint ok = 0;
        glGetProgramiv(program, GL_LINK_STATUS, &ok);
        if (!ok) {
            LOGE("Program link failed");
            glDeleteProgram(program);
            program = 0;
            return false;
        }
        glUseProgram(program);
        glUniform1i(glGetUniformLocation(program, "uCur"), 0);
        glUniform1i(glGetUniformLocation(program, "uPrev"), 1);
        uTexSize = glGetUniformLocation(program, "uTexSize");
        uOutSize = glGetUniformLocation(program, "uOutSize");
        uFilter = glGetUniformLocation(program, "uFilter");
        uBlend = glGetUniformLocation(program, "uBlend");
        uSwizzle = glGetUniformLocation(program, "uSwizzle");
        uColor = glGetUniformLocation(program, "uColor");

        const float quad[] = {-1.f, -1.f, 1.f, -1.f, -1.f, 1.f, 1.f, 1.f};
        glGenVertexArrays(1, &vao);
        glBindVertexArray(vao);
        glGenBuffers(1, &vbo);
        glBindBuffer(GL_ARRAY_BUFFER, vbo);
        glBufferData(GL_ARRAY_BUFFER, sizeof(quad), quad, GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, nullptr);

        glGenTextures(2, tex);
        texW = texH = 0;
        filterApplied = false;
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_BLEND);
        return true;
    }

    void allocTextures(unsigned w, unsigned h, bool is8888) {
        for (GLuint t : tex) {
            glBindTexture(GL_TEXTURE_2D, t);
            if (is8888) {
                glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
            } else {
                glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB565, w, h, 0, GL_RGB,
                             GL_UNSIGNED_SHORT_5_6_5, nullptr);
            }
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        }
        texW = w;
        texH = h;
        texIs8888 = is8888;
        filterApplied = false;
        hasFrame = false;
    }

    void applyFilter(Filter f) {
        if (filterApplied && appliedFilter == f) return;
        GLint mode = (f == Filter::Nearest) ? GL_NEAREST : GL_LINEAR;
        for (GLuint t : tex) {
            glBindTexture(GL_TEXTURE_2D, t);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, mode);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, mode);
        }
        appliedFilter = f;
        filterApplied = true;
    }

    static void applyFilterTo(GLuint t, GLint mode) {
        glBindTexture(GL_TEXTURE_2D, t);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, mode);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, mode);
    }

    void destroyGL() {
        if (program) glDeleteProgram(program);
        if (vbo) glDeleteBuffers(1, &vbo);
        if (vao) glDeleteVertexArrays(1, &vao);
        if (tex[0]) glDeleteTextures(2, tex);
        program = vbo = vao = 0;
        tex[0] = tex[1] = 0;
    }
};

Renderer::Renderer() : impl_(new Impl) {}

Renderer::~Renderer() {
    detach();
    Impl& d = *impl_;
    d.world.releaseGL(false);
    if (d.display != EGL_NO_DISPLAY) {
        if (d.context != EGL_NO_CONTEXT) eglDestroyContext(d.display, d.context);
        eglTerminate(d.display);
    }
}

bool Renderer::hasSurface() const { return impl_->surface != EGL_NO_SURFACE; }

bool Renderer::attach(ANativeWindow* window) {
    Impl& d = *impl_;
    detach();
    if (!window || !d.initDisplay()) return false;
    d.surface = eglCreateWindowSurface(d.display, d.config, window, nullptr);
    if (d.surface == EGL_NO_SURFACE) {
        LOGE("eglCreateWindowSurface failed: 0x%x", eglGetError());
        return false;
    }
    if (!eglMakeCurrent(d.display, d.surface, d.surface, d.context)) {
        LOGE("eglMakeCurrent failed: 0x%x", eglGetError());
        eglDestroySurface(d.display, d.surface);
        d.surface = EGL_NO_SURFACE;
        return false;
    }
    // Frame pacing is done by the emulator clock, not vsync. With vsync on, a
    // 90/120 Hz phone would block at the wrong rate.
    eglSwapInterval(d.display, 0);
    return d.initGL();
}

void Renderer::detach() {
    Impl& d = *impl_;
    if (d.surface == EGL_NO_SURFACE) return;
    eglMakeCurrent(d.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroySurface(d.display, d.surface);
    d.surface = EGL_NO_SURFACE;
}

void Renderer::releaseCurrent() {
    Impl& d = *impl_;
    if (d.display != EGL_NO_DISPLAY)
        eglMakeCurrent(d.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
}

void Renderer::releaseEnhanced() {
    Impl& d = *impl_;
    setEnhanced("");
    setEnhancedMemory({});
    enhancedState_ = 0;
    if (!d.world.isOpen() && d.worldRoot.empty()) return;
    d.worldRoot.clear();
    // The window may be gone already. The context can still be used without one.
    const EGLSurface s = d.surface;
    if (d.context != EGL_NO_CONTEXT && eglMakeCurrent(d.display, s, s, d.context)) {
        d.world.releaseGL(true);
        glFlush();
        eglMakeCurrent(d.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        return;
    }
    // Otherwise let go of the whole context. The next window makes a new one.
    d.world.releaseGL(false);
    if (d.context != EGL_NO_CONTEXT && s == EGL_NO_SURFACE) {
        eglDestroyContext(d.display, d.context);
        d.context = EGL_NO_CONTEXT;
        d.program = d.vbo = d.vao = 0;
        d.tex[0] = d.tex[1] = 0;
        d.hasFrame = false;
    }
}

static double seconds() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

void Renderer::noteLateFrame() {
    Impl& d = *impl_;
    const double t = seconds();
    if (t - d.lateSince > 4) {
        d.lateSince = t;
        d.lateFrames = 0;
    }
    if (++d.lateFrames < 15 || d.worldScale < 0.45f) return;
    d.worldScale *= 0.85f;
    d.lateSince = t;
    d.lateFrames = 0;
    LOGI("Enhanced: resolution scale %.2f", d.worldScale);
}

static void makeCurrent(EGLDisplay dpy, EGLSurface surf, EGLContext ctx) {
    if (eglGetCurrentContext() != ctx || eglGetCurrentSurface(EGL_DRAW) != surf)
        eglMakeCurrent(dpy, surf, surf, ctx);
}

void Renderer::upload(const void* data, unsigned width, unsigned height, size_t pitch,
                      bool xrgb8888) {
    Impl& d = *impl_;
    if (d.surface == EGL_NO_SURFACE || !data || !width || !height) return;
    makeCurrent(d.display, d.surface, d.context);
    if (width != d.texW || height != d.texH || xrgb8888 != d.texIs8888) {
        d.allocTextures(width, height, xrgb8888);
    }
    d.cur ^= 1;  // the other texture keeps the previous frame for blending
    glBindTexture(GL_TEXTURE_2D, d.tex[d.cur]);
    const unsigned bpp = xrgb8888 ? 4 : 2;
    glPixelStorei(GL_UNPACK_ALIGNMENT, xrgb8888 ? 4 : 2);
    glPixelStorei(GL_UNPACK_ROW_LENGTH, static_cast<GLint>(pitch / bpp));
    if (xrgb8888) {
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, data);
    } else {
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, width, height, GL_RGB, GL_UNSIGNED_SHORT_5_6_5,
                        data);
    }
    glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
    if (!d.hasFrame) {
        // First frame: make the "previous" texture identical so blending starts clean.
        glBindTexture(GL_TEXTURE_2D, d.tex[d.cur ^ 1]);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, static_cast<GLint>(pitch / bpp));
        if (xrgb8888) {
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, data);
        } else {
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, width, height, GL_RGB,
                            GL_UNSIGNED_SHORT_5_6_5, data);
        }
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        d.hasFrame = true;
    }
}

void Renderer::draw() {
    Impl& d = *impl_;
    if (d.surface == EGL_NO_SURFACE) return;
    makeCurrent(d.display, d.surface, d.context);

    VideoSettings s;
    Rect area, sceneArea;
    float aspect;
    std::string root;
    e3d::GbaMemory memory;
    {
        std::lock_guard<std::mutex> lock(settingsMutex_);
        s = settings_;
        area = viewport_;
        aspect = aspect_;
        sceneArea = enhancedViewport_;
        root = enhancedRoot_;
        memory = memory_;
    }

    if (root != d.worldRoot) {
        d.world.releaseGL(true);
        d.worldRoot = root;
        if (!root.empty()) d.world.open(root);
    }
    bool scene = false;
    if (!root.empty() && memory.complete()) {
        scene = d.world.update(memory);
        enhancedState_ = static_cast<int>(scene ? Enhanced::Showing : d.world.loading() ? Enhanced::Loading : Enhanced::Flat);
        // Leave things as the 2D renderer expects them.
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glBindVertexArray(0);
        glActiveTexture(GL_TEXTURE0);
    } else {
        enhancedState_ = 0;
    }

    EGLint winW = 0, winH = 0;
    eglQuerySurface(d.display, d.surface, EGL_WIDTH, &winW);
    eglQuerySurface(d.display, d.surface, EGL_HEIGHT, &winH);
    if (area.w <= 0 || area.h <= 0) area = {0, 0, winW, winH};

    glViewport(0, 0, winW, winH);
    glClearColor(0.f, 0.f, 0.f, 1.f);
    glClear(GL_COLOR_BUFFER_BIT);

    if (scene) {
        if (sceneArea.w <= 0 || sceneArea.h <= 0) sceneArea = area;
        const int pixels = sceneArea.w * sceneArea.h;
        if (pixels != d.worldPixels) {
            // Full resolution up to about 2.4 megapixels; the picture is smoothed anyway.
            d.worldPixels = pixels;
            d.worldScale = std::min(1.f, std::sqrt(2.4e6f / std::max(1, pixels)));
            d.lateFrames = 0;
        }
        e3d::View v;
        v.x = sceneArea.x;
        v.y = winH - (sceneArea.y + sceneArea.h);
        v.width = sceneArea.w;
        v.height = sceneArea.h;
        v.windowWidth = winW;
        v.windowHeight = winH;
        v.textWidth = std::min(area.w, area.h * 3 / 2);
        v.textHeight = v.textWidth * 2 / 3;
        v.textX = area.x + (area.w - v.textWidth) / 2;
        v.textY = winH - (area.y + (area.h + v.textHeight) / 2);
        const bool ready = d.hasFrame && d.texW == 240 && d.texH == 160;
        d.applyFilterTo(d.tex[d.cur], GL_LINEAR);
        d.world.draw(v, ready ? d.tex[d.cur] : 0, d.texIs8888, d.worldScale);
        d.filterApplied = false;
    } else if (d.hasFrame && d.texW && d.texH) {
        // Fit the image inside the area, keeping its aspect ratio.
        float w, h;
        if (s.integerScale) {
            float pxH = static_cast<float>(d.texH);
            float pxW = pxH * aspect;
            int scale = static_cast<int>(std::min(area.w / pxW, area.h / pxH));
            scale = std::max(scale, 1);
            w = pxW * scale;
            h = pxH * scale;
        } else if (static_cast<float>(area.w) / area.h > aspect) {
            h = static_cast<float>(area.h);
            w = h * aspect;
        } else {
            w = static_cast<float>(area.w);
            h = w / aspect;
        }
        int vw = static_cast<int>(std::lround(w));
        int vh = static_cast<int>(std::lround(h));
        int vx = area.x + (area.w - vw) / 2;
        int vyTop = area.y + (area.h - vh) / 2;
        glViewport(vx, winH - (vyTop + vh), vw, vh);  // GL origin is bottom-left

        d.applyFilter(s.filter);
        glUseProgram(d.program);
        glUniform2f(d.uTexSize, static_cast<float>(d.texW), static_cast<float>(d.texH));
        glUniform2f(d.uOutSize, static_cast<float>(vw), static_cast<float>(vh));
        glUniform1i(d.uFilter, static_cast<int>(s.filter));
        glUniform1f(d.uBlend, s.frameBlend ? 0.5f : 0.0f);
        glUniform1i(d.uSwizzle, d.texIs8888 ? 1 : 0);
        glUniform1i(d.uColor, s.colorCorrect ? 1 : 0);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, d.tex[d.cur]);
        glActiveTexture(GL_TEXTURE1);
        glBindTexture(GL_TEXTURE_2D, d.tex[d.cur ^ 1]);
        glActiveTexture(GL_TEXTURE0);
        glBindVertexArray(d.vao);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    }

    if (!eglSwapBuffers(d.display, d.surface)) {
        EGLint err = eglGetError();
        if (err == EGL_BAD_SURFACE || err == EGL_BAD_NATIVE_WINDOW) {
            LOGW("Surface lost (0x%x)", err);
            detach();
        }
    }
}

#else  // Host build: no GPU, frames are simply dropped.

struct Renderer::Impl {
    bool attached = false;
};
Renderer::Renderer() : impl_(new Impl) {}
Renderer::~Renderer() = default;
bool Renderer::attach(ANativeWindow* w) { impl_->attached = (w != nullptr); return impl_->attached; }
void Renderer::detach() { impl_->attached = false; }
bool Renderer::hasSurface() const { return impl_->attached; }
void Renderer::releaseCurrent() {}
void Renderer::upload(const void*, unsigned, unsigned, size_t, bool) {}
void Renderer::draw() {}
void Renderer::releaseEnhanced() {}
void Renderer::noteLateFrame() {}

#endif

}  // namespace rp
