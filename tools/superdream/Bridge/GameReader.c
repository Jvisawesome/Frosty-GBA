#include <stdlib.h>
#include <string.h>
#include "GameRead.h"
#include "GameCore.h"
#include "GameReader.h"
static GameSource g;
static bool open_;
static unsigned generation;
static unsigned rd8(unsigned a) {
    switch (a >> 24) {
        case 2: return g.ewram[a & 0x3ffff];
        case 3: return g.iwram[a & 0x7fff];
        case 4: return (a & 0xffffff) < 0x400 ? g.io[a & 0x3ff] : 0;
        case 5: return g.palette[a & 0x3ff];
        case 6: { unsigned o = a & 0x1ffff; if (o >= 0x18000) o -= 0x8000; return g.vram[o]; }
        case 7: return g.oam ? g.oam[a & 0x3ff] : 0;
        case 8: case 9: { unsigned o = a & 0x1ffffff; return o < g.romSize ? g.rom[o] : 0; }
        default: return 0;
    }
}
static unsigned rd16(unsigned a) { a &= ~1u; return rd8(a) | rd8(a + 1) << 8; }
static unsigned rd32(unsigned a) { a &= ~3u; return rd16(a) | rd16(a + 2) << 16; }
static bool noReg(const char *n, void *o) { (void)n; (void)o; return false; }
static GameReadPort port;
void gameReaderSet(const GameSource *s) {
    if (!s) { open_ = false; ++generation; return; }
    if (!open_ || s->rom != g.rom) ++generation;
    g = *s;
    open_ = g.ewram && g.iwram && g.io && g.palette && g.vram && g.rom;
    port = (GameReadPort){ g.frame > 0, g.frame, g.crc32, rd8, rd16, rd32, g.reg ? g.reg : noReg };
}
bool gameReadPort(GameReadPort *out) { if (!open_) return false; *out = port; return true; }
const GameReadPort *gameReadFrame(void) { return open_ ? &port : NULL; }
static const uint8_t *area(GameReadArea a, size_t *n) {
    switch (a) {
        case GameWorkRAM: *n = 0x40000; return g.ewram;
        case GamePalette: *n = 0x400; return g.palette;
        case GameVRAM: *n = 0x18000; return g.vram;
        case GameOAM: *n = 0x400; return g.oam;
        case GameSaveData: *n = g.saveSize; return g.save;
    }
    *n = 0; return NULL;
}
size_t gameReadSize(GameReadArea a) { size_t n; return open_ && area(a, &n) ? n : 0; }
bool gameReadCopy(GameReadArea a, size_t at, void *out, size_t size) {
    size_t n; const uint8_t *p = open_ ? area(a, &n) : NULL;
    if (!p || at > n || size > n - at) return false;
    memcpy(out, p + at, size); return true;
}
uint16_t gameReadRawHalf(uint32_t a) { return open_ ? (uint16_t)rd16(a) : 0; }
struct GameROMImage { uint8_t *bytes; size_t size; unsigned generation; };
const GameROMImage *gameROMImageAcquire(void) {
    if (!open_) return NULL;
    GameROMImage *i = malloc(sizeof *i); if (!i) return NULL;
    i->bytes = malloc(g.romSize); i->size = g.romSize; i->generation = generation;
    if (!i->bytes) { free(i); return NULL; }
    memcpy(i->bytes, g.rom, g.romSize); return i;
}
bool gameROMImageCurrent(const GameROMImage *i) { return i && open_ && i->generation == generation; }
uint8_t gameROMImageByte(const GameROMImage *i, size_t at) { return i && at < i->size ? i->bytes[at] : 0; }
void gameROMImageRelease(const GameROMImage *i) { if (i) { free(i->bytes); free((void *)i); } }
// The emulator steps itself. His profile may ask for a step; the keys are handed on instead.
int gameRequestedKeys = 0;
void gameStep(int keys) { gameRequestedKeys = keys; }
void gameSetClock(bool fixed, int64_t ms) { (void)fixed; (void)ms; }
const uint32_t *gameVideo(void) { return NULL; }
