package com.jvisawesome.retropocket

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/** A color scheme for the handheld body drawn around the game. */
data class Skin(
    val id: String,
    val name: String,
    val body: Int,          // shell color
    val bezel: Int,         // frame around the screen
    val button: Int,        // d-pad, A/B, shoulder buttons
    val label: Int,         // letters on buttons and printed text
    val accent: Int,        // pressed highlight
    val transparent: Boolean = false,
)

object Skins {
    val all = listOf(
        Skin("frost", "Frost", 0xFFAEDFF7.toInt(), 0xFF1C4F78.toInt(), 0xFF1C4F78.toInt(), 0xFFFFFFFF.toInt(), 0xFF2F9BE0.toInt()),
        Skin("indigo", "Indigo", 0xFF4A45B0.toInt(), 0xFF1E1C47.toInt(), 0xFF2A2766.toInt(), 0xFFE7E5FF.toInt(), 0xFF9C97FF.toInt()),
        Skin("snow", "Snow", 0xFFF3F5F9.toInt(), 0xFF2A2F3A.toInt(), 0xFF3B4252.toInt(), 0xFFFFFFFF.toInt(), 0xFF2F9BE0.toInt()),
        Skin("midnight", "Midnight", 0xFF22262E.toInt(), 0xFF0E1014.toInt(), 0xFF3A404D.toInt(), 0xFFE4E8F0.toInt(), 0xFF4DB3F0.toInt()),
        Skin("berry", "Berry", 0xFFD9446A.toInt(), 0xFF3A1020.toInt(), 0xFF5A1830.toInt(), 0xFFFFE3EA.toInt(), 0xFFFFB3C6.toInt()),
        Skin("lime", "Lime", 0xFFA6D45E.toInt(), 0xFF27341A.toInt(), 0xFF39502A.toInt(), 0xFFF2FFE3.toInt(), 0xFF2E7D32.toInt()),
        Skin("sunset", "Sunset", 0xFFFFA24A.toInt(), 0xFF3B2210.toInt(), 0xFF5A3214.toInt(), 0xFFFFF0E0.toInt(), 0xFFFFE08A.toInt()),
        Skin("clear", "Floating", 0, 0, 0x88141821.toInt(), 0xFFFFFFFF.toInt(), 0xFF2F9BE0.toInt(), transparent = true),
    )
    fun byId(id: String) = all.firstOrNull { it.id == id } ?: all.first()
}

/**
 * On-screen controls. With a solid skin, it also draws a handheld body around
 * the game screen; with the "Floating" skin, translucent buttons sit over a
 * full-size game. Fingers can slide between buttons and the D-pad supports
 * diagonals.
 */
class ControllerOverlay(context: Context) : View(context) {

    var onButtonsChanged: ((Int) -> Unit)? = null
    var onMenu: (() -> Unit)? = null
    var onFastForwardToggle: (() -> Unit)? = null
    var onFastForwardHold: ((Boolean) -> Unit)? = null
    var onQuickSave: (() -> Unit)? = null
    var onQuickLoad: (() -> Unit)? = null

    /** An imported Delta skin; when set (and it has a usable layout) it replaces the built-in skin. */
    var deltaSkin: DeltaSkinController? = null
        set(v) {
            if (field === v) return
            field?.release()
            field = v
            recompute(width, height)
        }
    private val deltaActive get() = deltaSkin?.hasLayout == true
    private val deltaPressed = HashSet<Int>()
    private val deltaPointerArea = HashMap<Int, Int>()
    private var deltaFastForward = false

    var haptics = true
    var fastForwardActive = false
        set(v) { field = v; invalidate() }
    /** Only used by the Floating skin. */
    var opacity = 55
        set(v) { field = v.coerceIn(10, 100); invalidate() }
    var skin: Skin = Skins.all.first()
        set(v) { field = v; recompute(width, height) }
    /** Hidden while a controller is in use; the skin body stays visible. */
    var controlsHidden = false
        set(v) { field = v; if (v) releaseAll(); invalidate() }

    /** Area (in this view's pixels) where the game image should be drawn. */
    val gameRect = Rect()
    /** Notified after layout so the renderer can match [gameRect]. */
    var onLayoutChanged: ((Rect) -> Unit)? = null

    private var mask = 0

