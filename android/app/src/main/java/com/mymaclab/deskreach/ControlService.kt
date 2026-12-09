package com.mymaclab.deskreach

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.accessibilityservice.GestureDescription.StrokeDescription
import android.content.Intent
import android.graphics.Path
import android.graphics.PointF
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.Display
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Plays the Mac's input on the phone. An app without root can't inject touches, so this
 * accessibility service draws them as gestures: one live "finger" built from continued
 * strokes, so drags and scrolls move while the Mac's pointer moves, not after release.
 */
class ControlService : AccessibilityService() {
    companion object {
        @Volatile var instance: ControlService? = null
            private set
        private const val SEGMENT_MS = 16L // one frame per finger segment
        private const val SCROLL_END_MS = 120L
    }

    private val main = Handler(Looper.getMainLooper())

    override fun onServiceConnected() { instance = this; MirrorService.changed() }
    override fun onUnbind(i: Intent?): Boolean { instance = null; MirrorService.changed(); return super.onUnbind(i) }
    override fun onAccessibilityEvent(e: AccessibilityEvent?) {}
    override fun onInterrupt() {}

    // --- The finger. Main thread only. Moves that arrive while a segment plays are merged into the next one.
    private var stroke: StrokeDescription? = null
    private var last = PointF()
    private var target: PointF? = null
    private var lifting = false
    private var busy = false

    private fun screen(x: Float, y: Float): PointF {
        val m = DisplayMetrics()
        @Suppress("DEPRECATION")
        getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(m)
        return PointF(x.coerceIn(0f, 1f) * (m.widthPixels - 1), y.coerceIn(0f, 1f) * (m.heightPixels - 1))
    }

    private fun path(a: PointF, b: PointF) = Path().apply { moveTo(a.x, a.y); lineTo(b.x, b.y) }

    private fun down(p: PointF) {
        last = p; target = null; lifting = false
        play(StrokeDescription(path(p, p), 0, 1, true))
    }

    private fun moveTo(p: PointF) { target = p; if (!busy) next() }
    private fun up(p: PointF) { target = p; lifting = true; if (!busy) next() }

    private fun next() {
        val s = stroke ?: return
        val t = target ?: return
        target = null
        val from = last
        last = t
        play(s.continueStroke(path(from, t), 0, SEGMENT_MS, !lifting))
    }

    private fun play(s: StrokeDescription) {
        stroke = s
        busy = true
        dispatchGesture(GestureDescription.Builder().addStroke(s).build(), object : GestureResultCallback() {
            // A newer gesture (a new press) replaces this one; then this callback is stale.
            override fun onCompleted(g: GestureDescription?) {
                if (stroke !== s) return
                busy = false
                if (!s.willContinue()) stroke = null else next()
            }
            override fun onCancelled(g: GestureDescription?) { if (stroke === s) { busy = false; stroke = null } }
        }, main)
    }

    fun touch(action: Int, x: Float, y: Float) = main.post {
        val p = screen(x, y)
        when (action) {
            0 -> { endScroll(); down(p) }
            1 -> if (stroke != null) up(p)
            2 -> if (stroke != null) moveTo(p)
        }
    }

    // --- Trackpad scrolling = a finger that goes down where the pointer is and follows the deltas.
    private var scrollAt: PointF? = null
    private val scrollEnd = Runnable { endScroll() }

    private fun endScroll() {
        main.removeCallbacks(scrollEnd)
        scrollAt?.let { up(it) }
        scrollAt = null
    }

    fun scroll(x: Float, y: Float, dx: Float, dy: Float) = main.post {
        val m = screen(1f, 1f)
        var at = scrollAt ?: screen(x, y).also { scrollAt = it; down(it) }
        var p = PointF(at.x + dx * m.x, at.y + dy * m.y)
        // A long scroll runs the finger off the screen: lift it and grab again on the side it is
        // moving away from, the way a person swipes repeatedly.
        if (p.x !in m.x * 0.05f..m.x * 0.95f || p.y !in m.y * 0.05f..m.y * 0.95f) {
            up(at)
            at = PointF(
                if (dx > 0) m.x * 0.2f else if (dx < 0) m.x * 0.8f else at.x.coerceIn(m.x * 0.2f, m.x * 0.8f),
                if (dy > 0) m.y * 0.2f else if (dy < 0) m.y * 0.8f else at.y.coerceIn(m.y * 0.2f, m.y * 0.8f))
            down(at)
            p = PointF(at.x + dx * m.x, at.y + dy * m.y)
        }
        scrollAt = p
        moveTo(p)
        main.removeCallbacks(scrollEnd)
        main.postDelayed(scrollEnd, SCROLL_END_MS)
    }

    // --- Keys and text
    fun key(k: Int) = main.post {
        when (k) {
            1 -> performGlobalAction(GLOBAL_ACTION_BACK)
            2 -> performGlobalAction(GLOBAL_ACTION_HOME)
            3 -> performGlobalAction(GLOBAL_ACTION_RECENTS)
            4 -> performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS)
            5 -> performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
            10 -> edit { if (it.isEmpty()) it else it.substring(0, it.offsetByCodePoints(it.length, -1)) }
            11 -> findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
                ?.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)
        }
    }

    fun text(s: String) = main.post { edit { it + s } }

    // shortcut: rewrites the focused field and always types at its end; use an input method (IME) for cursor-aware typing.
    private fun edit(change: (String) -> String) {
        val n = findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: return
        val now = if (n.isShowingHintText) "" else n.text?.toString() ?: ""
        n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, change(now))
        })
    }
}
