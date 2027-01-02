// What superdream's code may see of the running game, filled in by the emulator.
#pragma once
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    const uint8_t *ewram, *iwram, *io, *palette, *vram, *oam, *rom, *save;
    uint32_t romSize, saveSize, crc32, frame;
    bool (*reg)(const char *, void *);   // a CPU register by name, may be null
} GameSource;
void gameReaderSet(const GameSource *source);   // null when the game closes
#ifdef __cplusplus
}
#endif
