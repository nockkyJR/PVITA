"""Generate every image the launcher and its VPK need.

    python tools/make_assets.py

Writes:
  app/assets/*.png         images drawn by index.lua at runtime (RGBA)
  sce_sys/**.png           bubble icon, boot image and LiveArea art (8-bit indexed,
                           which is what the Vita's LiveArea expects)
"""
import importlib.util
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

# bubble / LiveArea art lives in icon_art.py (the "Neon Tile" design); loaded by path because
# this script runs with python -I, which leaves its own folder off sys.path
_spec = importlib.util.spec_from_file_location("icon_art", Path(__file__).with_name("icon_art.py"))
art = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(art)

ROOT = Path(__file__).resolve().parent.parent
APP_ASSETS = ROOT / "app" / "assets"
SCE_SYS = ROOT / "sce_sys"
LIVEAREA = SCE_SYS / "livearea" / "contents"

SS = 4  # supersampling factor for smooth (anti-aliased) edges

FONT_BOLD = Path("C:/Windows/Fonts/segoeuib.ttf")
FONT_SEMI = Path("C:/Windows/Fonts/seguisb.ttf")


def smooth(size, draw_fn):
    """Draw at SS x size, then downscale: cheap anti-aliasing."""
    w, h = size
    big = Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(big), SS)
    return big.resize((w, h), Image.LANCZOS)


def lerp(a, b, t):
    return a + (b - a) * t


# ---------------------------------------------------------------- runtime assets

def shade():
    """Darkening overlay so text stays readable on any game art (same as the mockup).

    Half the screen size, drawn at 2x: a smooth gradient looks the same and loads 4x faster."""
    w, h = 480, 272
    img = Image.new("RGBA", (w, h))
    px = img.load()

    def ramp(pos, stops):
        for (p0, a0), (p1, a1) in zip(stops, stops[1:]):
            if p0 <= pos <= p1:
                return lerp(a0, a1, (pos - p0) / (p1 - p0))
        return stops[-1][1]

    left = [ramp(x / w, [(0, .78), (.38, .45), (.70, 0), (1, 0)]) for x in range(w)]
    for y in range(h):
        fy = y / h
        bottom = ramp(1 - fy, [(0, .85), (.45, 0), (1, 0)])
        top = ramp(fy, [(0, .55), (.28, 0), (1, 0)])
        keep_y = (1 - bottom) * (1 - top)
        for x in range(w):
            a = 1 - (1 - left[x]) * keep_y
            px[x, y] = (0, 0, 0, round(a * 255))
    return img


def pill(w, h, rgba):
    return smooth((w, h), lambda d, s: d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=h * s // 2, fill=rgba))


def circle(d_px, rgba):
    return smooth((d_px, d_px), lambda d, s: d.ellipse((0, 0, d_px * s - 1, d_px * s - 1), fill=rgba))


def selection_frame():
    """Ring around the selected tile. Drawn for an 88 px tile with an 8 px margin (104 px)."""
    size, m, tile, r = 104, 8, 88, 16

    def draw(d, s):
        # faint outer ring (2..5 px outside the tile)
        d.rounded_rectangle(((m - 5) * s, (m - 5) * s, (m + tile + 5) * s, (m + tile + 5) * s),
                            radius=(r + 5) * s, outline=(255, 255, 255, 46), width=3 * s)
        # white ring (0..2 px outside the tile)
        d.rounded_rectangle(((m - 2) * s, (m - 2) * s, (m + tile + 2) * s, (m + tile + 2) * s),
                            radius=(r + 2) * s, outline=(255, 255, 255, 255), width=2 * s)
    return smooth((size, size), draw)


def focus_ring(w, h):
    """Ring around the hero button the pad has focused (Play: a 150 x 42 pill, Options: a 42 px
    circle): a white ring 3 px out (the gap keeps it apart from a white button) and a faint one
    round it. Drawn with a 10 px margin."""
    m, r, g = 10, h // 2, 3

    def draw(d, s):
        o = g + 5  # faint ring: 5..8 px out
        d.rounded_rectangle(((m - o) * s, (m - o) * s, (m + w + o) * s, (m + h + o) * s),
                            radius=(r + o) * s, outline=(255, 255, 255, 46), width=3 * s)
        o = g + 2  # white ring: 3..5 px out
        d.rounded_rectangle(((m - o) * s, (m - o) * s, (m + w + o) * s, (m + h + o) * s),
                            radius=(r + o) * s, outline=(255, 255, 255, 255), width=2 * s)
    return smooth((w + 2 * m, h + 2 * m), draw)

def tile_shadow():
    """Soft shadow under each tile (for a 88 px tile, 24 px margin)."""
    size, m = 136, 24
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((m, m + 6, m + 88, m + 94), radius=16, fill=(0, 0, 0, 150))
    return img.filter(ImageFilter.GaussianBlur(9))


def glyph(kind):
    """Controller button hint: a 26 px faint circle with a white symbol (22 px until 0.4: on the
    Vita the hints were too small to read and tap)."""
    n = 26

    def draw(d, s):
        d.ellipse((0, 0, n * s - 1, n * s - 1), fill=(255, 255, 255, 46))
        c, k, lw = n * s / 2, 5.4 * s, round(1.9 * s)
        if kind == "cross":
            d.line((c - k, c - k, c + k, c + k), fill="white", width=lw)
            d.line((c - k, c + k, c + k, c - k), fill="white", width=lw)
        elif kind == "circle":
            d.ellipse((c - k, c - k, c + k, c + k), outline="white", width=lw)
        elif kind == "triangle":
            d.polygon([(c, c - k * 1.05), (c + k * 1.05, c + k * .75), (c - k * 1.05, c + k * .75)], outline="white", width=lw)
        elif kind == "square":
            d.rectangle((c - k * .85, c - k * .85, c + k * .85, c + k * .85), outline="white", width=lw)
    return smooth((n, n), draw)


def shoulder(letter):
    """L / R shoulder-button hint (sized with glyph)."""
    w, h = 24, 19
    font = ImageFont.truetype(str(FONT_BOLD), 13 * SS)

    def draw(d, s):
        d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=5 * s, fill=(255, 255, 255, 46))
        d.text((w * s / 2, h * s / 2), letter, font=font, fill="white", anchor="mm")
    return smooth((w, h), draw)


