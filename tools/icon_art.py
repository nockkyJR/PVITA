"""Bubble icon artwork for Vita Home: three concepts, drawn large and scaled down.

    python tools/icon_art.py            # writes debug/icons/ (concepts + a preview sheet)

make_assets.py imports draw_icon() from here for the chosen concept.
Everything is drawn from shapes: no outside artwork or logos.
"""
import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
N = 1024  # working size; the bubble is 128 px, so edges come out very smooth
FONT_BLACK = "C:/Windows/Fonts/seguibl.ttf"
FONT_BOLD = "C:/Windows/Fonts/segoeuib.ttf"
FONT_SEMI = "C:/Windows/Fonts/seguisb.ttf"


# ---------------------------------------------------------------- helpers

def radial(size, center, radius, inner, outer):
    w, h = size
    img = Image.new("RGB", size)
    px = img.load()
    cx, cy = center
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            t = min(1.0, math.hypot(x - cx, y - cy) / radius)
            t = t * t * (3 - 2 * t)
            c = tuple(round(a + (b - a) * t) for a, b in zip(inner, outer))
            px[x, y] = c
            if x + 1 < w: px[x + 1, y] = c
            if y + 1 < h:
                px[x, y + 1] = c
                if x + 1 < w: px[x + 1, y + 1] = c
    return img


def vertical(size, top, bottom):
    w, h = size
    img = Image.new("RGB", size)
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / (h - 1)
        d.line((0, y, w, y), fill=tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return img


def blob(size, box, color, blur):
    layer = Image.new("RGB", size, (0, 0, 0))
    ImageDraw.Draw(layer).ellipse(box, fill=color)
    return layer.filter(ImageFilter.GaussianBlur(blur))


def screen(base, layer):
    return ImageChops.screen(base.convert("RGB"), layer.convert("RGB"))


def glow_of(rgba, blur, strength=1.0):
    """Coloured glow from an RGBA drawing (drawn on black, for screen-blending)."""
    black = Image.new("RGB", rgba.size, (0, 0, 0))
    black.paste(rgba.convert("RGB"), (0, 0), rgba.getchannel("A"))
    g = black.filter(ImageFilter.GaussianBlur(blur))
    if strength != 1.0:
        g = g.point(lambda v: min(255, int(v * strength)))
    return g


def rounded_mask(size, box, radius):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=radius, fill=255)
    return m


def gradient_fill(size, box, top, bottom):
    x0, y0, x1, y1 = box
    g = vertical((x1 - x0, y1 - y0), top, bottom)
    full = Image.new("RGB", size, (0, 0, 0))
    full.paste(g, (x0, y0))
    return full


def house(d, cx, cy, s, fill, door=None):
    """A simple home glyph: roof + body, with an optional door cut-out colour."""
    roof = [(cx, cy - s * .62), (cx + s * .62, cy - s * .02), (cx + s * .46, cy - s * .02),
            (cx + s * .46, cy + s * .55), (cx - s * .46, cy + s * .55), (cx - s * .46, cy - s * .02),
            (cx - s * .62, cy - s * .02)]
    d.polygon(roof, fill=fill)
    if door:
        d.rounded_rectangle((cx - s * .13, cy + s * .17, cx + s * .13, cy + s * .55), radius=s * .1, fill=door)


def sparkle(d, x, y, r, fill):
    d.polygon([(x, y - r), (x + r * .22, y - r * .22), (x + r, y), (x + r * .22, y + r * .22),
               (x, y + r), (x - r * .22, y + r * .22), (x - r, y), (x - r * .22, y - r * .22)], fill=fill)


def finish(img):
    return img.convert("RGB")


# ---------------------------------------------------------------- concept A: Neon Tile (chosen)
# The pieces below take pixel positions so the same look scales from the 128 px bubble
# up to the 960x544 art. Numbers were tuned on a 380 px tile inside the 1024 px icon.

NEON_TOP, NEON_BOTTOM = (95, 205, 255), (120, 70, 255)


def neon_backdrop(size, center=(.5, .459)):
    """Deep violet glow with a blue haze top-left and a pink one bottom-right."""
    w, h = size
    m = min(w, h)
    img = radial(size, (w * center[0], h * center[1]), max(w, h) * .684, (58, 36, 170), (5, 5, 22))
    img = screen(img, blob(size, (-.146 * w, -.195 * h, .508 * w, .41 * h), (0, 150, 255), m * .156))
    return screen(img, blob(size, (.547 * w, .586 * h, 1.17 * w, 1.17 * h), (255, 40, 170), m * .166))


