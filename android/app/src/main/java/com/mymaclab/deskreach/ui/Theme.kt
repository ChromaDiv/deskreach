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

/**
 * DeskReach's colours: Android on a Mac. Jade (Android's green, refined) is the one accent, used only where it
 * means something; graphite and aluminium are the Mac's materials. The same as the icons and the Mac app.
 */
object Brand {
    val Jade = Color(0xFF17C98B)
    val OnJade = Color(0xFF052A1C)
    val Graphite = Color(0xFF22252C)
    val card = Brush.verticalGradient(listOf(Color(0xFF2C3038), Color(0xFF1A1C21))) // the status card: graphite, lit from above
    val Aluminium = Color(0xFFDDE0E6)
}

private val Light = lightColorScheme(
    primary = Color(0xFF0B8F62), onPrimary = Color.White,
    primaryContainer = Color(0xFFD3F4E6), onPrimaryContainer = Color(0xFF053524),
    // Material's defaults for these are purple; DeskReach keeps everything in jade and neutrals.
    secondary = Color(0xFF3F6B5B), onSecondary = Color.White,
    secondaryContainer = Color(0xFFD9F0E6), onSecondaryContainer = Color(0xFF07301F),
    tertiary = Color(0xFF3F6B5B), tertiaryContainer = Color(0xFFD9F0E6), onTertiaryContainer = Color(0xFF07301F),
    background = Color(0xFFF3F4F6), onBackground = Color(0xFF15171B),
    surface = Color.White, onSurface = Color(0xFF15171B),
    surfaceVariant = Color(0xFFECEDF0), onSurfaceVariant = Color(0xFF5C616B),
    outline = Color(0xFFD5D8DE), outlineVariant = Color(0xFFE5E7EB),
)

private val Dark = darkColorScheme(
    primary = Color(0xFF3DDBA0), onPrimary = Color(0xFF00382A),
    primaryContainer = Color(0xFF0F3A2C), onPrimaryContainer = Color(0xFFBDF3DC),
    secondary = Color(0xFFA5CFBE), onSecondary = Color(0xFF0D3326),
    secondaryContainer = Color(0xFF1C3A2F), onSecondaryContainer = Color(0xFFC3EEDB),
    tertiary = Color(0xFFA5CFBE), tertiaryContainer = Color(0xFF1C3A2F), onTertiaryContainer = Color(0xFFC3EEDB),
    background = Color(0xFF0E0F12), onBackground = Color(0xFFF1F2F4),
    surface = Color(0xFF17191D), onSurface = Color(0xFFF1F2F4),
    surfaceVariant = Color(0xFF202329), onSurfaceVariant = Color(0xFF9DA2AC),
    outline = Color(0xFF2D3138), outlineVariant = Color(0xFF24272D),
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
