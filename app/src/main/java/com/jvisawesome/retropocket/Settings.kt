package com.jvisawesome.retropocket

import android.content.Context

/** User settings, stored in SharedPreferences and pushed to the native side. */
class Settings(context: Context) {

    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    // --- Video
    /** 0 = pixel perfect (nearest), 1 = smooth (bilinear), 2 = sharp (recommended). */
    var filter: Int
        get() = prefs.getInt("filter", 2)
        set(v) = prefs.edit().putInt("filter", v).apply()
    var integerScale: Boolean
        get() = prefs.getBoolean("integer_scale", false)
        set(v) = prefs.edit().putBoolean("integer_scale", v).apply()
    var frameBlend: Boolean
        get() = prefs.getBoolean("frame_blend", false)
        set(v) = prefs.edit().putBoolean("frame_blend", v).apply()
    var colorCorrect: Boolean
        get() = prefs.getBoolean("color_correct", false)
        set(v) = prefs.edit().putBoolean("color_correct", v).apply()
    /** Show Emerald's overworld in 3D once its graphics pack is installed. */
    var enhanced: Boolean
        get() = prefs.getBoolean("enhanced_3d", true)
        set(v) = prefs.edit().putBoolean("enhanced_3d", v).apply()
    /** Set while 3D starts. Still set at the next launch = it froze or crashed the app. */
    var enhancedTrial: Boolean
        get() = prefs.getBoolean("enhanced_3d_trial", false)
        set(v) { prefs.edit().putBoolean("enhanced_3d_trial", v).commit() }   // must survive a crash
    var showFps: Boolean
        get() = prefs.getBoolean("show_fps", false)
        set(v) = prefs.edit().putBoolean("show_fps", v).apply()

    // --- Performance (mGBA core options)
    var idleOptimization: String
        get() = prefs.getString("idle_opt", IDLE_VALUES[0]) ?: IDLE_VALUES[0]
        set(v) = prefs.edit().putString("idle_opt", v).apply()
    var frameskip: Int
        get() = prefs.getInt("frameskip", 0)
        set(v) = prefs.edit().putInt("frameskip", v).apply()
    /** 0 = unlimited. */
    var fastForwardSpeed: Float
        get() = prefs.getFloat("ff_speed", 3f)
        set(v) = prefs.edit().putFloat("ff_speed", v).apply()

    // --- Audio
    var lowPassFilter: Boolean
        get() = prefs.getBoolean("low_pass", false)
        set(v) = prefs.edit().putBoolean("low_pass", v).apply()
    var volume: Int
        get() = prefs.getInt("volume", 100)
        set(v) = prefs.edit().putInt("volume", v).apply()

    // --- System
    var skipBiosIntro: Boolean
        get() = prefs.getBoolean("skip_bios", true)
        set(v) = prefs.edit().putBoolean("skip_bios", v).apply()

    // --- Look
    /** Skin for GBA games. */
    var skin: String
        get() = prefs.getString("skin", "frost") ?: "frost"
        set(v) = prefs.edit().putString("skin", v).apply()
    /** Skin for Game Boy and Game Boy Color games (their screen is a different shape). */
    var skinGbc: String
        get() = prefs.getString("skin_gbc", "frost") ?: "frost"
        set(v) = prefs.edit().putString("skin_gbc", v).apply()

    // --- Controls
    var haptics: Boolean
        get() = prefs.getBoolean("haptics", true)
        set(v) = prefs.edit().putBoolean("haptics", v).apply()
    var controlsOpacity: Int
        get() = prefs.getInt("opacity", 55)
        set(v) = prefs.edit().putInt("opacity", v).apply()
    var autoHideControls: Boolean
        get() = prefs.getBoolean("auto_hide", true)
        set(v) = prefs.edit().putBoolean("auto_hide", v).apply()
    /** false = positional (bottom face button = B, right = A), true = by label. */
    var swapFaceButtons: Boolean
        get() = prefs.getBoolean("swap_face", false)
        set(v) = prefs.edit().putBoolean("swap_face", v).apply()

    fun applyToNative() {
        NativeBridge.nativeSetVideo(filter, integerScale, frameBlend, colorCorrect)
        NativeBridge.nativeSetOption("mgba_idle_optimization", idleOptimization)
        NativeBridge.nativeSetOption("mgba_frameskip", frameskip.toString())
        NativeBridge.nativeSetOption("mgba_audio_low_pass_filter", if (lowPassFilter) "enabled" else "disabled")
        NativeBridge.nativeSetOption("mgba_skip_bios", if (skipBiosIntro) "ON" else "OFF")
        NativeBridge.nativeSetOption("mgba_use_bios", "ON") // only used if a BIOS file was imported
        // Game Boy / Color: pick the right hardware for each game, keep the 160x144 screen.
        NativeBridge.nativeSetOption("mgba_gb_model", "Autodetect")
        NativeBridge.nativeSetOption("mgba_sgb_borders", "OFF")
        NativeBridge.nativeSetVolume(volume / 100f)
    }

    companion object {
        val IDLE_VALUES = arrayOf("Remove Known", "Detect and Remove", "Don't Remove")
        val IDLE_LABELS = arrayOf("Remove known (fast)", "Detect and remove (aggressive)", "Off (most accurate)")
        val FILTER_LABELS = arrayOf("Pixel perfect", "Smooth", "Sharp (recommended)")
        val FF_VALUES = floatArrayOf(2f, 3f, 4f, 8f, 0f)
        val FF_LABELS = arrayOf("2x", "3x", "4x", "8x", "Unlimited")
    }
}
