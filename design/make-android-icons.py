#!/usr/bin/env python3
"""Writes the Android adaptive icon (background, foreground, monochrome) as vector drawables, from the same
shapes as design/icon.svg. Foreground and monochrome are scaled into the adaptive icon's 66 dp safe circle."""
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
GROUP = ('<group android:pivotX="495" android:pivotY="544" android:scaleX="0.8" android:scaleY="0.8" '
         'android:translateX="17" android:translateY="-32">')

def write(name, body):
    os.makedirs(os.path.join(RES, "drawable"), exist_ok=True)
    with open(os.path.join(RES, "drawable", name), "w") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n' + body + "\n")

# Background: the indigo-to-cyan gradient with a soft top sheen.
write("ic_launcher_background.xml", HEAD.format(v=108) +
      path("M0,0h108v108h-108z", lin(0, 0, 108, 108, [(0, "#FF6A4DFF"), (0.55, "#FF3A6BF5"), (1, "#FF16C3D9")])) +
      path("M0,0h108v54h-108z", lin(0, 0, 0, 54, [(0, "#47FFFFFF"), (1, "#00FFFFFF")])) +
      "</vector>")

# Foreground: frosted display with its stand, and the phone in front.
write("ic_launcher_foreground.xml", HEAD.format(v=1024) + GROUP +
      path("M432,626 h104 l16,64 h-136 z", color="#FFFFFFFF", alpha="0.32") +
      path(rrect(396, 688, 176, 18, 9), color="#FFFFFFFF", alpha="0.42") +
      path(rrect(214, 270, 540, 360, 42), lin(214, 270, 754, 630, [(0, "#80FFFFFF"), (1, "#29FFFFFF")]),
           extra='android:strokeWidth="5" android:strokeColor="#B3FFFFFF"') +
      path(rrect(240, 296, 488, 5, 2.5), color="#59FFFFFF") +
      path(rrect(566, 402, 210, 382, 50), lin(0, 402, 0, 784, [(0, "#FFFFFFFF"), (1, "#FFE4ECFF")])) +
      path(rrect(583, 419, 176, 348, 36), lin(583, 419, 759, 767, [(0, "#FF7B5CFF"), (1, "#FF18C8DB")])) +
      path("M583,455 a36,36 0 0 1 36,-36 h96 l-132,200 z", lin(583, 419, 715, 619, [(0, "#61FFFFFF"), (0.5, "#00FFFFFF")])) +
      path(rrect(645, 434, 52, 13, 6.5), color="#8C0D1240") +
      path(rrect(637, 742, 68, 7, 3.5), color="#BFFFFFFF") +
      "</group></vector>")

# Monochrome (Android 13+ themed icons): one colour; the system tints it. Display outline, stand, phone outline.
write("ic_launcher_monochrome.xml", HEAD.format(v=1024) + GROUP +
      path(rrect(214, 270, 540, 360, 42) + " " + rrect(240, 296, 488, 308, 22), color="#FFFFFFFF",
           extra='android:fillType="evenOdd"') +
      path("M432,630 h104 l16,60 h-136 z", color="#FFFFFFFF") +
      path(rrect(396, 688, 176, 18, 9), color="#FFFFFFFF") +
      path(rrect(566, 402, 210, 382, 50) + " " + rrect(590, 426, 162, 334, 30), color="#FFFFFFFF",
           extra='android:fillType="evenOdd"') +
      path(rrect(645, 440, 52, 13, 6.5), color="#FFFFFFFF") +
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
