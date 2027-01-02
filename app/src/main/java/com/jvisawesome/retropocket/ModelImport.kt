package com.jvisawesome.retropocket

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipFile
import kotlin.concurrent.thread

/**
 * Lets players use their own Pokémon models (GLB files, alone or in a .zip) in 3D battles.
 *
 * Files are matched by name: a Pokédex number or a name. Converted models stay beside the
 * graphics pack, so downloading that again doesn't touch them. The chosen files aren't kept.
 */
object ModelImport {

    sealed interface Status {
        data object Idle : Status
        data class Working(val done: Int, val total: Int, val name: String) : Status
        data class Finished(val title: String, val detail: String) : Status
    }

    var status by mutableStateOf<Status>(Status.Idle)
        private set
    var count by mutableIntStateOf(0)
        private set

    private const val MAX_MODEL = 96L * 1024 * 1024
    private val main = Handler(Looper.getMainLooper())
    private val running = AtomicBoolean(false)
    @Volatile private var cancelled = false

    private fun own(context: Context) = File(context.noBackupFilesDir, "emerald3d/own")

    fun refresh(context: Context) {
        if (running.get()) return
        val list = File(own(context), "manifest.json")
        count = runCatching { JSONObject(list.readText()).getJSONObject("packs").length() }.getOrDefault(0)
    }

    fun cancel() {
        cancelled = true
    }

    fun dismiss() {
        if (!running.get()) status = Status.Idle
    }

    private class Candidate(val path: String, val size: Long, val read: () -> ByteArray)

    fun start(context: Context, uris: List<Uri>) {
        if (uris.isEmpty()) return
        val app = context.applicationContext
        val pack = GraphicsPack.installedRoot(app) ?: return
        work(app, pack) { opened -> convert(uris.flatMap { candidates(app, it, opened) }) }
    }

    /** Back to the pack's own designs. */
    fun removeAll(context: Context) {
        val app = context.applicationContext
        val pack = GraphicsPack.installedRoot(app) ?: return
        work(app, pack) {
            own(app).deleteRecursively()
            own(app).mkdirs()
            Status.Finished("Your models are removed", "Battles use the pack's own designs again.")
        }
    }

    private fun work(app: Context, pack: File, body: (MutableList<Closeable>) -> Status) {
        if (!running.compareAndSet(false, true)) return
        cancelled = false
        status = Status.Working(0, 0, "")
        thread(name = "model-import") {
            val opened = mutableListOf<Closeable>()
            val home = own(app).apply { mkdirs() }
            val end = try {
                if (!NativeBridge.nativeModelsOpen(pack.absolutePath, home.absolutePath)) {
                    Status.Finished("Models can't be imported", "Install the 3D battles first.")
                } else {
                    body(opened)
                }
            } catch (e: IOException) {
                Status.Finished("The file couldn't be read", e.message ?: "Try choosing it again.")
            } catch (e: OutOfMemoryError) {
                Status.Finished("Not enough memory", "Try fewer or smaller models at once.")
            } catch (e: SecurityException) {
                Status.Finished("The file couldn't be opened", "Choose it again from your files.")
            } finally {
                opened.forEach { runCatching { it.close() } }
                File(app.cacheDir, "models.zip").delete()
            }
            val total = NativeBridge.nativeModelsClose(home.absolutePath)
            main.post {
                running.set(false)
                count = total
                status = end
            }
        }
    }

