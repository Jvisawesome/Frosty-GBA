package com.jvisawesome.retropocket

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * The downloadable 3D graphics for Emerald: superdream's public pack (CC BY-NC 4.0).
 *
 * The list of parts and their SHA-256 sums ships with the app, so only exactly these
 * files are ever accepted. Finished parts are kept, so an interrupted download goes on
 * where it stopped. It lives outside the backup, like a cache the user asked for.
 */
object GraphicsPack {

    sealed interface Status {
        data object Missing : Status
        data class Downloading(val done: Long, val total: Long) : Status
        data class Unpacking(val done: Int, val total: Int) : Status
        data class Failed(val reason: String) : Status
        data object Installed : Status
    }

    private class Part(val url: String, val sha256: String, val bytes: Long, val decodedBytes: Long)

    var status by mutableStateOf<Status>(Status.Missing)
        private set

    /** False for a pack from before battles were in 3D. Downloading it again adds them. */
    var hasBattles by mutableStateOf(true)
        private set

    private val main = Handler(Looper.getMainLooper())
    private val running = AtomicBoolean(false)
    @Volatile private var cancelled = false
    private var generation = ""
    private var parts = emptyList<Part>()

    val downloadSize: Long get() = parts.sumOf { it.bytes }

    private fun load(context: Context) {
        if (parts.isNotEmpty()) return
        val json = JSONObject(context.assets.open("emerald_pack.json").use { it.readBytes().decodeToString() })
        generation = json.getString("generation")
        val list = json.getJSONArray("parts")
        parts = (0 until list.length()).map { i ->
            val p = list.getJSONObject(i)
            Part(p.getString("url"), p.getString("sha256"), p.getLong("bytes"), p.getLong("decodedBytes"))
        }
    }

    private fun base(context: Context) = File(context.noBackupFilesDir, "emerald3d")
    private fun root(context: Context) = File(base(context), "pack")
    private fun downloads(context: Context) = File(base(context), "download")

    /** Call once per screen, on the main thread. */
    fun refresh(context: Context) {
        load(context)
        if (running.get()) return
        val installed = installedRoot(context)
        hasBattles = installed == null || File(installed, "dex/manifest.json").exists()
        if (installed != null) status = Status.Installed
        else if (status !is Status.Failed) status = Status.Missing
    }

    /** The folder to hand to the renderer, or null. */
    fun installedRoot(context: Context): File? {
        load(context)
        val marker = File(root(context), "installed.json")
        val ok = runCatching { JSONObject(marker.readText()).getString("generation") == generation }.getOrDefault(false)
        return root(context).takeIf { ok }
    }

    fun cancel() {
        cancelled = true
    }

    fun remove(context: Context) {
        if (running.get()) return
        base(context).deleteRecursively()
        status = Status.Missing
    }

    fun install(context: Context) {
        val app = context.applicationContext
        load(app)
        if (!running.compareAndSet(false, true)) return
        cancelled = false
        status = Status.Downloading(0, downloadSize)
        thread(name = "graphics-pack") {
            val end = try {
                download(app)
                unpack(app)
                Status.Installed
            } catch (e: Exception) {
                if (cancelled) Status.Missing else Status.Failed(describe(e))
            }
            main.post {
                running.set(false)
                status = end
                if (end !is Status.Failed) refresh(app)
            }
        }
    }

    private fun describe(e: Exception) = when (e) {
        is java.net.UnknownHostException, is java.net.SocketException, is java.net.SocketTimeoutException ->
            "The connection was lost. Tap to go on where it stopped."
        else -> e.message ?: "Something went wrong. Tap to try again."
    }

    private fun publish(s: Status) = main.post { if (running.get()) status = s }

    private fun partFile(dir: File, i: Int) = File(dir, "part-%02d".format(java.util.Locale.ROOT, i))

    private fun download(context: Context) {
        val dir = downloads(context).apply { mkdirs() }
        val total = downloadSize
        // Parts that were finished earlier have their final name only after a check.
        val missing = parts.indices.filter { partFile(dir, it).length() != parts[it].bytes }
        val need = missing.sumOf { parts[it].bytes } + 850L * 1024 * 1024
        if (dir.usableSpace < need) {
            throw IOException("Not enough storage: about ${need / 1_000_000_000 + 1} GB must be free while installing.")
        }
        var done = total - missing.sumOf { parts[it].bytes }
        publish(Status.Downloading(done, total))
        for (i in missing) {
            var attempt = 0
            while (true) {
                try {
                    fetch(parts[i], partFile(dir, i)) { publish(Status.Downloading(done + it, total)) }
                    break
                } catch (e: IOException) {
                    if (cancelled || ++attempt >= 4) throw e
                    Thread.sleep(1500L * attempt)
                }
            }
            done += parts[i].bytes
        }
    }

    private fun fetch(part: Part, dest: File, progress: (Long) -> Unit) {
        val tmp = File(dest.path + ".tmp")
        val connection = URL(part.url).openConnection() as HttpURLConnection
        connection.connectTimeout = 20_000
        connection.readTimeout = 30_000
        try {
            if (connection.responseCode != 200) throw IOException("GitHub answered ${connection.responseCode}. Tap to try again.")
            val digest = MessageDigest.getInstance("SHA-256")
            var got = 0L
            var told = 0L
            tmp.outputStream().use { out ->
                connection.inputStream.use { input ->
                    val buffer = ByteArray(128 * 1024)
                    while (true) {
                        if (cancelled) throw IOException("Cancelled")
                        val n = input.read(buffer)
                        if (n < 0) break
                        got += n
                        if (got > part.bytes) throw IOException("A downloaded part has the wrong size.")
                        digest.update(buffer, 0, n)
                        out.write(buffer, 0, n)
                        if (got - told > 1_000_000) {
                            told = got
                            progress(got)
                        }
                    }
                }
            }
            val sum = digest.digest().joinToString("") { "%02x".format(java.util.Locale.ROOT, it) }
            if (got != part.bytes || sum != part.sha256) throw IOException("A downloaded part is damaged. Tap to try again.")
            dest.delete()
            if (!tmp.renameTo(dest)) throw IOException("Couldn't save a downloaded part.")
        } finally {
            connection.disconnect()
            tmp.delete()
        }
    }

    private fun unpack(context: Context) {
        val dir = downloads(context)
        val target = root(context)
        target.deleteRecursively()
        target.mkdirs()
        val handle = NativeBridge.nativePackBegin(target.absolutePath, generation)
        var error: String? = null
        for (i in parts.indices) {
            publish(Status.Unpacking(i, parts.size))
            error = if (cancelled) "Cancelled" else NativeBridge.nativePackAdd(handle, partFile(dir, i).absolutePath, parts[i].decodedBytes)
            if (error != null) break
        }
        val last = NativeBridge.nativePackEnd(handle, error == null)
        (error ?: last)?.let {
            target.deleteRecursively()
            // Checked parts can't be the cause of a full disk, but might be of anything else.
            if (!it.contains("storage") && !cancelled) dir.deleteRecursively()
            throw IOException(it)
        }
        dir.deleteRecursively()
    }
}
