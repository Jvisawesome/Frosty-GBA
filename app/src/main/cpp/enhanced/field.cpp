// Addresses are those of the English Emerald cartridge. The way actors are read follows
// superdream's Emerald.c, Copyright 2026 Anshu Chimala and the superdream enhancement
// contributors, PolyForm Noncommercial 1.0.0. See NOTICE.md.
#include "field.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace e3d {

namespace {
constexpr uint32_t kCallback2 = 0x030022c4, kOverworld = 0x08085e5d;
constexpr uint32_t kSavePointer = 0x03005d8c;
constexpr uint32_t kMapHeader = 0x02037318;
constexpr uint32_t kObjects = 0x02037350, kSprites = 0x02020630;
constexpr uint32_t kUnfaded = 0x02037714, kFaded = 0x02037b14;
}  // namespace

unsigned GbaMemory::byte(uint32_t a) const {
    switch (a >> 24) {
        case 2: return ewram[a & 0x3ffff];
        case 3: return iwram[a & 0x7fff];
        case 4: return (a & 0xffffff) < 0x400 ? io[a & 0x3ff] : 0;
        case 5: return palette[a & 0x3ff];
        case 6: return (a & 0xffffff) < 0x18000 ? vram[a & 0x1ffff] : 0;
        case 8: return (a & 0xffffff) < romSize ? rom[a & 0xffffff] : 0;
        default: return 0;
    }
}

bool supportsRom(const std::vector<uint8_t>& rom, uint32_t crc, std::string& reason) {
    reason.clear();
    if (rom.size() < 0x100 || memcmp(&rom[0xac], "BPE", 3) != 0) return false;
    if (rom[0xaf] != 'E') {
        reason = "It needs the English version of Emerald.";
        return false;
    }
    if (rom.size() == (16u << 20) && crc == kEmeraldCrc) return true;

    auto word = [&](uint32_t a) -> uint32_t {
        a -= 0x08000000;
        if (a > rom.size() - 4) return 0;
        return rom[a] | (rom[a + 1] << 8) | (rom[a + 2] << 16) | (static_cast<uint32_t>(rom[a + 3]) << 24);
    };
    // The overworld's main loop still is where it was, and uses the same gPaletteFade.
    bool code = false;
    for (uint32_t a = kOverworld - 1; a < kOverworld - 1 + 0x2c; a += 4) code |= word(a) == 0x02037fd4;
    // Littleroot Town is found through gMapGroups, with its usual size.
    const uint32_t layout = word(word(word(0x08486578) + 9 * 4));
    const bool maps = word(layout) == 20 && word(layout + 4) == 20;
    // The program still refers to the variables we read.
    const uint32_t variables[] = {kObjects, kSprites, kMapHeader, kSavePointer, kFaded, kUnfaded};
    int uses[6] = {};
    for (uint32_t a = 0; a + 4 <= rom.size() && a < 0x300000; a += 4) {
        const uint32_t w = word(0x08000000 + a);
        for (int i = 0; i < 6; ++i) uses[i] += w == variables[i];
    }
    const bool ram = *std::min_element(uses, uses + 6) >= 3;
    if (code && maps && ram) return true;
    char text[96];
    snprintf(text, sizeof text, "This copy of Emerald is modified too much. (%08X %d%d%d)", crc, code, maps, ram);
    reason = text;
    return false;
}

// Some objects take their look from a variable in the save.
static int graphicOf(const GbaMemory& m, uint32_t save, int graphic) {
    if (graphic < 240) return graphic;
    const int value = static_cast<int>(m.half(save + 0x139c + 2 * (0x10 + graphic - 240)));
    return value < 239 ? value : graphic;
}

