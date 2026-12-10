#!/bin/sh
# Regenerates every app icon from design/icon.svg: the Mac .icns and the Android adaptive icon layers.
set -e
cd "$(dirname "$0")"
TMP=$(mktemp -d)
swiftc -O render.swift -o "$TMP/render"
# Light (AppIcon) and dark (AppIconDark) Mac icons; the app swaps between them with the system appearance.
for v in "icon AppIcon" "icon-dark AppIconDark"; do
  set -- $v
  mkdir "$TMP/$2.iconset"
  for s in 16 32 128 256 512; do
    "$TMP/render" "$1.svg" "$TMP/$2.iconset/icon_${s}x${s}.png" $s
    "$TMP/render" "$1.svg" "$TMP/$2.iconset/icon_${s}x${s}@2x.png" $((s * 2))
  done
  iconutil -c icns "$TMP/$2.iconset" -o "../mac/$2.icns"
done
python3 make-android-icons.py
rm -rf "$TMP"
echo "icons updated"
