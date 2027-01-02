package com.jvisawesome.retropocket.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.combinedClickable
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.TextButton
import androidx.compose.runtime.produceState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import com.jvisawesome.retropocket.BuildConfig
import com.jvisawesome.retropocket.DeltaSkinPack
import com.jvisawesome.retropocket.DeltaSkins
import com.jvisawesome.retropocket.SkinSystem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AspectRatio
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.BlurOn
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Contrast
import androidx.compose.material.icons.rounded.FastForward
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Memory
import androidx.compose.material.icons.rounded.Opacity
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.Speed
import androidx.compose.material.icons.rounded.AcUnit
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Vibration
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material.icons.rounded.Waves
import androidx.compose.material.icons.rounded.FontDownload
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.jvisawesome.retropocket.Settings
import com.jvisawesome.retropocket.Skins
import kotlin.math.roundToInt

/**
 * Settings, shared by the library (full list) and the in-game pause menu
 * (without the System section). Every change is saved immediately.
 */
@Composable
fun SettingsScreen(
    settings: Settings,
    inGame: Boolean,
    biosInstalled: Boolean,
    onImportBios: () -> Unit,
    onChanged: () -> Unit,
    onBack: () -> Unit,
    background: Color = MaterialTheme.colorScheme.background,
) {
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    Box(Modifier.fillMaxSize().background(background)) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(
                    start = 20.dp + insets.calculateLeftPadding(LayoutDirection.Ltr),
                    end = 20.dp + insets.calculateRightPadding(LayoutDirection.Ltr),
                    top = 12.dp + insets.calculateTopPadding(),
                    bottom = 32.dp + insets.calculateBottomPadding(),
                ),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 640.dp).fillMaxWidth()) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 8.dp, bottom = 12.dp)) {
                    RoundIconButton(Icons.AutoMirrored.Rounded.ArrowBack, "Back", onClick = onBack)
                    Spacer(Modifier.width(14.dp))
                    Text("Settings", style = MaterialTheme.typography.headlineLarge, color = MaterialTheme.colorScheme.onBackground)
                }
                SettingsBody(settings, inGame, biosInstalled, onImportBios, onChanged)
            }
        }
    }
}

