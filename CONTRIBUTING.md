# Contributing to PVITA

Thanks for wanting to help. Bug reports with a `log.txt` are the most useful thing you can send;
use the issue forms. For code, read on.

## Ground rules

- **No Sony assets.** No logos, fonts, sounds, button art or UI pictures taken from Sony
  systems. PVITA takes ideas and layouts, never files. New art is drawn by a script in `tools/`
  (see `tools/make_*_assets.py`) or made for PVITA.
- **No games, ROMs, BIOS files or links to them**, in code, tests or issues.
- **Code from other projects** only with a licence that allows it, its notice kept, and a line in
  [CREDITS.md](CREDITS.md). Projects PVITA only learned from are credited there too.
- **The Vita is slow.** PVITA runs on LuaJIT's interpreter (no JIT) at 444 MHz. Per frame: no new
  tables or strings in hot loops, no file reads, no image loads outside the async slot. The
  comments at the top of each module say what it costs and why; keep them true.

## Set up

Python 3 with Pillow (`pip install pillow`) for the art scripts. The native parts
(`native/vhwifi`, Return to Launcher) need the [VitaSDK](https://vitasdk.org) in
`toolchain/vitasdk`.

## Try a change

Copy the changed `.lua` files over the ones in `ux0:app/VHOM00001/` (VitaShell's FTP) and start
PVITA again. `ux0:data/VitaHome/log.txt` says how long the start took and lists any slow frame
(`slow pass ... ms`) with what took the time: a change should not add any.

Test on a real Vita before you open a pull request, and say in it what you tried (model and
firmware). Try a large library too if your change touches lists (many games, or a few thousand
ROMs).

## Code style

- Lua 5.1 / LuaJIT, two spaces, `local` everything. Each module is `return function(ctx) ... end`
  and gets what it needs from `ctx`.
- Files are stored with **LF** line endings (`.gitattributes` enforces it). Python on Windows
  writes CRLF by default: open files with `newline=""` or `newline="\n"` in scripts.
- UI text goes in `app/strings.lua`, never in the code.
- Comments say what the code is for and what it costs on the Vita, in plain words.

## Building the VPK

```
python tools/build_vpk.py                        # dist/PVITA_v<version>.vpk
```

It needs `lpp/eboot_unsafe.bin` (Lua Player Plus Vita) and the `sce_sys` art (made by
`python tools/make_assets.py`).

## Commits and pull requests

- One topic per commit, a subject line that says what changed for the user.
- Say in the pull request what you tested, on which Vita (model and firmware).
