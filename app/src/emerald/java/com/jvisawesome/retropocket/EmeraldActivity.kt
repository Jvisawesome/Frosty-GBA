package com.jvisawesome.retropocket

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Save
import androidx.compose.material.icons.rounded.SportsEsports
import androidx.compose.material.icons.rounded.Terrain
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import com.jvisawesome.retropocket.ui.FrostyTheme
import com.jvisawesome.retropocket.ui.PillButton
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * The first screen of Frosty Emerald. It goes straight into the game when everything is there.
 * Until then, and from "Game files" in the menu, it shows what the game is made of.
 */
class EmeraldActivity : ComponentActivity() {

    private lateinit var library: RomLibrary
    private val io = Executors.newSingleThreadExecutor()

    private var revision by mutableIntStateOf(0)
    private var busy by mutableStateOf<String?>(null)
    private var copied by mutableStateOf<Float?>(null)
    private var offer by mutableStateOf<HandOver.Offer?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        library = RomLibrary(this)
        GraphicsPack.refresh(this)
        if (savedInstanceState == null && !intent.getBooleanExtra(EmulatorActivity.EXTRA_SETUP, false) && ready()) {
            play()
            return
        }
        if (library.list().isEmpty() || GraphicsPack.installedRoot(this) == null) lookForFrostyGba()

        setContent {
            FrostyTheme(dark = true) {
                val rom = remember(revision) { library.list().firstOrNull() }
                val save = remember(revision, rom) { rom?.let(::saveOf)?.takeIf { it.isFile } }
                var replace by remember { mutableStateOf<Uri?>(null) }
                val romPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let(::addGame) }
                val savePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
                    if (uri != null) { if (save != null) replace = uri else addSave(uri) }
                }
                val saveWriter = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) {
                    it?.let(::exportSave)
                }
                Setup(
                    rom, save, busy, copied, offer,
                    onPlay = ::play,
                    onBringOver = ::bringOver,
                    onGame = { romPicker.launch(arrayOf("*/*")) },
                    onSave = { savePicker.launch(arrayOf("*/*")) },
                    onExport = { saveWriter.launch("Frosty Emerald.sav") },
                )
                replace?.let { uri ->
                    AlertDialog(
                        onDismissRequest = { replace = null },
                        title = { Text("Replace your save?") },
                        text = { Text("The progress in this app is replaced by the file you chose. A copy of the old save is kept until the next time.") },
                        confirmButton = { TextButton(onClick = { replace = null; addSave(uri) }) { Text("Replace") } },
                        dismissButton = { TextButton(onClick = { replace = null }) { Text("Cancel") } },
                        shape = RoundedCornerShape(28.dp),
                    )
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        GraphicsPack.refresh(this)
        revision++
    }

    override fun onDestroy() {
        super.onDestroy()
        io.shutdown()
    }

    private fun ready() = library.list().isNotEmpty() && GraphicsPack.installedRoot(this) != null

    private fun saveOf(rom: File) = File(library.saveDir, "${rom.nameWithoutExtension}.srm")

    private fun play() {
        val rom = library.list().firstOrNull() ?: return
        startActivity(Intent(this, EmulatorActivity::class.java).putExtra(EmulatorActivity.EXTRA_ROM_PATH, rom.absolutePath))
        finish()
    }

    /** Runs something with files in the background and says how it went. */
    private fun work(what: String, done: String?, task: () -> Unit) {
        if (busy != null) return
        busy = what
        io.execute {
            val message = try {
                task()
                done
            } catch (e: Exception) {
                e.message ?: "That didn't work"
            }
            runOnUiThread {
                busy = null
                copied = null
                GraphicsPack.refresh(this)
                revision++
                if (message != null) Toast.makeText(this, message, Toast.LENGTH_LONG).show()
            }
        }
    }

    // ------------------------------------------------------------------ files

    private fun lookForFrostyGba() {
        val app = applicationContext
        io.execute {
            val found = HandOver.look(app)
            runOnUiThread { offer = found }
        }
    }

    private fun bringOver() {
        val from = offer ?: return
        work("Copying from Frosty GBA", null) {
            HandOver.copy(applicationContext, from, library) { part -> runOnUiThread { copied = part } }
            runOnUiThread { offer = null }
        }
    }

    private fun addGame(uri: Uri) = work("Reading the game", null) {
        val old = library.list()
        val file = library.import(uri)
        val code = file.inputStream().use { input ->
            val head = ByteArray(0xB0)
            java.io.DataInputStream(input).runCatching { readFully(head) }
            String(head, 0xAC, 4, Charsets.US_ASCII)
        }
        if (code != "BPEE") {
            if (old.none { it == file }) file.delete()
            throw IOException(if (code.startsWith("BPE")) "That is Emerald in another language. The English version is needed." else "That isn't the English Emerald version.")
        }
        // One game only, always under the same name, so its save stays with it.
        val fixed = File(library.romDir, GAME)
        if (file != fixed) {
            fixed.delete()
            if (!file.renameTo(fixed)) throw IOException("The game could not be stored")
        }
        old.filter { it != fixed }.forEach { it.delete() }
    }

    private fun addSave(uri: Uri) = work("Reading the save", "Save added") {
        val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw IOException("That file can't be opened")
        // 128 KB; some emulators add a few bytes for the clock.
        if (bytes.size !in SAVE..SAVE + 512) throw IOException("That isn't an Emerald save. It should be a .sav or .srm file of 128 KB.")
        val save = File(library.saveDir, GAME.substringBeforeLast('.') + ".srm")
        if (save.isFile) save.copyTo(File(save.path + ".old"), overwrite = true)
        val tmp = File(save.path + ".part")
        tmp.writeBytes(bytes.copyOf(SAVE))
        if (!tmp.renameTo(save)) throw IOException("The save could not be stored")
    }

    private fun exportSave(uri: Uri) = work("Writing the save", "Save exported") {
        val save = library.list().firstOrNull()?.let(::saveOf)?.takeIf { it.isFile } ?: throw IOException("There is no save yet")
        contentResolver.openOutputStream(uri, "wt")?.use { out -> save.inputStream().use { it.copyTo(out) } } ?: throw IOException("That place can't be written to")
    }

    companion object {
        const val GAME = "emerald.gba"
        const val SAVE = 128 * 1024
    }
}

