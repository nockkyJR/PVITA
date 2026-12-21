"""Icons for the Retro systems (app/roms.lua): one shared 128 px tile per system, in the style of
noicon.png and library.png (make_assets.py): a slate tile, a white glyph of the kind of machine,
and the system's short label. Drawn here from shapes and text only: no makers' logos or art.

    python -I tools/make_system_assets.py

Reads the systems (key and short label) from app/roms.lua, writes app/assets/sys_<key>.png and a
preview sheet debug/sys_icons.png.
"""
import importlib.util
import re
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

_spec = importlib.util.spec_from_file_location("make_assets", Path(__file__).with_name("make_assets.py"))
base = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(base)

ROOT = Path(__file__).resolve().parent.parent
APP_ASSETS = ROOT / "app" / "assets"
N = 128
BG = (52, 56, 68, 255)
INK = (240, 242, 246, 255)
FONT_BOLD = "C:/Windows/Fonts/segoeuib.ttf"

FAMILY = {
    "handheld": ("gba", "gbc", "gb", "nds", "3ds", "gg", "ngpc", "ws", "wsc", "lynx"),
    "cart": ("nes", "snes", "n64", "md", "sms", "32x", "pce", "tg16", "a2600", "a5200", "a7800", "coleco", "vectrex"),
    "disc": ("segacd", "dc", "ps1", "pcecd", "tgcd"),
    "arcade": ("fba", "mame2003", "mame2000", "neogeo"),
    "computer": ("msx", "msx2", "zx", "c64", "amiga", "atarist", "dos"),
    "pico": ("pico8",),
    "pointer": ("scummvm",),
    "book": ("easyrpg",),
}
# a soft glow of the family's colour behind the glyph (the tiles stay one set)
ACCENT = {
    "handheld": (88, 170, 255), "cart": (255, 120, 120), "disc": (150, 130, 255), "arcade": (255, 190, 80),
    "computer": (90, 220, 170), "pico": (255, 110, 190), "pointer": (120, 210, 255), "book": (230, 170, 110),
}


def systems():
    src = (ROOT / "app" / "roms.lua").read_text(encoding="utf-8")
    return re.findall(r'\{ key = "([\w]+)", name = "[^"]*", short = "([^"]*)"', src)


def family(key):
    for f, keys in FAMILY.items():
        if key in keys:
            return f
    return "cart"


