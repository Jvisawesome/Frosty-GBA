// Draws the battles that superdream's code stages (see superdream.h).
#pragma once
#include <memory>
#include <string>

#include "field.h"
#include "superdream.h"
#include "world.h"

namespace e3d {

// Share of the picture, from its top, that the text box leaves free. The fight is staged there.
float battleRoom(const View& view);

// The game's own text box, menus and HP boxes during a battle: 240x160 coverage.
// 255, but 128 for the opponents' boxes, which may move to the top of a taller picture, and 64 for
// the player's own two in a double battle.
void readBattleWindows(const GbaMemory& m, uint8_t* mask);

// Files of the graphics pack for superdream's code. Its root is the same for everyone.
void setPackFolder(const std::string& root);
uint8_t* readPackFile(const char* path, size_t* size);

// All methods except open() and close() need the GL context to be current.
class Battle {
public:
    Battle();
    ~Battle();
    void open(const std::string& packRoot);   // empty: no pack
    void close();
    void warm();   // once a frame before the first battle: gets ready what all battles share
    // Takes the newest picture of a battle. True once everything in it is loaded.
    bool update(const SdBattle& battle);
    // The resolution follows the speed of the GPU, unless `scale` is below zero: then it is -scale.
    // `memory` and `game` (the ordinary picture) are for the text and HP boxes; both may be null.
    void draw(const View& view, const GbaMemory* memory, unsigned game, bool swapRedBlue, float scale);
    void late();                // pictures come too late
    bool struggling() const;    // even the smallest picture takes longer than the game allows
    void releaseGL(bool contextAlive);
    std::string status() const;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

}  // namespace e3d
