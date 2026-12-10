<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-dark.png">
    <img src="docs/images/icon-light.png" width="112" alt="DeskReach icon">
  </picture>
</p>

<h1 align="center">DeskReach</h1>

<p align="center">
  <strong>iPhone Mirroring, for Android.</strong><br>
  Your Android phone in a window on your Mac or Windows PC. Use it with your keyboard, mouse and trackpad,<br>
  over a cable or Wi‑Fi, with nothing to approve on the phone.
</p>

<p align="center">
  <a href="https://github.com/ChromaDiv/deskreach/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/ChromaDiv/deskreach?style=flat-square&label=release&color=17C98B"></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-22252C?style=flat-square&logo=apple">
  <img alt="Windows 10 or 11, preview" src="https://img.shields.io/badge/Windows-10%20%7C%2011%20preview-22252C?style=flat-square&logo=windows">
  <img alt="Android 11 or later" src="https://img.shields.io/badge/Android-11%2B-22252C?style=flat-square&logo=android">
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-22252C?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://github.com/ChromaDiv/deskreach/releases/latest"><b>Download</b></a> ·
  <a href="docs/USER-GUIDE.md">User guide</a> ·
  <a href="docs/HOW-IT-WORKS.md">How it works</a> ·
  <a href="docs/TROUBLESHOOTING.md">Troubleshooting</a> ·
  <a href="docs/BUILDING.md">Build from source</a>
</p>

<p align="center">
  <img src="docs/images/hero.png" width="860" alt="DeskReach's connection window and an Android phone in a window on a Mac">
</p>

---

## Why DeskReach

On a Mac, an iPhone opens in a window and works like any other app. Android owners have had a terminal tool and a plain window. DeskReach closes that gap: a native app that feels the way iPhone Mirroring does, built for Android phones, on the Mac and on Windows.

- **It's fast.** Video is hardware-encoded on the phone and hardware-decoded on your computer, and DeskReach never queues old frames. You always see the newest one.
- **It's real control.** Clicks, drags and scrolling reach Android as genuine touch and scroll input, not simulated gestures. Typing goes in at the cursor, in any language.
- **It gets out of the way.** No screen-sharing prompt, no accessibility permission, no app to keep open on the phone. Plug in once and it also works over Wi‑Fi.

## Features

### A window that feels at home

<img src="docs/images/window.png" width="290" align="right" alt="The phone window on a Mac, with its frame and bar showing">

- **Just the phone,** with deep rounded corners. Point at the top of the window and a glass frame and bar grow out of the phone's screen; move away and they melt back. On the Mac the timing matches iPhone Mirroring: 200 ms in, 170 ms out.
- **Android's buttons in the bar:** notifications, Back, Home, Recent apps and the app drawer, plus one that turns the phone's own screen off.
- **Resize from any edge or corner** and the phone's shape is kept.
- **Zoom** with ⌘+ and ⌘− (Ctrl on Windows), or show the phone at its **real physical size** with ⌘9 (Ctrl+9).
- **No full screen,** as on iPhone Mirroring: a phone-shaped window can't fill a display.

<br clear="right">

### Fast, sharp video

| | |
|---|---|
| Codec | HEVC (H.265) with H.264 fallback, in hardware on both ends |
| Frame rate | Up to 60 fps |
| Resolution | Up to 1920 px on the long side |
| Phone encode time | ~17 ms per frame (Pixel 8) |
| Mac decode time | 2–3 ms per frame |
| Over Wi‑Fi | Video goes straight from phone to computer, skipping adb's tunnel. Worst-case delay **262 → 116 ms** |
| On a busy network | The bitrate eases off only when the network is truly overloaded, then climbs back by itself |

### Control that behaves like touch

- **Click** to tap, **drag** to swipe, **scroll** with the trackpad or mouse wheel.
- **Type** with your keyboard in any language, including Urdu, emoji and accents. **⌘V** (Ctrl+V on Windows) pastes your computer's clipboard onto the phone.
- While you're connected, the phone's on-screen keyboard stays out of the way; your own keyboard comes back the moment you disconnect.

### Cable or Wi‑Fi, without thinking about it

<img src="docs/images/connect-window.png" width="300" align="right" alt="The connection window listing a phone">

