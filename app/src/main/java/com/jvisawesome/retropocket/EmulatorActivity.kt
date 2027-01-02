package com.jvisawesome.retropocket

import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import com.jvisawesome.retropocket.ui.GameOverlay
import com.jvisawesome.retropocket.ui.OverlayActions
import com.jvisawesome.retropocket.ui.OverlayState
import com.jvisawesome.retropocket.ui.FrostyTheme
import com.jvisawesome.retropocket.ui.SlotInfo
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.abs

class EmulatorActivity : ComponentActivity(), SurfaceHolder.Callback {

    private lateinit var settings: Settings
    private lateinit var library: RomLibrary
    private lateinit var rom: File
    private lateinit var surfaceView: SurfaceView
    private lateinit var overlay: ControllerOverlay
    private val ui = OverlayState()
    private val io = Executors.newSingleThreadExecutor()

    private var touchMask = 0
    private var keyMask = 0
    private var axisMask = 0
    private var fastForward = false
    private var holdFastForward = false
    private var touchHoldFastForward = false
    private var isGameBoy = false
    private var activeSkinId = ""
    private var resumed = false
    private var gameLoaded = false

    // Playtime: counted only while the game is actually running.
    private var playtimeMs = 0L
    private var runningSince = 0L

    private val handler = Handler(Looper.getMainLooper())
    private val fpsUpdater = object : Runnable {
        override fun run() {
            ui.fps = NativeBridge.nativeGetFps()
            handler.postDelayed(this, 500)
        }
    }

    // ------------------------------------------------------------- lifecycle

    private val modelPicker = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        ModelImport.start(this, uris)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        settings = Settings(this)
        library = RomLibrary(this)
        val path = intent.getStringExtra(EXTRA_ROM_PATH)
        if (path == null) {
            finish()
            return
        }
        rom = File(path)
        val game = library.game(rom).let { if (BuildConfig.STANDALONE) it.copy(title = getString(R.string.app_name)) else it }
        isGameBoy = game.platform != "GBA"
        playtimeMs = game.playtimeMs

        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.attributes = window.attributes.apply {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }

