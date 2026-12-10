#!/usr/bin/env python3
"""Writes the Android adaptive icon (background, foreground, monochrome) as vector drawables, from the same
shapes as the Mac icon (design/DeskReach.icon). Foreground and monochrome are scaled into the adaptive icon's 66 dp safe circle."""
import os
RES = os.path.join(os.path.dirname(__file__), "../android/app/src/main/res")

def rrect(x, y, w, h, r):
    return (f"M{x+r},{y} h{w-2*r} a{r},{r} 0 0 1 {r},{r} v{h-2*r} a{r},{r} 0 0 1 {-r},{r} "
            f"h{-(w-2*r)} a{r},{r} 0 0 1 {-r},{-r} v{-(h-2*r)} a{r},{r} 0 0 1 {r},{-r} z")

def lin(x1, y1, x2, y2, stops):
    s = "".join(f'<item android:offset="{o}" android:color="{c}"/>' for o, c in stops)
    return (f'<aapt:attr name="android:fillColor"><gradient android:type="linear" android:startX="{x1}" '
            f'android:startY="{y1}" android:endX="{x2}" android:endY="{y2}">{s}</gradient></aapt:attr>')

def path(d, fill="", color=None, alpha=None, extra=""):
    attrs = f'android:pathData="{d}"'
    if color: attrs += f' android:fillColor="{color}"'
    if alpha is not None: attrs += f' android:fillAlpha="{alpha}"'
    return f'<path {attrs} {extra}>{fill}</path>' if fill else f'<path {attrs} {extra}/>'

HEAD = ('<vector xmlns:android="http://schemas.android.com/apk/res/android" '
        'xmlns:aapt="http://schemas.android.com/aapt" android:width="108dp" android:height="108dp" '
        'android:viewportWidth="{v}" android:viewportHeight="{v}">')
# The glyph (display + phone) sits around (495, 544) in the 1024 design; scaled into the safe circle at 512.
GROUP = ('<group android:pivotX="493" android:pivotY="536" android:scaleX="0.8" android:scaleY="0.8" '
         'android:translateX="19" android:translateY="-24">')

def write(name, body):
    os.makedirs(os.path.join(RES, "drawable"), exist_ok=True)
    with open(os.path.join(RES, "drawable", name), "w") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n' + body + "\n")

# Background: the light icon's glossy aluminium (white at the top to soft grey), shaded toward the bottom.
write("ic_launcher_background.xml", HEAD.format(v=108) +
      path("M0,0h108v108h-108z", lin(0, 0, 0, 108, [(0, "#FFFFFFFF"), (1, "#FFE3E6EC")])) +
      path("M0,60h108v48h-108z", lin(0, 60, 0, 108, [(0, "#00000000"), (1, "#12000000")])) +
      "</vector>")

# Foreground: the light icon's glyph. A graphite display with a dark screen and a glare, an aluminium stand,
# and a graphite phone whose screen glows jade; a soft shadow beneath (vectors have no blur, so it's layered).
def shadow(x, y, w, h, r):
    return "".join(path(rrect(x + d, y + 10 + d, w - 2 * d, h - 2 * d, r), color="#0A000000") for d in (-8, -4, 0, 4, 8))

write("ic_launcher_foreground.xml", HEAD.format(v=1024) + GROUP +
      shadow(214, 280, 556, 372, 40) + shadow(572, 418, 214, 390, 52) +
      path("M436,628 h96 l18,62 h-132 z", lin(0, 628, 0, 690, [(0, "#FFD2D6DD"), (1, "#FFA8AEB8")])) +
      path(rrect(392, 686, 184, 18, 9), lin(0, 686, 0, 704, [(0, "#FFD2D6DD"), (1, "#FFA8AEB8")])) +
      path(rrect(206, 262, 556, 372, 40), lin(0, 262, 0, 634, [(0, "#FF454A54"), (1, "#FF1E2126")])) +
      path(rrect(222, 278, 524, 340, 26), lin(222, 278, 746, 618, [(0, "#FF30353E"), (1, "#FF121418")])) +
      path("M222,304 a26,26 0 0 1 26,-26 h250 l-200,340 h-76 z", lin(222, 278, 498, 618, [(0, "#33FFFFFF"), (0.5, "#00FFFFFF")])) +
      path(rrect(566, 398, 214, 390, 52), lin(0, 398, 0, 788, [(0, "#FF454A54"), (1, "#FF1E2126")])) +
      path(rrect(582, 414, 182, 358, 38), lin(582, 414, 764, 772, [(0, "#FF5CF3BD"), (1, "#FF0DAA77")])) +
      path(rrect(582, 414, 182, 358, 38), lin(582, 414, 764, 772, [(0, "#73FFFFFF"), (0.45, "#00FFFFFF")])) +
      path("M665,440 a8,8 0 1,0 16,0 a8,8 0 1,0 -16,0 z", color="#B30B3B2A") +
      path(rrect(637, 748, 72, 7, 3.5), color="#D9FFFFFF") +
      "</group></vector>")

# Monochrome (Android 13+ themed icons): one colour; the system tints it. Display outline, stand, phone outline.
write("ic_launcher_monochrome.xml", HEAD.format(v=1024) + GROUP +
      path(rrect(206, 262, 556, 372, 40) + " " + rrect(232, 288, 504, 320, 22), color="#FFFFFFFF",
           extra='android:fillType="evenOdd"') +
      path("M436,634 h96 l18,56 h-132 z", color="#FFFFFFFF") +
      path(rrect(392, 686, 184, 18, 9), color="#FFFFFFFF") +
      path(rrect(566, 398, 214, 390, 52) + " " + rrect(590, 422, 166, 342, 32), color="#FFFFFFFF",
           extra='android:fillType="evenOdd"') +
      path("M665,446 a8,8 0 1,0 16,0 a8,8 0 1,0 -16,0 z", color="#FFFFFFFF") +
      "</group></vector>")

# The adaptive icon itself (minSdk 30, so no PNG fallbacks are needed).
os.makedirs(os.path.join(RES, "mipmap-anydpi-v26"), exist_ok=True)
for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
    with open(os.path.join(RES, "mipmap-anydpi-v26", name), "w") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@drawable/ic_launcher_background" />\n'
                '    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n'
                '    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n</adaptive-icon>\n')
print("android icons written")
