package com.jvisawesome.retropocket

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import java.io.File
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.CRC32

/**
 * Finds official box art for a ROM, the same way RetroArch does:
 *  1. Identify the game: CRC32 of the ROM, then (GBA only) the 4-letter game code
 *     in the cartridge header, then the cleaned-up file name, matched against the
 *     No-Intro lists bundled in assets/ (from libretro-database).
 *  2. Download "Named_Boxarts/<No-Intro name>.png" from the libretro-thumbnails
 *     project on GitHub (one repository per system) and keep it in the app's covers folder.
 */
class CoverArt(private val context: Context, private val library: RomLibrary) {

    private data class Entry(val crc: String, val serial: String, val name: String)

    private val prefs = context.getSharedPreferences("cover_art", Context.MODE_PRIVATE)

    /** One game list per system, loaded the first time it's needed. */
    private inner class Database(asset: String) {
        val entries: List<Entry> by lazy {
            context.assets.open(asset).bufferedReader().useLines { lines ->
                lines.filter { it.isNotBlank() && !it.startsWith("#") }
                    .mapNotNull { line ->
                        val p = line.split('\t')
                        if (p.size >= 3) Entry(p[0], p[1], p[2]) else null
                    }.toList()
            }
        }
        val byCrc by lazy { entries.associateBy { it.crc } }
        val bySerial by lazy { preferRegion(entries.filter { it.serial.isNotEmpty() }.groupBy { it.serial }) }
        /** Each game's name as a set of words, for forgiving file-name matching. */
        val words by lazy { entries.map { it to tokens(it.name) } }

        /**
         * Games ranked by how well their name fits [query]. Every word of the query
         * found in the name counts; missing words cost the most, extra words a little,
         * then USA/World releases beat Europe, and betas/demos come last. A game must
         * contain at least half of the query's words (and at least one) to count.
         */
        fun rankedMatches(query: String, limit: Int): List<Pair<Entry, Float>> {
            val q = tokens(query)
            if (q.isEmpty()) return emptyList()
            val out = ArrayList<Pair<Entry, Float>>()
            for ((entry, w) in words) {
                val hits = q.count { it in w }
                if (hits == 0 || hits * 2 < q.size) continue
                val missing = q.size - hits
                val score = missing * 3f + (w.size - hits) + releasePenalty(entry.name)
                out.add(entry to score)
            }
            out.sortBy { it.second }
            return out.take(limit)
        }

        // Several releases can share a code or title; prefer USA, then Europe, then the first one.
        private fun <K> preferRegion(groups: Map<K, List<Entry>>) = groups.mapValues { (_, list) ->
            list.firstOrNull { "USA" in it.name } ?: list.firstOrNull { "Europe" in it.name } ?: list.first()
        }
    }

    private val gba = Database("gba_games.tsv")
    private val gbc = Database("gbc_games.tsv")
    private val gb = Database("gb_games.tsv")

    private fun databasesFor(rom: File) = when (RomLibrary.platformOf(rom)) {
        "GBA" -> listOf(gba)
        "GBC" -> listOf(gbc, gb)     // many .gbc files are dual GB/GBC games
        else -> listOf(gb, gbc)
    }

    /** True if we already tried this game and found nothing (so we don't keep asking the network). */
    fun alreadyTried(rom: File) = prefs.getBoolean("tried3_${rom.name}", false)

    /** A name to try and the cover collection it belongs to. */
    data class Candidate(val name: String, val system: String)

    /** What the last lookup searched for, so the Box art button can explain a miss. */
    @Volatile var lastSearch: String = ""

    private fun systemOf(db: Database) = when (db) { gba -> "GBA"; gbc -> "GBC"; else -> "GB" }

    /**
     * Possible database names for this ROM, best first: an exact fingerprint (CRC) or
     * cartridge-code match, then the closest names to the file name and to the title
     * stored inside the cartridge.
     */
    fun candidates(rom: File): List<Candidate> {
        val out = LinkedHashSet<Candidate>()
        prefs.getString("name3_${rom.name}", null)?.let { n ->
            out.add(Candidate(n, prefs.getString("sys3_${rom.name}", RomLibrary.platformOf(rom)) ?: "GBA"))
        }
        val isGba = RomLibrary.platformOf(rom) == "GBA"
        val crc = crc32(rom)
        val serial = if (isGba) headerSerial(rom) else null
        val dbs = databasesFor(rom)
        for (db in dbs) {
            (db.byCrc[crc] ?: serial?.let { db.bySerial[it] })?.let { out.add(Candidate(it.name, systemOf(db))) }
        }
        val fileTitle = rom.nameWithoutExtension.replace('_', ' ')
        val cartTitle = headerTitle(rom, isGba)
        lastSearch = listOfNotNull(RomLibrary.prettyTitle(rom), cartTitle?.let { "cartridge: $it" }).joinToString(", ")
        val ranked = ArrayList<Pair<Candidate, Float>>()
        for (query in listOfNotNull(fileTitle, cartTitle)) {
            for ((i, db) in dbs.withIndex()) {
                for ((e, score) in db.rankedMatches(query, 4)) {
                    // Slightly prefer the list that matches the file type (.gbc -> GBC list).
                    ranked.add(Candidate(e.name, systemOf(db)) to score + i * 0.5f)
                }
            }
        }
        ranked.sortedBy { it.second }.forEach { out.add(it.first) }
        return out.toList().take(8)
    }

    /** The best database name for this ROM, or null if nothing fits. */
    fun identify(rom: File): String? = candidates(rom).firstOrNull()?.name