    /** The models in a chosen file: itself, or everything in an archive, folders included. */
    private fun candidates(app: Context, uri: Uri, opened: MutableList<Closeable>): List<Candidate> {
        var name = uri.lastPathSegment ?: "model"
        var size = -1L
        app.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                c.getString(0)?.let { name = it }
                if (!c.isNull(1)) size = c.getLong(1)
            }
        }
        val magic = ByteArray(4)
        app.contentResolver.openInputStream(uri)?.use { it.read(magic) } ?: throw IOException("$name can't be opened.")
        if (!(magic[0] == 'P'.code.toByte() && magic[1] == 'K'.code.toByte())) {
            val isModel = String(magic, Charsets.US_ASCII) == "glTF"
            if (!isModel) throw IOException("$name isn't a .glb model or a .zip archive.")
            return listOf(Candidate(name, size) {
                app.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw IOException("$name can't be opened.")
            })
        }
        val zip = openZip(app, uri, size, opened)
        return zip.entries().asSequence()
            .filter { !it.isDirectory && it.name.endsWith(".glb", ignoreCase = true) }
            .filter { !it.name.startsWith("__MACOSX/") && !it.name.substringAfterLast('/').startsWith("._") }
            .map { e -> Candidate(e.name, e.size) { zip.getInputStream(e).use { it.readBytes() } } }
            .toList()
    }

    private fun openZip(app: Context, uri: Uri, size: Long, opened: MutableList<Closeable>): ZipFile {
        // Files on the phone can be read in place. Others, such as from a cloud, are copied first.
        runCatching {
            val file = app.contentResolver.openFileDescriptor(uri, "r")!!
            try {
                val zip = ZipFile(File("/proc/self/fd/${file.fd}"))
                opened += zip
                opened += file
                return zip
            } catch (e: Exception) {
                file.close()
                throw e
            }
        }
        val copy = File(app.cacheDir, "models.zip")
        if (size > 0 && app.cacheDir.usableSpace < size + 300L * 1024 * 1024) throw IOException("There isn't enough free storage to open this archive.")
        app.contentResolver.openInputStream(uri)?.use { input ->
            copy.outputStream().use { out ->
                val buffer = ByteArray(256 * 1024)
                while (!cancelled) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    out.write(buffer, 0, n)
                }
            }
        } ?: throw IOException("The archive can't be opened.")
        return ZipFile(copy).also { opened += it }
    }

    private fun convert(files: List<Candidate>): Status {
        if (files.isEmpty()) return Status.Finished("No models found", "The archive has no .glb files in it.")
        // One Pokémon may come in several versions. The first one that works is used.
        val plan = LinkedHashMap<String, MutableList<Candidate>>()
        var unknown = 0
        for (f in files) {
            val keys = NativeBridge.nativeModelsMatch(f.path).split(',').filter { it.isNotEmpty() }
            if (keys.size == 1) plan.getOrPut(keys[0]) { mutableListOf() } += f else ++unknown
        }
        if (plan.isEmpty()) {
            return Status.Finished("No names recognized", "Name each file after a Pokémon or its Pokédex number, such as 25.glb or Pikachu.glb.")
        }
        var moving = 0
        var simple = 0
        var failed = 0
        var reason = ""
        var index = 0
        for ((key, options) in plan) {
            if (cancelled) break
            val at = index++
            main.post { if (running.get()) status = Status.Working(at, plan.size, options[0].path.substringAfterLast('/')) }
            var result = ""
            for (o in options) {
                if (cancelled) break
                result = if (o.size > MAX_MODEL) "The model is too large." else NativeBridge.nativeModelsConvert(o.read(), key)
                if (result == "1" || result == "2") break
            }
            when (result) {
                "2" -> ++moving
                "1" -> ++simple
                "" -> {}
                else -> { ++failed; if (reason.isEmpty()) reason = "${options[0].path.substringAfterLast('/')}: $result" }
            }
        }
        val parts = mutableListOf<String>()
        if (moving > 0) parts += "$moving move their own limbs."
        if (simple > 0) parts += "$simple have no usable skeleton, so they only sway and lean."
        if (failed > 0) parts += "$failed couldn't be used. $reason"
        if (unknown > 0) parts += "$unknown files had names of no Pokémon in Emerald."
        val made = moving + simple
        return Status.Finished(if (made == 1) "1 Pokémon imported" else "$made Pokémon imported", parts.joinToString(" "))
    }
}