static void readTint(const GbaMemory& m, FieldState& s) {
    // Compare what is shown with what would be shown without a fade. The last background
    // palettes belong to text windows, which fade by themselves.
    int now[3] = {0, 0, 0}, full[3] = {0, 0, 0}, count = 0;
    for (int i = 0; i < 12 * 16; ++i) {
        if (i % 16 == 0) continue;
        const unsigned a = m.half(kFaded + 2 * i), b = m.half(kUnfaded + 2 * i);
        for (int c = 0; c < 3; ++c) {
            now[c] += (a >> (5 * c)) & 31;
            full[c] += (b >> (5 * c)) & 31;
        }
        ++count;
    }
    float over = 1;
    for (int c = 0; c < 3; ++c) {
        if (full[c] < count / 4) continue;
        s.tint[c] = std::min(1.f, static_cast<float>(now[c]) / full[c]);
        const float room = static_cast<float>(31 * count - full[c]);
        over = std::min(over, room > 0 ? (now[c] - full[c]) / room : 0.f);
    }
    s.white = std::clamp(over, 0.f, 1.f);
    if (s.white < 0.03f) s.white = 0;
}

FieldState readField(const GbaMemory& m) {
    FieldState s;
    if (!m.complete() || m.word(kCallback2) != kOverworld) return s;
    const uint32_t save = m.word(kSavePointer), layout = m.word(kMapHeader);
    if ((save & 3) || save < 0x02000000 || save > 0x0203e000) return s;
    if (layout < 0x08000000 || layout >= 0x09000000) return s;
    s.map = static_cast<int>(m.half(save + 4));
    s.width = static_cast<int>(m.word(layout));
    s.height = static_cast<int>(m.word(layout + 4));

    bool taken[256] = {};
    bool hero = false;
    for (int i = 0; i < 16; ++i) {
        const uint32_t o = kObjects + i * 36;
        const int id = static_cast<int>(m.byte(o + 8)), slot = static_cast<int>(m.byte(o + 4));
        if (!(m.byte(o) & 1) || slot >= 64) continue;
        const uint32_t sp = kSprites + 68 * slot;
        taken[id] = true;
        if (m.byte(o + 1) & 32) continue;                                // hidden on purpose
        if ((m.byte(sp + 62) & 4) && !(m.byte(o + 1) & 64)) continue;    // sprite is invisible
        if (id == 255 && !(m.byte(o + 2) & 1)) continue;                 // the camera object

        Actor a;
        a.id = id;
        a.sprite = slot;
        a.face = static_cast<int>(m.byte(o + 24) & 15);
        a.action = static_cast<int>(m.byte(o + 28));
        a.graphic = graphicOf(m, save, static_cast<int>(m.byte(o + 5)));
        const int x = m.s16(o + 16) - 7, z = m.s16(o + 18) - 7;
        const int dx = x + 7 - m.s16(o + 20), dz = z + 7 - m.s16(o + 22);
        float t = 1;
        // A step moves the object to its next tile at once; the sprite catches up by pixels.
        if (abs(dx) + abs(dz) == 1) t = (((m.s16(sp + 32) - 8) * dx + m.s16(sp + 34) * dz) & 15) / 16.f;
        if (a.graphic == 87 && a.action >= 4 && a.action <= 7 && abs(dx) + abs(dz) == 1) {
            const int moved = m.s16(sp + 56);
            if (moved >= 0 && moved <= 16) t = moved / 16.f;
        }
        a.x = x - dx * (1 - t);
        a.z = z - dz * (1 - t);
        a.progress = t;
        if (a.action >= 12 && a.action <= 15) {   // jump over a ledge
            const int frame = m.s16(sp + 58);
            if (frame >= 0 && frame <= 32) a.progress = frame / 32.f;
        }
        if (id == 255) {
            s.player = a;
            hero = true;
        } else {
            s.actors.push_back(a);
        }
    }
    if (!hero) return s;

    // People just beyond the small window in which the cartridge keeps objects alive.
    const uint32_t events = m.word(kMapHeader + 4);
    const int count = events >= 0x08000000 && events < 0x09000000 ? static_cast<int>(m.byte(events)) : 0;
    const int sx = m.s16(save), sz = m.s16(save + 2);
    for (int i = 0; i < count && i < 64; ++i) {
        const uint32_t p = save + 0xc70 + 24 * i;
        const int id = static_cast<int>(m.byte(p)), flag = static_cast<int>(m.half(p + 20));
        if (id < 1 || id > 64 || taken[id]) continue;
        const int x = m.s16(p + 4), z = m.s16(p + 6), dx = x - sx, dz = z - sz;
        if (dx >= -9 && dx <= 10 && dz >= -7 && dz <= 9) continue;
        if (abs(dx) > 24 || dz < -30 || dz > 14) continue;
        if (flag && (flag >= 0x900 || (m.byte(save + 0x1270 + flag / 8) & (1u << (flag % 8))))) continue;
        Actor a;
        a.id = id;
        a.x = static_cast<float>(x);
        a.z = static_cast<float>(z);
        const int movement = static_cast<int>(m.byte(p + 9));
        a.face = movement >= 7 && movement <= 10 ? (movement == 7 ? 2 : movement == 8 ? 1 : movement - 6) : 1;
        a.action = 255;
        a.graphic = graphicOf(m, save, static_cast<int>(m.byte(p + 1)));
        taken[id] = true;
        s.actors.push_back(a);
    }
    readTint(m, s);
    s.valid = true;
    return s;
}

