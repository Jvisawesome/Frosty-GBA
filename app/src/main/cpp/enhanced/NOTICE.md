# 3D world: credits and licences

The 3D view of Emerald's overworld is based on **superdream** by Anshu Chimala and contributors
(<https://github.com/achimala/superdream>, source snapshot `b81bfe41711be5fd995206920de70bc17e3dde3a`).
This is an independent, unofficial adaptation for Android. It is not endorsed by superdream's author.

| Part | Terms |
| --- | --- |
| `world.cpp`, `field.cpp`, and in `shaders.h` everything from Field, Grove, GroveLook, MapWater and Wind | [PolyForm Noncommercial 1.0.0](../../../../../licenses/PolyForm-Noncommercial-1.0.0.txt) |
| In `shaders.h`, everything from Meadow, NatureSurface and MeadowNoise | [MIT](../../../../../licenses/superdream-MIT.txt) |
| The graphics pack the app downloads (not in this repository) | [CC BY-NC 4.0](../../../../../licenses/CC-BY-NC-4.0.txt) |

Required Notice: Copyright 2026 Anshu Chimala and the superdream enhancement contributors. Licensed under PolyForm Noncommercial 1.0.0.

**So the app may not be sold or used commercially while it contains the 3D view.**

## Changes

Rewritten from Swift and Metal to C++ and OpenGL ES 3.0. Only the overworld is included: no 3D battles,
menus or cutscenes. Shadows, wind, level of detail and streaming are simplified. The pack is used as it is.

## Also used, downloaded when building

- [Brotli](https://github.com/google/brotli), MIT
- [LZFSE](https://github.com/lzfse/lzfse), BSD 3-Clause
- [stb_image](https://github.com/nothings/stb), MIT or public domain

No game, and nothing taken from one, is included. You need your own cartridge dump.

## Battles
`libsuperdream.so`, `battle_shaders.h`, `superdream.h` and `GameReader.h` come from superdream's battle code and shaders
(PolyForm Noncommercial 1.0.0, parts MIT), compiled and converted for Android with the changes in `tools/superdream`.
It also contains Draco (Apache 2.0, `licenses/Draco-Apache-2.0.txt`) and libwebp (BSD, `licenses/libwebp-BSD.txt`).
The library contains the Swift runtime and Foundation (Apache 2.0 with Runtime Library Exception, `licenses/Swift-Apache-2.0.txt`).
