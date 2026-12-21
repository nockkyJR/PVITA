# Changelog

What changed in each version of PVITA, newest first. Up to 0.4.2 the app was called **Vita Home**
(same title ID, `VHOM00001`, and the same data folder, `ux0:data/VitaHome`, so nothing is lost
when you update).

Each entry is written for players; the commit history has the details.

## [Unreleased]

## [0.5.0] - 2026-12-21

The first public release.

### New
- **New name and look: PVITA.** New icon, LiveArea art, wallpaper and an animated intro on a
  normal start.
- **Retro tab:** ROMs for 42 systems, started in Emu4Vita++, RetroArch or a standalone emulator
  (DaedalusX64, Flycast, DSVita, NooDS, Azahar, FAKE-08, ScummVM, EasyRPG Player). Choose the
  emulator per system (Settings → Retro emulators) or per game (Options → Emulator).
- Retro in the Game Library: a list per system with sort, region filter, played-only and a grid
  view; L/R go through the systems.
- Retro box art from libretro-thumbnails, for one system, for all, or quietly while you are idle.
- A controls guide for RetroArch and Emu4Vita++ games: △ → **Controls** on a retro game.
- **Recent** tab on Home: the games you played last, from every system.
- A short tab row on Home and in the Game Library: four tabs always shown, and one more slot that
  shows Custom, Ports, PSP, PS1, Retro (and Hidden in the library) as you press R past the last
  one. A faint > says there are more tabs to the right.
- Switching tabs on Home starts the row at its first tile, so nothing hides off the left edge.
- **Favourites** tab on Home.
- **Your own categories:** △ → Categories → New category on any game. They live under one
  **Custom** tab: a folder per category on Home, and a strip of categories in the Game Library
  (L/R go through them). Rename, reorder or delete them from a folder's Options or
  Settings → Categories; or edit `categories.txt` by hand.
- **Ports** and **PS1** tabs, on Home and in the Game Library.
- **Customise:** rename a title, change its icon or background, and restore the original.
- Real play time from BetterTrackPlug when it is installed.
- The Vita's download queue (for example from PKGj) in the status bar and the quick menu.
- Home shows last played and play time under the selected title.
- A Return to Launcher build for PVITA in the release (see the README): no LiveArea after
  quitting a PSP game from Adrenaline's menu, PVITA back when a game fails to start, RetroArch
  saves its state on Quit.

### Faster
- Home is up sooner after a game, and the first open of the Game Library, a big Retro system and
  Homebrew take a fraction of the time they did.
- PSP icons, retro covers and the library are prepared in small steps while you are idle, so
  moving around stays smooth on large collections (thousands of ROMs).
- Back to the Game Library (with its search) after a game started from it.
- Homebrew sorts its catalogue into categories (ports go with the Vita games).
- First frame after start-up about three times faster (all code kept as one LuaJIT bytecode file).
- Much faster return from a game with thousands of ROMs.
- The Game Library opens and switches tabs without waiting, even for big Retro lists.
- Home and the Game Library are redrawn only when something moves, which saves battery.
- Lighter on the CPU and memory: Home and the Game Library draw without making garbage, and a
  still Home does about half the work it did (better for the battery while PVITA stays open).
- Much faster Lua: LuaJIT's JIT is turned off (on the Vita it could never run its code and made
  every loop many times slower), so a still Home does under half the work again and boots sooner.
- The Game Library scrolls smoothly: icons and covers load in the background instead of pausing
  the screen for each new tile, and ROM cover folders are read ahead while PVITA sits idle.

### Fixed
- A user data file damaged by a crash or power loss is read from its previous copy.
- After a crash PVITA goes back to Home instead of stopping.
- Many small fixes from reviews and long unattended test runs.
- A PSP bubble whose icon is really a JPEG no longer risks a crash.
- A cover folder that could not be read is tried again later instead of hiding its covers.
- After a tab switch on Home, the row's icons come in before the background art, the selected one
  first, instead of filling in one by one.

### Changed
- Wi-Fi status is an angled wedge instead of signal bars; low battery is red from 15 %.

## [0.4.2] - 2026-12-17

### New
- A PSP game shows its own background art on Home.

### Fixed
- Leaving a PSP game no longer flashes LiveArea first (with PVITA's Return to Launcher build).
- An unreadable art file no longer stops all background art from loading.

## [0.4.1] - 2026-12-17

### New
- **PSP games** (Settings → PSP games): ISO, CSO, EBOOT and Adrenaline bubbles, with icons.
- **Tabs on Home:** Vita Games, PSP and Apps. Home opens on the tab of the game you played last.
- **Quick menu** on START: recently played, battery and storage, Wi-Fi switch, settings, system
  apps, standby, power off, restart, exit. Wi-Fi is turned back on after a PSP game.
- Live status bar: clock, battery (charging, low) and Wi-Fi, read from the Vita.
- **Game Library:** search, sort (recently played, A-Z, most played, play time), filter tabs and
  touch scrolling.
- Options on a title: Add to Favourites, Move to Games/Apps, Hide/Unhide, Uninstall, Information
  with play stats. Information shows a PSP game's disc ID.
- Swipe the Home row with a finger; tap any button hint; the pad reaches the Play and Options
  buttons (Down, Left/Right, Up).
- Your own covers, backgrounds, wallpaper and UI art; a Reduce motion switch.
- Settings scroll, and *Rebuild cache* scans everything again.

### Changed
- Bigger button hints; the quick menu is see-through; Photos, Music, Video and Trophies open
  without asking first.

### Fixed
- Taps only act on the screen they were meant for; one button action per frame.
- A launch that does not happen leaves nothing behind.

## [0.4.0] - 2026-12-16

### Changed
- The app is split into modules (no change you can see).
- Games or Apps: `classes.txt` can move a title to the other row.
- The selected tile stays selected when the rows are rebuilt.

### Fixed
- Settings and lists are written safely (a temporary file and a backup), so a power cut cannot
  leave them half written.
- Touch: a tap acts when the finger lifts; the on-screen keyboard blocks taps behind it.
- Background art shares the loading slot safely with the Homebrew screen.

## [0.3.0] - 2026-12-16

An early version (not released publicly).

- PS5-style Home row with the selected game's art, Play and Options.
- Boot splash and welcome, quick return after a game.
- Game Library grid, favourites, settings.
- **Homebrew:** browse and install homebrew from the PS Vita Alive catalogue.

[Unreleased]: ../../compare/v0.5.0...HEAD
[0.5.0]: ../../releases/tag/v0.5.0
