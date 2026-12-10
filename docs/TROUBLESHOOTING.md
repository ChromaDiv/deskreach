# Troubleshooting

Find your problem below. If it isn't here, [open an issue](https://github.com/ChromaDiv/deskreach/issues) with your Mac and phone models, Android version, and what you see.

**Contents:** [Connecting](#connecting) · [Wi‑Fi](#wifi) · [The picture](#the-picture) · [Control and typing](#control-and-typing) · [The phone afterwards](#the-phone-afterwards) · [The Mac app](#the-mac-app)

## Connecting

**My phone isn't in the list.**
- Check that **USB debugging** is on (Settings ▸ System ▸ Developer options).
- Unlock the phone and look for an **"Allow USB debugging?"** prompt; tap **Allow**.
- Try another cable or port. Some cables only charge.
- In Terminal, `adb devices` should list the phone as `device`. If it says `unauthorized`, unplug, plug back in and accept the prompt.

**DeskReach says it needs adb.**
Install Android's platform tools: `brew install android-platform-tools`.

**It says "Couldn't connect".**
Close the window and click the phone again. If it keeps happening, unplug the cable and plug it back in, or turn Wireless debugging off and on.

## Wi‑Fi

**The phone isn't listed as Wi‑Fi after I unplug.**
Plug it in once while DeskReach is open; that's what turns on its Wi‑Fi connection. Both need to be on the same network.

**Wi‑Fi stopped working after the phone restarted.**
Android switches wireless debugging off on restart. Plug in once, or turn Wireless debugging back on. You don't need to pair again.

**QR pairing doesn't finish.**
- Both must be on the same Wi‑Fi network.
- Make sure you're on **Pair device with QR code**, not the main Wireless debugging screen.
- If it says *Couldn't pair*, click **Try again**.

**It works on the cable but not on Wi‑Fi.**
Some networks (guest Wi‑Fi, hotels, offices) block devices from talking to each other. DeskReach then falls back to adb's own Wi‑Fi connection automatically. If that's blocked too, use the cable.

**Wi‑Fi feels a little laggy.**
Phones save power by sending Wi‑Fi in batches, which causes short delay spikes. DeskReach lowers quality briefly only when the network is truly overloaded. For the lowest delay, use the cable.

## The picture

**The window is black.**
The phone is asleep or locked. Press its power button, or click and drag on the window to wake it. While connected, DeskReach keeps it awake for up to 30 minutes without input.

**The picture is soft for a moment.**
That's rate control easing off on a busy Wi‑Fi network. It sharpens again within a few seconds.

**There are black bars beside the phone.**
DeskReach fits the window back to the phone's shape after macOS resizes it. If the bars stay, drag a corner slightly.

## Control and typing

**Taps act like long presses.**
Update to the latest version: an early build had a bug that lost the "finger lifted" event. If it still happens, run with `DR_DEBUG_INPUT=1` (see [Building](BUILDING.md#debugging)) and attach both logs to an issue.

**Typing doesn't appear.**
Tap a text box on the phone first, so it has the cursor.

**The notification shade or app drawer doesn't close.**
Use the same button again (▾ or ⊞), or ◁ Back.

## The phone afterwards

**My keyboard didn't come back.**
Open DeskReach and close the phone window again, or choose your keyboard in Settings ▸ System ▸ Keyboard.

**The screen stays dark.**
Press the phone's power button, or press ⌘B in DeskReach.

**The phone sleeps sooner or later than before.**
DeskReach restores your screen timeout when it disconnects. If a session ended abruptly, connecting and disconnecting once puts it back.

## The Mac app

**"DeskReach can't be opened because Apple cannot check it for malicious software."**
The downloadable build isn't notarized yet. Right-click DeskReach ▸ **Open** the first time, or run:

```sh
xattr -dr com.apple.quarantine /Applications/DeskReach.app
```

**The icon looks different from my other icons.**
DeskReach provides only its artwork; macOS adds the background and styles it. If it looks stale after an update, log out and back in to refresh the Dock's icon cache.
