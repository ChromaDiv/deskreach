package com.mymaclab.deskreach.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mymaclab.deskreach.PhoneStatus
import com.mymaclab.deskreach.SettingsShortcut

/**
 * The phone's companion screen. Its one job: get this phone onto the Mac, and show that it's there.
 * Everything on it is live (re-read every second while it's open).
 */
@Composable
fun Home(status: PhoneStatus) {
    val c = LocalContext.current
    Column(
        Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .windowInsetsPadding(WindowInsets.systemBars) // outside the scroll, so content never runs under the status bar
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 12.dp),
    ) {
        Header()
        Spacer(Modifier.height(20.dp))
        Hero(status)

        if (status.connectedBefore) {
            Section("Setup", "Done. This phone has connected to your Mac before.")
            Card {
                Step(1, "Developer options and USB debugging", "On, since your Mac has connected.", done = true)
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Step(2, "Wireless debugging", "Optional: for Wi-Fi with no cable at all.", done = false,
                    action = "Open") { SettingsShortcut.wirelessDebugging(c) }
            }
        } else {
            // Android doesn't let apps see whether these switches are on, so the steps say what to do and open
            // the exact switch; the screen moves on by itself once a Mac connects.
            Section("Get connected", "Two switches in Settings, once.")
            Card {
                Step(1, "Developer options", "In About phone, tap Build number 7 times.", done = false,
                    action = "Open") { SettingsShortcut.buildNumber(c) }
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Step(2, "USB debugging", "Turn it on, then plug this phone into your Mac.", done = false,
                    action = "Open") { SettingsShortcut.usbDebugging(c) }
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Step(3, "Wireless debugging", "Optional: for Wi-Fi with no cable at all.", done = false,
                    action = "Open") { SettingsShortcut.wirelessDebugging(c) }
            }
        }

        Section("On your Mac", null)
        Card {
            Line("Open DeskReach and click ${PhoneStatus.model}. With the cable plugged in once, it also works over Wi-Fi until this phone restarts.")
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Line("No cable at all? On the Mac choose Pair a phone over Wi-Fi, then here open Wireless debugging and tap Pair device with QR code.")
        }

        Section("This phone", null)
        Card {
            Info("Model", PhoneStatus.model)
            Info("System", PhoneStatus.androidVersion)
            Info("Wi-Fi address", status.wifiAddress ?: "Not on Wi-Fi")
        }

        Spacer(Modifier.height(28.dp))
        Text(
            "Open source · github.com/ChromaDiv/deskreach",
            style = Caption, color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier
                .align(Alignment.CenterHorizontally)
                .clip(RoundedCornerShape(8.dp))
                .clickable { c.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/ChromaDiv/deskreach"))) }
                .padding(8.dp),
        )
        Spacer(Modifier.height(12.dp))
    }
}

/** The app's name, prominent, with its mark (the icon's glyph on the brand gradient) and maker. */
@Composable
private fun Header() {
    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(52.dp)
                .clip(RoundedCornerShape(15.dp))
                .background(Brand.gradient),
            contentAlignment = Alignment.Center,
        ) { Glyph(Modifier.size(width = 34.dp, height = 29.dp)) }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.semantics(mergeDescendants = true) { heading() }) {
            Text("DeskReach", style = MaterialTheme.typography.headlineMedium.copy(fontSize = 30.sp, letterSpacing = (-0.6).sp),
                color = MaterialTheme.colorScheme.onBackground)
            Text("by ChromaDiv", style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Medium),
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** The icon's glyph alone (display and phone), white, for small marks. */
@Composable
private fun Glyph(modifier: Modifier) {
    Canvas(modifier) {
        val u = size.width / 112f
        drawRoundRect(Color.White.copy(alpha = 0.3f), Offset(0f, 6 * u), Size(84 * u, 56 * u), CornerRadius(9 * u))
        drawRoundRect(Color.White.copy(alpha = 0.9f), Offset(0f, 6 * u), Size(84 * u, 56 * u), CornerRadius(9 * u), style = Stroke(5f * u))
        drawRoundRect(Color.White, Offset(66 * u, 22 * u), Size(40 * u, 72 * u), CornerRadius(11 * u))
        drawRoundRect(Brand.Blue, Offset(71 * u, 27 * u), Size(30 * u, 62 * u), CornerRadius(7 * u))
    }
}

/** The brand-gradient card: what's happening right now, with the display-and-phone artwork. */
@Composable
private fun Hero(s: PhoneStatus) {
    val state = when {
        s.onMac -> HeroState("On your Mac now", "Showing on your Mac", "Use it with your Mac's keyboard and trackpad. Its own keyboard stays hidden until you disconnect.")
        s.connectedBefore -> HeroState("Ready", "Ready for your Mac", "Plug in, or use Wi-Fi, then click ${PhoneStatus.model} in DeskReach on your Mac.")
        else -> HeroState("Setup", "Let's connect your Mac", "Turn on the switches below. It takes a minute, and only once.")
    }
    Box(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(28.dp))
            .background(Brand.gradient)
            .padding(22.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            AnimatedContent(state, Modifier.weight(1f), transitionSpec = { fadeIn(tween(250)) togetherWith fadeOut(tween(150)) }, label = "hero") { h ->
                Column {
                    Chip(h.label, live = s.onMac)
                    Spacer(Modifier.height(14.dp))
                    Text(h.title, style = MaterialTheme.typography.headlineMedium, color = Color.White,
                        modifier = Modifier.semantics { heading() })
                    Spacer(Modifier.height(8.dp))
                    Text(h.body, style = MaterialTheme.typography.bodyMedium, color = Color.White.copy(alpha = 0.88f))
                }
            }
            Spacer(Modifier.width(12.dp))
            Artwork(live = s.onMac)
        }
    }
}