- **Plug in once** and the phone is also reachable over Wi‑Fi until it restarts. No IP addresses, no codes.
- **Or pair over Wi‑Fi with a QR code,** the way Android Studio does it.
- **It switches by itself.** Plug the cable in and an open window moves to it; unplug and it carries on over Wi‑Fi.
- **It installs and updates its phone app for you** the first time you connect.

<br clear="right">

### Considerate with your phone

<img src="docs/images/connecting.png" width="250" align="right" alt="The connecting screen: drifting silk and the phone's name">

- **A calm connecting screen,** with drifting silk and the phone's name, while the first frame arrives.
- **Turn the phone's screen off** (⌘B, Ctrl+B) while you keep using it from your computer. It comes back on when you disconnect.
- **It stays awake** while you work from your computer, then puts your own screen timeout back.
- **Everything it changes is restored,** keyboard, screen timeout and screen power, even if a session ends abruptly.

<br clear="right">

### A companion app on the phone

<img src="docs/images/phone-app.png" width="230" align="right" alt="DeskReach's phone app showing that the phone is connected">

The phone app is optional; your computer does the mirroring by itself. The app shows whether the phone is connected right now, and walks you through setup with buttons that open the exact switch you need in Settings, highlighted.

<br clear="right">

## On Windows

<img src="docs/images/windows.png" width="270" align="right" alt="DeskReach on Windows 11: the phone with its bar and button rail showing">

DeskReach for Windows (preview) is a native Windows 10 and 11 app on the same phone app, designed for Windows rather than copied from the Mac:

- **Just the phone,** until you point at its top or left edge. Then the window grows outward: a bar above the phone (its name, a menu of every command, minimize and close) and a rail of Android's buttons to its left. They never cover the screen, and they melt away when you move back onto the phone.
- **Glass that follows Windows:** translucent acrylic, light and dark versions that switch with Windows' mode, and a jade panel on the rail with *DeskReach by ChromaDiv*.
- **Ctrl shortcuts** for everything (see below), Phone Size with Ctrl+9, and resizing that keeps the phone's shape.
- **Cable or Wi‑Fi,** switching by itself, with plug-in-once Wi‑Fi and QR pairing.

<br clear="right">

## Quick start

**You need** an Android phone with Android 11 or later, and adb on your computer.

<table>
<tr><th>Mac</th><th>Windows</th></tr>
<tr valign="top"><td>

macOS 14 or later (Apple silicon for the downloadable build).

```sh
brew install android-platform-tools
```

