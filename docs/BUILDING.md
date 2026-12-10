# Building DeskReach from source

DeskReach builds with Apple's Command Line Tools and the Android SDK. Full Xcode isn't needed.

**Contents:** [Requirements](#requirements) · [Phone app](#phone-app) · [Mac app](#mac-app) · [Icons](#icons) · [Project layout](#project-layout) · [Debugging](#debugging)

## Requirements

| Tool | Version | Install |
|---|---|---|
| macOS | 14 or later | |
| Command Line Tools | Swift 5.9 or later | `xcode-select --install` |
| JDK | 17 | `brew install openjdk@17` |
| Android SDK | platform 35, build-tools 35 | see below |
| adb | any recent | `brew install android-platform-tools` |

```sh
brew install --cask android-commandlinetools
sdkmanager --sdk_root="$HOME/Library/Android/sdk" "platforms;android-35" "build-tools;35.0.0" "platform-tools"
```

## Phone app

```sh
cd android
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
JAVA_HOME=$(/usr/libexec/java_home -v 17) ./gradlew assembleRelease
```

This makes a small, shrunk APK (about 1.6 MB) at `android/app/build/outputs/apk/release/app-release.apk`. The Mac app bundles it and installs or updates it on phones as needed.

> **Versioning:** when you change the phone app, raise `versionCode` in `android/app/build.gradle.kts` and `DeviceFinder.phoneAppVersion` in `mac/Sources/DeskReach/Devices.swift` together. The Mac app updates phones that have an older version.

## Mac app

Build the phone app first (above), then:

```sh
cd mac
./build-app.sh
open build/DeskReach.app
```

`build-app.sh` compiles a release build, runs the self-test (`DeskReach --selftest`), and assembles `build/DeskReach.app` with the app icon and the phone app inside, ad-hoc signed.

The self-test checks video parsing (H.264 and HEVC), the wire encoding, rate control (including that Wi‑Fi hiccups don't cut quality), and the window's resize and resize-handle geometry. It runs on every build.

## Icons

The Mac icon is **artwork only**, with no background. macOS puts it on its own default background and restyles it for every Icon & widget style (Default, Dark, Clear, Tinted), as it does for any app.

- The artwork's layers (display, stand, phone, screen) live in `design/DeskReach.icon/Assets`, an Icon Composer document that's ready for Xcode.
- Run `design/make-icons.sh` after editing them. It writes `mac/AppIcon.icns` and regenerates the Android adaptive icon (background, foreground and the monochrome layer for themed icons).

## Project layout

```
android/                     the phone side (Kotlin)
  app/src/main/java/…/
    Server.kt                capture, encode, input, keyboard and settings restore (runs as the shell user)
    DeskReachIME.kt          the invisible keyboard
    MainActivity.kt, ui/     the phone app (Jetpack Compose, Material 3)
mac/                         the Mac app (Swift, AppKit + SwiftUI)
  Sources/DeskReach/
    Protocol.swift           wire protocol, codec parsing, rate control, self-test
    MirrorWindow.swift       the phone window
    VideoView.swift, Decoder.swift
    Devices.swift            phones, adb, pairing
    PickerView.swift, PairingView.swift, GlassWindow.swift, ConnectingView.swift
  build-app.sh
design/                      icon sources and scripts
docs/                        guides and screenshots
```

## Debugging

| Switch | Where | Does |
|---|---|---|
| `DR_DEBUG=1` | Mac | Prints decode times and quality changes |
| `DR_DEBUG_INPUT=1` | Mac | Logs every touch sent (`~/Library/Logs/DeskReach/input.log`) and has the phone log every touch received (`/data/local/tmp/deskreach-input.log`) |
| `DR_SHOW_HOVER=1` | Mac | Keeps the bar up and shows every button's hover background |
| `DR_PORT`, `DR_TOKEN` | Phone server | Run a second server alongside a live session |
| `DR_CODEC=avc` | Phone server | Force H.264 |
| `DR_DEBUG=1` | Phone server | Print encode timing |

Run the Mac app with a switch like this:

```sh
DR_DEBUG=1 mac/build/DeskReach.app/Contents/MacOS/DeskReach
```
