package com.jvisawesome.retropocket

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.zip.ZipInputStream

/** One game in the library, with what the home screen needs to show it. */
data class Game(
    val file: File,
    val title: String,
    val platform: String,       // "GBA", "GBC" or "GB"
    val lastPlayed: Long,       // epoch ms, 0 = never
    val playtimeMs: Long,
    val favorite: Boolean,
    val cover: File?,           // custom cover, else downloaded box art, else null
    val screenshot: File?,      // last frame you saw when you stopped playing
) {
    val id: String get() = file.name
}

/**
 * App-private storage for games, saves, save states, covers and optional BIOS files.
 * Imported files are copied in, so the core can open them by path quickly and
 * they keep working even if the original file is moved.
 */
class RomLibrary(private val context: Context) {

    val romDir = File(context.filesDir, "roms").apply { mkdirs() }
    val saveDir = File(context.filesDir, "saves").apply { mkdirs() }
    val stateDir = File(context.filesDir, "states").apply { mkdirs() }
    val systemDir = File(context.filesDir, "system").apply { mkdirs() }
    val coverDir = File(context.filesDir, "covers").apply { mkdirs() }

    private val meta = context.getSharedPreferences("game_meta", Context.MODE_PRIVATE)

    fun list(): List<File> =
        romDir.listFiles { f -> f.isFile && f.extension.lowercase() in ROM_EXTENSIONS }
            ?.sortedBy { it.name.lowercase() } ?: emptyList()

    fun games(): List<Game> = list().map { game(it) }

    fun game(file: File): Game {
        val key = file.name
        return Game(
            file = file,
            title = prettyTitle(file),
            platform = platformOf(file),
            lastPlayed = meta.getLong("last_$key", 0L),
            playtimeMs = meta.getLong("time_$key", 0L),
            favorite = meta.getBoolean("fav_$key", false),
            cover = customCover(file).takeIf { it.isFile } ?: boxArt(file).takeIf { it.isFile },
            screenshot = autoCover(file).takeIf { it.isFile },
        )
    }

    // ------------------------------------------------------------- metadata

    fun markPlayed(file: File) = meta.edit().putLong("last_${file.name}", System.currentTimeMillis()).apply()

    fun addPlaytime(file: File, ms: Long) {
        if (ms <= 0) return
        val key = "time_${file.name}"
        meta.edit().putLong(key, meta.getLong(key, 0L) + ms).apply()
    }

    fun setFavorite(file: File, fav: Boolean) = meta.edit().putBoolean("fav_${file.name}", fav).apply()

    // --------------------------------------------------------------- covers

    fun customCover(rom: File) = File(coverDir, "${rom.nameWithoutExtension}.png")
    fun autoCover(rom: File) = File(coverDir, "${rom.nameWithoutExtension}.auto.png")
    fun boxArt(rom: File) = File(coverDir, "${rom.nameWithoutExtension}.art.png")

    /** Uses an image the user picked as the game's cover (scaled down to keep it light). */
    @Throws(IOException::class)
    fun setCustomCover(rom: File, uri: Uri) {
        val resolver = context.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 512 && bounds.outHeight / (sample * 2) >= 512) sample *= 2
        val bmp = resolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: throw IOException("That image could not be opened")
        savePng(bmp, customCover(rom))
        bmp.recycle()
    }

    fun clearCustomCover(rom: File) {
        customCover(rom).delete()
    }

    fun savePng(bmp: Bitmap, dest: File) {
        val tmp = File(dest.parentFile, dest.name + ".part")
        tmp.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        tmp.renameTo(dest)
    }

    // --------------------------------------------------------------- import

    /** Copies a ROM (or the first ROM inside a .zip) into the library. */
    @Throws(IOException::class)
    fun import(uri: Uri): File {
        val name = displayName(uri) ?: "game.gba"
        val resolver = context.contentResolver
        val input = resolver.openInputStream(uri) ?: throw IOException("Cannot open $name")
        input.use { stream ->
            if (name.lowercase().endsWith(".zip")) {
                ZipInputStream(stream.buffered()).use { zip ->
                    while (true) {
                        val entry = zip.nextEntry ?: break
                        val entryName = entry.name.substringAfterLast('/')
                        if (!entry.isDirectory && entryName.substringAfterLast('.', "").lowercase() in ROM_EXTENSIONS) {
                            return copyInto(zip, sanitize(entryName))
                        }
                    }
                }
                throw IOException("No .gba, .gbc or .gb file inside $name")
            }
            if (name.substringAfterLast('.', "").lowercase() !in ROM_EXTENSIONS) {
                throw IOException("$name is not a .gba, .gbc, .gb or .zip file")
            }
            return copyInto(stream, sanitize(name))
        }
    }

    /** Imports an optional BIOS dump (the core uses its built-in replacement otherwise). */
    @Throws(IOException::class)
    fun importBios(uri: Uri, targetName: String) {
        val input = context.contentResolver.openInputStream(uri) ?: throw IOException("Cannot open file")
        input.use { copyInto(it, targetName, systemDir) }
    }

    fun hasBios(name: String) = File(systemDir, name).isFile

    fun delete(rom: File) {
        val base = rom.nameWithoutExtension
        rom.delete()
        File(saveDir, "$base.srm").delete()
        stateDir.listFiles { f -> f.name.startsWith("$base.ss") }?.forEach { it.delete() }
        customCover(rom).delete()
        autoCover(rom).delete()
        boxArt(rom).delete()
        meta.edit().remove("last_${rom.name}").remove("time_${rom.name}").remove("fav_${rom.name}").apply()
    }

    // ---------------------------------------------------------- save states

    fun stateFile(rom: File, slot: Int) = File(stateDir, "${rom.nameWithoutExtension}.ss$slot")
    fun stateThumb(rom: File, slot: Int) = File(stateDir, "${rom.nameWithoutExtension}.ss$slot.png")

    // -------------------------------------------------------------- helpers

    private fun copyInto(input: InputStream, name: String, dir: File = romDir): File {
        val tmp = File(dir, "$name.part")
        tmp.outputStream().use { out -> input.copyTo(out, 64 * 1024) }
        val dest = File(dir, name)
        dest.delete()
        if (!tmp.renameTo(dest)) throw IOException("Could not save $name")
        return dest
    }

    private fun displayName(uri: Uri): String? {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return c.getString(idx)
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    private fun sanitize(name: String) =
        name.replace(Regex("[\\\\/:*?\"<>|]"), "_").ifBlank { "game.gba" }

    companion object {
        val ROM_EXTENSIONS = setOf("gba", "gb", "gbc", "sgb")

        fun platformOf(file: File) = when (file.extension.lowercase()) {
            "gba" -> "GBA"
            "gbc" -> "GBC"
            else -> "GB"
        }

        /** "Some_Game (USA) [!].gba" -> "Some Game". */
        fun prettyTitle(file: File): String {
            val cleaned = file.nameWithoutExtension
                .replace(Regex("\\s*[\\(\\[][^)\\]]*[\\)\\]]"), "")
                .replace('_', ' ')
                .replace(Regex("\\s+"), " ")
                .trim()
            return cleaned.ifBlank { file.nameWithoutExtension }
        }
    }
}
