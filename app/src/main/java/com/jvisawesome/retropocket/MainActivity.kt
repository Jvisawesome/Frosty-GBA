package com.jvisawesome.retropocket

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.jvisawesome.retropocket.ui.LibraryActions
import com.jvisawesome.retropocket.ui.LibraryScreen
import com.jvisawesome.retropocket.ui.FrostyTheme
import com.jvisawesome.retropocket.ui.SettingsScreen
import java.util.concurrent.Executors

/** Home screen: the game library, plus settings. */
class MainActivity : ComponentActivity() {

    private lateinit var library: RomLibrary
    private lateinit var settings: Settings
    private lateinit var coverArt: CoverArt
    private val io = Executors.newSingleThreadExecutor()
    private val net = Executors.newSingleThreadExecutor()
    private val artScanRunning = java.util.concurrent.atomic.AtomicBoolean(false)

    // Bumped to make the library reload (after returning from a game, imports, edits).
    private var revision by mutableIntStateOf(0)
    private var importing by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        library = RomLibrary(this)
        settings = Settings(this)
        coverArt = CoverArt(this, library)

        setContent {
            FrostyTheme {
                var showSettings by rememberSaveable { mutableStateOf(false) }
                var coverTarget by remember { mutableStateOf<Game?>(null) }
                val games = remember(revision) { library.games() }

                val romPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
                    if (uris.isNotEmpty()) importRoms(uris)
                }
                val biosPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
                    if (uri != null) importBios(uri)
                }
                val coverPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
                    val game = coverTarget
                    coverTarget = null
                    if (uri != null && game != null) setCover(game, uri)
                }

                BackHandler(enabled = showSettings) { showSettings = false }

                AnimatedContent(
                    targetState = showSettings,
                    transitionSpec = {
                        if (targetState) {
                            (slideInHorizontally(tween(260)) { it / 3 } + fadeIn(tween(200))) togetherWith fadeOut(tween(150))
                        } else {
                            fadeIn(tween(200)) togetherWith (slideOutHorizontally(tween(260)) { it / 3 } + fadeOut(tween(200)))
                        }
                    },
                    label = "screen",
                ) { settingsOpen ->
                    if (settingsOpen) {
                        SettingsScreen(
                            settings = settings,
                            inGame = false,
                            biosInstalled = remember(revision) { library.hasBios("gba_bios.bin") },
                            onImportBios = { biosPicker.launch(arrayOf("*/*")) },
                            onChanged = {},
                            onBack = { showSettings = false },
                        )
                    } else {
                        LibraryScreen(
                            games = games,
                            importing = importing,
                            hasCustomCover = { library.customCover(it.file).isFile },
                            actions = LibraryActions(
                                onPlay = ::play,
                                onAddGames = { romPicker.launch(arrayOf("*/*")) },   // ROMs have no MIME type
                                onOpenSettings = { showSettings = true },
                                onToggleFavorite = { g -> library.setFavorite(g.file, !g.favorite); revision++ },
                                onChangeCover = { g -> coverTarget = g; coverPicker.launch(arrayOf("image/*")) },
                                onResetCover = { g -> library.clearCustomCover(g.file); revision++ },
                                onFindBoxArt = ::findBoxArt,
                                onDelete = { g -> library.delete(g.file); revision++ },
                            ),
                        )
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        revision++   // pick up playtime and the new screenshot cover after playing
        scanForBoxArt()
    }

    override fun onDestroy() {
        super.onDestroy()
        io.shutdown()
        net.shutdownNow()
    }

    /** Quietly downloads box art for any game that doesn't have it yet (once per game). */
    private fun scanForBoxArt() {
        if (!artScanRunning.compareAndSet(false, true)) return
        net.execute {
            try {
                for (rom in library.list()) {
                    if (library.boxArt(rom).isFile || coverArt.alreadyTried(rom)) continue
                    if (coverArt.fetch(rom)) runOnUiThread { revision++ }
                }
            } finally {
                artScanRunning.set(false)
            }
        }
    }

    /** "Box art" button: look the game up again and download its cover. */
    private fun findBoxArt(game: Game) {
        Toast.makeText(this, "Looking for box art...", Toast.LENGTH_SHORT).show()
        net.execute {
            coverArt.forget(game.file)
            val ok = coverArt.fetch(game.file, force = true)
            val candidates = coverArt.candidates(game.file)
            runOnUiThread {
                if (ok) {
                    library.clearCustomCover(game.file)   // show the box art right away
                    revision++
                    Toast.makeText(this, "Box art added", Toast.LENGTH_SHORT).show()
                } else {
                    val why = if (candidates.isEmpty()) {
                        "No match in the database for: ${coverArt.lastSearch}"
                    } else {
                        "Couldn't download art for \"${candidates.first().name}\". Check your internet connection."
                    }
                    Toast.makeText(this, why, Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    private fun play(game: Game) {
        startActivity(
            Intent(this, EmulatorActivity::class.java).putExtra(EmulatorActivity.EXTRA_ROM_PATH, game.file.absolutePath)
        )
    }

    private fun importRoms(uris: List<Uri>) {
        importing = true
        io.execute {
            val errors = mutableListOf<String>()
            var added = 0
            for (uri in uris) {
                try {
                    library.import(uri)
                    added++
                } catch (e: Exception) {
                    errors.add(e.message ?: "Import failed")
                }
            }
            runOnUiThread {
                importing = false
                revision++
                scanForBoxArt()
                val msg = buildString {
                    if (added > 0) append(if (added == 1) "Added 1 game" else "Added $added games")
                    if (errors.isNotEmpty()) {
                        if (isNotEmpty()) append(". ")
                        append(errors.joinToString("\n"))
                    }
                }
                if (msg.isNotEmpty()) Toast.makeText(this, msg, Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun importBios(uri: Uri) {
        io.execute {
            val msg = try {
                library.importBios(uri, "gba_bios.bin")
                "BIOS installed"
            } catch (e: Exception) {
                e.message ?: "Import failed"
            }
            runOnUiThread {
                revision++
                Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
            }
        }
    }

    private fun setCover(game: Game, uri: Uri) {
        io.execute {
            val error = try {
                library.setCustomCover(game.file, uri)
                null
            } catch (e: Exception) {
                e.message ?: "Could not use that image"
            }
            runOnUiThread {
                revision++
                if (error != null) Toast.makeText(this, error, Toast.LENGTH_SHORT).show()
            }
        }
    }
}
