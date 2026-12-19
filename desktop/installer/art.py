"""Draws the installer's pictures (run once, the BMPs are committed):
the tall one on the welcome and finish pages, and the small corner icon,
each at 100, 150 and 200 percent."""
import math, os, random
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "..", "assets")
ICON = Image.open(os.path.join(ASSETS, "icon.png")).convert("RGBA")
BOLD = os.path.join(ASSETS, "fonts", "Onest-800.ttf")
MID = os.path.join(ASSETS, "fonts", "Onest-500.ttf")


def tall(scale):
    w, h = int(164 * scale), int(314 * scale)
    k = 4  # drawn big, then shrunk, for smooth edges
    W, H = w * k, h * k
    im = Image.new("RGB", (W, H), (0, 0, 0))
    # A soft glow behind the planet.
    glow = Image.new("L", (W, H), 0)
    gd = ImageDraw.Draw(glow)
    cx, cy = W // 2, int(H * 0.40)
    gd.ellipse([cx - W * 0.55, cy - W * 0.55, cx + W * 0.55, cy + W * 0.55], fill=60)
    glow = glow.filter(ImageFilter.GaussianBlur(W * 0.18))
    im.paste((70, 70, 80), (0, 0), glow)
    d = ImageDraw.Draw(im)
    # Stars.
    rnd = random.Random(7)
    for _ in range(70):
        x, y = rnd.random() * W, rnd.random() * H
        r = rnd.choice([1, 1, 1.5, 2]) * k * scale * 0.6
        g = rnd.randint(60, 200)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(g, g, g))
    # Ring of dots, as round the cover in the player.
    R = W * 0.40
    for i in range(72):
        a = i / 72 * math.tau
        x, y = cx + math.cos(a) * R, cy + math.sin(a) * R
        r = (1.3 + 0.9 * (0.5 + 0.5 * math.sin(a * 3))) * k * scale
        d.ellipse([x - r, y - r, x + r, y + r], fill=(235, 235, 235))
    # The planet: the icon without its black square.
    side = int(W * 0.62)
    p = ICON.resize((side, side), Image.LANCZOS)
    im.paste(p, (cx - side // 2, cy - side // 2), p.split()[3] if False else lum_mask(p))
    # Wordmark and a line under it.
    f = ImageFont.truetype(BOLD, int(40 * scale * k))
    t = "Muse"
    tw = d.textlength(t, font=f)
    ty = int(H * 0.70)
    d.text((cx - tw / 2 - 6 * k * scale, ty), t, font=f, fill=(255, 255, 255))
    dot = 4.2 * k * scale
    dx, dy = cx + tw / 2 - 2 * k * scale, ty + 40 * scale * k * 0.98
    d.ellipse([dx - dot, dy - dot, dx + dot, dy + dot], fill=(255, 255, 255))
    f2 = ImageFont.truetype(MID, int(11 * scale * k))
    s = "музыка отовсюду"
    sw = d.textlength(s, font=f2)
    d.text((cx - sw / 2, ty + 58 * scale * k), s, font=f2, fill=(142, 142, 147))
    return im.resize((w, h), Image.LANCZOS)


def lum_mask(p):
    # The icon is white on black: its brightness is the shape.
    return p.convert("L")


def small(scale):
    w, h = {1: (55, 55), 1.5: (83, 80), 2: (110, 106)}[scale]
    im = Image.new("RGB", (w, h), (0, 0, 0))
    side = min(w, h)
    p = ICON.resize((side, side), Image.LANCZOS).convert("RGB")
    im.paste(p, ((w - side) // 2, (h - side) // 2))
    return im


for s, tag in [(1, "100"), (1.5, "150"), (2, "200")]:
    tall(s).save(os.path.join(HERE, f"wizard-{tag}.bmp"))
    small(s).save(os.path.join(HERE, f"small-{tag}.bmp"))
