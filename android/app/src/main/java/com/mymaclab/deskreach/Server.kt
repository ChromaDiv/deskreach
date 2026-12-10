package com.mymaclab.deskreach

import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.view.InputDevice
import android.view.InputEvent
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Surface
import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.nio.ByteBuffer
import java.security.MessageDigest
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Runs as the adb shell user, started by the Mac:
 *   adb shell CLASSPATH=<apk> app_process / com.mymaclab.deskreach.Server
 * The shell user may record the screen and inject input directly, so there is no screen-sharing
 * prompt and no accessibility service: touches, scrolling and keys enter Android like a real device's.
 *
 * Serves one Mac on localhost:[PORT] (reached through `adb forward`), then exits.
 * Wire protocol (big-endian; must match mac/Sources/DeskReach/Protocol.swift):
 *   handshake: Mac sends "DRK1" + 6-byte token, phone answers "DRK1" + 0 (ok) or 1 (wrong token).
 *     Without DR_TOKEN the server listens on localhost only and the token is ignored.
 *   phone → Mac: type u8 (1 config, 2 frame, 3 keyframe), pts i64, length u32, payload.
 *     config payload: width u16, height u16, then the parameter sets (H.264 SPS/PPS or HEVC VPS/SPS/PPS;
 *     the Mac tells the codec apart by the NAL headers).
 *   Mac → phone: 1 touch(action u8, x f32, y f32), 2 key(u8), 3 text(u16 len, utf8),
 *     4 scroll(x, y, dx, dy f32), 5 request keyframe, 6 quality(percent u8 of the full bitrate).
 *     Coordinates are 0..1 of the screen.
 */
class Server private constructor() {
    companion object {
        const val PORT = 27184
        // HEVC carries the same picture in ~40% fewer bits: less Wi-Fi airtime per frame, so fewer delay spikes.
        // (Measured on a Pixel 8: full 1080x2400 made Wi-Fi spikes worse, so the size stays at 1920.)
        // DR_CODEC=avc forces H.264 (for testing).
        private val HEVC = System.getenv("DR_CODEC") != "avc" &&
            android.media.MediaCodecList(android.media.MediaCodecList.REGULAR_CODECS).codecInfos
                .any { it.isEncoder && it.supportedTypes.contains(MediaFormat.MIMETYPE_VIDEO_HEVC) }
        private val MIME = if (HEVC) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC
        const val MAX_SIDE = 1920 // long side of the stream, in pixels
        private val MAGIC = "DRK1".toByteArray()

        @JvmStatic
        fun main(args: Array<String>) {
            Looper.prepareMainLooper() // virtual displays expect a looper on the creating thread
            try {
                Server().run()
            } catch (e: Throwable) {
                System.err.println("DeskReach server: $e")
                e.printStackTrace()
            }
            System.exit(0)
        }
    }

    data class Screen(val w: Int, val h: Int, val dpi: Int)

    @Volatile private var screen = readScreen()
    @Volatile private var encoder: MediaCodec? = null
    @Volatile private var fullBitrate = 0
    @Volatile private var quality = 100 // percent of fullBitrate, set by the Mac as the network allows
    private val input = Input()

    private fun run() {
        val port = System.getenv("DR_PORT")?.toIntOrNull() ?: PORT // DR_PORT: a second server for testing
        // DR_TOKEN (6 characters, made fresh by the Mac for each start): listen on Wi-Fi too, so video goes
        // straight to the Mac instead of through adb's tunnel, and accept only a Mac that knows the token.
        val token = System.getenv("DR_TOKEN")?.toByteArray()?.takeIf { it.size == 6 }
        ServerSocket(port, 1, if (token != null) null else InetAddress.getLoopbackAddress()).use { ss ->
            ss.soTimeout = 20_000 // no Mac within 20 s: give up
            val sock = ss.accept()
            sock.tcpNoDelay = true
            val inp = DataInputStream(BufferedInputStream(sock.getInputStream()))
            val out = DataOutputStream(sock.getOutputStream())
            val hello = ByteArray(10)
            inp.readFully(hello)
            if (!hello.copyOfRange(0, 4).contentEquals(MAGIC)) return
            if (token != null && !MessageDigest.isEqual(hello.copyOfRange(4, 10), token)) { out.write(MAGIC + byteArrayOf(1)); return }
            out.write(MAGIC + byteArrayOf(0))
            input.key(KeyEvent.KEYCODE_WAKEUP)
            Keyboard.on()
            StayAwake.on()
            thread(name = "control", isDaemon = true) {
                try { controlLoop(inp) } catch (_: IOException) {}
                runCatching { sock.close() }
            }
            try {
                while (!sock.isClosed) stream(out) { !sock.isClosed }
            } catch (_: IOException) {
            } finally {
                Keyboard.off()
                StayAwake.off()
                if (PhoneDisplay.off) PhoneDisplay.set(on = true) // never leave the phone with its screen dark
            }
        }
    }

