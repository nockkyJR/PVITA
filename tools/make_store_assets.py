"""Images for the Homebrew screen (app/store.lua), in the same style as make_assets.py.

    python -I tools/make_store_assets.py

Writes app/assets/homebrew.png (home row tile), homebrew_bg.jpg (its wallpaper, also behind
the Homebrew screen), pill2.png (second button) and badge_ok.png (the "installed" mark on a
tile). All drawn here: no third-party art.
"""
import importlib.util
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

_spec = importlib.util.spec_from_file_location("make_assets", Path(__file__).with_name("make_assets.py"))
base = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(base)

ROOT = Path(__file__).resolve().parent.parent
APP_ASSETS = ROOT / "app" / "assets"


def gradient(w, h, stops, angle_deg=35):
    """Linear gradient across a w x h RGBA image; stops = [(t, (r, g, b)), ...]."""
    a = np.radians(angle_deg)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    t = (xx * np.cos(a) + yy * np.sin(a))
    t = (t - t.min()) / max(1e-6, t.max() - t.min())
    out = np.zeros((h, w, 3), np.float32)
    ts = [st[0] for st in stops]
    for ch in range(3):
        out[..., ch] = np.interp(t, ts, [st[1][ch] for st in stops])
    alpha = np.full((h, w, 1), 255, np.float32)
    return Image.fromarray(np.concatenate([out, alpha], 2).astype(np.uint8), "RGBA")


def glow(size, cx, cy, r, rgb, alpha):
    """A soft round light (radial falloff), as an RGBA layer."""
    w, h = size
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / r
    a = np.clip(1 - d, 0, 1) ** 2 * alpha
    layer = np.zeros((h, w, 4), np.float32)
    layer[..., :3] = rgb
    layer[..., 3] = a * 255
    return Image.fromarray(layer.astype(np.uint8), "RGBA")


