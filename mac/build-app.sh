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
cp AppIcon.icns AppIconDark.icns "$APP/Contents/Resources/" # made from design/icon.svg by design/make-icons.sh
cp ../android/app/build/outputs/apk/debug/app-debug.apk "$APP/Contents/Resources/DeskReach.apk"
codesign --force --sign - "$APP"
echo "built $APP"
