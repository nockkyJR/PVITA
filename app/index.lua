-- PVITA (formerly Vita Home): a home launcher for PS Vita in the layout of a modern console home screen.
-- Runs on Lua Player Plus Vita (eboot_unsafe.bin): needs unsafe access to read ur0:appmeta.
--
-- Layout numbers come from mockup/index.html (960 x 544).
--
-- This file boots, runs the main loop and shows the error screen. The rest is in modules, each
-- loaded once with dofile("app0:/<name>.lua")(ctx) and kept as ctx.<name>:
--   util        clock, colours, easing, files, log, fonts, text, images
--   strings     UI text (en, ms); ctx.L is the current language
--   settings    settings values (S), the Settings panel
--   ui          touch targets, toast, status bar, tabs, hints, battery warning
--   titles      app scan, games/apps, recently played, favourites, icon loading
--   background  game art behind the screens (async loads, cache, cross-fade)
--   home        home row and hero
--   library     Game Library grid
--   overlays    Options and Information panels, the overlay plumbing
--   splash      boot splash, welcome, launch screen and launching
--   input       pad and touch input
--   psp         PSP games: ABM bubbles, ISO/CSO/EBOOT files, launching them (Settings > PSP games)
--   roms        retro games (ROMs) through installed emulators; loaded only when app0:/roms.lua is there
--   quickmenu   the START quick menu (recent, battery and storage, Vita apps, power) and Rebuild cache
--   wifi        Wi-Fi through our own plugin (app0:/plugins/vhwifi.suprx)
--   downloads   the Vita's download queue (what PKGj queues in LiveArea), read for the status bar
--               and the quick menu
--   custom      Options > Customise: a title's own name, icon and background art
--   categories  the user's own categories (Options > Categories, Settings > Categories)
--   agent       agent mode for tests over Wi-Fi: agent_state.txt, agent_cmd.txt (off unless agent_mode)
-- store.lua (Homebrew) gets its own ctx, built in HB.open below.
--
-- The main loop runs each frame's input and update, and its drawing, under pcall: an error is
-- logged with its traceback, panels close, a launch in progress is dropped and Home comes back
-- with a toast. Only a third error within 10 s shows the error screen, whose START starts PVITA
-- again (never LiveArea, unless the Vita refuses).
--
-- Shared state that changes lives in ctx.st (and in tables the modules export, like
-- home.sel or library.lib): read it through those tables, never copy it into a local.

local VERSION = "0.5.0"
local APP_ID = "VHOM00001"
local DATA_DIR = "ux0:data/VitaHome"

local W, H = 960, 544

