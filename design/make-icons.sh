#!/bin/sh
# Regenerates every app icon: the Mac icons (rendered by Apple from DeskReach.icon) and the Android adaptive
# icon layers.
set -e
cd "$(dirname "$0")"
./make-icon-composer.sh # the Mac icons, rendered by Apple (Icon Composer)
python3 make-android-icons.py
echo "icons updated"