@Composable
private fun SettingsBody(
    s: Settings,
    inGame: Boolean,
    biosInstalled: Boolean,
    onImportBios: () -> Unit,
    onChanged: () -> Unit,
) {
    // Local state mirrors the stored values so the UI redraws on change.
    var filter by remember { mutableIntStateOf(s.filter) }
    var integer by remember { mutableStateOf(s.integerScale) }
    var blend by remember { mutableStateOf(s.frameBlend) }
    var color by remember { mutableStateOf(s.colorCorrect) }
    var fps by remember { mutableStateOf(s.showFps) }
    var idle by remember { mutableIntStateOf(Settings.IDLE_VALUES.indexOf(s.idleOptimization).coerceAtLeast(0)) }
    var skip by remember { mutableIntStateOf(s.frameskip) }
    var ff by remember { mutableIntStateOf(Settings.FF_VALUES.indexOfFirst { it == s.fastForwardSpeed }.coerceAtLeast(0)) }
    var volume by remember { mutableFloatStateOf(s.volume.toFloat()) }
    var lowPass by remember { mutableStateOf(s.lowPassFilter) }
    var opacity by remember { mutableFloatStateOf(s.controlsOpacity.toFloat()) }
    var haptics by remember { mutableStateOf(s.haptics) }
    var autoHide by remember { mutableStateOf(s.autoHideControls) }
    var swap by remember { mutableStateOf(s.swapFaceButtons) }
    var skipBios by remember { mutableStateOf(s.skipBiosIntro) }
    var skin by remember { mutableStateOf(s.skin) }
    var skinGbc by remember { mutableStateOf(s.skinGbc) }
    var skinTab by remember { mutableIntStateOf(0) }

    Section("Handheld skin", Palette.Frost) {
        if (!BuildConfig.STANDALONE) ChoiceRow(Icons.Rounded.Palette, "Skin for", listOf("GBA games", "Game Boy games"), skinTab) { skinTab = it }
        if (skinTab == 0) {
            SkinPicker(skin, SkinSystem.GBA) { skin = it; s.skin = it; onChanged() }
        } else {
            SkinPicker(skinGbc, SkinSystem.GBC) { skinGbc = it; s.skinGbc = it; onChanged() }
        }
        Hint("The shell drawn around the game while you play. Import .deltaskin files to use Delta skins; long-press an imported skin to remove it.")
    }

    Section("Display", Palette.Grape) {
        ChoiceRow(Icons.Rounded.Palette, "Screen filter", listOf("Pixel", "Smooth", "Sharp"), filter) {
            filter = it; s.filter = it; onChanged()
        }
        Hint("Sharp keeps pixels crisp without uneven sizes. Recommended.")
        ToggleRow(Icons.Rounded.AspectRatio, "Integer scaling", "Every pixel the same size, with borders", integer) {
            integer = it; s.integerScale = it; onChanged()
        }
        ToggleRow(Icons.Rounded.BlurOn, "Frame blending", "Smooths flicker effects some games use", blend) {
            blend = it; s.frameBlend = it; onChanged()
        }
        ToggleRow(Icons.Rounded.Contrast, "Original screen colors", "Softer colors like the original LCD", color) {
            color = it; s.colorCorrect = it; onChanged()
        }
        ToggleRow(Icons.Rounded.Speed, "Show FPS", null, fps) { fps = it; s.showFps = it; onChanged() }
    }

    Section("Performance", Palette.Sun) {
        if (!BuildConfig.STANDALONE) ChoiceRow(Icons.Rounded.Bolt, "Idle loop removal", listOf("Known", "Detect", "Off"), idle) {
            idle = it; s.idleOptimization = Settings.IDLE_VALUES[it]; onChanged()
        }
        if (!BuildConfig.STANDALONE) Hint("Skips wasted work while games wait. \"Off\" is the most accurate.")
        if (!BuildConfig.STANDALONE) ChoiceRow(Icons.Rounded.SkipNext, "Frameskip", listOf("Off", "1", "2", "3"), skip) {
            skip = it; s.frameskip = it; onChanged()
        }
        ChoiceRow(Icons.Rounded.FastForward, "Fast-forward speed", Settings.FF_LABELS.map { if (it == "Unlimited") "Max" else it }, ff) {
            ff = it; s.fastForwardSpeed = Settings.FF_VALUES[it]; onChanged()
        }
    }

    Section("Sound", Palette.Mint) {
        SliderRow(Icons.Rounded.GraphicEq, "Volume", volume, 0f..100f, "${volume.roundToInt()}%") {
            volume = it; s.volume = it.roundToInt(); onChanged()
        }
        ToggleRow(Icons.Rounded.Waves, "Soft sound", "Low-pass filter for gentler highs", lowPass) {
            lowPass = it; s.lowPassFilter = it; onChanged()
        }
    }

    Section("Controls", Palette.Sky) {
        SliderRow(Icons.Rounded.Opacity, "Floating button opacity", opacity, 10f..100f, "${opacity.roundToInt()}%") {
            opacity = it; s.controlsOpacity = it.roundToInt(); onChanged()
        }
        ToggleRow(Icons.Rounded.Vibration, "Vibrate on press", null, haptics) {
            haptics = it; s.haptics = it; onChanged()
        }
        ToggleRow(Icons.Rounded.VisibilityOff, "Hide buttons with a controller", "Touch the screen to bring them back", autoHide) {
            autoHide = it; s.autoHideControls = it; onChanged()
        }
        ToggleRow(Icons.Rounded.SwapHoriz, "Controller A/B by label", "Off: by position (right = A, bottom = B)", swap) {
            swap = it; s.swapFaceButtons = it; onChanged()
        }
    }

    if (!inGame) {
        Section("System", Palette.Frost) {
            ActionRow(
                Icons.Rounded.Memory, "GBA BIOS",
                if (biosInstalled) "Installed" else "Optional. A built-in replacement is used.",
                onImportBios,
            )
            ToggleRow(Icons.Rounded.Tune, "Skip BIOS intro", "Only applies with a real BIOS", skipBios) {
                skipBios = it; s.skipBiosIntro = it; onChanged()
            }
        }
        Section("About", Palette.InkSoft) {
            InfoRow(Icons.Rounded.AcUnit, "Frosty GBA", "Version 1.1")
            InfoRow(Icons.Rounded.Info, "Powered by mGBA", "© Vicki Pfau and contributors, MPL 2.0")
            InfoRow(Icons.Rounded.FontDownload, "Nunito font", "SIL Open Font License")
        }
    }
}

