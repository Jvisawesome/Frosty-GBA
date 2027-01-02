// Pictures and compressed meshes inside imported models, on small C and C++ libraries.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// PNG, JPEG or WebP to RGBA with straight alpha, from malloc. Null if it can't be read or is larger than 4096 pixels.
uint8_t *sdImageRead(const uint8_t *data, int32_t size, int32_t *width, int32_t *height);
uint8_t *sdImageWrite(const uint8_t *rgba, int32_t width, int32_t height, int32_t *size);   // PNG
int32_t personalDracoDecode(const uint8_t *data, int32_t length, int32_t vertexCount, int32_t indexCount,
                            const int32_t *attributeIDs, float *vertices, uint32_t *indices);
#ifdef __cplusplus
}
#endif
