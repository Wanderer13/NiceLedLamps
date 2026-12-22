from PIL import Image, ImageDraw, ImageFilter
import os

src_size = 1024
img = Image.new("RGBA", (src_size, src_size), (0, 0, 0, 0))
draw = ImageDraw.Draw(img)
draw.rounded_rectangle((0, 0, src_size - 1, src_size - 1), radius=220, fill=(12, 16, 42, 255))

glow = Image.new("RGBA", (src_size, src_size), (0, 0, 0, 0))
g = ImageDraw.Draw(glow)
for box, color in [
    ((180, 80, 460, 360), (255, 70, 90, 90)),
    ((520, 180, 860, 520), (255, 190, 40, 80)),
    ((140, 520, 500, 900), (40, 210, 255, 80)),
    ((500, 540, 900, 940), (190, 70, 255, 80)),
]:
    g.ellipse(box, fill=color)
img = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(48)))

cx, cy, radius = 512, 470, 230
left, top, right, bottom = cx - radius, cy - radius, cx + radius, cy + radius
bands = [
    (255, 59, 92),
    (255, 138, 40),
    (255, 214, 48),
    (56, 214, 122),
    (36, 196, 255),
    (92, 108, 255),
    (196, 84, 255),
]
bulb = Image.new("RGBA", (src_size, src_size), (0, 0, 0, 0))
band_draw = ImageDraw.Draw(bulb)
band_w = (right - left) / len(bands)
for index, color in enumerate(bands):
    band_draw.rectangle(
        (left + index * band_w, top, left + (index + 1) * band_w + 1, bottom),
        fill=color + (255,),
    )
mask = Image.new("L", (src_size, src_size), 0)
ImageDraw.Draw(mask).ellipse((left, top, right, bottom), fill=255)
bulb.putalpha(mask)
highlight = Image.new("RGBA", (src_size, src_size), (0, 0, 0, 0))
ImageDraw.Draw(highlight).ellipse((cx - 150, cy - 170, cx - 20, cy - 40), fill=(255, 255, 255, 90))
img = Image.alpha_composite(img, Image.alpha_composite(bulb, highlight))

draw = ImageDraw.Draw(img)
draw.rounded_rectangle((430, 680, 594, 760), radius=28, fill=(230, 236, 255, 255))
draw.rounded_rectangle((404, 748, 620, 812), radius=24, fill=(255, 196, 64, 255))
draw.rounded_rectangle((430, 808, 594, 868), radius=22, fill=(255, 120, 72, 255))
draw.ellipse((470, 848, 554, 910), fill=(255, 78, 120, 255))

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
assets = os.path.join(root, "assets")
os.makedirs(assets, exist_ok=True)
img.save(os.path.join(assets, "app_icon.png"))

res = os.path.join(root, "android", "app", "src", "main", "res")
for folder, size in {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}.items():
    path = os.path.join(res, folder)
    os.makedirs(path, exist_ok=True)
    img.resize((size, size), Image.Resampling.LANCZOS).save(os.path.join(path, "ic_launcher.png"))

print("icon written")
