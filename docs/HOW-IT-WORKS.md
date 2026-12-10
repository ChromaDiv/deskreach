# How DeskReach works

A technical tour for the curious and for contributors: how a phone screen reaches a Mac window in a few tens of milliseconds, how your clicks get back, and why no prompt is needed.

**Contents:** [Architecture](#architecture) · [Connecting](#connecting) · [Why no prompt](#why-no-screen-sharing-prompt) · [Video](#video) · [Rate control](#rate-control) · [Input](#input) · [Restoring the phone](#restoring-the-phone) · [Wire protocol](#wire-protocol) · [Source map](#source-map)

## Architecture

```mermaid
flowchart LR
  subgraph Mac["Mac · DeskReach.app (Swift, AppKit)"]
    DF["DeviceFinder<br/>adb devices · forward · pairing"]
    MC["MirrorConnection<br/>TCP, network queue"]
    VT["VideoToolbox<br/>hardware decode"]
    VV["VideoView<br/>newest frame → layer"]
    IN["Mouse · trackpad · keyboard"]
  end
  subgraph Phone["Android phone"]
    SV["Server<br/>(app_process, shell user)"]
    VD["Virtual display<br/>mirror of the screen"]
    EN["MediaCodec<br/>HEVC / H.264 encoder"]
    IJ["Input injection"]
    IME["DeskReachIME<br/>invisible keyboard"]
  end
  DF -- "adb: start server" --> SV
  VD --> EN --> SV
  SV -- "video" --> MC --> VT --> VV
  IN --> MC -- "touches · keys · text" --> SV
  SV --> IJ
  SV --> IME
```

DeskReach has two halves that talk over one TCP connection:

- **The Mac app** finds phones, starts the phone side, decodes and shows the video, and sends your input back.
- **The phone side** is a small server, packaged inside the DeskReach phone app, that the Mac starts through adb. It mirrors the screen into a hardware encoder and plays your input into Android.

## Connecting

```mermaid
sequenceDiagram
  participant M as Mac app
  participant A as adb
  participant S as Server (phone)
  M->>A: install or update the phone app if needed
  M->>A: shell: start Server (with a one-time token over Wi‑Fi)
  A->>S: app_process … Server
  M->>S: TCP: "DRK1" + token
  S-->>M: "DRK1" + ok
  Note over S: keyboard → DeskReachIME,<br/>screen timeout → 30 min
  S-->>M: config (size, codec parameters)
  loop every frame
    S-->>M: frame
  end
  M->>S: touches, keys, text, quality
  Note over S: on disconnect: keyboard, timeout<br/>and screen power restored
```

- **Over the cable** the Mac reaches the server through `adb forward`.
- **Over Wi‑Fi** the Mac connects straight to the phone's address. adb's own Wi‑Fi tunnel delivered frames in bursts, with worst-case delays up to 262 ms. Direct, the worst case is 116 ms. The server only accepts a Mac that sends the 6-character token it was started with, made fresh for each session. If the network blocks direct connections, the Mac falls back to the adb tunnel by itself.
- **One entry per phone.** Each adb connection is matched to the phone's own serial number, so a phone on both cable and Wi‑Fi appears once, and the open window always uses the best connection (the cable wins).

## Why no screen-sharing prompt

A normal Android app can only record the screen after you approve a "start sharing" prompt, and can only tap and type through the accessibility service, which is slow. DeskReach instead asks adb to run `Server` from its own app package as the **shell user**. That user may create a mirror of the screen (the hidden `DisplayManager.createVirtualDisplay`) and inject input (`InputManagerGlobal.injectInputEvent`) with no prompt. scrcpy takes the same approach; DeskReach's implementation is written from scratch.

## Video

| Stage | Where | What happens |
|---|---|---|
| Capture | Phone | A virtual display mirrors the phone's screen straight into the encoder's input surface: no copies. |
| Encode | Phone | `MediaCodec`, tuned for delay rather than size: realtime priority, no B‑frames, at most 60 fps, the last frame repeated every 100 ms when the screen is still. HEVC when available (~40% fewer bits for the same picture), otherwise H.264. ~17 ms per frame on a Pixel 8. |
| Send | Phone → Mac | One write per frame (header and data together), with Nagle's algorithm off. |
| Decode | Mac | VideoToolbox, in hardware, on the network queue: 2–3 ms per frame. |
| Show | Mac | The newest decoded frame goes straight into a layer, as an IOSurface. If frames arrive in a burst, only the newest is drawn; older ones are dropped, never queued. |

The long side is capped at 1920 px. On a Pixel 8, sending full resolution (1080 × 2400) made Wi‑Fi delay spikes clearly worse for no visible gain at window size.

## Rate control

Over Wi‑Fi, the Mac measures how late each frame arrives compared with the least-late frame recently (which cancels out the clock difference between phone and Mac).

- **A standing delay means overload.** If even the least-late frame in a 0.3 s window is over 40 ms late, a queue has built up: the Mac asks the phone to cut its bitrate by 30%, which the encoder applies on the fly.
- **Single late frames are ignored.** About 7% of frames on a typical home network arrive 70–105 ms late because of the phone's Wi‑Fi power saving, and a lower bitrate wouldn't help those.
- **Recovery is gentle.** After two calm seconds the bitrate climbs back 10% at a time.

Over the cable, rate control is off: there's always room for full quality.

## Input

| From the Mac | Becomes on the phone |
|---|---|
| Click, drag | Touch `MotionEvent`s (down, move, up) |
| Trackpad scroll | Mouse-wheel `ACTION_SCROLL` with fractional amounts, so momentum feels native |
| Keys (Back, Home, …) | `KeyEvent`s |
| Typing and ⌘V | Text sent to DeskReachIME, which commits it into the selected text box |

Events are injected asynchronously, so they never wait on the app. Text, Delete and Return go through **DeskReachIME**, an invisible input method switched on while a Mac is connected. Any text arrives exactly, in order with deletes, and no on-screen keyboard covers the screen.

## Restoring the phone

While a Mac is connected, the server changes three things, and restores each in a `finally` block when the connection ends:

| Setting | While connected | Saved to |
|---|---|---|
| Keyboard | DeskReachIME | `/data/local/tmp/deskreach-ime` |
| Screen timeout | 30 minutes | `/data/local/tmp/deskreach-timeout` |
| Display power | off, if you chose it | (restored directly) |

Because the keyboard and timeout are saved to files first, a server that was killed before it could restore is cleaned up by the next one.

## Wire protocol

One TCP connection, big-endian.

| Direction | Message |
|---|---|
| Mac → phone | `"DRK1"` + 6-byte token (handshake) |
| phone → Mac | `"DRK1"` + status (0 ok, 1 wrong token) |
| phone → Mac | type `u8` (1 config, 2 frame, 3 keyframe), pts `i64` µs, length `u32`, payload. Config payload: width `u16`, height `u16`, then the codec's parameter sets (H.264 SPS/PPS or HEVC VPS/SPS/PPS) |
| Mac → phone | 1 touch(action `u8`, x `f32`, y `f32`) · 2 key(`u8`) · 3 text(length `u16`, UTF‑8) · 4 scroll(x, y, dx, dy `f32`) · 5 request keyframe · 6 quality(percent `u8`) |

Keys: 1 back, 2 home, 3 recents, 4 notifications (toggle), 5 power, 7 app drawer (toggle), 8 phone screen off, 9 phone screen on, 10 delete, 11 enter. Coordinates are 0–1 of the screen.

## Source map

| | |
|---|---|
| `mac/Sources/DeskReach/Protocol.swift` | Wire protocol, codec parsing, rate control, self-test |
| `mac/Sources/DeskReach/MirrorConnection.swift` | One TCP session |
| `mac/Sources/DeskReach/Decoder.swift`, `VideoView.swift` | Decoding, display, input |
| `mac/Sources/DeskReach/MirrorWindow.swift` | The phone window: frame, bar, resizing, zoom, connecting |
| `mac/Sources/DeskReach/Devices.swift` | Finding phones, adb, pairing, installing the phone app |
| `mac/Sources/DeskReach/PickerView.swift`, `PairingView.swift`, `GlassWindow.swift` | The connection and pairing windows |
| `android/…/Server.kt` | The phone side: capture, encode, input, keyboard, restoring |
| `android/…/DeskReachIME.kt` | The invisible keyboard |
| `android/…/MainActivity.kt`, `ui/` | The phone app |

`Protocol.swift` and `Server.kt` are the two ends of the protocol; keep them in sync.
