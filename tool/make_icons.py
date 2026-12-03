#!/usr/bin/env python3
"""Draw Abide's icon (a plain cross on warm paper) at every size the
platforms need. Re-run after changing colours or proportions:

    python3 -I tool/make_icons.py

Needs Pillow. Writes into app/android, app/ios and app/web.
"""
import os

from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "app")
PAPER = (245, 243, 238)
INK = (85, 101, 74)  # the app's olive accent
SS = 4  # supersample for smooth edges


def cross(size, scale=1.0, bg=PAPER, transparent=False):
    """A Latin cross centred in a size×size square. `scale` shrinks it for
    adaptive-icon safe zones."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0) if transparent else bg + (255,))
    d = ImageDraw.Draw(img)
    h = 0.56 * s * scale  # vertical bar length
    w = 0.36 * s * scale  # cross-beam length
    t = 0.075 * s * scale  # stroke thickness
    cx, top = s / 2, s / 2 - h / 2 - 0.02 * s * scale
    beam_y = top + h * 0.30
    r = t / 2
    d.rounded_rectangle([cx - t / 2, top, cx + t / 2, top + h], radius=r, fill=INK)
    d.rounded_rectangle([cx - w / 2, beam_y - t / 2, cx + w / 2, beam_y + t / 2], radius=r, fill=INK)
    return img.resize((size, size), Image.LANCZOS)


def save(img, *parts, opaque=False):
    path = os.path.join(ROOT, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if opaque:
        img = img.convert("RGB")
    img.save(path)
    return path


def main():
    # Android legacy + adaptive icons.
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    res = ("android", "app", "src", "main", "res")
    for name, f in densities.items():
        legacy = round(48 * f)
        save(cross(legacy), *res, f"mipmap-{name}", "ic_launcher.png")
        fg = round(108 * f)  # adaptive canvas; keep the mark inside the 66dp safe zone
        save(cross(fg, scale=0.62, transparent=True), *res, f"mipmap-{name}", "ic_launcher_foreground.png")
    adaptive = os.path.join(ROOT, *res, "mipmap-anydpi-v26", "ic_launcher.xml")
    os.makedirs(os.path.dirname(adaptive), exist_ok=True)
    with open(adaptive, "w") as fh:
        fh.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            "</adaptive-icon>\n"
        )

    # iOS: regenerate every file already in the app icon set, opaque.
    icon_set = os.path.join(ROOT, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
    for fname in os.listdir(icon_set):
        if not fname.endswith(".png"):
            continue
        size = Image.open(os.path.join(icon_set, fname)).size[0]
        save(cross(size), "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset", fname, opaque=True)

    # Web.
    save(cross(32), "web", "favicon.png")
    for n in (192, 512):
        save(cross(n), "web", "icons", f"Icon-{n}.png")
        save(cross(n, scale=0.8), "web", "icons", f"Icon-maskable-{n}.png")
    print("icons written")


if __name__ == "__main__":
    main()
