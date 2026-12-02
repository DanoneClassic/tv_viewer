"""Renders the TV Cast icons: mac AppIcon.icns, Android TV adaptive launcher layers and banner.

Usage: python3 tools/icons/render.py   (needs Pillow; the .icns step needs macOS iconutil)
The outputs are committed; rerun only when the artwork changes.
"""

import math
import os
import shutil
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SS = 4  # supersampling factor; every shape is drawn 4x and scaled down for clean edges

SURFACE_TOP = (44, 44, 46)
SURFACE_BOTTOM = (8, 8, 10)
SCREEN_FROM = (10, 132, 255)
SCREEN_TO = (94, 92, 230)
BEZEL = (245, 245, 247)

ANDROID_DENSITIES = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
ICNS_SIZES = (16, 32, 128, 256, 512)


def gradient(size, start, end, diagonal=False):
    width, height = size
    ramp = Image.new("RGB", (256, 1))
    ramp.putdata([tuple(round(a + (b - a) * i / 255) for a, b in zip(start, end)) for i in range(256)])
    if not diagonal:
        return ramp.rotate(-90, expand=True).resize(size, Image.BICUBIC)
    side = width + height
    wide = ramp.resize((side, side), Image.BICUBIC).rotate(-30, resample=Image.BICUBIC)
    left, top = (side - width) // 2, (side - height) // 2
    return wide.crop((left, top, left + width, top + height))


def squircle_mask(size, box, exponent=5.0):
    """Superellipse: the continuous-corner shape of macOS icons."""
    mask = Image.new("L", size, 0)
    x0, y0, x1, y1 = box
    cx, cy, rx, ry = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2
    points = []
    for step in range(720):
        angle = 2 * math.pi * step / 720
        cos, sin = math.cos(angle), math.sin(angle)
        points.append((cx + rx * math.copysign(abs(cos) ** (2 / exponent), cos),
                       cy + ry * math.copysign(abs(sin) ** (2 / exponent), sin)))
    ImageDraw.Draw(mask).polygon(points, fill=255)
    return mask


def draw_glyph(canvas, cx, cy, width):
    """A TV: white bezel, blue-to-indigo screen, a short stand. `width` is the bezel's outer width."""
    height = width * 0.60
    bezel = width * 0.052
    radius = width * 0.105
    gap = width * 0.075
    stand_w, stand_h = width * 0.40, width * 0.052
    total = height + gap + stand_h
    top = cy - total / 2
    left = cx - width / 2
    draw = ImageDraw.Draw(canvas)
    outer = (left, top, left + width, top + height)
    draw.rounded_rectangle(outer, radius=radius, fill=BEZEL)

    inner = (left + bezel, top + bezel, left + width - bezel, top + height - bezel)
    mask = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(inner, radius=radius - bezel, fill=255)
    box = tuple(int(v) for v in (inner[0], inner[1], math.ceil(inner[2]), math.ceil(inner[3])))
    fill = gradient((box[2] - box[0], box[3] - box[1]), SCREEN_FROM, SCREEN_TO, diagonal=True)
    layer = Image.new("RGB", canvas.size)
    layer.paste(fill, box[:2])
    canvas.paste(layer, (0, 0), mask)

    stand_top = top + height + gap
    draw.rounded_rectangle((cx - stand_w / 2, stand_top, cx + stand_w / 2, stand_top + stand_h),
                           radius=stand_h / 2, fill=BEZEL)


def mac_master(size=1024):
    """The 1024 px macOS icon: an 824 px squircle with a soft shadow on a transparent canvas."""
    big = size * SS
    inset = big * 100 / 1024
    box = (inset, inset, big - inset, big - inset)
    mask = squircle_mask((big, big), box)

    shadow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    offset = int(big * 10 / 1024)
    shadow.paste((0, 0, 0, 90), (0, offset), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(big * 14 / 1024))

    surface = gradient((big, big), SURFACE_TOP, SURFACE_BOTTOM).convert("RGBA")
    draw_glyph(surface, big / 2, big / 2, big * 0.54)
    shadow.paste(surface, (0, 0), mask)
    return shadow.resize((size, size), Image.LANCZOS)


def write_icns(master, path):
    with tempfile.TemporaryDirectory() as tmp:
        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.mkdir(iconset)
        for base in ICNS_SIZES:
            master.resize((base, base), Image.LANCZOS).save(os.path.join(iconset, f"icon_{base}x{base}.png"))
            master.resize((base * 2, base * 2), Image.LANCZOS).save(
                os.path.join(iconset, f"icon_{base}x{base}@2x.png"))
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", path], check=True)


def android_layers(pixels):
    """Adaptive icon layers, 108 dp each; the glyph stays inside the 66 dp safe zone."""
    big = pixels * SS
    background = gradient((big, big), SURFACE_TOP, SURFACE_BOTTOM)
    foreground = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw_glyph(foreground, big / 2, big / 2, big * 0.56)
    return (background.resize((pixels, pixels), Image.LANCZOS),
            foreground.resize((pixels, pixels), Image.LANCZOS))


def banner(font_path, width=320, height=180):
    """The Android TV home row banner (320x180 at xhdpi): glyph and name on the near-black surface."""
    big_w, big_h = width * SS, height * SS
    image = gradient((big_w, big_h), SURFACE_TOP, SURFACE_BOTTOM)
    glyph_w = big_w * 0.25
    font = ImageFont.truetype(font_path, int(big_h * 0.19))
    text = "TV Cast"
    draw = ImageDraw.Draw(image)
    left, top, right, bottom = draw.textbbox((0, 0), text, font=font)
    spacing = big_w * 0.05
    start = (big_w - (glyph_w + spacing + right - left)) / 2
    draw_glyph(image, start + glyph_w / 2, big_h / 2, glyph_w)
    draw.text((start + glyph_w + spacing - left, big_h / 2 - (top + bottom) / 2), text, font=font, fill=BEZEL)
    return image.resize((width, height), Image.LANCZOS)


def main(argv):
    font_path = argv[1] if len(argv) > 1 else "/System/Library/Fonts/Helvetica.ttc"
    master = mac_master()
    write_icns(master, os.path.join(ROOT, "mac", "Resources", "AppIcon.icns"))

    res = os.path.join(ROOT, "tv", "app", "src", "main", "res")
    for density, scale in ANDROID_DENSITIES.items():
        folder = os.path.join(res, f"mipmap-{density}")
        os.makedirs(folder, exist_ok=True)
        background, foreground = android_layers(round(108 * scale))
        background.save(os.path.join(folder, "ic_launcher_background.png"), optimize=True)
        foreground.save(os.path.join(folder, "ic_launcher_foreground.png"), optimize=True)
    banner(font_path).save(os.path.join(res, "drawable-xhdpi", "banner.png"), optimize=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
