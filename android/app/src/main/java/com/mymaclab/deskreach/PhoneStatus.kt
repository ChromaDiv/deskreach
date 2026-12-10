package com.mymaclab.deskreach

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import java.net.Inet4Address

/**
 * What the setup screen shows. Android 17 tells apps that Developer options and USB and Wireless debugging
 * are off whatever they really are, so those aren't read. What apps may see is which keyboards are enabled
 * and which is active, and DeskReach's server switches on DeskReach's keyboard while a Mac is connected:
 *  - DeskReach's keyboard active = a Mac is showing this phone right now;
 *  - enabled = a Mac has connected before, so this phone's setup is done.
 */
data class PhoneStatus(val onMac: Boolean, val connectedBefore: Boolean, val wifiAddress: String?) {
    companion object {
        fun read(c: Context): PhoneStatus {
            val imm = c.getSystemService(InputMethodManager::class.java)
            fun ours(id: String?) = id?.startsWith(c.packageName + "/") == true
            val current = if (Build.VERSION.SDK_INT >= 34) imm.currentInputMethodInfo?.id
                          else Settings.Secure.getString(c.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
            val cm = c.getSystemService(ConnectivityManager::class.java)
            val ip = cm.getLinkProperties(cm.activeNetwork)?.linkAddresses
                ?.map { it.address }?.firstOrNull { it is Inet4Address && !it.isLoopbackAddress }?.hostAddress
            return PhoneStatus(
                onMac = ours(current),
                connectedBefore = imm.enabledInputMethodList.any { ours(it.id) },
                wifiAddress = ip,
            )
        }

        val model: String get() = Build.MODEL
        val androidVersion: String get() = "Android ${Build.VERSION.RELEASE}"
    }
}

/** Opens Settings at the switch that's needed, highlighted (Settings scrolls to and flashes the given key). */
object SettingsShortcut {
    private fun open(c: Context, action: String, key: String) {
        val i = Intent(action).putExtra(":settings:fragment_args_key", key)
            .putExtra(":settings:show_fragment_args", Bundle().apply { putString(":settings:fragment_args_key", key) })
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { c.startActivity(i) }.onFailure { c.startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    /** About phone, at Build number (tap it 7 times to turn Developer options on). */
    fun buildNumber(c: Context) = open(c, Settings.ACTION_DEVICE_INFO_SETTINGS, "build_number")
    fun usbDebugging(c: Context) = open(c, Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS, "enable_adb")
    fun wirelessDebugging(c: Context) = open(c, Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS, "toggle_adb_wireless")
}
