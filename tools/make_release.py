"""Pack the release files in dist/: the VPK (tools/build_vpk.py) and PVITA's Return to Launcher
build as a zip with its MIT licence, what was changed, a config.txt for PVITA and how to install.

    python tools/build_rtl.py      # dist/return-to-launcher/*.suprx, *.skprx (needs the VitaSDK)
    python tools/build_vpk.py      # dist/PVITA_v<version>.vpk
    python tools/make_release.py   # dist/PVITA-ReturnToLauncher_v<version>.zip
"""
import importlib.util
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"
RTL_BIN = DIST / "return-to-launcher"
RTL_SRC = ROOT / "third_party" / "Vita-Return-to-Launcher"
PLUGINS = ["return-to-launcher.suprx", "return-to-launcher-hide-livearea.skprx"]


def version():
    spec = importlib.util.spec_from_file_location("build_vpk", Path(__file__).with_name("build_vpk.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return "%d.%d.%d" % mod.VER


def default_config():
    """Upstream's default config.txt (plugin/default_config.h) with PVITA as the launcher."""
    src = (RTL_SRC / "plugin" / "default_config.h").read_text(encoding="utf-8")
    body = src.split("DEFAULT_CONFIG[] =", 1)[1].split("\";", 1)[0] + "\""
    text = "".join(s.encode("utf-8").decode("unicode_escape") for s in re.findall(r'"((?:[^"\\]|\\.)*)"', body))
    if "\nlaunchers=\n" not in text:
        sys.exit("default_config.h has no empty launchers= line")
    return text.replace("\nlaunchers=\n", "\nlaunchers=VHOM00001\n")


def changes():
    """The build's changes, as tools/build_rtl.py describes them."""
    doc = (ROOT / "tools" / "build_rtl.py").read_text(encoding="utf-8").split('"""')[1]
    return ("Return to Launcher " + (RTL_SRC / "VERSION").read_text(encoding="utf-8").strip()
            + " by jimbob4000 (MIT), built for PVITA (Vita Home, VHOM00001).\n"
            + "Source: https://github.com/jimbob4000/Vita-Return-to-Launcher\n"
            + "PVITA's changes are made by tools/build_rtl.py in the PVITA repository:\n\n" + doc.strip() + "\n")


INSTALL = """PVITA's build of Return to Launcher
===================================

It reopens PVITA when a game closes. It is Return to Launcher {rtl} with the changes in
CHANGES.txt, and it reads the same settings file as the original, so other launchers you set up
there keep working.

1. Copy both plugins to ur0:tai/ (VitaShell):
     return-to-launcher.suprx
     return-to-launcher-hide-livearea.skprx
2. Keep a copy of ur0:tai/config.txt, then add the two lines to it (if they are there already,
   from the original Return to Launcher, leave them as they are):
     *KERNEL
     ur0:tai/return-to-launcher-hide-livearea.skprx
     *main
     ur0:tai/return-to-launcher.suprx
3. Copy config.txt from this zip to ux0:data/ReturnToLauncher/config.txt.
   It has launchers=VHOM00001 (PVITA). Other launchers go on the same line, comma separated.
4. Restart the Vita.

To go back to the original: install the Return to Launcher app from its own page and install the
plugin from it again; it replaces these files.
"""


def main():
    ver = version()
    missing = [p for p in PLUGINS if not (RTL_BIN / p).exists()]
    if missing:
        sys.exit("Missing %s in dist/return-to-launcher: run tools/build_rtl.py first." % ", ".join(missing))
    vpk = DIST / ("PVITA_v%s.vpk" % ver)
    if not vpk.exists():
        print("note: %s is not built yet (tools/build_vpk.py)" % vpk.relative_to(ROOT))
    out = DIST / ("PVITA-ReturnToLauncher_v%s.zip" % ver)
    rtl = (RTL_SRC / "VERSION").read_text(encoding="utf-8").strip()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for p in PLUGINS:
            z.write(RTL_BIN / p, p)
        z.writestr("config.txt", default_config())
        z.writestr("INSTALL.txt", INSTALL.format(rtl=rtl))
        z.writestr("CHANGES.txt", changes())
        z.write(RTL_SRC / "LICENSE", "LICENSE.txt")
        z.write(RTL_SRC / "THIRD_PARTY_NOTICES.md", "THIRD_PARTY_NOTICES.md")
    print(out.relative_to(ROOT))
    with zipfile.ZipFile(out) as z:
        for i in z.infolist():
            print("  %9d  %s" % (i.file_size, i.filename))


if __name__ == "__main__":
    main()