bool readMarks(const GbaMemory& m, int map, bool live, std::vector<GroundMark>& out) {
    out.clear();
    auto rom = [](uint32_t p) { return p >= 0x08000000 && p < 0x09000000; };
    uint32_t layout = m.word(kMapHeader);
    if (!live) {
        // All map headers, by group and number. Trust the table only if it knows the current map.
        constexpr uint32_t kGroups = 0x08486578;
        auto header = [&](int id) -> uint32_t {
            const uint32_t group = m.word(kGroups + 4 * (id & 255));
            return rom(group) ? m.word(group + 4 * (id >> 8)) : 0;
        };
        const uint32_t save = m.word(kSavePointer);
        if (save < 0x02000000 || save > 0x0203e000 || (save & 3)) return false;
        const uint32_t here = header(static_cast<int>(m.half(save + 4))), there = header(map);
        if (!rom(here) || !rom(there) || m.word(here) != layout) return false;
        layout = m.word(there);
    }
    if (!rom(layout)) return false;
    const int width = static_cast<int>(m.word(layout)), height = static_cast<int>(m.word(layout + 4));
    if (width < 1 || height < 1 || width > 200 || height > 200 || width * height > 20000) return false;
    const uint32_t grid = m.word(layout + 12);
    uint32_t traits[2];
    for (int k = 0; k < 2; ++k) {
        const uint32_t set = m.word(layout + 16 + 4 * k);
        if (!rom(set)) return false;
        traits[k] = m.word(set + 16);
        if (!rom(traits[k])) return false;
    }
    if (!live && !rom(grid)) return false;
    for (int z = 0; z < height; ++z)
        for (int x = 0; x < width; ++x) {
            const unsigned cell = live ? m.half(0x02032318 + 2 * ((z + 7) * (width + 15) + x + 7)) : m.half(grid + 2 * (z * width + x));
            const unsigned tile = cell & 0x3ff, trait = m.byte(traits[tile >> 9] + 2 * (tile & 511));
            switch (trait) {
                case 0x02: out.push_back({GroundMark::Grass, x, z, 0, 0}); break;
                case 0x03: out.push_back({GroundMark::LongGrass, x, z, 0, 0}); break;
                case 0x38: out.push_back({GroundMark::Ledge, x, z, 1, 0}); break;
                case 0x39: out.push_back({GroundMark::Ledge, x, z, -1, 0}); break;
                case 0x3a: out.push_back({GroundMark::Ledge, x, z, 0, -1}); break;
                case 0x3b: out.push_back({GroundMark::Ledge, x, z, 0, 1}); break;
                case 0x3c: out.push_back({GroundMark::Ledge, x, z, 1, -1}); break;
                case 0x3d: out.push_back({GroundMark::Ledge, x, z, -1, -1}); break;
                case 0x3e: out.push_back({GroundMark::Ledge, x, z, 1, 1}); break;
                case 0x3f: out.push_back({GroundMark::Ledge, x, z, -1, 1}); break;
                default: break;
            }
        }
    return true;
}

