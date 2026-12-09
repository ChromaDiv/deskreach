package com.mymaclab.deskreach

import android.inputmethodservice.InputMethodService
import android.os.Handler
import android.os.Looper
import java.io.DataInputStream
import java.net.InetAddress
import java.net.ServerSocket
import kotlin.concurrent.thread

/**
 * An invisible keyboard, switched on by [Server] while a Mac is mirroring (and back to the phone's usual
 * keyboard afterwards). Tapping a text box then shows no on-screen keyboard, and the Mac's typing arrives
 * through here, so any text works: Urdu, emoji, accents.
 *
 * Messages from [Server] over localhost:[PORT]: u8 kind, then 0 = text (u16 length, UTF-8), 1 = key (u8 keycode,
 * e.g. delete or enter). Keys come through here too, so they stay in order with the text.
 */
class DeskReachIME : InputMethodService() {
    companion object { const val PORT = 27185 }

    private val main = Handler(Looper.getMainLooper())
    private var socket: ServerSocket? = null

    override fun onCreate() {
        super.onCreate()
        thread(name = "deskreach-ime", isDaemon = true) {
            runCatching {
                ServerSocket(PORT, 1, InetAddress.getLoopbackAddress()).use { ss ->
                    socket = ss
                    while (true) {
                        ss.accept().use { c ->
                            val inp = DataInputStream(c.getInputStream())
                            runCatching {
                                while (true) {
                                    if (inp.readUnsignedByte() == 0) {
                                        val b = ByteArray(inp.readUnsignedShort())
                                        inp.readFully(b)
                                        val text = String(b, Charsets.UTF_8)
                                        main.post { currentInputConnection?.commitText(text, 1) }
                                    } else {
                                        val code = inp.readUnsignedByte()
                                        main.post { sendDownUpKeyEvents(code) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        runCatching { socket?.close() }
        super.onDestroy()
    }

    override fun onEvaluateInputViewShown() = false // never show a keyboard on the phone
    override fun onEvaluateFullscreenMode() = false
}