    // Geometry (computed in recompute)
    private var dpadX = 0f; private var dpadY = 0f; private var dpadR = 0f
    private var aX = 0f; private var aY = 0f; private var bX = 0f; private var bY = 0f; private var faceR = 0f
    private val lRect = RectF(); private val rRect = RectF()
    private val startRect = RectF(); private val selectRect = RectF()
    private val menuRect = RectF(); private val ffRect = RectF()
    private val screenRect = RectF()    // the game picture
    private val bezelRect = RectF()     // the frame around it
    private var portrait = true

    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val bodyPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val path = Path()

    init {
        runCatching { text.typeface = context.resources.getFont(R.font.nunito_black) }
    }

    // Pointer IDs currently on the menu/FF buttons (they act on press, not hold).
    private val actionPointers = HashSet<Int>()

    /** The floating controls have no case around the picture, so a 3D view may fill the window. */
    val floating: Boolean get() = !deltaActive && skin.transparent

    var safeInsets = Rect()
        set(v) { field = v; recompute(width, height) }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        recompute(w, h)
    }

    // ----------------------------------------------------------------- layout

    /** When on, the screen window is snapped to an exact multiple of 240x160 so pixels stay even. */
    var integerScale = false
        set(v) { if (field != v) { field = v; recompute(width, height) } }

    /** Shape of the game picture: 240x160 for GBA, 160x144 for Game Boy / Color. */
    private var screenAspect = 1.5f
    private var screenPixelsW = 240f

    fun setScreenSize(pixelsW: Int, pixelsH: Int) {
        val aspect = pixelsW.toFloat() / pixelsH
        if (aspect == screenAspect && pixelsW.toFloat() == screenPixelsW) return
        screenAspect = aspect
        screenPixelsW = pixelsW.toFloat()
        recompute(width, height)
    }

    private enum class Mode { Portrait, Stacked, Wide }

    private fun recompute(w: Int, h: Int) {
        if (w == 0 || h == 0) return
        deltaSkin?.let { d ->
            d.layout(w, h, screenAspect)
            if (d.hasLayout) {
                screenRect.set(d.screenRect)
                gameRect.set(screenRect.left.toInt(), screenRect.top.toInt(), screenRect.right.toInt(), screenRect.bottom.toInt())
                onLayoutChanged?.invoke(gameRect)
                invalidate()
                return
            }
        }
        val left = safeInsets.left.toFloat()
        val top = safeInsets.top.toFloat()
        val right = w - safeInsets.right.toFloat()
        val bottom = h - safeInsets.bottom.toFloat()
        val availW = right - left
        val availH = bottom - top
        val solid = !skin.transparent

        // Buttons are sized for thumbs, not for the screen: on big screens (foldables,
        // tablets) they stop growing at a comfortable physical size.
        val dp = resources.displayMetrics.density
        val u = min(min(availW, availH), 430f * dp)
        dpadR = u * 0.165f
        faceR = u * 0.078f
        val shoulderH = u * 0.085f
        val pillW = u * 0.17f; val pillH = u * 0.065f
        val smallW = u * 0.13f; val smallH = u * 0.075f
        val margin = u * 0.05f

        // Near-square screens (an unfolded foldable, tablets) stack the controls under
        // the game like portrait does, instead of squeezing the game between them.
        val mode = when {
            h >= w -> Mode.Portrait
            availW / availH < 1.6f -> Mode.Stacked
            else -> Mode.Wide
        }
        portrait = mode != Mode.Wide

        val bezelPad = if (solid) u * 0.035f else 0f
        val labelBand = if (solid) bezelPad * 1.6f else 0f   // room under the screen for the printed name

        if (mode == Mode.Wide) {
            // Landscape phone: screen in the middle, controls on the sides.
            val sideW = max(availW * 0.2f, dpadR * 2.6f + margin * 2)
            val maxW = availW - 2 * sideW - 2 * bezelPad
            // Keep room under the bezel for the menu and fast-forward buttons.
            val maxH = availH - 2 * bezelPad - labelBand - (if (solid) smallH + margin * 1.6f else 0f)
            placeScreen(w / 2f, if (solid) top + availH * 0.04f + bezelPad else top + availH / 2f, maxW, maxH, centeredY = !solid)
            setBezel(bezelPad, labelBand)
            val shoulderW = sideW - margin * 2
            lRect.set(left + margin, top + margin * 0.6f, left + margin + shoulderW, top + margin * 0.6f + shoulderH)
            rRect.set(right - margin - shoulderW, lRect.top, right - margin, lRect.bottom)
            if (solid) {
                val y = bezelRect.bottom + ((bottom - bezelRect.bottom) - smallH) / 2f
                placeSmallButtons(w / 2f, y, smallW, smallH, margin)
            } else {
                placeSmallButtons(w / 2f, top + margin / 2, smallW, smallH, margin)
            }
            val centerY = top + availH * 0.56f
            dpadX = left + sideW / 2f; dpadY = centerY
            placeFaceButtons(right - sideW / 2f + faceR * 1.4f, centerY)
            val pillY = bottom - margin - pillH
            val cx = if (solid) left + sideW / 2f else w / 2f
            placeStartSelect(cx, pillY, pillW, pillH, margin * 0.6f)
        } else {
            // Portrait phone, or a near-square screen: game on top, controls below.
            // The controls need about this much height underneath the game.
            // On near-square screens L/R move up beside the screen, so only the D-pad,
            // A/B and Start/Select need room underneath.
            val shoulderW = u * 0.26f
            val maxW = availW - 2 * (bezelPad + if (solid) availW * 0.04f else 0f)
            var controlsH = dpadR * 2.3f + pillH + margin * 3
            var maxH = (if (mode == Mode.Portrait) availH * 0.5f else availH - controlsH) - 2 * bezelPad - labelBand
            if (mode == Mode.Stacked) {
                // If the game would be too wide to leave room for L/R beside it,
                // reserve space for them underneath instead.
                val expectedW = min(maxW, maxH * screenAspect) + 2 * bezelPad
                if ((availW - expectedW) / 2f - margin * 2 < shoulderW * 0.75f) {
                    controlsH += shoulderH + margin
                    maxH -= shoulderH + margin
                }
            }
            placeScreen(w / 2f, top + bezelPad + (if (solid) margin * 0.6f else 0f), maxW, maxH, centeredY = false)
            setBezel(bezelPad, labelBand)
            val areaTop = if (solid) bezelRect.bottom else screenRect.bottom
            val sideRoom = (availW - bezelRect.width()) / 2f - margin * 2
            if (mode == Mode.Stacked && sideRoom >= shoulderW * 0.75f) {
                // Plenty of space beside the screen: shoulders go up there, like on a real handheld.
                val sw = min(shoulderW, sideRoom)
                lRect.set(left + margin, top + margin, left + margin + sw, top + margin + shoulderH)
                rRect.set(right - margin - sw, lRect.top, right - margin, lRect.bottom)
            } else {
                lRect.set(left + margin, areaTop + margin, left + margin + shoulderW, areaTop + margin + shoulderH)
                rRect.set(right - margin - shoulderW, lRect.top, right - margin, lRect.bottom)
            }
            val pillY = bottom - margin - pillH
            placeStartSelect(w / 2f, pillY, pillW, pillH, margin * 0.6f)
            // D-pad and A/B sit in the middle of the space between the game and Start/Select.
            val bandTop = if (lRect.top >= areaTop) lRect.bottom else areaTop
            val centerY = (bandTop + pillY) / 2f
            val edge = if (mode == Mode.Stacked) availW * 0.06f else 0f   // thumbs rest a bit in from the edges
            dpadX = left + margin + edge + dpadR * 1.15f; dpadY = centerY
            placeFaceButtons(right - margin - edge - faceR * 1.6f, centerY)
            if (lRect.top >= areaTop) {
                // L/R sit in a row under the game: home and fast-forward go in the
                // middle of that row, well away from the D-pad and A/B.
                placeSmallButtons(w / 2f, lRect.centerY() - smallH / 2f, smallW, smallH, margin)
            } else {
                // L/R are up beside the screen: home and fast-forward flank Select/Start.
                val y = pillY + (pillH - smallH) / 2f
                val gap = margin * 0.6f
                menuRect.set(selectRect.left - margin - smallW, y, selectRect.left - margin, y + smallH)
                ffRect.set(startRect.right + margin, y, startRect.right + margin + smallW, y + smallH)
                if (menuRect.left < left + gap || ffRect.right > right - gap) {
                    placeSmallButtons(w / 2f, (centerY + pillY) / 2f - smallH / 2f, smallW, smallH, margin)
                }
            }
        }

        gameRect.set(screenRect.left.toInt(), screenRect.top.toInt(), screenRect.right.toInt(), screenRect.bottom.toInt())
        stroke.strokeWidth = u * 0.006f
        bodyPaint.shader = if (solid) {
            LinearGradient(0f, 0f, 0f, h.toFloat(), lighten(skin.body, 0.10f), darken(skin.body, 0.10f), Shader.TileMode.CLAMP)
        } else null
        onLayoutChanged?.invoke(gameRect)
        invalidate()
    }

    /** Fits the game screen (3:2 or 10:9) into maxW x maxH, centered on cx (and on y if centeredY, else from y down). */
    private fun placeScreen(cx: Float, y: Float, maxW: Float, maxH: Float, centeredY: Boolean) {
        var sw = max(1f, min(maxW, maxH * screenAspect))
        if (integerScale) {
            val k = (sw / screenPixelsW).toInt()
            if (k >= 1) sw = screenPixelsW * k
        }
        val sh = sw / screenAspect
        val sx = cx - sw / 2f
        val sy = if (centeredY) y - sh / 2f else y
        screenRect.set(sx, sy, sx + sw, sy + sh)
    }

    private fun setBezel(pad: Float, labelBand: Float) {
        bezelRect.set(screenRect.left - pad, screenRect.top - pad, screenRect.right + pad, screenRect.bottom + pad + labelBand)
    }

    private fun placeFaceButtons(x: Float, cy: Float) {
        aX = x; aY = cy - faceR * 0.85f
        bX = aX - faceR * 2.8f; bY = cy + faceR * 0.85f
    }

    private fun placeStartSelect(cx: Float, y: Float, pillW: Float, pillH: Float, gap: Float) {
        selectRect.set(cx - pillW - gap, y, cx - gap, y + pillH)
        startRect.set(cx + gap, y, cx + pillW + gap, y + pillH)
    }

    private fun placeSmallButtons(cx: Float, y: Float, smallW: Float, smallH: Float, margin: Float) {
        menuRect.set(cx - smallW - margin / 2, y, cx - margin / 2, y + smallH)
        ffRect.set(cx + margin / 2, y, cx + smallW + margin / 2, y + smallH)
    }

    fun releaseAll() {
        actionPointers.clear()
        deltaPointerArea.clear()
        deltaPressed.clear()
        if (deltaFastForward) { deltaFastForward = false; onFastForwardHold?.invoke(false) }
        setMask(0)
    }

    /** Touch handling for Delta skins: every finger hits at most one area. */
    private fun deltaTouch(event: MotionEvent): Boolean {
        val d = deltaSkin ?: return false
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            releaseAll()
            invalidate()
            return true
        }
        val lifted = if (action == MotionEvent.ACTION_POINTER_UP) event.actionIndex else -1
        val downIndex = if (action == MotionEvent.ACTION_DOWN || action == MotionEvent.ACTION_POINTER_DOWN) event.actionIndex else -1
        var newMask = 0
        var ffHeld = false
        deltaPressed.clear()
        for (i in 0 until event.pointerCount) {
            val id = event.getPointerId(i)
            if (i == lifted) { deltaPointerArea.remove(id); continue }
            val hit = d.hit(event.getX(i), event.getY(i)) ?: continue
            deltaPressed.add(hit.index)
            when (hit.input) {
                is SkinInput.Buttons, SkinInput.Dpad -> newMask = newMask or hit.mask
                SkinInput.FastForwardHold -> ffHeld = true
                else -> {
                    // One-shot actions fire when a finger lands on them, not while sliding.
                    if (i == downIndex) {
                        feedback()
                        when (hit.input) {
                            SkinInput.Menu -> onMenu?.invoke()
                            SkinInput.FastForwardToggle -> onFastForwardToggle?.invoke()
                            SkinInput.QuickSave -> onQuickSave?.invoke()
                            SkinInput.QuickLoad -> onQuickLoad?.invoke()
                            else -> {}
                        }
                    }
                }
            }
            deltaPointerArea[id] = hit.index
        }
        if (ffHeld != deltaFastForward) {
            deltaFastForward = ffHeld
            onFastForwardHold?.invoke(ffHeld)
        }
        setMask(newMask)
        invalidate()
        return true
    }

    // ------------------------------------------------------------------ input

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (deltaActive && !controlsHidden) return deltaTouch(event)
        if (controlsHidden) {
            if (event.actionMasked == MotionEvent.ACTION_DOWN) controlsHidden = false
            return true
        }
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val i = event.actionIndex
                val x = event.getX(i); val y = event.getY(i)
                val slop = faceR * 0.3f
                when {
                    expanded(menuRect, slop).contains(x, y) -> {
                        actionPointers.add(event.getPointerId(i)); feedback(); onMenu?.invoke()
                    }
                    expanded(ffRect, slop).contains(x, y) -> {
                        actionPointers.add(event.getPointerId(i)); feedback(); onFastForwardToggle?.invoke()
                    }
                }
            }
            MotionEvent.ACTION_POINTER_UP -> actionPointers.remove(event.getPointerId(event.actionIndex))
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                actionPointers.clear()
                setMask(0)
                return true
            }
        }

        var newMask = 0
        val liftedIndex = if (event.actionMasked == MotionEvent.ACTION_POINTER_UP) event.actionIndex else -1
        for (i in 0 until event.pointerCount) {
            if (i == liftedIndex || event.getPointerId(i) in actionPointers) continue
            newMask = newMask or hitTest(event.getX(i), event.getY(i))
        }
        setMask(newMask)
        return true
    }

    private fun setMask(newMask: Int) {
        if (newMask == mask) return
        val pressed = newMask and mask.inv()
        mask = newMask
        if (pressed != 0) feedback()
        onButtonsChanged?.invoke(mask)
        invalidate()
    }

    private fun feedback() {
        if (haptics) performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    private fun hitTest(x: Float, y: Float): Int {
        // D-pad: 8 directions from the angle, with a small dead zone in the middle.
        val dx = x - dpadX; val dy = y - dpadY
        val dist = hypot(dx, dy)
        if (dist <= dpadR * 1.3f) {
            if (dist < dpadR * 0.2f) return 0
            val angle = Math.toDegrees(atan2(-dy, dx).toDouble()).let { if (it < 0) it + 360 else it }
            val sector = ((angle + 22.5) / 45.0).toInt() % 8
            return when (sector) {
                0 -> NativeBridge.BTN_RIGHT
                1 -> NativeBridge.BTN_RIGHT or NativeBridge.BTN_UP
                2 -> NativeBridge.BTN_UP
                3 -> NativeBridge.BTN_UP or NativeBridge.BTN_LEFT
                4 -> NativeBridge.BTN_LEFT
                5 -> NativeBridge.BTN_LEFT or NativeBridge.BTN_DOWN
                6 -> NativeBridge.BTN_DOWN
                else -> NativeBridge.BTN_DOWN or NativeBridge.BTN_RIGHT
            }
        }
        // Face buttons: each one only reacts close to itself, so sliding or rolling a
        // finger on A no longer catches B. A small spot exactly between them presses
        // both, for games that need A+B.
        val da = hypot(x - aX, y - aY)
        val db = hypot(x - bX, y - bY)
        val reach = faceR * 1.15f
        if (da <= reach || db <= reach) return if (da <= db) NativeBridge.BTN_A else NativeBridge.BTN_B
        val midX = (aX + bX) / 2f; val midY = (aY + bY) / 2f
        if (hypot(x - midX, y - midY) <= faceR * 0.4f) return NativeBridge.BTN_A or NativeBridge.BTN_B

        val slop = faceR * 0.35f
        return when {
            expanded(lRect, slop).contains(x, y) -> NativeBridge.BTN_L
            expanded(rRect, slop).contains(x, y) -> NativeBridge.BTN_R
            expanded(startRect, slop).contains(x, y) -> NativeBridge.BTN_START
            expanded(selectRect, slop).contains(x, y) -> NativeBridge.BTN_SELECT
            else -> 0
        }
    }

    private val tmpRect = RectF()
    private fun expanded(r: RectF, by: Float): RectF {
        tmpRect.set(r.left - by, r.top - by, r.right + by, r.bottom + by)
        return tmpRect
    }

    // ---------------------------------------------------------------- drawing

    override fun onDraw(canvas: Canvas) {
        val d = deltaSkin
        if (d != null && d.hasLayout) {
            d.draw(canvas, if (controlsHidden) emptySet() else deltaPressed, opacity / 100f)
            return
        }
        if (!skin.transparent) drawBody(canvas)
        if (controlsHidden) return
        if (skin.transparent) drawFloatingControls(canvas) else drawSolidControls(canvas)
    }

    /** The handheld shell with a window cut out for the game. */
    private fun drawBody(c: Canvas) {
        val w = width.toFloat(); val h = height.toFloat()
        c.save()
        c.clipOutRect(screenRect)
        c.drawRect(0f, 0f, w, h, bodyPaint)
        // Soft top highlight, like light on plastic.
        fill.clearShadowLayer()
        fill.shader = LinearGradient(0f, 0f, 0f, h * 0.25f, Color.argb(60, 255, 255, 255), Color.TRANSPARENT, Shader.TileMode.CLAMP)
        c.drawRect(0f, 0f, w, h * 0.25f, fill)
        fill.shader = null
        // Bezel around the screen.
        val r = min(bezelRect.width(), bezelRect.height()) * 0.06f
        fill.color = skin.bezel
        c.drawRoundRect(bezelRect, r, r, fill)
        c.restore()

        // Printed name and power light under the screen.
        val band = bezelRect.bottom - screenRect.bottom
        val labelY = screenRect.bottom + band * 0.55f
        text.color = withAlpha(skin.label, 200)
        text.textSize = min(band * 0.38f, screenRect.width() * 0.05f)
        text.letterSpacing = 0.12f
        val label = "FROSTY GBA"
        val labelW = text.measureText(label)
        c.drawText(label, screenRect.centerX(), labelY - (text.descent() + text.ascent()) / 2, text)
        text.letterSpacing = 0f
        // Power light: at the left end of the band, well clear of the name.
        val ledR = band * 0.1f
        val ledX = max(screenRect.left + ledR * 2f, screenRect.centerX() - labelW / 2f - ledR * 5f)
        fill.color = 0xFF62E3A0.toInt()
        c.drawCircle(min(ledX, screenRect.centerX() - labelW / 2f - ledR * 3f), labelY, ledR, fill)

        // Speaker holes.
        if (portrait) {
            val baseX = width - width * 0.12f
            val baseY = height - height * 0.08f
            val dot = width * 0.008f
            fill.color = darken(skin.body, 0.25f)
            for (row in 0 until 3) for (col in 0 until 5) {
                c.drawCircle(baseX - col * dot * 3.2f + row * dot * 1.6f, baseY - row * dot * 2.8f, dot, fill)
            }
        }
    }

    private fun drawSolidControls(c: Canvas) {
        fun on(bit: Int) = mask and bit != 0
        val btn = skin.button
        val shadow = darken(skin.body, 0.35f)

        // D-pad: a raised cross; the pressed arm darkens and gets an accent edge.
        val arm = dpadR * 0.34f
        val corner = arm * 0.35f
        fill.clearShadowLayer()
        fill.color = shadow
        c.drawRoundRect(dpadX - dpadR, dpadY - arm + dpadR * 0.05f, dpadX + dpadR, dpadY + arm + dpadR * 0.05f, corner, corner, fill)
        c.drawRoundRect(dpadX - arm, dpadY - dpadR + dpadR * 0.05f, dpadX + arm, dpadY + dpadR + dpadR * 0.05f, corner, corner, fill)
        fill.color = btn
        c.drawRoundRect(dpadX - dpadR, dpadY - arm, dpadX + dpadR, dpadY + arm, corner, corner, fill)
        c.drawRoundRect(dpadX - arm, dpadY - dpadR, dpadX + arm, dpadY + dpadR, corner, corner, fill)
        val arms = listOf(
            NativeBridge.BTN_UP to RectF(dpadX - arm, dpadY - dpadR, dpadX + arm, dpadY - arm * 0.2f),
            NativeBridge.BTN_DOWN to RectF(dpadX - arm, dpadY + arm * 0.2f, dpadX + arm, dpadY + dpadR),
            NativeBridge.BTN_LEFT to RectF(dpadX - dpadR, dpadY - arm, dpadX - arm * 0.2f, dpadY + arm),
            NativeBridge.BTN_RIGHT to RectF(dpadX + arm * 0.2f, dpadY - arm, dpadX + dpadR, dpadY + arm),
        )
        for ((bit, rect) in arms) if (on(bit)) {
            fill.color = withAlpha(skin.accent, 170)
            c.drawRoundRect(rect, corner, corner, fill)
        }
        fill.color = lighten(btn, 0.12f)
        c.drawCircle(dpadX, dpadY, arm * 0.45f, fill)

        // A and B
        solidCircle(c, aX, aY, "A", on(NativeBridge.BTN_A), shadow)
        solidCircle(c, bX, bY, "B", on(NativeBridge.BTN_B), shadow)

        // Shoulders, Start/Select, menu and fast-forward.
        solidPill(c, lRect, "L", on(NativeBridge.BTN_L), shadow)
        solidPill(c, rRect, "R", on(NativeBridge.BTN_R), shadow)
        solidPill(c, selectRect, "SELECT", on(NativeBridge.BTN_SELECT), shadow, 0.5f)
        solidPill(c, startRect, "START", on(NativeBridge.BTN_START), shadow, 0.5f)
        solidPill(c, menuRect, "", false, shadow)
        drawHome(c, menuRect, skin.label)
        solidPill(c, ffRect, "", fastForwardActive, shadow)
        drawFastForward(c, ffRect, skin.label)
    }

    private fun solidCircle(c: Canvas, x: Float, y: Float, label: String, pressed: Boolean, shadow: Int) {
        val lift = faceR * 0.09f
        fill.clearShadowLayer()
        fill.color = shadow
        c.drawCircle(x, y + lift, faceR, fill)
        fill.color = if (pressed) skin.accent else skin.button
        c.drawCircle(x, if (pressed) y + lift * 0.7f else y, faceR, fill)
        text.color = skin.label
        text.textSize = faceR * 0.9f
        val ty = (if (pressed) y + lift * 0.7f else y) - (text.descent() + text.ascent()) / 2
        c.drawText(label, x, ty, text)
    }

    private fun solidPill(c: Canvas, r: RectF, label: String, pressed: Boolean, shadow: Int, textScale: Float = 0.62f) {
        val radius = r.height() / 2
        val lift = r.height() * 0.1f
        fill.clearShadowLayer()
        fill.color = shadow
        c.drawRoundRect(r.left, r.top + lift, r.right, r.bottom + lift, radius, radius, fill)
        fill.color = if (pressed) skin.accent else skin.button
        val dy = if (pressed) lift * 0.7f else 0f
        c.drawRoundRect(r.left, r.top + dy, r.right, r.bottom + dy, radius, radius, fill)
        if (label.isNotEmpty()) {
            text.color = skin.label
            text.textSize = r.height() * textScale
            c.drawText(label, r.centerX(), r.centerY() + dy - (text.descent() + text.ascent()) / 2, text)
        }
    }

    // ------------------------------------------------- floating (translucent)

    private fun floatPaint(pressed: Boolean) {
        val a = opacity / 100f
        if (pressed) {
            fill.color = skin.accent
            fill.alpha = (235 * a).toInt().coerceAtLeast(90)
        } else {
            fill.setARGB((120 * a).toInt(), 20, 22, 30)
        }
        stroke.setARGB((150 * a).toInt(), 255, 255, 255)
        text.setARGB((255 * a).toInt().coerceAtLeast(70), 255, 255, 255)
        fill.setShadowLayer(if (pressed) 0f else faceR * 0.12f, 0f, faceR * 0.05f, Color.argb((90 * a).toInt(), 0, 0, 0))
    }

    private fun drawFloatingControls(canvas: Canvas) {
        fun on(bit: Int) = mask and bit != 0
        val arm = dpadR * 0.34f
        val corner = arm * 0.55f
        floatPaint(false)
        canvas.drawRoundRect(dpadX - dpadR, dpadY - arm, dpadX + dpadR, dpadY + arm, corner, corner, fill)
        canvas.drawRoundRect(dpadX - arm, dpadY - dpadR, dpadX + arm, dpadY + dpadR, corner, corner, fill)
        val arms = listOf(
            NativeBridge.BTN_UP to RectF(dpadX - arm, dpadY - dpadR, dpadX + arm, dpadY - arm * 0.2f),
            NativeBridge.BTN_DOWN to RectF(dpadX - arm, dpadY + arm * 0.2f, dpadX + arm, dpadY + dpadR),
            NativeBridge.BTN_LEFT to RectF(dpadX - dpadR, dpadY - arm, dpadX - arm * 0.2f, dpadY + arm),
            NativeBridge.BTN_RIGHT to RectF(dpadX + arm * 0.2f, dpadY - arm, dpadX + dpadR, dpadY + arm),
        )
        for ((bit, r) in arms) if (on(bit)) {
            floatPaint(true)
            canvas.drawRoundRect(r, corner, corner, fill)
        }
        floatPaint(false)
        canvas.drawCircle(dpadX, dpadY, arm * 0.35f, stroke)

        floatCircle(canvas, aX, aY, "A", on(NativeBridge.BTN_A))
        floatCircle(canvas, bX, bY, "B", on(NativeBridge.BTN_B))
        floatPill(canvas, lRect, "L", on(NativeBridge.BTN_L))
        floatPill(canvas, rRect, "R", on(NativeBridge.BTN_R))
        floatPill(canvas, selectRect, "SELECT", on(NativeBridge.BTN_SELECT), 0.42f)
        floatPill(canvas, startRect, "START", on(NativeBridge.BTN_START), 0.42f)
        floatPill(canvas, menuRect, "", false)
        drawHome(canvas, menuRect, text.color)
        floatPill(canvas, ffRect, "", fastForwardActive)
        drawFastForward(canvas, ffRect, text.color)
    }

    private fun floatCircle(c: Canvas, x: Float, y: Float, label: String, pressed: Boolean) {
        floatPaint(pressed)
        c.drawCircle(x, y, faceR, fill)
        if (!pressed) c.drawCircle(x, y, faceR, stroke)
        text.textSize = faceR * 0.85f
        c.drawText(label, x, y - (text.descent() + text.ascent()) / 2, text)
    }

    private fun floatPill(c: Canvas, r: RectF, label: String, pressed: Boolean, textScale: Float = 0.62f) {
        floatPaint(pressed)
        val radius = r.height() / 2
        c.drawRoundRect(r, radius, radius, fill)
        if (!pressed) c.drawRoundRect(r, radius, radius, stroke)
        if (label.isNotEmpty()) {
            text.textSize = r.height() * textScale
            c.drawText(label, r.centerX(), r.centerY() - (text.descent() + text.ascent()) / 2, text)
        }
    }

    // ------------------------------------------------------------------ icons

    private fun drawHome(c: Canvas, r: RectF, color: Int) {
        val s = r.height() * 0.26f
        val cx = r.centerX()
        val cy = r.centerY() + s * 0.1f
        path.reset()
        path.moveTo(cx, cy - s)
        path.lineTo(cx + s, cy)
        path.lineTo(cx + s * 0.7f, cy)
        path.lineTo(cx + s * 0.7f, cy + s * 0.85f)
        path.lineTo(cx - s * 0.7f, cy + s * 0.85f)
        path.lineTo(cx - s * 0.7f, cy)
        path.lineTo(cx - s, cy)
        path.close()
        fill.clearShadowLayer()
        fill.color = color
        c.drawPath(path, fill)
    }

    private fun drawFastForward(c: Canvas, r: RectF, color: Int) {
        val s = r.height() * 0.22f
        fill.clearShadowLayer()
        fill.color = color
        for (dx in floatArrayOf(-s * 0.9f, s * 0.5f)) {
            path.reset()
            val x = r.centerX() + dx
            path.moveTo(x - s * 0.6f, r.centerY() - s)
            path.lineTo(x + s * 0.8f, r.centerY())
            path.lineTo(x - s * 0.6f, r.centerY() + s)
            path.close()
            c.drawPath(path, fill)
        }
    }

    // ----------------------------------------------------------------- colors

    private fun withAlpha(color: Int, alpha: Int) = (color and 0x00FFFFFF) or (alpha shl 24)

    private fun mix(color: Int, target: Int, t: Float): Int {
        val r = (Color.red(color) + (Color.red(target) - Color.red(color)) * t).toInt()
        val g = (Color.green(color) + (Color.green(target) - Color.green(color)) * t).toInt()
        val b = (Color.blue(color) + (Color.blue(target) - Color.blue(color)) * t).toInt()
        return Color.argb(Color.alpha(color), r, g, b)
    }

    private fun lighten(color: Int, t: Float) = mix(color, Color.WHITE, t)
    private fun darken(color: Int, t: Float) = mix(color, Color.BLACK, t)
}
