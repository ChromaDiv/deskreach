# Troubleshooting

**My phone isn't in the list.** Check that USB debugging is on, and that you tapped *Allow* on the phone. Try another cable: some charge only. `adb devices` in Terminal should show the phone as `device`, not `unauthorized`.

**The window is black.** The phone is probably asleep or locked: press its power button. While connected, DeskReach keeps it awake for up to 30 minutes of no input.

**Wi-Fi stopped working after the phone restarted.** That's Android's rule for wireless debugging. Plug in once, or turn Wireless debugging on again (you don't need to pair again).

**"Couldn't connect" over Wi-Fi.** Some networks (guest Wi-Fi, hotels) block devices from talking to each other. DeskReach then falls back to adb's own Wi-Fi connection automatically. If that fails too, use the cable.

**Wi-Fi feels laggy.** Phones save power by sending Wi-Fi in batches, which causes short spikes. For the lowest delay, use the cable. On Wi-Fi, quality drops briefly when the network is overloaded and recovers by itself.

**The phone's keyboard didn't come back.** Open DeskReach and close the window again, or pick your keyboard under Settings ▸ System ▸ Keyboard.

**The phone's screen stayed dark.** Press the phone's power button. ⌘B in DeskReach also toggles it.

**macOS says the app can't be opened.** Builds made on your own Mac open normally. A copy downloaded from elsewhere isn't notarised yet: right-click it ▸ Open, or run `xattr -dr com.apple.quarantine DeskReach.app`.
