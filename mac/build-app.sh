#!/bin/sh
# Builds mac/build/DeskReach.app (ad-hoc signed, runs on this Mac).
set -e
cd "$(dirname "$0")"
swift build -c release
.build/release/DeskReach --selftest
APP=build/DeskReach.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/DeskReach "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
# The phone side, installed on phones that don't have it yet.
mkdir -p "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/" # Apple-rendered, by design/make-icon-composer.sh
cp -R Icons "$APP/Contents/Resources/"   # Dock icons per style, same script
cp ../android/app/build/outputs/apk/release/app-release.apk "$APP/Contents/Resources/DeskReach.apk" # ./gradlew assembleRelease
codesign --force --sign - "$APP"
echo "built $APP"
