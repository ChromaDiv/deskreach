# Building from source

## Requirements

- macOS 14 or later, with the Xcode Command Line Tools (`xcode-select --install`). Full Xcode isn't needed.
- JDK 17, the Android SDK (platform 35, build-tools 35) and platform-tools (adb). With Homebrew:

```sh
brew install openjdk@17 android-platform-tools
brew install --cask android-commandlinetools
sdkmanager --sdk_root="$HOME/Library/Android/sdk" "platforms;android-35" "build-tools;35.0.0" "platform-tools"
```

## Phone app

```sh
cd android
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
JAVA_HOME=$(/usr/libexec/java_home -v 17) ./gradlew assembleRelease   # small, shrunk build; the Mac app bundles it
```

When you change the phone app, raise `versionCode` in `android/app/build.gradle.kts` and `DeviceFinder.phoneAppVersion` on the Mac together: the Mac app updates phones that have an older version.

## Mac app

```sh
cd mac
./build-app.sh        # builds, runs the self-test, writes build/DeskReach.app (with the phone app inside)
open build/DeskReach.app
```

`build-app.sh` runs `DeskReach --selftest` on every build. It checks the video parsing, the wire encoding, the rate control, and the window's resize and resize-handle geometry.

## Icons

The Mac icon is an Icon Composer document, `design/DeskReach.icon` (layers in its `Assets` folder, on macOS's default background). `design/make-icons.sh` has Apple render it in each style with Icon Composer's `ictool` (install [Icon Composer](https://developer.apple.com/icon-composer/); Xcode isn't needed) and writes `mac/Icons/` and `mac/AppIcon.icns`. It also regenerates the Android adaptive icon (`make-android-icons.py`).

## Debugging

- `DR_DEBUG=1 mac/build/DeskReach.app/Contents/MacOS/DeskReach` prints decode times and quality changes.
- `DR_SHOW_HOVER=1` keeps the bar up and shows every button's hover background.
- On the phone, the server accepts `DR_PORT`, `DR_TOKEN`, `DR_CODEC=avc` and `DR_DEBUG=1` (encode timing), so you can run a second server alongside a live session for testing.
