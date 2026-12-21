-- The boot splash (and the quick one after Return to Launcher), the welcome greeting, and the
-- launch screen shown while a game starts.
--
-- Exports: state (the splash: phase, t0, queue, loaded, fast, outAt, ...), takeReturnMarker,
-- startOut, draw, progress, update, loadSomeIcons, launch, updateLaunch, drawLaunch.
-- The title being launched is ctx.st.launching (nil when none). A Vita title starts with
-- System.launchApp, a PSP game through psp.launchTarget, a ROM (roms.lua) through its emulator:
-- roms.canLaunch before the launch screen, roms.launchTarget -> System.executeUri(uri). Every
-- launch tells wifi.noteLaunch(kind, titleId) first ("vita", "psp" or "emu").

return function(ctx)

local U, st, HB = ctx.util, ctx.st, ctx.HB
local L = ctx.L
local W, H, DATA_DIR = ctx.W, ctx.H, ctx.DATA_DIR
local now_ms, log, readText, writeText = U.now_ms, U.log, U.readText, U.writeText
local clamp, easeOut, easeOutBack, approach = U.clamp, U.easeOut, U.easeOutBack, U.approach
local text, textWidth, textCentered, fitText = U.text, U.textWidth, U.textCentered, U.fitText
local white, withAlpha, drawIcon, clockStamp = U.white, U.withAlpha, U.drawIcon, U.clockStamp
local IMG, F, BLACK = U.IMG, U.F, U.BLACK

-- Written just before a game starts ("<clock stamp> <title ID>"). When Return to Launcher brings
-- Vita Home back, the marker says so: the boot then skips the splash and the welcome and goes
-- straight to the home screen. The time since the launch is also the title's play time estimate
-- (titles.addPlaySession decides whether it counts). A launch from the Game Library adds
-- " lib <tab> <system or *>", and " q <hex>" with the search it was in: the quick return opens the
-- library there, the game selected.
local RETURN_FILE = DATA_DIR .. "/return.txt"
local HINT_MS = 5000 -- the launch screen of a game that needs a hint stays up this long