def homebrew_icon():
    """Home row tile for Homebrew: an arrow dropping into an open box, on an indigo-teal
    gradient. 128 px like icon0.png (index.lua rounds the corners)."""
    n, s = 128, 4
    big = gradient(n * s, n * s, [(0, (64, 46, 214)), (0.55, (40, 98, 222)), (1, (16, 190, 172))])
    big.alpha_composite(glow((n * s, n * s), 20 * s, 10 * s, 110 * s, (255, 255, 255), 0.35))
    big.alpha_composite(glow((n * s, n * s), 110 * s, 128 * s, 90 * s, (10, 14, 40), 0.45))

    # soft shadow under the box
    sh = Image.new("RGBA", big.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse((30 * s, 98 * s, 98 * s, 112 * s), fill=(8, 10, 30, 120))
    big.alpha_composite(sh.filter(ImageFilter.GaussianBlur(5 * s)))

    d = ImageDraw.Draw(big)
    white, soft = (255, 255, 255, 255), (226, 234, 255, 255)
    # box: body, then two open flaps leaning out
    bx1, bx2, by1, by2 = 32 * s, 96 * s, 66 * s, 104 * s
    d.rounded_rectangle((bx1, by1, bx2, by2), radius=6 * s, fill=white)
    d.rectangle((bx1, by1, bx2, by1 + 6 * s), fill=soft)
    d.polygon([(bx1, by1), (bx1 + 22 * s, by1), (bx1 + 12 * s, by1 - 12 * s), (bx1 - 12 * s, by1 - 12 * s)], fill=soft)
    d.polygon([(bx2, by1), (bx2 - 22 * s, by1), (bx2 - 12 * s, by1 - 12 * s), (bx2 + 12 * s, by1 - 12 * s)], fill=soft)
    # a slot on the box front
    d.rounded_rectangle((52 * s, 80 * s, 76 * s, 86 * s), radius=3 * s, fill=(64, 80, 200, 255))
    # arrow coming down into the box
    cx = n * s / 2
    d.rounded_rectangle((cx - 7 * s, 14 * s, cx + 7 * s, 50 * s), radius=4 * s, fill=white)
    d.polygon([(cx - 20 * s, 42 * s), (cx + 20 * s, 42 * s), (cx, 64 * s)], fill=white)
    return big.resize((n, n), Image.LANCZOS)


def glyph_on(d, gx, gy, kind, a):
    """Faint app glyphs for the wallpaper tiles: download, gamepad, star, grid."""
    c = (255, 255, 255, min(255, a))
    if kind == 0:
        d.rounded_rectangle((gx - 9, gy - 40, gx + 9, gy + 6), radius=6, fill=c)
        d.polygon([(gx - 28, gy - 4), (gx + 28, gy - 4), (gx, gy + 28)], fill=c)
        d.rounded_rectangle((gx - 40, gy + 34, gx + 40, gy + 44), radius=5, fill=c)
    elif kind == 1:
        d.rounded_rectangle((gx - 50, gy - 24, gx + 50, gy + 26), radius=25, fill=c)
        d.rectangle((gx - 34, gy - 4, gx - 14, gy + 4), fill=(0, 0, 0, 0))
        d.rectangle((gx - 28, gy - 10, gx - 20, gy + 10), fill=(0, 0, 0, 0))
        for dx, dy in [(22, -6), (32, 4)]:
            d.ellipse((gx + dx - 5, gy + dy - 5, gx + dx + 5, gy + dy + 5), fill=(0, 0, 0, 0))
    elif kind == 2:
        pts = []
        for i in range(10):
            r = 40 if i % 2 == 0 else 17
            t = -np.pi / 2 + i * np.pi / 5
            pts.append((gx + r * np.cos(t), gy + r * np.sin(t)))
        d.polygon(pts, fill=c)
    else:
        for r in range(2):
            for k in range(2):
                x, y = gx - 34 + k * 38, gy - 34 + r * 38
                d.rounded_rectangle((x, y, x + 30, y + 30), radius=7, fill=c)


def homebrew_wallpaper():
    """960 x 544 art behind the Homebrew tile and the Homebrew screen: dark navy, soft lights,
    and a tilted shelf of translucent app tiles on the right. Left side kept dark for the title."""
    W, H = 960, 544
    img = gradient(W, H, [(0, (6, 9, 28)), (0.6, (10, 18, 48)), (1, (14, 22, 60))], angle_deg=20)
    for cx, cy, r, rgb, a in [(760, 150, 330, (20, 184, 166), 0.55), (900, 470, 360, (124, 58, 237), 0.55),
                              (520, 20, 260, (37, 99, 235), 0.40), (980, 40, 200, (219, 39, 119), 0.30),
                              (300, 560, 300, (37, 99, 235), 0.22)]:
        img.alpha_composite(glow((W, H), cx, cy, r, rgb, a))

    # a flat grid of app tiles, then tilted into perspective
    tw, th = 1300, 900
    tiles = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    td = ImageDraw.Draw(tiles)
    size, gap = 150, 34
    rng = np.random.default_rng(7)
    for r in range(5):
        for c in range(7):
            x, y = 20 + c * (size + gap), 20 + r * (size + gap)
            a = int(rng.uniform(26, 70))
            td.rounded_rectangle((x, y, x + size, y + size), radius=34, fill=(255, 255, 255, a),
                                 outline=(255, 255, 255, min(255, a + 60)), width=3)
            if rng.uniform() < 0.2:    # a few tiles carry a faint glyph
                glyph_on(td, x + size / 2, y + size / 2, int(rng.integers(4)), a + 60)

    def coeffs(src, dst):
        m = []
        for (x, y), (u, v) in zip(dst, src):
            m.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
            m.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        return np.linalg.solve(np.array(m, float), np.array(src, float).reshape(8)).tolist()

    out_w, out_h = 760, 600
    quad = [(250, 40), (760, -60), (760, 640), (190, 470)]   # where the grid's corners land
    tilted = tiles.transform((out_w, out_h), Image.PERSPECTIVE,
                             coeffs([(0, 0), (tw, 0), (tw, th), (0, th)], quad), Image.BICUBIC)
    # fade the shelf out towards the left, where the title sits
    fade = np.clip((np.arange(out_w, dtype=np.float32) - 200) / 260, 0, 1)
    arr = np.array(tilted, np.float32)
    arr[..., 3] *= fade[None, :]
    tilted = Image.fromarray(arr.astype(np.uint8), "RGBA")
    img.alpha_composite(tilted, (W - out_w + 40, -30))

    # two soft ribbons of light sweeping up to the right
    rb = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rb)
    for off, rgb, wdt, al in [(0, (94, 234, 212), 5, 150), (38, (167, 139, 250), 3, 120), (70, (96, 165, 250), 2, 90)]:
        pts = [(x, 470 - off - 0.55 * (x - 120) - 60 * np.sin((x - 120) / 260)) for x in range(120, W + 40, 8)]
        rd.line(pts, fill=rgb + (al,), width=wdt, joint="curve")
    ramp = np.clip((np.arange(W, dtype=np.float32) - 140) / 360, 0, 1)   # fade in from the left
    for radius in (6, 1.2):
        arr = np.array(rb.filter(ImageFilter.GaussianBlur(radius)), np.float32)
        arr[..., 3] *= ramp[None, :]
        img.alpha_composite(Image.fromarray(arr.astype(np.uint8), "RGBA"))

    # specks of light
    sp = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sp)
    for _ in range(70):
        x, y = rng.uniform(380, W), rng.uniform(0, H)
        r = rng.uniform(0.8, 2.2)
        sd.ellipse((x - r, y - r, x + r, y + r), fill=(255, 255, 255, int(rng.uniform(60, 200))))
    img.alpha_composite(sp.filter(ImageFilter.GaussianBlur(0.6)))
    return img.convert("RGB")


def ok_badge():
    """Green round mark with a white tick, drawn on tiles of installed homebrew."""
    n = 22

    def draw(d, s):
        d.ellipse((0, 0, n * s - 1, n * s - 1), fill=(20, 22, 28, 255))
        d.ellipse((2 * s, 2 * s, (n - 2) * s, (n - 2) * s), fill=(52, 199, 120, 255))
        d.line([(6.5 * s, 11.5 * s), (9.6 * s, 14.6 * s), (15.5 * s, 7.8 * s)], fill=(255, 255, 255, 255),
               width=int(2.6 * s), joint="curve")
    return base.smooth((n, n), draw)


def main():
    APP_ASSETS.mkdir(parents=True, exist_ok=True)
    images = {
        "homebrew.png": homebrew_icon(),
        "pill2.png": base.pill(150, 42, (255, 255, 255, 46)),
        "badge_ok.png": ok_badge(),
    }
    for name, img in images.items():
        img.save(APP_ASSETS / name, optimize=True)
        print("app/assets/" + name, img.size)
    wall = homebrew_wallpaper()
    wall.save(APP_ASSETS / "homebrew_bg.jpg", quality=90, optimize=True)
    print("app/assets/homebrew_bg.jpg", wall.size)


if __name__ == "__main__":
    main()
