package com.mymaclab.deskreach

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.DisplayMetrics
import android.view.Display
import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.net.ServerSocket
import java.net.Socket
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.security.SecureRandom
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Captures the screen and streams it to the Mac as low-latency H.264 over TCP, and passes
 * the Mac's touches and keys to [ControlService].
 *
 * Wire protocol (big-endian; must match mac/Sources/DeskReach/Protocol.swift):
 *   handshake: Mac sends "DRK1" + 6-byte pairing code, phone answers "DRK1" + status (0 ok, 1 wrong code).
 *     Over the cable (adb forward) the connection comes from localhost and the code is not checked.
 *   phone → Mac: type u8 (1 config, 2 frame, 3 keyframe), pts i64, length u32, payload.
 *     config payload: width u16, height u16, then SPS/PPS.
 *   Mac → phone: 1 touch(action u8, x f32, y f32), 2 key(u8), 3 text(u16 len, utf8),
 *     4 scroll(x, y, dx, dy f32), 5 request keyframe. Coordinates are 0..1 of the screen.
 */
class MirrorService : Service() {
    companion object {
        const val PORT = 27183
        const val MAX_SIDE = 1920 // HD: the long side of the stream, in pixels
        private val MAGIC = "DRK1".toByteArray()

        @Volatile var running = false
            private set
        @Volatile var client: String? = null
            private set
        var listener: (() -> Unit)? = null
        fun changed() = Handler(Looper.getMainLooper()).post { listener?.invoke() }

        /** The 6-digit code a Mac must enter once to connect over Wi-Fi. */
        fun pairingCode(c: Context): String {
            val prefs = c.getSharedPreferences("deskreach", MODE_PRIVATE)
            return prefs.getString("code", null) ?: "%06d".format(SecureRandom().nextInt(1_000_000)).also {
                prefs.edit().putString("code", it).apply()
            }
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var server: ServerSocket? = null
    private var nsd: NsdManager.RegistrationListener? = null
    @Volatile private var encoder: MediaCodec? = null
    @Volatile private var size = Size(0, 0, 0)
    @Volatile private var rotated = false

    data class Size(val w: Int, val h: Int, val dpi: Int)

    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayChanged(id: Int) {
            if (id == Display.DEFAULT_DISPLAY && captureSize() != size) rotated = true
        }
        override fun onDisplayAdded(id: Int) {}
        override fun onDisplayRemoved(id: Int) {}
    }

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") { stopSelf(); return START_NOT_STICKY }
        if (running || intent == null) return START_NOT_STICKY
        startForeground(1, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        val data = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra("data", Intent::class.java)
                   else @Suppress("DEPRECATION") intent.getParcelableExtra("data")
        val mp = getSystemService(MediaProjectionManager::class.java)
            .getMediaProjection(intent.getIntExtra("code", 0), data ?: return START_NOT_STICKY.also { stopSelf() })
        mp.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() { stopSelf() } // the user stopped sharing from the system UI
        }, main)
        projection = mp
        size = captureSize()
        // One virtual display for the whole sharing session (Android 14+ allows only one per consent);
        // each Mac connection just points it at a new encoder surface.
        display = mp.createVirtualDisplay("DeskReach", size.w, size.h, size.dpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, null, null, null)
        getSystemService(DisplayManager::class.java).registerDisplayListener(displayListener, main)
        running = true
        changed()
        thread(name = "deskreach-server") { serve() }
        advertise()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        nsd?.let { runCatching { getSystemService(NsdManager::class.java).unregisterService(it) } }
        runCatching { server?.close() }
        getSystemService(DisplayManager::class.java).unregisterDisplayListener(displayListener)
        display?.release()
        projection?.stop()
        changed()
        super.onDestroy()
    }

    /** The screen size in its current rotation, scaled so the long side is at most [MAX_SIDE]. */
    private fun captureSize(): Size {
        val m = DisplayMetrics()
        @Suppress("DEPRECATION")
        getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(m)
        val scale = minOf(1f, MAX_SIDE.toFloat() / max(m.widthPixels, m.heightPixels))
        // Encoders want even sizes, many want multiples of 8.
        return Size((m.widthPixels * scale).roundToInt() / 8 * 8, (m.heightPixels * scale).roundToInt() / 8 * 8, m.densityDpi)
    }

    private fun serve() {
        try {
            ServerSocket(PORT).use { s ->
                server = s
                while (running) {
                    // shortcut: one Mac at a time; a second waits until the first disconnects.
                    s.accept().use { handle(it) }
                }
            }
        } catch (e: IOException) {
            if (running) main.post { stopSelf() }
        }
    }

    private fun handle(sock: Socket) {
        sock.tcpNoDelay = true
        sock.soTimeout = 5000
        val input = DataInputStream(BufferedInputStream(sock.getInputStream()))
        val out = DataOutputStream(sock.getOutputStream())
        val hello = ByteArray(10)
        try { input.readFully(hello) } catch (e: IOException) { return }
        // shortcut: the stream is not encrypted; fine on a home network, add TLS before public release.
        val ok = hello.copyOfRange(0, 4).contentEquals(MAGIC) && (sock.inetAddress.isLoopbackAddress ||
            MessageDigest.isEqual(hello.copyOfRange(4, 10), pairingCode(this).toByteArray()))
        out.write(MAGIC + byteArrayOf(if (ok) 0 else 1))
        if (!ok) return
        sock.soTimeout = 0
        client = if (sock.inetAddress.isLoopbackAddress) "Mac (cable)" else "Mac (Wi-Fi)"
        changed()
        val reader = thread(name = "deskreach-control") {
            try { controlLoop(input) } catch (_: IOException) {}
            runCatching { sock.close() } // ends the video loop too
        }
        try {
            while (running && !sock.isClosed) stream(out)
        } catch (_: IOException) {
        } finally {
            runCatching { sock.close() }
            reader.join(1000)
            client = null
            changed()
        }
    }

    /** One encoder run: until the Mac leaves or the screen rotates (then a new run sends a new config). */
    private fun stream(out: DataOutputStream) {
        val s = captureSize()
        size = s
        rotated = false
        display?.resize(s.w, s.h, s.dpi)
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, s.w, s.h).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, (s.w * s.h * 6).coerceIn(4_000_000, 16_000_000)) // ~12 Mbps at 1080p
            setInteger(MediaFormat.KEY_FRAME_RATE, 60)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 10)
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000) // a still screen still sends frames
            setInteger(MediaFormat.KEY_PRIORITY, 0) // realtime
            setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0) // B-frames add a frame of delay
            setInteger(MediaFormat.KEY_LATENCY, 1)
        }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = codec.createInputSurface()
        codec.start()
        display?.surface = surface
        encoder = codec
        val info = MediaCodec.BufferInfo()
        try {
            while (running && !rotated) {
                val i = codec.dequeueOutputBuffer(info, 100_000)
                if (i < 0) continue
                val buf = codec.getOutputBuffer(i)!!
                val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                val type = when {
                    config -> 1
                    info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0 -> 3
                    else -> 2
                }
                val extra = if (config) 4 else 0
                val packet = ByteBuffer.allocate(13 + extra + info.size)
                packet.put(type.toByte()).putLong(info.presentationTimeUs).putInt(info.size + extra)
                if (config) packet.putShort(s.w.toShort()).putShort(s.h.toShort())
                buf.position(info.offset).limit(info.offset + info.size)
                packet.put(buf)
                codec.releaseOutputBuffer(i, false)
                if (info.size > 0) out.write(packet.array()) // one write per packet: header and data leave together
            }
        } finally {
            encoder = null
            display?.surface = null
            runCatching { codec.stop() }
            codec.release()
            surface.release()
        }
    }

    private fun controlLoop(input: DataInputStream) {
        while (true) {
            val c = ControlService.instance
            when (input.readUnsignedByte()) {
                1 -> { val a = input.readUnsignedByte(); val x = input.readFloat(); val y = input.readFloat(); c?.touch(a, x, y) }
                2 -> { val k = input.readUnsignedByte(); c?.key(k) }
                3 -> { val b = ByteArray(input.readUnsignedShort()); input.readFully(b); c?.text(String(b, Charsets.UTF_8)) }
                4 -> { val x = input.readFloat(); val y = input.readFloat(); val dx = input.readFloat(); val dy = input.readFloat(); c?.scroll(x, y, dx, dy) }
                5 -> encoder?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) })
                else -> throw IOException("unknown control packet")
            }
        }
    }

    /** Announces this phone to Macs on the same Wi-Fi (Bonjour/mDNS). */
    private fun advertise() {
        val info = NsdServiceInfo().apply {
            serviceName = "DeskReach ${Build.MODEL}"
            serviceType = "_deskreach._tcp"
            port = PORT
        }
        nsd = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(i: NsdServiceInfo) {}
            override fun onRegistrationFailed(i: NsdServiceInfo, e: Int) {}
            override fun onServiceUnregistered(i: NsdServiceInfo) {}
            override fun onUnregistrationFailed(i: NsdServiceInfo, e: Int) {}
        }
        getSystemService(NsdManager::class.java).registerService(info, NsdManager.PROTOCOL_DNS_SD, nsd)
    }

    private fun notification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("mirror", "Screen sharing", NotificationManager.IMPORTANCE_LOW))
        val stop = PendingIntent.getService(this, 0, Intent(this, MirrorService::class.java).setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, "mirror")
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentTitle("DeskReach is sharing your screen")
            .setContentText("Your Mac can see and control this phone.")
            .setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Stop", stop).build())
            .setOngoing(true)
            .build()
    }
}
