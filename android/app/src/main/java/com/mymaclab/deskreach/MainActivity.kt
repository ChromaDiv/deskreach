package com.mymaclab.deskreach

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Typeface
import android.media.projection.MediaProjectionManager
import android.net.ConnectivityManager
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.net.Inet4Address

class MainActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var code: TextView
    private lateinit var share: Button
    private lateinit var control: Button

    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        val dp = resources.displayMetrics.density
        fun gap(v: android.view.View, top: Int) =
            LinearLayout.LayoutParams(-1, -2).apply { topMargin = (top * dp).toInt() }.also { v.layoutParams = it }

        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding((24 * dp).toInt(), (48 * dp).toInt(), (24 * dp).toInt(), (24 * dp).toInt())
        }
        col.addView(TextView(this).apply { text = "DeskReach"; textSize = 28f; typeface = Typeface.DEFAULT_BOLD })
        status = TextView(this).apply { textSize = 16f }.also { col.addView(it); gap(it, 8) }
        code = TextView(this).apply { textSize = 16f }.also { col.addView(it); gap(it, 24) }
        share = Button(this).apply { setOnClickListener { if (MirrorService.running) stop() else start() } }
            .also { col.addView(it); gap(it, 32) }
        control = Button(this).apply {
            text = "Let my Mac control this phone"
            setOnClickListener { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
        }.also { col.addView(it); gap(it, 12) }
        col.addView(TextView(this).apply {
            textSize = 13f
            text = "Cable: turn on USB debugging and plug the phone into your Mac.\n" +
                "Wi-Fi: keep the phone and the Mac on the same network, then pick this phone in DeskReach on the Mac."
        }.also { gap(it, 24) })
        setContentView(ScrollView(this).apply { addView(col) })

        if (saved == null && intent.getBooleanExtra("autostart", false) && !MirrorService.running) start()
    }

    override fun onNewIntent(i: Intent) {
        super.onNewIntent(i)
        if (i.getBooleanExtra("autostart", false) && !MirrorService.running) start()
    }

    override fun onResume() {
        super.onResume()
        MirrorService.listener = { refresh() }
        refresh()
    }

    override fun onPause() {
        MirrorService.listener = null
        super.onPause()
    }

    private fun refresh() {
        status.text = when {
            !MirrorService.running -> "Not sharing"
            MirrorService.client != null -> "Showing this phone on your ${MirrorService.client}"
            else -> "Sharing. Waiting for your Mac…"
        }
        code.text = "Wi-Fi pairing code: ${MirrorService.pairingCode(this)}" + (wifiAddress()?.let { "\nThis phone: $it" } ?: "")
        share.text = if (MirrorService.running) "Stop sharing" else "Start sharing"
        control.visibility = if (ControlService.instance == null) android.view.View.VISIBLE else android.view.View.GONE
    }

    private fun start() {
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2)
        }
        startActivityForResult(getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent(), 1)
    }

    private fun stop() = startService(Intent(this, MirrorService::class.java).setAction("stop"))

    @Deprecated("Activity result API needs androidx; this app has no dependencies")
    override fun onActivityResult(req: Int, result: Int, data: Intent?) {
        super.onActivityResult(req, result, data)
        if (req == 1 && result == RESULT_OK && data != null) {
            startForegroundService(Intent(this, MirrorService::class.java).putExtra("code", result).putExtra("data", data))
        }
    }

    private fun wifiAddress(): String? {
        val cm = getSystemService(ConnectivityManager::class.java)
        return cm.getLinkProperties(cm.activeNetwork)?.linkAddresses
            ?.map { it.address }?.firstOrNull { it is Inet4Address && !it.isLoopbackAddress }?.hostAddress
    }
}
