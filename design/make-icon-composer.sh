#!/bin/sh
# Renders DeskReach's Mac icons with Apple's own Liquid Glass renderer (ictool, from Icon Composer: no Xcode
# needed). The layered icon is DeskReach.icon (display, stand, phone, screen on macOS's default background).
# Writes mac/Icons/{Default,Dark}.png for the Dock, and mac/AppIcon.icns (Default) for Finder and Launchpad.
# Clear and Tinted are drawn by the app itself (see AppIcon.swift): the renderer bakes a solid backing into them.
set -e
cd "$(dirname "$0")"
ICTOOL="/Applications/Icon Composer.app/Contents/Executables/ictool"
[ -x "$ICTOOL" ] || { echo "Icon Composer isn't installed (developer.apple.com/icon-composer)"; exit 1; }
TMP=$(mktemp -d)
mkdir -p ../mac/Icons
# macOS icons sit in a 1024 canvas with a 100 pt margin around the 824 pt body: render the body, then pad.
render() { # rendition, size-of-canvas
  body=$(( $2 * 824 / 1024 ))
  "$ICTOOL" DeskReach.icon --export-image --output-file "$TMP/body.png" --platform macOS --rendition "$1" \
    --width $body --height $body --scale 1 >/dev/null
  sips -p "$2" "$2" "$TMP/body.png" --out "$TMP/$1-$2.png" >/dev/null
}
for r in Default Dark; do
  render $r 768
  cp "$TMP/$r-768.png" "../mac/Icons/$r.png"
done
mkdir "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  render Default $s;              cp "$TMP/Default-$s.png" "$TMP/AppIcon.iconset/icon_${s}x${s}.png"
  render Default $((s * 2));      cp "$TMP/Default-$((s * 2)).png" "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png"
done
iconutil -c icns "$TMP/AppIcon.iconset" -o ../mac/AppIcon.icns
rm -rf "$TMP"
echo "mac icons rendered with Apple's renderer"
