-- The home screen: the row of tiles (tabs Recently Played, Favourites, Vita Games and Apps, then one slot
-- that shows Custom, Ports, PSP, PS1 or Retro while it is in front), the hero (title, meta line,
-- Play and Options buttons), their pad input and swiping the row with a finger. Down (D-pad or
-- stick) moves the focus from the row to Play, Right to Options, Up back to the row.
--
-- The rows live in ctx.st.homeGames (Vita games), ctx.st.homePsp (PSP games, empty without any),
-- ctx.st.homePs1 (PS1 games through Adrenaline, empty without any)
-- ctx.st.homePorts (ports, homebrew games and demos: their catalogue category; empty without any),
-- ctx.st.homeEmu (the Retro tab, games only: the RETRO_RECENT last played ROMs (fewer under S.homeLimit), then one
-- tile per system that has games (systemTile: Enter opens the Game Library at that system); empty without any)
-- and ctx.st.homeApps (every app, the emulator apps included, then Homebrew), the tab in ctx.st.tab ("games", "ports", "psp", "ps1", "emu" or "apps"; read them through st).
-- Exports: BIG, LIB, LIB_PSP, LIB_PS1, systemTile(key), sel, list, tabs, current, heroFocus, heroMeta, heroStats, actionText,
-- onSelectionChanged, rebuild, enter, select, switchTab, draw, input, update, swipe (the row's swipe state, read-only:
-- mode nil | "drag" | "glide" | "settle", pos, vel, off).
-- restoreSel(ids) selects tiles again by title ID (after a launch that was taken back).

return function(ctx)

local U, st, HB = ctx.util, ctx.st, ctx.HB
local L, S = ctx.L, ctx.settings.S
local W = ctx.W
local RETRO_RECENT = 6   -- recently played ROMs on the Retro row, before the system folders
local RECENT_MAX = 20   -- the Recently Played row with Games on Home: All
local text, textWidth, fitText, wrapText = U.text, U.textWidth, U.fitText, U.wrapText
local white, withAlpha, clamp, easeOut, approach, drawIcon = U.white, U.withAlpha, U.clamp, U.easeOut, U.approach, U.drawIcon
local IMG, F, DARK, WHITE = U.IMG, U.F, U.DARK, U.WHITE

-- Row of tiles
local ANCHOR_X, ROW_Y = 40, 62
local BIG, SMALL, GAP, LABEL_GAP, LABEL_MAX = 88, 60, 10, 14, 250
-- Hero
local HERO_X, HERO_Y, HERO_W = 40, 300, 560
local ACTIONS_Y = 410

local LIB = { id = "LIBRARY", lib = true, title = "Game Library", version = "" } -- title set from L
-- the PSP row's own Game Library tile (a tile keeps its place on the row it is drawn in); its
-- Enter opens the Library at PSP (library.open)
local LIB_PSP = { id = "LIBRARY", lib = true, title = "Game Library", version = "" }
local LIB_PS1 = { id = "LIBRARY", lib = true, title = "Game Library", version = "" }
local LIB_FAV = { id = "LIBRARY", lib = true, title = "Game Library", version = "" } -- opens Favourites
local sel = { recent = 1, favs = 1, custom = 1, games = 1, ports = 1, psp = 1, ps1 = 1, emu = 1, apps = 1 }

-- The Retro row's system tiles, one table per system for the whole run (a tile keeps its place on
-- the row while it eases); lib = true: no icon, art or Options of a title of its own.
local sysTiles = {}
local function systemTile(key)
  local t = sysTiles[key]
  if not t then
    local s = ctx.roms and ctx.roms.system(key)
    t = { id = "SYS_" .. key, lib = true, sys = key, title = s and s.name or key, version = "" }
    sysTiles[key] = t
  end
  return t
end

-- Swiping the row: the finger drags it sideways, a flick glides on and slows down, and the row
-- settles on a tile; the selection follows the tile nearest the anchor. pos is that place as a
-- fractional index into the row, off how far the tiles are drawn from their places (pixels).
local STEP = SMALL + GAP                  -- finger travel per tile
local SWIPE_TOP, SWIPE_BOTTOM = 44, 200   -- a swipe starts on the row (screen y)
local FRICTION, SETTLE_VEL = 4.5, 2.5     -- glide slow-down per second; tiles/s under which it settles
local MAX_VEL = 40                        -- tiles/s, the fastest flick
local swipe = { mode = nil, pos = 1, vel = 0, off = 0, t0 = nil, zone = false, x0 = 0, p0 = 1 }
-- The row whose tiles have all come to rest (update stops easing them; ~1.3 ms a pass on the Vita
-- for a Retro row): nil again whenever a tile's place or target changes.
local settledList = nil

local ROWS = { recent = "homeRecent", favs = "homeFavs", custom = "homeCustom", games = "homeGames", ports = "homePorts", psp = "homePsp", ps1 = "homePs1", emu = "homeEmu", apps = "homeApps" }
local function row(t) return st[ROWS[t]] or {} end
local function list() return row(st.tab) end

-- Ports, homebrew games and demos (Homebrew catalogue categories) in Games have their own tab.
local PORT_KINDS = { ports = true, games = true, demos = true }

