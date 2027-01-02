package com.jvisawesome.retropocket.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Pets
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Save
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Terrain
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.jvisawesome.retropocket.BuildConfig
import com.jvisawesome.retropocket.GraphicsPack
import com.jvisawesome.retropocket.ModelImport
import com.jvisawesome.retropocket.Settings
import kotlinx.coroutines.delay
import java.io.File

/** A save-state slot as shown in the menu. */
data class SlotInfo(val slot: Int, val exists: Boolean, val time: Long, val thumb: File)

/** Observable UI state for the in-game overlay, owned by EmulatorActivity. */
class OverlayState {
    var menuOpen by mutableStateOf(false)
    var page by mutableStateOf(Page.Main)
    var fastForward by mutableStateOf(false)
    var playtimeMs by mutableLongStateOf(0L)
    var fps by mutableStateOf<Float?>(null)        // null = hidden
    var snapshot by mutableStateOf<ImageBitmap?>(null)
    var slots by mutableStateOf<List<SlotInfo>>(emptyList())
    var enhanceProblem by mutableStateOf("")      // an Emerald game that can't be shown in 3D, and why
    var canEnhance by mutableStateOf(false)        // this game has a 3D world
    var enhanced by mutableStateOf(false)
    var toast by mutableStateOf<String?>(null)
    var toastId by mutableIntStateOf(0)

    fun showToast(message: String) {
        toast = message
        toastId++
    }

    enum class Page { Main, Save, Load, Settings }
}

class OverlayActions(
    val onResume: () -> Unit,
    val onSaveSlot: (Int) -> Unit,
    val onLoadSlot: (Int) -> Unit,
    val onToggleFastForward: () -> Unit,
    val onReset: () -> Unit,
    val onExit: () -> Unit,
    val onSettingsChanged: () -> Unit,
    val onEnhanced: () -> Unit,
    val onPackInstalled: () -> Unit,
    val onImportModels: () -> Unit,
    val onRemoveModels: () -> Unit,
)

@Composable
fun GameOverlay(
    state: OverlayState,
    title: String,
    settings: Settings,
    actions: OverlayActions,
) {
    if (state.canEnhance) {
        // Starts the 3D world when an installation ends, also while the game is running.
        var wasBusy by remember { mutableStateOf(false) }
        val status = GraphicsPack.status
        LaunchedEffect(status) {
            val busy = status is GraphicsPack.Status.Downloading || status is GraphicsPack.Status.Unpacking
            if (wasBusy && status == GraphicsPack.Status.Installed) actions.onPackInstalled()
            wasBusy = busy
        }
    }

    Box(Modifier.fillMaxSize()) {
        state.fps?.let { fps ->
            Text(
                String.format("%.0f FPS", fps),
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(WindowInsets.safeDrawing.asPaddingValues())
                    .padding(12.dp)
                    .background(Color.Black.copy(alpha = 0.45f), RoundedCornerShape(50))
                    .padding(horizontal = 10.dp, vertical = 3.dp),
                color = Color.White,
                style = MaterialTheme.typography.labelMedium,
            )
        }

        AnimatedVisibility(state.menuOpen, enter = fadeIn(tween(160)), exit = fadeOut(tween(160))) {
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.55f)))
        }
        AnimatedVisibility(
            state.menuOpen,
            enter = fadeIn(tween(180)) + scaleIn(tween(220), initialScale = 0.94f),
            exit = fadeOut(tween(140)) + scaleOut(tween(140), targetScale = 0.97f),
        ) {
            AnimatedContent(
                targetState = state.page,
                transitionSpec = { fadeIn(tween(160)) togetherWith fadeOut(tween(120)) },
                label = "page",
            ) { page ->
                when (page) {
                    OverlayState.Page.Main -> MainPage(state, title, actions)
                    OverlayState.Page.Save, OverlayState.Page.Load -> SlotsPage(state, page == OverlayState.Page.Save, actions)
                    OverlayState.Page.Settings -> SettingsScreen(
                        settings = settings,
                        inGame = true,
                        biosInstalled = false,
                        onImportBios = {},
                        onChanged = actions.onSettingsChanged,
                        onBack = { state.page = OverlayState.Page.Main },
                        background = MaterialTheme.colorScheme.background.copy(alpha = 0.97f),
                    )
                }
            }
        }

        Toast(state, Modifier.align(Alignment.BottomCenter))
    }
}

