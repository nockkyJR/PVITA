"""PVITA brand art: wordmark, bubble icon, LiveArea art and wallpapers, from one wallpaper.

    python tools/pvita_art.py            # writes app/assets + sce_sys from art/pvita/wallpaper.png

The wallpaper (art/pvita/wallpaper.png, any 16:9 size) was generated with Codex image generation
in the style of the PVITA intro: navy sky, blue light ribbons in the lower third, no text.
Everything else here is drawn on top of it: the PVITA wordmark is plain text in Segoe UI Light.
make_assets.py imports this module for the brand entries, so running it keeps the same art.
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
WALLPAPER = ROOT / "art" / "pvita" / "wallpaper.png"
APP_ASSETS = ROOT / "app" / "assets"
SCE_SYS = ROOT / "sce_sys"
LIVEAREA = SCE_SYS / "livearea" / "contents"
FONT_LIGHT = "C:/Windows/Fonts/segoeuil.ttf"
FONT_SEMI = "C:/Windows/Fonts/seguisb.ttf"
FONT_SEMILIGHT = "C:/Windows/Fonts/segoeuisl.ttf"
NAME = "PVITA"
GLOW = (80, 150, 255)


def wall(size, focus=(.5, .5), zoom=1.0):
    """The wallpaper cropped to `size` (cover), centred on `focus` (fractions), optionally zoomed in."""
    src = Image.open(WALLPAPER).convert("RGB")
    w, h = size
    k = max(w / src.width, h / src.height) * zoom
    big = src.resize((round(src.width * k), round(src.height * k)), Image.LANCZOS)
    x = min(max(0, round(big.width * focus[0] - w / 2)), big.width - w)
    y = min(max(0, round(big.height * focus[1] - h / 2)), big.height - h)
    return big.crop((x, y, x + w, y + h))


def text_layer(size, xy, text, font, fill, anchor="mm", spacing=0):
    """Text with extra letter spacing (Pillow has none), drawn into a transparent layer."""
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    widths = [font.getlength(c) for c in text]
    total = sum(widths) + spacing * (len(text) - 1)
    x, y = xy
    if anchor[0] == "m":
        x -= total / 2
    for c, cw in zip(text, widths):
        d.text((x, y), c, font=font, fill=fill, anchor="l" + anchor[1])
        x += cw + spacing
    return layer


def glow_text(img, xy, text, px, spacing, blur, anchor="mm", font=FONT_LIGHT, strength=1.0):
    """White letters with a blue halo, like the intro's PVITA."""
    img = img.convert("RGBA")
    f = ImageFont.truetype(font, px)
    halo = text_layer(img.size, xy, text, f, GLOW + (255,), anchor, spacing)
    halo = halo.filter(ImageFilter.GaussianBlur(blur))
    a = halo.getchannel("A").point(lambda v: min(255, int(v * 2.6 * strength)))
    halo.putalpha(a)
    img = Image.alpha_composite(img, halo)
    return Image.alpha_composite(img, text_layer(img.size, xy, text, f, (236, 243, 255, 255), anchor, spacing))


def darken(img, amount, top_only=False):
    """Darken towards the top (where text sits) so white type stays readable."""
    w, h = img.size
    mask = Image.linear_gradient("L").resize((w, h)).point(lambda v: int((255 - v) * amount)) if top_only \
        else Image.new("L", (w, h), int(255 * amount))
    return Image.composite(Image.new("RGB", (w, h), (2, 5, 16)), img.convert("RGB"), mask)


# ---------------------------------------------------------------- app assets

def emblem():
    """Splash wordmark, 200x200 transparent (splash.lua centres a 200 px square on it)."""
    ss = 4
    n = 200 * ss
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    img = glow_text(img, (n / 2, n / 2), NAME, 50 * ss, 6 * ss, 9 * ss)
    return img.resize((200, 200), Image.LANCZOS)


def splash_bg():
    """Boot splash backdrop, half size (drawn at 2x), a little darker than the wallpaper."""
    return darken(wall((480, 272)), .25)


def wallpaper_jpg():
    """The default home wallpaper when a title has no art or art is off."""
    return wall((960, 544))


# ---------------------------------------------------------------- boot intro layers
# splash.lua plays the intro of mockup/boot.html with these: a dark sky (intro_bg, half size), two
# ribbon layers that tile sideways and scroll against each other, a light streak, a round glow and
# a blurred wordmark that cross-fades into emblem.png. Drawn on black, then made RGBA (unblack) so
# alpha blending over the dark sky looks like the mockup's additive light.

import math

