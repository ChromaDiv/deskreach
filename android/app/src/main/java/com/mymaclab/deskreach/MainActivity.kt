package com.mymaclab.deskreach

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/** Only explains the setup: the Mac does the rest through adb (see [Server]). */
class MainActivity : Activity() {
    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        val dp = resources.displayMetrics.density
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding((24 * dp).toInt(), (48 * dp).toInt(), (24 * dp).toInt(), (24 * dp).toInt())
        }
        col.addView(TextView(this).apply { text = "DeskReach"; textSize = 28f; typeface = Typeface.DEFAULT_BOLD })
        col.addView(TextView(this).apply {
            textSize = 16f
            setPadding(0, (16 * dp).toInt(), 0, (24 * dp).toInt())
            text = "Open DeskReach on your Mac and pick this phone. Nothing to do here.\n\n" +
                "With a cable: turn on USB debugging in Developer options and plug in.\n\n" +
                "Over Wi-Fi: turn on Wireless debugging in Developer options, then choose " +
                "\"Pair a phone over Wi-Fi\" on the Mac (only the first time)."
        })
        col.addView(Button(this).apply {
            text = "Open Developer options"
            setOnClickListener { startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)) }
        })
        setContentView(col)
    }
}