// ------------------------------------------------------------------ main page

@Composable
private fun MainPage(state: OverlayState, title: String, actions: OverlayActions) {
    var confirmReset by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }   // controller-friendly start

    val insets = WindowInsets.safeDrawing.asPaddingValues()
    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .padding(
                start = insets.calculateLeftPadding(LayoutDirection.Ltr),
                end = insets.calculateRightPadding(LayoutDirection.Ltr),
                top = insets.calculateTopPadding(),
                bottom = insets.calculateBottomPadding(),
            )
            .padding(20.dp),
        contentAlignment = Alignment.Center,
    ) {
        val landscape = maxWidth > maxHeight
        val info: @Composable (Modifier) -> Unit = { m ->
            Column(m) {
                val shot = state.snapshot
                Box(
                    Modifier
                        .fillMaxWidth()
                        .aspectRatio(3f / 2f)
                        .background(Color.Black, RoundedCornerShape(22.dp))
                        .border(3.dp, Color.White.copy(alpha = 0.9f), RoundedCornerShape(22.dp))
                        .padding(3.dp),
                ) {
                    if (shot != null) {
                        PixelImage(shot, Modifier.fillMaxSize().clipRounded(19.dp), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
                    }
                }
                Spacer(Modifier.height(14.dp))
                Text(title, style = MaterialTheme.typography.headlineSmall, color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Timer, null, Modifier.size(16.dp), tint = Color.White.copy(alpha = 0.7f))
                    Spacer(Modifier.width(4.dp))
                    Text(formatPlaytime(state.playtimeMs), style = MaterialTheme.typography.bodyMedium, color = Color.White.copy(alpha = 0.7f))
                }
            }
        }
        val tiles: @Composable (Modifier) -> Unit = { m ->
            Column(m, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                MenuTile(
                    Icons.Rounded.PlayArrow, "Resume", Modifier.fillMaxWidth().focusRequester(focus),
                    container = MaterialTheme.colorScheme.primary, content = Color.White, tall = true,
                    onClick = actions.onResume,
                )
                if (state.canEnhance) {
                    // The app of its own is always in 3D. The button is there only when something is wrong.
                    if (!BuildConfig.STANDALONE || !state.enhanced || GraphicsPack.status != GraphicsPack.Status.Installed || !GraphicsPack.hasBattles)
                        EnhancedTile(state.enhanced, actions.onEnhanced)
                    if (GraphicsPack.status == GraphicsPack.Status.Installed && GraphicsPack.hasBattles) ModelsTile(actions)
                }
                else if (state.enhanceProblem.isNotEmpty()) {
                    Text(
                        "3D world isn't available. ${state.enhanceProblem}",
                        Modifier.padding(horizontal = 18.dp),
                        style = MaterialTheme.typography.bodyMedium, color = Color.White.copy(alpha = 0.7f),
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    MenuTile(Icons.Rounded.Save, "Save", Modifier.weight(1f)) { state.page = OverlayState.Page.Save }
                    MenuTile(Icons.Rounded.Download, "Load", Modifier.weight(1f)) { state.page = OverlayState.Page.Load }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    MenuTile(
                        Icons.Rounded.FastForward, if (state.fastForward) "Fast ON" else "Fast-forward", Modifier.weight(1f),
                        container = if (state.fastForward) Palette.Sun else MaterialTheme.colorScheme.surface,
                        content = if (state.fastForward) Palette.Ink else MaterialTheme.colorScheme.onSurface,
                        onClick = actions.onToggleFastForward,
                    )
                    MenuTile(Icons.Rounded.Settings, "Settings", Modifier.weight(1f)) { state.page = OverlayState.Page.Settings }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    MenuTile(Icons.Rounded.RestartAlt, "Restart", Modifier.weight(1f)) { confirmReset = true }
                    MenuTile(Icons.Rounded.Home, if (BuildConfig.STANDALONE) "Game files" else "Library", Modifier.weight(1f), onClick = actions.onExit)
                }
            }
        }

        if (landscape) {
            Row(Modifier.widthIn(max = 920.dp), verticalAlignment = Alignment.CenterVertically) {
                info(Modifier.weight(1f))
                Spacer(Modifier.width(28.dp))
                tiles(Modifier.weight(1f))
            }
        } else {
            Column(Modifier.widthIn(max = 520.dp).verticalScroll(rememberScrollState())) {
                info(Modifier.fillMaxWidth())
                Spacer(Modifier.height(20.dp))
                tiles(Modifier.fillMaxWidth())
            }
        }
    }

    if (confirmReset) {
        AlertDialog(
            onDismissRequest = { confirmReset = false },
            title = { Text("Restart the game?") },
            text = { Text("Anything you haven't saved will be lost.") },
            confirmButton = { TextButton(onClick = { confirmReset = false; actions.onReset() }) { Text("Restart") } },
            dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("Cancel") } },
            shape = RoundedCornerShape(28.dp),
        )
    }
}