    /** The default display's current size and density, read through the hidden DisplayManagerGlobal. */
    private fun readScreen(): Screen {
        val g = Class.forName("android.hardware.display.DisplayManagerGlobal")
        val info = g.getMethod("getDisplayInfo", Int::class.javaPrimitiveType)
            .invoke(g.getMethod("getInstance").invoke(null), 0)!!
        val c = info.javaClass
        return Screen(c.getField("logicalWidth").getInt(info), c.getField("logicalHeight").getInt(info),
            c.getField("logicalDensityDpi").getInt(info))
    }

    /** One encoder run: until the Mac leaves or the screen rotates (then the next run sends a new config). */
    private fun stream(out: DataOutputStream, connected: () -> Boolean) {
        val s = readScreen()
        screen = s
        val scale = minOf(1f, MAX_SIDE.toFloat() / max(s.w, s.h))
        val w = (s.w * scale).roundToInt() / 8 * 8
        val h = (s.h * scale).roundToInt() / 8 * 8
        val format = MediaFormat.createVideoFormat(MIME, w, h).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            // 864x1920: ~6.6 Mbps HEVC, about the quality of ~10 Mbps H.264
            fullBitrate = (w * h * (if (HEVC) 4 else 6)).coerceIn(4_000_000, 16_000_000)
            setInteger(MediaFormat.KEY_BIT_RATE, fullBitrate * quality / 100)
            setInteger(MediaFormat.KEY_FRAME_RATE, 60)
            // A 120 Hz phone otherwise sends ~90+ fps; 60 is smooth on the Mac and leaves bits for sharper frames.
            setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, 60f)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 10)
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000) // a still screen still sends frames
            setInteger(MediaFormat.KEY_PRIORITY, 0) // realtime
            setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0) // B-frames add a frame of delay
        }
        val codec = MediaCodec.createEncoderByType(MIME)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = codec.createInputSurface()
        codec.start()
        // Hidden static DisplayManager.createVirtualDisplay(name, w, h, displayIdToMirror, surface): a mirror of
        // display 0, allowed for the shell user without any consent prompt.
        val display = DisplayManager::class.java.getMethod("createVirtualDisplay", String::class.java,
            Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, Surface::class.java)
            .invoke(null, "DeskReach", w, h, 0, surface) as VirtualDisplay
        encoder = codec
        val info = MediaCodec.BufferInfo()
        var checked = SystemClock.uptimeMillis()
        val debug = System.getenv("DR_DEBUG") == "1"
        var lag = 0L
        var frames = 0
        try {
            // Checked every pass: with a still screen no frame may be written for a while, and the Mac
            // leaving must still end the session (and give the phone its keyboard back).
            while (connected()) {
                val now = SystemClock.uptimeMillis()
                if (now - checked > 250) { // rotation check, 4 times a second
                    checked = now
                    if (readScreen() != s) return
                }
                val i = codec.dequeueOutputBuffer(info, 50_000)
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
                if (config) packet.putShort(w.toShort()).putShort(h.toShort())
                buf.position(info.offset).limit(info.offset + info.size)
                packet.put(buf)
                codec.releaseOutputBuffer(i, false)
                if (info.size > 0) out.write(packet.array()) // header and data leave in one write
                if (debug && !config) { // DR_DEBUG=1: average capture-to-sent time, printed every 60 frames
                    lag += System.nanoTime() / 1000 - info.presentationTimeUs; frames++
                    if (frames == 60) { System.err.println("encode+send ${lag / 60 / 1000} ms"); lag = 0; frames = 0 }
                }
            }
        } finally {
            encoder = null
            display.release()
            runCatching { codec.stop() }
            codec.release()
            surface.release()
        }
    }

    private val debugInput = System.getenv("DR_DEBUG_INPUT") == "1"

    private fun controlLoop(inp: DataInputStream) {
        while (true) {
            val s = screen
            when (inp.readUnsignedByte()) {
                1 -> {
                    val a = inp.readUnsignedByte(); val x = inp.readFloat(); val y = inp.readFloat()
                    if (debugInput) System.err.println("touch $a at ${SystemClock.uptimeMillis()}") // DR_DEBUG_INPUT=1
                    input.touch(a, x * s.w, y * s.h)
                }
                2 -> key(inp.readUnsignedByte())
                3 -> { val b = ByteArray(inp.readUnsignedShort()); inp.readFully(b); input.text(String(b, Charsets.UTF_8)) }
                4 -> {
                    val x = inp.readFloat(); val y = inp.readFloat(); val dx = inp.readFloat(); val dy = inp.readFloat()
                    // Android scrolls about 64 dp per wheel step; convert the Mac's travel into steps.
                    val step = 64f * s.dpi / 160f
                    input.scroll(x * s.w, y * s.h, -dx * s.w / step, dy * s.h / step)
                }
                5 -> encoder?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) })
                6 -> { // quality: changes the bitrate on the fly, no encoder restart
                    quality = inp.readUnsignedByte().coerceIn(10, 100)
                    encoder?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, fullBitrate * quality / 100) })
                }
                else -> throw IOException("unknown control packet")
            }
        }
    }

    /// Opens the notification shade, or closes it if it's open. (KEYCODE_NOTIFICATION, pressed with the shade
    /// open, slides on into Quick Settings instead of closing.) On the lock screen the shade window is always
    /// visible, so there it always opens.
    private fun toggleShade() {
        val dump = sh("dumpsys", "window")
        val header = Regex("""Window #\d+ Window\{[^}]*NotificationShade\}""").find(dump)
        val shade = header?.let { dump.substring(it.range.last).substringBefore("Window #") } ?: ""
        val open = shade.contains("isVisible=true") && !dump.contains("isKeyguardShowing=true")
        sh("cmd", "statusbar", if (open) "collapse" else "expand-notifications")
    }

    /// Opens the app drawer like a thumb would (Home, then a swipe up), or closes it if it's open.
    /// (KEYCODE_ALL_APPS opens it with the search box focused, so the keyboard pops up; and a swipe on an open
    /// drawer just scrolls it.) The launcher's own dump says whether the drawer is showing.
    private fun toggleAppDrawer() {
        val launcher = sh("cmd", "package", "resolve-activity", "--brief", "-c", "android.intent.category.HOME",
            "-a", "android.intent.action.MAIN").trim().lines().last().substringBefore("/")
        val inFront = sh("dumpsys", "activity", "activities").lineSequence()
            .firstOrNull { "topResumedActivity" in it }?.contains(launcher) == true
        val drawerOpen = inFront && sh("dumpsys", "activity", launcher).contains("mState:AllApps")
        if (drawerOpen) return input.key(KeyEvent.KEYCODE_BACK) // Home doesn't close it on Pixel; Back does
        input.key(KeyEvent.KEYCODE_HOME)
        Thread.sleep(350) // let the home screen settle
        val s = screen
        input.swipe(s.w / 2f, s.h * 0.75f, s.w / 2f, s.h * 0.3f, 150)
    }


    private fun key(k: Int) {
        when (k) {
            1 -> input.key(KeyEvent.KEYCODE_BACK)
            2 -> input.key(KeyEvent.KEYCODE_HOME)
            3 -> input.key(KeyEvent.KEYCODE_APP_SWITCH)
            7 -> thread(isDaemon = true) { toggleAppDrawer() }
            8 -> PhoneDisplay.set(on = false) // phone screen off, mirroring carries on
            9 -> PhoneDisplay.set(on = true)
            4 -> thread(isDaemon = true) { toggleShade() }
            5 -> input.key(KeyEvent.KEYCODE_POWER)
            10 -> input.typeKey(KeyEvent.KEYCODE_DEL)
            11 -> input.typeKey(KeyEvent.KEYCODE_ENTER)
        }
    }
}