    /**
     * Downloads box art for one game. Returns true if art is now available.
     * Each candidate name is tried in its own collection and, for Game Boy games,
     * in the other Game Boy collection too (dual GB/GBC games are often filed there).
     * Blocking: call from a background thread.
     */
    fun fetch(rom: File, force: Boolean = false): Boolean {
        val dest = library.boxArt(rom)
        if (dest.isFile && !force) return true
        if (!force && alreadyTried(rom)) return false
        var ok = false
        val tried = HashSet<String>()
        loop@ for (c in candidates(rom)) {
            val systems = when (c.system) {
                "GBC" -> listOf("GBC", "GB")
                "GB" -> listOf("GB", "GBC")
                else -> listOf("GBA")
            }
            for (sys in systems) {
                if (!tried.add("$sys/${c.name}")) continue
                if (download(c.name, sys, dest)) {
                    prefs.edit().putString("name3_${rom.name}", c.name).putString("sys3_${rom.name}", sys).apply()
                    ok = true
                    break@loop
                }
            }
        }
        prefs.edit().putBoolean("tried3_${rom.name}", true).apply()
        return ok
    }

    fun forget(rom: File) {
        prefs.edit().remove("tried3_${rom.name}").remove("name3_${rom.name}").remove("sys3_${rom.name}").apply()
    }

    private fun download(name: String, system: String, dest: File): Boolean {
        // libretro-thumbnails replaces these characters with '_' in file names.
        val fileName = name.replace(Regex("[&*/:`<>?\\\\|\"]"), "_") + ".png"
        val repo = when (system) {
            "GBC" -> "Nintendo_-_Game_Boy_Color"
            "GB" -> "Nintendo_-_Game_Boy"
            else -> "Nintendo_-_Game_Boy_Advance"
        }
        val url = URL("https://raw.githubusercontent.com/libretro-thumbnails/$repo/master/Named_Boxarts/" + Uri.encode(fileName))
        val conn = (url.openConnection() as HttpURLConnection).apply {
            connectTimeout = 8000
            readTimeout = 15000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "FrostyGBA")
        }
        return try {
            if (conn.responseCode != HttpURLConnection.HTTP_OK) return false
            val tmp = File(dest.parentFile, dest.name + ".part")
            conn.inputStream.use { input -> tmp.outputStream().use { input.copyTo(it) } }
            // Make sure it's a real image before using it.
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(tmp.absolutePath, opts)
            if (opts.outWidth <= 0) {
                tmp.delete()
                false
            } else {
                tmp.renameTo(dest)
            }
        } catch (e: Exception) {
            false
        } finally {
            conn.disconnect()
        }
    }

    companion object {
        fun crc32(file: File): String {
            val crc = CRC32()
            file.inputStream().buffered(1 shl 16).use { input ->
                val buf = ByteArray(1 shl 16)
                while (true) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    crc.update(buf, 0, n)
                }
            }
            return String.format("%08X", crc.value)
        }

        /** The 4-character game code stored at 0xAC in every GBA cartridge header (e.g. "BPEE"). */
        fun headerSerial(file: File): String? = runCatching {
            RandomAccessFile(file, "r").use { raf ->
                if (raf.length() < 0xB0) return null
                raf.seek(0xAC)
                val b = ByteArray(4)
                raf.readFully(b)
                String(b, Charsets.US_ASCII).takeIf { s -> s.all { it.isLetterOrDigit() } }
            }
        }.getOrNull()

        private val STOP_WORDS = setOf("the", "version", "of", "a", "an", "and", "edition", "for")

        /** "Legend of Zelda, The - Link's Awakening DX (USA)" -> {legend, zelda, links, awakening, dx} */
        fun tokens(name: String): Set<String> = name
            .replace(Regex("\\s*[\\(\\[][^)\\]]*[\\)\\]]"), " ")
            .lowercase()
            .replace("'", "")
            .replace("é", "e")
            .split(Regex("[^a-z0-9]+"))
            .filter { it.isNotEmpty() && it !in STOP_WORDS }
            .toSet()

        /** Lower is better: prefer USA/World, then Europe; push betas and demos to the end. */
        fun releasePenalty(name: String): Float {
            val tags = Regex("\\(([^)]*)\\)").findAll(name).joinToString(" ") { it.groupValues[1] }.lowercase()
            var p = when {
                "usa" in tags || "world" in tags -> 0f
                "europe" in tags -> 1f
                "japan" in tags -> 3f
                else -> 2f
            }
            if (listOf("beta", "proto", "demo", "sample", "kiosk", "debug", "pirate", "unl").any { it in tags }) p += 10f
            if ("virtual console" in tags || "switch online" in tags) p += 0.5f
            if ("rev" in tags) p += 0.2f
            return p
        }

        /**
         * The title stored inside the cartridge: 12 characters at 0xA0 on GBA, up to
         * 16 at 0x134 on Game Boy (11 on Color games, which use the rest for codes).
         */
        fun headerTitle(file: File, gba: Boolean): String? = runCatching {
            RandomAccessFile(file, "r").use { raf ->
                val start = if (gba) 0xA0L else 0x134L
                val len = if (gba) 12 else 16
                if (raf.length() < start + len) return null
                raf.seek(start)
                val b = ByteArray(len)
                raf.readFully(b)
                val n = if (!gba && (b[15].toInt() and 0x80) != 0) 11 else len
                String(b, 0, n, Charsets.US_ASCII)
                    .takeWhile { it.code in 0x20..0x7E }
                    .trim()
                    .takeIf { it.length >= 3 }
            }
        }.getOrNull()

        /** "Pokemon - Emerald Version (USA, Europe)" -> "pokemonemeraldversion" */
        fun normalize(name: String) = name
            .replace(Regex("\\s*[\\(\\[][^)\\]]*[\\)\\]]"), "")
            .lowercase()
            .replace("é", "e")
            .filter { it.isLetterOrDigit() }
    }
}