-- A launch an agent makes for a test (tools/vita_bridge.py testlaunch): agent_launch.txt names the
-- one title it means to start. The next launch takes the file away whatever it starts. Written
-- less than AGENT_SECS before that launch (its file time against log.txt's, written just now: both
-- on the file clock), it decides: the same title starts with nothing recorded (no recent, play
-- count, unhide or play session: the return marker says "test"); another title does not start
-- (the agent's presses went somewhere else). Older, it is a leftover and the launch is a normal one.
local AGENT_FILE = DATA_DIR .. "/agent_launch.txt"
local AGENT_SECS = 60

local function fileStamp(path)
  if not System.statFile then return nil end
  local ok, st_ = pcall(System.statFile, path)
  local d = ok and type(st_) == "table" and st_.mod_time
  if type(d) ~= "table" or not (tonumber(d.year) and tonumber(d.month) and tonumber(d.day)) then return nil end
  return U.daysFromCivil(d.year, d.month, d.day) * 86400 + (tonumber(d.hour) or 0) * 3600
    + (tonumber(d.minute) or 0) * 60 + (tonumber(d.second) or 0)
end

-- "test", "wrong" or nil (no marker, or a leftover one). Never raises.
local function agentMarker(it)
  local ok, res = pcall(function()
    if not System.doesFileExist(AGENT_FILE) then return nil end
    local want = (readText(AGENT_FILE) or ""):match("^%s*(%S+)")
    local marked = fileStamp(AGENT_FILE)
    log("agent: launch marker for " .. tostring(want) .. ", launching " .. it.id)
    local now = fileStamp(DATA_DIR .. "/log.txt")
    pcall(System.deleteFile, AGENT_FILE)
    local age = marked and now and now - marked
    if not age or age < -5 or age > AGENT_SECS then
      log("agent: the marker is " .. (age and (age .. " s") or "of unknown age") .. " old: a normal launch")
      return nil
    end
    return want == it.id and "test" or "wrong"
  end)
  if not ok then log("agent: " .. tostring(res)); return nil end
  return res
end
local toLibrary -- { tab, sys, id }: where takeReturnMarker found the launch (startSplashOut opens it)
local function takeReturnMarker()
  local s = readText(RETURN_FILE)
  if not s then return false end
  pcall(System.deleteFile, RETURN_FILE)
  local t, n = tonumber(s:match("^(%d+)")), clockStamp()
  local id = s:match("^%d+%s+(%S+)")
  if s:find("%stest%s*$") then log("agent: back from a test launch of " .. tostring(id) .. ": no play session")
  elseif t and n and id then pcall(ctx.titles.addPlaySession, id, t, n) end
  local quick = t ~= nil and n ~= nil and n >= t and n - t <= 12 * 3600
  local tab, sys = s:match("^%d+%s+%S+%s+lib%s+(%w+)%s+(%S+)")
  local hex = s:match("%sq%s+(%x+)")
  local q = hex and #hex % 2 == 0 and hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end) or nil
  if quick and tab then toLibrary = { tab = tab, sys = sys ~= "*" and sys or nil, id = id, query = q } end
  return quick
end

---------------------------------------------------------------- splash

local splash = { t0 = 0, done = 0, total = 0, shown = 0, loaded = false, loadedAt = 0, phase = "intro", queue = {} }

-- The PVITA intro (mockup/boot.html): out of black the sky and two ribbon layers that tile sideways
-- and scroll against each other, a light streak crossing the top of the ribbons (centre at 1.9 s),
-- a round glow that swells as it passes, and the wordmark coming out of a blur. INTRO_MS is when the
-- welcome takes over (or home, with the welcome off); ○/✕ skips once the icons are in (input.lua).
-- Images from tools/pvita_art.py, read after the first frame (loadIntro): until then, and if one
-- will not load, the splash still works without it.
local INTRO_MS = 3200
local INTRO_IMG = { "intro_bg", "intro_waves_a", "intro_waves_b", "intro_streak", "intro_glow", "emblem_blur" }
local WAVES_Y = 300

-- stars in the sky and glitter over the ribbons, the same every boot (a small LCG, not math.random)
local STARS, DUST = {}, {}
do
  local seed = 7
  local function rnd(a, b) seed = (seed * 1103515245 + 12345) % 2147483648; return a + (b - a) * seed / 2147483648 end
  for i = 1, 46 do STARS[i] = { rnd(0, W), rnd(0, 330), rnd(.6, 1.4), rnd(0, 6.28), rnd(1.2, 3) } end
  for i = 1, 40 do DUST[i] = { rnd(0, W), rnd(0, 230), rnd(.7, 1.6), rnd(0, 6.28), rnd(8, 22) } end
end

local introLoaded = false
local function loadIntro()
  if introLoaded or splash.fast then return end
  introLoaded = true
  local t = now_ms()
  for _, n in ipairs(INTRO_IMG) do
    if not IMG[n] then IMG[n] = U.loadImage("app0:/assets/" .. n .. ".png") or nil end
    if not IMG[n] then log("intro: " .. n .. ".png would not load") end
  end
  log(string.format("intro images %d ms", now_ms() - t))
end

-- The intro's sky, ribbons, glitter, glow and streak at t ms; A is the fade (0..1). Also behind
-- the welcome, where the streak is long gone.
local function drawIntroScene(t, A)
  local still = U.reducedMotion()
  local a255 = 255 * A
  if IMG.intro_bg then
    Graphics.drawScaleImage(0, 0, IMG.intro_bg, 2, 2, white(a255))
  else
    Graphics.drawScaleImage(0, 0, IMG.splash_bg, 2, 2, white(a255))
  end
  -- round glow around the name: faint at rest, swelling while the streak passes the centre
  local glow = IMG.intro_glow
  if glow then
    local peak = math.exp(-((t - 1900) / 380) ^ 2)
    local rest = 0.55 * clamp((t - 1400) / 1000, 0, 1)
    local s = (380 + 200 * peak) / 128
    Graphics.drawScaleImage(W / 2 - 64 * s, 290 - 64 * s, glow, s, s, white(a255 * math.min(1, rest + peak)))
  end
  for _, sr in ipairs(STARS) do
    local tw = still and 0.6 or 0.5 + 0.5 * math.sin(t / 1000 * sr[5] + sr[4])
    Graphics.fillCircle(sr[1], sr[2], sr[3] * 0.8, withAlpha(200, 225, 255, a255 * clamp((t - 200) / 1100, 0, 1) * (0.2 + 0.5 * tw)))
  end
  -- two ribbon layers, 960 px wide tiles scrolling opposite ways, rising a little as they come in
  local wa = A * clamp(t / 1100, 0, 1)
  local bob = still and 0 or 4 * math.sin(t / 1700)
  local rise = 30 * (1 - easeOut(t / 1400))
  for i, img in ipairs({ IMG.intro_waves_a, IMG.intro_waves_b }) do
    if img then
      local speed = i == 1 and 0.018 or -0.03
      local x = still and 0 or (t * speed) % W
      local y = WAVES_Y + rise + (i == 1 and bob or -bob)
      Graphics.drawImage(x - W, y, img, white(255 * wa))
      Graphics.drawImage(x, y, img, white(255 * wa))
    end
  end
  for _, d in ipairs(DUST) do
    local y = still and d[2] or (d[2] - t / 1000 * d[5]) % 230
    local fade = math.min(1, y / 50) * clamp((t - 300) / 1200, 0, 1)
    local tw = still and 0.6 or 0.5 + 0.5 * math.sin(t / 400 + d[4])
    Graphics.fillCircle(d[1], 314 + y, d[3], withAlpha(170, 210, 255, a255 * fade * (0.3 + 0.6 * tw)))
  end
  -- the light streak along the top of the ribbons: centre of the screen at 1.9 s, 750 px/s
  local streak = IMG.intro_streak
  if streak and not still and t > 900 and t < 2900 then
    local x, k = W / 2 + 0.75 * (t - 1900), (1 - math.abs(t - 1900) / 1000) ^ 0.6
    Graphics.drawScaleImage(x - 320, 352 - 20, streak, 2, 1, white(a255 * k))
  end
end

local function startSplashOut()
  if splash.phase == "out" then return end
  log(string.format("%s: home at %d ms (%d ms after start)", splash.fast and "quick return" or "splash",
    now_ms() - splash.t0, now_ms()))
  splash.phase, splash.outAt = "out", now_ms()
  st.screen = "home"
  st.iconIdleFrom = now_ms() + 900 -- let the tiles slide in before reading more icons
  ctx.home.enter()
  local back = toLibrary
  toLibrary = nil
  if back then
    local ok, err = pcall(ctx.library.reopen, back.tab, back.sys, back.id, back.query)
    if not ok then log("quick return: library: " .. tostring(err)); st.screen = "home"; ctx.home.enter() end
  end
end

local function drawSplash(mul)
  local n = now_ms()
  local t = n - splash.t0
  if splash.fast then
    -- quick return from a game: the backdrop (the look of the system's start image) and dots
    if mul <= 0.01 then return end
    Graphics.drawScaleImage(0, 0, IMG.splash_bg, 2, 2, white(255 * mul))
    Graphics.fillRect(0, W, 0, H, withAlpha(4, 4, 18, 90 * mul))
    for d = -1, 1 do
      local p = 0.5 + 0.5 * math.sin(t / 140 - d * 0.9)
      Graphics.fillCircle(W / 2 + d * 14, H / 2, 3.2, white(255 * mul * (0.3 + 0.7 * p)))
    end
    return
  end
  local A = clamp(t / 700, 0, 1) * mul
  if A <= 0.01 then return end
  drawIntroScene(t, A)

  -- greeting progress: the brand moves up and fades, the welcome text comes in
  local g = splash.greetAt and easeOut((n - splash.greetAt) / 450) or 0

  -- the PVITA wordmark (emblem.png, 200 px square) out of a blur (emblem_blur.png) into focus
  local ta = A * clamp((t - 1400) / 600, 0, 1) * (1 - g)
  if ta > 0.01 then
    local focus = IMG.emblem_blur and easeOut((t - 1600) / 900) or 1
    local y = 276 - 24 * g - 100
    if focus < 1 then Graphics.drawImage(W / 2 - 100, y, IMG.emblem_blur, white(255 * ta * (1 - focus))) end
    Graphics.drawImage(W / 2 - 100, y, IMG.emblem, white(255 * ta * focus))
  end

  -- loading bar, under the name, once the name is in (only while the scan is still going)
  splash.shown = approach(splash.shown, splash.total > 0 and splash.done / splash.total or 0, 1 / 60, 12)
  local pa = A * clamp((t - 2600) / 300, 0, 1) * (1 - g)
  if splash.loaded then pa = pa * clamp(1 - (n - splash.loadedAt) / 300, 0, 1) end
  if pa > 0.01 then
    local bw, by = 180, 324
    Graphics.fillRect((W - bw) / 2, (W + bw) / 2, by, by + 3, white(50 * pa))
    Graphics.fillRect((W - bw) / 2, (W - bw) / 2 + bw * clamp(splash.shown, 0, 1), by, by + 3, white(255 * pa))
  end

  if g > 0.01 then
    local userName = st.userName
    local ga = A * g
    local dy = 14 * (1 - g)
    local cy = 196 + dy
    Graphics.fillCircle(W / 2, cy, 44, white(60 * ga))
    Graphics.fillCircle(W / 2, cy, 40, withAlpha(92, 110, 255, 255 * ga))
    local initial = (userName:match("^[%z\1-\127\194-\244][\128-\191]*") or "V"):upper()
    textCentered(F.splash, W / 2, cy - F.splash.size / 2 - 4, initial, white(255 * ga))
    local hello = st.firstRun and L.welcomeFirst or L.welcomeBack
    if userName ~= "" then
      textCentered(F.status, W / 2, 262 + dy, hello, white(200 * ga))
      textCentered(F.title, W / 2, 284 + dy, fitText(F.title, userName, 700), white(255 * ga))
    else
      textCentered(F.title, W / 2, 272 + dy, hello, white(255 * ga))
    end
    local ha = splash.loaded and ga * clamp((n - splash.loadedAt) / 300, 0, 1) or 0
    if ha > 0.01 then
      local hint = L.continue
      local hx = (W - (textWidth(F.hint, hint) + 32)) / 2
      Graphics.drawImage(hx, 358 + dy, ctx.ui.enterGlyph(), white(255 * ha))
      text(F.hint, hx + 32, 363 + dy, hint, white(190 * ha))
    end
  end
end

-- One splash frame while icons load (the main loop is not running yet).
local lastSplashFrame = -1000
local function splashProgress(done, total)
  splash.done, splash.total = done, total
  if lastSplashFrame >= 0 then loadIntro() end -- after the first frame is on screen
  local n = now_ms()
  if n - lastSplashFrame < 30 and done < total then return end
  lastSplashFrame = n
  Graphics.initBlend()
  Screen.clear(BLACK)
  drawSplash(1)
  Graphics.termBlend()
  Screen.flip()
end

-- The icons of the tiles on screen, a few per frame while the splash is up.
local function loadSomeIcons()
  local q = splash.queue
  if #q == 0 then return end
  local start = now_ms()
  local titles = ctx.titles
  repeat
    local it = table.remove(q, 1)
    if it.sys then ctx.roms.systemIcon(it.sys) else titles.loadIcon(it) end
    splash.done = splash.done + 1
  until #q == 0 or now_ms() - start >= 12
  if #q == 0 then
    local iconMs = titles.iconMs
    splash.loaded, splash.loadedAt = true, now_ms()
    log(string.format("icons on screen: %d in %d ms (load %d, round %d); splash at %d ms", splash.total,
      iconMs.load + iconMs.round, iconMs.load, iconMs.round, now_ms() - splash.t0))
  end
end

local function updateSplash()
  loadIntro()
  local S = ctx.settings.S
  local n = now_ms()
  local t = n - splash.t0
  if splash.phase == "fast" then
    -- what Home's first frame would do (ui.warmHome), a step a frame while the icons are read
    local warm = ctx.ui.warmHome()
    if splash.loaded and warm then
      -- back to the library: it is drawn once under the splash first (index.lua), so its first
      -- frame's work (the wallpaper, its letters, the system strip: ~270 ms) is not in the fade
      if toLibrary and splash.libReady and not splash.libDrawn then splash.underLib = true else startSplashOut() end
    end
  elseif splash.phase == "intro" then
    if t >= INTRO_MS and S.welcome then splash.phase, splash.greetAt = "greet", n
    elseif t >= INTRO_MS and splash.loaded and n - splash.loadedAt >= 300 then startSplashOut() end
  elseif splash.phase == "greet" then
    -- the greeting waits anyway: what Home's first frame would do (ui.warmHome), a step a frame
    local warm = not splash.loaded or ctx.ui.warmHome()
    if splash.loaded and warm and n - splash.greetAt >= 1600 and n - splash.loadedAt >= 300 then startSplashOut()
    elseif splash.loaded and warm then ctx.ui.warmMore() end -- (while the greeting waits anyway)
  end
end

---------------------------------------------------------------- launching

-- Ask the system to start the title, then quit at once. While Vita Home is still running the
-- system first asks whether to close it; RetroFlow and HexFlow launch the same way.
local function launch(it)
  it = it or ctx.home.current()
  if not it or st.launching then return end
  if it.store then HB.open(); return end
  if it.catKey then ctx.library.openCategory(it.catKey); return end -- a category's folder: Custom at it
  if it.lib then ctx.library.open(it.sys); return end -- a Retro system tile: the library at that system
  -- a ROM: its emulator and file are checked first, so a launch that cannot happen never shows the
  -- launch screen (roms.lua says why: a toast, or the dialog naming the emulator to install)
  if it.rom and not (ctx.roms and ctx.roms.canLaunch(it)) then return end
  ctx.titles.ensureIcon(it)
  st.launching = { item = it, t0 = now_ms(), fired = false, frames = 0 }
  -- an Atari ST game that stops at the desktop: the program to open, shown a while before it starts
  local okP, prog = pcall(function() return it.rom and ctx.roms.stProgram(it) end)
  if okP and prog then st.launching.hint, st.launching.hold = string.format(L.ctlLaunchDesktop, prog), HINT_MS end
  st.launching.art, st.launching.ownArt = ctx.background.artNow(it)
end

-- A launch that does not happen: back to where it was, freeing what was loaded only for it (art
-- loaded outside the background cache; the icon of an item that is not one of the titles, like
-- the PSP dialog's Open Adrenaline, through titles.freeIcon, which also drops a cover still being
-- sampled down for it), and a bubble psp.lua borrowed for it put back at once (psp.lua keeps the
-- recovery files when it cannot). Never raises.
local function abortLaunch()
  local launching = st.launching
  st.launching = nil
  if ctx.psp then
    local ok, err = pcall(ctx.psp.putBackBorrowed)
    if not ok then log("launch: putting back a borrowed bubble: " .. tostring(err)) end
  end
  if not launching then return end
  if launching.ownArt and launching.art then pcall(Graphics.freeImage, launching.art) end
  local it = launching.item
  if it and ctx.titles.find(it.id) ~= it then pcall(ctx.titles.freeIcon, it, U.IMG.noicon) end
end

-- Where the screens are: the Library's tab and the title selected in each of its tabs, and Home's
-- tile in each row. A launch that is taken back leaves them so (viewBack): showing a hidden title
-- for the launch and hiding it again builds the rows and the grid again.
local function viewNow()
  local lib, hs = ctx.library.lib, ctx.home.sel
  local ids = {}
  for t, id in pairs(lib.selId) do ids[t] = id end
  local g, o, p, e, a = st.homeGames[hs.games], st.homePorts[hs.ports], st.homePsp[hs.psp], st.homeEmu[hs.emu],
    st.homeApps[hs.apps]
  local p1 = st.homePs1[hs.ps1]
  local fv = (st.homeFavs or {})[hs.favs]
  local rc = (st.homeRecent or {})[hs.recent]
  return { tab = lib.tab, ids = ids, home = { games = g and g.id, ports = o and o.id, psp = p and p.id,
                                              ps1 = p1 and p1.id, emu = e and e.id, apps = a and a.id,
                                              favs = fv and fv.id, recent = rc and rc.id } }
end

local function viewBack(v)
  ctx.home.restoreSel(v.home)
  ctx.library.restoreView(v.tab, v.ids)
end

local function fireLaunch()
  local launching = st.launching
  local it = launching.item
  launching.fired = true
  -- What starts: the title itself, or for a PSP game a bubble or launcher, for a ROM its emulator
  -- through a URI (nil: it cannot, and psp.lua / roms.lua has said why). Nothing is recorded
  -- (recent, play count, unhide, the return marker) until there is something to start, so a
  -- cancelled PSP dialog leaves no trace.
  local agent = agentMarker(it)
  if agent == "wrong" then
    log("agent: " .. it.id .. " is not the title the marker names: not started")
    abortLaunch()
    pcall(ctx.ui.toast, L.agentWrongTitle)
    return
  end
  local launchId, uri = it.id, nil
  if it.psp and ctx.psp then launchId = ctx.psp.launchTarget(it) end
  if it.rom then
    local t = ctx.roms and ctx.roms.launchTarget(it)
    launchId, uri = t and t.tid, t and t.uri
  end
  if not launchId then abortLaunch(); return end
  -- From here on a bubble may be borrowed: everything up to launchApp is guarded. What cannot be
  -- recorded is logged and the launch goes on; whatever stops the launch (launchApp raising)
  -- takes back what was recorded and puts the bubble back (abortLaunch).
  local undo
  local seen, view = pcall(viewNow)
  if not seen then log("launch: " .. tostring(view)); view = nil end
  local ok, err = pcall(function()
    if agent == "test" then
      log("agent: a test launch of " .. it.id .. ": nothing recorded")
    else
      local recorded, u = pcall(ctx.titles.pushRecent, it.id)
      if recorded then undo = u else log("launch: not recorded: " .. tostring(u)) end
    end
    log("launch " .. it.id .. (launchId ~= it.id and (" through " .. launchId) or "") .. (uri and (": " .. uri) or ""))
    local where = ""
    if st.screen == "library" and view and view.tab then
      local lb = ctx.library.lib -- (Retro's system, Custom's category)
      where = " lib " .. view.tab .. " " .. ((view.tab == "retro" and lb.sys) or (view.tab == "custom" and lb.cat) or "*")
      local q = ctx.library.lib.query or ""
      if q ~= "" then where = where .. " q " .. q:gsub(".", function(c) return string.format("%02x", c:byte()) end) end
    end
    pcall(writeText, RETURN_FILE, tostring(clockStamp() or 0) .. " " .. it.id .. where .. (agent == "test" and " test" or ""))
    local w = ctx.wifi
    if w then
      local kind = (it.psp or it.id == "PSPEMUCFW") and "psp" or uri and "emu" or "vita"
      if w.noteLaunch then pcall(w.noteLaunch, kind, launchId)
      elseif kind == "psp" and w.notePspLaunch then pcall(w.notePspLaunch) end
    end
    -- a ROM: the emulator starts straight into it (sceAppMgrLaunchAppByUri; it says nothing when
    -- it fails, so roms.lua checked everything it can first)
    if uri then System.executeUri(uri) else System.launchApp(launchId) end
  end)
  if ok then System.exit(); return end
  log("launchApp " .. tostring(launchId) .. ": " .. tostring(err))
  pcall(System.deleteFile, RETURN_FILE)
  if undo then
    local okU, errU = pcall(ctx.titles.undoLaunch, undo)
    if not okU then log("launch: " .. tostring(errU)) end
  end
  if view then
    local okV, errV = pcall(viewBack, view)
    if not okV then log("launch: " .. tostring(errV)) end
  end
  abortLaunch()
  pcall(ctx.ui.toast, L.launchFailed)
end

local function updateLaunch()
  local launching = st.launching
  if launching and not launching.fired then
    -- fire once the launch screen is fully up and has been shown for a few frames
    if now_ms() - launching.t0 > (launching.hold or 700) and launching.frames > 2 then fireLaunch() end
  end
end

-- The game's own art fills the screen with its icon in the middle, then the game starts.
local function drawLaunch()
  local launching = st.launching
  if not launching then return end
  local bgm = ctx.background
  launching.frames = launching.frames + 1
  local t = now_ms() - launching.t0
  local a = easeOut(t / 380)
  local it = launching.item
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 255 * a))
  if launching.art then
    bgm.drawCover(launching.art, 255 * a, 1.10 - 0.10 * easeOut(t / 900))
    Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 120 * a))
  else
    local r, g, b = bgm.hueColor(it.id, false)
    Graphics.fillRect(0, W, 0, H, withAlpha(r, g, b, 255 * a))
  end
  local e = easeOutBack((t - 60) / 520)
  local s = 128 * (0.6 + 0.4 * e)
  local ia = 255 * clamp((t - 60) / 260, 0, 1)
  local k = s / ctx.home.BIG
  Graphics.drawScaleImage(W / 2 - s / 2 - 24 * k, 222 - s / 2 - 24 * k, IMG.shadow, k, k, white(ia))
  drawIcon(it.icon or IMG.noicon, W / 2 - s / 2, 222 - s / 2, s, white(ia))
  local name = fitText(F.label, it.title, 640)
  textCentered(F.label, W / 2 + 1, 314, name, withAlpha(0, 0, 0, ia * 0.7)) -- shadow: art can be light
  textCentered(F.label, W / 2, 312, name, white(ia))
  if launching.hint then
    for i, l in ipairs({ fitText(F.status, launching.hint, 880), fitText(F.status, L.ctlLaunchHow, 880) }) do
      local y = 392 + (i - 1) * 26
      textCentered(F.status, W / 2 + 1, y + 2, l, withAlpha(0, 0, 0, ia * 0.7))
      textCentered(F.status, W / 2, y, l, white(ia * (i == 1 and 1 or 0.75)))
    end
  end
  for d = -1, 1 do
    local p = 0.5 + 0.5 * math.sin(t / 140 - d * 0.9)
    Graphics.fillCircle(W / 2 + d * 14 + 1, 353, 3.4, withAlpha(0, 0, 0, ia * 0.5))
    Graphics.fillCircle(W / 2 + d * 14, 352, 3.2, white(ia * (0.3 + 0.7 * p)))
  end
end

return {
  state = splash, takeReturnMarker = takeReturnMarker, startOut = startSplashOut, draw = drawSplash,
  libraryReturn = function() return toLibrary end,
  progress = splashProgress, update = updateSplash, loadSomeIcons = loadSomeIcons,
  launch = launch, updateLaunch = updateLaunch, drawLaunch = drawLaunch,
}

end
