package com.mymaclab.deskreach

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import com.mymaclab.deskreach.ui.DeskReachTheme
import com.mymaclab.deskreach.ui.Home
import kotlinx.coroutines.delay

/** The setup and status screen; the Mac does the mirroring itself, through adb (see [Server]). */
class MainActivity : ComponentActivity() {
    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        enableEdgeToEdge()
        setContent {
            DeskReachTheme {
                var status by remember { mutableStateOf(PhoneStatus.read(this)) }
                // Live: a switch turned on in Settings ticks itself off within a second of coming back.
                LaunchedEffect(Unit) {
                    while (true) {
                        delay(1000)
                        if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) status = PhoneStatus.read(this@MainActivity)
                    }
                }
                Home(status)
            }
        }
    }
}