local st = {
  screen = "splash",              -- "splash", "home", "library" or "store"
  tab = "games",                  -- home row tab: "games" or "apps"
  overlay = nil,                  -- the open panel (overlays.lua)
  launching = nil,                -- the title being started (splash.lua)
  userName = "",
  allGames = {}, allApps = {},     -- everything installed (titles.scanApps)
  allRoms = {},                    -- ROMs (roms.lua's join fills it; a list of its own)
  frame = 0,                       -- frames run (titles.iconOf stamps it.iconUse with it)
  homeGames = {}, homePorts = {}, homePsp = {}, homePs1 = {}, homeEmu = {}, homeApps = {}, homeFavs = {}, homeRecent = {}, -- what the home rows show (home.rebuild)
  lastInputAt = 0, iconIdleFrom = 0,
  ENTER = SCE_CTRL_CROSS, BACK = SCE_CTRL_CIRCLE,
}

-- Homebrew screen (app/store.lua, loaded the first time it opens).
local HB = { item = { id = "HOMEBREW", lib = true, store = true, title = "Homebrew", version = "" },
             mod = nil, installed = {} }

local ctx = { VERSION = VERSION, APP_ID = APP_ID, DATA_DIR = DATA_DIR, W = W, H = H, st = st, HB = HB }

-- The PC simulator (tools/vita_sim.py) looks inside through its __sim table; the Vita has none.
local simHook = rawget(_G, "__sim")
if type(simHook) == "table" then simHook.ctx = ctx end

-- Load order matters only for the locals a module takes from earlier ones when it loads.
local MODULES = { "util", "strings", "settings", "ui", "titles", "background", "home", "library",
                  "overlays", "splash", "input",
                  -- [psp] module: add below this line
                  "psp",
                  "roms",          -- only when app0:/roms.lua is there (loadModules)

                  -- [quick] module: add below this line
                  "quickmenu",
                  "wifi",
                  "downloads",
                  "custom",
                  "categories",
                  "agent",         -- agent mode for tests over Wi-Fi (off unless agent_mode is there)

                }

-- The modules as LuaJIT bytecode, all in one file (BC_FILE), made from their source the first time:
-- compiling the source was ~520 ms of the boot before the first frame, and reading a file a module
-- ~3 ms more each. BC_FILE: a line "PVITA bytecode 1", a line a module ("name<TAB>key<TAB>bytes"),
-- an empty line, then their bytecode one after another. A module's key is its source's (the
-- version, the file's size and time, from one System.statFile); a key that does not match, or
-- bytecode that does not load, means the source again, and the file is written again after the
-- modules loaded. Rebuild cache deletes it (util.CACHE_FILES).
local BC_DIR = DATA_DIR .. "/bytecode"
local BC_FILE = BC_DIR .. "/modules.bc"
local BC_HEAD = "PVITA bytecode 1"
local bc = nil -- name -> { key =, code = } as read, and what this start loaded (bc.made: how many new)

local function rawRead(path)
  if not System.doesFileExist(path) then return nil end
  local opened, h = pcall(System.openFile, path, FREAD)
  if not opened or type(h) ~= "number" or h < 0 then return nil end
  local ok, s = pcall(function()
    local size = System.sizeFile(h)
    local got = size > 0 and System.readFile(h, size) or ""
    if type(got) == "string" and #got == size then return got end
  end)
  pcall(System.closeFile, h) -- (closed whatever happened in the read)
  return ok and s or nil
end

local function readBundle()
  local out = { made = 0, mods = {} }
  local s = rawRead(BC_FILE)
  if not s or s:sub(1, #BC_HEAD + 1) ~= BC_HEAD .. "\n" then return out end
  local at, list = #BC_HEAD + 2, {}
  while true do
    local nl = s:find("\n", at, true)
    if not nl then return out end
    local line = s:sub(at, nl - 1)
    at = nl + 1
    if line == "" then break end
    local name, key, n = line:match("^([%w_]+)\t([^\t]+)\t(%d+)$")
    if not name then return out end
    list[#list + 1] = { name = name, key = key, n = tonumber(n) }
  end
  for _, e in ipairs(list) do
    local code = s:sub(at, at + e.n - 1)
    if #code ~= e.n then return { made = 0, mods = {} } end
    out.mods[e.name] = { key = e.key, code = code }
    at = at + e.n
  end
  return out
end

local function sourceKey(path)
  if not System.statFile then return nil end
  local ok, s = pcall(System.statFile, path)
  if not ok or type(s) ~= "table" or not tonumber(s.size) then return nil end
  local d = type(s.mod_time) == "table" and s.mod_time or {}
  return string.format("%s %d %d.%d.%d.%d.%d.%d", VERSION, tonumber(s.size), tonumber(d.year) or 0,
    tonumber(d.month) or 0, tonumber(d.day) or 0, tonumber(d.hour) or 0, tonumber(d.minute) or 0, tonumber(d.second) or 0)
end

local function loadModule(name)
  local path = "app0:/" .. name .. ".lua"
  if not (string.dump and loadstring) then return dofile(path) end
  if not bc then bc = readBundle() end
  local key = sourceKey(path)
  local had = bc.mods[name]
  if key and had and had.key == key then
    local f = loadstring(had.code)
    if f then had.used = true; return f() end
    bc.note = (bc.note or "") .. " " .. name .. " did not load;"
  end
  local src = rawRead(path)
  local f = src and loadstring(src, "@" .. path)
  if not f then return dofile(path) end -- (its error, as before)
  if key then
    local ok, code = pcall(string.dump, f)
    if ok then bc.mods[name], bc.made = { key = key, code = code, used = true }, bc.made + 1 end
  end
  return f()
end

-- After the modules loaded: BC_FILE written again when a module was made from its source (only
-- the modules this start loaded are kept).
local function saveBundle(U)
  if not bc or bc.made == 0 then return end
  local names, head, codes = {}, { BC_HEAD }, {}
  for name, m in pairs(bc.mods) do if m.used then names[#names + 1] = name end end
  table.sort(names)
  for _, name in ipairs(names) do
    local m = bc.mods[name]
    head[#head + 1] = name .. "\t" .. m.key .. "\t" .. #m.code
    codes[#codes + 1] = m.code
  end
  local ok, err = pcall(function()
    if not System.doesDirExist(BC_DIR) then System.createDirectory(BC_DIR) end
    U.writeText(BC_FILE, table.concat(head, "\n") .. "\n\n" .. table.concat(codes))
  end)
  if not ok then U.log("bytecode: not kept: " .. tostring(err)); return end
  for _, name in ipairs(names) do -- (a file a module, as 0.4.2 kept them at first)
    local old = BC_DIR .. "/" .. name .. ".bc"
    if System.doesFileExist(old) then pcall(System.deleteFile, old) end
  end
end

local moduleTimes -- "name ms, ...": logged after the boot line (what the boot spends before settings)
local function loadModules()
  local took = {}
  for _, name in ipairs(MODULES) do
    if name ~= "roms" or System.doesFileExist("app0:/roms.lua") then
      local t = ctx.util and ctx.util.now_ms()
      ctx[name] = loadModule(name)(ctx)
      if name == "util" then
        table.insert(ctx.util.CACHE_FILES, { dir = BC_DIR, names = { "^%a+%.bc$", "^%a+%.bc%.tmp$", "^%a+%.bc%.bak$" } })
      end
      if name == "strings" then ctx.L = ctx.strings.L end
      if t then took[#took + 1] = name .. " " .. (ctx.util.now_ms() - t) end
    end
  end
  local made = bc and bc.made or 0
  moduleTimes = table.concat(took, ", ") .. (made > 0 and string.format(" (%d made as bytecode)", made) or "")
    .. (bc and bc.note and (";" .. bc.note) or "")
  saveBundle(ctx.util)
  bc = nil
end

---------------------------------------------------------------- Homebrew screen (app/store.lua)

function HB.tile(it)
  if (it.catKey or it.folder) and ctx.categories then return ctx.categories.folderIcon() end -- (categories.lua)
  if it.sys and ctx.roms and ctx.roms.systemIcon then return ctx.roms.systemIcon(it.sys) end
  local U = ctx.util
  if not it.store then return U.IMG.library end
  if not HB.tex then HB.tex = U.prepareIcon(U.IMG.homebrew) end
  return HB.tex
end

-- An app the Homebrew screen just installed: add it, or refresh it, without a full rescan
-- (that would drop every icon already loaded). info (optional): { group = "games" | "apps" },
-- from the store's catalogue category; it goes into classes.txt if the ID has no line there yet.
function HB.onInstalled(id, info)
  local titles = ctx.titles
  local group = type(info) == "table" and info.group or nil
  if (group == "games" or group == "apps") and not titles.getClass(id) then titles.setClass(id, group) end
  titles.addOrRefresh(id)
  titles.listsChanged()
  ctx.util.log("store: installed " .. id .. (group and " (" .. group .. ")" or ""))
end

function HB.launchTitle(id)
  local it = ctx.titles.find(id)
  if it then ctx.splash.launch(it); return true end
  return false
end

-- focus (optional): a title ID; its page in the Homebrew screen opens (once the catalogue has it).
function HB.open(focus)
  if st.launching then return end
  local U, ui = ctx.util, ctx.ui
  if not HB.mod then
    local ok, mod = pcall(function()
      return dofile("app0:/store.lua")({
        W = W, H = H, F = U.F, IMG = U.IMG, DATA_DIR = DATA_DIR, WHITE = U.WHITE, DARK = U.DARK,
        text = U.text, textWidth = U.textWidth, textCentered = U.textCentered, fitText = U.fitText,
        wrapText = U.wrapText, cleanTitle = U.cleanTitle, white = U.white, withAlpha = U.withAlpha,
        clamp = U.clamp, easeOut = U.easeOut, approach = U.approach, now_ms = U.now_ms,
        hit = ui.hit, log = U.log, toast = ui.toast, readText = U.readText, writeText = U.writeText,
        exists = U.exists, loadImage = U.loadImage, prepareIcon = U.prepareIcon, drawIcon = U.drawIcon,
        recoverFile = U.recoverFile, fileSize = U.fileSize,
        -- touch: the shared finger state (input.lua); setInputBlocked(on): ignore pad and touch
        -- (the system keyboard already does this by itself), then wait for everything released
        touch = ctx.input.touch, inputBlocked = function() return ctx.input.isBlocked() end,
        getClass = function(id) return ctx.titles.getClass(id) end,
        setClass = function(id, group) ctx.titles.setClass(id, group) end,
        setInputBlocked = function(on) ctx.input.setBlocked(on, "store") end,
        drawHints = ui.drawHints, drawStatus = ui.drawStatus, drawTabs = ui.drawTabs,
        enterGlyph = ui.enterGlyph, backGlyph = ui.backGlyph, openSettings = function() ctx.settings.open() end,
        lang = function() return ctx.settings.S.lang end,
        isInstalled = function(id) return HB.installed[id] == true end,
        asyncIdle = function() return ctx.background.asyncIdle() and not (ctx.roms and ctx.roms.busy and ctx.roms.busy())
          and not ctx.titles.iconBusy() end,
        onInstalled = HB.onInstalled, launchTitle = HB.launchTitle,
        close = function() st.screen = "home"; ctx.home.enter() end,
      })
    end)
    if not ok or type(mod) ~= "table" then
      U.log("store: " .. tostring(mod))
      ui.toast(ctx.L.launchFailed)
      return
    end
    HB.mod = mod
  end
  st.screen = "store"
  HB.mod.open(type(focus) == "string" and focus or nil)
end

---------------------------------------------------------------- update loop

-- Once a minute: Lua memory and the icons held, so a long session shows any growth in the log.
local memNext = 0
-- The main loop adds each frame's work (update and draw, before the flip that waits for the
-- screen) to perf: logMemory reports the average and the share of the minute it took.
local perf = { work = 0, frames = 0, from = nil,
  -- the work split (os.clock seconds): update (input and updates), draw (initBlend and the drawing),
  -- finish (termBlend: the GPU finishing), wait (the vblank waits and the flip); the longest work
  -- (update to finish) and the frames whose work was over 50 and 100 ms; all over the minute, logged as "perf:" after "mem:"
  upd = 0, draw = 0, fin = 0, wait = 0, long = 0, over50 = 0, over100 = 0, clock0 = nil, drawn = 0,
  slowLogged = 0, -- (at most 10 "slow pass" lines a minute)
  parts = {} } -- the timed parts of the passes (os.clock seconds), over the minute: the biggest are logged
local cpuClock = os and os.clock or function() return 0 end
local SLOW_PASS = 0.1 -- s: a pass this long is logged with the part it spent its time in
local function logMemory()
  local now = ctx.util.now_ms()
  if now < memNext then return end
  memNext = now + 60000
  local busy = ""
  if perf.from and perf.frames > 0 then
    local wall = math.max(1, now - perf.from)
    busy = string.format(", %d frames, work %.1f ms a frame (%d%% busy), cpu %s MHz", perf.frames,
      perf.work * 1000 / perf.frames, math.floor(perf.work * 100000 / wall + 0.5),
      tostring(System.getCpuSpeed and System.getCpuSpeed() or "?"))
  end
  local split
  if perf.from and perf.frames > 0 then
    local n, wall, c = perf.frames, math.max(1, now - perf.from), cpuClock()
    local ms = function(v) return v * 1000 / n end
    -- clock: how much of the minute os.clock saw (near 100%: it counts waits too, so "work" includes
    -- the GPU finishing; far below: it is CPU time only)
    split = string.format("perf: %d drawn; update %.1f, draw %.1f, finish %.1f, wait %.1f ms a pass; longest %d ms, "
      .. "%d over 50 ms, %d over 100 ms; clock %d%% of the minute", perf.drawn, ms(perf.upd), ms(perf.draw), ms(perf.fin),
      ms(perf.wait), math.floor(perf.long * 1000 + 0.5), perf.over50, perf.over100,
      perf.clock0 and math.floor((c - perf.clock0) * 100000 / wall + 0.5) or -1)
  end
  -- the parts that took the most of the minute, as ms a pass ("parts: home 1.2, icons 0.4, ...")
  local partsLine
  if split then
    local names, n = {}, perf.frames
    for name in pairs(perf.parts) do names[#names + 1] = name end
    table.sort(names, function(x, y) return perf.parts[x] > perf.parts[y] end)
    local out = {}
    for i = 1, math.min(5, #names) do
      out[i] = string.format("%s %.2f", names[i], perf.parts[names[i]] * 1000 / n)
    end
    if #out > 0 then partsLine = "parts (ms a pass): " .. table.concat(out, ", ") end
  end
  for name in pairs(perf.parts) do perf.parts[name] = 0 end
  perf.work, perf.frames, perf.from = 0, 0, now
  perf.upd, perf.draw, perf.fin, perf.wait, perf.long, perf.over50, perf.over100, perf.drawn = 0, 0, 0, 0, 0, 0, 0, 0
  perf.slowLogged = 0
  perf.clock0 = cpuClock()
  -- one write for the minute's lines (each util.log opens, writes and closes the log on the card)
  local lines = string.format("mem: lua %d KB, icons %d, screen %s%s", math.floor(collectgarbage("count")),
    ctx.titles.liveIcons and ctx.titles.liveIcons() or -1, tostring(st.screen), busy)
  if split then lines = lines .. "\n" .. split end
  if partsLine then lines = lines .. "\n" .. partsLine end
  ctx.util.log(lines)
end

-- A pass's parts (os.clock seconds), for the "slow pass" log line: which part a pass over
-- SLOW_PASS took its time in.
local part = {}
local function timed(name, fn, a)
  local c = cpuClock()
  fn(a)
  part[name] = (part[name] or 0) + (cpuClock() - c)
end

local function update(dt)
  local k = dt / 1000
  -- when this pass began: background work that can wait a frame waits once the pass has spent
  -- FRAME_BUSY_MS (util.frameBusy), so two such steps (an icon and a PSP step, ~80 ms each) do not
  -- fall in the same frame
  st.passAt = ctx.util.now_ms()
  logMemory()
  local splash, bgm = ctx.splash, ctx.background
  timed("home", ctx.home.update, k)
  timed("library", ctx.library.update, k)
  -- the Homebrew screen uses the async slot for downloads: there, only finish a load in flight
  if st.screen ~= "store" then timed("background", bgm.update) elseif bgm.busy() then bgm.update(true) end
  if st.screen == "splash" then splash.loadSomeIcons(); splash.update()
  elseif st.screen ~= "store" then timed("icons", ctx.titles.loadPendingIcons)
  elseif ctx.titles.iconBusy() then ctx.titles.pollIcon() end -- (an icon in the slot: only finished)
  if HB.mod then HB.mod.update(dt) end
  local sp = splash.state
  if sp.outAt and ctx.util.now_ms() - sp.outAt > 600 then sp.outAt = nil end

  timed("overlays", ctx.overlays.update)
  if ctx.psp then timed("psp", ctx.psp.update) end -- PSP games: work a step at a time (guarded)
  if ctx.roms and ctx.roms.update then timed("roms", ctx.roms.update) end
  timed("wifi", ctx.wifi.update)
  timed("custom", ctx.custom.update)
  if ctx.categories then timed("categories", ctx.categories.update) end
  if ctx.agent then timed("agent", ctx.agent.update) end

  if not st.overlay and st.screen ~= "splash" then ctx.ui.checkBattery() end

  splash.updateLaunch()
end

---------------------------------------------------------------- recovering from an error

local function traceback(e)
  return (debug and debug.traceback) and debug.traceback(tostring(e), 2) or tostring(e)
end

-- An error in a frame: log it, close what is open, drop a launch in progress and go Home with a
-- toast. A third one within ERR_WINDOW ms is fatal (raised again: the error screen below).
local ERR_WINDOW, ERR_MAX = 10000, 3
local errAt = {}
local function recoverFrame(where, err)
  local U = ctx.util
  local now = U.now_ms()
  for i = #errAt, 1, -1 do if now - errAt[i] > ERR_WINDOW then table.remove(errAt, i) end end
  errAt[#errAt + 1] = now
  U.log(string.format("frame error %d/%d (%s): %s", #errAt, ERR_MAX, where, tostring(err)))
  if #errAt >= ERR_MAX then error(err, 0) end
  -- each step on its own: one that fails does not keep the others from running
  st.overlay = nil
  if ctx.custom and ctx.custom.abort then pcall(ctx.custom.abort) end -- its picture, its keyboard
  if ctx.categories and ctx.categories.abort then pcall(ctx.categories.abort) end -- its keyboard
  pcall(function() ctx.input.setBlocked(false, "store") end)
  if st.launching then st.launching = nil end
  pcall(function() ctx.splash.state.outAt = nil end)
  if st.screen == "store" and HB.mod then pcall(HB.mod.close) end
  if st.screen ~= "home" then
    st.screen = "home"
    pcall(ctx.home.enter)
  end
  pcall(ctx.ui.toast, (ctx.L and ctx.L.errorRecovered) or "Something went wrong. Back to Home.")
end

local function main()
  -- no JIT: the Vita gives a homebrew no memory it can run new code from, so LuaJIT's traces never
  -- run, and recording them again and again made every busy loop ~50x slower (100,000 adds: 805 ms
  -- with the JIT on, 14 ms off, on the Vita); the interpreter alone
  local jit = rawget(_G, "jit")
  if jit and jit.off then pcall(jit.off); pcall(jit.flush) end
  -- full CPU speed: reading and decoding icons is most of the boot (RetroFlow does the same)
  pcall(System.setBusSpeed, 222)
  pcall(System.setCpuSpeed, 444)
  -- (no data folder yet: PVITA's first start here, and the greeting says Welcome, not Welcome back)
  if not System.doesDirExist(DATA_DIR) then System.createDirectory(DATA_DIR); st.firstRun = true end
  loadModules()
  local U, L, S = ctx.util, ctx.L, ctx.settings.S
  local now_ms, log, loadImage, loadFont = U.now_ms, U.log, U.loadImage, U.loadFont
  local IMG, F = U.IMG, U.F
  local splash, sp, ui = ctx.splash, ctx.splash.state, ctx.ui

  -- files written with util.writeText: finish a write a crash cut short
  for _, name in ipairs({ "settings.txt", "favourites.txt", "recent.txt", "apps.txt", "return.txt",
                          "classes.txt", "names.txt" }) do
    if U.recoverFile(DATA_DIR .. "/" .. name) then log("recovered " .. name .. " from its .bak") end
  end

  ctx.settings.load()
  ctx.titles.loadFavs()
  local quick = splash.takeReturnMarker()
  sp.fast = quick
  if quick then sp.phase = "fast" end
  ctx.strings.setLang(S.lang)
  ctx.home.LIB.title, ctx.home.LIB_PSP.title, ctx.home.LIB_PS1.title = L.library, L.library, L.library
  ctx.home.LIB_FAV.title = L.library
  pcall(function() st.userName = U.cleanTitle(System.getUsername() or "") end)

  local tFonts = now_ms()
  F.title = loadFont(U.FONT_BOLD, 36)
  F.splash = loadFont(U.FONT_BOLD, 40)
  F.head = loadFont(U.FONT_BOLD, 22)
  F.tab = loadFont(U.FONT_BOLD, 17)
  F.label = loadFont(U.FONT_BOLD, 16)
  F.status = loadFont(U.FONT_REGULAR, 15)
  F.bar = loadFont(U.FONT_BOLD, 15) -- the top bar: clock and battery percent
  F.meta = loadFont(U.FONT_REGULAR, 13)
  F.hint = loadFont(U.FONT_REGULAR, 15)

  pcall(function()
    st.ENTER = Controls.getEnterButton()
    st.BACK = (st.ENTER == SCE_CTRL_CIRCLE) and SCE_CTRL_CROSS or SCE_CTRL_CIRCLE
  end)

  local tImages = now_ms()
  -- the splash's own images first, so it is on screen while the rest loads
  local first = quick and { "splash_bg", "g_cross", "g_circle" } or { "splash_bg", "emblem", "sparkle", "g_cross", "g_circle" }
  for _, n in ipairs(first) do
    IMG[n] = loadImage("app0:/assets/" .. n .. ".png")
    if not IMG[n] then error("missing asset: " .. n .. ".png") end
  end
  sp.t0 = now_ms()
  splash.progress(0, 0)
  log(string.format("boot%s: settings %d ms, fonts %d ms, splash images %d ms, first frame at %d ms",
    quick and " (quick return)" or "", tFonts, tImages - tFonts, sp.t0 - tImages, now_ms()))
  log("modules (ms): " .. tostring(moduleTimes))

  for _, n in ipairs({ "shade", "play", "more", "more_on", "ring_play", "ring_more", "selframe", "shadow", "g_triangle", "g_square", "g_l", "g_r",
                      "g_start", "gear", "library", "noicon", "st_wifi0", "st_wifi1", "st_wifi2", "st_wifi3" }) do
    IMG[n] = loadImage("app0:/assets/" .. n .. ".png")
    if not IMG[n] then error("missing asset: " .. n .. ".png") end
  end
  U.prepareIcon(IMG.library)
  U.prepareIcon(IMG.noicon)

  local tScan = now_ms()
  -- ROMs from roms/cache.txt at every start, their folders checked later while idle (roms.lua)
  st.allGames, st.allApps = ctx.titles.scanApps(not quick and function() splash.progress(0, 1) end or nil, quick, true)
  local tIcons = now_ms()
  ctx.home.rebuild()
  ctx.home.openOnRecent()
  ctx.home.onSelectionChanged(true)
  -- the icons of the tiles on screen first (the splash waits for them); in the background only
  -- the home rows' first tiles and recently played: the library reads the rest as it draws them
  -- (titles.iconOf), under the icon cap
  local queued, iconQueue = {}, ctx.titles.iconQueue
  -- a quick return to the library: it is built now, under the splash (startSplashOut shows it
  -- again, from its kept list), and the splash reads its tiles in sight, the selected one first and
  -- at most 8 (each a ROM cover is ~85 ms; the library reads the rest as it draws them); Home's
  -- tiles go first in the background queue
  local back = splash.libraryReturn and splash.libraryReturn()
  local libFirst
  if back then
    local ok, res = pcall(function()
      ctx.library.reopen(back.tab, back.sys, back.id, back.query)
      return ctx.library.visibleItems(8)
    end)
    st.screen = "splash"
    -- (a failed build is not drawn under the splash: startSplashOut tries again, else Home)
    if ok then libFirst, sp.libReady = res, true else log("quick return: library: " .. tostring(res)) end
  end
  for _, it in ipairs(libFirst or {}) do
    if not it.lib and not queued[it] then sp.queue[#sp.queue + 1] = it; queued[it] = true end
  end
  for _, it in ipairs(ctx.home.list()) do
    if not it.lib and it.tx and it.tx < W and not queued[it] then
      if libFirst then iconQueue[#iconQueue + 1] = it else sp.queue[#sp.queue + 1] = it end
      queued[it] = true
    elseif it.sys and it.tx and it.tx < W and not libFirst and not queued[it] then
      -- a Retro row's system tile: its shared icon (roms.systemIcon) read now, not 9 of them in
      -- Home's first frame (~180 ms on the Vita)
      sp.queue[#sp.queue + 1] = it
      queued[it] = true
    end
  end
  local QUEUE_PER_ROW = 24
  local groups = { st.homeRecent, st.homeFavs, st.homeGames, st.homePorts, st.homePsp, st.homePs1, st.homeEmu, st.homeApps }
  if type(st.homeRetro) == "table" then groups[#groups + 1] = st.homeRetro end
  local recent = {}
  for i, id in ipairs(ctx.titles.scannedRecent()) do -- (read by scanApps just now)
    if i > 12 then break end
    recent[#recent + 1] = ctx.titles.find(id)
  end
  groups[#groups + 1] = recent
  for _, group in ipairs(groups) do
    for i, it in ipairs(group) do
      if i > QUEUE_PER_ROW then break end
      if not it.lib and not queued[it] then iconQueue[#iconQueue + 1] = it; queued[it] = true end
    end
  end
  sp.total, sp.done = #sp.queue, 0
  log(string.format("PVITA %s: %d games, %d apps (assets %d ms, scan %d ms)", VERSION,
    #st.allGames, #st.allApps, tScan - sp.t0, tIcons - tScan))
  ctx.background.setWantAt(0)
  if sp.total == 0 then sp.loaded, sp.loadedAt = true, now_ms() end
  ui.batt.checkAt = now_ms() + 4000

  local handleInput, easeOut, BLACK = ctx.input.handle, U.easeOut, U.BLACK
  local frameDt = 0
  local function step()
    timed("input", handleInput)
    update(frameDt)
  end
  local function drawFrame()
    Screen.clear(BLACK)
    if st.screen == "library" then timed("draw library", ctx.library.draw)
    elseif st.screen == "home" then timed("draw home", ctx.home.draw)
    elseif st.screen == "store" then HB.mod.draw() end
    if st.screen == "splash" then
      if sp.underLib and not sp.libDrawn then
        timed("draw library", ctx.library.draw)
        sp.libDrawn = true
      end
      splash.draw(1)
    elseif sp.outAt then splash.draw(1 - easeOut((now_ms() - sp.outAt) / 500)) end
    ui.drawToast()
    ctx.overlays.draw()
    splash.drawLaunch()
  end
  local last = now_ms()
  local waitVblank = Screen.waitVblankStart
  -- Idle (no button or touch for IDLE_MS on Home or in the library, nothing launching): 30 fps
  -- and the CPU at 333 MHz; the first press brings 60 fps and 444 MHz back on the next frame.
  local IDLE_MS, idle = 10000, false
  local function setIdle(on)
    if on == idle then return end
    idle = on
    pcall(System.setCpuSpeed, on and 333 or 444)
    U.log(on and "power: idle (30 fps, 333 MHz)" or "power: active (60 fps, 444 MHz)")
  end
  -- A still Home or library (idle, nothing moving, fading or shown for a while: home.still or
  -- library.still, background.still, no toast, no panel, no launch, the splash gone) is not drawn again: the screen keeps the last
  -- frame, once it was drawn still, and STILL_REDRAW_MS later it is drawn again (clock, battery,
  -- Wi-Fi, icons that came in). Input, update and the vblank waits go on every pass. st.frame
  -- counts frames drawn (icon visibility, PSP's stamps), so a tile shown stays "seen".
  local STILL_REDRAW_MS = 1000
  local drewLast, drawnAt, drawnStill = true, 0, false
  local skipHook = simHook and simHook.skip
  while true do
    local c0 = cpuClock()
    local t = now_ms()
    local dt = math.min(t - last, 100)
    last = t
    if drewLast then st.frame = st.frame + 1 end

    frameDt = dt
    local ok, err = xpcall(step, traceback)
    if not ok then recoverFrame("update", err) end
    setIdle(t - (st.lastInputAt or 0) >= IDLE_MS and (st.screen == "home" or st.screen == "library")
      and not st.launching and not st.overlay)

    local still = idle and ok and not st.overlay and not st.launching and not sp.outAt
      and (st.screen == "home" and ctx.home.still() or st.screen == "library" and ctx.library.still())
      and ctx.background.still() and not ui.toastShown()
    local draw = not (still and drawnStill and now_ms() - drawnAt < STILL_REDRAW_MS)

    local c1, c2, c3 = cpuClock(), nil, nil
    local drew, derr = true, nil
    if draw then
      Graphics.initBlend()
      drew, derr = xpcall(drawFrame, traceback)
      c2 = cpuClock()
      Graphics.termBlend() -- always, so initBlend / termBlend stay paired after an error
      c3 = cpuClock()
      drawnAt, drawnStill = now_ms(), still
      perf.drawn = perf.drawn + 1
    else
      c2, c3 = c1, c1
    end
    perf.work, perf.frames = perf.work + (c3 - c0), perf.frames + 1
    perf.upd, perf.draw, perf.fin = perf.upd + (c1 - c0), perf.draw + (c2 - c1), perf.fin + (c3 - c2)
    -- Screen.flip does not wait for the screen: without this the loop drew ~95 frames a second
    -- (measured), a third of them never shown, and the CPU never rested
    if waitVblank then
      waitVblank()
      if idle then waitVblank() end
    end
    if draw then Screen.flip() elseif skipHook then skipHook() end
    drewLast = draw
    local c4 = cpuClock()
    perf.wait = perf.wait + (c4 - c3)
    local whole = c3 - c0 -- (the work: idle frames wait two vblanks, ~33 ms, on purpose)
    if whole > perf.long then perf.long = whole end
    if whole > 0.05 then perf.over50 = perf.over50 + 1 end
    if whole > 0.1 then perf.over100 = perf.over100 + 1 end
    if whole > SLOW_PASS and perf.slowLogged < 10 then
      -- what the pass spent its time on: the biggest part (and any other of 20 ms or more), then
      -- update / draw / finish
      local names = {}
      for name in pairs(part) do names[#names + 1] = name end
      table.sort(names, function(x, y) return part[x] > part[y] end)
      local parts = {}
      for i, name in ipairs(names) do
        if i == 1 or part[name] >= 0.02 then parts[#parts + 1] = name .. " " .. math.floor(part[name] * 1000 + 0.5) .. " ms" end
      end
      if #parts == 0 then parts[1] = "? 0 ms" end
      perf.slowLogged = perf.slowLogged + 1
      U.log(string.format("slow pass %d ms on %s: %s (update %d, draw %d, finish %d)",
        math.floor(whole * 1000 + 0.5), tostring(st.screen), table.concat(parts, ", "),
        math.floor((c1 - c0) * 1000 + 0.5), math.floor((c2 - c1) * 1000 + 0.5), math.floor((c3 - c2) * 1000 + 0.5)))
    end
    local acc = perf.parts
    for name, v in pairs(part) do acc[name] = (acc[name] or 0) + v; part[name] = nil end
    if draw then
      if not drew then recoverFrame("draw", derr) end
      ui.endFrame()
    end
  end
end

---------------------------------------------------------------- error screen

local ok, err = xpcall(main, traceback)
if not ok then
  -- a module that failed to load leaves no log or strings: fall back to English, no log
  local L = ctx.L or { errorTitle = "error", errorExit = "Press START to restart PVITA. Log: " }
  if ctx.util then ctx.util.log("ERROR: " .. tostring(err)) end
  local lines = {}
  for l in tostring(err):gmatch("[^\n]+") do lines[#lines + 1] = l end
  local white = Color.new(255, 255, 255, 255)
  while true do
    Graphics.initBlend()
    Screen.clear(Color.new(40, 0, 0, 255))
    Graphics.debugPrint(20, 20, "PVITA " .. VERSION .. " - " .. L.errorTitle, white)
    for i, l in ipairs(lines) do
      if i > 22 then break end
      Graphics.debugPrint(20, 40 + i * 20, l:sub(1, 110), Color.new(255, 210, 210, 255))
    end
    Graphics.debugPrint(20, 510, L.errorExit .. DATA_DIR .. "/log.txt", Color.new(255, 255, 255, 180))
    Graphics.termBlend()
    Screen.flip()
    if Controls.check(Controls.read(), SCE_CTRL_START) then
      -- start PVITA again rather than drop to LiveArea: load our own eboot in place of this
      -- process (sceAppMgrLoadExec), else ask the system to launch us as it quits
      if ctx.util then ctx.util.log("fatal: relaunching " .. APP_ID) end
      if System.launchEboot then pcall(System.launchEboot, "app0:/eboot.bin") end
      pcall(System.launchApp, APP_ID)
      System.exit()
    end
  end
end
