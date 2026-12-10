<p align="center">
  <img src="docs/images/icon.png" width="128" alt="DeskReach icon">
</p>

<h1 align="center">DeskReach</h1>

<p align="center"><b>iPhone Mirroring, for Android.</b><br>
Your Android phone in a window on your Mac: low latency, HD, and fully usable with your keyboard, mouse and trackpad. Over a cable or Wi-Fi, with nothing to tap on the phone.</p>

<p align="center">
  <a href="docs/USER-GUIDE.md">User guide</a> ·
  <a href="docs/HOW-IT-WORKS.md">How it works</a> ·
  <a href="docs/BUILDING.md">Build from source</a> ·
  <a href="docs/TROUBLESHOOTING.md">Troubleshooting</a>
</p>

---

Apple's iPhone Mirroring puts your iPhone on your Mac. DeskReach does the same for Android. It opens your phone in a phone-shaped window, you use it with the Mac's keyboard and pointer, and it switches between cable and Wi-Fi as you plug in and unplug.

## Features

**Fast and sharp**
- Hardware HEVC (H.265) video at 60 fps, with H.264 for phones without HEVC. The phone encodes each frame in about 17 ms and the Mac decodes it in 2–3 ms.
- Only the newest frame is ever shown, so there's no backlog. When frames arrive in a burst, the old ones are skipped.
- Over Wi-Fi the video goes straight from phone to Mac, skipping adb's tunnel. Measured: worst-case delay cut from 262 ms to 116 ms.
- Automatic quality on Wi-Fi: the bitrate drops only when the network is really overloaded (not on random Wi-Fi hiccups) and climbs back within seconds. Over the cable you always get full quality.

**Real control, nothing to approve**
- No screen-sharing prompt and no accessibility permission. DeskReach starts its own small program on the phone through adb, the developer connection, as scrcpy does.
- Clicks, drags and trackpad scrolling arrive as real touch and scroll input, with native momentum.
- Type with your Mac keyboard, Urdu, emoji and accents included. ⌘V pastes the Mac clipboard onto the phone. While you're mirroring, the phone's own keyboard stays out of the way, and it comes back the moment you disconnect.

**Cable or Wi-Fi, automatically**
- Plug in once and the phone is also available over Wi-Fi until it restarts. You don't type IP addresses or codes.
- Or pair over Wi-Fi with a QR code (Wireless debugging), the way Android Studio does it.
- Plug in and the open window moves to the cable. Unplug and it carries on over Wi-Fi.

**Feels like a Mac app**
- A phone-shaped window with a frosted-glass frame that grows out of the screen when you hover over the top bar and melts away when you leave. The timing matches iPhone Mirroring (about 200 ms in, 170 ms out).
- Android's buttons sit in the bar: notifications, Back ◁, Home ○, Recents □ and the app drawer, plus a button that turns the phone's own screen off while you keep using it from the Mac.
- Resize from any edge or corner and the phone's shape is kept. Zoom with ⌘+ and ⌘−, or show the phone at its real physical size with ⌘9.
- Light and dark app icons that follow your Mac's appearance.

**A phone app that gets you connected**
- A live status card: *Showing on your Mac*, *Ready for your Mac*, or *Let's connect your Mac*.
- Each setup step opens the exact switch in Settings, highlighted, instead of leaving you to hunt for it.
- Light and dark, in DeskReach's colours; adaptive and themed icons. The Mac app keeps it up to date by itself.
- The phone stays awake while you use it from the Mac, and its own screen timeout comes back afterwards.

<p align="center"><img src="docs/images/bar.png" width="560" alt="The top bar at three window widths"></p>

## Download

Get the latest **DeskReach for Mac** (`DeskReach-mac.zip`) and the **phone app** (`DeskReach-android.apk`) from [Releases](https://github.com/ChromaDiv/deskreach/releases/latest). You only need the Mac app: it installs the phone app itself the first time you connect. The APK is there if you'd rather install it yourself.

The Mac app isn't notarised yet, so the first time, right-click DeskReach ▸ **Open**, or run `xattr -dr com.apple.quarantine DeskReach.app`. You also need adb: `brew install android-platform-tools`.

## Get started

You need a Mac with macOS 14 or later, and an Android 11+ phone with **USB debugging** on (Settings ▸ About phone ▸ tap *Build number* 7 times, then Settings ▸ System ▸ Developer options ▸ USB debugging).

1. [Download](https://github.com/ChromaDiv/deskreach/releases/latest) or [build](docs/BUILDING.md) the Mac app, and open **DeskReach**.
2. Plug your phone in and tap **Allow** on the "Allow USB debugging?" prompt.
3. Click your phone in DeskReach. The first time, DeskReach installs its phone app for you.

That's it: unplug, and the phone keeps working over Wi-Fi.

## Keyboard shortcuts

| | |
|---|---|
| ⌘1 | Home screen |
| ⌘2 | Recent apps |
| ⌘3 | App drawer (opens or closes) |
| ⌘4 | Notifications & Quick Settings (opens or closes) |
| ⌘[ · Esc · right-click | Back |
| ⌘L | Lock phone |
| ⌘B | Turn the phone's own screen off or on |
| ⌘9 | Phone size: the real physical size |
| ⌘0 | Actual size |
| ⌘+ / ⌘− | Zoom in / out |
| ⌘V | Paste the Mac clipboard onto the phone |
| ⌘D | Devices |

## DeskReach and other options

| | DeskReach | iPhone Mirroring | scrcpy |
|---|---|---|---|
| Phones | Android | iPhone | Android |
| Native Mac app | ✓ | ✓ | (terminal tool) |
| Wireless | ✓, switches with the cable | ✓ | manual |
| Nothing to approve on the phone | ✓ | ✓ | ✓ |
| Typing in any language | ✓ | ✓ | partly |
| Phone's own screen off while in use | ✓ | always locked | ✓ |

## Project layout

```
android/   the phone side (Kotlin, no dependencies): the server the Mac starts over adb, and the invisible keyboard
mac/       the Mac app (Swift, AppKit): finding phones, decoding, the window, input
design/    the app icons (SVG) and the script that makes every size and format
docs/      the guides
```

## Status

DeskReach is young and has been tested on a Pixel 8 (Android 17) and an Apple silicon Mac. Reports from other phones are very welcome.

## License

[MIT](LICENSE). Use it, change it, ship it.

---

<sub>DeskReach is an independent project. It is not affiliated with, endorsed by, or sponsored by Apple Inc. or Google LLC. iPhone, iPhone Mirroring and Mac are trademarks of Apple Inc.; Android and Pixel are trademarks of Google LLC.</sub>
