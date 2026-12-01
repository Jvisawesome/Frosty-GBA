package com.jvisawesome.retropocket.ui

import android.graphics.BitmapFactory
import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.abs

// ------------------------------------------------------------------ feedback

/** Light tick on tap, like a console menu. */
@Composable
fun rememberTick(): () -> Unit {
    val view = LocalView.current
    return remember(view) { { view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) } }
}

/**
 * Clickable that squishes slightly when pressed and springs back, and shows a
 * coral ring when focused with a controller or keyboard.
 */
@Composable
fun Modifier.bouncyClick(
    shape: androidx.compose.ui.graphics.Shape = RoundedCornerShape(20.dp),
    enabled: Boolean = true,
    onClick: () -> Unit,
): Modifier {
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    val focused by source.collectIsFocusedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) 0.94f else if (focused) 1.03f else 1f,
        animationSpec = spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMedium),
        label = "press",
    )
    val tick = rememberTick()
    return this
        .graphicsLayer { scaleX = scale; scaleY = scale }
        .then(if (focused) Modifier.border(3.dp, MaterialTheme.colorScheme.primary, shape) else Modifier)
        .clip(shape)
        .clickable(interactionSource = source, indication = null, enabled = enabled) {
            tick()
            onClick()
        }
}

// -------------------------------------------------------------------- images

/** Loads a PNG/JPG off the main thread; reloads when the file changes. */
@Composable
fun rememberImageFile(file: File?): ImageBitmap? {
    val key = file?.let { it.absolutePath + ":" + it.lastModified() }
    val image by produceState<ImageBitmap?>(initialValue = null, key) {
        value = if (file == null || !file.isFile) null else withContext(Dispatchers.IO) {
            runCatching { BitmapFactory.decodeFile(file.absolutePath)?.asImageBitmap() }.getOrNull()
        }
    }
    return image
}

/** Pixel-crisp image (no smoothing), for game screenshots. */
@Composable
fun PixelImage(bitmap: ImageBitmap, modifier: Modifier = Modifier, contentScale: ContentScale = ContentScale.Crop) {
    Image(
        bitmap = bitmap,
        contentDescription = null,
        modifier = modifier,
        contentScale = contentScale,
        filterQuality = FilterQuality.None,
    )
}

// -------------------------------------------------------------------- covers

private val coverPairs = listOf(
    Palette.Frost to Palette.FrostLight,
    Palette.Coral to Palette.Sun,
    Palette.Sky to Palette.Grape,
    Palette.Mint to Palette.Sky,
    Palette.Grape to Palette.Coral,
    Palette.Sun to Palette.Mint,
    Color(0xFF4C5BD4) to Palette.Sky,
)

/**
 * Game artwork: box art or a custom cover (smooth), or a screenshot (pixel-crisp),
 * otherwise a colorful generated tile with the game's name. Pictures that don't
 * match the tile's shape are shown whole over a soft, blurred copy of themselves.
 */
@Composable
fun GameCover(
    title: String,
    image: File?,
    modifier: Modifier = Modifier,
    pixelated: Boolean = false,
    showTitle: Boolean = true,
    corner: Dp = 20.dp,
) {
    val bitmap = rememberImageFile(image)
    Box(modifier.clip(RoundedCornerShape(corner))) {
        if (bitmap != null) {
            val quality = if (pixelated) FilterQuality.None else FilterQuality.Medium
            Image(
                bitmap, null,
                Modifier.matchParentSize().blur(18.dp),
                contentScale = ContentScale.Crop,
                alpha = 0.55f,
                filterQuality = FilterQuality.Low,
            )
            Image(
                bitmap, null,
                Modifier.matchParentSize(),
                contentScale = ContentScale.Fit,
                filterQuality = quality,
            )
        } else {
            GeneratedCover(title, showTitle)
        }
    }
}

@Composable
private fun BoxScope.GeneratedCover(title: String, showTitle: Boolean) {
    val (a, b) = coverPairs[abs(title.hashCode()) % coverPairs.size]
    Canvas(Modifier.matchParentSize()) {
        drawRect(Brush.linearGradient(listOf(a, b), start = Offset.Zero, end = Offset(size.width, size.height)))
        // Soft decorative bubbles.
        drawCircle(Color.White.copy(alpha = 0.16f), radius = size.minDimension * 0.55f, center = Offset(size.width * 0.95f, size.height * 0.05f))
        drawCircle(Color.White.copy(alpha = 0.10f), radius = size.minDimension * 0.35f, center = Offset(size.width * 0.1f, size.height * 1.0f))
        drawRoundRect(
            Color.White.copy(alpha = 0.12f),
            topLeft = Offset(size.width * 0.62f, size.height * 0.55f),
            size = Size(size.width * 0.22f, size.width * 0.22f),
            cornerRadius = CornerRadius(size.width * 0.06f),
        )
    }
    if (showTitle) {
        Text(
            text = title,
            modifier = Modifier.align(Alignment.BottomStart).padding(12.dp),
            color = Color.White,
            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Black, lineHeight = 19.sp),
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// ------------------------------------------------------------------- buttons

/** Round icon button with a soft surface, e.g. in headers. */
@Composable
fun RoundIconButton(
    icon: ImageVector,
    contentDescription: String,
    modifier: Modifier = Modifier,
    container: Color = MaterialTheme.colorScheme.surface,
    content: Color = MaterialTheme.colorScheme.onSurface,
    size: Dp = 48.dp,
    onClick: () -> Unit,
) {
    Box(
        modifier
            .size(size)
            .bouncyClick(CircleShape, onClick = onClick)
            .background(container, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription, tint = content, modifier = Modifier.size(size * 0.5f))
    }
}

/** Big pill button with an icon, the main action on a screen. */
@Composable
fun PillButton(
    text: String,
    icon: ImageVector?,
    modifier: Modifier = Modifier,
    container: Color = MaterialTheme.colorScheme.primary,
    content: Color = MaterialTheme.colorScheme.onPrimary,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    Box(
        modifier
            .bouncyClick(RoundedCornerShape(50), enabled = enabled, onClick = onClick)
            .background(if (enabled) container else container.copy(alpha = 0.4f), RoundedCornerShape(50))
            .padding(horizontal = 22.dp, vertical = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        androidx.compose.foundation.layout.Row(verticalAlignment = Alignment.CenterVertically) {
            if (icon != null) {
                Icon(icon, null, tint = content, modifier = Modifier.size(22.dp))
                androidx.compose.foundation.layout.Spacer(Modifier.size(8.dp))
            }
            Text(text, color = content, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center)
        }
    }
}

// ------------------------------------------------------------------ helpers

fun formatPlaytime(ms: Long): String {
    val minutes = ms / 60_000
    return when {
        minutes < 1 -> "Less than a minute"
        minutes < 60 -> "${minutes}m played"
        else -> "${minutes / 60}h ${minutes % 60}m played"
    }
}

fun formatAgo(time: Long, now: Long = System.currentTimeMillis()): String {
    if (time <= 0) return "Never played"
    val diff = (now - time).coerceAtLeast(0)
    val min = diff / 60_000
    val hours = min / 60
    val days = hours / 24
    return when {
        min < 1 -> "Just now"
        min < 60 -> "${min}m ago"
        hours < 24 -> "${hours}h ago"
        days == 1L -> "Yesterday"
        days < 7 -> "${days} days ago"
        else -> java.text.DateFormat.getDateInstance(java.text.DateFormat.MEDIUM).format(java.util.Date(time))
    }
}