-- The tabs, in L/R order: Recently Played once a game was played, Favourites only with a favourite,
-- Vita Games, Apps once it has a tile; then the ones shown only while in front (FIXED, drawTabStrip):
-- the user's categories, Ports only with a port in Games, PSP only with PSP games on it (Settings > PSP
-- games), PS1, Retro only with a ROM or an emulator installed.
local FIXED = { recent = true, favs = true, games = true, apps = true }
local function tabs()
  local t = {}
  if #(st.homeRecent or {}) > 0 then t[#t + 1] = "recent" end -- first, once a game was played
  if #(st.homeFavs or {}) > 0 then t[#t + 1] = "favs" end -- then Favourites, once there is one
  t[#t + 1] = "games"
  if #st.homeApps > 0 then t[#t + 1] = "apps" end
  if #(st.homeCustom or {}) > 0 then t[#t + 1] = "custom" end -- the user's categories (categories.lua)
  if #st.homePorts > 0 then t[#t + 1] = "ports" end
  if #st.homePsp > 0 then t[#t + 1] = "psp" end
  if #st.homePs1 > 0 then t[#t + 1] = "ps1" end
  if #st.homeEmu > 0 then t[#t + 1] = "emu" end
  return t
end
local function shown(t)
  for _, v in ipairs(tabs()) do if v == t then return true end end
  return false
end

local label = { text = "", width = 0, t = 1 }
local hero = { lines = {}, meta = "", t = 1 }

-- The selected item on the screen in front (home row or library grid).
local function current()
  if st.screen == "library" then
    local lib = ctx.library.lib
    return lib.items[lib.sel[lib.tab]]
  end
  return list()[sel[st.tab]]
end

-- The pad's focus: the row (Left/Right move along the tiles) or a hero button, "play" or "more"
-- (Options). It belongs to the tile it was moved down from: another tile, another tab or coming
-- back to Home puts it back on the row.
local focus = { at = "row", it = nil }

local function heroFocus()
  local it = current()
  if focus.at ~= "row" and it and focus.it == it then return focus.at end
  return "row"
end

local function setFocus(at)
  focus.at, focus.it = at, at ~= "row" and current() or nil
end

local function heroMeta(it)
  if it.store then return L.homebrewMeta end
  if it.meta then return it.meta end
  if it.sys then
    local n = ctx.roms and ctx.roms.count(it.sys) or 0
    return n == 1 and L.romGame or string.format(L.romGames, n)
  end
  if it == LIB_FAV then
    local n = LIB_FAV.count or 0
    return n == 1 and L.favOne or string.format(L.favCount, n)
  end
  if it.lib then return string.format(L.libraryMeta, #st.allGames, #st.allApps) end
  local parts = { it.platform or ctx.titles.kindLabel(it) or (it.game and "PS Vita" or L.app) }
  if it.rom then return it.typeLabel or parts[1] end -- a ROM: its system (an R_ ID means nothing)
  local shownId = ctx.titles.shownId(it)
  if shownId and shownId ~= "" and it.title ~= shownId then parts[#parts + 1] = shownId end
  if it.version and it.version:match("[1-9]") then
    parts[#parts + 1] = L.version .. " " .. it.version:gsub("^0(%d)", "%1")
  end
  return table.concat(parts, "  ·  ")
end

-- "Last played: Today, 10:30  ·  Play time ≈ 3 h 20 m" for a title launched from Vita Home before,
-- the parts that are known; "" when it never was (or for the Game Library and Homebrew tiles).
-- "Play time: 3 h 20 m", without the ≈, when BetterTrackPlug measured it (titles.stats).
local function heroStats(it)
  if it.lib or it.store then return "" end
  local s, ov = ctx.titles.stats(it.id), ctx.overlays
  if not (s and ov) then return "" end -- ov: not loaded yet (home loads first)
  local parts = {}
  if s.last > 0 then parts[#parts + 1] = string.format(L.heroLastPlayed, ov.stampText(s.last)) end
  if s.playSecs > 0 then
    parts[#parts + 1] = string.format(s.tracked and L.heroPlayTimeExact or L.heroPlayTime, ov.playDuration(s.playSecs))
  end
  return table.concat(parts, "  ·  ")
end

local function actionText(it)
  if it.lib or not it.game then return L.open end
  return L.play
end

local function computeTargets(snap)
  local items, i = list(), sel[st.tab]
  settledList = nil
  for k, it in ipairs(items) do
    local size = (k == i) and BIG or SMALL
    local x
    if k == i then x = ANCHOR_X
    elseif k < i then x = ANCHOR_X - (i - k) * (SMALL + GAP)
    else x = ANCHOR_X + BIG + LABEL_GAP + label.width + 22 + (k - i - 1) * (SMALL + GAP) end
    it.tx, it.ty, it.ts, it.ta = x, ROW_Y + (BIG - size) / 2, size, (k < i) and 0 or 1
    if snap or it.x == nil then it.x, it.y, it.s, it.a = it.tx, it.ty, it.ts, it.ta end
  end
end

local function onSelectionChanged(snap)
  local it = list()[sel[st.tab]]
  if not it then return end
  label.text = fitText(F.label, it.title, LABEL_MAX)
  label.width = math.min(textWidth(F.label, label.text), LABEL_MAX)
  label.t = 0
  hero.lines = wrapText(F.title, it.title, HERO_W, 2)
  -- under the title: only Last played and play time (the user asked for no type, ID or version
  -- there; Information has them); the Game Library and Homebrew tiles keep their counts and tagline
  hero.meta = fitText(F.meta, (it.lib or it.store) and heroMeta(it) or heroStats(it), HERO_W)
  hero.t = 0
  computeTargets(snap)
  ctx.background.request(it)
end

-- Custom: a folder per category with an installed title in it, in the user's order (as Retro's
-- system tiles: a folder opens the library's Custom tab at that category). Sets st.homeCustom.
local function customRow()
  local homeCustom = {}
  local cats = ctx.categories
  if cats and cats.ready() then -- (its IDs are read once Home is up: categories.update)
    local n = cats.shownCounts()
    for _, f in ipairs(cats.folders()) do
      if (n[f.catKey] or 0) > 0 then homeCustom[#homeCustom + 1] = f end
    end
  end
  st.homeCustom = homeCustom
  return homeCustom
end

-- Only the Custom row made again (a category changed: the other rows are as they were; a whole
-- rebuild is ~220 ms with 7,000 ROMs). The selected folder stays selected; a tab gone goes to Games.
local function rebuildCustom()
  local was = (st.homeCustom or {})[sel.custom]
  local r = customRow()
  local at = 1
  if was then for i, v in ipairs(r) do if v == was then at = i; break end end end
  sel.custom = clamp(at, 1, math.max(1, #r))
  if st.tab == "custom" then swipe.mode, swipe.vel, swipe.off = nil, 0, 0 end
  if not shown(st.tab) then st.tab = "games" end
  ctx.input.panelChanged()
end

-- Rebuild the rows from the title lists. The selected tile of each row stays selected (by its
-- ID) when it is still there: an install adds a tile before Homebrew, a class change moves one.
-- PSP games (files and bubbles) have their own row, cut at S.homeLimit like the Vita one.
local function rebuildHome()
  swipe.mode, swipe.vel, swipe.off = nil, 0, 0
  local keep = { recent = (st.homeRecent or {})[sel.recent], favs = (st.homeFavs or {})[sel.favs], games = st.homeGames[sel.games], ports = st.homePorts[sel.ports], psp = st.homePsp[sel.psp],
                 ps1 = st.homePs1[sel.ps1], emu = st.homeEmu[sel.emu], apps = st.homeApps[sel.apps] }
  keep.custom = (st.homeCustom or {})[sel.custom]
  local homeGames, homePorts, homePsp, homePs1 = {}, {}, {}, {}
  for _, g in ipairs(st.allGames) do
    local r = (g.psp and (g.platform == "PS1" and homePs1 or homePsp)) or (PORT_KINDS[g.kind] and homePorts) or homeGames
    if S.homeLimit <= 0 or #r < S.homeLimit then r[#r + 1] = g end
  end
  homeGames[#homeGames + 1] = LIB
  if #homePsp > 0 then homePsp[#homePsp + 1] = LIB_PSP end
  if #homePs1 > 0 then homePs1[#homePs1 + 1] = LIB_PS1 end
  st.homeGames, st.homePorts, st.homePsp, st.homePs1 = homeGames, homePorts, homePsp, homePs1
  -- Homebrew installs apps, so its tile ends the Apps row (a copy: allApps stays the scan result).
  -- Emulator apps (RetroArch, Emu4Vita++...) are apps: Retro holds only games and their systems.
  local homeApps, homeEmu = {}, {}
  local roms = ctx.roms
  if roms then
    local recent, played = ctx.titles.recentRank, {}
    for _, g in ipairs(st.allRoms or {}) do
      if recent(g.id) then played[#played + 1] = g end
    end
    table.sort(played, function(x, y) return recent(x.id) < recent(y.id) end)
    -- a few recent games only, so the system folders stay near the front however many were played
    -- (the library's Recent sort has them all)
    local cap = S.homeLimit > 0 and math.min(S.homeLimit, RETRO_RECENT) or RETRO_RECENT
    for i = 1, math.min(#played, cap) do homeEmu[i] = played[i] end
    for _, sy in ipairs(roms.systems()) do homeEmu[#homeEmu + 1] = systemTile(sy.key) end
  end
  for _, a in ipairs(st.allApps) do homeApps[#homeApps + 1] = a end
  homeApps[#homeApps + 1] = HB.item
  st.homeApps, st.homeEmu = homeApps, homeEmu
  -- Favourites: every favourite title, any kind (Vita, PSP, PS1, ports, apps, ROMs), played ones
  -- first (most recent first), then the rest A-Z; the Game Library tile opens the Favourites tab
  local homeFavs, favs = {}, ctx.titles.favs or {}
  local recent = ctx.titles.recentRank
  for _, group in ipairs({ st.allGames, st.allApps, st.allRoms or {} }) do
    for _, it in ipairs(group) do if favs[it.id] then homeFavs[#homeFavs + 1] = it end end
  end
  table.sort(homeFavs, function(x, y)
    local rx, ry = recent(x.id), recent(y.id)
    if rx and ry then return rx < ry end
    if rx or ry then return rx ~= nil end
    return ctx.titles.byTitle(x, y) -- (A-Z, then ID: the same title on two systems keeps its order)
  end)
  LIB_FAV.count = #homeFavs -- the installed ones (favourites.txt may name titles since removed)
  if S.homeLimit > 0 then for i = #homeFavs, S.homeLimit + 1, -1 do homeFavs[i] = nil end end
  if #homeFavs > 0 then homeFavs[#homeFavs + 1] = LIB_FAV end
  st.homeFavs = homeFavs
  -- Recently Played: the games played last, any system (Vita, PSP, PS1, ports, ROMs; not apps),
  -- most recent first: its first tile continues the last game. No Game Library tile.
  local homeRecent = {}
  for _, group in ipairs({ st.allGames, st.allRoms or {} }) do
    for _, it in ipairs(group) do if recent(it.id) then homeRecent[#homeRecent + 1] = it end end
  end
  table.sort(homeRecent, function(x, y) return recent(x.id) < recent(y.id) end)
  local cap = S.homeLimit > 0 and S.homeLimit or RECENT_MAX
  for i = #homeRecent, cap + 1, -1 do homeRecent[i] = nil end
  st.homeRecent = homeRecent
  local homeCustom = customRow()
  HB.installed = {}
  for _, group in ipairs({ st.allGames, st.allApps, ctx.titles.hiddenItems() }) do
    for _, it in ipairs(group) do HB.installed[it.id] = true end
  end
  for t, rows in pairs({ recent = homeRecent, favs = homeFavs, custom = homeCustom, games = homeGames, ports = homePorts, psp = homePsp, ps1 = homePs1,
                           emu = homeEmu, apps = homeApps }) do
    local it = keep[t]
    if it then
      for i, v in ipairs(rows) do if v.id == it.id then sel[t] = i; break end end
    end
  end
  sel.games = clamp(sel.games, 1, #homeGames)
  sel.psp = clamp(sel.psp, 1, math.max(1, #homePsp))
  sel.ps1 = clamp(sel.ps1, 1, math.max(1, #homePs1))
  sel.emu = clamp(sel.emu, 1, math.max(1, #homeEmu))
  sel.ports = clamp(sel.ports, 1, math.max(1, #homePorts))
  sel.apps = clamp(sel.apps, 1, math.max(1, #homeApps))
  sel.favs = clamp(sel.favs, 1, math.max(1, #homeFavs))
  sel.recent = clamp(sel.recent, 1, math.max(1, #homeRecent))
  sel.custom = clamp(sel.custom, 1, math.max(1, #homeCustom))
  if not shown(st.tab) then st.tab = "games" end -- PSP games turned off, the last one hidden
  ctx.input.panelChanged() -- new rows: a finger on the old ones does nothing more (input.lua)
end

-- Select these tiles again (ids: row -> title ID; one no longer in its row is left as it is), after
-- a launch that was taken back (splash.lua): a title shown and hidden again built the rows again,
-- and a row cut at S.homeLimit may have pushed the selected tile out for a moment.
local function restoreSel(ids)
  local moved = false
  for t, rows in pairs({ recent = st.homeRecent or {}, favs = st.homeFavs or {}, games = st.homeGames, ports = st.homePorts, psp = st.homePsp,
                         ps1 = st.homePs1, emu = st.homeEmu, apps = st.homeApps }) do
    for i, v in ipairs(rows) do
      if v.id == ids[t] then
        if sel[t] ~= i then sel[t], moved = i, true end
        break
      end
    end
  end
  if moved and st.screen == "home" then onSelectionChanged(false) end
end

---------------------------------------------------------------- swiping the row

-- Put the row at pos (a fractional index): the nearest tile is selected, the rest is the offset.
-- When the selection moves on, the tiles move back by as much as the offset jumps, so nothing
-- jumps on screen; they then ease to their new places. A glide (its finger has gone) that moves
-- the selection changes what Play stands for under a finger resting there: that finger does
-- nothing more (input.panelChanged). Not while a finger drags the row: it moves the selection.
local function setSwipePos(p)
  local items = list()
  if #items == 0 then return end
  local k = clamp(math.floor(p + 0.5), 1, #items)
  local cur = sel[st.tab]
  if k ~= cur then
    local d = (k - cur) * STEP
    for _, it in ipairs(items) do if it.x then it.x = it.x - d end end
    settledList = nil
    sel[st.tab] = k
    onSelectionChanged(false)
    if swipe.mode ~= "drag" then ctx.input.panelChanged() end
  end
  swipe.pos, swipe.off = p, (k - p) * STEP
end

-- Stop at once (a button, a tab change): the tiles keep their places on screen and ease home.
local function stopSwipe()
  if swipe.off ~= 0 then
    for _, it in ipairs(list()) do if it.x then it.x = it.x + swipe.off end end
    settledList = nil
  end
  swipe.mode, swipe.vel, swipe.off, swipe.pos = nil, 0, 0, sel[st.tab]
end

-- Past either end the row follows the finger less and less (at most half a tile).
local function rubber(p, n)
  if p < 1 then return 1 - math.min(0.5, (1 - p) * 0.35) end
  if p > n then return n + math.min(0.5, (p - n) * 0.35) end
  return p
end

-- The finger, while the home screen has the input (from homeInput).
local function rowTouch()
  local t = ctx.input.touch
  if t.active and t.t0 ~= swipe.t0 then
    swipe.t0 = t.t0
    swipe.zone = t.y0 >= SWIPE_TOP and t.y0 < SWIPE_BOTTOM
    if swipe.zone and swipe.mode == "glide" then
      swipe.mode = "settle" -- a finger on a gliding row stops it: that touch is no tap
      t.claimed = "home"
    end
  end
  if t.active and swipe.mode ~= "drag" and swipe.zone and t.moved and math.abs(t.dx) > math.abs(t.dy) then
    swipe.mode, swipe.x0, swipe.p0 = "drag", t.x, sel[st.tab] - swipe.off / STEP
    t.claimed = "home"
    setFocus("row")
  end
  if swipe.mode == "drag" then
    if t.active then
      setSwipePos(rubber(swipe.p0 - (t.x - swipe.x0) / STEP, #list()))
    else
      swipe.mode, swipe.vel = "glide", clamp(-t.vx / STEP, -MAX_VEL, MAX_VEL)
    end
  end
end

-- k: seconds since the last frame
local function stepSwipe(k)
  local mode = swipe.mode
  if not mode then return end
  local n = #list()
  if n == 0 then swipe.mode, swipe.off = nil, 0; return end
  if mode == "drag" then
    -- the finger went away while something else had the input (a panel, the keyboard)
    if not ctx.input.touch.active or st.screen ~= "home" or st.overlay then swipe.mode = "settle" end
    return
  end
  if mode == "glide" then
    local p = swipe.pos + swipe.vel * k
    swipe.vel = swipe.vel * math.exp(-FRICTION * k)
    if p <= 1 or p >= n then p, swipe.vel = clamp(p, 1, n), 0 end
    setSwipePos(p)
    if math.abs(swipe.vel) < SETTLE_VEL then swipe.mode = "settle" end
  else
    local target = clamp(math.floor(swipe.pos + 0.5), 1, n)
    local p = approach(swipe.pos, target, k, 14)
    if math.abs(p - target) < 0.004 then p, swipe.mode, swipe.vel = target, nil, 0 end
    setSwipePos(p)
  end
end

---------------------------------------------------------------- moving along the row

-- Tiles slide in from the right (after the splash, or coming back from the library).
local function homeEnter()
  stopSwipe()
  setFocus("row")
  onSelectionChanged(true)
  for k, it in ipairs(list()) do
    if k >= sel[st.tab] then
      it.x = it.tx + 120 + math.min(k - sel[st.tab], 10) * 22
      it.a = 0
    end
  end
  settledList = nil
end

-- Another tile selected (the pad, a tap): Play, Options and the hints stand for another title,
-- so a finger held on them does nothing when it lifts (input.lua).
local function selectHome(k)
  local items = list()
  if #items == 0 then return end
  stopSwipe()
  k = clamp(k, 1, #items)
  if k == sel[st.tab] then return end
  sel[st.tab] = k
  onSelectionChanged(false)
  ctx.input.panelChanged()
end

-- At the start: the tab of the title played last (a PSP game: PSP, an app: Apps), so coming back
-- from it shows it in front. Nothing played yet: Vita Games.
local function openOnRecent()
  local best, bestRank = "games", math.huge
  for _, t in ipairs(tabs()) do
    -- each row is in recent order; Recently Played and Favourites: the game opens on its own row
    local it = t ~= "favs" and t ~= "recent" and row(t)[1]
    local r = it and not it.lib and not it.store and ctx.titles.recentRank(it.id)
    if r and r < bestRank then best, bestRank = t, r end
  end
  st.tab = best
end

-- Another tab opens at its first tile, so nothing on it is hidden off the left edge (the row puts
-- the selected tile there). Coming back from a game is not a switch: restoreSel selects it again.
local function switchTab(t)
  if t == st.tab or not shown(t) then return end
  stopSwipe()
  st.tab = t
  sel[t] = 1
  setFocus("row")
  onSelectionChanged(true)
  ctx.input.panelChanged() -- another row: a finger on the old one does nothing more (input.lua)
end

---------------------------------------------------------------- drawing

-- selected: false, or how opaque its frame is (dim while the pad's focus is on a hero button);
-- minA: draw it at least this opaque (the tile coming in from the left while swiping right)
local function drawTile(it, selected, minA)
  local s, x, y = it.s, it.x + swipe.off, it.y
  local alpha = math.max(it.a, minA or 0)
  if x > W or x + s < 0 or alpha <= 0.01 then return end
  local a = 255 * alpha
  local k = s / BIG
  if it.sys then
    -- a system tile is a collection: the edges of two more cards above it, and its game count as
    -- a badge (a game without a cover has the same icon: these tell them apart)
    local tex = ctx.roms.systemIcon(it.sys)
    local t = math.max(2, 3 * k)
    for i, f in ipairs({ 0.82, 0.64 }) do
      local w = s * f
      local cx, cy = x + (s - w) / 2, y - 5 * k - i * (t + 2.5 * k)
      local c = white(a * (i == 1 and 0.55 or 0.3))
      Graphics.fillRect(cx + t / 2, cx + w - t / 2, cy, cy + t, c)
      Graphics.fillCircle(cx + t / 2, cy + t / 2, t / 2, c)
      Graphics.fillCircle(cx + w - t / 2, cy + t / 2, t / 2, c)
    end
    Graphics.drawScaleImage(x - 24 * k, y - 24 * k, IMG.shadow, k, k, white(a * 0.9))
    drawIcon(tex, x, y, s, white(a))
    local n = ctx.roms.count(it.sys)
    if it.badgeN ~= n then it.badgeN, it.badgeText = n, n > 9999 and "9999+" or tostring(n) end
    local tw = textWidth(F.meta, it.badgeText)
    -- the text is F.meta at every tile size: the badge is never lower than it (small tiles too)
    local r = math.max(F.meta.size / 2 + 3, 9 * k)
    local bw = math.max(2 * r, tw + r + 4)
    local bx, by = x + s - bw - 3 * k, y + 3 * k
    Graphics.fillCircle(bx + r, by + r, r, white(a))
    Graphics.fillCircle(bx + bw - r, by + r, r, white(a))
    Graphics.fillRect(bx + r, bx + bw - r, by, by + 2 * r, white(a))
    text(F.meta, bx + (bw - tw) / 2, by + r - F.meta.size / 2 - 2, it.badgeText, withAlpha(17, 17, 17, a))
  else
    Graphics.drawScaleImage(x - 24 * k, y - 24 * k, IMG.shadow, k, k, white(a * 0.9))
    drawIcon(it.lib and HB.tile(it) or ctx.titles.iconOf(it), x, y, s, white(a))
  end
  if selected then
    Graphics.drawScaleImage(x - 8 * k, y - 8 * k, IMG.selframe, k, k, white(a * selected))
  end
end

-- A tile's tap (selects it, or launches it when it is selected): one function per place on the row,
-- made once, so drawing makes no closure per tile per frame.
local rowTaps = {}
local function rowTap(k)
  local f = rowTaps[k]
  if not f then
    f = function() if k == sel[st.tab] then ctx.splash.launch() else selectHome(k) end end
    rowTaps[k] = f
  end
  return f
end

local function drawRow()
  local hit = ctx.ui.hit
  local items, i = list(), sel[st.tab]
  local off = swipe.off
  for k, it in ipairs(items) do
    if k ~= i then drawTile(it, false, (k == i - 1 and off > 0) and math.min(1, off * 2 / STEP) or 0) end
    local x = it.x + off
    if it.a > 0.5 and x < W and x + it.s > 0 then
      hit(x, it.y, x + it.s, it.y + it.s, rowTap(k))
    end
  end
  if items[i] then drawTile(items[i], heroFocus() == "row" and 1 or 0.3) end
  -- the next tiles' icons are read ahead while the user is idle
  local prefetch = ctx.titles.prefetch
  if prefetch then
    for k = i + 1, math.min(#items, i + 6) do
      if not items[k].lib then prefetch(items[k]) end
    end
  end
  local la = 255 * easeOut(label.t)
  local lx = ANCHOR_X + BIG + LABEL_GAP + off
  text(F.label, lx, ROW_Y + BIG / 2 - F.label.size / 2 - 2, label.text, white(la))
end

local function heroPlay() ctx.splash.launch() end
local function heroMore() ctx.overlays.openOptions(current()) end

-- keep: 1, or less while the see-through quick menu covers the hero (only the art shows there)
local function drawHero(keep)
  local hit = ctx.ui.hit
  local it = current()
  if not it then return end
  local e = easeOut(hero.t)
  local a, dy = 255 * e * keep, 10 * (1 - e)
  -- a two-line title moves up so the meta line never runs into the buttons
  local y = math.min(HERO_Y, ACTIONS_Y - 48 - 40 * #hero.lines) + dy
  for _, line in ipairs(hero.lines) do
    text(F.title, HERO_X, y, line, white(a))
    y = y + 40
  end
  text(F.meta, HERO_X, y + 6, hero.meta, white(a * 0.75))

  -- buttons: Play is white, Options faint; with the pad's focus on one, it has a ring round it,
  -- and on Options the two swap (Options white, Play faint)
  local f, ka = heroFocus(), 255 * keep
  local onMore = f == "more"
  Graphics.drawImage(HERO_X, ACTIONS_Y, IMG.play, white(onMore and ka * 0.18 or ka))
  local btn = actionText(it)
  local bw = textWidth(F.label, btn)
  text(F.label, HERO_X + (150 - bw) / 2, ACTIONS_Y + 21 - F.label.size / 2 - 2, btn,
    onMore and white(ka) or keep < 1 and withAlpha(17, 17, 17, ka) or DARK)
  if f == "play" then Graphics.drawImage(HERO_X - 10, ACTIONS_Y - 10, IMG.ring_play, white(ka)) end
  hit(HERO_X, ACTIONS_Y, HERO_X + 150, ACTIONS_Y + 42, heroPlay)
  local mx = HERO_X + 162
  Graphics.drawImage(mx, ACTIONS_Y, onMore and IMG.more_on or IMG.more, white(ka))
  local dot = onMore and withAlpha(17, 17, 17, ka) or white(ka)
  for d = -1, 1 do Graphics.fillCircle(mx + 21 + d * 7, ACTIONS_Y + 21, 2.2, dot) end
  if onMore then Graphics.drawImage(mx - 10, ACTIONS_Y - 10, IMG.ring_more, white(ka)) end
  hit(mx, ACTIONS_Y, mx + 42, ACTIONS_Y + 42, heroMore)
end

-- A slow Home draw's parts (ms), logged (at most 3 times a run): where a pause in drawing went.
local slowDraws, parts, partAt = 0, {}, 0
local function mark(k)
  if slowDraws >= 3 then return end
  local n = U.now_ms()
  parts[#parts + 1] = k
  parts[#parts + 1] = n - partAt
  partAt = n
end

-- The tab row: the FIXED tabs, then the tab in front when it is another one (ui.rollTabs), and a
-- faint > while a tab further right is not shown (a tap on it goes to that tab). When that is wider than
-- the room before the status bar (a long translation), only a window of it around the tab in front
-- is drawn, with < and > where more are, as the Game Library's tab row does.
local ARROW_W, tabFirst = 22, 1
local tabWidths = {}
-- a < or > tap goes to that tab: one function per tab, made once
local switchFns = {}
local function switchFn(key)
  local f = switchFns[key]
  if not f then f = function() switchTab(key) end; switchFns[key] = f end
  return f
end
local function drawTabStrip(all)
  local ui = ctx.ui
  local tabs, prevKey, _, moreKey = ui.rollTabs(all, st.tab, FIXED)
  local x0, right = 40, ui.statusLeft() - 10
  local total, cur = 0, 1
  for i, t in ipairs(tabs) do
    tabWidths[i] = textWidth(F.tab, t[2])
    total = total + tabWidths[i] + (i > 1 and 26 or 0)
    if t[1] == st.tab then cur = i end
  end
  if x0 + total + (moreKey and ARROW_W or 0) <= right then
    tabFirst = 1
    local endX = ui.drawTabs(tabs, st.tab, x0, 18, switchTab)
    if moreKey then
      text(F.tab, endX + 12, 18, ">", white(110))
      ui.hit(endX + 4, 4, endX + 12 + ARROW_W, 48, switchFn(moreKey))
    end
    return
  end
  local function span(a, b)
    local w = 0
    for i = a, b do w = w + tabWidths[i] + (i > a and 26 or 0) end
    return w
  end
  local room = right - x0 - 2 * ARROW_W
  local first = math.min(tabFirst, cur)
  while first < cur and span(first, cur) > room do first = first + 1 end
  local last = cur
  while last < #tabs and span(first, last + 1) <= room do last = last + 1 end
  while first > 1 and span(first - 1, last) <= room do first = first - 1 end
  tabFirst = first
  local shownTabs = {}
  for i = first, last do shownTabs[#shownTabs + 1] = tabs[i] end
  if first > 1 then
    text(F.tab, x0, 18, "<", white(110))
    if prevKey then ui.hit(x0 - 8, 4, x0 + ARROW_W, 48, switchFn(prevKey)) end
  end
  local endX = ui.drawTabs(shownTabs, st.tab, first > 1 and x0 + ARROW_W or x0, 18, switchTab)
  if last < #tabs or moreKey then
    text(F.tab, endX + 12, 18, ">", white(110))
    -- the first tab not shown: one the window cut off, else the hidden one after the row
    local to = last < #tabs and tabs[last + 1][1] or moreKey
    ui.hit(endX + 4, 4, endX + 12 + ARROW_W, 48, switchFn(to))
  end
end

-- The tab row's { key, name } list, kept while the tabs and their names are the same (a new list
-- when they change: ui.rollTabs keeps its own list while this one is the same).
local TAB_NAMES = { recent = "recentTab", favs = "favs", custom = "custom", games = "vitaGames", ports = "ports",
                    psp = "libPsp", ps1 = "libPs1", emu = "retro", apps = "apps" }
local shownCache = {}
local function shownTabList()
  local t = tabs()
  local same = #t == #shownCache
  if same then
    for i, k in ipairs(t) do
      local e = shownCache[i]
      if e[1] ~= k or e[2] ~= (L[TAB_NAMES[k]] or k) then same = false; break end
    end
  end
  if not same then
    shownCache = {}
    for i, k in ipairs(t) do shownCache[i] = { k, L[TAB_NAMES[k]] or k } end
  end
  return shownCache
end

-- The button hints, their entries and list reused every frame (filled again in drawHome).
local H_TAB, H_START, H_TRI, H_SQ, H_ENTER = { {}, "" }, { {}, "" }, { {}, "" }, { {}, "" }, { {}, "" }
local hintList = {}

local function drawHome()
  local ui = ctx.ui
  local t0 = U.now_ms()
  for i = #parts, 1, -1 do parts[i] = nil end
  partAt = t0
  ctx.background.draw()
  mark("background")
  drawTabStrip(shownTabList())
  mark("tabs")
  ui.drawStatus(18)
  mark("status")
  drawRow()
  mark("row")
  local keep = 1 - ctx.quickmenu.cover()
  drawHero(keep)
  mark("hero")
  local it = current()
  local onMore = heroFocus() == "more"
  H_TAB[1][1], H_TAB[1][2], H_TAB[2] = IMG.g_l, IMG.g_r, L.switchTab
  H_START[1][1], H_START[2] = IMG.g_start, L.quickMenu
  H_TRI[1][1], H_TRI[2] = IMG.g_triangle, L.options
  H_SQ[1][1], H_SQ[2] = IMG.g_square, L.info
  H_ENTER[1][1], H_ENTER[2] = ui.enterGlyph(), onMore and L.options or it and actionText(it) or L.play
  local n = 2
  hintList[1], hintList[2] = H_TAB, H_START
  if not onMore then n = n + 1; hintList[n] = H_TRI end -- Enter says Options already
  if it and not it.lib then n = n + 1; hintList[n] = H_SQ end -- no Information on the Game Library or Homebrew tiles
  n = n + 1; hintList[n] = H_ENTER
  for i = #hintList, n + 1, -1 do hintList[i] = nil end
  ui.drawHints(hintList, nil, nil, keep)
  mark("hints")
  local took = U.now_ms() - t0
  if took >= 100 and slowDraws < 3 then
    slowDraws = slowDraws + 1
    local out = {}
    for i = 1, #parts, 2 do out[#out + 1] = parts[i] .. " " .. parts[i + 1] end
    U.log(string.format("home: draw %d ms on %s (%s)", took, tostring(it and it.id), table.concat(out, ", ")))
  end
end

---------------------------------------------------------------- input and animation

-- Information on a title (not on the Game Library or Homebrew tiles).
local function openInfo(it)
  if it and not it.lib then ctx.overlays.openInfo(it) end
end

local function homeInput(P)
  for _, v in pairs(P) do if v then stopSwipe(); break end end
  rowTouch()
  -- START does not act on the selection: it opens the quick menu whatever is pressed with it and
  -- ends the frame, as in the library (it is edge-triggered: a press lost to Right or R would not
  -- come back while it is held)
  if P.start then ctx.quickmenu.open(); if st.overlay then return end end
  -- a button acts on what is on screen: a tab switch goes first and ends the frame (R and Enter
  -- together must not launch from a row not seen yet), and so does a move to another tile
  local tab = st.tab
  if P.l or P.r then -- the tab before or after this one (no wrapping round)
    local order, at = tabs(), 1
    for i, t in ipairs(order) do if t == tab then at = i end end
    if P.l and order[at - 1] then switchTab(order[at - 1]) end
    if P.r and order[at + 1] then switchTab(order[at + 1]) end
  end
  if st.tab ~= tab then return end
  local f = heroFocus()
  if f ~= "row" then -- on a hero button: Left/Right between Play and Options, Up back to the row
    if P.up then setFocus("row"); return end
    if P.right and f == "play" then setFocus("more") elseif P.left and f == "more" then setFocus("play") end
    if heroFocus() ~= f then return end
    if P.enter then
      if f == "more" then ctx.overlays.openOptions(current()) else ctx.splash.launch() end
    elseif P.tri then ctx.overlays.openOptions(current())
    elseif P.square then openInfo(current()) end
    return
  end
  -- Down to Play (not with Left or Right: a stick pushed half sideways moves along the row)
  if P.down and not (P.left or P.right) and current() then setFocus("play"); return end
  local k = sel[st.tab]
  if P.right then selectHome(k + 1) end
  if P.left then selectHome(sel[st.tab] - 1) end
  if sel[st.tab] ~= k then return end
  -- one action per frame: buttons pressed together must not launch and open a panel at once
  if P.enter then ctx.splash.launch()
  elseif P.tri then ctx.overlays.openOptions(current())
  elseif P.square then openInfo(current()) end
end

-- k: seconds since the last frame
-- still: nothing on Home moved this frame (index.lua then need not draw it again)
local still = false
local abs = math.abs
local function update(k)
  stepSwipe(k)
  local speed = swipe.mode and 24 or 14 -- while swiping, the tiles keep up with the finger
  local moved = swipe.mode ~= nil or label.t < 1 or hero.t < 1
  local items = list()
  if settledList ~= items or swipe.mode then
    local tiles = false -- a tile still on its way
    for _, it in ipairs(items) do
      if it.tx then
        it.x = approach(it.x, it.tx, k, speed)
        it.y = approach(it.y, it.ty, k, 16)
        it.s = approach(it.s, it.ts, k, 16)
        it.a = approach(it.a, it.ta, k, 12)
        if not tiles and (abs(it.x - it.tx) > 0.25 or abs(it.y - it.ty) > 0.25 or abs(it.s - it.ts) > 0.25
            or abs(it.a - it.ta) > 1) then tiles = true end
      end
    end
    if tiles then moved = true
    elseif not swipe.mode then
      -- at rest: exactly on their targets (easing would keep creeping closer), then left alone
      for _, it in ipairs(items) do
        if it.tx then it.x, it.y, it.s, it.a = it.tx, it.ty, it.ts, it.ta end
      end
      settledList = items
    end
  end
  label.t = math.min(1, label.t + k / 0.18)
  hero.t = math.min(1, hero.t + k / 0.35)
  still = not moved
end

return {
  BIG = BIG, LIB = LIB, LIB_PSP = LIB_PSP, LIB_PS1 = LIB_PS1, LIB_FAV = LIB_FAV, systemTile = systemTile, sel = sel, list = list, tabs = tabs, current = current, heroMeta = heroMeta,
  heroStats = heroStats, heroFocus = heroFocus,
  actionText = actionText, onSelectionChanged = onSelectionChanged, rebuild = rebuildHome, rebuildCustom = rebuildCustom,
  enter = homeEnter, select = selectHome, switchTab = switchTab, draw = drawHome, input = homeInput,
  update = update, swipe = swipe, openInfo = openInfo, still = function() return still end,
  restoreSel = restoreSel, openOnRecent = openOnRecent,
}

end
