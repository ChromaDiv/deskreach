# DeskReach

Shows an Android phone on a Mac and lets you use it with the Mac's mouse, trackpad and keyboard, over a USB cable or Wi-Fi.

- `android/`: the phone app (Kotlin, no dependencies). It captures the screen (MediaProjection), encodes low-latency H.264 (MediaCodec), serves it on TCP port 27183, announces itself over Bonjour (`_deskreach._tcp`), and plays the Mac's input through an accessibility service.
- `mac/`: the Mac app (Swift, AppKit). It finds phones through adb (cable) and Bonjour (Wi-Fi), decodes in hardware (AVSampleBufferDisplayLayer) and shows the phone in a phone-shaped window.

The wire protocol is documented at the top of `mac/Sources/DeskReach/Protocol.swift` and `android/.../MirrorService.kt`. Keep the two in sync.

## Build
- Mac: `mac/build-app.sh` → `mac/build/DeskReach.app` (also runs `DeskReach --selftest`).
- Phone: `cd android && ./gradlew installDebug` with the phone plugged in.

## Use
1. On the phone, open DeskReach, tap **Start sharing**, then **Start now**. Tap **Let my Mac control this phone** once and turn DeskReach on under Accessibility.
2. On the Mac, open DeskReach and pick the phone. Over Wi-Fi, enter the 6-digit code the phone shows (only the first time).

Keys: ⌘1 Home · ⌘2 Back (also Esc or right-click) · ⌘3 Recent apps · ⌘4 Notifications · ⌘L Lock · ⌘V pastes the Mac clipboard.
