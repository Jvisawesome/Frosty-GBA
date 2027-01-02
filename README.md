# Frosty GBA
This is an emulator that wraps the mGBA core for a simple easy to use app with no adds or telemetry. Just add your games, and play. Supports GBA and GBC with cool skins and a friendly user experience optimized for speed and compatability.

A standalone Android app built around the **official mGBA libretro core** (the same
`mgba_libretro` core RetroArch uses), with its own lightweight frontend tuned for phones.
Plays GBA, GB and GBC games.

## Two apps

- **Frosty Emerald** (`emerald` variant, the default): one game and no library. It is always in 3D and opens straight into the game.
  The first start asks for your own English Emerald and downloads the 3D graphics. If this version of Frosty GBA is installed too,
  **Copy everything** brings over the game, saves, save states, graphics and your own models. *Game files* in the menu
  imports and exports the save.
- **Frosty GBA** (`library` variant): the emulator with its library.

They install side by side. Choose in Android Studio under *Build > Select Build Variant*. The game still runs on mGBA inside both.

## Build

1. Open this folder in Android Studio (File → Open).
2. If prompted, install the **NDK** and **CMake 3.22.1** (Settings → Languages & Frameworks → Android SDK → SDK Tools).
3. Press **Run**. The first build downloads the mGBA source from GitHub automatically
   (pinned commit in `app/src/main/cpp/CMakeLists.txt`, `MGBA_REF`), so it takes a few minutes.

To use a local mGBA checkout instead, uncomment `-DMGBA_SOURCE_DIR=...` in `app/build.gradle.kts`.

## How it works

```
Kotlin UI (MainActivity, EmulatorActivity, ControllerOverlay)
        │  JNI (NativeBridge.kt ⇄ jni_bridge.cpp)
        ▼
C++ frontend  ── emulator.cpp     emulation thread, frame pacing, saves, core options
              ── renderer.cpp     EGL + OpenGL ES 3 shaders
              ── audio_output.cpp AAudio + resampler with dynamic rate control
        │  libretro API (retro_run, retro_serialize, ...)
        ▼
libmgba_libretro.so  ← official mGBA core, compiled unmodified from source
```

### Performance choices
- **Dedicated native emulation thread** — no Java/Kotlin code runs per frame.
- **Exact frame pacing** at the core's real rate (59.7275 Hz), independent of the screen's
  refresh rate, so 90/120 Hz phones don't run games too fast.
- **Dynamic rate control audio**: the resampler nudges pitch by up to ±0.5% based on buffer
  fill, so the audio clock and emulator clock never drift — no crackles, ~50 ms latency.
- **AAudio low-latency stream** (exclusive mode when available), reopened automatically when
  headphones or Bluetooth change.
- **GPU scaling** with a sharp-bilinear shader (crisp pixels without uneven sizes), plus
  pixel-perfect, smooth, integer scaling, frame blending and LCD color correction options.
- Fast-forward presents at most ~60 frames/s and mutes audio, so the CPU only emulates.
- mGBA's **idle loop removal** enabled by default; native code is always built with -O3/-O2,
  even in debug builds.

## Features
- Import `.gba`, `.gb`, `.gbc` and `.zip` files (multi-select)
- Multi-touch controls: slide between buttons, diagonals, press A+B with one finger
- Portrait and landscape layouts, notch-aware
- Bluetooth/USB controllers and keyboards; controls auto-hide when a controller is used
  (R2/Space = hold fast-forward, L2 = toggle, Home/Esc = menu)
- In-game saves auto-written every 5 s when changed, and on pause/exit (atomic writes)
- 5 save state slots, reset, rumble cartridge support
- Optional real BIOS (`gba_bios.bin`); mGBA's built-in replacement is used otherwise

## 3D world (Pokémon Emerald)
With the English *Pokémon Emerald* (16 MB, CRC32 `1F1C08FB`), the pause menu has a **Get the 3D world** button.
It downloads about 700 MB once, then shows the overworld and battles in 3D while the original game runs underneath.

- Single and double battles are in 3D, on phones. The bag and other full-screen menus show the original picture.
  In double battles the HP boxes are smaller, yours in the upper right corner, and the chosen target stands in a ring.
  Text and HP boxes appear over the 3D view. Pokémon are the pack's own stand-in designs.
- Installed it before battles were in 3D? The button then says **Add 3D battles** and downloads the pack again.
- **Your own models:** pause menu, *Pokémon models*. Choose `.glb` files, or a `.zip` with many of them, named after the
  Pokémon or its Pokédex number (`Pikachu.glb`, `25.glb`, shiny ones in a folder `shiny`). Those with a skeleton use it;
  others sway and lean. Animations inside a file are used when their names say what they are (idle/wait, attack,
  range/special, damage/hit, down/faint, run/walk). Use models you made or have permission to use. None are included or downloaded.
- Pokémon are as large as their Pokédex height says. Only the very small and the very large are drawn in a little, and for
  long ones such as Onix the coiled body counts, not the length.
- Every kind of move has its own motion: punches, kicks, bites, tail and wing blows, spins, breath, casting, cries.
- Grass with wild Pokémon is teal, and ledges have a stone edge.
- With the *Floating* skin the 3D view fills the whole screen. Other skins show it in their screen.
- Installing needs about 1.6 GB free; 700 MB stay in use.
- Based on [superdream](https://github.com/achimala/superdream). **Noncommercial use only**, see
  [credits and licences](app/src/main/cpp/enhanced/NOTICE.md).

## Controller key map (keyboard)
Arrows/WASD = D-pad · X/K = A · Z/J = B · Q = L · E = R · Enter = Start · Backspace = Select

## Legal
mGBA is © Vicki Pfau and contributors, licensed under the Mozilla Public License 2.0
(https://github.com/mgba-emu/mgba). This project does not include or modify mGBA source
files; it downloads and builds them. No games or BIOS files are included — only use games you own.
