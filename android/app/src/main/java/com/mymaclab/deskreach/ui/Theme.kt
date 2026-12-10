package com.mymaclab.deskreach.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/** DeskReach's colours, the same as its icon: indigo, blue and cyan, on light grey or graphite. */
object Brand {
    val Indigo = Color(0xFF6A4DFF)
    val Blue = Color(0xFF3A6BF5)
    val Cyan = Color(0xFF16C3D9)
    val gradient = Brush.linearGradient(listOf(Indigo, Blue, Cyan))
    val Live = Color(0xFF3DE0A0) // the "on your Mac now" dot
}

private val Light = lightColorScheme(
    primary = Color(0xFF4A45E6), onPrimary = Color.White,
    primaryContainer = Color(0xFFE6E4FF), onPrimaryContainer = Color(0xFF221A8C),
    background = Color(0xFFF4F5FA), onBackground = Color(0xFF14161F),
    surface = Color.White, onSurface = Color(0xFF14161F),
    surfaceVariant = Color(0xFFECEEF6), onSurfaceVariant = Color(0xFF5A6074),
    outline = Color(0xFFD7DAE6), outlineVariant = Color(0xFFE6E8F0),
)

private val Dark = darkColorScheme(
    primary = Color(0xFF9C8CFF), onPrimary = Color(0xFF1B1366),
    primaryContainer = Color(0xFF2E2A6E), onPrimaryContainer = Color(0xFFE2DDFF),
    background = Color(0xFF0D0F15), onBackground = Color(0xFFF0F1F6),
    surface = Color(0xFF161922), onSurface = Color(0xFFF0F1F6),
    surfaceVariant = Color(0xFF1F2330), onSurfaceVariant = Color(0xFF9AA0B4),
    outline = Color(0xFF2E3343), outlineVariant = Color(0xFF242836),
)

private val Type = Typography().run {
    copy(
        headlineMedium = headlineMedium.copy(fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp),
        titleLarge = titleLarge.copy(fontWeight = FontWeight.SemiBold),
        titleMedium = titleMedium.copy(fontWeight = FontWeight.SemiBold),
        labelLarge = labelLarge.copy(fontWeight = FontWeight.SemiBold),
    )
}

@Composable
fun DeskReachTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) Dark else Light, typography = Type, content = content)
}

val Caption = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