bool readWindows(const GbaMemory& m, uint8_t* mask, int layer) {
    memset(mask, 0, 240 * 160);
    const unsigned display = m.half(0x04000000), control = m.half(0x04000008 + 2 * layer);
    if (!(display & (0x100 << layer)) || (display & 7) > 1) return false;
    const uint32_t screen = ((control >> 8) & 31) * 0x800, tiles = ((control >> 2) & 3) * 0x4000;
    const int hofs = static_cast<int>(m.half(0x04000010 + 4 * layer) & 511), vofs = static_cast<int>(m.half(0x04000012 + 4 * layer) & 511);
    const bool deep = control & 0x80;
    // Maps of 512 pixels consist of several screens. Battles keep their menus far down in a tall one.
    const int wide = control & 0x4000 ? 511 : 255, tall = control & 0x8000 ? 511 : 255;
    const uint8_t* vram = m.vram;
    bool any = false;
    for (int y = 0; y < 160; ++y) {
        const int v = (y + vofs) & tall;
        for (int x = 0; x < 240;) {
            const int u = (x + hofs) & wide;
            const uint32_t at = (screen + ((u >> 8) + (v >> 8) * (wide > 255 ? 2 : 1)) * 0x800 + 2 * (((v & 255) / 8) * 32 + (u & 255) / 8)) & 0xffff;
            const unsigned cell = vram[at] | (vram[at + 1] << 8);
            const int run = std::min(8 - (u & 7), 240 - x);
            if (cell & 0x3ff) {
                const int row = (cell & 0x800) ? 7 - (v & 7) : v & 7;
                const uint32_t base = tiles + (cell & 0x3ff) * (deep ? 64 : 32);
                for (int i = 0; i < run; ++i) {
                    const int px = (cell & 0x400) ? 7 - ((u + i) & 7) : (u + i) & 7;
                    const uint32_t b = base + (deep ? row * 8 + px : row * 4 + px / 2);
                    if (b >= 0x10000) break;
                    const unsigned c = deep ? vram[b] : (vram[b] >> (4 * (px & 1))) & 15;
                    if (c) {
                        mask[y * 240 + x + i] = 255;
                        any = true;
                    }
                }
            }
            x += run;
        }
    }
    return any;
}

bool readSprite(const GbaMemory& m, int slot, SpriteImage& out) {
    if (slot < 0 || slot >= 64) return false;
    const uint32_t sp = kSprites + 68 * slot;
    const unsigned a0 = m.half(sp), a1 = m.half(sp + 2), a2 = m.half(sp + 4);
    static const uint8_t sizes[3][4][2] = {{{8, 8}, {16, 16}, {32, 32}, {64, 64}},
                                           {{16, 8}, {32, 8}, {32, 16}, {64, 32}},
                                           {{8, 16}, {8, 32}, {16, 32}, {32, 64}}};
    const unsigned shape = a0 >> 14, size = a1 >> 14;
    if (shape > 2 || (a0 & 0x2000)) return false;
    out.width = sizes[shape][size][0];
    out.height = sizes[shape][size][1];
    out.rgba.assign(static_cast<size_t>(out.width) * out.height * 4, 0);
    const bool flip = (a1 & 0x1000) && !(a0 & 0x100);
    const uint32_t pal = 0x200 + (a2 >> 12) * 32;
    bool any = false;
    for (int y = 0; y < out.height; ++y)
        for (int x = 0; x < out.width; ++x) {
            const int sx = flip ? out.width - 1 - x : x;
            const uint32_t tile = ((a2 & 0x3ff) + (y / 8) * (out.width / 8) + sx / 8) & 0x3ff;
            const uint32_t at = 0x10000 + tile * 32 + (y & 7) * 4 + (sx & 7) / 2;
            const unsigned c = (m.vram[at] >> (4 * (sx & 1))) & 15;
            if (!c) continue;
            const unsigned rgb = m.palette[pal + c * 2] | (m.palette[pal + c * 2 + 1] << 8);
            uint8_t* px = &out.rgba[(static_cast<size_t>(y) * out.width + x) * 4];
            for (int k = 0; k < 3; ++k) {
                const unsigned v = (rgb >> (5 * k)) & 31;
                px[k] = static_cast<uint8_t>((v << 3) | (v >> 2));
            }
            px[3] = 255;
            any = true;
        }
    return any;
}

}  // namespace e3d
