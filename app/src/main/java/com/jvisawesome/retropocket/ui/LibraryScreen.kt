package com.jvisawesome.retropocket.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.CloudDownload
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.ImageNotSupported
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.jvisawesome.retropocket.Game

private enum class Filter(val label: String) { All("All games"), Favorites("Favorites"), GBA("GBA"), GBC("Game Boy Color"), GB("Game Boy") }

/** Everything the library screen needs from the activity. */
class LibraryActions(
    val onPlay: (Game) -> Unit,
    val onAddGames: () -> Unit,
    val onOpenSettings: () -> Unit,
    val onToggleFavorite: (Game) -> Unit,
    val onChangeCover: (Game) -> Unit,
    val onResetCover: (Game) -> Unit,
    val onFindBoxArt: (Game) -> Unit,
    val onDelete: (Game) -> Unit,
)

@Composable
fun LibraryScreen(games: List<Game>, importing: Boolean, hasCustomCover: (Game) -> Boolean, actions: LibraryActions) {
    var filter by rememberSaveable { mutableStateOf(Filter.All) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var selected by remember { mutableStateOf<Game?>(null) }

    val recent = remember(games) { games.filter { it.lastPlayed > 0 }.sortedByDescending { it.lastPlayed } }
    val platforms = remember(games) { games.map { it.platform }.toSet() }
    val shown = remember(games, filter, query) {
        games.filter { g ->
            when (filter) {
                Filter.All -> true
                Filter.Favorites -> g.favorite
                else -> g.platform == filter.name
            } && (query.isBlank() || g.title.contains(query.trim(), ignoreCase = true))
        }
    }
    val wide = LocalConfiguration.current.screenWidthDp >= 600
    val insets = WindowInsets.safeDrawing.asPaddingValues()

    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        if (games.isEmpty()) {
            EmptyShelf(importing, actions.onAddGames, actions.onOpenSettings)
        } else {
            LazyVerticalGrid(
                columns = GridCells.Adaptive(if (wide) 170.dp else 140.dp),
                contentPadding = PaddingValues(
                    start = 20.dp + insets.calculateLeftPadding(LayoutDirection.Ltr),
                    end = 20.dp + insets.calculateRightPadding(LayoutDirection.Ltr),
                    top = 12.dp + insets.calculateTopPadding(),
                    bottom = 110.dp + insets.calculateBottomPadding(),
                ),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Header(
                        count = games.size,
                        searching = searching,
                        onSearch = { searching = !searching; if (!searching) query = "" },
                        onSettings = actions.onOpenSettings,
                    )
                }
                item(span = { GridItemSpan(maxLineSpan) }) {
                    AnimatedVisibility(searching, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
                        SearchField(query) { query = it }
                    }
                }
                if (importing) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        LinearProgressIndicator(Modifier.fillMaxWidth().height(6.dp), strokeCap = StrokeCap.Round)
                    }
                }
                if (recent.isNotEmpty() && query.isBlank() && filter == Filter.All) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        ContinueCard(recent.first(), wide, onPlay = { actions.onPlay(recent.first()) }, onMore = { selected = recent.first() })
                    }
                    if (recent.size > 1) {
                        item(span = { GridItemSpan(maxLineSpan) }) {
                            RecentRow(recent.drop(1).take(8), onPlay = actions.onPlay, onMore = { selected = it })
                        }
                    }
                }
                item(span = { GridItemSpan(maxLineSpan) }) {
                    FilterRow(
                        // System chips only show up once the library has more than one system.
                        options = if (platforms.size > 1) Filter.entries.filter { it.ordinal < 2 || it.name in platforms }
                                  else listOf(Filter.All, Filter.Favorites),
                        selected = filter,
                        onSelect = { filter = it },
                    )
                }
                items(shown, key = { it.id }) { game ->
                    GameTile(game, onClick = { actions.onPlay(game) }, onLongClick = { selected = game })
                }
                if (shown.isEmpty()) {
                    item(span = { GridItemSpan(maxLineSpan) }) {
                        Text(
                            if (filter == Filter.Favorites) "No favorites yet. Long-press a game to add one." else "No games match.",
                            modifier = Modifier.fillMaxWidth().padding(vertical = 32.dp),
                            textAlign = TextAlign.Center,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            style = MaterialTheme.typography.bodyLarge,
                        )
                    }
                }
            }
            PillButton(
                text = "Add games",
                icon = Icons.Rounded.Add,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .navigationBarsPadding()
                    .padding(end = 24.dp + insets.calculateRightPadding(LayoutDirection.Ltr), bottom = 24.dp),
                onClick = actions.onAddGames,
            )
        }
    }

    selected?.let { game ->
        GameSheet(
            game = game,
            hasCustomCover = hasCustomCover(game),
            onDismiss = { selected = null },
            actions = actions,
        )
    }
}

