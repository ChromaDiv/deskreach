# How it works

```
 Mac (DeskReach.app)                                 Android phone
 ┌──────────────────────────┐   adb (cable or Wi-Fi)  ┌──────────────────────────────┐
 │ DeviceFinder             │ ──────────────────────▶ │ app_process … Server (shell) │
 │   adb devices, forward,  │   starts the server     │   virtual display ─▶ encoder │
 │   pairing                │                         │   (HEVC/H.264, 60 fps)       │
 │ MirrorConnection  ◀──────┼──── video, TCP ─────────┤   input injection            │
 │   VideoToolbox decode    │                         │   DeskReachIME (keyboard)    │
 │ VideoView, window ───────┼──── touches, keys ─────▶│                              │
 └──────────────────────────┘                         └──────────────────────────────┘
```

## Why no screen-sharing prompt

A normal Android app can only record the screen after you approve a "start sharing" prompt, and can only tap and type through the accessibility service, which is slow. DeskReach instead asks adb, the developer connection, to start `Server` from its own app package as the **shell user**. That user may create a mirror of the screen (a hidden `DisplayManager.createVirtualDisplay`) and inject input (`InputManagerGlobal.injectInputEvent`), with no prompt. This is the same approach scrcpy takes, written from scratch for DeskReach.

## Video

- **Phone:** the virtual display draws into a `MediaCodec` encoder surface. The encoder settings are tuned for low delay: realtime priority, no B-frames, at most 60 fps, and the previous frame repeated every 100 ms when the screen is still. HEVC when the phone has it (about 40% fewer bits for the same picture), otherwise H.264. The long side is capped at 1920 px: tested on a Pixel 8, full resolution made Wi-Fi delay spikes worse.
- **Network:** over the cable, through `adb forward`. Over Wi-Fi, straight from phone to Mac over TCP (adb's tunnel delivered frames in bursts), protected by a one-time 6-character token passed to the server when it starts.
- **Mac:** VideoToolbox decodes each frame (2–3 ms) on the network queue. Only the newest decoded frame is handed to the window's layer; older ones are dropped, never queued.
- **Rate control (Wi-Fi):** the Mac measures each frame's lateness. If even the least-late frame in a 0.3 s window is over 40 ms late, the network is overloaded: the phone's bitrate is cut 30% on the fly. After two calm seconds it climbs back 10% at a time. Single late frames (Wi-Fi power-save hiccups) are ignored.

## Input

Touches and scrolls become `MotionEvent`s, and keys become `KeyEvent`s, injected asynchronously so they never wait on the app. Text and delete/enter go through **DeskReachIME**, an invisible keyboard switched on while a Mac is connected. That way any text (Urdu, emoji) arrives in order, and no on-screen keyboard pops up. The phone's own keyboard is saved to a file and restored on disconnect.

## Wire protocol (TCP, big-endian)

| Direction | Message |
|---|---|
| Mac → phone | `"DRK1"` + 6-byte token (handshake) |
| phone → Mac | `"DRK1"` + status (0 ok, 1 wrong token) |
| phone → Mac | type u8 (1 config, 2 frame, 3 keyframe), pts i64 µs, length u32, payload. Config: width u16, height u16, then the parameter sets |
| Mac → phone | 1 touch(action u8, x f32, y f32) · 2 key(u8) · 3 text(u16 length, UTF-8) · 4 scroll(x, y, dx, dy f32) · 5 request keyframe · 6 quality(percent u8) |

Keys: 1 back, 2 home, 3 recents, 4 notifications (toggle), 5 power, 7 app drawer (toggle), 8 phone screen off, 9 on, 10 delete, 11 enter. Coordinates are 0–1 of the screen.

The two ends are `mac/Sources/DeskReach/Protocol.swift` and `android/app/src/main/java/com/mymaclab/deskreach/Server.kt`; keep them in sync.

## Restoring the phone

While connected, the server changes three things on the phone: the keyboard, the screen timeout, and (on request) the screen's power. Each is put back in a `finally` block when the Mac disconnects. The keyboard and the timeout are also saved to files in `/data/local/tmp`, so a server that was killed is cleaned up by the next one.
