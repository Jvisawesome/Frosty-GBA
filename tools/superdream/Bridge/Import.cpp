#include "Import.h"
#include <cstdlib>
#include <cstring>
#include "webp/decode.h"
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"
#define STBI_WRITE_NO_STDIO
#define STB_IMAGE_WRITE_STATIC
#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

extern "C" uint8_t *sdImageRead(const uint8_t *data, int32_t size, int32_t *width, int32_t *height) {
    if (!data || size < 16) return nullptr;
    int w = 0, h = 0, n = 0;
    if (!memcmp(data, "RIFF", 4) && !memcmp(data + 8, "WEBP", 4)) {
        if (!WebPGetInfo(data, size_t(size), &w, &h) || w > 4096 || h > 4096) return nullptr;
        auto *out = static_cast<uint8_t *>(malloc(size_t(w) * h * 4));
        if (!out) return nullptr;
        if (!WebPDecodeRGBAInto(data, size_t(size), out, size_t(w) * h * 4, w * 4)) {
            free(out);
            return nullptr;
        }
        *width = w, *height = h;
        return out;
    }
    if (!stbi_info_from_memory(data, size, &w, &h, &n) || w < 1 || h < 1 || w > 4096 || h > 4096) return nullptr;
    *width = w, *height = h;
    return stbi_load_from_memory(data, size, &w, &h, &n, 4);
}

extern "C" uint8_t *sdImageWrite(const uint8_t *rgba, int32_t width, int32_t height, int32_t *size) {
    int n = 0;
    stbi_write_png_compression_level = 5;
    unsigned char *png = stbi_write_png_to_mem(rgba, width * 4, width, height, 4, &n);
    *size = n;
    return png;
}