private fun sh(vararg cmd: String) =
    runCatching { Runtime.getRuntime().exec(cmd).inputStream.bufferedReader().readText() }.getOrDefault("")

/**
 * While a Mac is connected, DeskReach's invisible keyboard ([DeskReachIME]) replaces the phone's own, so
 * tapping a text box doesn't pop up a keyboard on the phone. The phone's keyboard is saved to a file first
 * and put back when the Mac leaves; the file also covers a server that was killed before it could restore.
 */
object Keyboard {
    private const val ID = "com.mymaclab.deskreach/.DeskReachIME"
    private const val SAVED = "/data/local/tmp/deskreach-ime"

    fun on() {
        val now = sh("settings", "get", "secure", "default_input_method").trim()
        if (now.isNotEmpty() && now != "null" && now != ID) java.io.File(SAVED).writeText(now)
        sh("ime", "enable", ID)
        sh("ime", "set", ID)
    }

    fun off() {
        val prev = runCatching { java.io.File(SAVED).readText().trim() }.getOrDefault("")
        if (prev.isNotEmpty()) sh("ime", "set", prev)
    }
}

/**
 * Keeps the phone from sleeping while a Mac is using it: its own screen timeout would otherwise run out
 * whenever the Mac isn't sending touches (reading, resizing the window), and the mirror would go dark.
 * The timeout is raised to 30 minutes while connected and the phone's own value put back afterwards (saved
 * to a file first, which also covers a server that was killed before it could restore).
 */
