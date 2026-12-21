"""Build dist/PVITA_v<version>.vpk from app/, sce_sys/ and the Lua Player Plus eboot.

    python tools/build_vpk.py

Needs lpp/eboot_unsafe.bin (Lua Player Plus Vita, "unsafe" build: the launcher reads
ur0:appmeta, which sandboxed "safe" homebrew cannot).
"""
import re
import struct
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EBOOT = ROOT / "lpp" / "eboot_unsafe.bin"
DIST = ROOT / "dist"

TITLE = "PVITA"
TITLE_ID = "VHOM00001"


def app_version():
    """app/index.lua's VERSION ("X.Y.Z"): the one place the version is set."""
    src = (ROOT / "app" / "index.lua").read_text(encoding="utf-8")
    m = re.search(r'^local VERSION = "(\d+)\.(\d+)\.(\d+)"', src, re.M)
    if not m:
        sys.exit("app/index.lua has no VERSION = \"X.Y.Z\"")
    return tuple(int(x) for x in m.groups())


VER = app_version()
APP_VER = "%02d.%d%d" % VER  # XX.YY for param.sfo; 0.5.0 -> 00.50


def make_sfo(entries):
    """Write a PSF (param.sfo). entries: list of (key, value, max_len); int values are 4-byte ints.

    Entries are written in the order given (vita-mksfoex's order, ATTRIBUTE_MINOR before ATTRIBUTE2).
    """
    key_table = b""
    data_table = b""
    index = b""
    for key, value, max_len in entries:
        key_off = len(key_table)
        key_table += key.encode() + b"\0"
        if isinstance(value, int):
            fmt, raw, max_len = 0x0404, struct.pack("<I", value), 4
        else:
            raw = value.encode("utf-8") + b"\0"
            fmt = 0x0204
            if len(raw) > max_len:
                raise ValueError(f"{key} is longer than {max_len} bytes")
        data_off = len(data_table)
        data_table += raw.ljust(max_len, b"\0")
        index += struct.pack("<HHIII", key_off, fmt, len(raw), max_len, data_off)
    key_table += b"\0" * (-len(key_table) % 4)
    key_start = 20 + len(index)
    data_start = key_start + len(key_table)
    header = struct.pack("<4sIIII", b"\0PSF", 0x0101, key_start, data_start, len(entries))
    return header + index + key_table + data_table


def param_sfo():
    # Same keys and sizes as vita-mksfoex writes (checked against a working homebrew VPK).
    return make_sfo([
        ("APP_VER", APP_VER, 8),
        ("ATTRIBUTE", 0x8000, 4),
        ("ATTRIBUTE_MINOR", 0x10, 4),
        ("ATTRIBUTE2", 0, 4),
        ("BOOT_FILE", "", 32),
        ("CATEGORY", "gd", 4),
        ("CONTENT_ID", "", 48),
        ("EBOOT_APP_MEMSIZE", 0, 4),
        ("EBOOT_ATTRIBUTE", 0, 4),
        ("EBOOT_PHY_MEMSIZE", 0, 4),
        ("LAREA_TYPE", 0, 4),
        ("NP_COMMUNICATION_ID", "", 16),
        ("PARENTAL_LEVEL", 1, 4),
        ("PSP2_DISP_VER", "00.000", 8),
        ("PSP2_SYSTEM_VER", 0, 4),
        ("STITLE", TITLE, 52),
        ("TITLE", TITLE, 128),
        ("TITLE_ID", TITLE_ID, 12),
        ("VERSION", "00.00", 8),
    ])


TEMPLATE_XML = """<?xml version="1.0" encoding="utf-8"?>
<livearea style="a1" format-ver="01.00" content-rev="1">
\t<livearea-background>
\t\t<image>bg.png</image>
\t</livearea-background>
\t<gate>
\t\t<startup-image>startup.png</startup-image>
\t</gate>
</livearea>
"""


def lua_modules():
    """app/*.lua files index.lua loads with dofile (its MODULES list, plus store.lua)."""
    src = (ROOT / "app" / "index.lua").read_text(encoding="utf-8")
    m = re.search(r"local MODULES = \{(.*?)\}", src, re.S)
    names = re.findall(r'"(\w+)"', m.group(1)) if m else []
    return [f"{n}.lua" for n in names] + ["store.lua"]


def main():
    missing = [n for n in lua_modules() if not (ROOT / "app" / n).exists()]
    if missing:
        sys.exit(f"index.lua loads {', '.join(missing)}, not in app/.")
    if not EBOOT.exists():
        sys.exit(f"Missing {EBOOT.relative_to(ROOT)}: download Lua Player Plus Vita's eboot_unsafe.bin first.")
    for p in ("sce_sys/icon0.png", "sce_sys/livearea/contents/bg.png", "sce_sys/livearea/contents/startup.png"):
        if not (ROOT / p).exists():
            sys.exit(f"Missing {p}: run tools/make_assets.py first.")

    DIST.mkdir(exist_ok=True)
    out = DIST / ("PVITA_v%d.%d.%d.vpk" % VER)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.write(EBOOT, "eboot.bin")
        z.writestr("sce_sys/param.sfo", param_sfo())
        z.writestr("sce_sys/livearea/contents/template.xml", TEMPLATE_XML)
        for f in sorted((ROOT / "sce_sys").rglob("*.png")):
            z.write(f, f.relative_to(ROOT).as_posix())
        for f in sorted((ROOT / "app").rglob("*")):
            if f.is_file():
                z.write(f, f.relative_to(ROOT / "app").as_posix())
    print(f"{out.relative_to(ROOT)}  {out.stat().st_size / 1024:.0f} KB")
    with zipfile.ZipFile(out) as z:
        for i in z.infolist():
            print(f"  {i.file_size:>9}  {i.filename}")


if __name__ == "__main__":
    main()