def library_icon():
    """Tile for 'Pustaka game' (all games). 128 px like a real icon0.png."""
    n = 128

    def draw(d, s):
        d.rectangle((0, 0, n * s, n * s), fill=(58, 62, 74, 255))
        cell, gap = 16 * s, 8 * s
        start = (n * s - (3 * cell + 2 * gap)) / 2
        for r in range(3):
            for c in range(3):
                x, y = start + c * (cell + gap), start + r * (cell + gap)
                d.rounded_rectangle((x, y, x + cell, y + cell), radius=3 * s, fill=(240, 242, 246, 255))
    return smooth((n, n), draw)


def folder_icon():
    """Tile for one of the user's categories (categories.lua): a folder, on the library tile's slate."""
    n = 128

    def draw(d, s):
        d.rectangle((0, 0, n * s, n * s), fill=(58, 62, 74, 255))
        x0, x1, y0, y1 = 28 * s, 100 * s, 38 * s, 92 * s
        # the tab, then the folder's back and its lighter front
        d.rounded_rectangle((x0, y0 - 8 * s, x0 + 30 * s, y0 + 8 * s), radius=4 * s, fill=(196, 200, 210, 255))
        d.rounded_rectangle((x0, y0, x1, y1), radius=6 * s, fill=(196, 200, 210, 255))
        d.rounded_rectangle((x0, y0 + 12 * s, x1, y1), radius=6 * s, fill=(240, 242, 246, 255))
    return smooth((n, n), draw)


def no_icon():
    """Fallback tile for an app whose icon can't be read: a simple game pad."""
    n = 128

    def draw(d, s):
        d.rectangle((0, 0, n * s, n * s), fill=(52, 56, 68, 255))
        cx, cy = n * s / 2, n * s / 2
        w, h = 66 * s, 34 * s
        d.rounded_rectangle((cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2), radius=h / 2, fill=(225, 228, 235, 255))
        # d-pad
        px, py, a, t = cx - 17 * s, cy, 8 * s, 3 * s
        d.rectangle((px - a, py - t, px + a, py + t), fill=(52, 56, 68, 255))
        d.rectangle((px - t, py - a, px + t, py + a), fill=(52, 56, 68, 255))
        # face buttons
        for dx, dy in ((14, -6), (22, 2), (14, 10), (6, 2)):
            r = 3.4 * s
            bx, by = cx + dx * s, cy + (dy - 2) * s
            d.ellipse((bx - r, by - r, bx + r, by + r), fill=(52, 56, 68, 255))
    return smooth((n, n), draw)


def start_glyph():
    """START button hint (the Vita's own options button), sized with glyph."""
    w, h = 44, 19
    font = ImageFont.truetype(str(FONT_BOLD), round(10.5 * SS))

    def draw(d, s):
        d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=h * s // 2, fill=(255, 255, 255, 46))
        d.text((w * s / 2, h * s / 2 + s / 2), "START", font=font, fill="white", anchor="mm")
    return smooth((w, h), draw)


def gear():
    """Settings icon for the top bar."""
    n = 22

    def draw(d, s):
        import math
        c = n * s / 2
        teeth = []
        for i in range(16):
            a = math.pi * 2 * i / 16
            r = (9.6 if i % 2 == 0 else 7.4) * s
            teeth.append((c + r * math.cos(a), c + r * math.sin(a)))
        d.polygon(teeth, fill="white")
        d.ellipse((c - 7.2 * s, c - 7.2 * s, c + 7.2 * s, c + 7.2 * s), fill="white")
        d.ellipse((c - 3.4 * s, c - 3.4 * s, c + 3.4 * s, c + 3.4 * s), fill=(0, 0, 0, 0))
    return smooth((n, n), draw)


