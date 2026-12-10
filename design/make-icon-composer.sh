#!/bin/sh
# Renders DeskReach's Mac icons with Apple's own Liquid Glass renderer (ictool, from Icon Composer: no Xcode
# needed). The layered icon is DeskReach.icon (display, stand, phone, screen on macOS's default background).
# Writes mac/Icons/{Default,Dark,ClearLight,ClearDark}.png for the Dock, and mac/AppIcon.icns (Default) for
# Finder and Launchpad. Tinted is drawn by the app itself (see AppIcon.swift).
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
# Clear: the renderer always draws a solid backing, where the live Dock has see-through glass. Keep only the
# artwork (full render minus a backing-only render); the app puts it on real see-through glass.
swiftc -O glyph-only.swift -o "$TMP/glyph-only"
mkdir -p "$TMP/Backing.icon/Assets"
printf '{ "groups" : [ ], "supported-platforms" : { "squares" : [ "macOS" ] } }\n' > "$TMP/Backing.icon/icon.json"
for r in ClearLight ClearDark; do
  "$ICTOOL" DeskReach.icon --export-image --output-file "$TMP/full.png" --platform macOS --rendition $r --width 618 --height 618 --scale 1 >/dev/null
  "$ICTOOL" "$TMP/Backing.icon" --export-image --output-file "$TMP/backing.png" --platform macOS --rendition $r --width 618 --height 618 --scale 1 >/dev/null
  "$TMP/glyph-only" "$TMP/full.png" "$TMP/backing.png" "$TMP/glyph.png"
  sips -p 768 768 "$TMP/glyph.png" --out "../mac/Icons/$r-glyph.png" >/dev/null
done
rm -f ../mac/Icons/ClearLight.png ../mac/Icons/ClearDark.png
mkdir "$TMP/AppIcon.iconset"
for s in 16 32 128 256 512; do
  render Default $s;              cp "$TMP/Default-$s.png" "$TMP/AppIcon.iconset/icon_${s}x${s}.png"
  render Default $((s * 2));      cp "$TMP/Default-$((s * 2)).png" "$TMP/AppIcon.iconset/icon_${s}x${s}@2x.png"
done
iconutil -c icns "$TMP/AppIcon.iconset" -o ../mac/AppIcon.icns
rm -rf "$TMP"
echo "mac icons rendered with Apple's renderer"