def dim_tiles(img, boxes):
    """Faint tiles: the rest of the launcher's row. boxes = (x, y, side, alpha)."""
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for x, y, side, a in boxes:
        d.rounded_rectangle((x, y, x + side, y + side), radius=side * .232, fill=(200, 215, 255, a))
    return Image.alpha_composite(img.convert("RGBA"), layer)


def neon_tile(img, x, y, s):
    """The selected tile: glossy gradient, glowing white ring, home glyph."""
    size, k = img.size, s / 380
    box = tuple(round(v) for v in (x, y, x + s, y + s))
    mask = rounded_mask(size, box, round(92 * k))
    tile = Image.new("RGBA", size, (0, 0, 0, 0))
    tile.paste(gradient_fill(size, box, NEON_TOP, NEON_BOTTOM), (0, 0), mask)
    gloss = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(gloss).ellipse((x - 122 * k, y - 192 * k, x + 508 * k, y + 208 * k), fill=(255, 255, 255, 60))
    gloss.putalpha(ImageChops.multiply(gloss.getchannel("A"), mask))
    tile = Image.alpha_composite(tile, gloss)

    ring = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(ring).rounded_rectangle((x - 22 * k, y - 22 * k, x + s + 22 * k, y + s + 22 * k),
                                           radius=110 * k, outline=(255, 255, 255, 255), width=max(1, round(16 * k)))
    img = screen(img, glow_of(ring, 30 * k, 1.3))
    img = screen(img, glow_of(tile, 60 * k, 0.9))
    img = Image.alpha_composite(img.convert("RGBA"), tile)
    img = Image.alpha_composite(img, ring)

    glyph = Image.new("RGBA", size, (0, 0, 0, 0))
    house(ImageDraw.Draw(glyph), x + s / 2, y + s / 2 + 13 * k, 230 * k, (255, 255, 255, 255), door=(108, 120, 255, 255))
    img = screen(img, glow_of(glyph, 18 * k, 0.7))
    return Image.alpha_composite(img.convert("RGBA"), glyph)


def sparkles(img, stars, blur):
    """stars = (x, y, radius); white four-point glints with a soft halo."""
    fx = Image.new("RGBA", img.size, (0, 0, 0, 0))
    fd = ImageDraw.Draw(fx)
    for x, y, r in stars:
        sparkle(fd, x, y, r, (255, 255, 255, 235))
    img = screen(img, glow_of(fx, blur, 1.2))
    return Image.alpha_composite(img.convert("RGBA"), fx)


def glow_text(img, xy, text, font, anchor, glow=(120, 150, 255), blur=12):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).text(xy, text, font=font, fill=glow + (255,), anchor=anchor)
    img = screen(img, glow_of(layer, blur, 0.9))
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).text(xy, text, font=font, fill=(255, 255, 255, 255), anchor=anchor)
    return Image.alpha_composite(img.convert("RGBA"), layer)


def concept_a():
    img = neon_backdrop((N, N))
    img = dim_tiles(img, ((90, 405, 190, 95), (744, 405, 190, 95)))
    img = neon_tile(img, 322, 312, 380)
    img = sparkles(img, ((250, 250, 34), (790, 270, 22), (770, 770, 30), (230, 760, 16), (860, 520, 12), (170, 520, 10)), 10)
    return finish(img)


def neon_startup(w=280, h=158, ss=4):
    """LiveArea gate (the big Start button): tile + name."""
    W, H = w * ss, h * ss
    img = neon_backdrop((W, H), center=(.28, .5))
    t = 74 * ss
    x, y = 22 * ss, (H - t) / 2
    img = neon_tile(img, x, y, t)
    tx = x + t + 22 * ss
    px = 32
    while px > 20:
        font = ImageFont.truetype(FONT_BOLD, px * ss)
        if tx + font.getlength("Vita Home") <= W - 12 * ss:
            break
        px -= 1
    img = glow_text(img, (tx, H / 2), "Vita Home", font, "lm", blur=8 * ss)
    img = sparkles(img, ((W - 22 * ss, 22 * ss, 6 * ss), (tx + 40 * ss, 30 * ss, 3.5 * ss), (tx + 120 * ss, H - 30 * ss, 4 * ss)), 3 * ss)
    return finish(img).resize((w, h), Image.LANCZOS)


def neon_livearea_bg(w=840, h=500, ss=2):
    """LiveArea background. The gate sits over the middle, so the detail stays at the edges."""
    W, H = w * ss, h * ss
    img = neon_backdrop((W, H), center=(.5, .42))
    side, gap, y = 92 * ss, 20 * ss, H - 112 * ss
    row = []
    for i in range(9):
        x = -40 * ss + i * (side + gap)
        mid = abs((x + side / 2) - W / 2) / (W / 2)
        row.append((x, y, side, round(26 + 46 * (1 - mid))))
    img = dim_tiles(img, row)
    stars = ((70, 70, 15), (770, 60, 11), (160, 210, 7), (700, 200, 9), (420, 40, 6), (300, 120, 5), (560, 110, 6), (800, 300, 7), (40, 330, 6))
    img = sparkles(img, tuple((x * ss, y2 * ss, r * ss) for x, y2, r in stars), 4 * ss)
    return finish(img).resize((w, h), Image.LANCZOS)


