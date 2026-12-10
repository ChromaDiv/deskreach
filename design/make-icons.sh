#!/bin/sh
# Regenerates every app icon from design/icon.svg: the Mac .icns and the Android adaptive icon layers.
set -e
cd "$(dirname "$0")"
TMP=$(mktemp -d)
swiftc -O render.swift -o "$TMP/render"
mkdir "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  "$TMP/render" icon.svg "$TMP/AppIcon.iconset/icon_${s}x${s}.png" $s
  "$TMP/render" icon.svg "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png" $((s * 2))
done
iconutil -c icns "$TMP/AppIcon.iconset" -o ../mac/AppIcon.icns
python3 make-android-icons.py
rm -rf "$TMP"
echo "icons updated"
