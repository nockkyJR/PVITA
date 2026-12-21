"""Draw the quick menu's icons and the status bar's charging bolt (original line art).

    python -E -P tools/make_quick_assets.py

Writes app/assets/qm_*.png (32 x 32, white on transparent: the app tints them),
app/assets/st_bolt.png, app/assets/st_dl.png and app/assets/st_wifi0-3.png (the status bar's Wi-Fi: dot
and three arcs). Like everything in app/assets, each one can be replaced on the Vita by
ux0:data/VitaHome/ui/<name>.png.
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
APP_ASSETS = ROOT / "app" / "assets"
SS = 4        # supersampling: drawn at 4x, then scaled down (smooth edges)
N = 32        # icon size
LINE = 2.6    # stroke width, in icon pixels
WHITE = (255, 255, 255, 255)
CLEAR = (0, 0, 0, 0)


def icon(draw_fn, size=(N, N)):
    w, h = size
    big = Image.new("RGBA", (w * SS, h * SS), CLEAR)
    draw_fn(ImageDraw.Draw(big), lambda v: v * SS)
    return big.resize((w, h), Image.LANCZOS)


def lw(s):
    return max(1, round(s(LINE)))


def poly(d, s, pts, closed=False):
    pts = [(s(x), s(y)) for x, y in pts]
    if closed:
        pts = pts + [pts[0]]
    d.line(pts, fill=WHITE, width=lw(s), joint="curve")
    for x, y in (pts if not closed else pts[:-1]):   # round the ends and corners
        r = lw(s) / 2
        d.ellipse((x - r, y - r, x + r, y + r), fill=WHITE)


def arc(d, s, cx, cy, r, a0, a1):
    d.arc((s(cx - r), s(cy - r), s(cx + r), s(cy + r)), a0, a1, fill=WHITE, width=lw(s))


def arc_pts(cx, cy, r, a0, a1, n=24):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


def home(d, s):
    poly(d, s, [(5, 15), (16, 5.5), (27, 15)])
    poly(d, s, [(8.5, 13), (8.5, 26.5), (23.5, 26.5), (23.5, 13)])
    poly(d, s, [(13.5, 26.5), (13.5, 19.5), (18.5, 19.5), (18.5, 26.5)])


def recent(d, s):
    # a clock whose rim turns back into an arrow
    pts = arc_pts(16.5, 16.5, 10.5, 200, 520)
    poly(d, s, pts)
    x, y = pts[0]
    poly(d, s, [(x - 0.5, y - 5), (x, y), (x + 4.8, y - 1.2)])
    poly(d, s, [(16.5, 10), (16.5, 16.5), (21, 19.5)])


def battery(d, s):
    d.rounded_rectangle((s(4), s(10), s(25), s(22)), radius=s(2.5), outline=WHITE, width=lw(s))
    d.rectangle((s(25.5), s(13.5), s(28.5), s(18.5)), fill=WHITE)
    d.rectangle((s(7.5), s(13.5), s(18), s(18.5)), fill=WHITE)


def sliders(d, s):
    for y, k in ((9, 20), (16, 11), (23, 17)):
        poly(d, s, [(5, y), (27, y)])
        r = 3.4
        d.ellipse((s(k - r), s(y - r), s(k + r), s(y + r)), fill=WHITE)
        r2 = 1.4
        d.ellipse((s(k - r2), s(y - r2), s(k + r2), s(y + r2)), fill=CLEAR)


def photos(d, s):
    d.rounded_rectangle((s(4.5), s(7), s(27.5), s(25)), radius=s(3), outline=WHITE, width=lw(s))
    poly(d, s, [(7.5, 22.5), (13.5, 15.5), (17.5, 19.5), (20.5, 16.5), (25, 22)])
    r = 2.2
    d.ellipse((s(21 - r), s(11.5 - r), s(21 + r), s(11.5 + r)), fill=WHITE)


def music(d, s):
    poly(d, s, [(12.5, 22.5), (12.5, 7.5), (25, 5), (25, 20)])
    poly(d, s, [(12.5, 11.5), (25, 9)])
    for cx, cy in ((9.5, 23), (22, 20.5)):
        d.ellipse((s(cx - 3.6), s(cy - 2.8), s(cx + 3.6), s(cy + 2.8)), fill=WHITE)


def video(d, s):
    d.rounded_rectangle((s(4), s(7), s(28), s(25)), radius=s(3.5), outline=WHITE, width=lw(s))
    d.polygon([(s(13), s(11.5)), (s(13), s(20.5)), (s(21), s(16))], fill=WHITE)


def trophy(d, s):
    # a cup: a bowl with two handles, a stem and a base
    d.chord((s(8), s(-2), s(24), s(20)), 0, 180, fill=WHITE)
    d.rectangle((s(8), s(5), s(24), s(9)), fill=WHITE)
    arc(d, s, 7.5, 11, 3.6, 90, 270)
    arc(d, s, 24.5, 11, 3.6, 270, 450)
    d.rectangle((s(14.6), s(18), s(17.4), s(23.5)), fill=WHITE)
    d.rounded_rectangle((s(10), s(23.5), s(22), s(27)), radius=s(1.2), fill=WHITE)


def moon(d, s):
    big = (s(5), s(5), s(27), s(27))
    d.ellipse(big, fill=WHITE)
    d.ellipse((s(11), s(1.5), s(31), s(21.5)), fill=CLEAR)


def power(d, s):
    poly(d, s, arc_pts(16, 17, 10, -55, 235))
    poly(d, s, [(16, 4), (16, 15)])


def restart(d, s):
    pts = arc_pts(16, 16.5, 10, -70, 230)
    poly(d, s, pts)
    x, y = pts[0]
    poly(d, s, [(x - 5.2, y - 1.2), (x, y), (x - 1, y + 5.2)])


def leave(d, s):
    # a frame open on the right, an arrow going out of it
    poly(d, s, [(19, 9), (19, 6), (6, 6), (6, 26), (19, 26), (19, 23)])
    poly(d, s, [(12, 16), (27.5, 16)])
    poly(d, s, [(23, 11.5), (27.5, 16), (23, 20.5)])


def wifi(d, s):
    # three arcs fanning up from a dot
    for r in (6.5, 12, 17.5):
        poly(d, s, arc_pts(16, 25.5, r, 228, 312))
    d.ellipse((s(13.6), s(23.1), s(18.4), s(27.9)), fill=WHITE)


def wifi_off(d, s):
    # the same arcs, faint where the slash crosses, and the slash
    wifi(d, s)
    a, b = (6, 6), (26.5, 26.5)
    d.line([(s(a[0] + 1.8), s(a[1] - 1.8)), (s(b[0] + 1.8), s(b[1] - 1.8))], fill=CLEAR, width=round(s(LINE * 1.6)))
    poly(d, s, [a, b])


def download(d, s):
    # an arrow down into an open tray
    poly(d, s, [(16, 4.5), (16, 19)])
    poly(d, s, [(10, 13.5), (16, 19.5), (22, 13.5)])
    poly(d, s, [(5.5, 20), (5.5, 26.5), (26.5, 26.5), (26.5, 20)])


def download_small():
    # the status bar's mark while a download runs: the same arrow and tray, 13 x 13
    w = h = 13

    def draw(d, s):
        k = 1.9
        def line(pts):
            d.line([(s(x), s(y)) for x, y in pts], fill=WHITE, width=round(s(k)), joint="curve")
            for x, y in pts:
                d.ellipse((s(x - k / 2), s(y - k / 2), s(x + k / 2), s(y + k / 2)), fill=WHITE)
        line([(6.5, 1), (6.5, 8)])
        line([(3.5, 5.2), (6.5, 8.2), (9.5, 5.2)])
        line([(1.2, 8.5), (1.2, 11.6), (11.8, 11.6), (11.8, 8.5)])
    return icon(draw, (w, h))


# The status bar's Wi-Fi: a wedge (a 90 degree slice standing on its point) cut into the point and
# three bands, one image each (st_wifi0 the point, 1-3 the bands outwards), all the same 20 x 15 so
# they are drawn at one spot; the app tints each part lit or dim by the signal.
WIFI_W, WIFI_H, WIFI_CX, WIFI_CY = 20, 15, 10, 14.4
WIFI_BANDS = ((0, 3.4), (4.6, 6.8), (8.0, 10.2), (11.4, 13.6))   # inner and outer radius of each part


def wifi_part(i):
    r0, r1 = WIFI_BANDS[i]

    def draw(d, s):
        box = lambda r: (s(WIFI_CX - r), s(WIFI_CY - r), s(WIFI_CX + r), s(WIFI_CY + r))
        d.pieslice(box(r1), 225, 315, fill=WHITE)
        if r0 > 0:
            d.pieslice(box(r0), 220, 320, fill=CLEAR)
    return icon(draw, (WIFI_W, WIFI_H))


def bolt():
    w, h = 9, 13

    def draw(d, s):
        pts = [(5.6, 0.3), (0.6, 7.4), (4.2, 7.4), (3.2, 12.7), (8.4, 5.4), (4.8, 5.4)]
        d.polygon([(s(x), s(y)) for x, y in pts], fill=WHITE)
    return icon(draw, (w, h))


def main():
    APP_ASSETS.mkdir(parents=True, exist_ok=True)
    out = {
        "qm_home.png": icon(home), "qm_recent.png": icon(recent), "qm_battery.png": icon(battery),
        "qm_settings.png": icon(sliders), "qm_photos.png": icon(photos), "qm_music.png": icon(music),
        "qm_video.png": icon(video), "qm_trophies.png": icon(trophy), "qm_standby.png": icon(moon),
        "qm_power.png": icon(power), "qm_restart.png": icon(restart), "qm_exit.png": icon(leave),
        "qm_wifi.png": icon(wifi), "qm_wifi_off.png": icon(wifi_off),
        "qm_downloads.png": icon(download),
        "st_bolt.png": bolt(), "st_dl.png": download_small(),
        "st_wifi0.png": wifi_part(0), "st_wifi1.png": wifi_part(1), "st_wifi2.png": wifi_part(2),
        "st_wifi3.png": wifi_part(3),
    }
    for name, img in out.items():
        img.save(APP_ASSETS / name, optimize=True)
        print("app/assets/" + name, img.size)


if __name__ == "__main__":
    main()
