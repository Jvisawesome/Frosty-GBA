cmake_minimum_required(VERSION 3.22.1)
project(retropocket C CXX)

include(FetchContent)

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
    jni_bridge.cpp)

set_target_properties(retropocket PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
target_include_directories(retropocket PRIVATE ${mgba_SOURCE_DIR}/src/platform/libretro)
target_compile_options(retropocket PRIVATE -O2 -Wall -Wextra -Wno-unused-parameter)

target_link_libraries(retropocket
    mgba_libretro
    android
    log
    aaudio
    EGL
    GLESv3)