        surfaceView = SurfaceView(this)
        surfaceView.holder.addCallback(this)
        overlay = ControllerOverlay(this).apply {
            onButtonsChanged = { mask ->
                touchMask = mask
                pushButtons()
            }
            onMenu = { openMenu() }
            onFastForwardToggle = { setFastForward(!fastForward) }
            onFastForwardHold = { held -> touchHoldFastForward = held; applyFastForward() }
            onQuickSave = { quickSave() }
            onQuickLoad = { quickLoad() }
            onLayoutChanged = { pushViewport() }
        }
        val composeView = ComposeView(this).apply {
            setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
            setContent {
                FrostyTheme(dark = true) {
                    GameOverlay(
                        state = ui,
                        title = game.title,
                        settings = settings,
                        actions = OverlayActions(
                            onResume = { closeMenu() },
                            onSaveSlot = ::saveSlot,
                            onLoadSlot = ::loadSlot,
                            onToggleFastForward = { setFastForward(!fastForward); closeMenu() },
                            onReset = { NativeBridge.nativeReset(); closeMenu() },
                            onExit = { leave() },
                            onEnhanced = ::enhancedPressed,
                            onPackInstalled = ::packInstalled,
                            onImportModels = { modelPicker.launch(arrayOf("*/*")) },
                            onRemoveModels = { ModelImport.removeAll(this@EmulatorActivity) },
                            onSettingsChanged = {
                                settings.applyToNative()
                                applyLocalSettings()
                            },
                        ),
                    )
                }
            }
        }

        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        root.addView(surfaceView, FrameLayout.LayoutParams(-1, -1))
        root.addView(overlay, FrameLayout.LayoutParams(-1, -1))
        root.addView(composeView, FrameLayout.LayoutParams(-1, -1))
        root.setOnApplyWindowInsetsListener { _, insets ->
            val cutout = insets.displayCutout
            overlay.safeInsets = if (cutout != null) {
                Rect(cutout.safeInsetLeft, cutout.safeInsetTop, cutout.safeInsetRight, cutout.safeInsetBottom)
            } else {
                Rect()
            }
            insets
        }
        setContentView(root)
        enterImmersive()

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                when {
                    !ui.menuOpen -> openMenu()
                    ui.page != OverlayState.Page.Main -> ui.page = OverlayState.Page.Main
                    else -> closeMenu()
                }
            }
        })

        NativeBridge.rumbleListener = { level -> handler.post { rumble(level) } }
        NativeBridge.nativeInit(library.systemDir.absolutePath, library.saveDir.absolutePath)
        settings.applyToNative()
        applyLocalSettings()

        gameLoaded = NativeBridge.nativeLoadGame(rom.absolutePath)
        if (!gameLoaded) {
            Toast.makeText(this, "Could not load ${game.title}", Toast.LENGTH_LONG).show()
            finish()
            return
        }
        library.markPlayed(rom)
        if (NativeBridge.nativeCanEnhance()) {
            ui.canEnhance = true
            if (settings.enhancedTrial) {
                settings.enhancedTrial = false
                settings.enhanced = false
                ui.showToast("3D was turned off after a problem")
            }
            ui.enhanced = settings.enhanced
            GraphicsPack.refresh(this)
            ModelImport.refresh(this)
            applyEnhanced()
        } else {
            ui.enhanceProblem = NativeBridge.nativeEnhanceProblem()
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        enterImmersive()
        if (gameLoaded && !ui.menuOpen) {
            NativeBridge.nativeSetPaused(false)
            startPlayClock()
        }
        if (settings.showFps) handler.post(fpsUpdater)
        if (NativeBridge.nativeEnhancedState() != 0) {
            settings.enhancedTrial = true
            handler.removeCallbacks(trialEnd)
            shownSeconds = 0
            handler.postDelayed(trialEnd, 1000)
        }
    }

    override fun onPause() {
        super.onPause()
        handler.removeCallbacks(trialEnd)
        settings.enhancedTrial = false   // left normally
        resumed = false
        handler.removeCallbacks(fpsUpdater)
        if (gameLoaded) {
            stopPlayClock()
            NativeBridge.nativeSetPaused(true)   // also writes the save file
            NativeBridge.nativeSetButtons(0)
            saveAutoCover()
        }
        stopRumble()
    }

    override fun onDestroy() {
        super.onDestroy()
        NativeBridge.rumbleListener = null
        handler.removeCallbacksAndMessages(null)
        if (gameLoaded) {
            NativeBridge.nativeSetSurface(null)
            NativeBridge.nativeUnloadGame()
            gameLoaded = false
        }
        io.shutdown()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) enterImmersive()
    }

    // ------------------------------------------------------------- playtime

    private fun currentRunMs() = if (runningSince > 0) SystemClock.elapsedRealtime() - runningSince else 0L

    private fun startPlayClock() {
        if (runningSince == 0L) runningSince = SystemClock.elapsedRealtime()
    }

    private fun stopPlayClock() {
        val ran = currentRunMs()
        runningSince = 0L
        if (ran > 0) {
            playtimeMs += ran
            library.addPlaytime(rom, ran)
        }
    }

    /** The last frame becomes the game's picture in the library. */
    private fun saveAutoCover() {
        val bmp = NativeBridge.captureFrame() ?: return
        val dest = library.autoCover(rom)
        io.execute {
            runCatching { library.savePng(bmp, dest) }
            bmp.recycle()
        }
    }

    // --------------------------------------------------------------- surface

    override fun surfaceCreated(holder: SurfaceHolder) {}

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        if (!gameLoaded) return
        pushViewport()
        NativeBridge.nativeSetSurface(holder.surface)
    }

    private fun pushViewport() {
        val r = overlay.gameRect
        NativeBridge.nativeSetViewport(r.left, r.top, r.width(), r.height())
        if (overlay.floating) NativeBridge.nativeSetEnhancedViewport(0, 0, overlay.width, overlay.height)
        else NativeBridge.nativeSetEnhancedViewport(0, 0, 0, 0)
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        if (gameLoaded) NativeBridge.nativeSetSurface(null)
    }

    // --------------------------------------------------------------- 3D world

    private fun applyEnhanced() {
        val root = if (ui.canEnhance && settings.enhanced) GraphicsPack.installedRoot(this) else null
        handler.removeCallbacks(trialEnd)
        settings.enhancedTrial = root != null
        NativeBridge.nativeSetEnhanced(root?.absolutePath ?: "")
        if (root != null) handler.postDelayed(trialEnd, 1000)
    }

    /** 3D counts as working after ten seconds on screen. */
    private var shownSeconds = 0
    private val trialEnd = object : Runnable {
        override fun run() {
            shownSeconds = if (NativeBridge.nativeEnhancedState() == 3) shownSeconds + 1 else 0
            if (shownSeconds >= 10) settings.enhancedTrial = false
            else handler.postDelayed(this, 1000)
        }
    }

    /** The one button for everything about the 3D world. */
    private fun enhancedPressed() {
        when (GraphicsPack.status) {
            GraphicsPack.Status.Installed -> if (settings.enhanced && !GraphicsPack.hasBattles) {
                // The old files are replaced, so the 3D world rests until the new ones are there.
                NativeBridge.nativeSetEnhanced("")
                GraphicsPack.install(this)
            } else {
                settings.enhanced = !settings.enhanced
                ui.enhanced = settings.enhanced
                applyEnhanced()
                closeMenu()
            }
            is GraphicsPack.Status.Downloading -> GraphicsPack.cancel()
            is GraphicsPack.Status.Unpacking -> {}
            else -> {
                settings.enhanced = true
                ui.enhanced = true
                GraphicsPack.install(this)
            }
        }
    }

    /** The pack finished installing, maybe in the middle of playing. */
    private fun packInstalled() {
        if (!gameLoaded) return
        applyEnhanced()
        if (settings.enhanced) ui.showToast("3D world ready")
    }

    // ------------------------------------------------------------------ menu

    private fun openMenu() {
        if (ui.menuOpen || !gameLoaded) return
        stopPlayClock()
        NativeBridge.nativeSetPaused(true)
        overlay.releaseAll()
        keyMask = 0; axisMask = 0; touchMask = 0
        pushButtons()
        ui.snapshot = NativeBridge.captureFrame()?.asImageBitmap()
        refreshSlots()
        ui.fastForward = fastForward
        ui.playtimeMs = playtimeMs
        ui.page = OverlayState.Page.Main
        ui.menuOpen = true
        overlay.visibility = View.INVISIBLE
    }

    private fun closeMenu() {
        if (!ui.menuOpen) return
        ui.menuOpen = false
        ui.page = OverlayState.Page.Main
        overlay.visibility = View.VISIBLE
        enterImmersive()
        if (resumed) {
            NativeBridge.nativeSetPaused(false)
            startPlayClock()
        }
    }

    /** To the library, or to the game files where this is an app of its own. */
    private fun leave() {
        if (BuildConfig.STANDALONE) packageManager.getLaunchIntentForPackage(packageName)?.let {
            startActivity(it.putExtra(EXTRA_SETUP, true))
        }
        finish()
    }

    private fun refreshSlots() {
        ui.slots = (1..SLOTS).map { slot ->
            val f = library.stateFile(rom, slot)
            SlotInfo(slot, f.isFile, f.lastModified(), library.stateThumb(rom, slot))
        }
    }

    private fun saveSlot(slot: Int) {
        val file = library.stateFile(rom, slot)
        if (NativeBridge.nativeSaveState(file.absolutePath)) {
            NativeBridge.captureFrame()?.let { bmp ->
                runCatching { library.savePng(bmp, library.stateThumb(rom, slot)) }
                bmp.recycle()
            }
            refreshSlots()
            ui.showToast("Saved to slot $slot")
            closeMenu()
        } else {
            ui.showToast("Couldn't save the state")
        }
    }

    /** GBA games use the GBA skin setting, Game Boy / Color games their own one. */
    private fun applySkin() {
        val id = if (isGameBoy) settings.skinGbc else settings.skin
        if (id == activeSkinId) return
        activeSkinId = id
        val pack = DeltaSkins.byId(this, id)
        if (pack != null) {
            overlay.deltaSkin = DeltaSkinController(pack)
        } else {
            overlay.deltaSkin = null
            val skin = Skins.byId(if (id.startsWith(DeltaSkins.ID_PREFIX)) "frost" else id)
            if (overlay.skin != skin) overlay.skin = skin
        }
    }

    // Quick save / load buttons on Delta skins use a hidden slot 0.
    private fun quickSave() {
        if (ui.menuOpen) return
        if (NativeBridge.nativeSaveState(library.stateFile(rom, 0).absolutePath)) ui.showToast("Quick saved")
        else ui.showToast("Couldn't quick save")
    }

    private fun quickLoad() {
        if (ui.menuOpen) return
        val f = library.stateFile(rom, 0)
        if (f.isFile && NativeBridge.nativeLoadState(f.absolutePath)) ui.showToast("Quick loaded")
        else ui.showToast("No quick save yet")
    }

    private fun loadSlot(slot: Int) {
        val file = library.stateFile(rom, slot)
        if (file.isFile && NativeBridge.nativeLoadState(file.absolutePath)) {
            ui.showToast("Loaded slot $slot")
            closeMenu()
        } else {
            ui.showToast("That slot couldn't be loaded")
        }
    }

    // ----------------------------------------------------------------- input

    private fun pushButtons() {
        NativeBridge.nativeSetButtons(touchMask or keyMask or axisMask)
    }

    private fun isController(event: android.view.InputEvent): Boolean {
        val src = event.source
        return src and InputDevice.SOURCE_GAMEPAD == InputDevice.SOURCE_GAMEPAD ||
            src and InputDevice.SOURCE_JOYSTICK == InputDevice.SOURCE_JOYSTICK ||
            src and InputDevice.SOURCE_DPAD == InputDevice.SOURCE_DPAD ||
            src and InputDevice.SOURCE_KEYBOARD == InputDevice.SOURCE_KEYBOARD
    }

    private fun keyToButton(keyCode: Int): Int {
        val swap = settings.swapFaceButtons
        return when (keyCode) {
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_W -> NativeBridge.BTN_UP
            KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_S -> NativeBridge.BTN_DOWN
            KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_A -> NativeBridge.BTN_LEFT
            KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.KEYCODE_D -> NativeBridge.BTN_RIGHT
            // Positional by default: the bottom face button is B, the right one is A.
            KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_BUTTON_X ->
                if (swap) NativeBridge.BTN_A else NativeBridge.BTN_B
            KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BUTTON_Y ->
                if (swap) NativeBridge.BTN_B else NativeBridge.BTN_A
            KeyEvent.KEYCODE_X, KeyEvent.KEYCODE_K -> NativeBridge.BTN_A
            KeyEvent.KEYCODE_Z, KeyEvent.KEYCODE_J -> NativeBridge.BTN_B
            KeyEvent.KEYCODE_BUTTON_L1, KeyEvent.KEYCODE_Q -> NativeBridge.BTN_L
            KeyEvent.KEYCODE_BUTTON_R1, KeyEvent.KEYCODE_E -> NativeBridge.BTN_R
            KeyEvent.KEYCODE_BUTTON_START, KeyEvent.KEYCODE_ENTER -> NativeBridge.BTN_START
            KeyEvent.KEYCODE_BUTTON_SELECT, KeyEvent.KEYCODE_SHIFT_RIGHT, KeyEvent.KEYCODE_DEL -> NativeBridge.BTN_SELECT
            else -> 0
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (ui.menuOpen) {
            // Let a controller drive the menu: confirm button = select, cancel button = back.
            when (event.keyCode) {
                KeyEvent.KEYCODE_BUTTON_A ->
                    return super.dispatchKeyEvent(KeyEvent(event.action, KeyEvent.KEYCODE_DPAD_CENTER))
                KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BUTTON_MODE, KeyEvent.KEYCODE_ESCAPE -> {
                    if (event.action == KeyEvent.ACTION_UP) onBackPressedDispatcher.onBackPressed()
                    return true
                }
            }
            return super.dispatchKeyEvent(event)
        }
        if (!isController(event)) return super.dispatchKeyEvent(event)
        val down = event.action == KeyEvent.ACTION_DOWN
        when (event.keyCode) {
            KeyEvent.KEYCODE_BUTTON_MODE, KeyEvent.KEYCODE_ESCAPE -> {
                if (down && event.repeatCount == 0) openMenu()
                return true
            }
            KeyEvent.KEYCODE_BUTTON_R2, KeyEvent.KEYCODE_SPACE -> {
                if (event.repeatCount == 0) { holdFastForward = down; applyFastForward() }
                return true
            }
            KeyEvent.KEYCODE_BUTTON_L2 -> {
                if (down && event.repeatCount == 0) setFastForward(!fastForward)
                return true
            }
        }
        val bit = keyToButton(event.keyCode)
        if (bit == 0) return super.dispatchKeyEvent(event)
        keyMask = if (down) keyMask or bit else keyMask and bit.inv()
        pushButtons()
        controllerUsed()
        return true
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (ui.menuOpen ||
            event.source and InputDevice.SOURCE_JOYSTICK != InputDevice.SOURCE_JOYSTICK ||
            event.action != MotionEvent.ACTION_MOVE
        ) {
            return super.dispatchGenericMotionEvent(event)
        }
        val x = pick(event.getAxisValue(MotionEvent.AXIS_HAT_X), event.getAxisValue(MotionEvent.AXIS_X))
        val y = pick(event.getAxisValue(MotionEvent.AXIS_HAT_Y), event.getAxisValue(MotionEvent.AXIS_Y))
        var m = 0
        if (x < -0.5f) m = m or NativeBridge.BTN_LEFT
        if (x > 0.5f) m = m or NativeBridge.BTN_RIGHT
        if (y < -0.5f) m = m or NativeBridge.BTN_UP
        if (y > 0.5f) m = m or NativeBridge.BTN_DOWN
        val trigger = maxOf(event.getAxisValue(MotionEvent.AXIS_RTRIGGER), event.getAxisValue(MotionEvent.AXIS_GAS))
        val wantFf = trigger > 0.5f
        if (wantFf != holdFastForward) { holdFastForward = wantFf; applyFastForward() }
        if (m != axisMask) {
            axisMask = m
            pushButtons()
            controllerUsed()
        }
        return true
    }

    private fun pick(hat: Float, stick: Float) = if (abs(hat) > abs(stick)) hat else stick

    /** Hides the touch buttons while a controller is used; touching the screen brings them back. */
    private fun controllerUsed() {
        if (settings.autoHideControls && !overlay.controlsHidden) overlay.controlsHidden = true
    }

    // ---------------------------------------------------------- fast-forward

    private fun setFastForward(enabled: Boolean) {
        fastForward = enabled
        ui.fastForward = enabled
        applyFastForward()
    }

    private fun applyFastForward() {
        val active = fastForward || holdFastForward || touchHoldFastForward
        overlay.fastForwardActive = active
        NativeBridge.nativeSetFastForward(active, settings.fastForwardSpeed)
    }

    // ---------------------------------------------------------------- rumble

    private val vibrator: Vibrator? by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    private fun rumble(level: Float) {
        val v = vibrator ?: return
        if (!v.hasVibrator()) return
        if (level <= 0.01f || !resumed) {
            v.cancel()
        } else {
            val amp = (level * 255).toInt().coerceIn(1, 255)
            v.vibrate(VibrationEffect.createOneShot(2000, amp))
        }
    }

    private fun stopRumble() {
        vibrator?.cancel()
    }

    // -------------------------------------------------------------- settings

    private fun applyLocalSettings() {
        overlay.haptics = settings.haptics
        overlay.opacity = settings.controlsOpacity
        overlay.integerScale = settings.integerScale
        if (isGameBoy) overlay.setScreenSize(160, 144) else overlay.setScreenSize(240, 160)
        applySkin()
        handler.removeCallbacks(fpsUpdater)
        if (settings.showFps) {
            handler.post(fpsUpdater)
        } else {
            ui.fps = null
        }
        applyFastForward()
    }

    // ------------------------------------------------------------- immersive

    private fun enterImmersive() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                or View.SYSTEM_UI_FLAG_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN)
        }
    }

    companion object {
        const val EXTRA_ROM_PATH = "rom_path"
        const val EXTRA_SETUP = "setup"
        private const val SLOTS = 6
    }
}