private data class HeroState(val label: String, val title: String, val body: String)

@Composable
private fun Chip(text: String, live: Boolean) {
    val pulse by rememberInfiniteTransition(label = "live").animateFloat(
        0.35f, 1f, infiniteRepeatable(tween(900), RepeatMode.Reverse), label = "dot")
    Row(
        Modifier
            .clip(CircleShape)
            .background(Color.White.copy(alpha = 0.2f))
            .padding(horizontal = 10.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (live) {
            Box(Modifier.size(8.dp).alpha(pulse).clip(CircleShape).background(Brand.Live))
            Spacer(Modifier.width(6.dp))
        }
        Text(text, style = MaterialTheme.typography.labelMedium, color = Color.White)
    }
}

/** The app icon's glyph: a frosted Mac display with the phone in front. Glows softly while on the Mac. */
@Composable
private fun Artwork(live: Boolean) {
    val glow by rememberInfiniteTransition(label = "glow").animateFloat(
        0.15f, 0.45f, infiniteRepeatable(tween(1400), RepeatMode.Reverse), label = "glow")
    Canvas(Modifier.size(width = 112.dp, height = 96.dp)) {
        val u = size.width / 112f
        if (live) drawCircle(Color.White.copy(alpha = glow), radius = 46 * u, center = Offset(86 * u, 58 * u))
        // display and stand
        drawRoundRect(Color.White.copy(alpha = 0.28f), Offset(0f, 6 * u), Size(84 * u, 56 * u), CornerRadius(8 * u))
        drawRoundRect(Color.White.copy(alpha = 0.85f), Offset(0f, 6 * u), Size(84 * u, 56 * u), CornerRadius(8 * u), style = Stroke(1.5f * u))
        drawRoundRect(Color.White.copy(alpha = 0.4f), Offset(30 * u, 66 * u), Size(24 * u, 4 * u), CornerRadius(2 * u))
        // phone
        drawRoundRect(Color.White, Offset(66 * u, 22 * u), Size(40 * u, 72 * u), CornerRadius(10 * u))
        drawRoundRect(Brush.linearGradient(listOf(Brand.Indigo, Brand.Cyan), Offset(69 * u, 25 * u), Offset(103 * u, 91 * u)),
            Offset(69 * u, 25 * u), Size(34 * u, 66 * u), CornerRadius(7 * u))
        drawRoundRect(Color.White.copy(alpha = 0.8f), Offset(80 * u, 86 * u), Size(12 * u, 2 * u), CornerRadius(1 * u))
    }
}

@Composable
private fun Section(title: String, detail: String?) {
    Spacer(Modifier.height(28.dp))
    Text(title, style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.onBackground,
        modifier = Modifier.semantics { heading() })
    if (detail != null) {
        Spacer(Modifier.height(2.dp))
        Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    Spacer(Modifier.height(12.dp))
}

@Composable
private fun Card(content: @Composable () -> Unit) {
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        modifier = Modifier.fillMaxWidth().border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(22.dp)),
    ) { Column { content() } }
}

/** One setup step: number (or tick when done), what it is, and a button that opens the exact switch. */
@Composable
private fun Step(n: Int, title: String, detail: String, done: Boolean, action: String? = null, onAction: () -> Unit = {}) {
    val ring by animateColorAsState(if (done) Brand.Blue else MaterialTheme.colorScheme.outline, label = "ring")
    Row(Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(32.dp)
                .clip(CircleShape)
                .then(if (done) Modifier.background(Brand.gradient) else Modifier.border(1.5.dp, ring, CircleShape)),
            contentAlignment = Alignment.Center,
        ) {
            if (done) Icon(Icons.Default.Check, contentDescription = "Done", tint = Color.White, modifier = Modifier.size(18.dp))
            else Text("$n", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.SemiBold), color = MaterialTheme.colorScheme.onSurface)
            Text(detail, style = Caption, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (action != null) {
            Spacer(Modifier.width(10.dp))
            FilledTonalButton(onClick = onAction) { Text(action) }
        }
    }
}

@Composable
private fun Line(text: String) {
    Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface,
        modifier = Modifier.padding(16.dp))
}

@Composable
private fun Info(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Medium), color = MaterialTheme.colorScheme.onSurface)
    }
}