object StayAwake {
    private const val SAVED = "/data/local/tmp/deskreach-timeout"
    private const val WHILE_MIRRORING = "1800000" // 30 minutes

    fun on() {
        val now = sh("settings", "get", "system", "screen_off_timeout").trim()
        if (now.toLongOrNull() != null && now != WHILE_MIRRORING) java.io.File(SAVED).writeText(now)
        sh("settings", "put", "system", "screen_off_timeout", WHILE_MIRRORING)
    }

    fun off() {
        val prev = runCatching { java.io.File(SAVED).readText().trim() }.getOrDefault("")
        if (prev.toLongOrNull() != null) sh("settings", "put", "system", "screen_off_timeout", prev)
    }
}

/**
 * Turns the phone's own display panel off and on while mirroring carries on (like scrcpy's "turn screen off"):
 * the phone stays awake and DeskReach keeps showing and controlling it. Uses hidden calls: on Android 14+
 * the display tokens come from DisplayControl, which lives in services.jar and has to be loaded by hand.
 */
// Hidden calls are expected here: this runs inside the server as the shell user (started by the Mac through
// adb), never in the app process, so app hidden-API restrictions don't apply.
@android.annotation.SuppressLint("BlockedPrivateApi", "PrivateApi", "DiscouragedPrivateApi", "SoonBlockedPrivateApi")
object PhoneDisplay {
    private const val OFF = 0
    private const val NORMAL = 2
    @Volatile var off = false
        private set

    private val displayControl: Class<*>? by lazy {
        runCatching {
            val factory = Class.forName("com.android.internal.os.ClassLoaderFactory")
            val create = factory.getDeclaredMethod("createClassLoader", String::class.java, String::class.java, String::class.java,
                ClassLoader::class.java, Int::class.javaPrimitiveType, Boolean::class.javaPrimitiveType, String::class.java)
            val loader = create.invoke(null, "/system/framework/services.jar", null, null, ClassLoader.getSystemClassLoader(), 0, true, null) as ClassLoader
            val cls = loader.loadClass("com.android.server.display.DisplayControl")
            val load = Runtime::class.java.getDeclaredMethod("loadLibrary0", Class::class.java, String::class.java)
            load.isAccessible = true
            load.invoke(Runtime.getRuntime(), cls, "android_servers")
            cls
        }.getOrNull()
    }

    private fun tokens(): List<android.os.IBinder> {
        val sc = Class.forName("android.view.SurfaceControl")
        if (android.os.Build.VERSION.SDK_INT >= 34) {
            val dc = displayControl ?: return emptyList()
            val ids = dc.getMethod("getPhysicalDisplayIds").invoke(null) as LongArray
            val get = dc.getMethod("getPhysicalDisplayToken", Long::class.javaPrimitiveType)
            return ids.toList().mapNotNull { get.invoke(null, it) as? android.os.IBinder }
        }
        return listOfNotNull(sc.getMethod("getInternalDisplayToken").invoke(null) as? android.os.IBinder)
    }

    /** Returns false if this phone doesn't allow it. */
    fun set(on: Boolean): Boolean = runCatching {
        val sc = Class.forName("android.view.SurfaceControl")
        val power = sc.getMethod("setDisplayPowerMode", android.os.IBinder::class.java, Int::class.javaPrimitiveType)
        val all = tokens()
        if (all.isEmpty()) return false
        all.forEach { power.invoke(null, it, if (on) NORMAL else OFF) }
        off = !on
        true
    }.getOrElse { System.err.println("DeskReach: phone screen power: $it"); false }
}

