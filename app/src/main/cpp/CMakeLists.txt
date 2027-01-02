cmake_minimum_required(VERSION 3.22.1)
project(retropocket C CXX)

include(FetchContent)

# ---------------------------------------------------------------------------
# Small decoders for the Enhanced mode's graphics pack, pinned like mGBA below:
# Brotli (MIT), LZFSE (BSD-3-Clause) and stb_image (public domain / MIT).
# ---------------------------------------------------------------------------
FetchContent_Declare(brotli URL https://github.com/google/brotli/archive/eb91887887564007363be8e098a1809bae3967b0.tar.gz)
FetchContent_Declare(lzfse URL https://github.com/lzfse/lzfse/archive/e634ca58b4821d9f3d560cdc6df5dec02ffc93fd.tar.gz)
FetchContent_Declare(stb URL https://github.com/nothings/stb/archive/21866938dc8288aec83f31bb02e655a0d3847cd7.tar.gz)
foreach(dep brotli lzfse stb)
    FetchContent_GetProperties(${dep})
    if(NOT ${dep}_POPULATED)
        FetchContent_Populate(${dep})   # sources only; their own build files aren't used
    endif()
endforeach()
file(GLOB BROTLI_SOURCES ${brotli_SOURCE_DIR}/c/common/*.c ${brotli_SOURCE_DIR}/c/dec/*.c)
add_library(packcodecs STATIC ${BROTLI_SOURCES}
    ${lzfse_SOURCE_DIR}/src/lzfse_decode.c
    ${lzfse_SOURCE_DIR}/src/lzfse_decode_base.c
    ${lzfse_SOURCE_DIR}/src/lzfse_fse.c
    ${lzfse_SOURCE_DIR}/src/lzvn_decode_base.c)
target_include_directories(packcodecs PUBLIC
    ${brotli_SOURCE_DIR}/c/include ${brotli_SOURCE_DIR}/c ${lzfse_SOURCE_DIR}/src ${stb_SOURCE_DIR})
target_compile_options(packcodecs PRIVATE -O3 -w)
set_target_properties(packcodecs PROPERTIES POSITION_INDEPENDENT_CODE ON)

# ---------------------------------------------------------------------------
# Official mGBA source (MPL-2.0). Downloaded as a tarball at configure time,
# so no git is needed on the build machine. Change MGBA_REF to update.
# ---------------------------------------------------------------------------
set(MGBA_REF "39a3d93ac94bcf5cea48b1d1ecbe2029099d973e" CACHE STRING "mGBA commit or tag to build")

# Use a local checkout instead of downloading (optional):
#   -DMGBA_SOURCE_DIR=/path/to/mgba   (add to arguments in app/build.gradle.kts)
set(MGBA_SOURCE_DIR "" CACHE PATH "Local mGBA source tree (optional)")

if(MGBA_SOURCE_DIR)
    set(mgba_SOURCE_DIR ${MGBA_SOURCE_DIR})
else()
    FetchContent_Declare(mgba
        URL https://github.com/mgba-emu/mgba/archive/${MGBA_REF}.tar.gz)
    FetchContent_GetProperties(mgba)
    if(NOT mgba_POPULATED)
        FetchContent_Populate(mgba)
    endif()
endif()

# Build ONLY the libretro core, with every optional dependency off.
set(BUILD_LIBRETRO   ON  CACHE BOOL "" FORCE)
set(BUILD_QT         OFF CACHE BOOL "" FORCE)
set(BUILD_SDL        OFF CACHE BOOL "" FORCE)
set(BUILD_SHARED     OFF CACHE BOOL "" FORCE)
set(BUILD_STATIC     OFF CACHE BOOL "" FORCE)
set(BUILD_GL         OFF CACHE BOOL "" FORCE)
set(BUILD_GLES2      OFF CACHE BOOL "" FORCE)
set(BUILD_GLES3      OFF CACHE BOOL "" FORCE)
set(BUILD_LTO        OFF CACHE BOOL "" FORCE)
foreach(dep EPOXY FFMPEG ZLIB MINIZIP PNG LIBZIP SQLITE3 ELF LUA JSON_C FREETYPE LZMA DISCORD_RPC EDITLINE)
    set(USE_${dep} OFF CACHE BOOL "" FORCE)
endforeach()
set(SKIP_GIT ON CACHE BOOL "" FORCE)

# 16 KB page alignment (required for Android 15+ devices that use 16 KB pages).
set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -Wl,-z,max-page-size=16384")

add_subdirectory(${mgba_SOURCE_DIR} ${CMAKE_BINARY_DIR}/mgba)

# mGBA names the core "mgba_libretro.so"; Android only extracts/loads lib*.so.
set_target_properties(mgba_libretro PROPERTIES PREFIX "lib")
target_compile_options(mgba_libretro PRIVATE -O3)

# ---------------------------------------------------------------------------
# Our frontend
# ---------------------------------------------------------------------------
add_library(retropocket SHARED
    emulator.cpp
    audio_output.cpp
    renderer.cpp
    enhanced/data.cpp
    enhanced/field.cpp
    enhanced/world.cpp
    jni_bridge.cpp)

set_target_properties(retropocket PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
target_include_directories(retropocket PRIVATE ${mgba_SOURCE_DIR}/src/platform/libretro)
target_compile_options(retropocket PRIVATE -O2 -Wall -Wextra -Wno-unused-parameter)

# Battles in 3D: superdream's own Swift code, compiled for Android (see tools/superdream/README.md).
# It is there for real phones only. Other builds leave battles in 2D.
set(SUPERDREAM ${CMAKE_CURRENT_SOURCE_DIR}/../jniLibs/${ANDROID_ABI}/libsuperdream.so)
if(EXISTS ${SUPERDREAM})
    add_library(superdream SHARED IMPORTED)
    set_target_properties(superdream PROPERTIES IMPORTED_LOCATION ${SUPERDREAM})
    target_sources(retropocket PRIVATE enhanced/battle.cpp)
    target_compile_definitions(retropocket PRIVATE RP_BATTLES)
    target_link_libraries(retropocket superdream)
endif()

target_link_libraries(retropocket
    packcodecs
    mgba_libretro
    android
    log
    aaudio
    EGL
    GLESv3)
