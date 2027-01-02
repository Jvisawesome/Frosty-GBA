# Battles in 3D: how `libsuperdream.so` is made
`app/src/main/jniLibs/arm64-v8a/libsuperdream.so` is [superdream](https://github.com/achimala/superdream)
(commit 75a489d) compiled for Android, unchanged except for the files in `overlay/`. It reads the running game and
says, sixty times a second, where everything in a battle is. `app/src/main/cpp/enhanced/battle.cpp` draws that.

- `Shims/` stands in for the Apple modules the code imports. `Glue/Port.swift` is the door to C++ (`Bridge/superdream.h`).
- `build.sh android -Osize`, the C files, then `link.sh` build it with Swift 6.3.2, its Android SDK and NDK r27d.
  Paths at the top of the scripts are those of the machine it was built on.
- `import.sh` builds the C++ behind the model importer, with Draco 1.5.9 (Apache 2.0) and libwebp 1.5.0 (BSD).
  `Glue/Import.swift` is its door; the converter itself is superdream's.
- `shaders/` turns superdream's Metal shaders into OpenGL ES 3.0: `gen.py`, then `header.py` write `battle_shaders.h`.

Not ported: the filmed special moves (ordinary move animations play instead), double battles and superdream's own menus.

Licence: PolyForm Noncommercial 1.0.0, parts MIT, like superdream. Swift and its libraries: Apache 2.0 with Runtime
Library Exception. ICU inside Foundation: Unicode licence.
