package com.jvisawesome.retropocket

import android.content.Context
import android.net.Uri
import java.io.File
import java.io.IOException

/** Copies the game, saves and graphics out of Frosty GBA on the same phone, if it offers them. */
object HandOver {
    private val SOURCE: Uri = Uri.parse("content://com.jvisawesome.retropocket.handover")

    class Offer(val files: List<Pair<String, Long>>) {
        val bytes = files.sumOf { it.second }
        private fun has(prefix: String) = files.any { it.first.startsWith(prefix) }
        val summary = listOfNotNull(
            "your game",
            "your save".takeIf { has("save") },
            "save states".takeIf { has("state") },
            "the 3D graphics".takeIf { has("3d/pack/") },
            "your own models".takeIf { has("3d/own/") },
        ).let { if (it.size < 2) it.joinToString() else it.dropLast(1).joinToString(", ") + " and " + it.last() }
    }

    /** Null when Frosty GBA isn't there, is an older version, or has no Emerald. */
    fun look(context: Context): Offer? = runCatching {
        context.contentResolver.query(SOURCE, null, null, null, null)?.use { rows ->
            val files = mutableListOf<Pair<String, Long>>()
            while (rows.moveToNext()) files.add(rows.getString(0) to rows.getLong(1))
            Offer(files).takeIf { o -> o.files.any { it.first == "rom" } }
        }
    }.getOrNull()

    fun copy(context: Context, offer: Offer, library: RomLibrary, progress: (Float) -> Unit) {
        val base = EmeraldActivity.GAME.substringBeforeLast('.')
        val graphics = File(context.noBackupFilesDir, "emerald3d")
        // What is already here is newer or the same: never write over a save.
        val files = offer.files.filter { (name, _) ->
            !(name == "save" && File(library.saveDir, "$base.srm").isFile) &&
                !(name.startsWith("3d/pack/") && GraphicsPack.installedRoot(context) != null)
        }
        val total = files.sumOf { it.second }
        if (graphics.parentFile!!.usableSpace < total + 64L * 1024 * 1024) throw IOException("Not enough storage: ${total / 1_000_000} MB must be free.")
        var done = 0L
        var told = 0L
        // The mark of a complete pack goes last, so a copy that was cut short doesn't count.
        for ((name, _) in files.sortedBy { it.first.endsWith("installed.json") }) {
            val target = when {
                name == "rom" -> File(library.romDir, EmeraldActivity.GAME)
                name == "save" -> File(library.saveDir, "$base.srm")
                name.matches(Regex("state\\d")) -> File(library.stateDir, "$base.ss${name.last()}")
                name.matches(Regex("thumb\\d")) -> File(library.stateDir, "$base.ss${name.last()}.png")
                name.startsWith("3d/") -> File(graphics, name.removePrefix("3d/")).also {
                    if (!it.canonicalPath.startsWith(graphics.canonicalPath + File.separator)) throw IOException("Unexpected file $name")
                }
                else -> continue
            }
            target.parentFile?.mkdirs()
            val tmp = File(target.path + ".part")
            val input = context.contentResolver.openInputStream(SOURCE.buildUpon().path(name).build()) ?: throw IOException("Frosty GBA stopped answering")
            input.use { from ->
                tmp.outputStream().use { to ->
                    val buffer = ByteArray(256 * 1024)
                    while (true) {
                        val n = from.read(buffer)
                        if (n < 0) break
                        to.write(buffer, 0, n)
                        done += n
                        if (done - told > 2_000_000) {
                            told = done
                            progress(done.toFloat() / total)
                        }
                    }
                }
            }
            if (!tmp.renameTo(target)) throw IOException("Couldn't store $name")
        }
    }
}