// --------------------------------------------------------------------- header

@Composable
private fun Header(count: Int, searching: Boolean, onSearch: () -> Unit, onSettings: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("Library", style = MaterialTheme.typography.displaySmall, color = MaterialTheme.colorScheme.onBackground)
            Text(
                if (count == 1) "1 game" else "$count games",
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        RoundIconButton(if (searching) Icons.Rounded.Close else Icons.Rounded.Search, "Search", onClick = onSearch)
        Spacer(Modifier.width(10.dp))
        RoundIconButton(Icons.Rounded.Settings, "Settings", onClick = onSettings)
    }
}

@Composable
private fun SearchField(query: String, onChange: (String) -> Unit) {
    TextField(
        value = query,
        onValueChange = onChange,
        modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
        placeholder = { Text("Search your games") },
        leadingIcon = { Icon(Icons.Rounded.Search, null) },
        singleLine = true,
        shape = RoundedCornerShape(50),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        colors = TextFieldDefaults.colors(
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
            focusedContainerColor = MaterialTheme.colorScheme.surface,
            unfocusedContainerColor = MaterialTheme.colorScheme.surface,
        ),
    )
}

// ------------------------------------------------------------ continue card

@Composable
private fun ContinueCard(game: Game, wide: Boolean, onPlay: () -> Unit, onMore: () -> Unit) {
    val shape = RoundedCornerShape(28.dp)
    val body: @Composable (Modifier) -> Unit = { m ->
        Column(m, verticalArrangement = Arrangement.Center) {
            Text(
                "CONTINUE PLAYING",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.primary,
            )
            Spacer(Modifier.height(4.dp))
            Text(
                game.title,
                style = MaterialTheme.typography.headlineSmall,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                color = MaterialTheme.colorScheme.onSurface,
            )
            Spacer(Modifier.height(6.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Timer, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.width(4.dp))
                Text(
                    "${formatPlaytime(game.playtimeMs)} · ${formatAgo(game.lastPlayed)}",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(Modifier.height(16.dp))
            PillButton("Resume", Icons.Rounded.PlayArrow, onClick = onPlay)
        }
    }
    Box(
        Modifier
            .fillMaxWidth()
            .bouncyClick(shape, onClick = onMore)
            .background(MaterialTheme.colorScheme.surface, shape)
            .padding(14.dp),
    ) {
        if (wide) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                GameCover(game.title, game.screenshot ?: game.cover, Modifier.weight(1.1f).aspectRatio(3f / 2f), pixelated = game.screenshot != null, corner = 20.dp)
                Spacer(Modifier.width(24.dp))
                body(Modifier.weight(1f))
            }
        } else {
            Column {
                GameCover(game.title, game.screenshot ?: game.cover, Modifier.fillMaxWidth().aspectRatio(3f / 2f), pixelated = game.screenshot != null, corner = 20.dp)
                Spacer(Modifier.height(16.dp))
                body(Modifier.padding(horizontal = 6.dp, vertical = 2.dp))
            }
        }
    }
}

@Composable
private fun RecentRow(games: List<Game>, onPlay: (Game) -> Unit, onMore: (Game) -> Unit) {
    Column {
        Text("Recently played", style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.onBackground)
        Spacer(Modifier.height(10.dp))
        LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            items(games, key = { it.id }) { g ->
                Column(Modifier.width(110.dp)) {
                    GameCover(
                        g.title, g.cover ?: g.screenshot,
                        Modifier
                            .fillMaxWidth()
                            .aspectRatio(1f)
                            .bouncyClick(RoundedCornerShape(16.dp)) { onPlay(g) },
                        pixelated = g.cover == null,
                        showTitle = false,
                        corner = 16.dp,
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(g.title, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        color = MaterialTheme.colorScheme.onBackground)
                }
            }
        }
    }
}

// ------------------------------------------------------------------- filters