// --------------------------------------------------------------------- pieces

@Composable
private fun Section(title: String, accent: Color, content: @Composable ColumnScope.() -> Unit) {
    Spacer(Modifier.height(14.dp))
    Text(
        title.uppercase(),
        style = MaterialTheme.typography.labelSmall,
        color = accent,
        modifier = Modifier.padding(start = 8.dp, bottom = 8.dp),
    )
    Column(
        Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.surface, RoundedCornerShape(26.dp))
            .padding(vertical = 6.dp),
        content = content,
    )
}

@Composable
private fun RowIcon(icon: ImageVector) {
    Box(
        Modifier.size(38.dp).background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(12.dp)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, null, Modifier.size(22.dp), tint = MaterialTheme.colorScheme.onSurface)
    }
}

@Composable
private fun RowTexts(title: String, subtitle: String?, modifier: Modifier) {
    Column(modifier) {
        Text(title, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurface)
        if (subtitle != null) {
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun ToggleRow(icon: ImageVector, title: String, subtitle: String?, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .bouncyClick(RoundedCornerShape(20.dp)) { onChange(!checked) }
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowIcon(icon)
        Spacer(Modifier.width(14.dp))
        RowTexts(title, subtitle, Modifier.weight(1f))
        Spacer(Modifier.width(10.dp))
        Switch(
            checked = checked,
            onCheckedChange = null,   // the whole row handles the tap
            colors = SwitchDefaults.colors(checkedTrackColor = MaterialTheme.colorScheme.primary),
        )
    }
}

@Composable
private fun ChoiceRow(icon: ImageVector, title: String, options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            RowIcon(icon)
            Spacer(Modifier.width(14.dp))
            RowTexts(title, null, Modifier.weight(1f))
        }
        Spacer(Modifier.height(10.dp))
        Row(
            Modifier
                .fillMaxWidth()
                .background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(50))
                .padding(4.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            options.forEachIndexed { i, label ->
                val on = i == selected
                Box(
                    Modifier
                        .weight(1f)
                        .bouncyClick(RoundedCornerShape(50)) { onSelect(i) }
                        .background(if (on) MaterialTheme.colorScheme.primary else Color.Transparent, RoundedCornerShape(50))
                        .padding(vertical = 10.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        label,
                        style = MaterialTheme.typography.labelLarge,
                        color = if (on) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

@Composable
private fun SliderRow(
    icon: ImageVector,
    title: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    label: String,
    onChange: (Float) -> Unit,
) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            RowIcon(icon)
            Spacer(Modifier.width(14.dp))
            RowTexts(title, null, Modifier.weight(1f))
            Text(label, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
        }
        Slider(
            value = value,
            onValueChange = onChange,
            valueRange = range,
            colors = SliderDefaults.colors(
                thumbColor = MaterialTheme.colorScheme.primary,
                activeTrackColor = MaterialTheme.colorScheme.primary,
                inactiveTrackColor = MaterialTheme.colorScheme.surfaceVariant,
            ),
        )
    }
}

@Composable
private fun ActionRow(icon: ImageVector, title: String, subtitle: String?, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .bouncyClick(RoundedCornerShape(20.dp), onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowIcon(icon)
        Spacer(Modifier.width(14.dp))
        RowTexts(title, subtitle, Modifier.weight(1f))
        Icon(Icons.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun InfoRow(icon: ImageVector, title: String, subtitle: String?) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowIcon(icon)
        Spacer(Modifier.width(14.dp))
        RowTexts(title, subtitle, Modifier.weight(1f))
    }
}

@Composable
private fun Hint(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(start = 66.dp, end = 14.dp, bottom = 6.dp),
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SkinPicker(selected: String, system: SkinSystem, onSelect: (String) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var version by remember { mutableIntStateOf(0) }
    var importing by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var toDelete by remember { mutableStateOf<DeltaSkinPack?>(null) }
    // Imported skins show in both tabs: GBA and Game Boy skins work for either kind of game.
    val imported = remember(version, system) { DeltaSkins.list(context) }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        importing = true
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { DeltaSkins.import(context, uri) } }
            importing = false
            result.onSuccess { pack ->
                version++
                onSelect(DeltaSkins.ID_PREFIX + pack.id)
                message = "Added \"${pack.name}\""
            }.onFailure { message = it.message ?: "Couldn't import that skin" }
        }
    }

    Row(
        Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Import tile
        SkinTile("Import", selected = false, onClick = { if (!importing) picker.launch(arrayOf("*/*")) }) {
            if (importing) {
                CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 3.dp)
            } else {
                Icon(Icons.Rounded.Add, "Import .deltaskin", tint = MaterialTheme.colorScheme.primary)
            }
        }
        imported.forEach { pack ->
            val id = DeltaSkins.ID_PREFIX + pack.id
            SkinTile(pack.name, selected = id == selected, onClick = { onSelect(id) }, onLongClick = { toDelete = pack }) {
                DeltaThumb(pack)
            }
        }
        Skins.all.forEach { skin ->
            SkinTile(skin.name, selected = skin.id == selected, onClick = { onSelect(skin.id) },
                background = if (skin.transparent) MaterialTheme.colorScheme.surfaceVariant else Color(skin.body)) {
                // Mini preview: a screen with two buttons.
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(7.dp).background(Color(skin.button), RoundedCornerShape(2.dp)))
                    Spacer(Modifier.width(5.dp))
                    Box(
                        Modifier.size(width = 30.dp, height = 20.dp)
                            .background(if (skin.transparent) Color(0xFF0E2A47) else Color(skin.bezel), RoundedCornerShape(4.dp))
                    )
                    Spacer(Modifier.width(5.dp))
                    Box(Modifier.size(8.dp).background(Color(skin.button), RoundedCornerShape(50)))
                }
            }
        }
    }
    message?.let {
        Text(
            it,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.primary,
            modifier = Modifier.padding(start = 16.dp, end = 14.dp, bottom = 4.dp),
        )
    }

    toDelete?.let { pack ->
        AlertDialog(
            onDismissRequest = { toDelete = null },
            title = { Text("Remove \"${pack.name}\"?") },
            text = { Text("The skin will be deleted from Frosty GBA. You can import it again later.") },
            confirmButton = {
                TextButton(onClick = {
                    val id = DeltaSkins.ID_PREFIX + pack.id
                    DeltaSkins.delete(context, pack)
                    if (selected == id) onSelect("frost")
                    toDelete = null
                    version++
                }) { Text("Remove", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { toDelete = null }) { Text("Keep") } },
            shape = RoundedCornerShape(28.dp),
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SkinTile(
    name: String,
    selected: Boolean,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null,
    background: Color = MaterialTheme.colorScheme.surfaceVariant,
    content: @Composable () -> Unit,
) {
    val tick = rememberTick()
    val shape = RoundedCornerShape(18.dp)
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.width(78.dp)) {
        Box(
            Modifier
                .size(width = 74.dp, height = 50.dp)
                .clip(shape)
                .combinedClickable(
                    onClick = { tick(); onClick() },
                    onLongClick = onLongClick?.let { cb -> { tick(); cb() } },
                )
                .border(
                    if (selected) 3.dp else 1.dp,
                    if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
                    shape,
                )
                .background(background, shape),
            contentAlignment = Alignment.Center,
        ) { content() }
        Spacer(Modifier.height(6.dp))
        Text(
            name,
            style = MaterialTheme.typography.labelMedium,
            color = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Small preview of an imported skin's artwork (rendered off the main thread). */
@Composable
private fun DeltaThumb(pack: DeltaSkinPack) {
    val bmp by produceState<ImageBitmap?>(null, pack.dir.absolutePath) {
        value = withContext(Dispatchers.IO) {
            runCatching {
                val l = pack.layouts.firstOrNull { it.portrait } ?: pack.layouts.first()
                val h = 140
                val w = (h * l.aspect).toInt().coerceAtLeast(1)
                if (l.isPdf) {
                    ParcelFileDescriptor.open(l.asset, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                        PdfRenderer(fd).use { pdf ->
                            pdf.openPage(0).use { page ->
                                Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also {
                                    page.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                }
                            }
                        }
                    }
                } else {
                    val opts = BitmapFactory.Options().apply { inSampleSize = 4 }
                    BitmapFactory.decodeFile(l.asset.absolutePath, opts)
                }?.asImageBitmap()
            }.getOrNull()
        }
    }
    val image = bmp
    if (image != null) {
        Image(image, null, Modifier.fillMaxSize().padding(3.dp), contentScale = ContentScale.Fit)
    } else {
        Icon(Icons.Rounded.Palette, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