/** Injects input events through the hidden InputManager(Global).injectInputEvent. */
class Input {
    private val manager: Any
    private val inject: java.lang.reflect.Method

    init {
        val cls = try { Class.forName("android.hardware.input.InputManagerGlobal") } // Android 14+
                  catch (_: ClassNotFoundException) { android.hardware.input.InputManager::class.java }
        manager = cls.getDeclaredMethod("getInstance").invoke(null)!!
        inject = cls.getMethod("injectInputEvent", InputEvent::class.java, Int::class.javaPrimitiveType)
    }

    private fun send(e: InputEvent) = runCatching { inject.invoke(manager, e, 0) } // 0 = async: never wait on the app

    private var downAt = 0L
    private val finger = arrayOf(MotionEvent.PointerProperties().apply { id = 0; toolType = MotionEvent.TOOL_TYPE_FINGER })
    private val mouse = arrayOf(MotionEvent.PointerProperties().apply { id = 0; toolType = MotionEvent.TOOL_TYPE_MOUSE })
    private val at = arrayOf(MotionEvent.PointerCoords().apply { pressure = 1f; size = 1f })

    @Synchronized fun touch(action: Int, x: Float, y: Float) {
        val now = SystemClock.uptimeMillis()
        if (action == 0) downAt = now
        at[0].x = x; at[0].y = y
        at[0].setAxisValue(MotionEvent.AXIS_VSCROLL, 0f); at[0].setAxisValue(MotionEvent.AXIS_HSCROLL, 0f)
        val a = when (action) { 0 -> MotionEvent.ACTION_DOWN; 1 -> MotionEvent.ACTION_UP; else -> MotionEvent.ACTION_MOVE }
        val e = MotionEvent.obtain(downAt, now, a, 1, finger, at, 0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0)
        send(e)
        e.recycle()
    }

    fun swipe(x0: Float, y0: Float, x1: Float, y1: Float, ms: Long) {
        val steps = 10
        touch(0, x0, y0)
        for (i in 1..steps) {
            Thread.sleep(ms / steps)
            touch(2, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps)
        }
        touch(1, x1, y1)
    }

    @Synchronized fun scroll(x: Float, y: Float, h: Float, v: Float) {
        val now = SystemClock.uptimeMillis()
        at[0].x = x; at[0].y = y
        at[0].setAxisValue(MotionEvent.AXIS_HSCROLL, h); at[0].setAxisValue(MotionEvent.AXIS_VSCROLL, v)
        val e = MotionEvent.obtain(now, now, MotionEvent.ACTION_SCROLL, 1, mouse, at, 0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_MOUSE, 0)
        send(e)
        e.recycle()
    }

    fun key(code: Int) {
        val now = SystemClock.uptimeMillis()
        for (a in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            send(KeyEvent(now, now, a, code, 0, 0, KeyCharacterMap.VIRTUAL_KEYBOARD, 0, 0, InputDevice.SOURCE_KEYBOARD))
        }
    }

    // Typing goes through DeskReach's keyboard (any text, in order with delete/enter); without it, characters
    // on the virtual keyboard map are sent as key presses (others, e.g. Urdu, are then skipped).
    private var ime: java.io.DataOutputStream? = null

    private fun toIme(write: (java.io.DataOutputStream) -> Unit): Boolean = synchronized(this) {
        repeat(2) { // a second try on a fresh socket, in case the keyboard restarted
            try {
                val o = ime ?: java.io.DataOutputStream(java.net.Socket(InetAddress.getLoopbackAddress(), DeskReachIME.PORT).getOutputStream())
                    .also { ime = it }
                write(o)
                o.flush()
                return true
            } catch (_: IOException) {
                ime = null
            }
        }
        false
    }

    fun text(s: String) {
        val b = s.toByteArray(Charsets.UTF_8)
        if (toIme { it.writeByte(0); it.writeShort(b.size); it.write(b) }) return
        val map = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD)
        for (ch in s) map.getEvents(charArrayOf(ch))?.forEach { send(it) }
    }

    fun typeKey(code: Int) {
        if (!toIme { it.writeByte(1); it.writeByte(code) }) key(code)
    }
}