@Composable
private fun FilterRow(options: List<Filter>, selected: Filter, onSelect: (Filter) -> Unit) {
    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(top = 4.dp)) {
        items(options) { f ->
            val on = f == selected
            Text(
                f.label,
                modifier = Modifier
                    .bouncyClick(RoundedCornerShape(50)) { onSelect(f) }
                    .background(
                        if (on) MaterialTheme.colorScheme.onBackground else MaterialTheme.colorScheme.surface,
                        RoundedCornerShape(50),
                    )
                    .padding(horizontal = 18.dp, vertical = 10.dp),
                color = if (on) MaterialTheme.colorScheme.background else MaterialTheme.colorScheme.onSurface,
                style = MaterialTheme.typography.labelLarge,
            )
        }
    }
}

// ---------------------------------------------------------------------- tile

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun GameTile(game: Game, onClick: () -> Unit, onLongClick: () -> Unit) {
    val tick = rememberTick()
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val focused by source.collectIsFocusedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.95f else if (focused) 1.04f else 1f,
        animationSpec = spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMedium),
        label = "tile",
    )
    Column(
        Modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .combinedClickable(
                interactionSource = source,
                indication = null,
                onClick = { tick(); onClick() },
                onLongClick = { tick(); onLongClick() },
            ),
    ) {
        Box {
            GameCover(
                game.title, game.cover ?: game.screenshot,
                Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f)
                    .then(if (focused) Modifier.border(3.dp, MaterialTheme.colorScheme.primary, RoundedCornerShape(20.dp)) else Modifier),
                pixelated = game.cover == null,
            )
            if (game.platform != "GBA") SystemBadge(game.platform, Modifier.align(Alignment.TopStart).padding(8.dp))
        }
        Spacer(Modifier.height(8.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                game.title,
                modifier = Modifier.weight(1f),
                style = MaterialTheme.typography.titleMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                color = MaterialTheme.colorScheme.onBackground,
            )
            if (game.favorite) {
                Icon(Icons.Rounded.Favorite, "Favorite", tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
            }
        }
        Text(
            if (game.lastPlayed > 0) formatAgo(game.lastPlayed) else "New",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

// --------------------------------------------------------------- game sheet

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun GameSheet(game: Game, hasCustomCover: Boolean, onDismiss: () -> Unit, actions: LibraryActions) {
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var confirmDelete by remember { mutableStateOf(false) }
    var favorite by remember(game.id) { mutableStateOf(game.favorite) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = state, containerColor = MaterialTheme.colorScheme.surface) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(bottom = 28.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                GameCover(game.title, game.cover ?: game.screenshot, Modifier.width(110.dp).aspectRatio(1f), pixelated = game.cover == null, showTitle = false, corner = 16.dp)
                Spacer(Modifier.width(16.dp))
                Column(Modifier.weight(1f)) {
                    Text(game.title, style = MaterialTheme.typography.titleLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(4.dp))
                    Text(formatPlaytime(game.playtimeMs), style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(formatAgo(game.lastPlayed), style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Spacer(Modifier.height(20.dp))
            PillButton("Play", Icons.Rounded.PlayArrow, Modifier.fillMaxWidth()) { onDismiss(); actions.onPlay(game) }
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                SheetAction(
                    if (favorite) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                    if (favorite) "Favorited" else "Favorite",
                    Modifier.weight(1f),
                    tint = if (favorite) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                ) { favorite = !favorite; actions.onToggleFavorite(game) }
                SheetAction(Icons.Rounded.CloudDownload, "Box art", Modifier.weight(1f)) { onDismiss(); actions.onFindBoxArt(game) }
                SheetAction(Icons.Rounded.Image, "Own image", Modifier.weight(1f)) { onDismiss(); actions.onChangeCover(game) }
                if (hasCustomCover) {
                    SheetAction(Icons.Rounded.ImageNotSupported, "Reset", Modifier.weight(1f)) { onDismiss(); actions.onResetCover(game) }
                }
                SheetAction(Icons.Rounded.Delete, "Remove", Modifier.weight(1f), tint = MaterialTheme.colorScheme.error) { confirmDelete = true }
            }
        }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Remove ${game.title}?") },
            text = { Text("Its save file, save states and cover will be deleted too.") },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; onDismiss(); actions.onDelete(game) }) {
                    Text("Remove", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Keep") } },
            shape = RoundedCornerShape(28.dp),
        )
    }
}

@Composable
private fun SheetAction(
    icon: ImageVector,
    label: String,
    modifier: Modifier = Modifier,
    tint: Color = MaterialTheme.colorScheme.onSurface,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(20.dp)
    Column(
        modifier
            .bouncyClick(shape, onClick = onClick)
            .background(MaterialTheme.colorScheme.surfaceVariant, shape)
            .padding(vertical = 14.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(icon, null, tint = tint, modifier = Modifier.size(26.dp))
        Spacer(Modifier.height(6.dp))
        Text(label, style = MaterialTheme.typography.labelMedium, color = tint, maxLines = 1)
    }
}

// --------------------------------------------------------------- empty state

@Composable
private fun EmptyShelf(importing: Boolean, onAdd: () -> Unit, onSettings: () -> Unit) {
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    Box(Modifier.fillMaxSize().padding(insets)) {
        RoundIconButton(
            Icons.Rounded.Settings, "Settings",
            Modifier.align(Alignment.TopEnd).padding(20.dp),
            onClick = onSettings,
        )
        Column(
            Modifier.align(Alignment.Center).padding(32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            HandheldDoodle(Modifier.size(150.dp))
            Spacer(Modifier.height(24.dp))
            Text("Your shelf is empty", style = MaterialTheme.typography.headlineMedium, textAlign = TextAlign.Center)
            Spacer(Modifier.height(8.dp))
            Text(
                "Add your .gba, .gbc, .gb or .zip files to start playing.\nOnly use games you own.",
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(24.dp))
            if (importing) {
                LinearProgressIndicator(Modifier.width(180.dp).height(6.dp), strokeCap = StrokeCap.Round)
            } else {
                PillButton("Add games", Icons.Rounded.Add, onClick = onAdd)
            }
        }
    }
}

/** A friendly little handheld, drawn in code. */
@Composable
private fun HandheldDoodle(modifier: Modifier) {
    val body = MaterialTheme.colorScheme.surface
    val line = MaterialTheme.colorScheme.onBackground
    val accent = MaterialTheme.colorScheme.primary
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        val stroke = Stroke(width = w * 0.035f)
        val bodySize = Size(w * 0.62f, h * 0.9f)
        val bodyTopLeft = Offset((w - bodySize.width) / 2, h * 0.05f)
        drawRoundRect(body, bodyTopLeft, bodySize, CornerRadius(w * 0.1f))
        drawRoundRect(line, bodyTopLeft, bodySize, CornerRadius(w * 0.1f), style = stroke)
        // screen
        val screenTL = Offset(bodyTopLeft.x + w * 0.07f, bodyTopLeft.y + h * 0.08f)
        val screenSize = Size(bodySize.width - w * 0.14f, h * 0.36f)
        drawRoundRect(accent.copy(alpha = 0.18f), screenTL, screenSize, CornerRadius(w * 0.04f))
        drawRoundRect(line, screenTL, screenSize, CornerRadius(w * 0.04f), style = stroke)
        // happy face on the screen
        val cx = screenTL.x + screenSize.width / 2
        val cy = screenTL.y + screenSize.height / 2
        drawCircle(line, w * 0.022f, Offset(cx - w * 0.07f, cy - h * 0.03f))
        drawCircle(line, w * 0.022f, Offset(cx + w * 0.07f, cy - h * 0.03f))
        drawArc(line, 20f, 140f, false, Offset(cx - w * 0.06f, cy - h * 0.02f), Size(w * 0.12f, h * 0.09f), style = stroke)
        // d-pad
        val dx = bodyTopLeft.x + w * 0.15f
        val dy = bodyTopLeft.y + h * 0.63f
        val arm = w * 0.045f
        drawRoundRect(line, Offset(dx - arm * 2.2f, dy - arm * 0.7f), Size(arm * 4.4f, arm * 1.4f), CornerRadius(arm * 0.4f))
        drawRoundRect(line, Offset(dx - arm * 0.7f, dy - arm * 2.2f), Size(arm * 1.4f, arm * 4.4f), CornerRadius(arm * 0.4f))
        // buttons
        val bx = bodyTopLeft.x + bodySize.width - w * 0.15f
        drawCircle(accent, w * 0.05f, Offset(bx, dy - h * 0.04f))
        drawCircle(accent, w * 0.05f, Offset(bx - w * 0.11f, dy + h * 0.03f))
    }
}

/** Small label on Game Boy and Game Boy Color games (GBA is the default, so it has none). */
@Composable
private fun SystemBadge(platform: String, modifier: Modifier = Modifier) {
    Text(
        platform,
        modifier = modifier
            .background(Palette.platform(platform), RoundedCornerShape(50))
            .padding(horizontal = 8.dp, vertical = 2.dp),
        color = Color.White,
        style = MaterialTheme.typography.labelSmall,
    )
}
