-- Retro games: ROMs of other systems, started in the emulator installed for them (Emulators /
-- Retro tab on Home, Retro in the Game Library). Lua Player Plus cannot run an emulator core
-- itself, so PVITA starts the emulator straight into the game (a psgm:play URI, the way RetroFlow
-- and ModernFlow do), quits, and Return to Launcher brings PVITA back when the emulator closes.
--
-- Systems (SYSTEMS below): a key ("gba"), a name and a short label (text only, no makers' art), the
-- folders to look in, which files count, and the emulators that can start it, in order:
--   e4v       Emu4Vita++, the all-in-one "Arch" app EMU4VPLUS (v0.71+), with a core
--   ra        RetroArch, RETROVITA (or the dev build's RETROARCH), with a core
--   others    one standalone emulator each (DaedalusX64, Flycast, DSVita, NooDS, Azahar, FAKE-08,
--             ScummVM, EasyRPG Player)
-- An emulator is installed when its folder ux0:app/<TITLE ID> is there (not doesAppExist: the
-- bubble limit, as RetroFlow found).
--
-- Folders, per system, all that exist (one path is looked in once):
--   1. RetroFlow's: ux0:data/RetroFlow/rom_directories.lua, read as text and parsed with patterns
--      (never run); a system it does not name has RetroFlow's default folder
--      (ux0:/data/RetroFlow/ROMS/<No-Intro name>). NDS and 3DS are fixed (their emulators' own).
--   2. PVITA's own: ux0:roms/<key>.
-- ScummVM's games are the sections of ux0:data/scummvm/scummvm.ini (gameid and path); EasyRPG's
-- are the folders (and .zip/.easyrpg files) in its folder.
--
-- Scan: one listing per folder at each scan (titles.scanApps -> join), never a ROM file opened.
-- What was found is kept in ux0:data/VitaHome/roms/cache.txt (Rebuild cache deletes it): a file in
-- it with the same size keeps its title and ID without work, and the subfolders of a system read
-- one level down (PS1, Dreamcast, CD systems, PICO-8) are listed again only when the listing of the
-- folder above them changed. An ID is "R_" .. hash(key .. "/" .. path in the folder, lower case):
-- the same file always gets the same ID, so recent, favourites, hidden, stats, Customise work as
-- for any title.
--
-- Item fields: id, title (file name without extension and (...)/[...] tags), game = true,
-- platform (the short label, e.g. "GBA"), version = "", typeLabel (the system's name),
-- rom = { system = key, path (what the emulator is given), size, file (the file or folder name),
-- gameId (ScummVM) }. They are in st.allRoms, never in st.allGames (titles.lua looks there too).
--
-- Which emulator: the game's own choice (Options > Emulator), else the system's (Settings >
-- Retro emulators), else Auto: the core RetroFlow's "Emulator cores global.lua" names for that
-- system when it is usable, else the first usable emulator and core in the system's order
-- (Emu4Vita++: RetroFlow's RecommendedCoresEmu4; RetroArch: RecommendedCores). Usable: installed,
-- the BIOS the core cannot start without is there (NEEDS_BIOS: RetroArch's gpSP needs gba_bios.bin
-- in ux0:data/retroarch/system), and for a path with '&' not RetroArch. A game whose choice (Auto
-- included) still lacks its BIOS is not launched: a toast names the file and folder.
-- Choices are kept in ux0:data/VitaHome/roms/choice.txt ("sys<TAB>key<TAB>emu[:core]",
-- "game<TAB>id<TAB>emu[:core]", and "opt<TAB>covers<TAB>off" when covers are not got while idle).
--
-- Launch: splash.launch asks canLaunch(it) before the launch screen, splash.fireLaunch asks
-- launchTarget(it) -> { tid, uri } (or nil: it said why, PVITA stays) and then
-- System.executeUri(uri), System.exit(). Not launched, with a message: the emulator is not
-- installed (a dialog naming what to install, with Homebrew), the ROM is gone, RetroArch and a
-- path with '&' (RetroArch cuts its arguments there), a URI too long for the emulator.
--
-- Icons: iconSource(it) gives titles.loadIcon a cover file, the first found of
-- ux0:data/VitaHome/roms/covers/<key>/<name>.png and RetroFlow's ux0:data/RetroFlow/COVERS/<No-Intro
-- system>/<name>.png (name: the file name without extension, or the title), a PICO-8 cart's own PNG;
-- else the system's shared icon (app0:/assets/sys_<key>.png, one texture per system, never freed
-- through the items). Each cover folder is listed once, the first time it is asked.
--
-- Covers from the network ("covers online" below): a ROM with no cover can have its box art
-- fetched from libretro-thumbnails' Named_Boxarts (GitHub, at run time: no art is in PVITA) into
-- ux0:data/VitaHome/roms/covers/<key>/<file name>.png. Options > Get covers (a system's games),
-- Settings > Retro emulators > Get all covers, and quietly while the user is idle (that row's
-- switch; on by default). One download at a time, in Lua Player Plus's one async slot, shared
-- with background.lua and the Homebrew screen: a download starts only while neither holds it, and
-- busy() tells them it is held. A reply under 1024 bytes is "not found", a file that is not a PNG
-- (magic bytes) or too big is refused. Names not found are kept in covers/missing.txt and skipped
-- while idle (Get covers tries them again). A new cover reaches the screen through titles.lua's
-- icon queue (the ROM's shared icon is dropped: a tile that draws it asks again), so ICON_CAP holds.
--
-- Exports: SYSTEMS, EMULATORS, join, update, reset, items, systems (those with games: { key, name,
-- short, count }), system(key), systemIcon(key), sharedIcon(it), isEmulator(titleId), iconSource, backgroundPath,
-- canLaunch, launchTarget, uriFor(it, choice), choiceFor(it), openSettings, cleanName, idFor,
-- busy (a cover download holds the async slot), getCovers(key or nil, first).

return function(ctx)

local U, st = ctx.util, ctx.st
local L, S = ctx.L, ctx.settings.S
local DATA_DIR = ctx.DATA_DIR
local exists, readText, writeText, log, now_ms = U.exists, U.readText, U.writeText, U.log, U.now_ms
local lshift = bit.lshift

local ROMS_DIR = DATA_DIR .. "/roms"
local CACHE_FILE = ROMS_DIR .. "/cache.txt"
local CHOICE_FILE = ROMS_DIR .. "/choice.txt"
local COVER_DIR = ROMS_DIR .. "/covers"
local RF_DIR = "ux0:/data/RetroFlow"
local RF_DIRS_FILE = RF_DIR .. "/rom_directories.lua"
local RF_CORES_FILE = RF_DIR .. "/Emulator cores global.lua"
local RF_COVERS = RF_DIR .. "/COVERS"
local OWN_ROOT = "ux0:roms"
local SCUMMVM_INI = "ux0:data/scummvm/scummvm.ini"
local URI_MAX = 2000 -- Emu4Vita++ reads 2048 bytes of URI, 1024 of ROM path

table.insert(U.CACHE_FILES, CACHE_FILE)

---------------------------------------------------------------- emulators

-- Emu4Vita++'s escaping (RetroFlow's emu4_uri_encode): everything but [A-Za-z0-9-_.~:/] as %XX.
local function pct(s)
  return (tostring(s):gsub("([^%w%-_%.~:/])", function(c) return string.format("%%%02X", c:byte()) end))
end

local function param(tid) return function(rom) return "psgm:play?titleid=" .. tid .. "&param=" .. rom.path end end

-- uri(rom, core, tid) -> the URI, or nil and a reason key ("amp")
local EMULATORS = {
  e4v = { name = "Emu4Vita++", tids = { "EMU4VPLUS" }, cores = true,
          uri = function(rom, core) return "psgm:play?titleid=EMU4VPLUS&core=" .. pct(core) .. "&rom=" .. pct(rom.path) end },
  ra = { name = "RetroArch", tids = { "RETROVITA", "RETROARCH" }, cores = true, amp = false,
         uri = function(rom, core, tid)
           -- not URL-decoded, each value cut at the next '&' (frontend_psp_exec)
           if rom.path:find("&", 1, true) then return nil, "amp" end
           return "psgm:play?titleid=" .. tid .. "&param=app0:/" .. core .. "_libretro.self&param2=" .. rom.path
         end },
  -- these read everything after &param= as the path: it goes last
  daedalus = { name = "DaedalusX64", tids = { "DEDALOX64" }, uri = param("DEDALOX64") },
  flycast = { name = "Flycast", tids = { "FLYCASTDC" }, uri = param("FLYCASTDC") },
  dsvita = { name = "DSVita", tids = { "DSVITA000" }, uri = param("DSVITA000") },
  noods = { name = "NooDS", tids = { "NOODSVITA" }, uri = param("NOODSVITA") },
  azahar = { name = "Azahar", tids = { "AZAHARPSV" }, uri = param("AZAHARPSV") },
  fake08 = { name = "FAKE-08", tids = { "FAKE00008" }, uri = param("FAKE00008") },
  scummvm = { name = "ScummVM", tids = { "VSCU00001" }, amp = false,
              uri = function(rom)
                if (rom.path .. rom.gameId):find("&", 1, true) then return nil, "amp" end
                return "psgm:play?titleid=VSCU00001&path=" .. rom.path .. "&game_id=" .. rom.gameId
              end },
  easyrpg = { name = "EasyRPG Player", tids = { "EASYRPG01" }, amp = false,
              uri = function(rom)
                if rom.path:find("&", 1, true) then return nil, "amp" end
                return "psgm:play?titleid=EASYRPG01&project-path=" .. rom.path
              end },
}
local EMU_ORDER = { "e4v", "ra", "daedalus", "flycast", "dsvita", "noods", "azahar", "fake08", "scummvm", "easyrpg" }

local EMU_TIDS = {}
for _, e in pairs(EMULATORS) do for _, tid in ipairs(e.tids) do EMU_TIDS[tid] = true end end

-- Core names shown in the choice lists (else the core id).
local CORE_NAMES = {
  gpsp = "gpSP", mgba = "mGBA", vba_next = "VBA Next", gambatte = "Gambatte", tgbdual = "TGB Dual",
  gearboy = "Gearboy", quicknes = "QuickNES", fceumm = "FCEUmm", nestopia = "Nestopia",
  snes9x2002 = "Snes9x 2002", snes9x2005 = "Snes9x 2005", snes9x2005_plus = "Snes9x 2005 Plus",
  snes9x2010 = "Snes9x 2010", snes9x = "Snes9x", chimerasnes = "ChimeraSNES", mednafen_supafaust = "Supafaust",
  genesis_plus_gx = "Genesis Plus GX", genesis_plus_gx_wide = "Genesis Plus GX Wide", picodrive = "PicoDrive",
  smsplus = "SMS Plus GX", pcsx_rearmed = "PCSX ReARMed", mednafen_pce_fast = "Beetle PCE Fast",
  mednafen_supergrafx = "Beetle SuperGrafx", mednafen_ngp = "Beetle NeoPop", race = "RACE",
  mednafen_wswan = "Beetle Cygne", handy = "Handy", mednafen_lynx = "Beetle Lynx", stella2014 = "Stella 2014",
  stella = "Stella", atari800 = "Atari800", prosystem = "ProSystem", hatari = "Hatari", bluemsx = "blueMSX",
  vecx = "vecx", fmsx = "fMSX", fuse = "Fuse", vice = "VICE", vice_x64 = "VICE x64", frodo = "Frodo",
  uae4arm = "UAE4ARM", puae = "PUAE", dosbox_pure = "DOSBox Pure", fbalpha2012 = "FB Alpha 2012",
  fbalpha2012_cps1 = "FB Alpha 2012 CPS-1", fbalpha2012_cps2 = "FB Alpha 2012 CPS-2",
  fbalpha2012_neogeo = "FB Alpha 2012 Neo Geo", fba_lite = "FBA Lite", fbneo = "FinalBurn Neo",
  km_fbneo_xtreme_amped = "FinalBurn Neo Xtreme", mame2003_plus = "MAME 2003-Plus", mame2003 = "MAME 2003",
  km_mame2003_xtreme_amped = "MAME 2003 Xtreme", mame2000 = "MAME 2000",
}

---------------------------------------------------------------- systems

-- key, name, short label, RetroFlow's folder key (rf), its No-Intro folder name (dir: under ROMS,
-- covers: under COVERS when it differs), RetroFlow's core key (core: "Emulator cores global.lua"),
-- allow (extensions, nil: any file but saves and BIOS), depth (0: files in the folder, 1: and one
-- folder down), fixed (a folder of the emulator's own), kind ("scummvm", "easyrpg"), emus (in
-- order), e4v / ra (their cores, the default first).
local CD = { ".chd", ".cue" }
local SYSTEMS = {
  { key = "gba", name = "Game Boy Advance", short = "GBA", rf = "Game_Boy_Advance", dir = "Nintendo - Game Boy Advance", core = "GBA",
    e4v = { "gpsp", "mgba", "vba_next" }, ra = { "gpsp", "mgba", "vba_next" } },
  { key = "gbc", name = "Game Boy Color", short = "GBC", rf = "Game_Boy_Color", dir = "Nintendo - Game Boy Color", core = "GBC",
    e4v = { "gambatte", "tgbdual", "mgba" }, ra = { "gambatte", "gearboy", "tgbdual", "mgba" } },
  { key = "gb", name = "Game Boy", short = "GB", rf = "Game_Boy", dir = "Nintendo - Game Boy", core = "GB",
    e4v = { "gambatte", "tgbdual", "mgba" }, ra = { "gambatte", "gearboy", "tgbdual", "mgba" } },
  { key = "nes", name = "Nintendo Entertainment System", short = "NES", rf = "Nintendo_Entertainment_System",
    dir = "Nintendo - Nintendo Entertainment System", core = "NES",
    e4v = { "fceumm", "nestopia" }, ra = { "quicknes", "fceumm", "nestopia" } },
  { key = "snes", name = "Super Nintendo", short = "SNES", rf = "Super_Nintendo",
    dir = "Nintendo - Super Nintendo Entertainment System", core = "SNES",
    e4v = { "snes9x2005_plus", "snes9x", "chimerasnes", "mednafen_supafaust" },
    ra = { "snes9x2005", "snes9x2002", "snes9x2005_plus", "snes9x2010" } },
  { key = "n64", name = "Nintendo 64", short = "N64", rf = "Nintendo_64", dir = "Nintendo - Nintendo 64", emus = { "daedalus" } },
  { key = "nds", name = "Nintendo DS", short = "NDS", fixed = "ux0:/data/dsvita", covers = "Nintendo - Nintendo DS",
    allow = { ".nds" }, emus = { "dsvita", "noods" } },
  { key = "3ds", name = "Nintendo 3DS", short = "3DS", fixed = "ux0:/data/azahar/roms", covers = "Nintendo - Nintendo 3DS",
    allow = { ".3ds", ".cci", ".cxi", ".cia", ".3dsx", ".app", ".elf", ".axf" }, emus = { "azahar" } },
  { key = "md", name = "Mega Drive / Genesis", short = "MD", rf = "Sega_Mega_Drive", dir = "Sega - Mega Drive - Genesis", core = "MD",
    e4v = { "genesis_plus_gx", "picodrive", "genesis_plus_gx_wide" }, ra = { "genesis_plus_gx", "picodrive" } },
  { key = "sms", name = "Master System", short = "SMS", rf = "Sega_Master_System", dir = "Sega - Master System - Mark III", core = "SMS",
    e4v = { "genesis_plus_gx", "genesis_plus_gx_wide" }, ra = { "smsplus", "genesis_plus_gx" } },
  { key = "gg", name = "Game Gear", short = "GG", rf = "Sega_Game_Gear", dir = "Sega - Game Gear", core = "GG",
    e4v = { "genesis_plus_gx", "genesis_plus_gx_wide" }, ra = { "smsplus", "genesis_plus_gx" } },
  { key = "32x", name = "32X", short = "32X", rf = "Sega_32X", dir = "Sega - 32X", core = "s32X",
    e4v = { "picodrive" }, ra = { "picodrive" } },
  { key = "segacd", name = "Mega-CD / Sega CD", short = "MCD", rf = "Sega_CD", dir = "Sega - Mega-CD - Sega CD", core = "SEGA_CD",
    allow = CD, depth = 1, e4v = { "genesis_plus_gx", "picodrive" }, ra = { "genesis_plus_gx", "picodrive" } },
  { key = "dc", name = "Dreamcast", short = "DC", rf = "Sega_Dreamcast", dir = "Sega - Dreamcast",
    allow = { ".cdi", ".gdi", ".chd" }, depth = 1, emus = { "flycast" } },
  { key = "ps1", name = "PlayStation (emulated)", short = "PS1", rf = "PlayStation", dir = "Sony - PlayStation - RetroArch",
    covers = "Sony - PlayStation", core = "PS1", depth = 1,
    allow = { ".pbp", ".cue", ".img", ".mdf", ".toc", ".cbn", ".m3u", ".ccd", ".chd" },
    e4v = { "pcsx_rearmed" }, ra = { "pcsx_rearmed" } },
  { key = "pce", name = "PC Engine", short = "PCE", rf = "PC_Engine", dir = "NEC - PC Engine", core = "PCE",
    e4v = { "mednafen_pce_fast", "mednafen_supergrafx" }, ra = { "mednafen_pce_fast", "mednafen_supergrafx" } },
  { key = "pcecd", name = "PC Engine CD", short = "PCECD", rf = "PC_Engine_CD", dir = "NEC - PC Engine CD", core = "PCECD",
    allow = CD, depth = 1, e4v = { "mednafen_pce_fast", "mednafen_supergrafx" }, ra = { "mednafen_pce_fast", "mednafen_supergrafx" } },
  { key = "tg16", name = "TurboGrafx-16", short = "TG16", rf = "TurboGrafx_16", dir = "NEC - TurboGrafx 16", core = "TG16",
    e4v = { "mednafen_pce_fast", "mednafen_supergrafx" }, ra = { "mednafen_pce_fast", "mednafen_supergrafx" } },
  { key = "tgcd", name = "TurboGrafx-CD", short = "TGCD", rf = "TurboGrafx_CD", dir = "NEC - TurboGrafx CD", core = "TGCD",
    allow = CD, depth = 1, e4v = { "mednafen_pce_fast", "mednafen_supergrafx" }, ra = { "mednafen_pce_fast", "mednafen_supergrafx" } },
  { key = "ngpc", name = "Neo Geo Pocket Color", short = "NGPC", rf = "Neo_Geo_Pocket_Color", dir = "SNK - Neo Geo Pocket Color",
    core = "NGPC", e4v = { "mednafen_ngp" }, ra = { "mednafen_ngp", "race" } },
  { key = "ws", name = "WonderSwan", short = "WS", rf = "WonderSwan", dir = "Bandai - WonderSwan", core = "WSWAN",
    e4v = { "mednafen_wswan" }, ra = { "mednafen_wswan" } },
  { key = "wsc", name = "WonderSwan Color", short = "WSC", rf = "WonderSwan_Color", dir = "Bandai - WonderSwan Color",
    core = "WSWAN_COL", e4v = { "mednafen_wswan" }, ra = { "mednafen_wswan" } },
  { key = "lynx", name = "Atari Lynx", short = "Lynx", rf = "Atari_Lynx", dir = "Atari - Lynx", core = "ATARI_LYNX",
    e4v = { "handy", "mednafen_lynx" }, ra = { "handy" } },
  { key = "a2600", name = "Atari 2600", short = "2600", rf = "Atari_2600", dir = "Atari - 2600", core = "ATARI_2600",
    e4v = { "stella2014" }, ra = { "stella2014", "stella" } },
  { key = "a5200", name = "Atari 5200", short = "5200", rf = "Atari_5200", dir = "Atari - 5200", core = "ATARI_5200",
    e4v = { "atari800" }, ra = { "atari800" } },
  { key = "a7800", name = "Atari 7800", short = "7800", rf = "Atari_7800", dir = "Atari - 7800", core = "ATARI_7800",
    e4v = { "prosystem" }, ra = { "prosystem" } },
  { key = "atarist", name = "Atari ST", short = "ST", rf = "Atari_ST", dir = "Atari - ST", core = "ATARI_ST",
    e4v = { "hatari" }, ra = { "hatari" } },
  { key = "coleco", name = "ColecoVision", short = "CV", rf = "ColecoVision", dir = "Coleco - ColecoVision", core = "COLECOVISION",
    e4v = { "bluemsx" }, ra = { "bluemsx" } },
  { key = "vectrex", name = "Vectrex", short = "VEC", rf = "Vectrex", dir = "GCE - Vectrex", core = "VECTREX",
    e4v = { "vecx" }, ra = { "vecx" } },
  { key = "msx", name = "MSX", short = "MSX", rf = "MSX", dir = "Microsoft - MSX", core = "MSX1",
    e4v = { "fmsx", "bluemsx" }, ra = { "fmsx", "bluemsx" } },
  { key = "msx2", name = "MSX2", short = "MSX2", rf = "MSX2", dir = "Microsoft - MSX2", core = "MSX2",
    e4v = { "fmsx", "bluemsx" }, ra = { "fmsx", "bluemsx" } },
  { key = "zx", name = "ZX Spectrum", short = "ZX", rf = "ZX_Spectrum", dir = "Sinclair - ZX Spectrum", core = "ZXS",
    e4v = { "fuse" }, ra = { "fuse" } },
  { key = "c64", name = "Commodore 64", short = "C64", rf = "Commodore_64", dir = "Commodore - 64", core = "C64",
    e4v = { "vice" }, ra = { "vice_x64", "frodo" } },
  { key = "amiga", name = "Amiga", short = "AMIGA", rf = "Amiga", dir = "Commodore - Amiga", core = "AMIGA",
    e4v = { "uae4arm" }, ra = { "puae", "uae4arm" } },
  { key = "dos", name = "DOS", short = "DOS", rf = "DOS", dir = "DOS", core = "DOS", allow = { ".zip" },
    e4v = { "dosbox_pure" }, ra = { "dosbox_pure" } },
  { key = "fba", name = "Arcade (FB Alpha 2012)", short = "FBA", rf = "FBA_2012", dir = "FBA 2012", core = "FBA",
    e4v = { "fbalpha2012", "fba_lite", "fbneo" },
    ra = { "fbalpha2012", "fbalpha2012_cps1", "fbalpha2012_cps2", "fbalpha2012_neogeo" } },
  { key = "mame2003", name = "Arcade (MAME 2003-Plus)", short = "MAME", rf = "MAME_2003Plus", dir = "MAME 2003 Plus",
    core = "MAME_2003_PLUS", e4v = { "mame2003_plus", "mame2003", "km_mame2003_xtreme_amped" }, ra = { "mame2003_plus" } },
  { key = "mame2000", name = "Arcade (MAME 2000)", short = "MAME2K", rf = "MAME_2000", dir = "MAME 2000", core = "MAME_2000",
    e4v = { "mame2000" }, ra = { "mame2000" } },
  { key = "neogeo", name = "Neo Geo", short = "NEOGEO", rf = "Neo_Geo", dir = "SNK - Neo Geo - FBA 2012", core = "NEOGEO",
    e4v = { "fbneo", "km_fbneo_xtreme_amped" }, ra = { "fbalpha2012_neogeo", "fbneo" } },
  { key = "pico8", name = "PICO-8", short = "PICO-8", rf = "Pico8", dir = "Lexaloffle Games - Pico-8",
    allow = { ".png" }, depth = 1, emus = { "fake08" } },
  { key = "scummvm", name = "ScummVM", short = "SCUMM", rf = "ScummVM", dir = "ScummVM", kind = "scummvm", emus = { "scummvm" } },
  { key = "easyrpg", name = "RPG Maker (EasyRPG)", short = "RPG", rf = "EasyRPG", dir = "EasyRPG", kind = "easyrpg",
    emus = { "easyrpg" } },
}

local BY_KEY = {}
for i, s in ipairs(SYSTEMS) do
  s.order = i
  s.emus = s.emus or { "e4v", "ra" }
  s.depth = s.depth or 0
  if s.allow then
    local set = {}
    for _, e in ipairs(s.allow) do set[e] = true end
    s.allowSet = set
  end
  BY_KEY[s.key] = s
end

-- Never ROMs (RetroFlow's quickScanGames list): saves, states, configs.
local SKIP = {}
for e in ([[.sav .srm .eep .fla .rtc .dsv .st0 .st1 .st2 .sta .state .sgm .sr0 .ss0 .ss1 .ss2 .sv0 .sv1
  .qs0 .qs1 .qs2 .bsv .mpk .sra .mcr .mem .mc .mcd .vmp .vmu .vms .dci .nv .nvm .nvram .hi .sna .szx .replay
  .cfg .txt .nfo .db .xml .jpg .jpeg .ini .dat .md5 .sfv .log]]):gmatch("%S+") do SKIP[e] = true end

---------------------------------------------------------------- small helpers

local function hash(s)
  local h = 0x811C9DC5
  for i = 1, #s do
    h = bit.bxor(h, s:byte(i))
    h = bit.tobit(lshift(h, 24) + h * 403)
  end
  return bit.tohex(h):upper()
end

local function ensureDir()
  if not System.doesDirExist(ROMS_DIR) then pcall(System.createDirectory, ROMS_DIR) end
end

local function dirExists(p)
  local ok, yes = pcall(System.doesDirExist, p)
  return ok and yes == true
end

local function listDir(p)
  local ok, list = pcall(System.listDirectory, p)
  if ok and type(list) == "table" then return list end
  return nil
end

-- "ux0:/data/x/" and "ux0:data/x" are the same folder.
local function normDir(p) return (p:gsub("\\", "/"):gsub("^(%w+):/+", "%1:"):gsub("/+$", ""):lower()) end

-- A text file another app wrote, read safely (nil when missing, empty, unreadable or too big).
local function readSmallText(path, max)
  local ok, s = pcall(function()
    if not exists(path) then return nil end
    local size = U.fileSize(path)
    if not size or size <= 0 or size > max then return nil end
    return readText(path)
  end)
  return ok and type(s) == "string" and s or nil
end

-- The size a game is shown with: a playlist's (.m3u: a multi-disk game, the playlist itself 1 KB)
-- is its disks' together, read once when first shown (the cache and the folder check keep the
-- file's own size). A disk that is missing counts nothing.
local function shownSize(it)
  local r = it and it.rom
  if not r then return 0 end
  if r.shown then return r.shown end
  local n = r.size or 0
  if type(r.path) == "string" and r.path:lower():match("%.m3u$") then
    local text = readSmallText(r.path, 16384)
    if text then
      local base, sum = r.path:match("^(.*)/[^/]*$") or "", 0
      for line in text:gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" and not line:find("^#") then
          local p = line:find("^%w+:") and line or (base .. "/" .. line)
          sum = sum + (exists(p) and (U.fileSize(p) or 0) or 0)
        end
      end
      if sum > 0 then n = sum end
    end
  end
  r.shown = n
  return n
end

-- `["Key"] = "value"` pairs of a Lua table file (RetroFlow's), parsed as text, never run.
local function parseLuaTable(s)
  local t = {}
  for k, v in (s or ""):gmatch('%[%s*"([%w_]+)"%s*%]%s*=%s*"([^"\r\n]*)"') do t[k] = v end
  return t
end

-- File name to title: no extension, no (USA) [!] tags, "_" as spaces when there are no spaces.
local function cleanName(name)
  local s = name:gsub("%.p8%.png$", ""):gsub("%.[%w]+$", "")
  if not s:find(" ") then s = s:gsub("_", " ") end
  local t = s:gsub("%b()", ""):gsub("%b[]", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if t == "" then t = s end
  return U.cleanTitle(t)
end

local function extOf(name) return (name:match("(%.[^%.]+)$") or ""):lower() end

---------------------------------------------------------------- RetroFlow's settings

local rf = nil -- { dirs = key -> folder, cores = core key -> core file (nil: not read yet) } once read
local function rfSettings()
  if rf then return rf end
  rf = { dirs = parseLuaTable(readSmallText(RF_DIRS_FILE, 64 * 1024)) }
  return rf
end

-- RetroFlow's cores, read when a launch first needs them (not at every boot's scan, which needs
-- only the folders).
local function rfCores()
  local r = rfSettings()
  if not r.cores then r.cores = parseLuaTable(readSmallText(RF_CORES_FILE, 64 * 1024)) end
  return r.cores
end

-- The folders of a system, each once, those that exist.
local function foldersOf(s)
  local cands = {}
  if s.fixed then cands[#cands + 1] = s.fixed
  else
    local d = rfSettings().dirs[s.rf]
    cands[#cands + 1] = (d and d ~= "") and d or (RF_DIR .. "/ROMS/" .. s.dir)
  end
  cands[#cands + 1] = OWN_ROOT .. "/" .. s.key
  local out, seen = {}, {}
  for _, d in ipairs(cands) do
    d = d:gsub("/+$", "")
    local n = normDir(d)
    if not seen[n] then
      seen[n] = true
      if dirExists(d) then out[#out + 1] = d end
    end
  end
  return out
end

---------------------------------------------------------------- the cache

local state = {
  items = {},       -- id -> item, kept across scans (with its icon)
  counts = {},      -- key -> games found
  cacheText = nil,
  icons = {},       -- key -> shared texture (false: no art, use noicon)
  coverSets = {},   -- folder -> lower-case file name -> real name (false: no folder): coverSet
  listFailAt = {},  -- folder -> when its listing last failed (coverSet; listed again a minute on)
  coverDirs = {},   -- folder -> it is there (coverFile's lookups without a listing)
  choices = nil,    -- { sys = key -> "emu[:core]", game = id -> "emu[:core]" }
}
local dl -- the cover downloads (covers online, below)

-- Cache lines: "F<TAB>key<TAB>folder<TAB>rel<TAB>size<TAB>id<TAB>title" (a ROM), "S<TAB>folder<TAB>sig"
-- (the listing signature of a folder whose subfolders were read).
local function loadCache()
  -- counts: per "system\tfolder" the cached files (all) and those at its top (verifyStep's)
  -- files: per "system\tfolder" its records by path under the folder (the key made once a folder:
  -- the lines come sorted; a key per line was most of the ~560 ms of reading 7,000)
  local files, sigs, byKey, counts = {}, {}, {}, { all = {}, top = {} }
  local lk, ld, recs, all, top, kd, bl
  if U.recoverFile(CACHE_FILE) then log("recovered roms/cache.txt from its .bak") end
  local tr = now_ms()
  local ok, s = pcall(readText, CACHE_FILE)
  s = ok and s or nil
  state.cacheText = s
  state.cacheReadMs = now_ms() - tr
  for line in (s or ""):gmatch("[^\r\n]+") do
    local key, dir, rel, size, id, title = line:match("^F\t([%w_]+)\t([^\t]+)\t([^\t]+)\t(%d+)\t([%w_]+)\t([^\t]*)$")
    if key then
      local c = { size = tonumber(size), id = id, title = title, line = line, dir = dir, rel = rel }
      if key ~= lk or dir ~= ld then
        if kd then counts.all[kd], counts.top[kd] = all, top end
        lk, ld, kd = key, dir, key .. "\t" .. dir
        recs = files[kd]
        if not recs then recs = {}; files[kd] = recs end
        all, top = counts.all[kd] or 0, counts.top[kd] or 0
        bl = byKey[key]
        if not bl then bl = {}; byKey[key] = bl end
      end
      recs[rel] = c
      bl[#bl + 1] = c
      all = all + 1
      if not rel:find("/", 1, true) then top = top + 1 end
    else
      local d, sig = line:match("^S\t([^\t]+)\t(%x+)$")
      if d then sigs[d] = sig end
    end
  end
  if kd then counts.all[kd], counts.top[kd] = all, top end
  return files, sigs, byKey, counts
end

local function saveCache(lines)
  table.sort(lines)
  local s = table.concat(lines, "\n") .. "\n"
  if s == state.cacheText then return end
  ensureDir()
  local ok, err = pcall(writeText, CACHE_FILE, s)
  if ok then state.cacheText = s else log("roms: cache: " .. tostring(err)) end
end

---------------------------------------------------------------- scanning

-- A listing's signature: names, sizes, folder or file.
local function listingSig(list)
  local parts = {}
  for _, f in pairs(list) do
    if type(f) == "table" and f.name then
      parts[#parts + 1] = f.name .. (f.directory and "/" or "\0" .. tostring(f.size or 0))
    end
  end
  table.sort(parts)
  return hash(table.concat(parts, "\n"))
end

local function okName(name)
  return type(name) == "string" and name ~= "" and name:sub(1, 1) ~= "." and not name:find("[\t\r\n]")
end

local function isRomFile(s, name)
  local ext = extOf(name)
  if SKIP[ext] then return false end
  if s.allowSet then return s.allowSet[ext] == true end
  return ext ~= "" and not name:lower():find("bios", 1, true)
end

-- found: list of { rel, size, name, path } for one folder of a file system.
local function scanFolder(s, dir, sigs, newSigs, stats)
  local list = listDir(dir)
  if not list then log("roms: " .. dir .. " could not be listed"); return {}, false end
  stats.listed = stats.listed + 1
  local found = {}
  local subs = {}
  for _, f in pairs(list) do
    local name = type(f) == "table" and f.name
    if okName(name) then
      if f.directory then
        if s.kind == "easyrpg" then
          found[#found + 1] = { rel = name, size = 0, name = name, path = dir .. "/" .. name, folder = true }
        elseif s.depth > 0 then subs[#subs + 1] = name end
      elseif s.kind == "easyrpg" then
        local ext = extOf(name)
        if ext == ".zip" or ext == ".easyrpg" then
          found[#found + 1] = { rel = name, size = f.size or 0, name = name, path = dir .. "/" .. name }
        end
      elseif isRomFile(s, name) then
        found[#found + 1] = { rel = name, size = f.size or 0, name = name, path = dir .. "/" .. name }
      end
    end
  end
  if #subs > 0 then
    local sig = listingSig(list)
    newSigs[dir] = sig
    local same = sigs[dir] == sig
    for _, sub in ipairs(subs) do
      if same then
        stats.reused = stats.reused + 1
      else
        local inner = listDir(dir .. "/" .. sub)
        stats.listed = stats.listed + 1
        for _, f in pairs(inner or {}) do
          local name = type(f) == "table" and f.name
          if okName(name) and not f.directory and isRomFile(s, name) then
            found[#found + 1] = { rel = sub .. "/" .. name, size = f.size or 0, name = name,
                                  path = dir .. "/" .. sub .. "/" .. name }
          end
        end
      end
    end
    return found, not same
  end
  return found, true
end

-- ScummVM: [section] with gameid= and path= in scummvm.ini (the games added in ScummVM).
local function scanScummvm()
  local s = readSmallText(SCUMMVM_INI, 512 * 1024)
  if not s then return {} end
  local found, sec = {}, nil
  local function flush()
    if sec and sec.name ~= "scummvm" and sec.gameid and sec.path and not sec.name:find("[\t]") then
      found[#found + 1] = { rel = sec.name, size = 0, name = sec.desc or sec.name, path = sec.path:gsub("/+$", ""),
                            gameId = sec.gameid, folder = true }
    end
  end
  for line in s:gmatch("[^\r\n]+") do
    local name = line:match("^%s*%[(.-)%]%s*$")
    if name then flush(); sec = { name = name }
    elseif sec then
      local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
      if k == "gameid" then sec.gameid = v elseif k == "path" then sec.path = v
      elseif k == "description" then sec.desc = v end
    end
  end
  flush()
  return found
end

local function itemFor(s, f, id, title)
  local it = state.items[id]
  if not it or it.rom.path ~= f.path or it.rom.size ~= f.size then
    if it and ctx.titles.freeIcon then pcall(ctx.titles.freeIcon, it, nil) end
    -- made with every field it gets at the boot (below, joinRoms, titles.applyName): a table that
    -- grows a field at a time is made again at 1, 2, 4, 8 and 16 fields (on the Vita, ~0.4 s and
    -- 1.3 MB for 7,000 ROMs; realTitle alone, added later, cost ~290 ms)
    it = { rom = { system = s.key, path = f.path, size = f.size, file = f.name, gameId = f.gameId, folder = f.folder },
           id = id, title = title, realTitle = title, game = true, version = "", platform = s.short,
           typeLabel = s.name, joinGen = 0 }
    state.items[id] = it
  end
  if it.realTitle ~= title then it.libLabel, it.searchFor = nil, nil end -- the file was renamed
  it.id, it.title, it.game, it.version = id, title, true, ""
  it.platform, it.typeLabel = s.short, s.name
  local r = it.rom
  r.system, r.path, r.size, r.file, r.gameId, r.folder = s.key, f.path, f.size, f.name, f.gameId, f.folder
  return it
end

-- cacheOnly (the quick return after a game): the plain systems' ROMs as the cache has them, no
-- folder listed (39 folders, over a second with thousands of ROMs); verifyStep checks them later,
-- while the user is idle, and scans again only when a folder changed.
-- only ({ ["key<TAB>dir"] = true }): those folders are listed again, the other plain systems'
-- ROMs are the cache's (the check found one folder changed: listing all 39 again, during a big
-- upload, kept the launcher from answering for seconds).
local function joinRoms(cacheOnly, only)
  local t0 = now_ms()
  rf = nil -- read RetroFlow's settings again: the user may have changed them
  -- a cache-only join (every boot) with the collector paused while the ~7 MB of records and items
  -- are made: it went over the growing heap again and again (~80 ms of the ~1 s on the Vita);
  -- started again below, and by join whatever happens
  if cacheOnly then collectgarbage("stop") end
  local files, sigs, byKey, cached = loadCache()
  if cacheOnly and not next(files) then cacheOnly = false end
  local T = { cache = now_ms() - t0, list = 0, sort = 0, items = 0 }
  state.joinGen = (state.joinGen or 0) + 1
  local gen = state.joinGen -- (items of this join carry it: the others are gone)
  local newSigs, lines, used, list = {}, {}, {}, {}
  local stats = { listed = 0, reused = 0, fromCache = 0, new = 0, systems = 0 }
  local counts = {}
  for _, s in ipairs(SYSTEMS) do
    local n0 = #list
    local groups = {}
    if s.kind == "scummvm" then
      groups[1] = { dir = "scummvm.ini", found = scanScummvm() }
    elseif cacheOnly and not s.kind then
      -- the items straight from the cache's records, in its order (by folder, then name): no
      -- record of each file made, no lookup back into the cache, no cache line (not saved here)
      local ts = now_ms()
      for _, c in ipairs(byKey[s.key] or {}) do
        local id = c.id
        if used[id] then -- (the same ID twice: a hand-edited cache) as a new file would have
          local base = "R_" .. hash(s.key .. "/" .. c.rel:lower())
          id = base
          local n = 1
          while used[id] do n = n + 1; id = base .. "_" .. n end
          stats.new = stats.new + 1
        else
          stats.fromCache = stats.fromCache + 1
        end
        used[id] = true
        c.path, c.name = c.dir .. "/" .. c.rel, c.rel:match("([^/]+)$") -- (the record is itemFor's file)
        local it = itemFor(s, c, id, c.title)
        it.joinGen = gen
        list[#list + 1] = it
      end
      T.items = T.items + now_ms() - ts
    else
      for _, dir in ipairs(foldersOf(s)) do
        if only and not s.kind and not only[s.key .. "\t" .. dir] then
          local g = { dir = dir, found = {}, sorted = true }
          for _, c in ipairs(byKey[s.key] or {}) do
            if c.dir == dir then
              g.found[#g.found + 1] = { rel = c.rel, size = c.size, name = c.rel:match("([^/]+)$"), path = dir .. "/" .. c.rel }
            end
          end
          groups[#groups + 1] = g
        else
          local tl = now_ms()
          local found, fresh = scanFolder(s, dir, sigs, newSigs, stats)
          T.list = T.list + now_ms() - tl
          if not fresh then
            -- the subfolders did not change: their ROMs come from the cache
            for rel, c in pairs(files[s.key .. "\t" .. dir] or {}) do
              if rel:find("/", 1, true) then
                local name = rel:match("([^/]+)$")
                found[#found + 1] = { rel = rel, size = c.size, name = name, path = dir .. "/" .. rel }
              end
            end
          end
          groups[#groups + 1] = { dir = dir, found = found }
        end
      end
    end
    for _, g in ipairs(groups) do
      local ts = now_ms()
      if not g.sorted then -- (the cache's own are in its order already)
        for _, f in ipairs(g.found) do f.lk = f.rel:lower() end
        table.sort(g.found, function(a, b) return a.lk < b.lk end)
      end
      T.sort = T.sort + now_ms() - ts
      ts = now_ms()
      for _, f in ipairs(g.found) do
        local recs = files[s.key .. "\t" .. g.dir]
        local c = recs and recs[f.rel]
        local id, title, line
        if c and c.size == f.size and not used[c.id] then
          id, title, line = c.id, c.title, c.line
          stats.fromCache = stats.fromCache + 1
        else
          local base = "R_" .. hash(s.key .. "/" .. f.rel:lower())
          id = base
          local n = 1
          while used[id] do n = n + 1; id = base .. "_" .. n end
          title = s.kind == "scummvm" and cleanName(f.name .. ".x") or cleanName(f.name)
          stats.new = stats.new + 1
        end
        if f.folder and s.kind ~= "scummvm" then title = cleanName(f.name .. ".x"); line = nil end
        used[id] = true
        local it = itemFor(s, f, id, title)
        it.joinGen = gen
        list[#list + 1] = it
        lines[#lines + 1] = line or table.concat({ "F", s.key, g.dir, f.rel, string.format("%.0f", f.size), id,
                                           (title:gsub("[\t\r\n]", " ")) }, "\t")
      end
      T.items = T.items + now_ms() - ts
    end
    counts[s.key] = #list - n0
    if counts[s.key] > 0 then stats.systems = stats.systems + 1 end
  end
  if cacheOnly or only then for d, sig in pairs(sigs) do newSigs[d] = newSigs[d] or sig end end
  for d, sig in pairs(newSigs) do lines[#lines + 1] = "S\t" .. d .. "\t" .. sig end
  if cacheOnly then collectgarbage("restart") end
  -- items of files that are gone: their icons go
  local tk = now_ms()
  for id, it in pairs(state.items) do
    if it.joinGen ~= gen then
      if ctx.titles.freeIcon then pcall(ctx.titles.freeIcon, it, nil) end
      state.items[id] = nil
    end
  end
  T.gone = now_ms() - tk
  -- st.allRoms stays in system and folder order: every view sorts its own list (Home rows, the
  -- library's retroList); an alphabetical sort of all the ROMs here cost ~700 ms of each start
  state.counts = counts
  st.allRoms = list
  dl.idleIdx = 1
  local tr = now_ms()
  -- (cache only: the lines are the cache's own; the check that follows saves what it finds)
  if not cacheOnly and (#lines > 0 or state.cacheText) then saveCache(lines) end
  T.save = now_ms() - tr
  log(string.format("roms: times: cache %d (read %d), list %d, sort %d, items %d, gone %d, save %d ms",
    T.cache, state.cacheReadMs or 0, T.list, T.sort, T.items, T.gone, T.save))
  log(string.format("roms: %d games in %d systems (%d from cache, %d new, %d folders listed, %d reused) in %d ms%s",
    #list, stats.systems, stats.fromCache, stats.new, stats.listed, stats.reused, now_ms() - t0,
    cacheOnly and " (cache only: folders checked later)" or only and " (only the changed folder listed)" or ""))
  state.verify = cacheOnly and { files = files, sigs = sigs, counts = cached, at = now_ms() } or nil
end

-- After a cache-only join: one folder of a plain system each step, while the user is idle; a
-- folder whose ROMs (names, sizes) differ from the cache's, a new folder or one gone: the full
-- scan again, and the rows and the library rebuilt.
-- The check starts VERIFY_AFTER_MS after Home comes up (not after the scan: its first steps, 150-
-- 290 ms each, came just as Home did, when the first presses come), at VERIFY_IDLE_MS without input.
local VERIFY_AFTER_MS, VERIFY_IDLE_MS = 4000, 1500
local VERIFY_CHUNK = 200 -- entries of a listing compared in one step
-- Listing a folder is one call of the system's (GBA's 1,032 files: about 280 ms on the Vita, a
-- press that short could be missed) and a folder's time does not change when a file is added
-- (exFAT on the Vita), so it cannot be skipped: a big folder waits for a longer pause instead.
local VERIFY_BIG, VERIFY_BIG_IDLE_MS = 300, 4000
local function verifyStep()
  local v = state.verify
  local n = now_ms()
  if st.screen == "splash" then v.at = n; return end -- (counted from when Home comes up)
  if n - v.at < VERIFY_AFTER_MS or n - (st.lastInputAt or 0) < VERIFY_IDLE_MS or st.launching then return end
  if U.frameBusy() then return end -- (a folder listed: next frame)
  if not v.todo then -- the folders to check, the cached ones per system and folder
    -- (the counts come from loadCache: going over the 7,000 records here took ~500 ms in one step)
    v.todo, v.cached, v.top, v.i, v.t0, v.ms = {}, v.counts.all, v.counts.top, 1, n, 0
    local seen = {}
    for _, s in ipairs(SYSTEMS) do
      if not s.kind then
        for _, dir in ipairs(foldersOf(s)) do
          v.todo[#v.todo + 1] = { s = s, dir = dir }
          seen[s.key .. "\t" .. dir] = true
        end
      end
    end
    for kd in pairs(v.cached) do
      if not seen[kd] and not kd:find("^scummvm\t") and not kd:find("^easyrpg\t") then v.changed = kd .. " (gone)" end
    end
    local took = now_ms() - n
    v.ms = v.ms + took
    if took > (v.maxMs or 0) then v.maxMs, v.maxDir = took, "(the list of folders)" end
    if not v.changed then return end -- the first folder on the next step: one slow part a step
  end
  local job = not v.changed and v.todo[v.i]
  if job then
    v.ji = v.i -- (the folder being checked: after a rescan of it the check goes on from the next)
    local t = now_ms()
    local kd = job.s.key .. "\t" .. job.dir
    if (job.s.depth or 0) > 0 then
      -- a system with subfolders (CD images: few files) in one step; subfolders whose listing is
      -- unchanged (the signature) are not listed: their ROMs are the cache's
      v.i = v.i + 1
      local found, fresh = scanFolder(job.s, job.dir, v.sigs, {}, { listed = 0, reused = 0 })
      local same = #found == ((fresh and v.cached[kd] or v.top[kd]) or 0)
      for _, f in ipairs(same and found or {}) do
        local c = (v.files[kd] or {})[f.rel]
        if not c or c.size ~= f.size then same = false; break end
      end
      if not same then v.changed, v.only = job.dir, kd end
    elseif not job.list then
      -- the listing in one step (the system's own call), its entries over the next steps
      if (v.cached[kd] or 0) > VERIFY_BIG and n - (st.lastInputAt or 0) < VERIFY_BIG_IDLE_MS then return end
      job.list, job.k, job.n = listDir(job.dir), 1, 0
      if not job.list then v.changed = job.dir .. " (not listed)" end
    else
      local list, last = job.list, math.min(#job.list, job.k + VERIFY_CHUNK - 1)
      for k = job.k, last do
        local f = list[k]
        local name = type(f) == "table" and f.name
        if okName(name) and not f.directory and isRomFile(job.s, name) then
          job.n = job.n + 1
          local c = (v.files[kd] or {})[name]
          if not c or c.size ~= (f.size or 0) then v.changed, v.only = job.dir, kd; break end
        end
      end
      job.k = last + 1
      if not v.changed and job.k > #list then
        if job.n ~= (v.cached[kd] or 0) then v.changed, v.only = job.dir, kd end
        job.list = nil
        v.i = v.i + 1
      end
    end
    local took = now_ms() - t
    v.ms = v.ms + took
    if took > (v.maxMs or 0) then v.maxMs, v.maxDir = took, job.dir:match("[^/]+$") end
    if not v.changed then return end
  end
  state.verify = nil
  if v.changed then
    log("roms: " .. v.changed .. " changed since the cache: scanning again")
    joinRoms(false, v.only and { [v.only] = true })
    -- hidden ROMs out and custom names on again, as at the boot (joinRoms made st.allRoms anew)
    if ctx.titles.rescannedRoms then ctx.titles.rescannedRoms(st.allRoms) end
    if ctx.titles.listsChanged then ctx.titles.listsChanged() end
    -- one folder scanned again: the folders after it are still checked (their records in v.files
    -- are the cache's, which that scan did not change), so two folders changed at once are both
    -- found in this session, not the second at the next boot
    if v.only and v.ji and v.ji < #v.todo then
      v.rescans = (v.rescans or 0) + 1
      v.changed, v.only, v.i, v.at = nil, nil, v.ji + 1, now_ms()
      for k = v.i, #v.todo do v.todo[k].list = nil end
      state.verify = v
    end
  else
    log(string.format("roms: %d folders checked against the cache in %d ms (%d ms of work, longest step %d ms: %s): %s",
      #v.todo, now_ms() - v.t0, v.ms, v.maxMs or 0, tostring(v.maxDir),
      v.rescans and string.format("%d scanned again, no other change", v.rescans) or "no change"))
  end
end

-- titles.scanApps: fills st.allRoms (games and apps are not touched). Guarded: an error leaves
-- no ROMs listed (logged), never a broken boot.
local function join(games, apps, tick, hidden, cacheOnly)
  local ok, err = pcall(joinRoms, cacheOnly)
  if cacheOnly then collectgarbage("restart") end -- (joinRoms stopped it and may have failed before)
  if not ok then
    log("roms: scan failed: " .. tostring(err))
    st.allRoms = {}
  end
end

---------------------------------------------------------------- systems for the UI

local function systems()
  local out = {}
  for _, s in ipairs(SYSTEMS) do
    local n = state.counts[s.key] or 0
    if n > 0 then out[#out + 1] = { key = s.key, name = s.name, short = s.short, count = n } end
  end
  return out
end

-- The system's shared icon (app0:/assets/sys_<key>.png, or ux0:data/VitaHome/ui/sys_<key>.png):
-- loaded once, never freed through an item.
local function systemIcon(key)
  local tex = state.icons[key]
  if tex == nil then
    tex = U.loadImage("app0:/assets/sys_" .. key .. ".png")
    if tex then tex = U.prepareIcon(tex) end
    state.icons[key] = tex or false
  end
  return tex or U.IMG.noicon
end

local function isEmulator(tid) return EMU_TIDS[tid] == true end

---------------------------------------------------------------- covers

-- A cover folder's PNGs, listed once: lower-case name -> real name (false: no folder). For the
-- lookups of many ROMs in a row (the idle cover search, Get covers); one ROM's (its icon) looks its
-- names up on their own instead, as a listing takes 200-400 ms for a thousand covers.
local function coverSet(dir)
  local set = state.coverSets[dir]
  if set ~= nil then return set end
  set = false
  if dirExists(dir) then
    state.listedFrame = st.frame -- (warmCoverStep lists nothing more in this frame)
    local list = listDir(dir)
    -- a listing that failed (nil) is not an empty folder: nothing is remembered, so the lookups
    -- check the files themselves (coverFile) and a later listing tries again
    if list == nil then state.listFailAt[dir] = now_ms(); return nil end
    set = {}
    for _, e in pairs(list) do
      if type(e) == "table" and not e.directory and type(e.name) == "string" and e.name:lower():match("%.png$") then
        set[e.name:lower()] = e.name
      end
    end
  end
  state.coverSets[dir] = set
  state.coverDirs[dir] = set ~= false
  return set
end

-- A cover folder to list now: not listed yet, and not one whose listing failed in the last minute.
local LIST_RETRY_MS = 60000
local function listable(dir)
  return state.coverSets[dir] == nil and now_ms() - (state.listFailAt[dir] or -LIST_RETRY_MS) >= LIST_RETRY_MS
end

-- The folders a system's covers are looked for in (ours, then RetroFlow's), or nil.
local function coverDirs(key)
  local s = BY_KEY[key]
  if not s then return nil end
  local dirs = { COVER_DIR .. "/" .. s.key }
  if s.dir or s.covers then dirs[#dirs + 1] = RF_COVERS .. "/" .. (s.covers or s.dir) end
  return dirs
end

-- A ROM's cover file, or nil. many: one of many lookups in a row (the folder is listed once).
local function coverFile(it, many)
  local r = it.rom
  local dirs = coverDirs(r.system)
  if not dirs then return nil end
  local base = (r.file or ""):gsub("%.p8%.png$", ""):gsub("%.[%w]+$", "")
  local names = { base .. ".png", it.title .. ".png" }
  for _, d in ipairs(dirs) do
    local set = state.coverSets[d]
    if set == nil and many and listable(d) then set = coverSet(d) end
    if set then
      for _, n in ipairs(names) do
        local real = set[n:lower()]
        if real then return d .. "/" .. real end
      end
    elseif set == nil then
      -- the two names on their own (the memory card's file system ignores case): no listing, which
      -- was a pause the first time a system's cover was wanted
      local there = state.coverDirs[d]
      if there == nil then there = dirExists(d); state.coverDirs[d] = there end
      if there then
        for _, n in ipairs(names) do
          if not n:find("/", 1, true) and exists(d .. "/" .. n) then return d .. "/" .. n end
        end
      end
    end
  end
  return nil
end

-- A ROM's cover file or nil, looked up once and remembered on the item (it.romCover: the path or
-- false; coverArrived, reset and a new title clear it).
local function romCoverOf(it)
  if it.romCover == nil then
    local ok, path = pcall(coverFile, it)
    it.romCover = ok and path or false
  end
  return it.romCover or nil
end

-- titles.loadIcon for a ROM: a PNG to read (a cover, a PICO-8 cart) or the shared system icon.
local function iconSource(it)
  if not (it and it.rom) then return nil end
  local path = romCoverOf(it)
  if path then return path end
  if it.rom.system == "pico8" and it.rom.path:lower():match("%.png$") then return it.rom.path end
  return systemIcon(it.rom.system)
end

-- titles.iconOf's fast path, while a frame is drawn: the shared system texture when the ROM is
-- known to have no cover at all (no custom cover, no cover file, not a PICO-8 cart) and that
-- texture is loaded, else nil: the icon queue looks the cover up and loads the texture (in update,
-- a few a frame), as the lookups were up to ~80 file checks in the first frame of a Retro grid.
local function sharedIcon(it)
  if not (it and it.rom) then return nil end
  if it.romCover ~= false then return nil end -- (nil: not looked up yet)
  local tex = state.icons[it.rom.system]
  if tex == nil then return nil end -- (not loaded yet)
  local titles = ctx.titles
  if titles.coverPath and titles.coverPath(it.id) then return nil end
  if it.rom.system == "pico8" and it.rom.path:lower():match("%.png$") then return nil end
  return tex or U.IMG.noicon
end

-- background.lua: a ROM has no art of its own (the custom background, if any, is custom.lua's).
local function backgroundPath(it) return nil end

---------------------------------------------------------------- the emulator choice

local function loadChoices()
  if state.choices then return state.choices end
  local c = { sys = {}, game = {}, opt = {} }
  for line in (readSmallText(CHOICE_FILE, 256 * 1024) or ""):gmatch("[^\r\n]+") do
    local kind, k, v = line:match("^(%a+)\t([%w_]+)\t([%w_:]+)$")
    if kind == "sys" or kind == "game" or kind == "opt" then c[kind][k] = v end
  end
  state.choices = c
  return c
end

local function saveChoices()
  local c, lines = loadChoices(), {}
  for k, v in pairs(c.sys) do lines[#lines + 1] = "sys\t" .. k .. "\t" .. v end
  for k, v in pairs(c.game) do lines[#lines + 1] = "game\t" .. k .. "\t" .. v end
  for k, v in pairs(c.opt) do lines[#lines + 1] = "opt\t" .. k .. "\t" .. v end
  table.sort(lines)
  ensureDir()
  local ok, err = pcall(writeText, CHOICE_FILE, table.concat(lines, "\n") .. "\n")
  if not ok then log("roms: choices: " .. tostring(err)) end
end

-- The installed title ID of an emulator, or nil.
local function installedTid(emu)
  local e = EMULATORS[emu]
  if not e then return nil end
  for _, tid in ipairs(e.tids) do
    if dirExists("ux0:app/" .. tid) then return tid end
  end
  return nil
end

-- "emu" or "emu:core" -> emu, core (a core the system has for that emulator; else its first).
local function splitChoice(s, v)
  local emu, core = tostring(v or ""):match("^([%w_]+):?([%w_]*)$")
  if not emu or not EMULATORS[emu] then return nil end
  local cores = s[emu]
  if EMULATORS[emu].cores then
    if not cores then return nil end
    local okCore = false
    for _, c in ipairs(cores) do if c == core then okCore = true end end
    if not okCore then core = cores[1] end
  else core = nil end
  for _, e in ipairs(s.emus) do if e == emu then return emu, core end end
  return nil
end

-- BIOS files a core cannot start without (any one of the files will do), in the emulator's own
-- system folder. RetroArch 1.9.4's gpSP crashes without gba_bios.bin (seen on the Vita: C2-12828-1).
-- Emu4Vita++ only warns about a missing BIOS and its cores fall back to their own (mGBA ran fine
-- without one), so nothing is required for it here.
local SYSTEM_DIRS = { ra = "ux0:data/retroarch/system", e4v = "ux0:data/EMU4VITAPLUS/system" }
local NEEDS_BIOS = {
  ["ra:gpsp"] = { "gba_bios.bin" },
  ["ra:handy"] = { "lynxboot.img" },
  ["ra:atari800"] = { "5200.rom" },
  ["ra:genesis_plus_gx:segacd"] = { "bios_CD_U.bin", "bios_CD_E.bin", "bios_CD_J.bin" },
  ["ra:picodrive:segacd"] = { "bios_CD_U.bin", "bios_CD_E.bin", "bios_CD_J.bin" },
  ["ra:mednafen_pce_fast:pcecd"] = { "syscard3.pce" }, ["ra:mednafen_pce_fast:tgcd"] = { "syscard3.pce" },
  ["ra:mednafen_supergrafx:pcecd"] = { "syscard3.pce" }, ["ra:mednafen_supergrafx:tgcd"] = { "syscard3.pce" },
}

-- The BIOS this choice is missing: nil (none missing), or the files (any one) and the folder.
local function missingBios(s, emu, core)
  local need = core and (NEEDS_BIOS[emu .. ":" .. core .. ":" .. s.key] or NEEDS_BIOS[emu .. ":" .. core])
  if not need then return nil end
  local dir = SYSTEM_DIRS[emu]
  for _, f in ipairs(need) do
    if exists(dir .. "/" .. f) then return nil end
  end
  return need, dir
end

-- Whether a choice can start this game: installed, its BIOS there, and (it given) the path one
-- it can take (RetroArch, ScummVM and EasyRPG cut their arguments at '&').
local function usable(s, emu, core, it)
  if not installedTid(emu) or missingBios(s, emu, core) then return false end
  if it and EMULATORS[emu].amp == false and (it.rom.path .. (it.rom.gameId or "")):find("&", 1, true) then return false end
  return true
end

-- Auto: RetroFlow's own choice for the system when it is usable, else the first usable emulator
-- and core in the system's order (Emu4Vita++ before RetroArch; a core whose BIOS is missing, or
-- RetroArch for a path with '&', is passed over). it: the game (nil: for the system as a whole).
-- When nothing is usable: the first installed (check() then says why it cannot start), else the
-- first of the list (to name it in the dialog).
local function autoChoice(s, it)
  local rfCore = s.core and rfCores()[s.core]
  if rfCore then
    local e4 = rfCore:match("^eboot_([%w_]+)$")
    local ra = rfCore:match("^([%w_]+)_libretro$")
    local emu, core = splitChoice(s, e4 and ("e4v:" .. e4) or ra and ("ra:" .. ra) or "")
    if emu and usable(s, emu, core, it) then return emu, core end
  end
  for _, emu in ipairs(s.emus) do
    for _, core in ipairs(s[emu] or { false }) do
      if usable(s, emu, core or nil, it) then return emu, core or nil end
    end
  end
  for _, emu in ipairs(s.emus) do
    if installedTid(emu) then return emu, s[emu] and s[emu][1] or nil end
  end
  local emu = s.emus[1]
  return emu, s[emu] and s[emu][1] or nil
end

-- What starts this game: emu, core, and where the choice came from ("game", "system", "auto").
local function choiceFor(it)
  local s = BY_KEY[it.rom.system]
  local c = loadChoices()
  local emu, core = splitChoice(s, c.game[it.id])
  if emu then return emu, core, "game" end
  emu, core = splitChoice(s, c.sys[s.key])
  if emu then return emu, core, "system" end
  emu, core = autoChoice(s, it)
  return emu, core, "auto"
end

local function choiceText(emu, core)
  local e = EMULATORS[emu]
  if not e then return "?" end
  return core and (e.name .. " · " .. (CORE_NAMES[core] or core)) or e.name
end

-- The URI for a game with this emulator and core (tid: the installed title ID, or the first), or
-- nil and why ("amp", "long").
local function uriFor(it, emu, core, tid)
  local e = EMULATORS[emu]
  local uri, why = e.uri(it.rom, core, tid or e.tids[1])
  if uri and #uri > URI_MAX then return nil, "long" end
  return uri, why
end

---------------------------------------------------------------- launching

-- The Homebrew screen at that emulator's page (once the catalogue has it; else its grid).
local function openStore(tid) ctx.HB.open(tid) end

-- No emulator for this game: say which to install; Homebrew opens the store.
local function missingDialog(it, s, emu)
  local names = {}
  if emu then names[1] = EMULATORS[emu].name
  else for _, e in ipairs(s.emus) do names[#names + 1] = EMULATORS[e].name end end
  local who = #names > 1 and string.format(L.romOr, table.concat(names, ", ", 1, #names - 1), names[#names]) or names[1]
  log("roms: no emulator for " .. it.id .. " (" .. s.key .. "): needs " .. who)
  ctx.overlays.confirm({ item = it, title = L.romNoEmu, ask = s.name,
    body = string.format(L.romNoEmuBody, who, s.name), okText = L.romOpenStore, busyText = L.open,
    onOk = function() openStore(EMULATORS[emu or s.emus[1]].tids[1]) end })
end

-- Everything that can be checked before the launch screen: the game is still there, its emulator
-- is installed, the URI can be made. false after saying why (a toast or the dialog).
local function check(it)
  local s = it and it.rom and BY_KEY[it.rom.system]
  if not s then return nil end
  local r = it.rom
  local there = r.folder and dirExists(r.path) or (not r.folder and exists(r.path))
  if s.kind == "scummvm" then there = dirExists(r.path) end
  if not there then
    log("roms: " .. it.id .. ": " .. r.path .. " is gone")
    ctx.ui.toast(L.romMissing)
    return nil
  end
  local emu, core, from = choiceFor(it)
  local tid = installedTid(emu)
  if not tid then missingDialog(it, s, from ~= "auto" and emu or nil); return nil end
  local uri, why = uriFor(it, emu, core, tid)
  if not uri then
    if why == "amp" then
      log("roms: " .. EMULATORS[emu].name .. " can't open a path with '&': " .. r.path)
      ctx.ui.toast(string.format(L.romAmpersand, EMULATORS[emu].name), 4000)
    else
      log("roms: path too long for a launch: " .. r.path)
      ctx.ui.toast(L.launchFailed)
    end
    return nil
  end
  local bios, biosDir = missingBios(s, emu, core)
  if bios then
    log("roms: " .. choiceText(emu, core) .. " needs " .. table.concat(bios, " or ") .. " in " .. biosDir .. " (" .. it.id .. ")")
    ctx.ui.toast(string.format(L.romNeedsBios, choiceText(emu, core), bios[1], biosDir), 5000)
    return nil
  end
  return { tid = tid, uri = uri, emu = emu, core = core }
end

local function canLaunch(it)
  local ok, t = pcall(check, it)
  if not ok then log("roms: " .. tostring(t)); ctx.ui.toast(L.launchFailed); return false end
  return t ~= nil
end

-- splash.fireLaunch: checked again (the card may have changed since the launch screen came up).
local function launchTarget(it)
  local ok, t = pcall(check, it)
  if not ok then log("roms: launching " .. tostring(it and it.id) .. ": " .. tostring(t)); ctx.ui.toast(L.launchFailed); return nil end
  return t
end

---------------------------------------------------------------- covers online

-- libretro-thumbnails' repository of each system (No-Intro names). None for arcade sets (their
-- files have short MAME names), PICO-8, ScummVM and EasyRPG: they are never asked for.
local THUMBS = {
  gba = "Nintendo_-_Game_Boy_Advance", gbc = "Nintendo_-_Game_Boy_Color", gb = "Nintendo_-_Game_Boy",
  nes = "Nintendo_-_Nintendo_Entertainment_System", snes = "Nintendo_-_Super_Nintendo_Entertainment_System",
  n64 = "Nintendo_-_Nintendo_64", nds = "Nintendo_-_Nintendo_DS", ["3ds"] = "Nintendo_-_Nintendo_3DS",
  md = "Sega_-_Mega_Drive_-_Genesis", sms = "Sega_-_Master_System_-_Mark_III", gg = "Sega_-_Game_Gear",
  ["32x"] = "Sega_-_32X", segacd = "Sega_-_Mega-CD_-_Sega_CD", dc = "Sega_-_Dreamcast", ps1 = "Sony_-_PlayStation",
  pce = "NEC_-_PC_Engine_-_TurboGrafx_16", tg16 = "NEC_-_PC_Engine_-_TurboGrafx_16",
  pcecd = "NEC_-_PC_Engine_CD_-_TurboGrafx-CD", tgcd = "NEC_-_PC_Engine_CD_-_TurboGrafx-CD",
  ngpc = "SNK_-_Neo_Geo_Pocket_Color", ws = "Bandai_-_WonderSwan", wsc = "Bandai_-_WonderSwan_Color",
  lynx = "Atari_-_Lynx", a2600 = "Atari_-_2600", a5200 = "Atari_-_5200", a7800 = "Atari_-_7800",
  atarist = "Atari_-_ST", coleco = "Coleco_-_ColecoVision", vectrex = "GCE_-_Vectrex", msx = "Microsoft_-_MSX",
  msx2 = "Microsoft_-_MSX2", zx = "Sinclair_-_ZX_Spectrum", c64 = "Commodore_-_64", amiga = "Commodore_-_Amiga",
  dos = "DOS",
}
local THUMBS_URL = "https://raw.githubusercontent.com/libretro-thumbnails/%s/master/Named_Boxarts/%s.png"
local MISS_FILE = COVER_DIR .. "/missing.txt"
local SEARCHED_FILE = COVER_DIR .. "/searched.txt"
local PART_FILE = COVER_DIR .. "/download.part"
local MIN_BYTES = 1024        -- a smaller reply is GitHub's "404: Not Found"
local SLOW_MS = 30000         -- a download still running after this is logged (it can't be stopped)
local IDLE_INPUT_MS = 5000    -- idle: the user let go this long
local IDLE_BOOT_MS = 20000    -- idle: not in the first 20 s after the start
local IDLE_GAP_MS = 1500      -- idle: between two downloads
local PAUSE_MS = 5 * 60000    -- after downloads that failed (no network, refused)
local REGIONS = { " (USA)", " (World)", " (Europe)", " (Japan)" } -- tried after a name with no tags

dl = {
  job = nil,      -- the download in the slot: { it, cands, i, url, dest, t0, slow }
  nextTry = nil,  -- the same ROM's next name, started once the slot is free: { it, cands, i }
  queue = {}, queued = {}, -- ROMs asked for by Get covers, in order (id -> true)
  batch = nil,    -- what this Get covers did: { found, missing, failed }
  misses = nil,   -- "key<TAB>name" -> true (missing.txt), read when first needed
  searched = nil, -- system -> its ROMs' mark (searched.txt): the idle search found nothing to get
  pass = nil,     -- the idle search going through st.allRoms: { list, skip, found }
  missDirty = false,
  idleIdx = 1, idleAt = 0, bootAt = now_ms(),
  fails = 0,      -- downloads that failed in a row
  net = nil,      -- Network.init done (true / false), nil: not tried
}

-- The name as libretro-thumbnails spells it: &*/:\`<>?|" are _.
local function thumbName(s) return (s:gsub('[&%*/:\\`<>%?|"]', "_")) end
local function urlPart(s) return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end

local function baseOf(it)
  return ((it.rom.file or ""):gsub("%.p8%.png$", ""):gsub("%.[%w]+$", ""))
end

local function loadMisses()
  if dl.misses then return dl.misses end
  dl.misses = {}
  for line in (readSmallText(MISS_FILE, 512 * 1024) or ""):gmatch("[^\r\n]+") do
    if line:find("\t", 1, true) then dl.misses[line] = true end
  end
  return dl.misses
end

local function saveMisses()
  if not dl.missDirty then return end
  dl.missDirty = false
  local lines = {}
  for k in pairs(loadMisses()) do lines[#lines + 1] = k end
  table.sort(lines)
  local ok, err = pcall(writeText, MISS_FILE, table.concat(lines, "\n") .. "\n")
  if not ok then log("roms: covers: missing.txt: " .. tostring(err)) end
end

local function missKey(it) return it.rom.system .. "\t" .. baseOf(it) end

-- A ROM whose cover could be fetched: a system with box art online, no cover of any kind yet.
-- many: one of many lookups in a row (the cover folder listed once: probing a name that is not
-- there took ~25 ms in a folder of thousands, so ~100 ms a ROM). The answer is remembered on the
-- item (it.romCover, as romCoverOf), and one remembered already is used.
local function wantsCover(it, many)
  local r = it and it.rom
  if not (r and THUMBS[r.system] and r.file and baseOf(it) ~= "") then return false end
  local titles = ctx.titles
  if titles.coverPath and titles.coverPath(it.id) then return false end
  if it.romCover == nil then
    local ok, path = pcall(coverFile, it, many)
    if not ok then return false end
    it.romCover = path or false
  end
  return it.romCover == false
end

-- The names to try: the file's own, then with a region when it has no tags.
local function candidates(it)
  local base = baseOf(it)
  local names = { base }
  if not base:find("(", 1, true) then
    for _, reg in ipairs(REGIONS) do names[#names + 1] = base .. reg end
  end
  -- a name whose URL would not fit Lua Player Plus's 512 bytes is not tried
  local out, repo = {}, THUMBS[it.rom.system]
  for _, n in ipairs(names) do
    if #string.format(THUMBS_URL, repo, urlPart(thumbName(n))) < 500 then out[#out + 1] = n end
  end
  return out
end

local function storeBusy()
  local m = ctx.HB and ctx.HB.mod
  return m ~= nil and m.busy ~= nil and m.busy() == true
end

local function slotFree()
  if dl.job then return false end
  local bgm, t = ctx.background, ctx.titles
  return not (bgm and bgm.busy and bgm.busy()) and not storeBusy() and not (t and t.iconBusy and t.iconBusy())
end

-- Wi-Fi on (connecting counts only when asked for: an idle download waits for a link).
local function online(needLink)
  if dl.net == nil then
    local ok, err = pcall(Network.init)
    dl.net = ok or tostring(err):find("already") ~= nil
  end
  if not dl.net then return false end
  local ok, on = pcall(Network.isWifiEnabled)
  if not (ok and on) then return false end
  if not needLink then return true end
  local ok2, lv = pcall(Network.getWifiLevel)
  return ok2 and type(lv) == "number" and lv > 0
end

local function ensureCoverDir(key)
  ensureDir()
  for _, d in ipairs({ COVER_DIR, COVER_DIR .. "/" .. key }) do
    if not dirExists(d) then pcall(System.createDirectory, d) end
  end
end

-- Start one name of one ROM (link: a file name a libretro link pointed to, tried in place of
-- cands[i]). false: Lua Player Plus refused (logged), or the URL is too long.
local function begin(it, cands, i, link, hops)
  local key = it.rom.system
  ensureCoverDir(key)
  local url = string.format(THUMBS_URL, THUMBS[key], urlPart(link or thumbName(cands[i])))
  pcall(System.deleteFile, PART_FILE)
  -- Lua Player Plus copies the URL with sprintf(asyncUrl, url) into 512 bytes: it is a format
  -- string there, so every % goes in as %% (a lone %20 made "Bad Request", %25.. crashed the Vita)
  local ok, err = false, "URL too long"
  if #url < 500 then ok, err = pcall(Network.downloadFileAsync, (url:gsub("%%", "%%%%")), PART_FILE) end
  if not ok then
    log("roms: covers: download refused: " .. tostring(err))
    return false
  end
  dl.job = { it = it, cands = cands, i = i, url = url, t0 = now_ms(), link = link, hops = hops or 0,
             dest = COVER_DIR .. "/" .. key .. "/" .. baseOf(it) .. ".png" }
  return true
end

-- The cover is on the card: the cover lookups see it, the ROM's shared icon goes (a tile that
-- draws the ROM asks titles.lua for its icon again: read and kept under ICON_CAP there).
local function coverArrived(it, dest)
  local dir, name = dest:match("^(.*)/([^/]+)$")
  state.coverDirs[dir] = true -- (the folder may have just been made)
  local set = state.coverSets[dir]
  if type(set) == "table" then set[name:lower()] = name else state.coverSets[dir] = nil end
  it.romCover = nil
  if it.iconShared and ctx.titles.freeIcon then pcall(ctx.titles.freeIcon, it, nil) end
end

local function finishBatch()
  local b = dl.batch
  if not b or dl.job or dl.nextTry or #dl.queue > 0 then return end
  dl.batch = nil
  saveMisses()
  log(string.format("roms: covers: %d found, %d not found, %d failed", b.found, b.missing, b.failed))
  if b.failed > 0 and b.found == 0 then ctx.ui.toast(L.romCoversFailed, 3000)
  else ctx.ui.toast(string.format(L.romCoversDone, b.found, b.missing), 3000) end
end

local function giveUp(why)
  -- the network is gone (or downloads are refused): the rest waits
  log("roms: covers: stopped, " .. why)
  local b = dl.batch
  if b then b.failed = b.failed + #dl.queue end
  for _, it in ipairs(dl.queue) do dl.queued[it.id] = nil end
  dl.queue, dl.nextTry = {}, nil
  dl.idleAt = now_ms() + PAUSE_MS
  finishBatch()
end

-- The download in the slot has ended: a cover, the next name to try, or not found.
local function pollDownload()
  local j = dl.job
  if not j then return end
  local stt = System.getAsyncState()
  if stt == 0 then
    if not j.slow and now_ms() - j.t0 > SLOW_MS then j.slow = true; log("roms: covers: slow download " .. j.url) end
    return
  end
  dl.job = nil
  local size = (stt == 1 and exists(PART_FILE)) and (U.fileSize(PART_FILE) or 0) or 0
  local why, miss = nil, false
  if size <= 0 then why = "failed (state " .. tostring(stt) .. ")"
  elseif size < MIN_BYTES then
    why, miss = "not found", true
    local head = U.readHead(PART_FILE, 200) or ""
    -- libretro keeps a duplicate box art as a git link: raw.githubusercontent then sends the
    -- link's text, the other file's name ("Pokemon - Crystal Version (USA).png"): fetch that
    local target = head:match("^%s*([^\r\n]-)%.png%s*$")
    target = target and target:match("([^/]+)$")
    if target and target ~= "" and j.hops < 2 then
      pcall(System.deleteFile, PART_FILE)
      log("roms: covers: " .. j.it.id .. ": link to " .. target)
      dl.nextTry = { it = j.it, cands = j.cands, i = j.i, link = target, hops = j.hops + 1 }
      return
    end
    if not head:find("^404") and not dl.oddLogged then -- not GitHub's own "404: Not Found": say once what
      dl.oddLogged = true
      log(string.format("roms: covers: %d-byte reply %q for %s", size, head, j.url))
    end
  elseif not U.isPng(PART_FILE) then why = "not a PNG"
  else why = U.imageProblem(PART_FILE, true) end
  local it, b = j.it, dl.batch
  if not why then
    if exists(j.dest) then pcall(System.deleteFile, j.dest) end
    pcall(System.rename, PART_FILE, j.dest)
    if exists(PART_FILE) or not exists(j.dest) or U.fileSize(j.dest) ~= size then why = "could not be saved" end
  end
  pcall(System.deleteFile, PART_FILE)
  if not why then
    dl.fails = 0
    log(string.format("roms: covers: %s <- %s (%d KB, %d ms)", it.id, j.cands[j.i], math.floor(size / 1024), now_ms() - j.t0))
    coverArrived(it, j.dest)
    -- made 128 px square in the background now, so it is not sampled down when first shown
    if ctx.titles.shrinkFile then ctx.titles.shrinkFile(j.dest) end
    if b then b.found = b.found + 1 end
    return finishBatch()
  end
  if miss then
    dl.fails = 0
    if j.i < #j.cands then dl.nextTry = { it = it, cands = j.cands, i = j.i + 1 }; return end
    log("roms: covers: " .. it.id .. " not found (" .. j.cands[1] .. ")")
    loadMisses()[missKey(it)] = true
    dl.missDirty = true
    if b then b.missing = b.missing + 1 end
    if not b then saveMisses() end
    return finishBatch()
  end
  log("roms: covers: " .. it.id .. ": " .. why .. " (" .. j.url .. ")")
  if b then b.failed = b.failed + 1 end
  dl.fails = dl.fails + 1
  if dl.fails >= 2 then return giveUp(why) end
  finishBatch()
end

local function coversAuto() return loadChoices().opt.covers ~= "off" end

-- The next ROM to fetch while idle (a few looked at a frame); false: none among these few, look on
-- next frame; nil: the end of the list. The checks in memory come first (queued, a cover known not
-- to be online, a lookup remembered), so a system whose ROMs are all known lists no folder.
--
-- A system the search went all through without one ROM to fetch is remembered (searched.txt) with
-- a mark of its ROMs, and passed over at the next start while its ROMs are the same: it looked at
-- every ROM's cover again at each start, a listing of each cover folder (200-500 ms each, at 5 s
-- without a press). A ROM added or gone looks again; Rebuild cache too (a cover deleted by hand).
local function loadSearched()
  if dl.searched then return dl.searched end
  dl.searched = {}
  for k, m in (readSmallText(SEARCHED_FILE, 64 * 1024) or ""):gmatch("([%w_]+)\t([%d:]+)") do dl.searched[k] = m end
  return dl.searched
end

-- The marks, made MARK_STEP ROMs a frame (all of them at once were ~150 ms on the Vita): true
-- when done (p.marks: system -> "count:sum of IDs").
local MARK_STEP = 1000
local function markSome(p)
  local list, acc = p.list, p.acc
  local last = math.min(#list, p.mi + MARK_STEP - 1)
  for i = p.mi, last do
    local it = list[i]
    local k = it and it.rom and it.rom.system
    if k then
      local m = acc[k]
      if not m then m = { n = 0, sum = 0, mix = 0 }; acc[k] = m end
      local id = it.id
      local h = tonumber(id:sub(3), 16)
      if not h then h = 0; for j = 1, #id do h = (h * 31 + id:byte(j)) % 4294967296 end end
      -- two sums: the IDs, and a product of their halves (the IDs are a hash of the path that
      -- names like "Game 1" and "Game 42" sum alike in; the product does not)
      local a, b = math.floor(h / 65536), h % 65536
      m.n, m.sum = m.n + 1, (m.sum + h) % 4503599627370496
      m.mix = (m.mix + (a * b + a * 40503 + b * 2654435761 % 65521) % 4294967291) % 4503599627370496
    end
  end
  p.mi = last + 1
  if p.mi <= #list then return false end
  local marks, skip, done = {}, {}, loadSearched()
  for k, m in pairs(acc) do
    marks[k] = string.format("%d:%.0f:%.0f", m.n, m.sum, m.mix)
    if done[k] == marks[k] then skip[k] = true end
  end
  p.marks, p.skip, p.acc = marks, skip, nil
  return true
end

local function saveSearched()
  if not dl.searchedDirty then return end
  local lines = {}
  for k, m in pairs(loadSearched()) do lines[#lines + 1] = k .. "\t" .. m end
  table.sort(lines)
  local ok, err = pcall(writeText, SEARCHED_FILE, table.concat(lines, "\n") .. (#lines > 0 and "\n" or ""))
  -- (not written: still to save, at the next pass's end or Get covers)
  if ok then dl.searchedDirty = false else log("roms: covers: searched.txt: " .. tostring(err)) end
end

-- Get covers asked again for a system's games (names not found before are tried again): its
-- idle search is not over (a retry that fails is for the idle search to find again).
local function forgetSearched(k)
  local done = loadSearched()
  if done[k] then done[k] = nil; dl.searchedDirty = true end
  if dl.pass then dl.pass.found[k] = true end
end

local function endPass(p)
  dl.pass = nil
  local marks, done, changed = p.marks, loadSearched(), false
  for k, m in pairs(marks) do
    if not p.skip[k] and not p.found[k] and done[k] ~= m then done[k] = m; changed = true end
  end
  if changed then dl.searchedDirty = true end
  saveSearched()
end

local function nextIdle()
  local list = st.allRoms or {}
  local p = dl.pass
  -- a pass starts, or starts again: another list, or this one changed (a title hidden or shown)
  if not p or p.list ~= list or p.n ~= #list or p.gen ~= st.listsGen then
    p = { list = list, n = #list, gen = st.listsGen, mi = 1, acc = {}, found = {} }
    dl.pass, dl.idleIdx = p, 1
  end
  if not p.marks then return markSome(p) and false end -- (the marks first, a frame at a time)
  local misses = loadMisses()
  local looked, passed, skip = 0, 0, p.skip
  while looked < 24 do
    local it = list[dl.idleIdx]
    if not it then endPass(p); return nil end
    dl.idleIdx = dl.idleIdx + 1
    local k = it.rom and it.rom.system
    if k and skip[k] then
      passed = passed + 1 -- (a searched system's ROMs: ~15 us each on the Vita, a few hundred a frame)
      if passed >= 400 then return false end
    elseif k then
      looked = looked + 1
      if dl.queued[it.id] then p.found[k] = true
      elseif not misses[missKey(it)] then
        -- a cover folder not listed yet: listed on its own in this step (200-500 ms each on the
        -- Vita; ours and RetroFlow's in one step were twice that), this ROM looked at in the next
        if it.romCover == nil and THUMBS[k] and not (ctx.titles.coverPath and ctx.titles.coverPath(it.id)) then
          for _, d in ipairs(coverDirs(k) or {}) do
            if listable(d) then
              coverSet(d)
              dl.idleIdx = dl.idleIdx - 1
              return false
            end
          end
        end
        if wantsCover(it, true) then p.found[k] = true; return it end
      end
    end
  end
  return false
end

local function idleNow()
  local n = now_ms()
  return coversAuto() and (st.screen == "home" or st.screen == "library") and not st.overlay
    and n - (st.lastInputAt or 0) >= IDLE_INPUT_MS and n - dl.bootAt >= IDLE_BOOT_MS and n >= dl.idleAt
end

-- Every frame (index.lua's update): end the download in the slot, then start the next while the
-- slot is free, never on the Homebrew screen, the splash or during a launch.
local function updateCovers()
  pollDownload()
  if dl.job or st.launching or st.screen == "store" or st.screen == "splash" or not slotFree() then return end
  local t = dl.nextTry
  if t then
    dl.nextTry = nil
    if not begin(t.it, t.cands, t.i, t.link, t.hops) then giveUp("refused") end
    return
  end
  local it = table.remove(dl.queue, 1)
  if it then
    dl.queued[it.id] = nil
    if not wantsCover(it) then return finishBatch() end -- it got one meanwhile
    if not online(false) then return giveUp("no network") end
    local c = candidates(it)
    if #c == 0 then -- every name too long for a URL
      if dl.batch then dl.batch.missing = dl.batch.missing + 1 end
      return finishBatch()
    end
    if not begin(it, c, 1) then giveUp("refused") end
    return
  end
  if not idleNow() or U.frameBusy() then return end
  it = nextIdle()
  if it == false then return end
  if not it then dl.idleAt = now_ms() + PAUSE_MS; dl.idleIdx = 1; return end
  if not online(true) then dl.idleIdx = dl.idleIdx - 1; dl.idleAt = now_ms() + 30000; return end
  dl.idleAt = now_ms() + IDLE_GAP_MS
  local c = candidates(it)
  if #c > 0 and not begin(it, c, 1) then dl.idleAt = now_ms() + PAUSE_MS end
end

-- Get covers: every game of a system (key; nil: every system) with no cover, `first` (a ROM)
-- first. Names not found before are tried again.
local function getCovers(key, first)
  local list = {}
  if first and wantsCover(first) then list[1] = first end
  for _, it in ipairs(st.allRoms or {}) do
    if it ~= first and (not key or it.rom.system == key) and wantsCover(it, true) then list[#list + 1] = it end
  end
  local s = key and BY_KEY[key]
  if #list == 0 then
    ctx.ui.toast(s and string.format(L.romCoversNone, s.short) or L.romCoversNoneAll, 2500)
    return
  end
  if not online(false) then ctx.ui.toast(L.romCoversNoNet, 3000); return end
  local misses = loadMisses()
  local b = dl.batch or { found = 0, missing = 0, failed = 0 }
  dl.batch = b
  local n = 0
  for _, it in ipairs(list) do
    if not dl.queued[it.id] then
      dl.queued[it.id] = true
      dl.queue[#dl.queue + 1] = it
      n = n + 1
      if misses[missKey(it)] then misses[missKey(it)] = nil; dl.missDirty = true end
      forgetSearched(it.rom.system)
    end
  end
  saveSearched()
  dl.fails, dl.idleAt = 0, 0
  log(string.format("roms: covers: %d queued (%s)", n, key or "all"))
  ctx.ui.toast(s and string.format(L.romCoversStart, #list, s.short) or string.format(L.romCoversStartAll, #list), 2500)
end

local function coversBusy() return dl.job ~= nil end

---------------------------------------------------------------- choosing the emulator (Options, Settings)

local function fit(s) return U.fitText(U.F.label, s, 250) end

-- Every choice for a system: { value = "emu[:core]", text }
local function choicesOf(s)
  local out = {}
  for _, emu in ipairs(s.emus) do
    local mark = installedTid(emu) and "" or (" " .. L.romNotInstalled)
    if EMULATORS[emu].cores then
      for _, core in ipairs(s[emu] or {}) do
        out[#out + 1] = { value = emu .. ":" .. core, text = choiceText(emu, core) .. mark }
      end
    else
      out[#out + 1] = { value = emu, text = choiceText(emu) .. mark }
    end
  end
  return out
end

-- A list panel of choices. cur: the value chosen now ("" for the first row); first: the first
-- row's text; set(value or nil); back: where Back goes.
local function openChoices(item, first, cur, values, set, back)
  local items = { { text = fit(first), fn = function() set(nil); back() end } }
  local sel = 1
  for _, v in ipairs(values) do
    items[#items + 1] = { text = fit(v.text), fn = function() set(v.value); back() end }
    if v.value == cur then sel = #items end
  end
  ctx.overlays.openList({ item = item, items = items, sel = sel, back = back })
end

local systemsPanel -- below

-- Settings > Retro emulators > a system.
local function openSystemChoice(s, item)
  local c = loadChoices()
  local emu, core = autoChoice(s)
  openChoices(item, string.format(L.romAuto, choiceText(emu, core)), c.sys[s.key] or "", choicesOf(s),
    function(v) c.sys[s.key] = v; saveChoices() end,
    function() systemsPanel(s.key) end)
end

-- Settings > Retro emulators: every system that has games (all of them when none has).
systemsPanel = function(selKey)
  local list = systems()
  if #list == 0 then for _, s in ipairs(SYSTEMS) do list[#list + 1] = { key = s.key } end end
  local item = { id = "RETRO", lib = true, title = L.romEmulators, version = "", meta = L.settings }
  local items, sel = {}, 1
  for _, x in ipairs(list) do
    local s = BY_KEY[x.key]
    local c = loadChoices().sys[s.key]
    local emu, core = splitChoice(s, c)
    local what = emu and choiceText(emu, core) or L.romAutoShort
    items[#items + 1] = { text = fit(s.short .. "  ·  " .. what), fn = function() openSystemChoice(s, item) end }
    if s.key == selKey then sel = #items end
  end
  -- covers: get them all now; get them while idle (on / off)
  items[#items + 1] = { text = fit(L.romCoversAll), fn = function() ctx.overlays.close(); getCovers(nil) end }
  items[#items + 1] = { text = fit(string.format(L.romCoversIdle, coversAuto() and L.on or L.off)), fn = function()
    loadChoices().opt.covers = (not coversAuto()) and "on" or "off"
    if coversAuto() then dl.idleAt, dl.idleIdx, dl.pass = 0, 1, nil end
    saveChoices()
    systemsPanel("_idle")
  end }
  if selKey == "_idle" then sel = #items end
  ctx.overlays.openList({ item = item, items = items, sel = sel, back = function() ctx.settings.open("roms") end })
end

local function openSettings() systemsPanel(nil) end

---------------------------------------------------------------- controls guide

-- Atari ST games that stop at the GEM desktop (no boot sector or AUTO program): the program to
-- open, by file name without its extension (app0:/st_desktop.txt, from tools/st_boot_check.py).
local function stProgram(it)
  local r = it and it.rom
  if not r or r.system ~= "atarist" then return nil end
  if not state.stDesk then
    state.stDesk = {}
    for line in (readSmallText("app0:/st_desktop.txt", 65536) or ""):gmatch("[^\r\n]+") do
      local f, prog = line:match("^([^#\t][^\t]*)\t(.+)$")
      if f then state.stDesk[f:lower()] = prog end
    end
  end
  return state.stDesk[((r.file or ""):gsub("%.[^%.]+$", "")):lower()]
end

-- The controls panel's rows for RetroArch's cores whose buttons are not the console's own (the
-- computers: their mouse and keyboard), as set up here (PUAE.opt: L/R are the mouse buttons).
local CONTROLS = {
  hatari = { { "ctlDpad", "ctlJoystick" }, { "ctlLStick", "ctlStMouse" }, { "ctlCross", "ctlFireClick" },
             { "ctlSelect", "ctlStToggle" }, { "ctlTriangle", "ctlKeyboard" }, { "ctlR", "ctlKeyPage" },
             { "ctlL", "ctlStatus" } },
  puae = { { "ctlDpad", "ctlJoystick" }, { "ctlCross", "ctlFire" }, { "ctlSticks", "ctlMouse" },
           { "ctlLR", "ctlClicks" }, { "ctlTriangle", "ctlSpace" }, { "ctlSelect", "ctlKeyboard" } },
}

-- Emu4Vita++'s buttons for a core, as its config.ini has them (ux0:data/EMU4VITAPLUS/<core's
-- folder>/config.ini, written once the core has run): per Vita button the game's button it gives
-- ([SCE_CTRL_CROSS] retro00 = 0, turbo = true) named as the core names it ([INPUT_DESC] 0 = B).
-- The hotkeys there are left out: they are held with PS, and with Return to Launcher's PS menu on,
-- PS opens that menu (Resume game, Quit game) before Emu4Vita++ sees it. Kept per core for the session; nil when
-- there is no config yet.
local E4V_DATA = "ux0:data/EMU4VITAPLUS"
local E4V_BUTTONS = { { "SCE_CTRL_CROSS", "ctlCross" }, { "SCE_CTRL_CIRCLE", "ctlCircle" },
                      { "SCE_CTRL_SQUARE", "ctlSquare" }, { "SCE_CTRL_TRIANGLE", "ctlTriangle" },
                      { "SCE_CTRL_L1", "ctlL" }, { "SCE_CTRL_R1", "ctlR" },
                      { "SCE_CTRL_SELECT", "ctlSelect" }, { "SCE_CTRL_START", "ctlStart" } }
local e4vRows = {}
local function e4vButtons(core)
  if not core then return nil end
  local known = e4vRows[core]
  if known ~= nil then return known or nil end
  e4vRows[core] = false
  local want = core:lower():gsub("[^%w]", "")
  local dir
  for _, e in pairs(listDir(E4V_DATA) or {}) do
    if type(e) == "table" and e.directory and type(e.name) == "string" and e.name:lower():gsub("[^%w]", "") == want then
      dir = E4V_DATA .. "/" .. e.name
    end
  end
  local text = dir and readSmallText(dir .. "/config.ini", 64 * 1024)
  if not text then return nil end
  local secs, cur = {}, nil
  for line in text:gmatch("[^\r\n]+") do
    local name = line:match("^%s*%[([%w_]+)%]%s*$")
    if name then cur = {}; secs[name] = cur
    elseif cur then
      local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
      if k then cur[k] = v end
    end
  end
  local desc, rows = secs.INPUT_DESC or {}, {}
  for _, b in ipairs(E4V_BUTTONS) do
    local sec = secs[b[1]]
    local what = sec and sec.retro00 and desc[sec.retro00]
    if what and what ~= "" then
      if sec.turbo == "true" and not what:lower():find("turbo", 1, true) then what = string.format(L.ctlTurbo, what) end
      rows[#rows + 1] = { L[b[2]], what }
    end
  end
  e4vRows[core] = rows
  return rows
end

-- The rows (label, what it does) for this game, nil when there is no guide (the standalone
-- emulators: their own menus say).
local function controlsFor(it)
  local s = it and it.rom and BY_KEY[it.rom.system]
  if not s then return nil end
  local emu, core = choiceFor(it)
  if emu == "e4v" then
    local rows = {}
    local buttons = e4vButtons(core)
    for _, r in ipairs(buttons or {}) do rows[#rows + 1] = r end
    if not buttons then rows[#rows + 1] = { L.ctlButtons, L.ctlE4vUnknown } end
    rows[#rows + 1] = { L.ctlPs, L.ctlE4vPs }
    return rows, choiceText(emu, core)
  end
  if emu ~= "ra" then return nil end
  local rows = {}
  for _, r in ipairs(CONTROLS[core or ""] or {}) do rows[#rows + 1] = { L[r[1]], L[r[2]] } end
  rows[#rows + 1] = { L.ctlMenuKeys, CONTROLS[core or ""] and L.ctlMenuDisks or L.ctlMenu }
  local prog = stProgram(it)
  if prog then rows[#rows + 1] = { L.ctlDesktop, string.format(L.ctlOpenProg, prog) } end
  return rows, choiceText(emu, core)
end

-- Options on a ROM: Emulator (this game's choice).
-- The Options row: "Emulator: Emu4Vita++ mGBA", "Emulator: Auto (RetroArch gpSP)".
local function optionLabel(it)
  local emu, core, from = choiceFor(it)
  local what = choiceText(emu, core):gsub(" · ", " ")
  if from == "auto" then what = string.format(L.romAuto, what) end
  return fit(string.format(L.romEmulatorIs, what))
end

ctx.overlays.addOptions(function(it, add)
  if not it.rom then return end
  local s = BY_KEY[it.rom.system]
  if not s then return end
  local okL, label = pcall(optionLabel, it)
  if not okL then label = L.romEmulator end
  add(label, function()
    local c = loadChoices()
    local sysEmu, sysCore = splitChoice(s, c.sys[s.key])
    if not sysEmu then sysEmu, sysCore = autoChoice(s) end
    openChoices(it, string.format(L.romSystemDefault, choiceText(sysEmu, sysCore)), c.game[it.id] or "", choicesOf(s),
      function(v) c.game[it.id] = v; saveChoices() end,
      function()
        local okB, again = pcall(optionLabel, it)
        ctx.overlays.openOptions(it, okB and again or label)
      end)
  end)
  local okC, rows, who = pcall(controlsFor, it)
  if okC and rows then add(L.ctlTitle, function() ctx.overlays.openRows(it, rows, who) end) end
  if THUMBS[s.key] then
    add(fit(string.format(L.romGetCovers, s.short)), function() ctx.overlays.close(); getCovers(s.key, it) end)
  end
end)

---------------------------------------------------------------- the rest

-- The cover folders of the systems with ROMs, listed ahead (coverSet), one a step while the user
-- is idle on Home or the library, once the folder check is over: a ROM's cover looked up with its
-- folder not listed was up to four file checks in a folder of thousands (~80 ms on the Vita, an
-- icon at a time as the library scrolled: a stutter per tile); listed, a lookup is a table read.
-- (Searched systems never had their folders listed: the idle search skips them.) A system with
-- more than VERIFY_BIG ROMs (its folder likely as big: a listing of ~300 ms) waits for the longer
-- pause the folder check waits for, as a press during it could be missed.
-- A cover put in a listed folder by hand (FTP) while PVITA runs shows after Rebuild cache or the
-- next start: looking each ROM without a cover up on the card again would bring the ~80 ms back.
local WARM_IDLE_MS, WARM_GAP_MS = 2500, 1000
local function warmCoverStep()
  if state.coversWarm or state.verify or st.launching or st.overlay then return end
  if st.screen ~= "home" and st.screen ~= "library" then return end
  local n = now_ms()
  if n < (state.warmAt or 0) or n - (st.lastInputAt or 0) < WARM_IDLE_MS or U.frameBusy() then return end
  -- (a folder another part listed this frame already: 200-500 ms each, one a frame)
  if st.frame and state.listedFrame == st.frame then return end
  local retryAt -- a folder whose listing failed: tried again a minute on, warm only after that
  for _, s in ipairs(SYSTEMS) do
    if (state.counts and state.counts[s.key] or 0) > 0 then
      for _, d in ipairs(coverDirs(s.key) or {}) do
        if listable(d) then
          if state.counts[s.key] > VERIFY_BIG and n - (st.lastInputAt or 0) < VERIFY_BIG_IDLE_MS then return end
          local set = coverSet(d)
          local took = now_ms() - n
          state.warmMs, state.warmN = (state.warmMs or 0) + took, (state.warmN or 0) + 1
          state.warmAt = now_ms() + WARM_GAP_MS
          if took >= 100 then log(string.format("roms: cover folder %s listed ahead in %d ms", d, took)) end
          return set
        elseif state.coverSets[d] == nil then
          local at = (state.listFailAt[d] or n) + LIST_RETRY_MS
          if not retryAt or at < retryAt then retryAt = at end
        end
      end
    end
  end
  if retryAt then state.warmAt = retryAt; return end
  state.coversWarm = true
  log(string.format("roms: cover folders listed ahead: %d in %d ms", state.warmN or 0, state.warmMs or 0))
end

local function update()
  if state.verify then
    local okV, errV = pcall(verifyStep)
    if not okV then state.verify = nil; log("roms: checking the folders: " .. tostring(errV)) end
  else
    local okW, errW = pcall(warmCoverStep)
    if not okW then state.coversWarm = true; log("roms: cover folders: " .. tostring(errW)) end
  end
  local t0 = now_ms()
  local ok, err = pcall(updateCovers)
  local took = now_ms() - t0
  if took >= 100 then
    log(string.format("roms: covers step took %d ms (idle search at %d of %d)", took, dl.idleIdx, #(st.allRoms or {})))
  end
  if not ok then
    log("roms: covers: " .. tostring(err))
    dl.queue, dl.queued, dl.nextTry, dl.batch, dl.idleAt = {}, {}, nil, nil, now_ms() + PAUSE_MS
  end
end

-- Rebuild cache (cache.txt itself is in util.CACHE_FILES): look for covers and settings again.
-- A download in the slot ends as usual (quickmenu refuses a rebuild while busy() anyway).
local function reset()
  state.coverSets, state.coverDirs, state.choices, rf = {}, {}, nil, nil
  state.listFailAt, state.warmAt = {}, nil
  state.coversWarm, state.warmN, state.warmMs = nil, nil, nil -- (listed ahead again)
  e4vRows = {}
  -- the items are kept through the next scan (itemFor): titles.releaseIcons left them the blank
  -- icon, which iconOf would show for good; without one they are read again when drawn
  local blank = U.IMG.noicon
  for _, it in pairs(state.items) do
    it.romCover = nil
    if it.icon == blank then it.icon, it.iconShared = nil, nil end
  end
  dl.misses, dl.missDirty, dl.idleIdx, dl.searched, dl.pass = nil, false, 1, {}, nil
  dl.searchedDirty = true
  saveSearched()
end

st.allRoms = st.allRoms or {}

-- Games of a system as shown (hidden ones are out of st.allRoms: titles.peelHidden), counted again
-- when the list changes (a join, a title hidden or shown again), not every frame.
local shown = { list = nil, n = -1, counts = {} }
local function shownCount(key)
  local list = st.allRoms or {}
  if shown.list ~= list or shown.n ~= #list then
    local c = {}
    for _, it in ipairs(list) do
      local k = it.rom and it.rom.system
      if k then c[k] = (c[k] or 0) + 1 end
    end
    shown.list, shown.n, shown.counts = list, #list, c
  end
  return shown.counts[key] or 0
end

local function idFor(key, rel) return "R_" .. hash(key .. "/" .. rel:lower()) end

return {
  SYSTEMS = SYSTEMS, EMULATORS = EMULATORS, join = join, update = update, checking = function() return state.verify ~= nil end, reset = reset,
  verifyState = function() return state.verify end, -- (tests)
  items = function() return st.allRoms end, systems = systems, system = function(key) return BY_KEY[key] end,
  stProgram = stProgram, controlsFor = controlsFor,
  systemIcon = systemIcon, sharedIcon = sharedIcon, isEmulator = isEmulator, iconSource = iconSource, backgroundPath = backgroundPath,
  canLaunch = canLaunch, launchTarget = launchTarget, choiceFor = choiceFor,
  uriFor = function(it, emu, core) return uriFor(it, emu, core) end,
  openSettings = openSettings, cleanName = cleanName, idFor = idFor, count = shownCount,
  busy = coversBusy, getCovers = getCovers, shownSize = shownSize,
}

end