// --------------------------------------------------------------------- screen

@Composable
private fun Setup(
    rom: File?, save: File?, busy: String?, copied: Float?, offer: HandOver.Offer?,
    onPlay: () -> Unit, onBringOver: () -> Unit, onGame: () -> Unit, onSave: () -> Unit, onExport: () -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val status = GraphicsPack.status
    val mb = GraphicsPack.downloadSize / 1_000_000
    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF0B5B46), Color(0xFF07251F)))), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier
                .verticalScroll(rememberScrollState())
                .padding(WindowInsets.safeDrawing.asPaddingValues())
                .padding(horizontal = 20.dp, vertical = 24.dp)
                .widthIn(max = 560.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Image(painterResource(R.drawable.ic_launcher_foreground), null, Modifier.size(132.dp))
            Text("Frosty Emerald", style = MaterialTheme.typography.displaySmall, color = Color.White)

            if (busy != null) {
                Card {
                    Text("$busy...", style = MaterialTheme.typography.titleMedium, color = Color.White)
                    Spacer(Modifier.height(10.dp))
                    if (copied != null) LinearProgressIndicator(progress = { copied }, modifier = Modifier.fillMaxWidth())
                    else LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            } else if (offer != null) {
                Card {
                    Text("Bring it over from Frosty GBA", style = MaterialTheme.typography.titleMedium, color = Color.White)
                    Text(
                        "Copies ${offer.summary} (${offer.bytes / 1_000_000} MB). Nothing changes in Frosty GBA.",
                        style = MaterialTheme.typography.bodyMedium, color = Color.White.copy(alpha = 0.75f),
                    )
                    Spacer(Modifier.height(10.dp))
                    PillButton("Copy everything", null, onClick = onBringOver)
                }
            }

            Item(
                Icons.Rounded.SportsEsports, "Your game", rom != null,
                if (rom != null) "Ready" else "Choose your own copy of Emerald (English), a .gba or .zip file",
                if (rom != null) "Change" else "Choose", enabled = busy == null, onClick = onGame,
            )
            Item(
                Icons.Rounded.Save, "Your save", save != null,
                if (save != null) "Export a copy now and then: removing the app deletes it" else "Optional. Continue from a .sav or .srm file",
                if (save != null) "Import" else "Choose", enabled = busy == null && rom != null, onClick = onSave,
                second = if (save != null) "Export" else null, onSecond = onExport,
            )
            Item(
                Icons.Rounded.Terrain, "3D graphics", status == GraphicsPack.Status.Installed,
                when (status) {
                    GraphicsPack.Status.Installed -> "Ready"
                    GraphicsPack.Status.Missing -> "$mb MB download. Wi-Fi is best."
                    is GraphicsPack.Status.Downloading -> "Downloading ${status.done / 1_000_000} of ${status.total / 1_000_000} MB"
                    is GraphicsPack.Status.Unpacking -> "Installing, step ${status.done + 1} of ${status.total}"
                    is GraphicsPack.Status.Failed -> status.reason
                },
                when (status) {
                    GraphicsPack.Status.Installed, is GraphicsPack.Status.Unpacking -> null
                    is GraphicsPack.Status.Downloading -> "Pause"
                    else -> "Download"
                },
                enabled = busy == null,
                onClick = { if (status is GraphicsPack.Status.Downloading) GraphicsPack.cancel() else GraphicsPack.install(context) },
                progress = (status as? GraphicsPack.Status.Downloading)?.let { if (it.total > 0) it.done.toFloat() / it.total else 0f },
            )

            PillButton(
                if (save != null) "Continue" else "Play", Icons.Rounded.PlayArrow, Modifier.fillMaxWidth(),
                container = Color(0xFF2ECC9A), content = Color(0xFF07251F),
                enabled = busy == null && rom != null && status == GraphicsPack.Status.Installed, onClick = onPlay,
            )
            Text(
                "3D world and battles: superdream by Anshu Chimala and contributors (PolyForm Noncommercial), graphics CC BY-NC 4.0. " +
                    "Game core: mGBA by Vicki Pfau and contributors, MPL 2.0. Font: Nunito, SIL OFL. " +
                    "A fan project that isn't for sale, and isn't made or endorsed by the game's publishers.",
                style = MaterialTheme.typography.bodySmall, color = Color.White.copy(alpha = 0.55f),
            )
        }
    }
}

