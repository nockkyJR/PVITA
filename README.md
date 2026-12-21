<p align="center">
  <img src="docs/images/banner.png" alt="PVITA" width="100%">
</p>

<h3 align="center">A console-style home screen for the PS Vita</h3>

<p align="center">
  Your Vita games, PSP and PS1 games, retro ROMs, apps and a homebrew store,<br>
  in one big-art home screen that you can make your own.
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> ·
  <a href="#requirements"><b>What you need</b></a> ·
  <a href="#controls"><b>Controls</b></a> ·
  <a href="#customise"><b>Customise</b></a> ·
  <a href="#faq"><b>Troubleshooting</b></a>
</p>

<!-- VIDEO: put the YouTube link here when the video is up, e.g.
<p align="center"><a href="https://youtu.be/XXXXXXXXXXX"><b>▶ Watch the walkthrough on YouTube</b></a></p>
-->

<!-- RELEASE: when the first release is out, a download link here, e.g.
<p align="center"><a href="../../releases/latest"><b>⬇ Download the latest PVITA_vX.Y.Z.vpk</b></a></p>
-->

---

## Contents

1. [What is PVITA?](#what-is-pvita)
2. [What you need](#requirements)
3. [Install PVITA](#install)
4. [Return to Launcher (come back to PVITA after a game)](#return-to-launcher)
5. [Buttons and navigation](#controls)
6. [Using PVITA](#using)
   - [Options on a game: favourites, hide, move, uninstall](#options)
   - [PSP and PS1 games](#psp)
   - [Retro games (ROMs)](#retro)
   - [Your own categories](#categories)
   - [Make it yours: names, icons, backgrounds, wallpaper](#customise)
   - [The Homebrew store](#homebrew)
   - [Quick menu, Wi-Fi and downloads](#quick-menu)
   - [Settings](#settings)
7. [Troubleshooting](#faq)
8. [Update or remove PVITA](#update)
9. [For developers](#developers)
10. [Credits](#credits)
11. [Legal and licence](#legal)

---

<a id="what-is-pvita"></a>

## 👀 What is PVITA?

PVITA is a home screen app for a jailbroken PS Vita. You open it instead of LiveArea, and it
shows all your games and apps in one row of big tiles, with the selected game's art filling the
screen.

<p align="center"><img src="docs/images/home.jpg" alt="PVITA home screen" width="80%"></p>

| | |
|---|---|
| **What it is** | A launcher app (a VPK) you open from LiveArea, or come back to after every game |
| **Runs on** | A jailbroken PS Vita / PS TV with HENkaku-family homebrew |
| **Plays** | Vita games and apps, PSP and PS1 games (Adrenaline), 42 retro systems (through emulators you install) |
| **Made with** | Lua on [Lua Player Plus Vita](https://github.com/Rinnegatamante/lpp-vita) |
| **Title ID** | `VHOM00001` (its data is in `ux0:data/VitaHome`) |
| **Language** | English |
| **Status** | Beta: tested on firmware 3.60 so far |

PVITA takes its *layout* idea from today's console home screens: one row of tiles, the selected
game's art filling the screen, big Play and Options buttons. It uses **no Sony logos, fonts,
sounds or artwork**: text is drawn with the fonts already on your Vita and every icon was drawn
for PVITA. See [Legal](#legal).

### ✨ Main features

**🏠 Home**
- One row of tiles per tab: **Recent**, **Favourites**, **Vita Games** and **Apps**. Press R past
  Apps for **Custom**, **Ports**, **PSP**, **PS1** and **Retro**. A faint **>** means there are
  more tabs. A tab only shows when it has something in it.
- The selected game's art fills the screen and fades as you move.
- Last played and play time under the title.
- Swipe the row with a finger, or use the D-pad or left stick.
- PVITA comes back to the game you played last.

**📚 Game Library**
- Every game and app in a grid, with filter tabs: All, Vita Games, Apps, Favourites, Custom,
  Ports, PSP, PS1, Retro and Hidden.
- Search with the on-screen keyboard.
- Sort by recently played, A-Z, most played or play time.

**🕹️ PSP and PS1**
- ISO, CSO and EBOOT games and Adrenaline bubbles, with their own icons and art.
- Started straight into the game: you do not need a bubble for each one.

**👾 Retro**
- 42 systems, from Game Boy to Dreamcast, arcade, DOS, PICO-8 and ScummVM.
- Each game starts in Emu4Vita++, RetroArch or a standalone emulator, chosen per system or per
  game.
- A list view per system, with sort, region filter, "played only", and grid or list view.
- Box art from libretro-thumbnails, fetched while you are idle (you can turn this off).
- A controls guide for RetroArch and Emu4Vita++ games.

**🛍️ Homebrew**
- Browse and install homebrew from the PS Vita Alive catalogue, inside PVITA.
- Categories, search, screenshots and updates.

**⚡ Quick menu (START)**
- Recently played, battery and storage, **Wi-Fi on/off**, the Vita's download queue (what PKGj
  is downloading), Settings, Photos, Music, Video, Trophies, Standby, Power off, Restart.

**🎨 Yours to change**
- Your own categories (Shooter, Sports, Co-op...) as folders in a **Custom** tab.
- Rename any title, or give it another icon or background.
- Your own wallpaper, and your own art for PVITA's buttons and icons.

<p align="center">
  <img src="docs/images/library.jpg" alt="Game Library" width="49%">
  <img src="docs/images/homebrew.jpg" alt="Homebrew store" width="49%">
  <img src="docs/images/retro-list.jpg" alt="Retro list for one system" width="49%">
  <img src="docs/images/quick-menu.jpg" alt="Quick menu" width="49%">
</p>

---

<a id="requirements"></a>

## ✅ What you need

### Needed

- [ ] A PS Vita or PS TV that is jailbroken with **HENkaku-family homebrew**: HENkaku / Ensō,
      h-encore², or HENlo. PVITA is tested on firmware 3.60.
- [ ] **VitaShell**, to copy and install the VPK.
- [ ] **Unsafe Homebrew turned on** in the Vita's HENkaku settings. You turn it on in
      [step 1 of the install](#install).

> **Warning**
> Without Unsafe Homebrew, PVITA still starts, but HENkaku runs it in a sandbox: it cannot read
> the game icons and art in `ur0:appmeta`, so every Vita game shows a blank icon.

### Strongly recommended

- [ ] **Return to Launcher**, with PVITA (`VHOM00001`) set as your launcher. Without it, closing a
      game leaves you on LiveArea instead of back in PVITA.
      [How to set it up](#return-to-launcher).

### Only for the features you use

| For | Install |
|---|---|
| PSP and PS1 games | **Adrenaline**. To start a game straight from PVITA, also install **RetroFlow Adrenaline Launcher** (`RETROLNCR`), or have at least one Adrenaline bubble made with Adrenaline Bubble Manager that has a `boot.bin` file (in `ux0:app/<bubble ID>/data/`). Without either, PVITA offers to open Adrenaline so you can pick the game there. |
| Retro games | **Emu4Vita++** and/or **RetroArch**, or the standalone emulator for that system (DaedalusX64, Flycast, DSVita, NooDS, Azahar, FAKE-08, ScummVM, EasyRPG Player). PVITA tells you which one is missing, and can open it in Homebrew. |
| Exact play time | **[BetterTrackPlug](https://github.com/FMudanyali/BetterTrackPlug)**. Without it, PVITA estimates play time from its own launches. |
| Wi-Fi that reconnects after you switch it on | **[Wi-Fi Turbo](https://github.com/juanjsebgarcia/vita-turbo-wifi)** with Auto-reconnect on. The Vita does not rejoin your network by itself. |
| The Homebrew store, box art | An internet connection |

> **Note**
> PVITA does **not** come with games, ROMs, BIOS files or links to them. Use your own legal dumps.

---

<a id="install"></a>

## 📥 Install PVITA

You need a PC and your Vita on the same Wi-Fi network (or a USB cable).

**Step 1: Turn on Unsafe Homebrew**

1. On the Vita, open the **Settings** app.
2. Open **HENkaku Settings**.
3. Turn on **Enable Unsafe Homebrew**.

**Step 2: Download PVITA**

1. On your PC, open the [Releases](../../releases) page.
2. Download `PVITA_v0.5.0.vpk` (the number may be higher in newer releases).
3. If you will set up Return to Launcher the recommended way, also download
   `PVITA-ReturnToLauncher_v0.5.0.zip` from the same page.

**Step 3: Copy the VPK to the Vita**

1. On the Vita, open **VitaShell**.
2. Press **SELECT** to start VitaShell's FTP server (or its USB connection, depending on
   VitaShell's settings). VitaShell shows the address to connect to.
3. On your PC, connect with an FTP program (or open the USB drive).
4. Copy `PVITA_v0.5.0.vpk` to a folder on `ux0:`, for example `ux0:VPK/`. Create the folder if
   it is not there.
5. In VitaShell, close the connection.

**Step 4: Install the VPK**

1. In VitaShell, go to the folder where you copied the VPK (for example `ux0:VPK/`).
2. Select `PVITA_v0.5.0.vpk` and press **Confirm** (✕ or ◯, see the note below).
3. When VitaShell asks if you want to install the package, choose **Yes**.
4. VitaShell then says the package requests extended permissions. Choose **Yes**. This is the
   "unsafe" access from step 1: PVITA needs it to read your game art.
5. Wait for the progress bar to fill. When the install window closes by itself, PVITA is installed.

> **Note**
> **Confirm** is ✕ on most Vitas. On Japanese and some other Asian Vitas, it is ◯. PVITA and
> VitaShell use the same button as your Vita's own menus. In this guide, **Confirm** and **Back**
> always mean those two buttons.

**Step 5: First launch**

1. Go back to LiveArea and open the new **PVITA** bubble.
2. Wait for the intro. The first start scans all your games, so it can take a little longer.
3. You are on Home. See [Buttons and navigation](#controls) to find your way around.

**Step 6: Set up Return to Launcher**

So that closing a game brings you back to PVITA, follow
[Return to Launcher](#return-to-launcher) below.

---

<a id="return-to-launcher"></a>

## ↩️ Return to Launcher

[Return to Launcher](https://github.com/jimbob4000/Vita-Return-to-Launcher) by jimbob4000 (MIT)
opens PVITA again when a game closes. There are two ways to set it up. Pick **one**.

### Way A: PVITA's build (recommended)

The release has `PVITA-ReturnToLauncher_v0.5.0.zip`: Return to Launcher 1.2.0 with a few changes
made for PVITA. It uses the same settings file as the original, so other launchers you set up in
it keep working. What it adds:

- No LiveArea flash when you quit a PSP or PS1 game from Adrenaline's own menu.
- If a game fails to start, PVITA opens again instead of leaving you on LiveArea.
- **Quit** in the PS menu lets RetroArch save its state before it closes.
- In PVITA, one PS press does nothing; press PS **twice quickly** to go to LiveArea.

> **Warning**
> Steps 4 to 8 below edit your tai config file, the file that loads all your plugins. Step 4
> keeps a backup copy of it. Type the lines exactly as shown. If something goes wrong, put your
> backup back.

> **Note**
> Use VitaShell's **FTP** for these steps. VitaShell's USB mode shows only the memory card
> (`ux0:`), not `ur0:`. Without FTP, copy the files to `ux0:` first, then move them to `ur0:tai/`
> with VitaShell's own copy and paste on the Vita.

1. On your PC, unzip `PVITA-ReturnToLauncher_v0.5.0.zip`.
2. Connect to the Vita with VitaShell's FTP, as in [step 3](#install).
3. Copy these two files from the zip to `ur0:tai/`:
   - `return-to-launcher.suprx`
   - `return-to-launcher-hide-livearea.skprx`
4. Find your tai config file: it is `ux0:tai/config.txt` if that file exists, otherwise
   `ur0:tai/config.txt`. Copy it to your PC, and keep one copy unchanged as a backup.
5. Open the other copy in a text editor (for example Notepad).
6. Find the line `*KERNEL`. Add this line directly under it:
   ```text
   ur0:tai/return-to-launcher-hide-livearea.skprx
   ```
7. Find the line `*main`. Add this line directly under it:
   ```text
   ur0:tai/return-to-launcher.suprx
   ```
   If either line is already there (from the original Return to Launcher), leave it as it is and
   do not add it twice.
8. Save the file and copy it back to the same place on the Vita (`ux0:tai/config.txt` or
   `ur0:tai/config.txt`, where you found it).
9. Copy the zip's `config.txt` to `ux0:data/ReturnToLauncher/config.txt`. Create the
   `ReturnToLauncher` folder if it is not there. This file has `launchers=VHOM00001` (PVITA).
   - If that file is already there (you used Return to Launcher before), it would be replaced
     and your old settings lost. Copy the old one to your PC first. Or keep the old file and only
     add `VHOM00001` to its `launchers=` line.
   - If you use other launchers too, add their title IDs to the `launchers=` line, separated by
     commas.
10. Restart the Vita.

**How it works afterwards**

- Close a game the normal way: PVITA opens again.
- In a game started from PVITA, press PS for Return to Launcher's menu: **Resume**, **Quit** or
  **LiveArea**.
- To stay on LiveArea for once, hold **Up** while you close the game.
- `ux0:data/ReturnToLauncher/config.txt` explains its other options at the top of the file (for
  example `autoboot`, a title to open when the Vita starts).

### Way B: the original Return to Launcher

1. Install the Return to Launcher app from
   [its page](https://github.com/jimbob4000/Vita-Return-to-Launcher), or from PVITA's
   [Homebrew store](#homebrew).
2. Open the Return to Launcher app.
3. Choose **Install plugin** and confirm.
4. Restart the Vita.
5. Open the Return to Launcher app again and choose **Launchers**.
6. Select PVITA with ✕, then press ◯ (**Save and close**). This app uses ✕ and ◯ this way
   whatever your Vita's Confirm button is.

Everything in PVITA works this way; you only miss the changes listed under Way A. If you open the
original app and install its plugin again later, it replaces PVITA's build with the original.

---

<a id="controls"></a>

## 🎮 Buttons and navigation

**Confirm** and **Back** are ✕ and ◯ (or ◯ and ✕), the same as in your Vita's own menus. See
[the note in the install](#install).

### On Home

| Button | What it does |
|---|---|
| D-pad / left stick Left, Right | Move along the row of tiles |
| Down | Go to the **Play** and **Options** buttons (Left/Right between them, Up goes back to the row) |
| Confirm | Play / Open the selected tile |
| △ | Options for this title (see [Options on a game](#options)) |
| □ | Information: title ID and version (for a retro game: file, region and size), type, times played, last played, play time |
| L / R | Previous / next tab |
| START | Quick menu |
| Touch | Swipe the row, tap a tile, tap any button hint at the bottom of the screen, tap the gear for Settings |

<!-- GIF: home-swipe.gif (swiping the Home row, art changing behind it; 5-8 s, from the real Vita) -->

**Special tiles on Home**

- **Game Library**: the last tile of the Vita Games row (also at the end of the Favourites, PSP
  and PS1 rows). You can also press △ on any title and choose **Game Library**.
- **Homebrew**: the last tile of the Apps row. It opens the [Homebrew store](#homebrew).
- **Retro tab**: your last played retro games, then one tile per system. A system tile opens the
  Game Library at that system.
- **Custom tab**: one folder per [category](#categories).

### In the Game Library

| Button | What it does |
|---|---|
| D-pad / left stick | Move around the grid |
| Up from the top row | The toolbar: **Search** and **Sort and filter** (not in Retro: use △ there) |
| SELECT | Search |
| Confirm | Play / Open |
| △ | Options for this title |
| □ | Information |
| L / R | Filter tabs. In Retro and Custom, L/R go through the systems or categories first. |
| Back | Clear the search, or close the Game Library |

**In a Retro system's list**

| Button | What it does |
|---|---|
| Up / Down | Move through the list |
| Left / Right | Jump to the previous / next first letter (sorted by name), or a page up / down (other sorts) |
| △ | Menu: favourite, controls, search, sort, regions, played only, list or grid, system, options for this game |

### In Homebrew

| Button | What it does |
|---|---|
| L / R | Category |
| △ | Search |
| □ | Sort |
| Confirm | Details, then Install |
| Back | Back / leave Homebrew |
| START | Settings |

### The PS button

- With [PVITA's Return to Launcher build](#return-to-launcher), one PS press in PVITA does
  nothing. Press PS **twice quickly** to go to LiveArea.
- Without it, a short PS press goes to LiveArea, as usual.
- Holding PS opens the system's own quick menu in both cases.
- To close PVITA: press START, then choose **Exit to LiveArea**.

---

<a id="using"></a>

## 🧭 Using PVITA

<a id="options"></a>

### Options on a game: favourites, hide, move, uninstall

Press △ on any title (on Home or in the Game Library) to open its **Options**. What you see
depends on the title.

> **Note**
> In the Game Library's **Retro** tab, △ opens the **Menu** instead. Choose
> **Options for this game** at the bottom of it to get the Options below (Emulator, Get covers,
> Categories, Customise and the rest). On Home's Retro tab, △ opens Options directly.

| Option | What it does |
|---|---|
| **Play** / **Open** | Starts it |
| **Add to Favourites** / **Remove from Favourites** | Adds it to the Favourites tab, or takes it out |
| **Information** | Title ID and version (for a retro game: file, region and size), type, times played, last played, play time |
| **Game Library** | Opens the Game Library (on Home only) |
| **Move to Games** / **Move to Apps** | Puts a game that is listed as an app on the Vita Games row, or the other way round |
| **Hide** / **Unhide** | Takes it off Home and the Game Library. Hidden titles are in the Game Library's **Hidden** tab: press △ there and choose **Unhide** to bring one back. |
| **Uninstall** | Deletes the app from the Vita (Vita games and apps in `ux0:app` only) |
| **Customise** | Rename it, or change its icon or background. See [Make it yours](#customise). |
| **Categories** | Put it in your own categories. See [Your own categories](#categories). |
| **Emulator**, **Controls**, **Get covers** | Retro games only. See [Retro games](#retro). |
| **Settings** | Opens [Settings](#settings) |

> **Warning**
> **Uninstall** removes the app the same way as deleting it from LiveArea. Its files in
> `ux0:data` are kept, but PVITA forgets its play stats. Back up its save data first if you want
> to keep it.

To show fewer titles on Home: hide them, or change *Settings → Games on Home* (10, 15, 20 or All).

<a id="psp"></a>

### 🕹️ PSP and PS1 games

PSP and PS1 games run in Adrenaline, so install Adrenaline first.

1. Put your games where Adrenaline finds them, on `ux0:pspemu`, `uma0:pspemu` or `imc0:pspemu`:
   - ISO and CSO files in the `ISO` folder (for example `ux0:pspemu/ISO/`). One subfolder inside
     `ISO` also works, except `ISO/VIDEO`, which PVITA skips.
   - EBOOT games (PSP and PS1) in `PSP/GAME/<folder>/EBOOT.PBP` (for example
     `ux0:pspemu/PSP/GAME/<folder>/EBOOT.PBP`).
   - Adrenaline bubbles (made with Adrenaline Bubble Manager) are found by themselves.
2. In PVITA, open [Settings](#settings) and set **PSP games** to **On**. It is off by default.
3. Your games appear in the **PSP** and **PS1** tabs on Home and in the Game Library.
4. Select a game and press Confirm.

How the game starts:

- With **RetroFlow Adrenaline Launcher** (`RETROLNCR`) installed, PVITA starts the game through it.
- Without it, PVITA borrows one of your Adrenaline bubbles that has a `boot.bin` file to start
  the game. The bubble is put back as it was the next time PVITA starts. A bubble's own game
  always starts through that bubble.
- With neither, PVITA offers to open Adrenaline, and you pick the game in Adrenaline's menu.

> **Note**
> A `.cso` file is compressed: it shows with its file name and no icon or background.

<a id="retro"></a>

### 👾 Retro games (ROMs)

PVITA does not emulate anything itself. It starts each retro game in an emulator you install.

**Set it up**

1. Install the emulator for your system: **Emu4Vita++** and/or **RetroArch** for most systems,
   or the standalone one (see the table below).
2. Copy your ROMs to one of these places:
   - `ux0:roms/<folder>`, using the folder name from the table below. For example, Game Boy
     Advance games go in `ux0:roms/gba`.
   - Or RetroFlow's ROM folders, if you already use RetroFlow (`ux0:data/RetroFlow/ROMS/...`, or
     the folders set in its `rom_directories.lua`).
3. Put the game files directly in that folder. For disc-based systems (PS1, Dreamcast, Mega-CD,
   PC Engine CD, TurboGrafx-CD) and PICO-8, one subfolder per game also works.
4. Start PVITA again. Your games are in the **Retro** tab on Home and in the Game Library.

> **Note**
> Retro **PS1** here means PS1 games emulated by Emu4Vita++ or RetroArch. PS1 games that run in
> Adrenaline are in the separate **PS1** tab (see [PSP and PS1 games](#psp)).

<details>
<summary><b>All 42 systems and their folders</b></summary>

Folders under `ux0:roms/`. Systems without an emulator named here use Emu4Vita++ and/or
RetroArch.

| System | Folder | Emulator |
|---|---|---|
| Game Boy Advance | `gba` | |
| Game Boy Color | `gbc` | |
| Game Boy | `gb` | |
| Nintendo Entertainment System | `nes` | |
| Super Nintendo | `snes` | |
| Nintendo 64 | `n64` | DaedalusX64 |
| Nintendo DS | `nds` (or `ux0:data/dsvita`) | DSVita or NooDS |
| Nintendo 3DS | `3ds` (or `ux0:data/azahar/roms`) | Azahar |
| Mega Drive / Genesis | `md` | |
| Master System | `sms` | |
| Game Gear | `gg` | |
| 32X | `32x` | |
| Mega-CD / Sega CD | `segacd` | |
| Dreamcast | `dc` | Flycast |
| PlayStation (emulated) | `ps1` | |
| PC Engine | `pce` | |
| PC Engine CD | `pcecd` | |
| TurboGrafx-16 | `tg16` | |
| TurboGrafx-CD | `tgcd` | |
| Neo Geo Pocket Color | `ngpc` | |
| WonderSwan | `ws` | |
| WonderSwan Color | `wsc` | |
| Atari Lynx | `lynx` | |
| Atari 2600 | `a2600` | |
| Atari 5200 | `a5200` | |
| Atari 7800 | `a7800` | |
| Atari ST | `atarist` | |
| ColecoVision | `coleco` | |
| Vectrex | `vectrex` | |
| MSX | `msx` | |
| MSX2 | `msx2` | |
| ZX Spectrum | `zx` | |
| Commodore 64 | `c64` | |
| Amiga | `amiga` | |
| DOS | `dos` | |
| Arcade (FB Alpha 2012) | `fba` | |
| Arcade (MAME 2003-Plus) | `mame2003` | |
| Arcade (MAME 2000) | `mame2000` | |
| Neo Geo | `neogeo` | |
| PICO-8 | `pico8` | FAKE-08 |
| ScummVM | games you added in ScummVM itself | ScummVM |
| RPG Maker (EasyRPG) | `easyrpg` (game folders, `.zip` or `.easyrpg` files) | EasyRPG Player |

</details>

**Play**

1. On Home, go to the **Retro** tab (press R past Apps).
2. Select a game you played before, or a system tile to see all its games in the Game Library.
3. Press Confirm to start the game. When you close the emulator, Return to Launcher brings you
   back to PVITA.

If a game will not start, PVITA shows a message that says why. See
[Troubleshooting](#faq).

**Choose the emulator**

- For one system: *Settings → Retro emulators*, select the system, then choose an emulator and
  core. **Auto** lets PVITA pick.
- For one game: open the game's Options (△; in the Game Library's Retro tab, △ → **Options
  for this game**) and select the **Emulator: ...** row.

**See the controls**

Press △ on a retro game and choose **Controls** (in the Game Library's Retro tab, **Controls**
is in the △ Menu). It shows the buttons for RetroArch and Emu4Vita++
games (for computer systems, also the mouse and keyboard).

**Covers (box art)**

PVITA can download box art from libretro-thumbnails. You need an internet connection. Downloads
are not available for arcade systems (FB Alpha 2012, MAME 2003-Plus, MAME 2000), Neo Geo, PICO-8,
ScummVM and RPG Maker (EasyRPG): add covers for those yourself.

- For one system: open a game's Options (△; in the Game Library's Retro tab, △ →
  **Options for this game**) and choose **Get covers (...)**.
- For all systems: *Settings → Retro emulators → Get all covers*.
- While you are idle: *Settings → Retro emulators → Get covers while idle* (On by default).

To add covers yourself:

1. Make a PNG picture for the game.
2. Name it like the ROM file, without the ROM's extension. For example, the cover for
   `Tetris (USA).gb` is `Tetris (USA).png`.
3. Copy it to `ux0:data/VitaHome/roms/covers/<folder>/`, using the folder name from the table
   above. For example: `ux0:data/VitaHome/roms/covers/gb/Tetris (USA).png`.
   RetroFlow's cover folders (`ux0:data/RetroFlow/COVERS/...`) work too.
4. Start PVITA again (or use *Settings → Rebuild cache*) to see the new cover.

<a id="categories"></a>

### 📁 Your own categories

Group your games however you like: Shooter, Sports, Racing, Co-op nights, Kids... Any title can go
in a category (Vita, PSP, PS1, ports, apps and retro games), and in as many categories as you
want. They all live in one **Custom** tab, so your tab row stays short.

**Make a category**

1. Press △ on a game. (For a retro game in the Game Library: △ → **Options for this game**.)
2. Choose **Categories**.
3. Choose **New category...**.
4. Type a name and confirm. The game goes into the new category.

**Add more games to it**

1. Press △ on another game (or, for a retro game in the Game Library, △ → **Options for this
   game**).
2. Choose **Categories**.
3. Select the category. A ✓ shows the game is in it. Select it again to take the game out.

**See your categories**

- On Home: go to the **Custom** tab. There is one folder per category. Open a folder to see its
  games in the Game Library.
- In the Game Library: go to the **Custom** tab. **L / R** go through *All* and each category.

**Rename, reorder or delete**

1. Press △ on a category folder (or open *Settings → Categories* and select one).
2. Choose **Rename**, **Move up**, **Move down** or **Delete**. Deleting a category keeps its
   games.

Limits: up to 30 categories, names up to 24 bytes (24 plain letters; fewer if you use accented
or other special letters). A category shows once a game in it is installed and not hidden.

<details>
<summary><b>Edit categories on a PC</b></summary>

The list is in `ux0:data/VitaHome/categories.txt`. Each line is one category, in the order you
want:

- the category name,
- then a **Tab** character,
- then the title IDs, separated by commas.

Lines that start with `#` are ignored.

```text
# PVITA categories: name<TAB>title IDs, comma separated
Shooter	ABCD00001,ABCD00002
Sports	ABCD00003
Co-op nights	ABCD00002,ABCD00004
```

A Vita game's, app's or Adrenaline bubble's title ID is in its **Information** (□). Add PSP and
PS1 game files (ISO, CSO, EBOOT) and retro games from their own Options instead: their IDs in
this file are not the ones Information shows.

Start PVITA again after you change the file.

</details>

<a id="customise"></a>

### 🎨 Make it yours: names, icons, backgrounds, wallpaper

Everything you add lives in `ux0:data/VitaHome` (PVITA was called Vita Home before, hence the
folder name). Copy files there with VitaShell's FTP or USB.

**Rename a title, or change its icon or background**

1. If you want your own picture: copy a PNG or JPG to `ux0:data/VitaHome/images` (folders one
   level down work too). Your Vita's screenshots and photos in `ux0:picture` can be used as well.
2. In PVITA, press △ on the title. (For a retro game in the Game Library: △ → **Options for this
   game**.)
3. Choose **Customise**.
4. Choose **Rename**, **Change icon** or **Change background**, then pick the new name or
   picture.
5. To undo everything: △ → **Customise** → **Restore original**.

Picture rules:

- An icon must be a **PNG**. Its middle square is used.
- A background can be PNG or JPG.
- Any picture: up to 2048 pixels on each side and up to 6 MB.

**Your own wallpaper**

1. Save your picture as `wallpaper.png` (or `wallpaper.jpg`).
2. Copy it to `ux0:data/VitaHome/`.
3. Start PVITA again (or use *Settings → Rebuild cache*).

The wallpaper shows when *Game art background* is off in Settings, and behind titles that have no
art.

**Your own icons and buttons for PVITA itself**

1. Find the picture you want to replace in the app's [`app/assets`](app/assets) folder, for
   example `gear.png`, `homebrew.png` or `sys_gba.png`.
2. Make your own PNG with the same name.
3. Copy it to `ux0:data/VitaHome/ui/` (for example `ux0:data/VitaHome/ui/gear.png`).
4. In PVITA, open *Settings → Rebuild cache*, select **Rebuild** and confirm (**Cancel** is
   selected at first).

<a id="homebrew"></a>

### 🛍️ The Homebrew store

Browse and install homebrew from the PS Vita Alive catalogue, without leaving PVITA. You need an
internet connection.

1. On Home, go to the **Apps** tab.
2. Select the last tile, **Homebrew**, and press Confirm.
3. Use **L / R** to pick a category (All, Games, Ports, Emulators, Utilities, Media), △ to
   search and □ to sort.
4. Select an app and press Confirm to see its details and screenshots.
5. Choose **Install** and confirm. **Update** shows instead for an app you installed from this
   store, when the catalogue has a new version of it.
6. Keep PVITA open until the install finishes.

<a id="quick-menu"></a>

### ⚡ Quick menu, Wi-Fi and downloads

Press **START** to open the quick menu. Move with Left/Right, select with Confirm, close with Back
or START.

| Item | What it does |
|---|---|
| **Home** | Back to the home screen |
| **Recently played** | Press Up to pick a game you played recently |
| **Battery & storage** | Battery level and free space on `ux0:` |
| **Wi-Fi** | Turns Wi-Fi on or off |
| **Settings** | Opens [Settings](#settings) |
| **Downloads** | The Vita's download queue, for example games queued in PKGj |
| **Photos**, **Music**, **Video**, **Trophies** | Opens the Vita's own app |
| **Standby**, **Power off**, **Restart** | Puts the Vita to sleep, turns it off or restarts it (asks first) |
| **Exit to LiveArea** | Closes PVITA |

> **Note**
> After you turn Wi-Fi back on, the Vita does not rejoin your network by itself. Install
> [Wi-Fi Turbo](https://github.com/juanjsebgarcia/vita-turbo-wifi) with Auto-reconnect on to fix
> that.

While something downloads, the status bar at the top shows its progress. Tap it to open
**Downloads**.

<a id="settings"></a>

### ⚙️ Settings

Open Settings from the quick menu (START → **Settings**), from the bottom of any Options menu, or
by tapping the gear at the top right of the screen.

| Setting | What it does | Default |
|---|---|---|
| **Clock** | 24-hour or 12-hour clock | 24-hour |
| **Game art background** | Shows the selected game's art behind Home | On |
| **Games on Home** | How many titles the Vita Games, PSP, PS1, Ports, Favourites and Recent rows show: 10, 15, 20 or All. The Apps and Custom rows are not limited. Retro always shows at most 6 recent games, and Recent at most 20 even on All. | 15 |
| **Welcome screen** | The greeting after the intro | On |
| **PSP games** | Lists your PSP and PS1 games (see [PSP and PS1 games](#psp)) | Off |
| **Retro emulators** | The emulator for each retro system, and the cover downloads (see [Retro games](#retro)) | |
| **Categories** | Your categories: rename, reorder, delete (see [Your own categories](#categories)) | |
| **Reduce motion** | Fewer animations | Off |
| **Rebuild cache** | Scans all your games again. It asks first: select **Rebuild** (**Cancel** is selected at first). Your settings, favourites and history stay. | |
| **About** | The PVITA version | |

---

<a id="faq"></a>

## ❓ Troubleshooting

| Problem | Fix |
|---|---|
| Closing a game puts me on LiveArea, not back in PVITA | Set up [Return to Launcher](#return-to-launcher) with PVITA (`VHOM00001`) as a launcher. |
| Every Vita game has a blank icon, or PVITA shows no art | Turn on *Settings → HENkaku Settings → Enable Unsafe Homebrew* on the Vita, then start PVITA again. |
| PVITA will not start after installing | Check that *Enable Unsafe Homebrew* is on, then start PVITA again. |
| My PSP games are missing | Turn on *Settings → PSP games* in PVITA (it is off by default). PVITA looks in `ISO` and `PSP/GAME` on `ux0:pspemu`, `uma0:pspemu` and `imc0:pspemu`. |
| A PSP game opens Adrenaline's menu instead of the game | Install RetroFlow Adrenaline Launcher (`RETROLNCR`), or make an Adrenaline bubble with Adrenaline Bubble Manager (it must have a `boot.bin` file). |
| A retro game will not start | Read PVITA's message. It says what is wrong: **the emulator is not installed** (install it, PVITA can open it in Homebrew), **a BIOS file is missing** (the message names the file and the folder to put it in), or **the file name has an `&`** (rename the file, or choose another emulator in the game's Options → **Emulator**). |
| My retro games do not show | Check the folder names in the [systems table](#retro), then start PVITA again. |
| I turned Wi-Fi on but it does not connect | The Vita does not rejoin your network by itself after Wi-Fi is turned back on. Install Wi-Fi Turbo with Auto-reconnect on. |
| A new game or app is not showing | Open *Settings → Rebuild cache* and select **Rebuild**. It scans everything again; your settings, favourites and history stay. |
| A new cover, wallpaper or icon I copied is not showing | Start PVITA again, or open *Settings → Rebuild cache*. |

**Something else went wrong? Report it:**

1. Copy `ux0:data/VitaHome/log.txt` off the Vita with VitaShell's FTP (and `log.old.txt` too, if
   it is there).
2. Open an [issue](../../issues/new/choose).
3. Attach the log files, and say what you pressed just before it happened.

---

<a id="update"></a>

## 🔄 Update or remove PVITA

### Update

1. Download the new `PVITA_vX.Y.Z.vpk` from the [Releases](../../releases) page.
2. Copy it to the Vita and install it with VitaShell, the same way as
   [the first time](#install). It installs over the old version.

Your settings, favourites, play history, categories and custom art stay. They live in
`ux0:data/VitaHome`, not in the app.

### Remove

1. Delete PVITA from LiveArea, the same way you delete any other app.
2. If you want your PVITA settings and art gone too, delete the folder `ux0:data/VitaHome` with
   VitaShell.
3. Remove PVITA from Return to Launcher: delete `VHOM00001` from the `launchers=` line in
   `ux0:data/ReturnToLauncher/config.txt` (Way A), or remove it in the Return to Launcher app
   (Way B).

---

<a id="developers"></a>

## 🛠️ For developers

PVITA is plain Lua: the app is in `app/` (`index.lua` starts it), and `eboot.bin` is Lua Player
Plus Vita's unsafe build (`lpp/eboot_unsafe.bin`, GPL-3.0, from its releases).

```
python tools/build_vpk.py        # dist/PVITA_v<version>.vpk (the version is app/index.lua's VERSION)
python tools/build_wifi.py       # app/plugins/vhwifi.suprx, from native/vhwifi (needs VitaSDK in toolchain/vitasdk)
python tools/build_rtl.py        # PVITA's Return to Launcher build (third_party/ + its patches, same SDK)
python tools/make_assets.py      # PVITA's own icons and art (Pillow; art/pvita holds the wallpaper)
python tools/make_release.py     # dist/PVITA-ReturnToLauncher_v<version>.zip, for the release page
```

For a quick try on the Vita, copy a changed `.lua` file over the one in `ux0:app/VHOM00001/`
with VitaShell's FTP and start PVITA again. See [CONTRIBUTING.md](CONTRIBUTING.md) before you
send a change.

---

<a id="credits"></a>

## 🙏 Credits

PVITA runs on **Lua Player Plus Vita** by Rinnegatamante, comes back after games through
**Return to Launcher** by jimbob4000, starts PSP games through **Adrenaline** by TheFloW and
**RetroFlow Adrenaline Launcher** by jimbob4000, and its homebrew catalogue is
**PS Vita Alive** (CC BY 4.0). Ideas and know-how came from PS5ita, VitaOrbis, MyShell,
HexFlow and RetroFlow. The full list, with licences, is in **[CREDITS.md](CREDITS.md)**.

---

<a id="legal"></a>

## 📜 Legal

PVITA is a fan-made launcher. It is **not affiliated with, endorsed or sponsored by Sony
Interactive Entertainment**. "PlayStation", "PS5" and "PS Vita" are trademarks of their owners.
PVITA ships no Sony logos, fonts, sounds or artwork, and no games, ROMs or BIOS files. Game art you
see in PVITA is read from your own Vita, or downloaded while it runs (homebrew icons, retro box
art from libretro-thumbnails).

Copyright (C) 2026 PVITA contributors.

**Licence:** PVITA is free software under the **[GNU General Public License v3.0](LICENSE)**, the
same licence as Lua Player Plus Vita, which runs it. Third-party parts keep their own licences:
Return to Launcher in `third_party/` is MIT (see [CREDITS.md](CREDITS.md)).
