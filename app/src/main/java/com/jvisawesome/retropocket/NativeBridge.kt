package com.jvisawesome.retropocket

import android.graphics.Bitmap
import android.view.Surface

/**
 * Thin JNI layer over the native frontend (app/src/main/cpp), which drives the
 * official mGBA libretro core (libmgba_libretro.so).
 */
object NativeBridge {

    init {
        System.loadLibrary("mgba_libretro")
        System.loadLibrary("retropocket")
    }

    // Button bits = libretro joypad IDs (RETRO_DEVICE_ID_JOYPAD_*).
    const val BTN_B = 1 shl 0
    const val BTN_SELECT = 1 shl 2
    const val BTN_START = 1 shl 3
    const val BTN_UP = 1 shl 4
    const val BTN_DOWN = 1 shl 5
    const val BTN_LEFT = 1 shl 6
    const val BTN_RIGHT = 1 shl 7
    const val BTN_A = 1 shl 8
    const val BTN_L = 1 shl 10
    const val BTN_R = 1 shl 11

    /** Called from the emulation thread when a game with a rumble cartridge vibrates. */
    @Volatile
    var rumbleListener: ((Float) -> Unit)? = null

    @JvmStatic
    fun onRumble(level: Float) {
        rumbleListener?.invoke(level)
    }

    @JvmStatic external fun nativeInit(systemDir: String, saveDir: String): Boolean
    @JvmStatic external fun nativeLoadGame(path: String): Boolean
    @JvmStatic external fun nativeUnloadGame()
    @JvmStatic external fun nativeSetSurface(surface: Surface?)
    @JvmStatic external fun nativeSetViewport(x: Int, y: Int, w: Int, h: Int)
    @JvmStatic external fun nativeSetPaused(paused: Boolean)
    @JvmStatic external fun nativeSetButtons(mask: Int)
    @JvmStatic external fun nativeSetFastForward(enabled: Boolean, speed: Float)
    @JvmStatic external fun nativeSaveState(path: String): Boolean
    @JvmStatic external fun nativeLoadState(path: String): Boolean
    @JvmStatic external fun nativeReset()
    @JvmStatic external fun nativeFlushSave()
    @JvmStatic external fun nativeSetOption(key: String, value: String)
    @JvmStatic external fun nativeGetOption(key: String): String
    @JvmStatic external fun nativeSetVideo(filter: Int, integerScale: Boolean, frameBlend: Boolean, colorCorrect: Boolean)
    @JvmStatic external fun nativeSetVolume(volume: Float)
    @JvmStatic external fun nativeGetFps(): Float

    // --- Enhanced mode (3D overworld for Emerald)
    /** True when the loaded game is English Emerald and the 3D world can follow it. */
    @JvmStatic external fun nativeCanEnhance(): Boolean
    /** Why an Emerald game can't be shown in 3D; empty for other games. */
    @JvmStatic external fun nativeEnhanceProblem(): String
    /** Folder of the installed graphics pack, or "" to show the original picture. */
    @JvmStatic external fun nativeSetEnhanced(root: String)
    /** Where the 3D view goes; all zero = the same place as the original picture. */
    @JvmStatic external fun nativeSetEnhancedViewport(x: Int, y: Int, w: Int, h: Int)
    /** 0 off, 1 original picture (battle, menu), 2 loading, 3 showing 3D. */
    @JvmStatic external fun nativeEnhancedState(): Int
    // The player's own models, all from one background thread: open, match and convert, close.
    @JvmStatic external fun nativeModelsOpen(pack: String, own: String): Boolean
    /** Who a file could be, by its name: keys separated by commas. */
    @JvmStatic external fun nativeModelsMatch(path: String): String
    /** "1" for a model without joints, "2" for one that moves, otherwise what went wrong. */
    @JvmStatic external fun nativeModelsConvert(glb: ByteArray, key: String): String
    /** Makes the battles use them. Returns how many there are. */
    @JvmStatic external fun nativeModelsClose(own: String): Int

    @JvmStatic external fun nativePackBegin(root: String, generation: String): Long
    @JvmStatic external fun nativePackAdd(handle: Long, file: String, decodedBytes: Long): String?
    @JvmStatic external fun nativePackEnd(handle: Long, complete: Boolean): String?

    /** [width, height, ARGB pixels...] of the last frame, or null. */
    @JvmStatic external fun nativeGetFrame(): IntArray?

    /** The last emulated frame as a Bitmap, or null if nothing has been drawn yet. */
    fun captureFrame(): Bitmap? {
        val data = nativeGetFrame() ?: return null
        val w = data[0]
        val h = data[1]
        if (w <= 0 || h <= 0 || data.size < w * h + 2) return null
        return Bitmap.createBitmap(data, 2, w, w, h, Bitmap.Config.ARGB_8888)
    }
}