[Download](https://github.com/ChromaDiv/deskreach/releases/latest) **DeskReach-mac.zip**, unzip it and open DeskReach. The first time, right-click it and choose **Open**: it isn't notarized yet.

</td><td>

Windows 10 or 11.

```bat
winget install Google.PlatformTools
```

[Download](https://github.com/ChromaDiv/deskreach/releases/latest) **DeskReach-windows-x64.zip** (most PCs) or **-arm64.zip** (Snapdragon and other Arm PCs), unzip it anywhere and run **DeskReach.exe**. Nothing to install. It isn't code-signed yet: if Windows says it protected your PC, choose **More info ▸ Run anyway**.

</td></tr>
</table>

Then:

1. **On the phone,** turn on USB debugging: Settings ▸ About phone ▸ tap **Build number** 7 times, then Settings ▸ System ▸ Developer options ▸ **USB debugging**.
2. **Plug the phone in,** tap **Allow** on the phone, and click it in DeskReach.

That's all. Unplug whenever you like and it keeps working over Wi‑Fi. The [user guide](docs/USER-GUIDE.md) covers everything else.

## Keyboard shortcuts

<img src="docs/images/view-menu.png" width="300" align="right" alt="DeskReach's View menu on the Mac with every phone command and its shortcut">

Every command is also in the **View** menu on the Mac, and in the **⋯** menu in the phone window's bar on Windows.

| Mac | Windows | Action |
|---|---|---|
| ⌘1 | Ctrl+1 | Home screen |
| ⌘2 | Ctrl+2 | Recent apps |
| ⌘3 | Ctrl+3 | App drawer (opens or closes) |
| ⌘4 | Ctrl+4 | Notifications & Quick Settings (opens or closes) |
| ⌘[ · Esc · right-click | Ctrl+[ · Esc · right-click | Back |
| ⌘L | Ctrl+L | Lock the phone |
| ⌘B | Ctrl+B | Turn the phone's screen off or on |
| ⌘9 | Ctrl+9 | Phone size: its real physical size |
| ⌘0 | Ctrl+0 | Actual size |
| ⌘+ / ⌘− | Ctrl++ / Ctrl+− | Zoom in / out |
| ⌘V | Ctrl+V | Paste your computer's clipboard onto the phone |
| ⌘D | Ctrl+D | Devices |

<br clear="right">

## How it compares

| | DeskReach | iPhone Mirroring | scrcpy |
|---|:---:|:---:|:---:|
| Phones | Android | iPhone | Android |
| Native Mac app | ✓ | ✓ | terminal tool |
| Native Windows app | ✓ (preview) | no | terminal tool |
| Wireless, switching with the cable | ✓ | ✓ | manual |
| Nothing to approve on the phone | ✓ | ✓ | ✓ |
| Typing in any language | ✓ | ✓ | partly |
| Phone's own screen off while in use | ✓ | always locked | ✓ |
| Price | free, open source | free, Apple devices only | free, open source |

## FAQ

**Do I need to keep an app open on the phone?**<br>
No. Your computer starts what it needs through Android's developer connection.

**Why does it need USB debugging?**<br>
It's the only way Android lets a computer show and control the screen without asking every time. scrcpy, Android Studio and other mirroring tools work the same way. [SECURITY.md](SECURITY.md) explains what that means for you.

**Does it work without a cable?**<br>
Yes: plug in once, or pair with a QR code. Wireless debugging switches itself off when the phone restarts, so after a restart plug in once more or turn it back on.

**Will it work with my phone?**<br>
Any phone with Android 11 or later should work. It's been tested most on a Pixel 8 running Android 17; reports from other phones are very welcome.

**Which Windows download do I need?**<br>
**x64** for almost every PC (Intel or AMD). **arm64** for Windows on Arm, such as Snapdragon laptops. Not sure? Settings ▸ System ▸ About shows "x64-based" or "ARM-based" under System type.

**Is the Windows app finished?**<br>
It's a preview: everything above works, but it has been tested on fewer PCs than the Mac app has Macs. Reports are very welcome.

**Intel Mac?**<br>
Build from source for now ([Building](docs/BUILDING.md)). The downloadable Mac build is for Apple silicon.

**Sound?**<br>
Not yet. It's on the roadmap.

## Privacy and security

Nothing leaves your network. Video and input go directly between your phone and your computer, over the cable or your local Wi‑Fi, with no server in between. A Wi‑Fi connection needs a one-time key made fresh for each session. There's no analytics and no tracking. [SECURITY.md](SECURITY.md) has the details and how to report a problem.

## Roadmap

- [x] Windows app (preview)
- [ ] Phone audio on your computer
- [ ] Drag and drop files between computer and phone
- [ ] Notarized, universal (Intel and Apple silicon) Mac build
- [ ] Code-signed Windows build
- [ ] Clipboard sync in both directions
- [ ] Encrypted Wi‑Fi stream

## Documentation

| | |
|---|---|
| [User guide](docs/USER-GUIDE.md) | Every feature, step by step, on Mac and Windows |
| [How it works](docs/HOW-IT-WORKS.md) | Architecture, video pipeline, wire protocol |
| [Troubleshooting](docs/TROUBLESHOOTING.md) | Common problems and fixes |
| [Building](docs/BUILDING.md) | Build every app from source |
| [Changelog](CHANGELOG.md) | What changed in each release |
| [Contributing](CONTRIBUTING.md) | How to help |
| [Security](SECURITY.md) | What DeskReach can access, and reporting issues |

## License

[MIT](LICENSE) © ChromaDiv

---

<sub>DeskReach is an independent project. It is not affiliated with, endorsed by, or sponsored by Apple Inc., Google LLC or Microsoft Corporation. iPhone, iPhone Mirroring and Mac are trademarks of Apple Inc.; Android and Pixel are trademarks of Google LLC; Windows is a trademark of Microsoft Corporation.</sub>
