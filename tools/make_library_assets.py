"""Images for the Game Library's search, sort and filter (app/library.lua), in the style of
make_assets.py.

    python -I tools/make_library_assets.py

Writes app/assets/:
  pill_l.png, pill_r.png   the round ends of a 32 px pill (ui.pill draws the middle), white:
                           drawn tinted, for the toolbar buttons, the search chip and menu rows
  i_search.png             magnifier (toolbar Search button, search chip)
  i_sort.png               sort-and-filter lines (toolbar button)
  i_close.png              the cross on the search chip
  i_check.png              the chosen sort and filter in the menu
  g_select.png             SELECT button hint, like g_start.png
All white on transparent (tinted when drawn) and drawn here: no third-party art.
"""
import importlib.util
from pathlib import Path

from PIL import ImageFont

_spec = importlib.util.spec_from_file_location("make_assets", Path(__file__).with_name("make_assets.py"))
base = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(base)

ROOT = Path(__file__).resolve().parent.parent
APP_ASSETS = ROOT / "app" / "assets"
PILL_H = 32


def pill_end(side):
    """Half of a PILL_H circle: the left or the right end of a pill."""
    r = PILL_H // 2

    def draw(d, s):
        x0 = 0 if side == "l" else -r * s
        d.ellipse((x0, 0, x0 + PILL_H * s - 1, PILL_H * s - 1), fill="white")
    return base.smooth((r, PILL_H), draw)


def search_icon():
    n = 18

    def draw(d, s):
        lw = round(2 * s)
        d.ellipse((2 * s, 2 * s, 12.5 * s, 12.5 * s), outline="white", width=lw)
        d.line((11 * s, 11 * s, 16 * s, 16 * s), fill="white", width=round(2.4 * s))
    return base.smooth((n, n), draw)


def sort_icon():
    """Three lines, long to short, with a small down arrow beside them."""
    n = 18

    def draw(d, s):
        h = round(2 * s)
        for i, w in enumerate((11, 8, 5)):
            y = (4 + i * 5) * s
            d.rounded_rectangle((1 * s, y - h / 2, (1 + w) * s, y + h / 2), radius=h / 2, fill="white")
        d.line((14.5 * s, 3 * s, 14.5 * s, 14 * s), fill="white", width=round(1.8 * s))
        d.polygon([(11.5 * s, 11.5 * s), (17.5 * s, 11.5 * s), (14.5 * s, 15.5 * s)], fill="white")
    return base.smooth((n, n), draw)


def close_icon():
    n = 16

    def draw(d, s):
        lw, a, b = round(2 * s), 4 * s, 12 * s
        d.line((a, a, b, b), fill="white", width=lw)
        d.line((a, b, b, a), fill="white", width=lw)
    return base.smooth((n, n), draw)


def check_icon():
    n = 16

    def draw(d, s):
        d.line([(2.5 * s, 8.5 * s), (6.5 * s, 12.5 * s), (13.5 * s, 4 * s)], fill="white",
               width=round(2.2 * s), joint="curve")
    return base.smooth((n, n), draw)


def select_glyph():
    """SELECT button hint, the same shape as make_assets.start_glyph."""
    w, h = 50, 19
    font = ImageFont.truetype(str(base.FONT_BOLD), round(10.5 * base.SS))

    def draw(d, s):
        d.rounded_rectangle((0, 0, w * s - 1, h * s - 1), radius=h * s // 2, fill=(255, 255, 255, 46))
        d.text((w * s / 2, h * s / 2 + s / 2), "SELECT", font=font, fill="white", anchor="mm")
    return base.smooth((w, h), draw)


def main():
    APP_ASSETS.mkdir(parents=True, exist_ok=True)
    images = {
        "pill_l.png": pill_end("l"),
        "pill_r.png": pill_end("r"),
        "i_search.png": search_icon(),
        "i_sort.png": sort_icon(),
        "i_close.png": close_icon(),
        "i_check.png": check_icon(),
        "g_select.png": select_glyph(),
    }
    for name, img in images.items():
        img.save(APP_ASSETS / name, optimize=True)
        print("app/assets/" + name, img.size)


if __name__ == "__main__":
    main()
