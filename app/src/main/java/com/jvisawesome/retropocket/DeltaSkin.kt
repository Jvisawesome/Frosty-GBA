package com.jvisawesome.retropocket

import android.content.Context
import android.graphics.RectF
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.util.zip.ZipInputStream

/**
 * Support for Delta-format controller skins (.deltaskin files).
 *
 * A .deltaskin is a zip with an info.json and artwork (one PDF, or PNGs). For each
 * device ("iphone", "ipad"), display type ("standard", "edgeToEdge", "splitView")
 * and orientation ("portrait", "landscape") it describes:
 *  - mappingSize: the coordinate space everything else is measured in (points)
 *  - assets: { "resizable": "x.pdf" } or { "small"/"medium"/"large": "x.png" }
 *  - items: touch areas, each with inputs, a frame and optional extendedEdges
 *  - screens[].outputFrame (or older gameScreenFrame): where the game is drawn
 *  - translucent: artwork is drawn over the game instead of around it
 */

enum class SkinSystem { GBA, GBC }

/** Something a touch area does when pressed. */
sealed class SkinInput {
    /** A console button, as a libretro joypad bit (several = pressed together). */
    data class Buttons(val mask: Int) : SkinInput()
    /** A D-pad or thumbstick: direction from where the finger is inside the frame. */
    object Dpad : SkinInput()
    object Menu : SkinInput()
    object FastForwardHold : SkinInput()
    object FastForwardToggle : SkinInput()
    object QuickSave : SkinInput()
    object QuickLoad : SkinInput()
}

data class SkinItem(
    val input: SkinInput,
    val frame: RectF,        // mapping points
    val extended: RectF,     // left/top/right/bottom extra margin, mapping points
)

data class SkinLayout(
    val key: String,             // e.g. "iphone/edgeToEdge/portrait"
    val device: String,
    val portrait: Boolean,
    val mappingW: Float,
    val mappingH: Float,
    val asset: File,             // PDF or PNG
    val isPdf: Boolean,
    val items: List<SkinItem>,
    val screen: RectF?,          // null = not given; the app places the game itself
    val translucent: Boolean,
) {
    val aspect get() = mappingW / mappingH
}

data class DeltaSkinPack(
    val id: String,              // folder name under files/skins
    val name: String,
    val system: SkinSystem,
    val debug: Boolean,
    val layouts: List<SkinLayout>,
    val dir: File,
)

object DeltaSkins {

    const val ID_PREFIX = "delta:"

    private const val GBA_TYPE = "com.rileytestut.delta.game.gba"
    private const val GBC_TYPE = "com.rileytestut.delta.game.gbc"

    private val cache = HashMap<String, DeltaSkinPack?>()

    fun root(context: Context) = File(context.filesDir, "skins").apply { mkdirs() }

    /** All imported skins, for the picker. Broken ones are skipped. */
    fun list(context: Context): List<DeltaSkinPack> =
        root(context).listFiles { f -> f.isDirectory }?.sortedBy { it.name.lowercase() }
            ?.mapNotNull { load(it) } ?: emptyList()

    fun byId(context: Context, settingId: String): DeltaSkinPack? {
        if (!settingId.startsWith(ID_PREFIX)) return null
        val dir = File(root(context), settingId.removePrefix(ID_PREFIX))
        return load(dir)
    }

    fun delete(context: Context, pack: DeltaSkinPack) {
        synchronized(cache) { cache.remove(pack.dir.absolutePath) }
        pack.dir.deleteRecursively()
    }

    // ---------------------------------------------------------------- import

