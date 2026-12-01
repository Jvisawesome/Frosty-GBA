package com.jvisawesome.retropocket.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.jvisawesome.retropocket.R

/** Brand colors. An icy blue accent on soft, cool neutrals: friendly, bright, readable. */
object Palette {
    val Frost = Color(0xFF2F9BE0)
    val FrostLight = Color(0xFF9FD8F5)
    val Coral = Color(0xFFFF5A4E)
    val CoralDark = Color(0xFFE2443A)
    val Sky = Color(0xFF3FA9F5)
    val Sun = Color(0xFFFFC23D)
    val Mint = Color(0xFF2ECC9A)
    val Grape = Color(0xFF8E6CF0)

    val LightBg = Color(0xFFEFF4F9)
    val LightSurface = Color(0xFFFFFFFF)
    val LightSurfaceVariant = Color(0xFFE6E8EF)
    val Ink = Color(0xFF1E2230)
    val InkSoft = Color(0xFF6A7084)

    val DarkBg = Color(0xFF0F1722)
    val DarkSurface = Color(0xFF18222F)
    val DarkSurfaceVariant = Color(0xFF243142)
    val Paper = Color(0xFFF1F2F6)
    val PaperSoft = Color(0xFFA2A7B8)

    /** Platform badge colors. */
    fun platform(p: String): Color = when (p) {
        "GBA" -> Grape
        "GBC" -> Mint
        else -> Sky
    }
}

val Nunito = FontFamily(
    Font(R.font.nunito_regular, FontWeight.Normal),
    Font(R.font.nunito_semibold, FontWeight.SemiBold),
    Font(R.font.nunito_bold, FontWeight.Bold),
    Font(R.font.nunito_extrabold, FontWeight.ExtraBold),
    Font(R.font.nunito_black, FontWeight.Black),
)

private fun style(size: Int, weight: FontWeight, line: Int = (size * 1.3f).toInt(), spacing: Float = 0f) =
    TextStyle(fontFamily = Nunito, fontWeight = weight, fontSize = size.sp, lineHeight = line.sp, letterSpacing = spacing.sp)

private val AppTypography = Typography(
    displaySmall = style(34, FontWeight.Black),
    headlineLarge = style(30, FontWeight.Black),
    headlineMedium = style(26, FontWeight.ExtraBold),
    headlineSmall = style(22, FontWeight.ExtraBold),
    titleLarge = style(20, FontWeight.ExtraBold),
    titleMedium = style(16, FontWeight.Bold),
    titleSmall = style(14, FontWeight.Bold),
    bodyLarge = style(16, FontWeight.SemiBold),
    bodyMedium = style(14, FontWeight.SemiBold),
    bodySmall = style(12, FontWeight.SemiBold),
    labelLarge = style(15, FontWeight.ExtraBold, spacing = 0.2f),
    labelMedium = style(12, FontWeight.Bold, spacing = 0.3f),
    labelSmall = style(11, FontWeight.ExtraBold, spacing = 0.6f),
)

private val AppShapes = Shapes(
    extraSmall = RoundedCornerShape(10.dp),
    small = RoundedCornerShape(14.dp),
    medium = RoundedCornerShape(20.dp),
    large = RoundedCornerShape(26.dp),
    extraLarge = RoundedCornerShape(32.dp),
)

private val Light = lightColorScheme(
    primary = Palette.Frost,
    onPrimary = Color.White,
    primaryContainer = Color(0xFFD9F0FF),
    onPrimaryContainer = Color(0xFF0E2A47),
    secondary = Palette.Coral,
    onSecondary = Color.White,
    tertiary = Palette.Sun,
    background = Palette.LightBg,
    onBackground = Palette.Ink,
    surface = Palette.LightSurface,
    onSurface = Palette.Ink,
    surfaceVariant = Palette.LightSurfaceVariant,
    onSurfaceVariant = Palette.InkSoft,
    surfaceContainerLowest = Color.White,
    surfaceContainerLow = Color(0xFFF8F9FB),
    surfaceContainer = Color.White,
    surfaceContainerHigh = Color.White,
    surfaceContainerHighest = Palette.LightSurfaceVariant,
    outline = Color(0xFFCDD1DC),
    outlineVariant = Color(0xFFE2E5EC),
)

private val Dark = darkColorScheme(
    primary = Color(0xFF4DB3F0),
    onPrimary = Color(0xFF06223A),
    primaryContainer = Color(0xFF16405F),
    onPrimaryContainer = Color(0xFFD9F0FF),
    secondary = Palette.Coral,
    onSecondary = Color.White,
    tertiary = Palette.Sun,
    background = Palette.DarkBg,
    onBackground = Palette.Paper,
    surface = Palette.DarkSurface,
    onSurface = Palette.Paper,
    surfaceVariant = Palette.DarkSurfaceVariant,
    onSurfaceVariant = Palette.PaperSoft,
    surfaceContainerLowest = Palette.DarkBg,
    surfaceContainerLow = Color(0xFF1A1D25),
    surfaceContainer = Palette.DarkSurface,
    surfaceContainerHigh = Color(0xFF252833),
    surfaceContainerHighest = Palette.DarkSurfaceVariant,
    outline = Color(0xFF3C4150),
    outlineVariant = Color(0xFF2F3340),
)

@Composable
fun FrostyTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = if (dark) Dark else Light,
        typography = AppTypography,
        shapes = AppShapes,
        content = content,
    )
}