def neon_pic0(w=960, h=544, ss=2):
    """Full-screen art: the launcher's row with the neon tile in front, and the name."""
    W, H = w * ss, h * ss
    img = neon_backdrop((W, H), center=(.3, .42))
    t, x, y = 150 * ss, 96 * ss, 112 * ss
    small, gap = 96 * ss, 18 * ss
    sx, sy = x + t + 34 * ss, y + (t - small) / 2
    img = dim_tiles(img, tuple((sx + i * (small + gap), sy, small, a) for i, a in enumerate((100, 78, 56, 38, 24))))
    img = neon_tile(img, x, y, t)
    img = glow_text(img, (x - 4 * ss, y + t + 104 * ss), "Vita Home", ImageFont.truetype(FONT_BOLD, 76 * ss), "ls", blur=14 * ss)
    tag = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(tag).text((x, y + t + 146 * ss), "Your games, one tap away", font=ImageFont.truetype(FONT_SEMI, 26 * ss),
                             fill=(196, 204, 255, 235), anchor="ls")
    img = Image.alpha_composite(img, tag)
    stars = ((880, 70, 16), (820, 420, 11), (560, 470, 8), (470, 72, 7), (900, 250, 7), (60, 470, 6))
    img = sparkles(img, tuple((a * ss, b * ss, r * ss) for a, b, r in stars), 4 * ss)
    return finish(img).resize((w, h), Image.LANCZOS)


# ---------------------------------------------------------------- concept B: Aurora

def concept_b():
    size = (N, N)
    img = vertical(size, (6, 14, 40), (14, 4, 36))
    rng = random.Random(7)
    # aurora ribbons: thick glowing sine waves
    for color, amp, phase, y0, width in (((0, 230, 255), 90, 0.0, 360, 90),
                                         ((150, 80, 255), 110, 1.4, 520, 120),
                                         ((255, 60, 170), 80, 2.6, 690, 80)):
        layer = Image.new("RGB", size, (0, 0, 0))
        d = ImageDraw.Draw(layer)
        pts = [(x, y0 + amp * math.sin(x / 1024 * 2 * math.pi * 1.1 + phase)) for x in range(-40, 1070, 10)]
        d.line(pts, fill=color, width=width, joint="curve")
        img = screen(img, layer.filter(ImageFilter.GaussianBlur(55)))
        thin = Image.new("RGB", size, (0, 0, 0))
        ImageDraw.Draw(thin).line(pts, fill=tuple(min(255, c + 90) for c in color), width=10, joint="curve")
        img = screen(img, thin.filter(ImageFilter.GaussianBlur(4)))
    # star dust
    dust = Image.new("RGBA", size, (0, 0, 0, 0))
    dd = ImageDraw.Draw(dust)
    for _ in range(90):
        x, y, r = rng.randint(80, 944), rng.randint(80, 944), rng.choice((3, 4, 5, 7))
        dd.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, rng.randint(90, 220)))
    img = Image.alpha_composite(img.convert("RGBA"), dust)

    # monogram
    font = ImageFont.truetype(FONT_BLACK, 400)
    mono = Image.new("RGBA", size, (0, 0, 0, 0))
    md = ImageDraw.Draw(mono)
    md.text((512, 530), "VH", font=font, fill=(255, 255, 255, 255), anchor="mm")
    img = screen(img, glow_of(mono, 40, 1.0))
    shadow = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).text((512, 548), "VH", font=font, fill=(10, 0, 40, 170), anchor="mm")
    img = Image.alpha_composite(img.convert("RGBA"), shadow.filter(ImageFilter.GaussianBlur(14)))
    img = Image.alpha_composite(img, mono)
    # underline bar like a selected tab
    bar = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(bar).rounded_rectangle((372, 740, 652, 764), radius=12, fill=(255, 255, 255, 255))
    img = screen(img, glow_of(bar, 16, 1.2))
    img = Image.alpha_composite(img.convert("RGBA"), bar)
    return finish(img)


# ---------------------------------------------------------------- concept C: Orbit