    /**
     * Unzips a .deltaskin into the app's skins folder and checks it. Returns the
     * skin, or throws with a message the user can read. Blocking: background thread.
     */
    @Throws(IOException::class)
    fun import(context: Context, uri: Uri): DeltaSkinPack {
        val tmp = File(context.cacheDir, "skin_import_${System.nanoTime()}").apply { mkdirs() }
        try {
            val input = context.contentResolver.openInputStream(uri) ?: throw IOException("Couldn't open that file")
            input.use { unzip(it, tmp) }

            // info.json is normally at the top, but some skins are zipped inside a folder.
            val info = tmp.walkTopDown().maxDepth(3).firstOrNull { it.isFile && it.name == "info.json" }
                ?: throw IOException("This isn't a Delta skin (no info.json inside)")
            val base = info.parentFile!!
            val json = JSONObject(info.readText())
            val type = json.optString("gameTypeIdentifier")
            if (type != GBA_TYPE && type != GBC_TYPE) {
                throw IOException("This skin is for a different system. Frosty GBA supports GBA and Game Boy Color skins.")
            }
            val identifier = json.optString("identifier").ifBlank { json.optString("name", "skin") }
            val folder = identifier.replace(Regex("[^A-Za-z0-9._-]"), "_").take(80)
            val dest = File(root(context), folder)
            dest.deleteRecursively()
            if (!base.renameTo(dest)) {
                base.copyRecursively(dest, overwrite = true)
            }
            synchronized(cache) { cache.remove(dest.absolutePath) }
            val pack = load(dest)
            if (pack == null || pack.layouts.isEmpty()) {
                dest.deleteRecursively()
                throw IOException("This skin has no layouts Frosty GBA can use.")
            }
            return pack
        } catch (e: org.json.JSONException) {
            throw IOException("The skin's info.json couldn't be read")
        } finally {
            tmp.deleteRecursively()
        }
    }

