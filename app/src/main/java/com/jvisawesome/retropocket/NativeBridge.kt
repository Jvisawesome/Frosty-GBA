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