WAVES_W, WAVES_H, WAVES_Y = 960, 244, 300   # the layers sit at y = 300 on the 960 x 544 screen

# centre y, amplitude, cycles over 960 px (whole numbers: the layer tiles), phase, width, width
# cycles, colour, strength. Two layers: the far, deep sheets and the near, bright ones.
RIBBONS = (
    ((470, 26, 1, 1.0, 130, 1, (20, 60, 190), .60), (442, 36, 1, 3.6, 140, 1, (30, 90, 235), .80)),
    ((414, 32, 1, 0.2, 120, 1, (45, 120, 255), 1.0), (394, 24, 2, 2.1, 80, 1, (70, 150, 255), .85)),
)


def unblack(rgb):
    """An image drawn on black -> RGBA that looks the same when blended over a dark screen."""
    rgb = rgb.convert("RGB")
    a = ImageChops.lighter(ImageChops.lighter(*rgb.split()[:2]), rgb.split()[2])
    out = Image.new("RGBA", rgb.size)
    px_rgb, px_a, dst = rgb.load(), a.load(), out.load()
    for y in range(rgb.height):
        for x in range(rgb.width):
            m = px_a[x, y]
            if m:
                r, g, b = px_rgb[x, y]
                dst[x, y] = (r * 255 // m, g * 255 // m, b * 255 // m, m)
    return out


def intro_bg():
    """The sky: navy in the middle to near black at the edges, half size (drawn at 2x)."""
    w, h = 480, 272
    img = Image.new("RGB", (w, h))
    px = img.load()
    stops = ((0, (8, 29, 77)), (.5, (4, 14, 42)), (1, (1, 3, 11)))
    for y in range(h):
        for x in range(w):
            t = min(1, math.hypot(x - 240, y - 140) / 310)
            for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
                if t <= t1:
                    u = (t - t0) / (t1 - t0)
                    px[x, y] = tuple(round(a + (b - a) * u) for a, b in zip(c0, c1))
                    break
    return img


def waves(layer, ss=2):
    """One ribbon layer, 960 x 244, tiling sideways (every curve has whole cycles over 960 px)."""
    # drawn three tiles wide and cut from the middle, so the blur wraps and the edges meet
    w1, h = WAVES_W * ss, WAVES_H * ss
    w = 3 * w1
    img = Image.new("RGB", (w, h), (0, 0, 0))
    for cy, amp, cyc, ph, width, wcyc, (cr, cg, cb), o in RIBBONS[layer]:
        top, bot = [], []
        for i in range(0, w + 1, 4):
            x = (i - w1) / ss
            u = 2 * math.pi * x / WAVES_W
            c = cy - WAVES_Y + math.sin(u * cyc + ph) * amp + math.sin(u * cyc * 2 + ph) * amp * .35
            wd = width * math.sin(u * wcyc + ph * 1.7)
            top.append((i, (c - wd / 2) * ss))
            bot.append((i, (c + wd / 2) * ss))
        # sheet body
        body = Image.new("L", (w, h), 0)
        ImageDraw.Draw(body).polygon(top + bot[::-1], fill=255)
        grad = Image.linear_gradient("L").resize((w, h))
        body = ImageChops.multiply(body, grad.point(lambda v: int(255 * (.55 - .42 * v / 255) * o)))
        img = ImageChops.add(img, Image.merge("RGB", [body.point(lambda v, k=k: v * k // 255) for k in (cr, cg, cb)]))
        # fine threads and glowing edges
        lines = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(lines)
        for j in range(1, 18):
            f = j / 18
            d.line([(x, y + (bot[n][1] - y) * f) for n, (x, y) in enumerate(top)], fill=int(16 * o), width=1)
        edges = Image.new("L", (w, h), 0)
        de = ImageDraw.Draw(edges)
        de.line(top, fill=int(200 * o), width=2 * ss // 2 + 1)
        de.line(bot, fill=int(110 * o), width=ss)
        glow = edges.filter(ImageFilter.GaussianBlur(6 * ss))
        for layer_l, col in ((glow, (80, 150, 255)), (lines, (140, 190, 255)), (edges, (150, 200, 255))):
            img = ImageChops.add(img, Image.merge("RGB", [layer_l.point(lambda v, k=k: v * k // 255) for k in col]))
    img = img.crop((w1, 0, 2 * w1, h))
    return unblack(img.resize((WAVES_W, WAVES_H), Image.LANCZOS))


def streak():
    """The light streak: a wide soft line with a bright core, 320 x 40 (drawn 2x wide)."""
    w, h = 320, 40
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            dx, dy = (x - w / 2) / (w / 2), (y - h / 2) / (h / 2)
            soft = math.exp(-(dx * dx * 3 + dy * dy * 9))
            core = math.exp(-((x - w / 2) ** 2 / 60 + (y - h / 2) ** 2 / 8))
            line = math.exp(-(dy * dy * 400)) * (1 - abs(dx)) * .5
            r = min(255, int(255 * (.35 * soft + core + .4 * line)))
            g = min(255, int(255 * (.6 * soft + core + .6 * line)))
            b = min(255, int(255 * (1.0 * soft + core + .9 * line)))
            px[x, y] = (r, g, b)
    return unblack(img)


def intro_glow():
    """Round blue glow behind the name, 128 px (drawn scaled to ~360-580 px)."""
    n = 128
    img = Image.new("RGB", (n, n))
    px = img.load()
    for y in range(n):
        for x in range(n):
            t = min(1, math.hypot(x - n / 2, y - n / 2) / (n / 2))
            v = (1 - t) ** 2
            px[x, y] = (int(40 * v), int(110 * v), int(255 * v))
    return unblack(img)


def emblem_blur():
    """The wordmark out of focus, for the first moment of the intro (same box as emblem.png)."""
    ss = 2
    n = 200 * ss
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    img = glow_text(img, (n / 2, n / 2), NAME, 50 * ss, 6 * ss, 14 * ss, strength=1.3)
    return img.filter(ImageFilter.GaussianBlur(7 * ss)).resize((200, 200), Image.LANCZOS)


# ---------------------------------------------------------------- bubble / LiveArea

def icon(size=128):
    """Bubble icon: the ribbons with PVITA on them (the bubble is a circle: keep it in the middle)."""
    ss = 8
    n = size * ss
    img = wall((n, n), focus=(.5, .62), zoom=1.25)
    img = darken(img, .35, top_only=True)
    # a round glow behind the name
    g = Image.new("L", (n, n), 0)
    ImageDraw.Draw(g).ellipse((n * .18, n * .26, n * .82, n * .74), fill=150)
    g = g.filter(ImageFilter.GaussianBlur(n * .12))
    img = Image.composite(Image.new("RGB", (n, n), (40, 110, 255)), img, g)
    img = glow_text(img, (n / 2, n * .46), NAME, 31 * ss, 2 * ss, 5 * ss, font=FONT_SEMILIGHT, strength=1.3)
    return img.convert("RGB").resize((size, size), Image.LANCZOS)


def pic0():
    """Shown behind the LiveArea while the bubble is selected."""
    img = darken(wall((960, 544)), .15)
    img = glow_text(img, (480, 236), NAME, 92, 12, 16)
    f = ImageFont.truetype(FONT_SEMI, 22)
    img = Image.alpha_composite(img, text_layer(img.size, (480, 306), "Your games, one tap away", f, (200, 215, 240, 220)))
    return img.convert("RGB")


def livearea_bg():
    return darken(wall((840, 500)), .2, top_only=True)


def startup():
    """The LiveArea gate (the big Start button)."""
    ss = 4
    img = wall((280 * ss, 158 * ss), focus=(.5, .55))
    img = glow_text(img, (140 * ss, 70 * ss), NAME, 46 * ss, 6 * ss, 8 * ss)
    return img.convert("RGB").resize((280, 158), Image.LANCZOS)


def main():
    import importlib.util
    spec = importlib.util.spec_from_file_location("make_assets", Path(__file__).with_name("make_assets.py"))
    ma = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ma)
    for name, img in (("emblem.png", emblem()), ("splash_bg.png", splash_bg()), ("intro_bg.png", intro_bg()),
                      ("intro_waves_a.png", waves(0)), ("intro_waves_b.png", waves(1)), ("intro_streak.png", streak()),
                      ("intro_glow.png", intro_glow()), ("emblem_blur.png", emblem_blur())):
        img.save(APP_ASSETS / name, optimize=True)
        print("app/assets/" + name, img.size)
    wallpaper_jpg().save(APP_ASSETS / "wallpaper.jpg", quality=90)
    print("app/assets/wallpaper.jpg", (960, 544))
    for path, img in ((SCE_SYS / "icon0.png", icon()), (SCE_SYS / "pic0.png", pic0()),
                      (LIVEAREA / "bg.png", livearea_bg()), (LIVEAREA / "startup.png", startup())):
        ma.indexed(img).save(path, optimize=True)
        print(path.relative_to(ROOT).as_posix(), img.size, "indexed")


if __name__ == "__main__":
    main()
