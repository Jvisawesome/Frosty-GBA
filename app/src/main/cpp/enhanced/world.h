// Draws the overworld of Emerald in 3D from an installed graphics pack.
#pragma once
#include <memory>
#include <string>

#include "field.h"

namespace e3d {

struct View {
    int x = 0, y = 0, width = 0, height = 0;   // window pixels, origin bottom-left
    int windowWidth = 0, windowHeight = 0;
    // Where the ordinary picture would be. Text boxes and menus keep that place.
    int textX = 0, textY = 0, textWidth = 0, textHeight = 0;
};

// All methods except open() and close() need the GL context to be current.
class World {
public:
    World();
    ~World();

    void open(const std::string& packRoot);   // empty: no pack
    void close();
    bool isOpen() const;

    // Takes the newest state of the game. True when the field can be drawn in 3D now;
    // false in battles and menus, and while the map is still loading.
    bool update(const GbaMemory& memory);
    // `game` holds the ordinary 240x160 picture, for text boxes and menus.
    void draw(const View& view, unsigned game, bool swapRedBlue, float scale);

    // Everything is being loaded for a map that could be shown.
    bool loading() const;
    std::string status() const;   // short, for diagnostics
    void releaseGL(bool contextAlive);

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

}  // namespace e3d
