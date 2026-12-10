# Changelog

All notable changes to DeskReach.

## Unreleased

### New
- **DeskReach for Windows (preview).** A native Windows 11 app (WinUI 3, Mica) with the same phone app and protocol: the phone in a window, hardware video decoding, real touch, scroll and typing, a window that's just the phone: point at its top or left edge and the window grows outward with a bar (name, minimize, close) above the phone and a rail of Android's buttons to its left, never covering the phone, then shrinks back when you move onto it, as on the Mac; resizing from any edge or corner that keeps the phone's shape and stops at the screen's edge, Ctrl shortcuts, cable and Wi‑Fi with automatic switching, and plug-in-once Wi‑Fi. Builds for Arm64 and x64. Also on Windows: QR pairing, the silk connecting screen, a menu with every phone command, Phone Size (Ctrl+9), and a screen-off button that stays lit while the phone's screen is off.

## 0.2.0 — 2026-12-10

### New
- **Glass design throughout.** The connection and pairing windows use Liquid Glass, with a header, glass phone cards and a live pairing status.
- **A new look:** jade, graphite and aluminium replace the earlier gradients, across the app, the phone app and the icons.
- **The Mac icon follows macOS.** It's now artwork only; macOS adds its own background and restyles it for every Icon & widget style.
- **Connecting screen** with drifting silk and the phone's name, fading into the phone's screen.
- **View menu** like iPhone Mirroring's: Home Screen ⌘1, Recent Apps ⌘2, App Drawer ⌘3, Notifications ⌘4, Phone Size ⌘9, Actual Size ⌘0, Zoom In ⌘+ and Zoom Out ⌘−.
- **Turn the phone's screen off** (⌘B) while you keep using it from the Mac.
- **Phone stays awake** while connected; its own screen timeout comes back afterwards.
- **Invisible keyboard:** no on-screen keyboard while mirroring, and any text (Urdu, emoji) types and pastes.
- **Cable and Wi‑Fi switch automatically,** with one entry per phone.
- **Phone app:** a live status card, setup steps that open the exact switch in Settings, light and dark themes, and a header with *by ChromaDiv*.
- **The Mac app updates the phone app** when it's out of date.

### Improved
- Lower latency: HEVC video, hardware decoding off the main thread, newest-frame-only display, 60 fps cap.
- Over Wi‑Fi, video goes straight to the Mac, skipping adb's tunnel (worst-case delay 262 → 116 ms).
- Rate control reacts only to real network overload, not Wi‑Fi hiccups; it's off on the cable.
- The bar and frame animate like iPhone Mirroring's: they grow out of the screen and fade back.
- Resizing is smooth from every edge and corner, keeps the phone's shape, and holds a minimum size so the bar buttons always fit.
- The phone app is 1.6 MB (shrunk release build).

### Fixed
- Taps and swipes could act as long presses after a phone window had connected.
- Opening an already-open app drawer or notification shade scrolled it instead of closing it.
- The phone kept sleeping during long Mac sessions.
- Window shape could break when macOS tiled the window.

## 0.1.0

The first release: an Android phone in a window on a Mac, over a cable or Wi‑Fi, with HEVC video, real touch and keyboard input, plug-in-once Wi‑Fi and QR pairing.
