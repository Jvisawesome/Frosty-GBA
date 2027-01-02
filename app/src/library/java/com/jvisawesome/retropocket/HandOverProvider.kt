package com.jvisawesome.retropocket

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException

/**
 * Hands the Emerald game, its saves and the 3D graphics to Frosty Emerald, so nothing has to be
 * picked or downloaded twice. The manifest lets in only apps signed with the same key. Read only.
 */
class HandOverProvider : ContentProvider() {

    override fun onCreate() = true

    /** Everything on offer: where it goes there, and its size. */
    private fun offers(): Map<String, File> {
        val context = context ?: return emptyMap()
        val library = RomLibrary(context)
        // The copy played last, if there are several.
        val rom = library.games().filter { isEmerald(it.file) }.maxByOrNull { it.lastPlayed }?.file ?: return emptyMap()
        val out = linkedMapOf("rom" to rom)
        File(library.saveDir, "${rom.nameWithoutExtension}.srm").takeIf { it.isFile }?.let { out["save"] = it }
        for (slot in 0..9) library.stateFile(rom, slot).takeIf { it.isFile }?.let {
            out["state$slot"] = it
            library.stateThumb(rom, slot).takeIf(File::isFile)?.let { t -> out["thumb$slot"] = t }
        }
        val base = File(context.noBackupFilesDir, "emerald3d")
        val folders = listOfNotNull(GraphicsPack.installedRoot(context), File(base, "own"))
        for (folder in folders) folder.walkTopDown().filter { it.isFile }.forEach { out["3d/" + it.relativeTo(base).path] = it }
        return out
    }

    private fun isEmerald(file: File) = runCatching {
        file.inputStream().use { input ->
            val head = ByteArray(0xB0)
            var n = 0
            while (n < head.size) { val r = input.read(head, n, head.size - n); if (r < 0) break; n += r }
            String(head, 0xAC, 4, Charsets.US_ASCII) == "BPEE"
        }
    }.getOrDefault(false)

    override fun query(uri: Uri, projection: Array<String>?, selection: String?, args: Array<String>?, sort: String?): Cursor =
        MatrixCursor(arrayOf("name", "size")).apply { offers().forEach { (name, file) -> addRow(arrayOf<Any>(name, file.length())) } }

    private var known = emptyMap<String, File>()

    @Synchronized
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("Read only")
        // Only names from the list can be opened, never a path of the caller's making.
        val name = uri.path?.removePrefix("/") ?: ""
        if (name !in known) known = offers()
        val file = known[name] ?: throw FileNotFoundException(name)
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun getType(uri: Uri) = "application/octet-stream"
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, args: Array<String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?) = 0
}
