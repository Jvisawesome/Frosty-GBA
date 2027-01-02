// Reads the state of the overworld out of the running game. Never writes to it.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace e3d {

// Memory of the emulated console, as published by the core (SET_MEMORY_MAPS).
struct GbaMemory {
    const uint8_t* ewram = nullptr;   // 0x02000000, 256 KB
    const uint8_t* iwram = nullptr;   // 0x03000000, 32 KB
    const uint8_t* io = nullptr;      // 0x04000000, 1 KB
    const uint8_t* palette = nullptr; // 0x05000000, 1 KB
    const uint8_t* vram = nullptr;    // 0x06000000, 96 KB
    const uint8_t* rom = nullptr;     // 0x08000000
    uint32_t romSize = 0;
    const uint8_t* oam = nullptr;     // 0x07000000, 1 KB; only battles need it
    const uint8_t* save = nullptr;    // the cartridge's save chip
    uint32_t saveSize = 0;

    bool complete() const { return ewram && iwram && io && palette && vram && rom && romSize; }
    unsigned byte(uint32_t a) const;
    unsigned half(uint32_t a) const { return byte(a) | (byte(a + 1) << 8); }
    unsigned word(uint32_t a) const { return half(a) | (half(a + 2) << 16); }
    int s16(uint32_t a) const { return static_cast<int16_t>(half(a)); }
};

struct Actor {
    int id = 0;        // 255 is the player
    float x = 0, z = 0;
    int face = 1;      // 1 south, 2 north, 3 west, 4 east
    int action = 0;
    float progress = 1;
    int graphic = 0;
    int sprite = -1;   // slot of its sprite, -1 when it is out of view
};

struct FieldState {
    bool valid = false;      // the player is in the overworld and can be shown in 3D
    int map = -1;            // number << 8 | group, as in the save block
    int width = 0, height = 0;
    Actor player;
    std::vector<Actor> actors;
    float tint[3] = {1, 1, 1};   // screen fades, and the darker light of bad weather
    float white = 0;             // fade to white
};

constexpr uint32_t kEmeraldCrc = 0x1f1c08fb;   // English cartridge, revision 0

// Whether the 3D world can follow this game: the original cartridge, or a changed copy of it
// (a patched or randomized one) that still keeps everything we read in the same place.
// Otherwise says why not. The reason is empty for games other than Emerald.
bool supportsRom(const std::vector<uint8_t>& rom, uint32_t crc, std::string& reason);

FieldState readField(const GbaMemory& m);

// Text boxes and menus over the field: 240x160 coverage of background 0 (or another `layer`).
// Returns false when there are none.
// What the rules of the game make of the ground: where wild Pokemon hide, and ledges to hop down.
struct GroundMark {
    enum Kind { Grass, LongGrass, Ledge } kind;
    int x, z;
    int dx, dz;   // the way down a ledge
};
// The marks of a map, by its number as in FieldState. `live` takes changes made while playing into
// account and works for the current map only.
bool readMarks(const GbaMemory& m, int map, bool live, std::vector<GroundMark>& out);

bool readWindows(const GbaMemory& m, uint8_t* mask, int layer = 0);

// The picture of a sprite, for objects without a 3D model.
struct SpriteImage {
    int width = 0, height = 0;
    std::vector<uint8_t> rgba;
};
bool readSprite(const GbaMemory& m, int slot, SpriteImage& out);

}  // namespace e3d