def glyph(d, s, fam):
    """White glyph centred at (64, 50), about 56 px wide."""
    cx, cy = 64 * s, 50 * s
    ink, bg = INK, BG
    if fam == "handheld":
        w, h = 38 * s, 54 * s
        d.rounded_rectangle((cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2), radius=7 * s, fill=ink)
        d.rounded_rectangle((cx - 13 * s, cy - 20 * s, cx + 13 * s, cy - 1 * s), radius=2 * s, fill=bg)
        d.rectangle((cx - 12 * s, cy + 11 * s, cx - 4 * s, cy + 14 * s), fill=bg)
        d.rectangle((cx - 9.5 * s, cy + 8.5 * s, cx - 6.5 * s, cy + 16.5 * s), fill=bg)
        for bx, by in ((8, 10), (12, 15)):
            r = 2.6 * s
            d.ellipse((cx + bx * s - r, cy + by * s - r, cx + bx * s + r, cy + by * s + r), fill=bg)
    elif fam == "cart":
        w, h = 50 * s, 46 * s
        x0, y0 = cx - w / 2, cy - h / 2
        d.rounded_rectangle((x0, y0, x0 + w, y0 + h), radius=5 * s, fill=ink)
        d.rectangle((x0 + 8 * s, y0 + h - 7 * s, x0 + w - 8 * s, y0 + h + 1 * s), fill=bg)
        d.rounded_rectangle((x0 + 9 * s, y0 + 8 * s, x0 + w - 9 * s, y0 + h - 15 * s), radius=3 * s, fill=bg)
        for i in range(5):
            x = x0 + (11 + i * 7) * s
            d.rectangle((x, y0 + h - 5 * s, x + 3.5 * s, y0 + h + 1 * s), fill=ink)
    elif fam == "disc":
        r = 27 * s
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=ink)
        r2 = 9 * s
        d.ellipse((cx - r2, cy - r2, cx + r2, cy + r2), fill=bg)
        r3 = 4 * s
        d.ellipse((cx - r3, cy - r3, cx + r3, cy + r3), fill=ink)
        d.arc((cx - 20 * s, cy - 20 * s, cx + 20 * s, cy + 20 * s), 200, 250, fill=bg, width=round(2.4 * s))
    elif fam == "arcade":
        d.rounded_rectangle((cx - 28 * s, cy + 8 * s, cx + 28 * s, cy + 24 * s), radius=5 * s, fill=ink)
        d.rectangle((cx - 3 * s, cy - 12 * s, cx + 3 * s, cy + 10 * s), fill=ink)
        r = 10 * s
        d.ellipse((cx - r, cy - 30 * s, cx + r, cy - 10 * s), fill=ink)
        for bx in (14, 22):
            rb = 3 * s
            d.ellipse((cx + bx * s - rb, cy + 16 * s - rb, cx + bx * s + rb, cy + 16 * s + rb), fill=bg)
    elif fam == "computer":
        d.rounded_rectangle((cx - 24 * s, cy - 26 * s, cx + 24 * s, cy + 6 * s), radius=4 * s, fill=ink)
        d.rectangle((cx - 19 * s, cy - 21 * s, cx + 19 * s, cy + 1 * s), fill=bg)
        d.rounded_rectangle((cx - 30 * s, cy + 11 * s, cx + 30 * s, cy + 25 * s), radius=3 * s, fill=ink)
        for row in range(2):
            for i in range(9):
                x = cx - 26 * s + i * 6 * s
                y = cy + 14 * s + row * 5 * s
                d.rectangle((x, y, x + 3.6 * s, y + 2.6 * s), fill=bg)
    elif fam == "pico":
        d.rounded_rectangle((cx - 26 * s, cy - 26 * s, cx + 26 * s, cy + 26 * s), radius=6 * s, fill=ink)
        d.rectangle((cx - 19 * s, cy - 19 * s, cx + 19 * s, cy + 19 * s), fill=bg)
        for px, py in ((-10, -6), (-4, -6), (4, -6), (10, -6), (-10, 6), (10, 6), (-4, 10), (4, 10)):
            d.rectangle((cx + px * s - 2.5 * s, cy + py * s - 2.5 * s, cx + px * s + 2.5 * s, cy + py * s + 2.5 * s), fill=ink)
    elif fam == "pointer":
        pts = [(-14, -26), (-14, 18), (-3, 8), (5, 26), (12, 23), (4, 5), (18, 5)]
        d.polygon([(cx + x * s, cy + y * s) for x, y in pts], fill=ink)
    elif fam == "book":
        d.rounded_rectangle((cx - 26 * s, cy - 22 * s, cx - 1 * s, cy + 24 * s), radius=3 * s, fill=ink)
        d.rounded_rectangle((cx + 1 * s, cy - 22 * s, cx + 26 * s, cy + 24 * s), radius=3 * s, fill=ink)
        for i in range(4):
            y = cy - 12 * s + i * 8 * s
            d.rectangle((cx - 21 * s, y, cx - 6 * s, y + 2.4 * s), fill=bg)
            d.rectangle((cx + 6 * s, y, cx + 21 * s, y + 2.4 * s), fill=bg)


def tile(key, short):
    fam = family(key)
    img = Image.new("RGBA", (N, N), BG)
    glow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    ar, ag, ab = ACCENT[fam]
    for i in range(24, 0, -1):  # a soft round glow behind the glyph
        r = 18 + i * 2.6
        gd.ellipse((64 - r, 50 - r, 64 + r, 50 + r), fill=(ar, ag, ab, int(5 + (24 - i) * 0.9)))
    img = Image.alpha_composite(img, glow)

    def draw(d, s):
        glyph(d, s, fam)
    img = Image.alpha_composite(img, base.smooth((N, N), draw))
    # the label: as big as fits 108 px, at most 24 px
    d = ImageDraw.Draw(img)
    size = 24
    while size > 12:
        font = ImageFont.truetype(FONT_BOLD, size)
        if d.textlength(short, font=font) <= 108:
            break
        size -= 1
    w = d.textlength(short, font=font)
    d.text(((N - w) / 2, 110 - size), short, font=font, fill=INK)
    # a thin accent line under the label
    d.rounded_rectangle((52, 116, 76, 118), radius=1, fill=(ar, ag, ab, 255))
    return img


def main():
    items = systems()
    assert items, "no systems found in app/roms.lua"
    sheet = Image.new("RGBA", (8 * (N + 8) + 8, ((len(items) + 7) // 8) * (N + 8) + 8), (20, 22, 28, 255))
    for i, (key, short) in enumerate(items):
        img = tile(key, short)
        img.save(APP_ASSETS / f"sys_{key}.png", optimize=True)
        sheet.paste(img, (8 + (i % 8) * (N + 8), 8 + (i // 8) * (N + 8)))
    out = ROOT / "debug" / "sys_icons.png"
    out.parent.mkdir(exist_ok=True)
    sheet.save(out)
    print(f"{len(items)} system icons -> app/assets/sys_*.png, preview {out}")


if __name__ == "__main__":
    main()
