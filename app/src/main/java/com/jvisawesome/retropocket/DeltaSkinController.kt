package com.jvisawesome.retropocket

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Lays out, draws and hit-tests one Delta skin on this screen.
 *
 * Choosing a layout: the skin layout whose shape is closest to the screen wins
 * (an iPad layout suits an unfolded foldable, an iPhone one a regular phone).
 *
 * Fitting: if that layout is close enough, it's drawn whole and scaled to fit
 * ("direct"). On a screen shaped very differently from anything in the skin
 * (e.g. an unfolded Z Fold with an iPhone-only skin) it is reflowed ("split"):
 * the controls part of the skin is scaled to the bottom of the screen and the
 * game gets the whole space above it.
 */
class DeltaSkinController(val pack: DeltaSkinPack) {

    private enum class Fit { Direct, Split }

    private var layout: SkinLayout? = null
    private var fit = Fit.Direct
    private var scale = 1f
    private var originX = 0f
    private var originY = 0f
    private var cutY = 0f          // split: mapping y where the controls part starts
    private var gapX = -1f         // split: mapping x of a clear vertical gap between left and right controls
    private var spread = 0f        // split: how far (view px) each half moves outward

    private var art: Bitmap? = null
    private var artKey = ""
    private val artSrc = Rect()
    private val artDst = RectF()
    private var backdrop = Color.BLACK
    private var bezelColor = Color.BLACK
    val screenRect = RectF()
    private val clipRect = RectF()
    private val bezelRect = RectF()

