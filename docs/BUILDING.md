# Building DeskReach from source

DeskReach is three apps: the phone app (Kotlin), the Mac app (Swift) and the Windows app (C#). The phone and Mac apps build with the Android SDK and Apple's Command Line Tools; full Xcode isn't needed. The Windows app builds with the .NET 8 SDK alone; Visual Studio isn't needed.

**Contents:** [Requirements](#requirements) · [Phone app](#phone-app) · [Mac app](#mac-app) · [Windows app](#windows-app) · [Icons](#icons) · [Project layout](#project-layout) · [Debugging](#debugging)

## Requirements

| Tool | Version | Install |
|---|---|---|
| macOS | 14 or later | |
| Command Line Tools | Swift 5.9 or later | `xcode-select --install` |
| JDK | 17 | `brew install openjdk@17` |
| Android SDK | platform 35, build-tools 35 | see below |
| adb | any recent | `brew install android-platform-tools` |
| Windows app (on Windows) | .NET 8 SDK | [dotnet.microsoft.com](https://dotnet.microsoft.com/download/dotnet/8.0) or `winget install Microsoft.DotNet.SDK.8` |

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

> **Versioning:** when you change the phone app, raise these together: `versionCode` in `android/app/build.gradle.kts`, `DeviceFinder.phoneAppVersion` in `mac/Sources/DeskReach/Devices.swift`, and `Adb.PhoneAppVersion` in `windows/DeskReach/Adb.cs`. Each computer app updates phones that have an older version.

## Mac app

Build the phone app first (above), then:

```sh
cd mac
./build-app.sh
open build/DeskReach.app
```

`build-app.sh` compiles a release build, runs the self-test (`DeskReach --selftest`), and assembles `build/DeskReach.app` with the app icon and the phone app inside, ad-hoc signed.

The self-test checks video parsing (H.264 and HEVC), the wire encoding, rate control (including that Wi‑Fi hiccups don't cut quality), and the window's resize and resize-handle geometry. It runs on every build.

## Windows app

The Windows app (preview) is C# with WinUI 3 and the Windows App SDK, in `windows/`. It speaks the same protocol to the same phone app as the Mac app; video is decoded in hardware by Windows' own media pipeline, in real-time mode.

On Windows, with the [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0) and the phone app built (copy `app-release.apk` to `windows/DeskReach/DeskReach.apk` so it ships with the app):

```bat
windows\build.cmd arm64
windows\build.cmd x64
```

Each makes a self-contained folder in `windows\out\` that runs without installing anything else (about 63 MB zipped). Users need adb: `winget install Google.PlatformTools`, or an `adb` folder next to `DeskReach.exe`.

If the PC has no HEVC decoder (Microsoft's HEVC Video Extensions), the app asks the phone for H.264.

> **Developing on a Mac:** `windows/dev/` has helpers for a Parallels Windows 11 VM with the repo shared as `deskreach`: `vmbuild.sh` builds, `vmrun.sh` runs (opening the first phone), `vmpublish.sh` makes both zips, and for testing `vmmouse.sh` (move, click, drag), `vmshot.sh` (screenshot), `vmwindows.sh` (list DeskReach's windows) and `vmmovewin.sh` (move one).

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
windows/                     the Windows app (C#, WinUI 3), preview
  DeskReach/
    Wire.cs                  wire protocol and rate control
    Adb.cs                   phones, adb, the phone server
    MirrorConnection.cs, VideoSource.cs
    MirrorWindow.cs          the phone window and its frame (bar and rail)
    KeepShape.cs, ClearGlass.cs
    PickerWindow.cs, PairingWindow.cs, ConnectingView.cs, Brand.cs
  build.cmd
  dev/                       helpers for building and testing in a Windows VM from a Mac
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
| `DR_DEBUG_INPUT=1` | Windows | Logs every touch and key sent (`%LOCALAPPDATA%\DeskReach\input.log`) |
| `DR_OPEN=1` | Windows | Opens the first phone found, for testing |
| `DR_CODEC=avc` | Windows | Ask the phone for H.264 even when HEVC can be decoded |

Run the Mac app with a switch like this:

```sh
DR_DEBUG=1 mac/build/DeskReach.app/Contents/MacOS/DeskReach
```