@Composable
private fun Card(content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().background(Color.White.copy(alpha = 0.10f), RoundedCornerShape(24.dp)).padding(18.dp)) { content() }
}

@Composable
private fun Item(
    icon: ImageVector, title: String, done: Boolean, detail: String, action: String?, enabled: Boolean, onClick: () -> Unit,
    second: String? = null, onSecond: () -> Unit = {}, progress: Float? = null,
) {
    Card {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(if (done) Icons.Rounded.CheckCircle else icon, null, Modifier.size(28.dp), tint = if (done) Color(0xFF5FE3B3) else Color.White)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.titleMedium, color = Color.White)
                Text(detail, style = MaterialTheme.typography.bodyMedium, color = Color.White.copy(alpha = 0.75f))
            }
            Column(horizontalAlignment = Alignment.End) {
                if (action != null) TextButton(onClick = onClick, enabled = enabled) { Text(action, color = if (enabled) Color(0xFF8FF0C8) else Color.White.copy(alpha = 0.35f)) }
                if (second != null) TextButton(onClick = onSecond, enabled = enabled) { Text(second, color = Color(0xFF8FF0C8)) }
            }
        }
        if (progress != null) {
            Spacer(Modifier.height(10.dp))
            LinearProgressIndicator(progress = { progress }, modifier = Modifier.fillMaxWidth())
        }
    }
}
