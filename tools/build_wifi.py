"""Build app/plugins/vhwifi.suprx (Vita Home's Wi-Fi switch and reconnect, native/vhwifi) with the VitaSDK in
toolchain/vitasdk. Vita Home loads it with System.loadUserPlugin (see app/wifi.lua).

    python -I tools/build_wifi.py
"""
import hashlib
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "native" / "vhwifi"
SDK = ROOT / "toolchain" / "vitasdk"
BIN = SDK / "bin"
OUT = ROOT / "build" / "vhwifi"
DEST = ROOT / "app" / "plugins" / "vhwifi.suprx"

CFLAGS = ["-std=gnu17", "-Wl,-q", "-Wall", "-Wextra", "-O2", "-nostartfiles", "-nostdlib"]
# taihen_stub: taiGetModuleExportFunc (taiHEN is always there on HENkaku); SceNet and SceNetCtl
# are resolved through it at run time, and Wi-Fi Turbo's mailbox is a weak import
# (wifiturbo_stub.S), so the module loads with or without them.
LIBS = ["SceWlanBt_stub", "SceRegistryMgr_stub", "SceLibKernel_stub", "SceIofilemgr_stub", "taihen_stub", "gcc"]


def run(args):
    env = dict(os.environ)
    env["VITASDK"] = str(SDK)
    env["PATH"] = str(BIN) + os.pathsep + env.get("PATH", "")
    exe = BIN / (args[0] + ".exe")
    r = subprocess.run([str(exe if exe.exists() else args[0])] + [str(a) for a in args[1:]], cwd=SRC, env=env,
                       capture_output=True, text=True)
    out = (r.stdout + r.stderr).strip()
    if r.returncode != 0:
        sys.exit(f"{args[0]} failed ({r.returncode}):\n{out}")
    if out:
        print(out)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    elf, velf = OUT / "vhwifi.elf", OUT / "vhwifi.velf"
    run(["arm-vita-eabi-gcc", *CFLAGS, "main.c", "wifiturbo_stub.S", *("-l" + l for l in LIBS), "-o", elf])
    run(["vita-elf-create", "-e", "exports.yml", elf, velf])
    DEST.parent.mkdir(parents=True, exist_ok=True)
    run(["vita-make-fself", "-c", velf, DEST])
    b = DEST.read_bytes()
    print(f"{DEST.relative_to(ROOT).as_posix()}  {len(b)} bytes  sha256 {hashlib.sha256(b).hexdigest()[:16]}")


if __name__ == "__main__":
    main()
