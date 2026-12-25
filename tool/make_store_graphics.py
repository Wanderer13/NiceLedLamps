"""Draws the Google Play icon and feature graphic from the app icon's colors.

    python tool/make_store_graphics.py
"""
import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "store", "graphics")
NIGHT = (12, 16, 42)
BULBS = [
    (255, 59, 92),
    (255, 138, 40),
    (255, 214, 48),
    (56, 214, 122),
    (36, 196, 255),
    (92, 108, 255),
    (196, 84, 255),
]


def icon():
    """Google Play rounds the corners itself, so the square has to be full."""
    source = Image.open(os.path.join(ROOT, "assets", "app_icon.png")).convert("RGBA")
    full = Image.new("RGBA", source.size, NIGHT + (255,))
    return Image.alpha_composite(full, source).resize((512, 512), Image.Resampling.LANCZOS)


def wire(x, width, top, sag, phase):
    """Height of a wire that hangs between posts."""
    t = ((x / width) * 2 + phase) % 1
    return top + sag * 4 * t * (1 - t)


def feature():
    scale = 2
    width, height = 1024 * scale, 500 * scale
    base = Image.new("RGB", (width, height))
    draw = ImageDraw.Draw(base)
    for y in range(height):
        k = y / height
        draw.line((0, y, width, y), fill=(int(20 + 34 * k), int(18 + 10 * k), int(62 + 44 * k)))
    base = base.convert("RGBA")

    rows = [
        # top, sag, phase, bulbs, radius
        (40, 90, 0.25, 15, 17),
        (300, 130, 0.0, 11, 30),
        (760, 45, 0.4, 14, 19),
    ]
    glow = Image.new("RGBA", base.size, (0, 0, 0, 0))
    lights = Image.new("RGBA", base.size, (0, 0, 0, 0))
    glow_draw, light_draw = ImageDraw.Draw(glow), ImageDraw.Draw(lights)
    for row, (top, sag, phase, count, radius) in enumerate(rows):
        r = radius * scale
        points = [(x, wire(x, width, top, sag * scale, phase)) for x in range(0, width + 8, 8)]
        light_draw.line(points, fill=(70, 74, 120, 255), width=3 * scale, joint="curve")
        for i in range(count):
            x = (i + 0.5) * width / count
            y = wire(x, width, top, sag * scale, phase)
            color = BULBS[(i + row * 2) % len(BULBS)]
            cy = y + r * 1.5
            glow_draw.ellipse((x - r * 3, cy - r * 3, x + r * 3, cy + r * 3), fill=color + (120,))
            light_draw.rounded_rectangle(
                (x - r * 0.42, y - r * 0.1, x + r * 0.42, y + r * 0.75),
                radius=r * 0.2,
                fill=(214, 220, 245, 255),
            )
            light_draw.ellipse((x - r, cy - r, x + r, cy + r), fill=color + (255,))
            hx, hy = x - r * 0.35, cy - r * 0.35
            light_draw.ellipse(
                (hx - r * 0.28, hy - r * 0.28, hx + r * 0.28, hy + r * 0.28),
                fill=tuple(int(c + (255 - c) * 0.6) for c in color) + (255,),
            )
    base = Image.alpha_composite(base, glow.filter(ImageFilter.GaussianBlur(34 * scale)))
    base = Image.alpha_composite(base, lights)
    return base.convert("RGB").resize((1024, 500), Image.Resampling.LANCZOS)


os.makedirs(OUT, exist_ok=True)
icon().save(os.path.join(OUT, "icon-512.png"))
feature().save(os.path.join(OUT, "feature-1024x500.png"))
print("store graphics written")