/** "3D world": downloads the graphics once, then switches between 3D and the original picture. */
@Composable
private fun EnhancedTile(on: Boolean, onClick: () -> Unit) {
    val status = GraphicsPack.status
    val shape = RoundedCornerShape(24.dp)
    val active = on && status == GraphicsPack.Status.Installed
    val container = if (active) Palette.Mint else MaterialTheme.colorScheme.surface
    val content = if (active) Palette.Ink else MaterialTheme.colorScheme.onSurface
    fun mb(bytes: Long) = (bytes / 1_000_000).toString()
    val (title, detail) = when (status) {
        GraphicsPack.Status.Installed -> if (on && !GraphicsPack.hasBattles)
            "Add 3D battles" to "${mb(GraphicsPack.downloadSize)} MB download. Wi-Fi is best."
        else (if (on) "3D world ON" else "3D world OFF") to "Tap to switch"
        GraphicsPack.Status.Missing -> "Get the 3D world" to "${mb(GraphicsPack.downloadSize)} MB download. Wi-Fi is best."
        is GraphicsPack.Status.Downloading ->
            "Downloading ${mb(status.done)} of ${mb(status.total)} MB" to "You can keep playing. Tap to pause."
        is GraphicsPack.Status.Unpacking -> "Installing..." to "Step ${status.done + 1} of ${status.total}"
        is GraphicsPack.Status.Failed -> "3D world: try again" to status.reason
    }
    Column(
        Modifier
            .fillMaxWidth()
            .bouncyClick(shape, onClick = onClick)
            .background(container, shape)
            .padding(horizontal = 18.dp, vertical = 14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.Terrain, null, tint = content, modifier = Modifier.size(24.dp))
            Spacer(Modifier.width(12.dp))
            Column {
                Text(title, color = content, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(detail, color = content.copy(alpha = 0.75f), style = MaterialTheme.typography.bodySmall)
            }
        }
        if (status is GraphicsPack.Status.Downloading) {
            Spacer(Modifier.height(10.dp))
            LinearProgressIndicator(
                progress = { if (status.total > 0) status.done.toFloat() / status.total else 0f },
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

/** The player's own models for battles. */
@Composable
private fun ModelsTile(actions: OverlayActions) {
    var open by remember { mutableStateOf(false) }
    val status = ModelImport.status
    val shape = RoundedCornerShape(24.dp)
    val content = MaterialTheme.colorScheme.onSurface
    val detail = when (status) {
        is ModelImport.Status.Working -> if (status.total > 0) "Importing ${status.done + 1} of ${status.total}" else "Reading the files..."
        else -> if (ModelImport.count > 0) "${ModelImport.count} of your own in use" else "Import your own .glb files or a .zip"
    }
    Row(
        Modifier
            .fillMaxWidth()
            .bouncyClick(shape, onClick = { open = true })
            .background(MaterialTheme.colorScheme.surface, shape)
            .padding(horizontal = 18.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Rounded.Pets, null, tint = content, modifier = Modifier.size(24.dp))
        Spacer(Modifier.width(12.dp))
        Column {
            Text("Pok\u00e9mon models", color = content, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(detail, color = content.copy(alpha = 0.75f), style = MaterialTheme.typography.bodySmall)
        }
    }
    if (open) {
        val busy = status is ModelImport.Status.Working
        AlertDialog(
            onDismissRequest = { open = false; ModelImport.dismiss() },
            title = { Text(if (status is ModelImport.Status.Finished) status.title else "Pok\u00e9mon models") },
            text = {
                Column {
                    when (status) {
                        is ModelImport.Status.Working -> {
                            Text(if (status.total > 0) "${status.name} (${status.done + 1} of ${status.total})" else "Reading the files...")
                            Spacer(Modifier.height(12.dp))
                            if (status.total > 0) LinearProgressIndicator(progress = { status.done.toFloat() / status.total }, modifier = Modifier.fillMaxWidth())
                            else LinearProgressIndicator(Modifier.fillMaxWidth())
                        }
                        is ModelImport.Status.Finished -> Text(status.detail)
                        ModelImport.Status.Idle -> Text(
                            "Choose .glb files, or a .zip with many of them. Folders inside are fine.\n\n" +
                                "Name each file after the Pok\u00e9mon or its Pok\u00e9dex number, such as Pikachu.glb or 25.glb. " +
                                "Put shiny ones in a folder called \u201cshiny\u201d.\n\n" +
                                "Use models you made or have permission to use. They stay on this phone.",
                        )
                    }
                    if (!busy && ModelImport.count > 0) {
                        Spacer(Modifier.height(8.dp))
                        TextButton(onClick = actions.onRemoveModels) { Text("Remove all ${ModelImport.count} imported") }
                    }
                }
            },
            confirmButton = {
                if (busy) TextButton(onClick = { ModelImport.cancel() }) { Text("Stop") }
                else TextButton(onClick = actions.onImportModels) { Text("Choose files") }
            },
            dismissButton = { TextButton(onClick = { open = false; ModelImport.dismiss() }) { Text("Close") } },
            shape = RoundedCornerShape(28.dp),
        )
    }
}

@Composable
private fun MenuTile(
    icon: ImageVector,
    label: String,
    modifier: Modifier = Modifier,
    container: Color = MaterialTheme.colorScheme.surface,
    content: Color = MaterialTheme.colorScheme.onSurface,
    tall: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(24.dp)
    Row(
        modifier
            .bouncyClick(shape, enabled = enabled, onClick = onClick)
            .background(if (enabled) container else container.copy(alpha = 0.5f), shape)
            .padding(horizontal = 18.dp, vertical = if (tall) 20.dp else 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = content, modifier = Modifier.size(if (tall) 30.dp else 24.dp))
        Spacer(Modifier.width(12.dp))
        Text(
            label,
            color = content,
            style = if (tall) MaterialTheme.typography.titleLarge else MaterialTheme.typography.titleMedium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// ----------------------------------------------------------------- slots page

@Composable
private fun SlotsPage(state: OverlayState, saving: Boolean, actions: OverlayActions) {
    var confirmOverwrite by remember { mutableStateOf<Int?>(null) }
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    Column(
        Modifier
            .fillMaxSize()
            .padding(
                start = 20.dp + insets.calculateLeftPadding(LayoutDirection.Ltr),
                end = 20.dp + insets.calculateRightPadding(LayoutDirection.Ltr),
                top = 16.dp + insets.calculateTopPadding(),
                bottom = 16.dp + insets.calculateBottomPadding(),
            ),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(
            Modifier.widthIn(max = 920.dp).fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            RoundIconButton(Icons.AutoMirrored.Rounded.ArrowBack, "Back") { state.page = OverlayState.Page.Main }
            Spacer(Modifier.width(14.dp))
            Column {
                Text(if (saving) "Save state" else "Load state", style = MaterialTheme.typography.headlineMedium, color = Color.White)
                Text(
                    if (saving) "Pick a slot to save your exact spot" else "Pick a slot to jump back in",
                    style = MaterialTheme.typography.bodyMedium,
                    color = Color.White.copy(alpha = 0.7f),
                )
            }
        }
        Spacer(Modifier.height(16.dp))
        LazyVerticalGrid(
            columns = GridCells.Adaptive(170.dp),
            modifier = Modifier.widthIn(max = 920.dp).fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            itemsIndexed(state.slots, key = { _, s -> s.slot }) { _, slot ->
                SlotCard(slot, enabled = saving || slot.exists) {
                    if (saving && slot.exists) confirmOverwrite = slot.slot
                    else if (saving) actions.onSaveSlot(slot.slot)
                    else actions.onLoadSlot(slot.slot)
                }
            }
        }
    }

    confirmOverwrite?.let { slot ->
        AlertDialog(
            onDismissRequest = { confirmOverwrite = null },
            title = { Text("Replace slot $slot?") },
            text = { Text("The state saved there will be overwritten.") },
            confirmButton = { TextButton(onClick = { confirmOverwrite = null; actions.onSaveSlot(slot) }) { Text("Replace") } },
            dismissButton = { TextButton(onClick = { confirmOverwrite = null }) { Text("Cancel") } },
            shape = RoundedCornerShape(28.dp),
        )
    }
}

@Composable
private fun SlotCard(slot: SlotInfo, enabled: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(22.dp)
    val thumb = rememberImageFile(slot.thumb.takeIf { slot.exists })
    Column(
        Modifier
            .bouncyClick(shape, enabled = enabled, onClick = onClick)
            .background(MaterialTheme.colorScheme.surface, shape)
            .padding(10.dp),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(3f / 2f)
                .background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(16.dp)),
            contentAlignment = Alignment.Center,
        ) {
            if (thumb != null) {
                PixelImage(thumb, Modifier.fillMaxSize().clipRounded(16.dp), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
            } else {
                Text(
                    if (slot.exists) "Saved" else "Empty",
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Text("Slot ${slot.slot}", style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurface)
        Text(
            if (slot.exists) formatAgo(slot.time) else "No save yet",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

// ---------------------------------------------------------------------- toast

@Composable
private fun Toast(state: OverlayState, modifier: Modifier) {
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(state.toastId) {
        if (state.toast != null) {
            visible = true
            delay(1800)
            visible = false
        }
    }
    AnimatedVisibility(
        visible,
        modifier = modifier.padding(WindowInsets.safeDrawing.asPaddingValues()).padding(bottom = 28.dp),
        enter = slideInVertically { it } + fadeIn(),
        exit = slideOutVertically { it } + fadeOut(),
    ) {
        Text(
            state.toast ?: "",
            modifier = Modifier
                .background(MaterialTheme.colorScheme.onBackground, RoundedCornerShape(50))
                .padding(horizontal = 22.dp, vertical = 12.dp),
            color = MaterialTheme.colorScheme.background,
            style = MaterialTheme.typography.labelLarge,
        )
    }
}

private fun Modifier.clipRounded(radius: Dp) = this.clip(RoundedCornerShape(radius))
