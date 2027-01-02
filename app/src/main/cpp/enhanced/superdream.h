// The battle half of superdream, as plain data for a renderer in another language.
#pragma once
#include <stdint.h>
#include "GameReader.h"
#ifdef __cplusplus
extern "C" {
#endif
enum { SdMaxActors = 10, SdMaxBones = 64, SdMaxFaces = 9 };
typedef struct { float position[3], pad0, color[4], brush[4]; } SdInk;   // 48 bytes, triangles
typedef struct {
    int32_t slot;            // who this is; 401 to 403 are balls, 410 the trainer, 8135 Wally
    int32_t model;           // rises whenever `path` changes its meaning
    char path[40];           // folder inside the pack, "rescue" for the built-in ones
    uint32_t actor;          // parts of the model with this id only
    int32_t creature, bones, faceCount;
    float x, z, yaw, lift, scale, tilt, flash, phase, weight;
    float eyes[2], action[4];
    float shine, tall, drop;
    float faces[SdMaxFaces][3];   // per texture: 0 atlas offset or 1 muzzle, then two numbers
    float palette[SdMaxBones][16];
} SdActor;
typedef struct {
    float clip[16], light[16], player[4], eye[4], contacts[16];   // matrices column by column
    float source[4], impulse[4], tint[4], tracks[32], fronts[12], direction[4];
    float dojo[4], tide[4], bather[4], sea[4];
    float spread;            // enlargement of the floor about the middle of the lane
    int32_t arena;           // -1 the meadow, else an index into sdArenaName
    int32_t tick, mode, actorCount, inkCount;
    float foes[4];           // where both stand, for the focus
    const SdInk *ink;
    SdActor actors[SdMaxActors];
} SdBattle;
// Returns a block from malloc, or null.
typedef uint8_t *(*SdReadFile)(const char *path, size_t *size);
void sd_open(const char *root, SdReadFile reader);
/// Loads what every battle needs. May run on another thread, before the first step.
void sd_warm(void);
void sd_close(void);
/// After every emulated frame. True while the battle on screen can be shown in 3D.
int sd_step(const GameSource *game, float aspect);
const SdBattle *sd_battle(void);
const char *sd_arena_name(int32_t index);
/// The player's own models (GLB), converted into `own`, which must be the folder "own" beside the pack.
/// For one thread at a time; may run beside everything above. Open answers 0 without a pack.
int sd_models_open(const char *root, const char *own, const uint8_t *rom, int32_t size, SdReadFile reader);
/// Who a file could be, by its name: keys separated by commas. Returns how many.
int sd_models_match(const char *path, char *keys, int32_t room);
/// 0 and a reason, 1 for a model without joints of its own, or 2.
int sd_models_convert(const uint8_t *glb, int32_t size, const char *key, char *why, int32_t room);
/// Lists the models for the next sd_open. Returns how many there are.
int sd_models_close(const char *own);
/// Tests only: a battle without a game.
int sd_rehearse(int32_t ally, int32_t foe, const char *move, float side, int32_t age, int32_t arena, float aspect);
#ifdef __cplusplus
}
#endif