    private class Area(val input: SkinInput, val frame: RectF, val reach: RectF)
    private var areas: List<Area> = emptyList()

    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val highlight = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(70, 255, 255, 255) }
    private val debugPaint = Paint().apply { color = Color.argb(110, 255, 0, 0) }

    val translucent get() = layout?.translucent == true
    val hasLayout get() = layout != null

    // ----------------------------------------------------------------- layout

    /** Recomputes everything for a w x h view. screenAspect: 1.5 for GBA, 10/9 for Game Boy. */
    fun layout(w: Int, h: Int, screenAspect: Float) {
        if (w <= 0 || h <= 0 || pack.layouts.isEmpty()) {
            layout = null
            return
        }
        val viewAspect = w.toFloat() / h
        val portraitView = h >= w

        // Best whole-skin fit: closest shape, preferring the matching orientation.
        // Controller-only layouts (no game screen in them) are compared by the shape
        // of the device they were made for, since Delta puts the game above them.
        fun mismatch(l: SkinLayout) = abs(ln(designAspect(l) / viewAspect))
        val direct = pack.layouts.minByOrNull { mismatch(it) + if (it.portrait != portraitView) 0.35f else 0f }!!

        // A layout can be reflowed if its game screen sits above all of its controls.
        fun splittable(l: SkinLayout): Boolean {
            val s = l.screen ?: return l.items.isNotEmpty()   // controller-only: it's all controls
            val top = l.items.minOfOrNull { it.frame.top } ?: return false
            // Many skins let the screen overlap the top of the D-pad a little; allow ~8%.
            return s.bottom <= top + l.mappingH * 0.08f && l.items.isNotEmpty()
        }
        val split = pack.layouts.filter { splittable(it) && !it.translucent }
            .minByOrNull { (if (it.portrait == portraitView) 0f else 0.2f) + mismatch(it) * 0.1f }

        val tooDifferent = mismatch(direct) > 0.22f           // more than ~25% off in shape
        // Even when the shape is close, a tall screen (an unfolded Fold held upright)
        // can leave a big empty band above a whole-skin fit. Reflow then too.
        val directScale = min(w / direct.mappingW, h / direct.mappingH)
        val emptyBand = if (portraitView) h - direct.mappingH * directScale else 0f
        // Or when the skin's own screen area sits on top of its controls; reflowing
        // separates them.
        val overlapsControls = direct.screen?.let { sc ->
            val first = direct.items.minOfOrNull { it.frame.top } ?: Float.MAX_VALUE
            sc.bottom > first
        } ?: false
        val wasteful = emptyBand > h * 0.08f || (portraitView && overlapsControls)
        val chosen: SkinLayout
        // Held sideways: if the skin has a real landscape layout (with its own game
        // screen), always show that one whole, scaled to fit, exactly as designed.
        val landscape = if (!portraitView) {
            pack.layouts.filter { !it.portrait && it.screen != null }.minByOrNull { mismatch(it) }
        } else null
        if (landscape != null) {
            chosen = landscape
            fit = Fit.Direct
        } else if ((tooDifferent || wasteful) && split != null && viewAspect < 1.7f) {
            chosen = split
            fit = Fit.Split
        } else {
            chosen = direct
            // A controller-only layout always goes at the bottom with the game above it.
            fit = if (direct.screen == null) Fit.Split else Fit.Direct
        }
        layout = chosen

        val mw = chosen.mappingW
        val mh = chosen.mappingH
        gapX = -1f
        spread = 0f
        if (fit == Fit.Direct) {
            scale = min(w / mw, h / mh)
            originX = (w - mw * scale) / 2f
            // Leftover space goes on top in portrait, so the controls stay under your thumbs.
            originY = if (portraitView) h - mh * scale else (h - mh * scale) / 2f
            cutY = 0f
            val s = chosen.screen
            if (s != null) {
                screenRect.set(map(s.left, s.top), map(s.right, s.bottom))
            } else {
                // No screen given: use the space above the controls (or the whole view).
                val top = chosen.items.minOfOrNull { it.frame.top } ?: mh
                val area = RectF(0f, 0f, w.toFloat(), if (top > mh * 0.3f) originY + top * scale else h.toFloat())
                fitAspect(area, screenAspect, screenRect)
            }
            bezelRect.setEmpty()
        } else {
            val s = chosen.screen
            val firstControl = chosen.items.minOf { it.frame.top }
            // Start the controls strip just above the first button, so no piece of
            // the skin's own screen frame is carried down with it. Controller-only
            // layouts are used whole.
            cutY = if (s == null) 0f else (min(s.bottom, firstControl) - mh * 0.015f).coerceIn(0f, mh)
            val controlsH = mh - cutY
            // Controls fill the width, but never take more than ~55% of the height.
            scale = min(w / mw, h * 0.55f / controlsH)
            originX = (w - mw * scale) / 2f
            originY = h - mh * scale            // so that mapping y=cutY lands at the top of the controls
            val controlsTop = h - controlsH * scale
            // On a wide screen, move the left and right halves of the controls outward
            // (if there's a column no button crosses), so thumbs reach them naturally.
            gapX = findGap(chosen)
            val room = (w - mw * scale) / 2f
            spread = if (gapX > 0f && room > w * 0.05f) room * 0.75f else 0f
            val pad = min(w, h) * 0.05f
            val area = RectF(pad, pad, w - pad, controlsTop - pad * 0.6f)
            fitAspect(area, screenAspect, screenRect)
            val b = min(w, h) * 0.02f
            bezelRect.set(screenRect.left - b, screenRect.top - b, screenRect.right + b, screenRect.bottom + b)
        }

        prepareArt(chosen, w, h)
        // Only spread the controls apart if the art is plain where it would be cut;
        // skins with logos or lettering across the middle are kept whole instead.
        if (spread > 0f) {
            val bmp = art
            val col = bmp?.let { (gapX * scale).roundToInt().coerceIn(0, it.width - 1) }
            if (bmp == null || col == null || !plainColumn(bmp, col, artSrc.top, bmp.height)) {
                spread = 0f
            } else {
                backdrop = sampleColumn(bmp, col, artSrc.top, bmp.height)
            }
        }
        areas = chosen.items.map { item ->
            val dx = sideOffset(item.frame.centerX())
            val f = RectF(
                originX + item.frame.left * scale + dx, originY + item.frame.top * scale,
                originX + item.frame.right * scale + dx, originY + item.frame.bottom * scale,
            )
            val e = item.extended
            Area(item.input, f, RectF(f.left - e.left * scale, f.top - e.top * scale, f.right + e.right * scale, f.bottom + e.bottom * scale))
        }
    }

    private fun map(x: Float, y: Float) = android.graphics.PointF(originX + x * scale, originY + y * scale)

    /** Shape of the screen a layout was designed for (Delta's iPhone/iPad sizes for controller-only ones). */
    private fun designAspect(l: SkinLayout): Float {
        if (l.screen != null) return l.aspect
        val display = l.key.split('/').getOrNull(1) ?: ""
        val portraitAspect = when {
            l.device == "ipad" -> 0.75f
            display == "edgeToEdge" -> 0.462f
            else -> 0.5625f
        }
        return if (l.portrait) portraitAspect else 1f / portraitAspect
    }

    /** Split fit: controls left of the gap move left, the others move right. */
    private fun sideOffset(mappingX: Float) = when {
        spread == 0f || gapX < 0f -> 0f
        mappingX < gapX -> -spread
        else -> spread
    }

    /** A vertical line near the middle that no control crosses, or -1. */
    private fun findGap(l: SkinLayout): Float {
        val controls = l.items.filter { it.frame.top >= cutY }
        if (controls.isEmpty()) return -1f
        val mid = l.mappingW / 2f
        var best = -1f
        var x = l.mappingW * 0.35f
        while (x <= l.mappingW * 0.65f) {
            val clear = controls.none { it.frame.left - 2f < x && it.frame.right + 2f > x }
            if (clear && (best < 0f || abs(x - mid) < abs(best - mid))) best = x
            x += 1f
        }
        return best
    }

    private fun RectF.set(a: android.graphics.PointF, b: android.graphics.PointF) = set(a.x, a.y, b.x, b.y)

    private fun fitAspect(area: RectF, aspect: Float, out: RectF) {
        val w = min(area.width(), area.height() * aspect)
        val h = w / aspect
        out.set(area.centerX() - w / 2, area.centerY() - h / 2, area.centerX() + w / 2, area.centerY() + h / 2)
    }

    // ------------------------------------------------------------------- art

    private fun prepareArt(l: SkinLayout, w: Int, h: Int) {
        val bw = (l.mappingW * scale).roundToInt().coerceAtLeast(1)
        val bh = (l.mappingH * scale).roundToInt().coerceAtLeast(1)
        val key = "${l.key}:$bw:$bh"
        if (key != artKey) {
            art?.recycle()
            art = runCatching { render(l, bw, bh) }.getOrNull()
            artKey = key
        }
        val bmp = art ?: return
        if (fit == Fit.Direct) {
            artSrc.set(0, 0, bmp.width, bmp.height)
            artDst.set(originX, originY, originX + bmp.width, originY + bmp.height)
            backdrop = sampleRow(bmp, if (originY > 1f) 1 else bmp.height - 2)
        } else {
            val top = (cutY * scale).roundToInt().coerceIn(0, bmp.height - 1)
            artSrc.set(0, top, bmp.width, bmp.height)
            artDst.set(originX, h - (bmp.height - top).toFloat(), originX + bmp.width, h.toFloat())
            backdrop = sampleColumn(bmp, 1, top, bmp.height)
            bezelColor = mix(backdrop, Color.BLACK, 0.55f)
        }
    }

    private fun render(l: SkinLayout, bw: Int, bh: Int): Bitmap {
        if (l.isPdf) {
            ParcelFileDescriptor.open(l.asset, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                PdfRenderer(fd).use { pdf ->
                    pdf.openPage(0).use { page ->
                        val bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        return bmp
                    }
                }
            }
        }
        val opts = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
        val src = BitmapFactory.decodeFile(l.asset.absolutePath, opts) ?: error("bad image")
        val out = Bitmap.createScaledBitmap(src, bw, bh, true)
        if (out != src) src.recycle()
        return out
    }

    /** Average color of one row, ignoring see-through pixels; used to fill empty space. */
    private fun sampleRow(bmp: Bitmap, row: Int): Int {
        val y = row.coerceIn(0, bmp.height - 1)
        var r = 0L; var g = 0L; var b = 0L; var n = 0L
        val step = max(1, bmp.width / 64)
        var x = 0
        while (x < bmp.width) {
            val c = bmp.getPixel(x, y)
            if (Color.alpha(c) > 200) { r += Color.red(c); g += Color.green(c); b += Color.blue(c); n++ }
            x += step
        }
        return if (n == 0L) Color.BLACK else Color.rgb((r / n).toInt(), (g / n).toInt(), (b / n).toInt())
    }

    /** True if a column is (nearly) one flat color, so the art can be split there cleanly. */
    private fun plainColumn(bmp: Bitmap, x: Int, from: Int, to: Int): Boolean {
        val y0 = from.coerceIn(0, bmp.height - 1)
        val y1 = to.coerceAtMost(bmp.height)
        val step = max(1, (y1 - y0) / 96)
        val first = bmp.getPixel(x, y0)
        var odd = 0
        var n = 0
        var y = y0
        while (y < y1) {
            for (dx in intArrayOf(-2, 0, 2)) {   // a few pixels either side of the cut
                val c = bmp.getPixel((x + dx).coerceIn(0, bmp.width - 1), y)
                val d = abs(Color.red(c) - Color.red(first)) + abs(Color.green(c) - Color.green(first)) +
                    abs(Color.blue(c) - Color.blue(first)) + abs(Color.alpha(c) - Color.alpha(first))
                if (d > 60) odd++
                n++
            }
            y += step
        }
        return odd <= n / 25   // allow a little noise, gradients and shading
    }

    /** Average color down one column (the skin's outer edge), ignoring see-through pixels. */
    private fun sampleColumn(bmp: Bitmap, col: Int, from: Int, to: Int): Int {
        val x = col.coerceIn(0, bmp.width - 1)
        var r = 0L; var g = 0L; var b = 0L; var n = 0L
        val step = max(1, (to - from) / 64)
        var y = from.coerceIn(0, bmp.height - 1)
        while (y < to.coerceAtMost(bmp.height)) {
            val c = bmp.getPixel(x, y)
            if (Color.alpha(c) > 200) { r += Color.red(c); g += Color.green(c); b += Color.blue(c); n++ }
            y += step
        }
        return if (n == 0L) sampleRow(bmp, bmp.height - 2) else Color.rgb((r / n).toInt(), (g / n).toInt(), (b / n).toInt())
    }

    private fun mix(c: Int, t: Int, f: Float) = Color.rgb(
        (Color.red(c) + (Color.red(t) - Color.red(c)) * f).toInt(),
        (Color.green(c) + (Color.green(t) - Color.green(c)) * f).toInt(),
        (Color.blue(c) + (Color.blue(t) - Color.blue(c)) * f).toInt(),
    )

    fun release() {
        art?.recycle()
        art = null
        artKey = ""
    }

    // ------------------------------------------------------------------ draw

    /** pressed: areas currently held down, by index. opacity is used for translucent skins. */
    fun draw(c: Canvas, pressed: Set<Int>, opacity: Float) {
        val l = layout ?: return
        val bmp = art
        if (!l.translucent) {
            c.save()
            // Cut the game window out of the art with a small margin. Many skins paint
            // their screen area a little larger than the frame they declare (this one by
            // ~0.7 pt), which would leave a bright sliver along an edge. The margin is
            // ~0.8% of the screen width (at least 4 px), well inside the black bezel.
            val m = max(4f, screenRect.width() * 0.008f)
            clipRect.set(
                kotlin.math.floor(screenRect.left - m), kotlin.math.floor(screenRect.top - m),
                kotlin.math.ceil(screenRect.right + m), kotlin.math.ceil(screenRect.bottom + m),
            )
            c.clipOutRect(clipRect)
            c.drawColor(backdrop)
            if (fit == Fit.Split && !bezelRect.isEmpty) {
                paint.color = bezelColor
                val r = bezelRect.height() * 0.04f
                c.drawRoundRect(bezelRect, r, r, paint)
            }
            if (bmp != null) {
                paint.alpha = 255
                if (fit == Fit.Split && spread > 0f) {
                    val gx = (gapX * scale).roundToInt().coerceIn(1, bmp.width - 1)
                    c.drawBitmap(bmp, Rect(0, artSrc.top, gx, artSrc.bottom),
                        RectF(artDst.left - spread, artDst.top, artDst.left - spread + gx, artDst.bottom), paint)
                    c.drawBitmap(bmp, Rect(gx, artSrc.top, bmp.width, artSrc.bottom),
                        RectF(artDst.left + spread + gx, artDst.top, artDst.right + spread, artDst.bottom), paint)
                } else {
                    c.drawBitmap(bmp, artSrc, artDst, paint)
                }
            }
            c.restore()
        } else if (bmp != null) {
            paint.alpha = (255 * opacity).toInt().coerceIn(40, 255)
            c.drawBitmap(bmp, artSrc, artDst, paint)
            paint.alpha = 255
        }
        for (i in pressed) {
            val a = areas.getOrNull(i) ?: continue
            val r = min(a.frame.width(), a.frame.height()) / 2f
            c.drawRoundRect(a.frame, r, r, highlight)
        }
        if (pack.debug) for (a in areas) c.drawRect(a.frame, debugPaint)
    }

    // ----------------------------------------------------------------- touch

    /** What one finger is touching: the area index and the console buttons it means. */
    data class Hit(val index: Int, val input: SkinInput, val mask: Int)

    fun hit(x: Float, y: Float): Hit? {
        // A finger on an area's drawn shape always wins; extended edges only count
        // when nothing is directly under the finger, and then the nearest one wins.
        var best = -1
        var bestDist = Float.MAX_VALUE
        var direct = false
        for ((i, a) in areas.withIndex()) {
            val inside = a.frame.contains(x, y)
            if (!inside && (direct || !a.reach.contains(x, y))) continue
            val d = hypot(x - a.frame.centerX(), y - a.frame.centerY())
            if (inside && !direct) { direct = true; bestDist = Float.MAX_VALUE }
            if (d < bestDist) { best = i; bestDist = d }
        }
        if (best < 0) return null
        val a = areas[best]
        val mask = when (val input = a.input) {
            is SkinInput.Buttons -> input.mask
            SkinInput.Dpad -> dpad(a.frame, x, y)
            else -> 0
        }
        return Hit(best, a.input, mask)
    }

    private fun dpad(f: RectF, x: Float, y: Float): Int {
        val nx = (x - f.centerX()) / (f.width() / 2f)
        val ny = (y - f.centerY()) / (f.height() / 2f)
        if (hypot(nx, ny) < 0.18f) return 0
        val angle = Math.toDegrees(atan2(-ny, nx).toDouble()).let { if (it < 0) it + 360 else it }
        return when (((angle + 22.5) / 45.0).toInt() % 8) {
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
}