def concept_c():
    size = (N, N)
    img = radial(size, (512, 512), 720, (34, 18, 80), (2, 2, 12))
    img = screen(img, blob(size, (212, 212, 812, 812), (40, 90, 255), 140))

    # tilted orbits with "app" planets
    orbits = Image.new("RGBA", size, (0, 0, 0, 0))
    planets = Image.new("RGBA", size, (0, 0, 0, 0))
    pd = ImageDraw.Draw(planets)
    for rx, ry, angle, color, dots in ((420, 150, -22, (0, 220, 255), (0.35, 3.6)),
                                       (440, 170, 28, (190, 90, 255), (1.9, 4.9)),
                                       (360, 360, 0, (255, 255, 255), (2.6,))):
        layer = Image.new("RGBA", size, (0, 0, 0, 0))
        ImageDraw.Draw(layer).ellipse((512 - rx, 512 - ry, 512 + rx, 512 + ry), outline=color + (210 if rx != ry else 70,), width=7)
        layer = layer.rotate(angle, resample=Image.BICUBIC, center=(512, 512))
        orbits = Image.alpha_composite(orbits, layer)
        a = math.radians(-angle)
        for t in dots:
            x0, y0 = rx * math.cos(t), ry * math.sin(t)
            x, y = 512 + x0 * math.cos(a) - y0 * math.sin(a), 512 + x0 * math.sin(a) + y0 * math.cos(a)
            r = 30 if rx != ry else 20
            pd.ellipse((x - r, y - r, x + r, y + r), fill=color + (255,))
    img = screen(img, glow_of(orbits, 16, 1.2))
    img = Image.alpha_composite(img.convert("RGBA"), orbits)
    img = screen(img, glow_of(planets, 26, 1.4))
    img = Image.alpha_composite(img.convert("RGBA"), planets)

    # core: glossy tile with home glyph
    box = (357, 357, 667, 667)
    mask = rounded_mask(size, box, 84)
    tile = Image.new("RGBA", size, (0, 0, 0, 0))
    tile.paste(gradient_fill(size, box, (255, 255, 255), (196, 214, 255)), (0, 0), mask)
    img = screen(img, glow_of(tile, 70, 1.0))
    img = Image.alpha_composite(img.convert("RGBA"), tile)
    glyph = Image.new("RGBA", size, (0, 0, 0, 0))
    house(ImageDraw.Draw(glyph), 512, 522, 190, (70, 60, 210, 255), door=(255, 255, 255, 255))
    img = Image.alpha_composite(img, glyph)
    return finish(img)


CONCEPTS = {"a": ("Neon Tile", concept_a), "b": ("Aurora", concept_b), "c": ("Orbit", concept_c)}


def draw_icon(key, size=128):
    return CONCEPTS[key][1]().resize((size, size), Image.LANCZOS)


# ---------------------------------------------------------------- preview sheet

def bubble(img, d):
    """How LiveArea shows it: cropped to a circle with a soft rim."""
    icon = img.resize((d, d), Image.LANCZOS).convert("RGBA")
    m = Image.new("L", (d * 4, d * 4), 0)
    ImageDraw.Draw(m).ellipse((0, 0, d * 4 - 1, d * 4 - 1), fill=255)
    icon.putalpha(m.resize((d, d), Image.LANCZOS))
    rim = Image.new("RGBA", (d * 4, d * 4), (0, 0, 0, 0))
    ImageDraw.Draw(rim).ellipse((2, 2, d * 4 - 3, d * 4 - 3), outline=(255, 255, 255, 120), width=max(4, d // 16))
    return Image.alpha_composite(icon, rim.resize((d, d), Image.LANCZOS))


def main():
    out = ROOT / "debug" / "icons"
    out.mkdir(parents=True, exist_ok=True)
    sheet = vertical((1260, 560), (40, 60, 110), (14, 18, 40)).convert("RGBA")
    d = ImageDraw.Draw(sheet)
    title_font = ImageFont.truetype(FONT_BOLD, 30)
    small = ImageFont.truetype(FONT_BOLD, 18)
    for i, (key, (name, fn)) in enumerate(CONCEPTS.items()):
        art = fn()
        art.save(out / f"concept_{key}.png")
        x = 40 + i * 410
        big = bubble(art, 300)
        sheet.alpha_composite(big, (x + 25, 40))
        real = bubble(art.resize((128, 128), Image.LANCZOS), 128)
        sheet.alpha_composite(real, (x + 111, 370))
        d.text((x + 175, 352), f"{key.upper()}  {name}", font=title_font, fill="white", anchor="mb")
        d.text((x + 175, 525), "saiz sebenar di Vita", font=small, fill=(200, 210, 235), anchor="mt")
        print("debug/icons/concept_" + key + ".png")
    sheet.convert("RGB").save(out / "preview.png")
    print("debug/icons/preview.png")


if __name__ == "__main__":
    main()