def fav_badge():
    """Star on a dark disc: marks a favourite in the Game Library."""
    import math
    n = 22

    def draw(d, s):
        d.ellipse((0, 0, n * s - 1, n * s - 1), fill=(16, 18, 26, 230))
        c, pts = n * s / 2, []
        for i in range(10):
            a = -math.pi / 2 + math.pi * i / 5
            r = (7.4 if i % 2 == 0 else 3.1) * s
            pts.append((c + r * math.cos(a), c + 0.4 * s + r * math.sin(a)))
        d.polygon(pts, fill=(255, 206, 84, 255))
    return smooth((n, n), draw)


def rounded(w, h, r, rgba):
    return smooth((w, h), lambda d, s: d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=r * s, fill=rgba))


def unblack(rgb):
    """An image drawn on black -> RGBA that looks the same when blended over a dark screen."""
    rgb = rgb.convert("RGB")
    out = Image.new("RGBA", rgb.size)
    src, dst = rgb.load(), out.load()
    for y in range(rgb.height):
        for x in range(rgb.width):
            r, g, b = src[x, y]
            a = max(r, g, b)
            dst[x, y] = (0, 0, 0, 0) if a == 0 else (r * 255 // a, g * 255 // a, b * 255 // a, a)
    return out


def splash_emblem():
    """The neon tile with its glow, alone, for the boot splash (drawn on black, then made transparent)."""
    n, ss = 200, 4
    big = Image.new("RGB", (n * ss, n * ss), (0, 0, 0))
    t = 112 * ss
    img = art.neon_tile(big, (n * ss - t) / 2, (n * ss - t) / 2, t)
    return unblack(img.convert("RGB").resize((n, n), Image.LANCZOS))


def splash_backdrop():
    """Boot splash background, half size (drawn at 2x; it is only soft gradients)."""
    return art.neon_backdrop((480, 272), center=(.5, .44)).convert("RGB")


def sparkle_glint():
    n, ss = 32, 4
    big = Image.new("RGB", (n * ss, n * ss), (0, 0, 0))
    img = art.sparkles(big, ((n * ss / 2, n * ss / 2, 11 * ss),), 3 * ss)
    return unblack(img.convert("RGB").resize((n, n), Image.LANCZOS))


# ---------------------------------------------------------------- bubble / LiveArea art

def indexed(img):
    """LiveArea images must be 8-bit palette PNGs."""
    # Pillow ignores `dither` unless a palette is passed, so build the palette first:
    # without dithering, the soft gradients turn into visible rings
    rgb = img.convert("RGB")
    palette = rgb.quantize(colors=256, method=Image.Quantize.MEDIANCUT)
    return rgb.quantize(palette=palette, dither=Image.Dither.FLOYDSTEINBERG)


# ---------------------------------------------------------------- main

def main():
    APP_ASSETS.mkdir(parents=True, exist_ok=True)
    LIVEAREA.mkdir(parents=True, exist_ok=True)

    runtime = {
        "shade.png": shade(),
        "play.png": pill(150, 42, (255, 255, 255, 255)),
        "more.png": circle(42, (255, 255, 255, 46)),
        "more_on.png": circle(42, (255, 255, 255, 255)),
        "ring_play.png": focus_ring(150, 42),
        "ring_more.png": focus_ring(42, 42),
        "selframe.png": selection_frame(),
        "shadow.png": tile_shadow(),
        "g_cross.png": glyph("cross"),
        "g_circle.png": glyph("circle"),
        "g_triangle.png": glyph("triangle"),
        "g_square.png": glyph("square"),
        "g_l.png": shoulder("L"),
        "g_r.png": shoulder("R"),
        "library.png": library_icon(),
        "cat_folder.png": folder_icon(),
        "noicon.png": no_icon(),
        "toast.png": pill(420, 38, (20, 22, 28, 235)),
        "g_start.png": start_glyph(),
        "gear.png": gear(),
        "fav.png": fav_badge(),
        "rowsel_s.png": rounded(272, 40, 12, (255, 255, 255, 255)),
        "rowsel_l.png": rounded(552, 40, 12, (255, 255, 255, 255)),
        "modal_s.png": rounded(560, 300, 18, (18, 20, 28, 246)),
        "modal_l.png": rounded(600, 400, 18, (18, 20, 28, 246)),
        "sparkle.png": sparkle_glint(),
    }
    for name, img in runtime.items():
        img.save(APP_ASSETS / name, optimize=True)
        print("app/assets/" + name, img.size)

    # brand art (splash wordmark and backdrop, wallpaper, bubble and LiveArea): PVITA, from
    # tools/pvita_art.py and its Codex-made wallpaper
    spec = importlib.util.spec_from_file_location("pvita_art", Path(__file__).with_name("pvita_art.py"))
    pvita = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pvita)
    pvita.main()


if __name__ == "__main__":
    main()