    private fun unzip(input: java.io.InputStream, dest: File) {
        val root = dest.canonicalFile
        var total = 0L
        ZipInputStream(input.buffered()).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                if (entry.name.startsWith("__MACOSX") || entry.name.substringAfterLast('/').startsWith("._")) continue
                val out = File(root, entry.name).canonicalFile
                // Never write outside the target folder ("zip slip").
                if (!out.path.startsWith(root.path + File.separator)) continue
                if (entry.isDirectory) {
                    out.mkdirs()
                    continue
                }
                out.parentFile?.mkdirs()
                out.outputStream().use { o ->
                    val buf = ByteArray(1 shl 16)
                    while (true) {
                        val n = zip.read(buf)
                        if (n <= 0) break
                        total += n
                        if (total > 200L * 1024 * 1024) throw IOException("This skin is too large")
                        o.write(buf, 0, n)
                    }
                }
            }
        }
    }

    // ----------------------------------------------------------------- parse

    private fun load(dir: File): DeltaSkinPack? {
        val key = dir.absolutePath
        synchronized(cache) { if (cache.containsKey(key)) return cache[key] }
        val pack = runCatching { parse(dir) }.getOrNull()
        synchronized(cache) { cache[key] = pack }
        return pack
    }

    private fun parse(dir: File): DeltaSkinPack? {
        val info = File(dir, "info.json")
        if (!info.isFile) return null
        val json = JSONObject(info.readText())
        val system = when (json.optString("gameTypeIdentifier")) {
            GBA_TYPE -> SkinSystem.GBA
            GBC_TYPE -> SkinSystem.GBC
            else -> return null
        }
        val reps = json.optJSONObject("representations") ?: return null
        val layouts = ArrayList<SkinLayout>()
        for (device in reps.keys()) {
            val displays = reps.optJSONObject(device) ?: continue
            for (display in displays.keys()) {
                val orientations = displays.optJSONObject(display) ?: continue
                for (orientation in listOf("portrait", "landscape")) {
                    val o = orientations.optJSONObject(orientation) ?: continue
                    parseLayout(dir, "$device/$display/$orientation", device, orientation == "portrait", o)?.let { layouts.add(it) }
                }
            }
        }
        return DeltaSkinPack(
            id = dir.name,
            name = json.optString("name", dir.name),
            system = system,
            debug = json.optBoolean("debug", false),
            layouts = layouts,
            dir = dir,
        )
    }

    private fun parseLayout(dir: File, key: String, device: String, portrait: Boolean, o: JSONObject): SkinLayout? {
        val mapping = o.optJSONObject("mappingSize") ?: return null
        val mw = mapping.optDouble("width", 0.0).toFloat()
        val mh = mapping.optDouble("height", 0.0).toFloat()
        if (mw <= 0f || mh <= 0f) return null

        val assets = o.optJSONObject("assets") ?: return null
        val pdf = assets.optString("resizable").takeIf { it.isNotBlank() }
        val png = listOf("large", "medium", "small").firstNotNullOfOrNull { k ->
            assets.optString(k).takeIf { it.isNotBlank() && File(dir, it).isFile }
        }
        val assetName = if (pdf != null && File(dir, pdf).isFile) pdf else png ?: return null
        val asset = File(dir, assetName)

        val defaultEdges = edges(o.optJSONObject("extendedEdges"), RectF(0f, 0f, 0f, 0f))
        val items = ArrayList<SkinItem>()
        val arr = o.optJSONArray("items") ?: JSONArray()
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            val frame = rect(item.optJSONObject("frame")) ?: continue
            val input = parseInputs(item.opt("inputs")) ?: continue
            items.add(SkinItem(input, frame, edges(item.optJSONObject("extendedEdges"), defaultEdges)))
        }

        val screen = o.optJSONArray("screens")?.optJSONObject(0)?.let { rect(it.optJSONObject("outputFrame")) }
            ?: rect(o.optJSONObject("gameScreenFrame"))

        return SkinLayout(
            key = key, device = device, portrait = portrait,
            mappingW = mw, mappingH = mh,
            asset = asset, isPdf = asset.extension.equals("pdf", ignoreCase = true),
            items = items, screen = screen,
            translucent = o.optBoolean("translucent", false),
        )
    }

    private fun parseInputs(v: Any?): SkinInput? {
        if (v is JSONObject) {
            // { "up": "up", ... } for a D-pad, or analogStick* for a thumbstick; touch screens are ignored.
            return if (v.has("up") || v.has("down") || v.has("left") || v.has("right")) SkinInput.Dpad else null
        }
        if (v !is JSONArray || v.length() == 0) return null
        val names = (0 until v.length()).map { v.optString(it) }
        when (names.first()) {
            "menu" -> return SkinInput.Menu
            "fastForward" -> return SkinInput.FastForwardHold
            "toggleFastForward" -> return SkinInput.FastForwardToggle
            "quickSave" -> return SkinInput.QuickSave
            "quickLoad" -> return SkinInput.QuickLoad
        }
        var mask = 0
        for (n in names) {
            mask = mask or when (n) {
                "a" -> NativeBridge.BTN_A
                "b" -> NativeBridge.BTN_B
                "l" -> NativeBridge.BTN_L
                "r" -> NativeBridge.BTN_R
                "start" -> NativeBridge.BTN_START
                "select" -> NativeBridge.BTN_SELECT
                "up" -> NativeBridge.BTN_UP
                "down" -> NativeBridge.BTN_DOWN
                "left" -> NativeBridge.BTN_LEFT
                "right" -> NativeBridge.BTN_RIGHT
                else -> 0
            }
        }
        return if (mask != 0) SkinInput.Buttons(mask) else null
    }

    private fun rect(o: JSONObject?): RectF? {
        if (o == null) return null
        val x = o.optDouble("x", Double.NaN)
        val y = o.optDouble("y", Double.NaN)
        val w = o.optDouble("width", Double.NaN)
        val h = o.optDouble("height", Double.NaN)
        if (x.isNaN() || y.isNaN() || w.isNaN() || h.isNaN() || w <= 0 || h <= 0) return null
        return RectF(x.toFloat(), y.toFloat(), (x + w).toFloat(), (y + h).toFloat())
    }

    private fun edges(o: JSONObject?, fallback: RectF): RectF {
        if (o == null) return RectF(fallback)
        return RectF(
            o.optDouble("left", fallback.left.toDouble()).toFloat(),
            o.optDouble("top", fallback.top.toDouble()).toFloat(),
            o.optDouble("right", fallback.right.toDouble()).toFloat(),
            o.optDouble("bottom", fallback.bottom.toDouble()).toFloat(),
        )
    }
}
