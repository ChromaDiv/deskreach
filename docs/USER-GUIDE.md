# DeskReach user guide

Everything DeskReach does, and how to use it, on the Mac and on Windows. If something isn't working, see [Troubleshooting](TROUBLESHOOTING.md).

Where the two differ, the Windows way is given right after the Mac way. Shortcuts use ⌘ on the Mac and Ctrl on Windows.

**Contents**

1. [Before you start](#1-before-you-start)
2. [Connect with a cable](#2-connect-with-a-cable)
3. [Connect over Wi‑Fi](#3-connect-over-wifi)
4. [The phone window on a Mac](#4-the-phone-window-on-a-mac)
5. [The phone window on Windows](#5-the-phone-window-on-windows)
6. [Using your phone from your computer](#6-using-your-phone-from-your-computer)
7. [Your phone while it's connected](#7-your-phone-while-its-connected)
8. [The phone app](#8-the-phone-app)
9. [The app's icon](#9-the-apps-icon)

---

## 1. Before you start

| | Requirement |
|---|---|
| Mac | macOS 14 or later. The downloadable build is for Apple silicon; Intel Macs can [build from source](BUILDING.md). |
| Windows PC | Windows 10 or 11, x64 (Intel or AMD) or Arm64 (Snapdragon and similar). |
| Phone | Android 11 or later |
| On your computer | adb, from Android's platform tools. Mac: `brew install android-platform-tools`. Windows: `winget install Google.PlatformTools`. |
| On the phone | USB debugging (and, for Wi‑Fi without a cable, Wireless debugging) |

### Install DeskReach

- **Mac:** download **DeskReach-mac.zip** from the [latest release](https://github.com/ChromaDiv/deskreach/releases/latest), unzip it and move DeskReach to Applications. The first time, right-click it and choose **Open**, because it isn't notarized yet.
- **Windows:** download **DeskReach-windows-x64.zip**, or **DeskReach-windows-arm64.zip** for Windows on Arm. Unzip it anywhere (your Documents folder, or `C:\Programs\DeskReach`) and run **DeskReach.exe**. Nothing else to install. Windows may say it protected your PC, because the app isn't code-signed yet: choose **More info ▸ Run anyway**. To start it from the Start menu, right-click DeskReach.exe and choose **Pin to Start**.

> **Which Windows download?** Settings ▸ System ▸ About ▸ System type says "x64-based" or "ARM-based".

### Turn on USB debugging

1. Open **Settings ▸ About phone** and tap **Build number** seven times. Android says you're now a developer.
2. Open **Settings ▸ System ▸ Developer options** and turn on **USB debugging**.

> **Tip:** the DeskReach phone app has buttons that open both screens for you, with the right switch highlighted. See [The phone app](#8-the-phone-app).

## 2. Connect with a cable

1. Open **DeskReach** on your computer.
2. Plug in the phone and tap **Allow** on the phone's "Allow USB debugging?" prompt. Tick *Always allow from this computer* so it doesn't ask again.
3. Your phone appears in DeskReach, marked **Cable**. Click it (on the Mac, click **Open**).

<p align="center"><img src="images/connect-window.png" width="360" alt="The connection window listing a phone"></p>

The first time, DeskReach installs its small phone app, and it keeps that app up to date afterwards. The phone's window opens a second or two later, with a connecting screen while the first frame arrives.

## 3. Connect over Wi‑Fi

There are two ways. Both need the phone and your computer on the same Wi‑Fi network.

### Plug in once (easiest)

While the phone is on the cable, DeskReach also opens its connection over your Wi‑Fi. Unplug, and the phone stays in the list marked **Wi‑Fi**. DeskReach reconnects to it by itself, even after you reopen the app, until the phone restarts.

### Pair with a QR code (no cable at all)

1. On the phone, open **Settings ▸ System ▸ Developer options ▸ Wireless debugging** and turn it on.
2. On your computer, click **Pair over Wi‑Fi** at the bottom of the DeskReach window.
3. On the phone, tap **Pair device with QR code** and scan the code.

<p align="center"><img src="images/pair-window.png" width="360" alt="The Pair over Wi-Fi window with a QR code and three steps"></p>

The status line at the bottom follows along: *Waiting for your phone*, then *Pairing*, then *Paired*. The window closes by itself and the phone appears in the list a moment later.

> **On Windows,** the first time adb looks for phones on your network, Windows may ask whether to let it through the firewall. Allow it on private networks, or pairing can't find the phone.

### Switching between cable and Wi‑Fi

You don't need to do anything. With a phone window open:

- **Plug the cable in** and the window moves to the cable within about a second.
- **Unplug it** and the window carries on over Wi‑Fi.

The last frame stays on screen while it switches.

> **About Wireless debugging:** Android switches it off when the phone restarts or joins a different network. Turn it back on (or plug in once) and DeskReach reconnects; you don't need to pair again.

## 4. The phone window on a Mac

<p align="center"><img src="images/window.png" width="300" alt="The phone window on a Mac with its frame and bar showing"></p>

### The bar

Move the pointer to the top of the window and the frame and bar grow out of the phone's screen. Move away, onto the phone or off the window, and they fade back, leaving just the phone. The bar holds:

| Button | Does |
|---|---|
| Phone | Turns the phone's own screen off or on (see [below](#turn-the-phones-screen-off)) |
| ▾ | Opens the notification shade, or closes it if it's open |
| ◁ | Back |
| ○ | Home |
| □ | Recent apps |
| ⊞ | Opens the app drawer, or closes it if it's open |

### Size

- **Resize** from any edge or corner; the phone's shape is kept. With the frame hidden, the resize arrows appear right on the phone screen's rounded edge.
- **View ▸ Zoom In / Zoom Out** (⌘+ / ⌘−) grows or shrinks the window from its top-left corner. Once it reaches the bottom of the screen, it grows upwards.
- **View ▸ Phone Size** (⌘9) shows the phone at its real physical size on your display.
- **View ▸ Actual Size** (⌘0) goes back to the size the window opens at.

There's no full screen, as on iPhone Mirroring. If macOS resizes the window itself (for example, when you drag it to the edge of the screen to tile it), DeskReach fits the phone's shape back into the space it was given.

## 5. The phone window on Windows

<p align="center"><img src="images/windows.png" width="300" alt="The phone window on Windows with its bar and button rail showing"></p>

The window is just the phone. Nothing sits on top of the phone's screen, so taps and swipes anywhere on it, even along the very top edge, go to the phone.

### The bar and the rail

Point at the phone's **top or left edge** and the window grows outward around the phone, which stays exactly where it is:

- **The bar,** above the phone: the phone's name (drag here to move the window), **⋯** (every command, with its shortcut), minimize and close.
- **The rail,** to the left: Back, Home, Recent apps, then the app drawer and notifications. At the bottom, below the jade *DeskReach* panel, the button that turns the phone's screen off; it stays lit while the screen is off.

Move onto the phone, or off the window, and they fold away again. The bar and rail are glass: the desktop shows through them while the window is active. They follow Windows' light or dark mode.

If the phone is against the left or top edge of the screen, it steps aside so the bar and rail fit, then goes back when they fold away.

### Size

- **Resize** from any edge or corner; the phone's shape is kept, and the window stops at the edge of the screen.
- **Ctrl++ / Ctrl+−** zoom in and out.
- **Ctrl+9** shows the phone at its real physical size, using the size your display reports.
- **Ctrl+0** goes back to the size the window opens at.

There's no maximize, for the same reason as on the Mac.

## 6. Using your phone from your computer

| On your computer | On the phone |
|---|---|
| Click | Tap |
| Click and drag | Swipe or drag |
| Hold the click | Long press |
| Two-finger scroll, or the mouse wheel | Scroll |
| Shift + mouse wheel (Windows) | Scroll sideways |
| Right-click or Esc | Back |
| Type | Types into the selected text box, in any language |
| ⌘V (Ctrl+V) | Pastes your computer's clipboard |

### Keyboard shortcuts

Every command is in the **View** menu on the Mac, and in the **⋯** menu in the bar on Windows.

<p align="center"><img src="images/view-menu.png" width="320" alt="DeskReach's View menu on the Mac"></p>

| Mac | Windows | Action |
|---|---|---|
| ⌘1 | Ctrl+1 | Home screen |
| ⌘2 | Ctrl+2 | Recent apps |
| ⌘3 | Ctrl+3 | App drawer (opens or closes) |
| ⌘4 | Ctrl+4 | Notifications & Quick Settings (opens or closes) |
| ⌘[ | Ctrl+[ | Back |
| ⌘L | Ctrl+L | Lock the phone |
| ⌘B | Ctrl+B | Turn the phone's screen off or on |
| ⌘9 | Ctrl+9 | Phone size |
| ⌘0 | Ctrl+0 | Actual size |
| ⌘+ / ⌘− | Ctrl++ / Ctrl+− | Zoom in / out |
| ⌘D | Ctrl+D | Devices |

## 7. Your phone while it's connected

DeskReach changes three things on the phone while it's connected, and puts each one back when it disconnects.

| While connected | Why | Restored |
|---|---|---|
| DeskReach's invisible keyboard is active | So tapping a text box doesn't cover the screen with the phone's keyboard, and so any text (Urdu, emoji) types | Your own keyboard |
| Screen timeout is 30 minutes | So the phone doesn't sleep while you read or resize on your computer | Your own timeout |
| (Optional) the phone's screen is off | So it doesn't light up on your desk | Screen back on |

Each one is saved to a file on the phone before it changes, so it's restored even if a session ends abruptly.

### Turn the phone's screen off

Click the phone button in the bar (Mac) or at the bottom of the rail (Windows), or press **⌘B / Ctrl+B**. The phone's display goes dark but the phone stays awake, and you keep using it from your computer. It comes back on when you disconnect, or when you press the phone's power button.

## 8. The phone app

<p align="center"><img src="images/phone-app.png" width="280" alt="DeskReach's phone app"></p>

Open **DeskReach** on the phone to see:

- **Status:** whether the phone is showing on your computer right now (with a live dot), ready to connect, or still needs setting up.
- **Setup steps,** each with a button that opens the exact switch in Settings, highlighted.
- **On your computer:** what to click next, including QR pairing.
- **This phone:** model, Android version and Wi‑Fi address.

You never need to keep it open; your computer does the mirroring by itself. The same phone app works with the Mac and Windows apps, and either one installs and updates it.

## 9. The app's icon

**Mac:** DeskReach's icon is just its artwork. macOS supplies the background and restyles it for every **Icon & widget style** in System Settings ▸ Appearance (Default, Dark, Clear and Tinted), so it always matches your other icons.

<p align="center">
  <img src="images/icon-light.png" width="140" alt="DeskReach's icon in light mode">
  &nbsp;&nbsp;&nbsp;
  <img src="images/icon-dark.png" width="140" alt="DeskReach's icon in dark mode">
</p>
<p align="center"><sub>Light and Dark</sub></p>

**Windows:** DeskReach.exe carries the light icon for the taskbar and Start. Inside the app, the device list shows the light or dark icon to match Windows' mode.
