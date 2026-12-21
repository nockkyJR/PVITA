# Credits

PVITA is a fan-made home launcher for jailbroken PS Vita consoles. It is inspired by the PS5 home screen layout.
It is **not affiliated with, endorsed by or sponsored by Sony Interactive Entertainment**. "PlayStation", "PS5"
and "PS Vita" are trademarks of their owners. PVITA ships no Sony logos, fonts, sounds or artwork. Text uses the
fonts already on the Vita.

## Built on

- **[Lua Player Plus Vita](https://github.com/Rinnegatamante/lpp-vita)** by Rinnegatamante (GPL-3.0).
  This is the engine that runs PVITA: its `eboot.bin` is Lua Player Plus. The source code is available from the
  link above.
- **[Return to Launcher](https://github.com/jimbob4000/Vita-Return-to-Launcher)** by jimbob4000 (MIT).
  It reopens PVITA when a game closes. PVITA uses a modified build: it waits longer for the launcher to close,
  and it hides LiveArea when a game is closed from Adrenaline's menu. The original MIT licence and copyright
  notice come with it.

## Homebrew catalogue

- **[PS Vita Alive Store (PSVitaAlive)](https://github.com/VegettoSan/PSVitaAlive)** and contributors.
  Homebrew catalog curation and original metadata, used under **CC BY 4.0**. PVITA uses only the
  "Download / VPK" links.
- Every homebrew in the store belongs to its own developers. Their names are shown on each app's page.

## PSP games

- **[Adrenaline](https://github.com/TheOfficialFloW/Adrenaline)** by TheFloW. All PSP and PS1 games run through
  Adrenaline.
- **Adrenaline Bubble Manager**: PVITA reads the bubble `boot.bin` format it defines.
- **[RetroFlow](https://github.com/jimbob4000/RetroFlow-Launcher)** by jimbob4000 (MIT): PVITA starts PSP games
  directly through RetroFlow's Adrenaline Launcher (RETROLNCR), using the same protocol.

## Ideas and know-how

None of these projects' code, art or sounds is included in PVITA. Credit goes to them for the ideas and
public facts PVITA learned from:

- **[PS5ita](https://github.com/Fanatiikon/PS5ita)** by Fanatiikon: feature ideas, Vita system app URIs, and
  how PSP bubbles work.
- **[VitaOrbis / MyShell-PS4theme](https://github.com/joaopedr00000/MyShell-PS4theme)** by joaopedr00000:
  ideas for the boot flow and the Game Library.
- **MyShell** by ALVA-Store: ideas for PSP game handling.
- **HexFlow / RetroFlow** by jimbob4000: how a Lua Player Plus launcher starts apps.
- **DolceWiFi**: public facts on switching Wi-Fi on and off. PVITA's own `vhwifi` module uses them.

## Recommended alongside PVITA

- **[Wi-Fi Turbo](https://github.com/juanjsebgarcia/vita-turbo-wifi)** by Juan Garcia Alvite (MIT): it makes the Vita reconnect to Wi-Fi by itself.

## The Vita homebrew scene

- **HENkaku / [taiHEN](https://github.com/yifanlu/taiHEN)** by Team molecule (Yifan Lu, Davee, Proxima, xyz)
- **[VitaSDK](https://vitasdk.org)** and its contributors
- **VitaShell** by TheFloW

## Development tools

These were used while building and testing PVITA. They are not included in it.

- **[vitacompanion](https://github.com/devnoname120/vitacompanion)** by devnoname120 (MIT)
- **[vita-agent-bridge](https://www.mitchellv.me/work/vita-agent-bridge)** by Mitchell Vizensky (MIT)

## Artwork

- The PVITA wallpaper was **AI-generated** (Codex image generation). The wordmark, icon and LiveArea art are
  drawn on top of it by `tools/pvita_art.py`.
- All other icons and UI art were drawn for PVITA by the scripts in `tools/`.
