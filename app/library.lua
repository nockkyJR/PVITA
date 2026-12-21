-- The Game Library: every game and app in a grid. Its tabs are filters (All, Games, Apps,
-- Favourites, and PSP, PS1, Ports, Emulators, Retro and Hidden when there are any), a search (the
-- system keyboard) narrows the tab down, and it is sorted by recently played, A-Z, most played or
-- play time. Retro is the ROMs (roms.lua, st.allRoms), narrowed to one system by lib.sys (nil: all):
-- the third column of the Sort and filter menu, or a system tile on Home (open(key)). All and
-- Favourites hold ROMs too. Only the rows in sight are walked when the grid draws.
--
-- Focus is on the grid, or on the toolbar above it (Up from the top row): Search (the search chip
-- while there is a query) and Sort and filter, which opens a small menu of both. SELECT searches,
-- Square shows Information, Triangle Options. Touch: tap a tile, the tabs, the toolbar, the menu
-- or a hint; drag the grid (it glides on after a flick and settles inside its ends).
--
-- The library opens on the tab of the Home row it was opened from (a system tile: Retro at that
-- system). The sort and the last tab are kept in settings.txt (S.libSort, S.libFilter: the tab
-- used when the row has none). The search is not: each visit starts without one.
--
-- The menu opening or closing, the focus moving between the grid and the toolbar, the grid
-- being filled again (tab, sort, search) and the selection moving (the pad, or a glide that ends
-- with it out of sight) count as a new panel for the finger (input.panelChanged): a finger that is
-- down then does nothing more until it lifts. Not the finger's own drag: one that catches a
-- gliding grid drags on.
--
-- Retro is a list by default, as in PKGj: a row per game (cover, name, region, size), the selected
-- game's card at the right, "<shown> of <all> games · Sorted by" in the header, Left/Right jumping
-- by first letter, and Triangle opening the Menu panel (search, sort, region and played filters,
-- list or grid, system, the game's Options), kept per system in S.romView.
--
-- Exports: lib (state: tab, sel, selId, items, scroll, scrollT, query, focus "grid" | "bar", bar,
-- menu, panel, tabs, sys, total, jump), TABS (every filter), SORTS, build, select, switchTab, open, close, setSort, setQuery,
-- startSearch, openMenu, closeMenu, maxScroll, drag (touch scrolling state), draw, input, update,
-- restoreView, openPanel, closePanel, panelChoose, view, listMode, regionOf, letterJump.

return function(ctx)

local U, st = ctx.util, ctx.st
local L, S = ctx.L, ctx.settings.S
local W, H = ctx.W, ctx.H
local text, textWidth, textCentered, fitText = U.text, U.textWidth, U.textCentered, U.fitText
local white, withAlpha, clamp, easeOut, approach = U.white, U.withAlpha, U.clamp, U.easeOut, U.approach
local drawIcon, now_ms, log = U.drawIcon, U.now_ms, U.log
local IMG, F, WHITE = U.IMG, U.F, U.WHITE

-- Game Library grid
local LIB_COLS, LIB_TILE, LIB_PX, LIB_PY = 7, 96, 124, 134
local LIB_X0 = (W - ((LIB_COLS - 1) * LIB_PX + LIB_TILE)) / 2
local LIB_TOP, LIB_BOTTOM, LIB_CELL_H = 104, 496, 122
local BAR_Y = 54                     -- toolbar pills (32 px high), right-aligned on the tab row
local DRAG_TOP, DRAG_BOTTOM = 96, 500 -- a drag starts on the grid (screen y)
local MENU_COL_W, MENU_ROW_H, MENU_PAD = 200, 36, 14

-- What scrolling, the selection and touch go by: the grid, or the Retro list (one game a row).
local GRID = { cols = LIB_COLS, py = LIB_PY, cell = LIB_CELL_H, top = LIB_TOP, bottom = LIB_BOTTOM }
-- Custom: the grid under its category strip (as Retro's list is under the system strip)
local CGRID = { cols = LIB_COLS, py = LIB_PY, cell = LIB_CELL_H, top = LIB_TOP + 42, bottom = LIB_BOTTOM }
local LIST = { cols = 1, py = 62, cell = 56, top = 138, bottom = 478 } -- under the system strip
local STRIP_Y = 96 -- Retro's system strip (All, GBA, GBC...), list mode
local drawSysStrip
local G = GRID
local LIST_X, LIST_W = 30, 566       -- the rows
local CARD_X, CARD_W = 620, 310      -- the selected game, at the right

local FILTERS = { "all", "games", "apps", "favs", "custom", "psp", "ps1", "ports", "retro", "hidden" }
local SORTS = { "recent", "az", "played", "playtime" }

-- tab: the filter in front. sel: the selected index per tab; selId: its title ID, so a rebuild
-- (install, class change, coming back to a tab, a search) keeps the same title selected.
local lib = { tab = "games", sel = {}, selId = {}, items = {}, scroll = 0, scrollT = 0, t = 1,
              query = "", focus = "grid", bar = 1, menu = nil, tabs = { "all", "games", "apps", "favs" },
              sys = nil }
for _, f in ipairs(FILTERS) do lib.sel[f] = 1 end

-- Touch scrolling: mode nil | "drag" (the finger has it) | "glide" (after a flick)
local drag = { mode = nil, t0 = nil, zone = false, y0 = 0, s0 = 0, vel = 0 }

local function tabName(t)
  if t == "custom" then return L.custom end
  return (t == "all" and L.all) or (t == "games" and L.vitaGames) or (t == "apps" and L.apps)
    or (t == "favs" and L.favs) or (t == "psp" and L.libPsp) or (t == "ps1" and L.libPs1) or (t == "ports" and L.ports)
    or (t == "retro" and L.retro) or L.libHidden
end

-- The tab's name on the tab row: Retro says its system.
local function tabLabel(t)
  if t == "retro" and lib.sys and ctx.roms then
    local s = ctx.roms.system(lib.sys)
    if s then return L.retro .. " · " .. s.short end
  end
  if t == "custom" and lib.cat and ctx.categories then return L.custom .. " · " .. ctx.categories.name(lib.cat) end
  return tabName(t)
end

-- The systems with games, for the menu's third column: "*" (all) first.
local function sysKeys()
  local out = { "*" }
  if ctx.roms then for _, sy in ipairs(ctx.roms.systems()) do out[#out + 1] = sy.key end end
  return out
end

local function sysName(key)
  if key == "*" then return L.romAllSystems end
  local s = ctx.roms and ctx.roms.system(key)
  return s and s.name or key
end

local function indexOf(list, v)
  for i, x in ipairs(list) do if x == v then return i end end
  return nil
end

local function sortName(s)
  return (s == "az" and L.sortAZ) or (s == "played" and L.libSortPlayed)
    or (s == "playtime" and L.libSortTime) or L.sortRecent
end

---------------------------------------------------------------- what the grid holds

-- Titles hidden from the lists.
local function hiddenList() return ctx.titles.hiddenItems() end

-- Ports, homebrew games and demos (Homebrew catalogue categories). Emulator apps stay in Apps.
local PORT_KINDS = { ports = true, games = true, demos = true }
local function isPort(v, games) return games and PORT_KINDS[v.kind] == true end

-- Any title, in Games (games true) or Apps, that ok(item, games) accepts.
local function any(ok)
  for _, group in ipairs({ st.allGames, st.allApps }) do
    for _, it in ipairs(group) do if ok(it, group == st.allGames) then return true end end
  end
  return false
end

-- Custom's categories in L/R order, as Retro's systems: "*" (All, every category), then each
-- category with an installed title in it, in the user's order.
local function catKeys()
  local out, cats = { "*" }, ctx.categories
  if cats then
    local n = cats.shownCounts()
    for _, c in ipairs(cats.all()) do if (n[c.key] or 0) > 0 then out[#out + 1] = c.key end end
  end
  return out
end

-- The tabs, in L/R order: All, Vita Games, Apps, Favourites, then the ones shown only while in front
-- (FIXED_TABS, drawTabStrip): Custom, Ports, PSP, PS1 and Retro when they have anything, and Hidden
-- when anything is hidden.
local FIXED_TABS = { all = true, games = true, apps = true, favs = true }
local function refreshTabs()
  local t = { "all", "games", "apps", "favs" }
  -- Custom: the user's categories (categories.lua), when one has an installed title in it; one
  -- whose last title went is no longer lib.cat
  local cats = ctx.categories
  if cats and #catKeys() > 1 then t[#t + 1] = "custom" end
  if lib.cat and not (cats and (cats.shownCounts()[lib.cat] or 0) > 0) then lib.cat = nil end
  -- as on Home: ports (and homebrew games), PSP, PS1, Retro (ROMs)
  if any(isPort) then t[#t + 1] = "ports" end
  if any(function(v) return v.psp and v.platform ~= "PS1" end) then t[#t + 1] = "psp" end
  if any(function(v) return v.psp and v.platform == "PS1" end) then t[#t + 1] = "ps1" end
  if #(st.allRoms or {}) > 0 then t[#t + 1] = "retro" end
  if lib.sys and not (ctx.roms and ctx.roms.count(lib.sys) > 0) then lib.sys = nil end
  if #hiddenList() > 0 then t[#t + 1] = "hidden" end
  lib.tabs = t
end

local function isTab(f)
  for _, v in ipairs(lib.tabs) do if v == f then return true end end
  return false
end

local sorted, viewKey -- (below: the Retro lists built, and the view as a key)

-- The ROMs of each system, in st.allRoms' order: built again when that list, its length or
-- st.listsGen (titles.listsChanged: hidden, unhidden, renamed...) changes.
local sysIndex = { list = nil, n = -1, gen = nil, by = {} }
local function romsOf(sys)
  local all = st.allRoms or {}
  if sysIndex.list ~= all or sysIndex.n ~= #all or sysIndex.gen ~= st.listsGen then
    local by = {}
    for _, v in ipairs(all) do
      local k = v.rom and v.rom.system
      if k then
        local t = by[k]
        if not t then t = {}; by[k] = t end
        t[#t + 1] = v
      end
    end
    sysIndex.list, sysIndex.n, sysIndex.gen, sysIndex.by = all, #all, st.listsGen, by
  end
  return sysIndex.by[sys] or {}
end

local function baseList(f)
  local out = {}
  if f == "hidden" then
    for _, v in ipairs(hiddenList()) do out[#out + 1] = v end
    return out
  end
  local cats = ctx.categories
  if f == "custom" and cats then -- lib.cat's titles of every kind (games, apps, ROMs); All: in any
    -- (each ID looked up: a category's few titles, not a walk over ~7,000 ROMs)
    local byId, hidden = ctx.titles.idIndex()
    for id in pairs(cats.memberSet(lib.cat)) do
      local v = byId[id]
      if v and not hidden[id] then out[#out + 1] = v end
    end
    return out
  end
  local favs = ctx.titles.favs
  for _, group in ipairs({ st.allGames, st.allApps }) do
    local games = (group == st.allGames)
    for _, v in ipairs(group) do
      if f == "all" or (f == "games" and games and not v.psp and not isPort(v, games)) or (f == "apps" and not games)
        or (f == "favs" and favs[v.id]) or (f == "psp" and v.psp and v.platform ~= "PS1")
        or (f == "ps1" and v.psp and v.platform == "PS1") or (f == "ports" and isPort(v, games)) then
        out[#out + 1] = v
      end
    end
  end
  if f == "retro" and lib.sys then
    for _, v in ipairs(romsOf(lib.sys)) do out[#out + 1] = v end
  elseif f == "all" or f == "favs" or f == "retro" then
    local sys = f == "retro" and lib.sys or nil
    for _, v in ipairs(st.allRoms or {}) do
      if (f == "all") or (f == "favs" and favs[v.id]) or (f == "retro" and (not sys or v.rom.system == sys)) then
        out[#out + 1] = v
      end
    end
  end
  return out
end

-- The search: case-insensitive, in the title or the title ID, and for a renamed title (Customise)
-- its own title too (q is lower case already).
local function matches(it, q)
  if it.searchFor ~= it.title then
    local own = it.customName and it.realTitle and ("\n" .. it.realTitle) or ""
    it.searchFor, it.searchKey = it.title, (it.title .. "\n" .. it.id .. own):lower()
  end
  return it.searchKey:find(q, 1, true) ~= nil
end

-- A number from titles.stats (launches, playSecs), 0 when there is none.
local function stat(it, field)
  local s = ctx.titles.stats(it.id)
  return (s and tonumber(s[field])) or 0
end

-- The order of titles.byTitle / byRecent (launches or play time first, the most first, for those
-- sorts) as one string per item, sorted with no comparison function: the strings are compared in C,
-- not by a Lua call each time (the All tab's 7,000 took 1.7 s with titles.byTitle, 0.9 s with a
-- Lua comparison of keys worked out before). A string: [the count, as 15 digits counted down from
-- 10^15 - 1] [0 and its place in Recent (6 digits) | 1] the title in lower case, NUL, the ID: unique
-- (IDs are), and NUL is below every character so a shorter title that begins the same comes first,
-- as with titles.byTitle.
local function sortItems(list, key)
  local titles = ctx.titles
  local field = (key == "played" and "launches") or (key == "playtime" and "playSecs") or nil
  local sortKey, rank, fmt = titles.sortKey, titles.recentRank, string.format
  local keys, byKey = {}, {}
  for i, it in ipairs(list) do
    local k = sortKey(it) .. "\0" .. it.id
    if key ~= "az" then
      local r = rank(it.id)
      k = (r and fmt("0%06d", r) or "1") .. k
      if field then k = fmt("%015.0f", (1e15 - 1) - math.min(math.max(stat(it, field), 0), 1e15 - 1)) .. k end
    end
    keys[i], byKey[k] = k, it
  end
  table.sort(keys)
  for i, k in ipairs(keys) do list[i] = byKey[k] end
end

---------------------------------------------------------------- the Retro list's view

-- Per system (lib.sys, "*" for all): sort ("name", "region", "size", "recent", "playtime"), desc
-- (reversed), reg (region -> shown), played (played games only), grid (the grid, not the list).
-- Kept in settings.txt as S.romView (settings.lua says the format).
local RSORTS = { "name", "region", "size", "recent", "playtime" }
local REGIONS = { "us", "eu", "jp", "other" }
local REG_LETTER = { us = "u", eu = "e", jp = "j", other = "o" }
local REG_ORDER = { us = 1, eu = 2, jp = 3, other = 4 }
local views = nil

local function newView()
  return { sort = "name", desc = false, reg = { us = true, eu = true, jp = true, other = true }, played = false, grid = false }
end

local function loadViews()
  views = {}
  for part in (S.romView or ""):gmatch("[^;]+") do
    local k, so, d, rg, pl, gr = part:match("^([%w_*]+):(%a+):([01]):(%a*):([01]):([01])$")
    if k and indexOf(RSORTS, so) then
      local v = newView()
      v.sort, v.desc, v.played, v.grid = so, d == "1", pl == "1", gr == "1"
      for _, r in ipairs(REGIONS) do v.reg[r] = rg:find(REG_LETTER[r], 1, true) ~= nil end
      views[k] = v
    end
  end
end

local function view()
  if not views then loadViews() end
  local k = lib.sys or "*"
  local v = views[k]
  if not v then v = newView(); views[k] = v end
  return v
end

local function saveViews()
  local out = {}
  for k, v in pairs(views or {}) do
    local rg = ""
    for _, r in ipairs(REGIONS) do if v.reg[r] then rg = rg .. REG_LETTER[r] end end
    out[#out + 1] = table.concat({ k, v.sort, v.desc and "1" or "0", rg, v.played and "1" or "0", v.grid and "1" or "0" }, ":")
  end
  table.sort(out)
  local s = table.concat(out, ";")
  if S.romView ~= s then S.romView = s; ctx.settings.save() end
end

-- The Retro tab as a list (else the grid).
local function listMode() return lib.tab == "retro" and not view().grid end

-- A ROM's region from the first (...) of its file name (No-Intro): us (USA or World), eu, jp or
-- other; and the label shown. Kept on it.rom until the file changes.
local EU_WORDS = { "Europe", "Australia", "UK", "Germany", "France", "Spain", "Italy", "Netherlands", "Sweden",
                   "Scandinavia", "Denmark", "Finland", "Norway", "Portugal" }
local function regionOf(it)
  local r = it.rom
  if r.regionFor == r.file then return r.region end
  local tag = (r.file or ""):match("%(([^)]*)%)") or ""
  local reg, label = "other", nil
  local words = {}
  for w in tag:gmatch("[^,]+") do words[w:gsub("^%s+", ""):gsub("%s+$", "")] = true end
  if words.USA then reg, label = "us", L.romRegUs
  elseif words.World then reg, label = "us", L.romRegWorld
  else
    for _, w in ipairs(EU_WORDS) do if words[w] then reg, label = "eu", L.romRegEu; break end end
    if reg == "other" and words.Japan then reg, label = "jp", L.romRegJp end
  end
  r.region, r.regionLabel, r.regionFor = reg, label or (tag ~= "" and tag) or nil, r.file
  return reg
end

local function sizeText(it)
  local n = ctx.roms and ctx.roms.shownSize and ctx.roms.shownSize(it) or tonumber(it.rom.size) or 0
  if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
  if n > 0 then return string.format("%d KB", math.max(1, math.floor(n / 1024))) end
  return ""
end

-- The second line of a row: system (all systems only), region, size.
local function subLine(it)
  regionOf(it)
  local key = (lib.sys or "*") .. "|" .. L.romRegUs
  if it.listSubFor ~= key then
    local parts = {}
    if not lib.sys then parts[#parts + 1] = it.platform end
    if it.rom.regionLabel then parts[#parts + 1] = it.rom.regionLabel end
    local sz = sizeText(it)
    if sz ~= "" then parts[#parts + 1] = sz end
    it.listSub, it.listSubFor = table.concat(parts, "  ·  "), key
  end
  return it.listSub
end

local function playedAny(it) return stat(it, "launches") > 0 or stat(it, "last") > 0 or stat(it, "playSecs") > 0 end

-- Region and played filters, then the sort (and reversed).
local function retroList(list)
  local v = view()
  local out = {}
  for _, it in ipairs(list) do
    if it.rom and v.reg[regionOf(it)] and (not v.played or playedAny(it)) then out[#out + 1] = it end
  end
  local titles = ctx.titles
  local byRecent = titles.byRecent
  -- titles.byTitle's order with its lower-cased keys read once (no call in the comparison: a
  -- thousand ROMs took ~150 ms with one)
  for _, it in ipairs(out) do
    local t = it.title
    if it.sortFor ~= t then it.sortKey, it.sortFor, it.nameKey = t:lower(), t, nil end
  end
  local function byKey(a, b)
    local x, y = a.sortKey, b.sortKey
    if x ~= y then return x < y end
    return a.id < b.id
  end
  local cmp = byKey
  if v.sort == "region" then
    cmp = function(a, b)
      local x, y = REG_ORDER[a.rom.region], REG_ORDER[b.rom.region]
      if x ~= y then return x < y end
      return byKey(a, b)
    end
  elseif v.sort == "size" then
    cmp = function(a, b)
      local sz = ctx.roms and ctx.roms.shownSize
      local x, y = sz and sz(a) or a.rom.size or 0, sz and sz(b) or b.rom.size or 0
      if x ~= y then return x < y end
      return byKey(a, b)
    end
  elseif v.sort == "recent" then cmp = byRecent
  elseif v.sort == "playtime" then
    local p = {}
    for _, it in ipairs(out) do p[it] = stat(it, "playSecs") end
    cmp = function(a, b)
      if p[a] ~= p[b] then return p[a] > p[b] end
      return byRecent(a, b)
    end
  end
  if cmp == byKey then
    -- by name: the keys (sort key, then ID) sorted as strings, no Lua comparison called
    local keys, byName = {}, {}
    for i, it in ipairs(out) do
      local k = it.nameKey
      if not k then k = it.sortKey .. "\0" .. it.id; it.nameKey = k end
      keys[i], byName[k] = k, it
    end
    table.sort(keys)
    for i, k in ipairs(keys) do out[i] = byName[k] end
  else
    table.sort(out, cmp)
  end
  if v.desc then
    local n = #out
    for i = 1, math.floor(n / 2) do out[i], out[n + 1 - i] = out[n + 1 - i], out[i] end
  end
  return out
end

-- Built Retro lists (buildLibrary), by viewKey: { list, n, gen, total, items }.
sorted = {}
-- The Retro view as a key: system, sort, reversed, regions shown, played only.
viewKey = function()
  local v = view()
  local rg = ""
  for _, r in ipairs(REGIONS) do if v.reg[r] then rg = rg .. REG_LETTER[r] end end
  return table.concat({ lib.sys or "*", v.sort, v.desc and "1" or "0", rg, v.played and "1" or "0" }, ":")
end

-- The Retro list of lib.sys and its view, no search: kept (sorted), built when missing or stale
-- (st.allRoms, its length or st.listsGen changed). Returns { items, total, ... }: items are not
-- to be changed (they become lib.items).
-- A kept Retro list still good: the same ROM list (table and length), st.listsGen, and the play
-- stats and Recent ranks (titles.orderGen: the recent, play time and played-only views use them).
local function retroFresh(c)
  local og = ctx.titles.orderGen and ctx.titles.orderGen() or 0
  return c and c.list == st.allRoms and c.n == #(st.allRoms or {}) and c.gen == st.listsGen and c.og == og
end

local function retroBuilt()
  local key = viewKey()
  local c = sorted[key]
  if retroFresh(c) then return c end
  local tab = lib.tab
  lib.tab = "retro" -- (baseList and view read lib's tab and system)
  local ok, src = pcall(baseList, "retro")
  lib.tab = tab
  if not ok then error(src, 0) end
  local total = #src
  c = { list = st.allRoms, n = #(st.allRoms or {}), gen = st.listsGen, total = total, items = retroList(src),
        og = ctx.titles.orderGen and ctx.titles.orderGen() or 0 }
  sorted[key] = c
  return c
end

-- While Home has been left alone for WARM_IDLE_MS: one system's Retro list (in its own view) built a
-- second, so opening a system the first time does not wait for it either.
local WARM_IDLE_MS, WARM_GAP_MS = 10000, 1000
local WARM_CHUNK, WARM_CHUNK_GAP_MS = 150, 100 -- (ROMs prepared a step, and the time between)
local warm = { at = 0, done = nil }
local function warmStep()
  local n = now_ms()
  if n < warm.at or st.screen ~= "home" or st.overlay or st.launching or n - (st.lastInputAt or 0) < WARM_IDLE_MS then
    return
  end
  local all = st.allRoms
  if not all or #all == 0 then return end
  -- after the folder check of the boot (a change found there would build the lists again)
  if ctx.roms and ctx.roms.checking and ctx.roms.checking() then return end
  local og = ctx.titles.orderGen and ctx.titles.orderGen() or 0
  if warm.done and warm.done.list == all and warm.done.n == #all and warm.done.gen == st.listsGen and warm.done.og == og then
    return
  end
  warm.at = n + WARM_GAP_MS
  romsOf("") -- (the index by system)
  local keys = {}
  for k in pairs(sysIndex.by) do keys[#keys + 1] = k end
  table.sort(keys)
  local sys0 = lib.sys
  for _, k in ipairs(keys) do
    lib.sys = k
    if not views then loadViews() end
    local had = views[k] ~= nil -- (a view made here only to build is not kept: settings.txt stays)
    local key = viewKey()
    local c = sorted[key]
    if not retroFresh(c) then
      -- first, a run of the system's ROMs at a time: the region from the file name and the sort
      -- key (retroList's per-ROM work, ~half of a big system's build), so no step is long (the
      -- whole of Amiga's 1,592 was ~385 ms on the Vita); then the build, mostly the sort
      local items = sysIndex.by[k] or {}
      local p = warm.prep
      if not (p and p.k == k and p.list == items) then -- (another system, or its list made again)
        p = { k = k, list = items, i = 1, ms = 0 }
        warm.prep = p
      end
      local at = p.i
      if at <= #items then
        local t0 = now_ms()
        local last = math.min(#items, at + WARM_CHUNK - 1)
        for i = at, last do
          local it = items[i]
          if it.rom then regionOf(it) end
          local t = it.title
          if t and it.sortFor ~= t then it.sortKey, it.sortFor, it.nameKey = t:lower(), t, nil end
          if t and not it.nameKey then it.nameKey = it.sortKey .. "\0" .. it.id end
        end
        p.i = last + 1
        if not had then views[k] = nil end
        lib.sys = sys0
        warm.at = n + WARM_CHUNK_GAP_MS
        p.ms = p.ms + (now_ms() - t0)
        return
      end
      local t0 = now_ms()
      local ok, err = pcall(retroBuilt)
      if not had then views[k] = nil end
      lib.sys = sys0
      if not ok then log("library: warm " .. k .. ": " .. tostring(err)); warm.at = n + 60000
      else log(string.format("library: warmed retro/%s in %d ms (and %d ms before, in steps)", k, now_ms() - t0, p.ms)) end
      warm.prep = nil
      return
    end
    if not had then views[k] = nil end
  end
  lib.sys = sys0
  warm.prep = nil -- (a system built meanwhile by the user, or gone: nothing to go on with)
  warm.done = { list = all, n = #all, gen = st.listsGen, og = ctx.titles.orderGen and ctx.titles.orderGen() or 0 }
end

local function rsortName(k)
  return (k == "name" and L.romSortName) or (k == "region" and L.romSortRegion) or (k == "size" and L.romSortSize)
    or (k == "recent" and L.sortRecent) or L.libSortTime
end

---------------------------------------------------------------- selection and scrolling

local function maxScroll()
  if #lib.items == 0 then return 0 end
  local rows = math.floor((#lib.items - 1) / G.cols) + 1
  return math.max(0, (rows - 1) * G.py + G.cell - (G.bottom - G.top))
end

local function libScrollTo(snap)
  local r = math.floor((lib.sel[lib.tab] - 1) / G.cols)
  local top = r * G.py
  if top < lib.scrollT then lib.scrollT = top
  elseif G.top + top + G.cell - lib.scrollT > G.bottom then lib.scrollT = G.top + top + G.cell - G.bottom end
  if snap then lib.scroll = lib.scrollT end
end

-- The All tab with no search, sorted by S.libSort: kept while the three lists (the same tables, the
-- same lengths), st.listsGen (hidden, renamed, removed...), the sort and titles.orderGen (play
-- stats, Recent ranks) stay the same. One list of the items (lib.items itself: never changed in place).
local allSorted = nil
local CUSTOM_FILTER = 300 -- more titles in a category than this: buildLibrary filters this list
local function allBuilt()
  local g, a, r = st.allGames or {}, st.allApps or {}, st.allRoms or {}
  local og = ctx.titles.orderGen and ctx.titles.orderGen() or 0
  local c = allSorted
  if c and c.g == g and c.a == a and c.r == r and c.ng == #g and c.na == #a and c.nr == #r
    and c.gen == st.listsGen and c.sort == S.libSort and c.og == og then
    return c, true
  end
  local src = baseList("all")
  local total = #src
  sortItems(src, S.libSort)
  og = ctx.titles.orderGen and ctx.titles.orderGen() or 0 -- (after: the sort may read the stats a first time)
  c = { g = g, a = a, r = r, ng = #g, na = #a, nr = #r, gen = st.listsGen, sort = S.libSort, og = og,
        total = total, items = src }
  allSorted = c
  return c, false
end

-- Fill lib.items for the tab, the search and the sort. keepId: the title to keep selected (else the
-- one this tab had); first: when that title is not in the list, select the first one.
local function buildLibrary(keepId, first)
  local t0 = now_ms()
  refreshTabs()
  if not isTab(lib.tab) then lib.tab = "games" end -- the last PSP or hidden title went
  local t = lib.tab
  local t1 = now_ms()
  local q = lib.query:lower()
  -- Retro or All without a search: the list built last time (for Retro: this system and view), while
  -- nothing it depends on changed (retroBuilt, allBuilt), itself: lib.items is only read
  local src, t2, kept
  local cats = ctx.categories
  local set, setN
  if t == "custom" and q == "" and cats then set, setN = cats.memberSet(lib.cat) end
  if set and setN > CUSTOM_FILTER then
    -- a big category (or All of them): the kept All list (sorted already) with only its titles,
    -- one lookup each: 6,982 titles were 373 ms looked up and sorted, this way ~20 ms
    local all = allBuilt()
    local out = {}
    for _, v in ipairs(all.items) do if set[v.id] then out[#out + 1] = v end end
    src = out
    lib.total = #out
    t2 = now_ms()
  elseif (t == "retro" or t == "all") and q == "" then
    local c = t == "retro" and retroBuilt() or allBuilt()
    kept = c
    lib.total = c.total
    t2 = now_ms()
    src = c.items -- (not copied: a copy of 7,000 took 48 ms; lib.items is never changed in place)
  else
    src = baseList(t)
    lib.total = #src
    t2 = now_ms()
    if q ~= "" then
      local out = {}
      for _, it in ipairs(src) do if matches(it, q) then out[#out + 1] = it end end
      src = out
    end
    if t == "retro" then src = retroList(src) else sortItems(src, S.libSort) end
  end
  local t3 = now_ms()
  lib.items = src
  G = listMode() and LIST or (t == "custom" and CGRID) or GRID
  keepId = keepId or lib.selId[t]
  local found = false
  if keepId and kept and kept.opened then -- (a list kept and shown before: where each ID is, worked out once)
    if not kept.pos then
      local pos = {}
      for i, v in ipairs(src) do pos[v.id] = i end
      kept.pos = pos
    end
    local i = kept.pos[keepId]
    if i then lib.sel[t], found = i, true end
  elseif keepId then
    for i, v in ipairs(src) do if v.id == keepId then lib.sel[t], found = i, true; break end end
  end
  if kept then kept.opened = true end
  if not found and first then lib.sel[t] = 1 end
  lib.sel[t] = clamp(lib.sel[t] or 1, 1, math.max(1, #src))
  lib.selId[t] = src[lib.sel[t]] and src[lib.sel[t]].id or nil
  drag.mode = nil
  lib.scrollT = 0
  libScrollTo(true)
  ctx.background.request(ctx.home.current())
  ctx.input.panelChanged()
  local took = now_ms() - t0
  if took >= 50 then -- a build the user waits for: where its time went
    log(string.format("library: %s%s, %d items in %d ms (tabs %d, list %d, filter and sort %d, rest %d)", t,
      t == "retro" and ("/" .. tostring(lib.sys or "*")) or "", #src, took, t1 - t0, t2 - t1, t3 - t2, now_ms() - t3))
  end
end

-- Focus on the grid or the toolbar ("grid" | "bar").
local function setFocus(f)
  if lib.focus == f then return end
  lib.focus = f
  ctx.input.panelChanged()
end

local function libSelect(k)
  if #lib.items == 0 then return end
  k = clamp(k, 1, #lib.items)
  if k == lib.sel[lib.tab] then return end
  lib.sel[lib.tab] = k
  lib.selId[lib.tab] = lib.items[k].id
  libScrollTo(false)
  ctx.background.request(ctx.home.current())
  ctx.input.panelChanged() -- a held finger's tile or hint now means something else (see the top)
end

-- After touch scrolling: a selection scrolled out of sight moves to the nearest row in sight,
-- in the same column, so the pad carries on from what is on screen. own: the finger that is down
-- caused it (it caught the glide) and keeps its drag.
local function selectVisible(own)
  local n = #lib.items
  if n == 0 then return end
  local k = lib.sel[lib.tab]
  local r, c = math.floor((k - 1) / G.cols), (k - 1) % G.cols
  local s = lib.scrollT
  local first = math.ceil(s / G.py - 0.001)
  local last = math.max(first, math.floor((s + G.bottom - G.top - G.cell) / G.py + 0.001))
  local to
  if r < first then to = first * G.cols + c + 1 elseif r > last then to = last * G.cols + c + 1 end
  if not to then return end
  to = math.min(to, n)
  lib.sel[lib.tab], lib.selId[lib.tab] = to, lib.items[to].id
  ctx.background.request(ctx.home.current())
  if not own then ctx.input.panelChanged() end
end

---------------------------------------------------------------- tabs, sort, search

-- A tab is the filter: the choice is saved (save == false: not).
-- Retro's systems in L/R order: "*" (All), then each system with games (roms.systems order).
local function retroSystems()
  local out = { "*" }
  for _, sy in ipairs(ctx.roms and ctx.roms.systems() or {}) do out[#out + 1] = sy.key end
  return out
end

-- Retro at another system (L/R, the strip): each system keeps the game selected there last.
lib.sysSel = {}
local function setRetroSystem(key)
  local cur = lib.items[lib.sel.retro]
  if lib.tab == "retro" and cur then lib.sysSel[lib.sys or "*"] = cur.id end
  local new = key ~= "*" and key or nil
  if new == lib.sys and lib.tab == "retro" then return end
  lib.sys, lib.t, lib.scrollT, lib.scroll = new, 0, 0, 0
  lib.selId.retro = lib.sysSel[key] or nil
  buildLibrary(lib.sysSel[key] or nil, true)
end

-- Custom at another category (L/R, the strip): each one keeps the title selected there last.
lib.catSel = {}
local function setCategory(key)
  local cur = lib.items[lib.sel.custom or 1]
  if lib.tab == "custom" and cur then lib.catSel[lib.cat or "*"] = cur.id end
  local new = key ~= "*" and key or nil
  if new == lib.cat and lib.tab == "custom" then return end
  lib.cat, lib.t, lib.scrollT, lib.scroll = new, 0, 0, 0
  lib.selId.custom = lib.catSel[key] or nil
  buildLibrary(lib.catSel[key] or nil, true)
end

local function libSwitchTab(t, save)
  if not isTab(t) then return end
  if save ~= false and S.libFilter ~= t then
    S.libFilter = t
    ctx.settings.save()
  end
  if t == lib.tab then return end
  lib.tab = t
  lib.t = 0
  buildLibrary()
end

local function setSort(key)
  local cur = ctx.home.current()
  if S.libSort ~= key then
    S.libSort = key
    ctx.settings.save()
  end
  buildLibrary(cur and cur.id)
end

-- A new search keeps the selected title when it matches (else the first result); clearing it keeps
-- the title picked in the results, or goes back to the one selected before the search.
local function setQuery(q)
  q = tostring(q or ""):gsub("%c", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if q == lib.query then return end
  local cur = ctx.home.current()
  local was = lib.query
  lib.query, lib.t = q, 0
  if q == "" then
    buildLibrary((cur and cur.id) or lib.preSearchId)
  else
    if was == "" then lib.preSearchId = cur and cur.id end
    buildLibrary(cur and cur.id, true)
  end
end

-- The system keyboard. Input is held back while it is up and then until everything is let go
-- (input.setBlocked; touches still reach the app under the keyboard).
local kb = nil -- { at } while the keyboard is up for a search

local function startSearch()
  if kb or not Keyboard or not Keyboard.start then return end
  if lib.menu then lib.menu = nil; ctx.input.panelChanged() end
  local ok, err = pcall(Keyboard.start, L.libSearchTitle, lib.query, 40, TYPE_DEFAULT, MODE_TEXT)
  if not ok then log("library: keyboard: " .. tostring(err)); return end
  kb = { at = now_ms() }
  ctx.input.setBlocked(true, "library")
end

local function stepKeyboard()
  if not kb then return end
  local ok, state = pcall(Keyboard.getState)
  local done = not ok or state == FINISHED or state == CANCELED
    or (state ~= RUNNING and now_ms() - kb.at > 1000) -- it never came up
  if not done then return end
  local typed
  if state == FINISHED then
    local okI, s = pcall(Keyboard.getInput)
    if okI then typed = s end
  end
  pcall(Keyboard.clear)
  kb = nil
  ctx.input.setBlocked(false, "library")
  if typed ~= nil then
    setFocus("grid") -- on to the results
    setQuery(typed)
  end
end

---------------------------------------------------------------- the Sort and filter menu

local MENU_ROWS = 9 -- rows shown per column; a longer one (the systems) scrolls

local function menuCols()
  if lib.tab == "retro" then return { SORTS, lib.tabs, sysKeys() } end
  return { SORTS, lib.tabs }
end

local function indexAt(list, v) return indexOf(list, v) or 1 end

local function openMenu()
  lib.menu = { col = 1, rows = { indexAt(SORTS, S.libSort), indexAt(lib.tabs, lib.tab), indexAt(sysKeys(), lib.sys or "*") },
               top = { 1, 1, 1 }, t = 0 }
  ctx.input.panelChanged()
end

local function closeMenu()
  if not lib.menu then return end
  lib.menu = nil
  ctx.input.panelChanged()
end

local function menuChoose(col, row)
  local v = menuCols()[col][row]
  closeMenu()
  if not v then return end
  if col == 1 then setSort(v)
  elseif col == 2 then libSwitchTab(v)
  else
    local cur = ctx.home.current()
    lib.sys = v ~= "*" and v or nil
    lib.t = 0
    buildLibrary(cur and cur.id)
  end
end

---------------------------------------------------------------- the Retro Menu panel

-- A sheet at the right (Triangle in Retro, or a tap on the header): Search, Sort by (again on the
-- chosen sort reverses it), the region and played filters, List or Grid, the system, and the
-- selected game's own Options. A choice applies at once and the panel stays; Back, Triangle,
-- SELECT or START close it. lib.panel = { sel, top, t, rows }.
local PANEL_X, PANEL_ROW, PANEL_TOP, PANEL_BOTTOM = 600, 30, 66, 482

local function panelRows()
  local v = view()
  local rows = {}
  -- the selected game first: Add to / Remove from Favourites (Options needs two more presses)
  local cur = lib.items[lib.sel[lib.tab]]
  if cur then
    rows[1] = { kind = "fav", label = ctx.titles.favs[cur.id] and L.removeFav or L.addFav }
    -- its controls guide (a computer's mouse and keyboard on the pad: roms.lua)
    local ok, ctl = pcall(function() return cur.rom and ctx.roms.controlsFor(cur) end)
    if ok and ctl then rows[#rows + 1] = { kind = "ctl", label = L.ctlTitle } end
  end
  rows[#rows + 1] = { kind = "search", label = L.romSearchDots }
  if lib.query ~= "" then rows[#rows + 1] = { kind = "clear", label = L.libClearSearch } end
  rows[#rows + 1] = { kind = "head", label = L.libSortBy }
  for _, k in ipairs(RSORTS) do rows[#rows + 1] = { kind = "sort", key = k, label = rsortName(k) } end
  rows[#rows + 1] = { kind = "head", label = L.romFilters }
  local regName = { us = L.romRegUs .. " / " .. L.romRegWorld, eu = L.romRegEu, jp = L.romRegJp, other = L.romRegOther }
  for _, r in ipairs(REGIONS) do rows[#rows + 1] = { kind = "reg", key = r, label = regName[r] } end
  rows[#rows + 1] = { kind = "played", label = L.romPlayedOnly }
  rows[#rows + 1] = { kind = "head", label = L.romViewHead }
  rows[#rows + 1] = { kind = "grid", key = false, label = L.romViewList }
  rows[#rows + 1] = { kind = "grid", key = true, label = L.romViewGrid }
  local keys = sysKeys()
  if #keys > 2 then
    rows[#rows + 1] = { kind = "head", label = L.romSystem }
    for _, k in ipairs(keys) do rows[#rows + 1] = { kind = "sys", key = k, label = sysName(k) } end
  end
  if lib.items[lib.sel[lib.tab]] then
    rows[#rows + 1] = { kind = "head", label = "" }
    rows[#rows + 1] = { kind = "opts", label = L.romGameOptions }
  end
  return rows
end

local function panelOn(r)
  local v = view()
  if r.kind == "sort" then return v.sort == r.key
  elseif r.kind == "reg" then return v.reg[r.key]
  elseif r.kind == "played" then return v.played
  elseif r.kind == "grid" then return v.grid == r.key
  elseif r.kind == "sys" then return (lib.sys or "*") == r.key end
  return false
end

-- The first row that is not a heading, from i going dir.
local function panelStep(rows, i, dir)
  local j = i + dir
  while rows[j] and rows[j].kind == "head" do j = j + dir end
  return rows[j] and j or i
end

local function openPanel()
  local rows = panelRows()
  local sel = 1
  for i, r in ipairs(rows) do if r.kind == "sort" and panelOn(r) then sel = i end end
  lib.panel = { rows = rows, sel = sel, top = 1, t = 0 }
  ctx.input.panelChanged()
end

local function closePanel()
  if not lib.panel then return end
  lib.panel = nil
  ctx.input.panelChanged()
end

local function panelChoose(i)
  local p = lib.panel
  local r = p and p.rows[i]
  if not r or r.kind == "head" then return end
  p.sel = i
  local v = view()
  local cur = ctx.home.current()
  if r.kind == "search" then closePanel(); startSearch(); return
  elseif r.kind == "clear" then setQuery("")
  elseif r.kind == "opts" then closePanel(); ctx.overlays.openOptions(cur); return
  elseif r.kind == "ctl" then
    local ok, rows, who = pcall(ctx.roms.controlsFor, cur)
    closePanel()
    if ok and rows then ctx.overlays.openRows(cur, rows, who) end
    return
  elseif r.kind == "fav" then
    if cur then ctx.titles.toggleFav(cur) end
  elseif r.kind == "sort" then
    if v.sort == r.key then v.desc = not v.desc else v.sort, v.desc = r.key, false end
  elseif r.kind == "reg" then
    local n = 0
    for _, x in ipairs(REGIONS) do if v.reg[x] then n = n + 1 end end
    if not (v.reg[r.key] and n == 1) then v.reg[r.key] = not v.reg[r.key] end -- one region stays on
  elseif r.kind == "played" then v.played = not v.played
  elseif r.kind == "grid" then v.grid = r.key
  elseif r.kind == "sys" then lib.sys = r.key ~= "*" and r.key or nil end
  saveViews()
  lib.t = (r.kind == "grid" or r.kind == "sys") and 0 or lib.t
  buildLibrary(cur and cur.id)
  -- the rows may change (Clear search goes, Options for this game comes or goes): keep the place
  local key, kind = r.key, r.kind
  p.rows = panelRows()
  p.sel = math.min(p.sel, #p.rows)
  for j, x in ipairs(p.rows) do if x.kind == kind and x.key == key then p.sel = j end end
  if p.rows[p.sel].kind == "head" then p.sel = panelStep(p.rows, p.sel, 1) end
end

-- A small solid triangle, pointing up (dir -1) or down (dir 1), centred on x, y.
local function drawTri(x, y, dir, c)
  for i = 0, 4 do
    local w = dir < 0 and i or (4 - i)
    Graphics.fillRect(x - w - 1, x + w + 1, y - 3 + i, y - 2 + i, c)
  end
end

local function drawPanel()
  local p = lib.panel
  local ui = ctx.ui
  local hit = ui.hit
  local e = easeOut(p.t)
  local x0 = PANEL_X + (W - PANEL_X) * 0.25 * (1 - e)
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 110 * e))
  hit(0, 0, W, H, closePanel) -- a tap outside closes it
  Graphics.fillRect(x0, W, 0, H, withAlpha(16, 18, 26, 245 * e))
  hit(x0, 0, W, H, function() end)
  text(F.head, x0 + 26, 22, L.menu, white(255 * e))
  local rows = p.rows
  local shown = math.floor((PANEL_BOTTOM - PANEL_TOP) / PANEL_ROW)
  if p.sel < p.top then p.top = p.sel elseif p.sel > p.top + shown - 1 then p.top = p.sel - shown + 1 end
  if p.top > 1 and rows[p.top - 1] and rows[p.top - 1].kind == "head" and p.sel - (p.top - 1) < shown then
    p.top = p.top - 1 -- keep a heading with the row under it
  end
  local v = view()
  for i = p.top, math.min(#rows, p.top + shown - 1) do
    local r = rows[i]
    local y = PANEL_TOP + (i - p.top) * PANEL_ROW
    if r.kind == "head" then
      if r.label ~= "" then text(F.meta, x0 + 26, y + 12, r.label:upper(), white(140 * e)) end
    else
      local on = i == p.sel
      if on then ui.pill(x0 + 14, y - 1, W - x0 - 28, white(255 * e)) end
      local fg = on and withAlpha(17, 17, 17, 255 * e) or white(230 * e)
      local tx = x0 + 52
      if r.kind == "reg" or r.kind == "played" then
        Graphics.fillEmptyRect(x0 + 28, x0 + 42, y + 8, y + 22, fg)
        if panelOn(r) then Graphics.drawImage(x0 + 27, y + 7, IMG.i_check, fg) end
      elseif r.kind == "sort" then
        if panelOn(r) then drawTri(x0 + 35, y + 15, v.desc and 1 or -1, on and fg or withAlpha(110, 170, 255, 255 * e)) end
      elseif r.kind == "grid" or r.kind == "sys" then
        if panelOn(r) then Graphics.drawImage(x0 + 27, y + 7, IMG.i_check, fg) end
      elseif r.kind == "fav" then
        local cur = lib.items[lib.sel[lib.tab]]
        if cur and ctx.titles.favs[cur.id] then Graphics.drawImage(x0 + 26, y + 6, IMG.fav, white(255 * e)) end
      else
        tx = x0 + 28
      end
      text(F.status, tx, y + 15 - F.status.size / 2 - 2, fitText(F.status, r.label, W - tx - 30), fg)
      local idx = i
      hit(x0 + 14, y, W - 14, y + PANEL_ROW - 1, function() panelChoose(idx) end)
    end
  end
  if #rows > shown then -- where the shown rows are
    local bh = shown * PANEL_ROW
    local kh = math.max(20, bh * shown / #rows)
    local ky = PANEL_TOP + (bh - kh) * (p.top - 1) / (#rows - shown)
    Graphics.fillRect(W - 8, W - 5, ky, ky + kh, white(110 * e))
  end
  ui.drawHints({ { { IMG.g_triangle }, L.close }, { { ui.enterGlyph() }, L.select } }, nil, nil, e)
end

local function panelInput(P)
  local p = lib.panel
  local sel = p.sel
  if P.up then p.sel = panelStep(p.rows, p.sel, -1) end
  if P.down then p.sel = panelStep(p.rows, p.sel, 1) end
  if P.enter then if p.sel == sel then panelChoose(p.sel) end
  elseif P.back or P.tri or P.select or P.start then closePanel() end
end

---------------------------------------------------------------- open and close

-- sys: a system (roms.lua key): open at Retro, that system (a system tile on Home, or its Options'
-- Open). Without one: the tab of the Home row; from a game (its Options' Game Library) with that
-- game selected, a ROM at its own system.
local ROW_TAB = { favs = "favs", custom = "custom", games = "games", ports = "ports", psp = "psp", ps1 = "ps1", emu = "retro", apps = "apps" }
local function openLibrary(sys)
  local from = st.screen == "home" and ctx.home.current()
  if not sys and from and from.sys then sys = from.sys end
  -- from a game's Options (Game Library): that game selected, a ROM at its own system
  local keep = from and not from.lib and from.id or nil
  if not sys and from and from.rom then sys = from.rom.system end
  st.screen = "library"
  if sys then lib.sys = sys end
  refreshTabs()
  -- the tab of the row it was opened from (Vita Games -> Vita Games, PSP -> PSP...); the tab
  -- used last (S.libFilter) only when that row has none in the library
  local f = sys and "retro" or ROW_TAB[st.tab]
  if st.tab == "recent" and from and not from.lib then -- Recently Played: the game's own tab
    f = from.psp and (from.platform == "PS1" and "ps1" or "psp")
      or ((from.kind == "ports" or from.kind == "games" or from.kind == "demos") and "ports") or "games"
  end
  if not isTab(f) then f = S.libFilter end
  if not isTab(f) then f = "games" end
  -- from a category's tile on Home (its Custom row): that category
  if f == "custom" and from and from.catKey then lib.cat, keep = from.catKey, nil end
  lib.tab, lib.t, lib.query, lib.focus, lib.menu, lib.preSearchId, lib.panel = f, 0, "", "grid", nil, nil, nil
  buildLibrary(keep)
end

-- The library at Custom, at this category (a category's tile on Home, its Options' Open).
local function openCategory(key)
  if st.screen ~= "library" then
    st.screen = "library"
    lib.t, lib.query, lib.focus, lib.menu, lib.preSearchId, lib.panel = 0, "", "grid", nil, nil, nil
  end
  lib.cat = key
  refreshTabs()
  if not isTab("custom") then lib.tab = isTab(S.libFilter) and S.libFilter or "games"; buildLibrary(); return end
  lib.tab = "custom"
  lib.selId.custom = lib.catSel[key] or nil
  buildLibrary(lib.catSel[key] or nil, true)
end

-- Back from a game launched here (splash.lua's quick return): that tab, system and search, the
-- game selected (or the first title when it is gone). Clearing the search keeps that game.
local function reopen(tab, sys, id, query)
  st.screen = "library"
  if tab == "custom" then lib.cat = sys else lib.sys = sys end -- (sys: Custom's category)
  refreshTabs()
  if not isTab(tab) then tab = isTab(S.libFilter) and S.libFilter or "games" end
  lib.tab, lib.t, lib.query, lib.focus, lib.menu, lib.preSearchId, lib.panel = tab, 0, query or "", "grid", nil, id, nil
  buildLibrary(id, lib.query ~= "")
end

-- The items in sight once the grid (or list) has settled, the selected one first, then the nearest
-- ones, at most max: what the quick return's splash reads before the library shows (index.lua).
local function visibleItems(max)
  local items, cur = lib.items, lib.sel[lib.tab] or 1
  local r0 = math.max(0, math.floor(lib.scroll / G.py))
  local r1 = math.floor((lib.scroll + G.bottom - G.top) / G.py)
  local first, last = r0 * G.cols + 1, math.min(#items, (r1 + 1) * G.cols)
  local out = {}
  if items[cur] then out[1] = items[cur] end
  for d = 1, last - first do
    for _, k in ipairs({ cur - d, cur + d }) do
      if #out >= max then return out end
      if k >= first and k <= last and items[k] then out[#out + 1] = items[k] end
    end
  end
  return out
end

local function closeLibrary()
  lib.menu, lib.panel, lib.focus, drag.mode = nil, nil, "grid", nil
  st.screen = "home"
  ctx.home.enter()
end

-- Back to a tab and the title selected in each tab after a launch that was taken back (splash.lua):
-- showing the launched title and hiding it again built the grid again, and could take its tab away
-- for a moment (the last hidden title). tab: the tab then; ids: a copy of lib.selId then. Only
-- while the library is in front; the grid is not built again when it is as it was.
local function restoreView(tab, ids)
  if st.screen ~= "library" then return end
  for t in pairs(lib.selId) do lib.selId[t] = nil end
  for t, id in pairs(ids) do lib.selId[t] = id end
  refreshTabs()
  local cur = lib.items[lib.sel[lib.tab]]
  if lib.tab == tab and cur and cur.id == ids[tab] then return end
  if isTab(tab) then lib.tab = tab end
  buildLibrary(ids[lib.tab])
end

---------------------------------------------------------------- touch scrolling

-- Past either end the grid follows the finger less and less (at most 80 px).
local function rubber(s)
  local top = maxScroll()
  if s < 0 then return -math.min(80, -s * 0.35) end
  if s > top then return top + math.min(80, (s - top) * 0.35) end
  return s
end

-- own: see selectVisible
local function endDrag(own)
  drag.mode, drag.vel = nil, 0
  lib.scrollT = clamp(lib.scrollT, 0, maxScroll()) -- lib.scroll eases back inside the ends
  selectVisible(own)
end

-- The finger, while the library has the input (from libraryInput).
local function gridTouch()
  local t = ctx.input.touch
  if t.active and t.t0 ~= drag.t0 then
    drag.t0 = t.t0
    drag.zone = t.y0 >= DRAG_TOP and t.y0 < DRAG_BOTTOM
    if drag.zone and drag.mode == "glide" then
      endDrag(true) -- a finger on a moving grid stops it: that touch is no tap, but it may drag
      t.claimed = "library"
    end
  end
  if t.active and drag.mode ~= "drag" and drag.zone and t.moved then
    drag.mode, drag.y0, drag.s0 = "drag", t.y, lib.scroll
    t.claimed = "library"
  end
  if drag.mode ~= "drag" then return end
  if t.active then
    lib.scroll = rubber(drag.s0 - (t.y - drag.y0))
    lib.scrollT = lib.scroll
  elseif lib.scroll < 0 or lib.scroll > maxScroll() or math.abs(t.vy) < 80 then
    endDrag()
  else
    drag.mode, drag.vel = "glide", -t.vy
  end
end

-- k: seconds since the last frame
local function stepDrag(k)
  if drag.mode == "drag" then
    -- the finger went away while something else had the input (a panel, the keyboard)
    if not ctx.input.touch.active or st.screen ~= "library" or st.overlay or lib.menu or lib.panel then endDrag() end
  elseif drag.mode == "glide" then
    local top = maxScroll()
    local s = lib.scrollT + drag.vel * k
    drag.vel = drag.vel * math.exp(-4.5 * k)
    if s <= 0 or s >= top then s, drag.vel = clamp(s, 0, top), 0 end
    lib.scrollT, lib.scroll = s, s
    if math.abs(drag.vel) < 25 or st.screen ~= "library" then endDrag() end
  end
end

---------------------------------------------------------------- drawing

-- A toolbar pill: icon and label, focused (white) or not; returns its width.
local function barPill(x, y, w, icon, label, on, e)
  local ui = ctx.ui
  local fg = on and withAlpha(17, 17, 17, 255 * e) or white(235 * e)
  ui.pill(x, y, w, on and white(255 * e) or white(44 * e))
  Graphics.drawImage(x + 14, y + 7, icon, fg)
  text(F.meta, x + 40, y + 16 - F.meta.size / 2 - 2, label, fg)
end

-- tabsEnd: where the tabs end (the toolbar keeps clear of them, the chip shortens).
-- the toolbar's taps (made once, not a closure per frame)
local function tapSort() lib.bar = 2; openMenu() end
local function tapSearch() lib.bar = 1; startSearch() end
local function tapClear() setQuery("") end

local function drawToolbar(e, tabsEnd)
  local hit = ctx.ui.hit
  local y = BAR_Y
  local focus = lib.focus == "bar" and not lib.menu
  -- Sort and filter, at the right
  local sortLabel = sortName(S.libSort)
  local sw = 40 + textWidth(F.meta, sortLabel) + 16
  local sx = W - 30 - sw
  barPill(sx, y, sw, IMG.i_sort, sortLabel, focus and lib.bar == 2, e)
  hit(sx, y - 6, sx + sw, y + 38, tapSort)
  -- Search, or the chip of the search: tap it to change the search, its cross to clear it
  local right = sx - 10
  if lib.query == "" then
    local w = 40 + textWidth(F.meta, L.libSearch) + 16
    barPill(right - w, y, w, IMG.i_search, L.libSearch, focus and lib.bar == 1, e)
    hit(right - w, y - 6, right, y + 38, tapSearch)
  else
    local room = right - math.max((tabsEnd or 0) + 20, 0) - 80 -- for the text, beside the icons
    local label = string.format(L.libResultsFor, fitText(F.meta, lib.query, 150))
    if textWidth(F.meta, label) > room then -- many tabs, or long tab names: only the search
      label = '"' .. fitText(F.meta, lib.query, math.max(room - textWidth(F.meta, '""'), 40)) .. '"'
    end
    local w = 40 + textWidth(F.meta, label) + 40
    local x = right - w
    local on = focus and lib.bar == 1
    barPill(x, y, w, IMG.i_search, label, on, e)
    Graphics.drawImage(x + w - 28, y + 8, IMG.i_close, on and withAlpha(17, 17, 17, 255 * e) or white(235 * e))
    hit(x, y - 6, x + w - 36, y + 38, tapSearch)
    hit(x + w - 36, y - 6, x + w + 4, y + 38, tapClear)
  end
end

local function drawMenu()
  local m = lib.menu
  local ui = ctx.ui
  local hit = ui.hit
  local e = easeOut(m.t)
  local cols = menuCols()
  local rows = 0
  for _, col in ipairs(cols) do rows = math.max(rows, math.min(#col, MENU_ROWS)) end
  local pw, ph = MENU_PAD * 2 + MENU_COL_W * #cols + 12 * (#cols - 1), 44 + rows * MENU_ROW_H + 10
  local px, py = W - 30 - pw, BAR_Y + 42 + 8 * (1 - e)
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 90 * e))
  hit(0, 0, W, H, closeMenu) -- a tap outside closes it
  Graphics.drawScaleImage(px, py, IMG.modal_s, pw / 560, ph / 300, white(255 * e))
  hit(px, py, px + pw, py + ph, function() end)
  for c = 1, #cols do
    local cx = px + MENU_PAD + (c - 1) * (MENU_COL_W + 12)
    text(F.meta, cx + 12, py + 16, (c == 1 and L.libSortBy) or (c == 2 and L.libShow) or L.romSystem, white(150 * e))
    -- a long column scrolls: its first row shown follows the highlight
    local top = m.top[c] or 1
    if m.rows[c] < top then top = m.rows[c] elseif m.rows[c] > top + MENU_ROWS - 1 then top = m.rows[c] - MENU_ROWS + 1 end
    m.top[c] = top
    for r = top, math.min(#cols[c], top + MENU_ROWS - 1) do
      local v = cols[c][r]
      local y = py + 40 + (r - top) * MENU_ROW_H
      local on = (c == m.col and r == m.rows[c])
      local chosen = (c == 1 and v == S.libSort) or (c == 2 and v == lib.tab) or (c == 3 and v == (lib.sys or "*"))
      if on then ui.pill(cx, y, MENU_COL_W, white(255 * e)) end
      local fg = on and withAlpha(17, 17, 17, 255 * e) or white(230 * e)
      if chosen then Graphics.drawImage(cx + 12, y + 8, IMG.i_check, fg) end
      local name = (c == 1 and sortName(v)) or (c == 2 and tabName(v)) or sysName(v)
      text(F.status, cx + 36, y + 16 - F.status.size / 2 - 2, fitText(F.status, name, MENU_COL_W - 44), fg)
      hit(cx, y, cx + MENU_COL_W, y + MENU_ROW_H - 2, function() m.col, m.rows[c] = c, r; menuChoose(c, r) end)
    end
    if #cols[c] > MENU_ROWS then -- where the shown rows are in the column
      local bh = MENU_ROWS * MENU_ROW_H - 4
      local kh = math.max(16, bh * MENU_ROWS / #cols[c])
      local ky = py + 40 + (bh - kh) * (top - 1) / (#cols[c] - MENU_ROWS)
      Graphics.fillRect(cx + MENU_COL_W + 3, cx + MENU_COL_W + 6, ky, ky + kh, white(120 * e))
    end
  end
  ui.drawHints({ { { ui.backGlyph() }, L.close }, { { ui.enterGlyph() }, L.select } }, nil, nil, e)
end

-- What the draw keeps from frame to frame: the count text, the tab list, the hints.
local drawCache = {}

-- Where the tabs must end: left of the toolbar's Search (or its search chip, at its shortest) and
-- Sort pills, with a gap.
-- Retro's header, at the right of the tab row as in PKGj: "<shown> of <all> games · <sort> ▲".
local function retroHeader()
  local v = view()
  local key = table.concat({ #lib.items, lib.total or 0, v.sort, lib.query, L.romOf }, "|")
  if drawCache.rhKey ~= key then
    local t = string.format(L.romOf, #lib.items, lib.total or 0) .. "  ·  " .. string.format(L.sortedBy, rsortName(v.sort))
    if lib.query ~= "" then t = string.format(L.libResultsFor, fitText(F.meta, lib.query, 120)) .. "  ·  " .. t end
    drawCache.rhKey, drawCache.rhText, drawCache.rhW = key, t, textWidth(F.meta, t) + 16
  end
  return drawCache.rhText, drawCache.rhW
end

-- Retro's systems as pills under the tabs (the one in front filled), between the L and R
-- glyphs that step through them; a tap picks one.
-- Custom's categories the same way (custom: true), across the grid's width.
-- A pill's tap: one function per system or category, made once.
local stripTaps = { [true] = {}, [false] = {} }
local function stripTap(custom, key)
  local f = stripTaps[custom][key]
  if not f then
    f = function() if custom then setCategory(key) else setRetroSystem(key) end end
    stripTaps[custom][key] = f
  end
  return f
end
local stripNames, stripWidths = {}, {} -- reused every frame
drawSysStrip = function(e, custom)
  local ui = ctx.ui
  local ss = custom and catKeys() or retroSystems()
  local x, y, cur = LIST_X, STRIP_Y, (custom and lib.cat or lib.sys) or "*"
  local names, widths, ci = stripNames, stripWidths, 1
  for i = #names, #ss + 1, -1 do names[i], widths[i] = nil, nil end
  for i, key in ipairs(ss) do
    if custom then
      names[i] = key == "*" and L.all or ctx.categories.name(key)
    else
      local sy = key ~= "*" and ctx.roms.system(key)
      names[i] = key == "*" and L.all or (sy and sy.short) or key
    end
    widths[i] = textWidth(F.meta, names[i]) + 28
    if key == cur then ci = i end
  end
  -- more than fit: a run that holds the one in front (kept from frame to frame)
  local stripW = custom and (W - 2 * LIST_X) or LIST_W
  local room = stripW - 34 - 30
  local first = clamp(lib.stripFirst or 1, 1, #ss)
  if ci < first then first = ci end
  local function span(a, b) local w = 0; for i = a, b do w = w + widths[i] + 8 end; return w end
  while first < ci and span(first, ci) > room do first = first + 1 end
  lib.stripFirst = first
  Graphics.drawImage(x, y + 6, IMG.g_l, white(150 * e))
  x = x + 34
  for i = first, #ss do
    local w = widths[i]
    if x + w > LIST_X + stripW - 30 then break end
    local key, on = ss[i], i == ci
    if on then ui.pill(x, y, w, white(235 * e)) else ui.pill(x, y, w, white(28 * e)) end
    text(F.meta, x + 14, y + 16 - F.meta.size / 2 - 2, names[i], on and withAlpha(17, 17, 17, 255 * e) or white(200 * e))
    ui.hit(x, y, x + w, y + ui.PILL_H, stripTap(custom == true, key))
    x = x + w + 8
  end
  Graphics.drawImage(x + 2, y + 6, IMG.g_r, white(150 * e))
end

local function drawRetroHeader(e)
  local t, w = retroHeader()
  local x = W - 30 - w
  text(F.meta, x, 64, t, white(170 * e))
  drawTri(W - 36, 72, view().desc and 1 or -1, white(170 * e))
  ctx.ui.hit(x - 8, 50, W - 20, 92, openPanel)
end

local function tabsRoom()
  if lib.tab == "retro" then local _, w = retroHeader(); return W - 30 - w - 24 end
  local sw = 40 + textWidth(F.meta, sortName(S.libSort)) + 16
  local search = lib.query == "" and (40 + textWidth(F.meta, L.libSearch) + 16) or 150
  return W - 30 - sw - 10 - search - 24
end

-- The tab row, never under the toolbar: the FIXED_TABS, then the tab in front when it is another one
-- (ui.rollTabs), and a faint > while a tab further right is not shown (a tap on it goes to that tab).
-- When that does not fit, a run of it that holds the one in front is shown, with a faint < or >
-- where there are more. The run is kept from frame to frame (lib.tabFirst) and only moves to keep
-- the tab in front shown.
local ARROW_W = 22
local switchFns = {} -- a < or > tap: one function per tab, made once
local function switchFn(key)
  local f = switchFns[key]
  if not f then f = function() libSwitchTab(key) end; switchFns[key] = f end
  return f
end
local function drawTabStrip(all)
  local ui = ctx.ui
  local tabs, prevKey, _, moreKey = ui.rollTabs(all, lib.tab, FIXED_TABS)
  local x0, right = 40, tabsRoom()
  local widths, total, cur = {}, 0, 1
  for i, t in ipairs(tabs) do
    widths[i] = textWidth(F.tab, t[2])
    total = total + widths[i] + (i > 1 and 26 or 0)
    if t[1] == lib.tab then cur = i end
  end
  local hit = ui.hit
  if x0 + total + (moreKey and ARROW_W or 0) <= right then
    lib.tabFirst = 1
    local endX = ui.drawTabs(tabs, lib.tab, x0, 60, libSwitchTab)
    if moreKey then
      text(F.tab, endX + 12, 60, ">", white(110))
      hit(endX + 4, 46, endX + 12 + ARROW_W, 90, switchFn(moreKey))
      endX = endX + 12 + textWidth(F.tab, ">")
    end
    return endX
  end
  local function span(a, b) -- width of tabs a..b
    local w = 0
    for i = a, b do w = w + widths[i] + (i > a and 26 or 0) end
    return w
  end
  local room = right - x0 - 2 * ARROW_W
  local first = math.min(lib.tabFirst or 1, cur)
  while first < cur and span(first, cur) > room do first = first + 1 end
  local last = cur
  while last < #tabs and span(first, last + 1) <= room do last = last + 1 end
  while first > 1 and span(first - 1, last) <= room do first = first - 1 end
  lib.tabFirst = first
  local shown = {}
  for i = first, last do shown[#shown + 1] = tabs[i] end
  if first > 1 then
    text(F.tab, x0, 60, "<", white(110))
    hit(x0 - 8, 46, x0 + ARROW_W, 90, switchFn(prevKey or lib.tab))
  end
  local endX = ui.drawTabs(shown, lib.tab, first > 1 and x0 + ARROW_W or x0, 60, libSwitchTab)
  if last < #tabs or moreKey then
    text(F.tab, endX + 12, 60, ">", white(110))
    -- the first tab not shown: one the window cut off, else the hidden one after the row
    hit(endX + 4, 46, endX + 12 + ARROW_W, 90, switchFn(last < #tabs and tabs[last + 1][1] or moreKey))
    endX = endX + 12 + textWidth(F.tab, ">")
  end
  return endX
end

-- A tile's tap: one function per grid index for the whole run (no closure made per tile per frame).
local tileHits = {}
local function tileHit(k)
  local fn = tileHits[k]
  if not fn then
    fn = function()
      setFocus("grid")
      if k == lib.sel[lib.tab] then ctx.splash.launch() else libSelect(k) end
    end
    tileHits[k] = fn
  end
  return fn
end

-- The big letter shown for a moment after Left or Right jumped (lib.jump = { letter, at }).
local function drawJump(e)
  local j = lib.jump
  if not j then return end
  local age = now_ms() - j.at
  if age > 700 then lib.jump = nil; return end
  local a = e * clamp((700 - age) / 250, 0, 1)
  local cx, cy = LIST_X + LIST_W / 2, (LIST.top + LIST.bottom) / 2
  ctx.ui.pill(cx - 44, cy - 16, 88, withAlpha(0, 0, 0, 170 * a))
  textCentered(F.title, cx, cy - 22, j.letter, white(255 * a))
end

-- The Retro list: a row per game (cover, name, system · region · size), only the rows in sight,
-- and the selected game's card at the right.
local function drawList(e, gridFocus, under, panelTop)
  local ui, home = ctx.ui, ctx.home
  local hit = ui.hit
  local items, cur = lib.items, lib.sel[lib.tab]
  local slide = 18 * (1 - e)
  local r0 = math.max(1, math.floor((lib.scroll - slide) / LIST.py))
  local r1 = math.min(#items, math.ceil((lib.scroll - slide + LIST.bottom - LIST.top) / LIST.py) + 1)
  for k = r0, r1 do
    local it = items[k]
    local y = LIST.top + (k - 1) * LIST.py - lib.scroll + slide
    local a = e
    if y < LIST.top then a = a * clamp(1 - (LIST.top - y) / 40, 0, 1) end
    if y + LIST.cell > LIST.bottom then a = a * clamp(1 - (y + LIST.cell - LIST.bottom) / 40, 0, 1) end
    if y + LIST.cell > panelTop then a = a * (1 - under) end
    if a > 0.01 then
      local selected = k == cur
      Graphics.fillRect(LIST_X, LIST_X + LIST_W, y, y + LIST.cell, white((selected and 30 or 14) * a))
      if selected and gridFocus then
        Graphics.fillEmptyRect(LIST_X, LIST_X + LIST_W, y, y + LIST.cell, white(235 * a))
        Graphics.fillEmptyRect(LIST_X + 1, LIST_X + LIST_W - 1, y + 1, y + LIST.cell - 1, white(235 * a))
      end
      drawIcon(ctx.titles.iconOf(it), LIST_X + 8, y + 6, 44, white(255 * a))
      if it.listLabelFor ~= it.title then
        it.listLabel, it.listLabelFor = fitText(F.label, it.title, LIST_W - 96), it.title
      end
      text(F.label, LIST_X + 64, y + 8, it.listLabel, white((selected and 255 or 225) * a))
      text(F.meta, LIST_X + 64, y + 32, subLine(it), white(150 * a))
      if ctx.titles.favs[it.id] then Graphics.drawImage(LIST_X + LIST_W - 26, y + 6, IMG.fav, white(255 * a)) end
      if a > 0.5 then hit(LIST_X, y, LIST_X + LIST_W, y + LIST.cell, tileHit(k)) end
    end
  end
  -- where the rows in sight are in the list
  local top = maxScroll()
  if top > 0 then
    local bh = LIST.bottom - LIST.top
    local kh = math.max(24, bh * bh / (bh + top))
    local ky = LIST.top + (bh - kh) * clamp(lib.scroll / top, 0, 1)
    Graphics.fillRect(LIST_X + LIST_W + 6, LIST_X + LIST_W + 9, ky, ky + kh, white(110 * e))
  end
  -- the icons of the next rows the way the list is going are read ahead (while idle)
  local prefetch = ctx.titles.prefetch
  if prefetch then
    local down = lib.scroll >= (lib.lastScroll or 0)
    lib.lastScroll = lib.scroll
    local from, to = down and r1 + 1 or math.max(1, r0 - 6), down and math.min(#items, r1 + 6) or r0 - 1
    for k = from, to do prefetch(items[k]) end
  end
  -- the selected game
  local it = items[cur]
  if not it then return end
  local x, y0, h = CARD_X, LIST.top, LIST.bottom - LIST.top
  local a = e * (1 - under * 0.6)
  Graphics.drawScaleImage(x, y0, IMG.modal_s, CARD_W / 560, h / 300, white(235 * a))
  local cs = 188
  drawIcon(ctx.titles.iconOf(it), x + (CARD_W - cs) / 2, y0 + 18, cs, white(255 * a))
  local ty = y0 + 18 + cs + 16
  if it.cardFor ~= it.title then
    it.cardLabel, it.cardFor = fitText(F.label, it.title, CARD_W - 36), it.title
  end
  text(F.label, x + 18, ty, it.cardLabel, white(255 * a))
  regionOf(it)
  local line = (it.typeLabel or it.platform or "") .. (it.rom.regionLabel and ("  ·  " .. it.rom.regionLabel) or "")
  text(F.meta, x + 18, ty + 26, fitText(F.meta, line, CARD_W - 36), white(170 * a))
  local sz = sizeText(it)
  if sz ~= "" then text(F.meta, x + 18, ty + 46, sz, white(150 * a)) end
  local stats = home.heroStats(it)
  local n = 0
  for part in stats:gmatch("[^·]+") do
    part = part:gsub("^%s+", ""):gsub("%s+$", "")
    if part ~= "" and n < 2 then
      text(F.meta, x + 18, ty + 66 + n * 20, fitText(F.meta, part, CARD_W - 36), white(150 * a))
      n = n + 1
    end
  end
  drawJump(e)
end

-- The first draw's parts (ms), logged once: what the library's first frame does.
local firstDraw = { done = false }
local function mark(k)
  if firstDraw.done then return end
  local n = now_ms()
  firstDraw[#firstDraw + 1] = string.format("%s %d", k, n - (firstDraw.at or n))
  firstDraw.at = n
end

local function drawLibrary()
  local ui, favs, home = ctx.ui, ctx.titles.favs, ctx.home
  local hit, BIG = ui.hit, home.BIG
  if not firstDraw.done then firstDraw.at, firstDraw.t0 = now_ms(), now_ms() end
  ctx.background.draw(150)
  mark("background")
  local e = easeOut(lib.t)
  text(F.head, 40, 14, L.library, WHITE)
  if drawCache.count ~= #lib.items or drawCache.countFmt ~= L.itemsCount then
    drawCache.count, drawCache.countFmt = #lib.items, L.itemsCount
    drawCache.countText = #lib.items == 1 and L.itemsOne or string.format(L.itemsCount, #lib.items)
  end
  text(F.meta, 40 + textWidth(F.head, L.library) + 14, 23, drawCache.countText, white(150))
  mark("heading")
  ui.drawStatus(18)
  mark("status")
  local tabKey = table.concat(lib.tabs, ",") .. "|" .. tostring(lib.sys) .. "|" .. tostring(lib.cat) .. "|" .. L.all
  if drawCache.tabKey ~= tabKey then
    local tabs = {}
    for i, t in ipairs(lib.tabs) do tabs[i] = { t, tabLabel(t) } end
    drawCache.tabKey, drawCache.tabs = tabKey, tabs
  end
  local tabs = drawCache.tabs
  local tabsEnd = drawTabStrip(tabs)
  mark("tabs")

  local items, cur = lib.items, lib.sel[lib.tab]
  if #items == 0 then
    local head, sub = L.libEmpty, nil
    if lib.query ~= "" then
      head, sub = string.format(L.libNoResults, fitText(F.label, lib.query, 300)), L.libNoResultsHint
    elseif lib.tab == "favs" then
      head, sub = L.noFavs, L.noFavsHint
    elseif lib.tab == "custom" then
      head, sub = L.catEmpty, L.catEmptyHint
    end
    textCentered(F.label, W / 2, 230, head, white(230 * e))
    if sub then textCentered(F.meta, W / 2, 258, sub, white(170 * e)) end
  end
  local gridFocus = lib.focus == "grid" and not lib.menu
  local slide = 18 * (1 - e)
  local under, panelTop = ctx.quickmenu.cover() -- tiles under the see-through quick menu fade
  -- only the rows in sight (and the one fading out above or below): a 2000-title grid costs the
  -- same per frame as a short one
  if G == LIST then
    drawList(e, gridFocus, under, panelTop)
    drawSysStrip(e)
    drawRetroHeader(1)
    if lib.panel then drawPanel(); return end
  end
  mark("list")
  local r0 = math.max(0, math.floor((lib.scroll - slide - 60 - LIB_CELL_H) / LIB_PY))
  local gtop = G.top -- (Custom's grid starts under its strip)
  local r1 = math.ceil((LIB_BOTTOM + 10 - gtop + lib.scroll - slide) / LIB_PY)
  if G == LIST then r1 = r0 - 1 end -- the grid is not drawn
  for k = r0 * LIB_COLS + 1, math.min(#items, (r1 + 1) * LIB_COLS) do
    local it = items[k]
    local r, c = math.floor((k - 1) / LIB_COLS), (k - 1) % LIB_COLS
    local x = LIB_X0 + c * LIB_PX
    local y = gtop + r * LIB_PY - lib.scroll + slide
    if y + LIB_CELL_H > gtop - 60 and y < LIB_BOTTOM + 10 then
      local a = e
      if y < gtop then a = a * clamp(1 - (gtop - y) / 50, 0, 1) end
      if y + LIB_TILE > LIB_BOTTOM then a = a * clamp(1 - (y + LIB_TILE - LIB_BOTTOM) / 60, 0, 1) end
      if y + LIB_TILE + 26 > panelTop then a = a * (1 - under) end
      if a > 0.01 then
        local selected = (k == cur)
        local kk = LIB_TILE / BIG
        if selected then Graphics.drawScaleImage(x - 24 * kk, y - 24 * kk, IMG.shadow, kk, kk, white(230 * a)) end
        drawIcon(ctx.titles.iconOf(it), x, y, LIB_TILE, white(255 * a))
        if favs[it.id] then Graphics.drawImage(x + LIB_TILE - 16, y - 6, IMG.fav, white(255 * a)) end
        if selected and gridFocus then Graphics.drawScaleImage(x - 8 * kk, y - 8 * kk, IMG.selframe, kk, kk, white(255 * a)) end
        if not it.libLabel then
          it.libLabel = fitText(F.meta, it.title, LIB_PX - 6)
          it.libLabelW = textWidth(F.meta, it.libLabel)
        end
        text(F.meta, x + LIB_TILE / 2 - it.libLabelW / 2, y + LIB_TILE + 8, it.libLabel, white((selected and 255 or 150) * a))
        if a > 0.5 then hit(x, y, x + LIB_TILE, y + LIB_TILE, tileHit(k)) end
      end
    end
  end
  mark("grid")
  -- the icons of the next two rows the way the grid is scrolling are read ahead (while idle)
  local prefetch = ctx.titles.prefetch
  if prefetch and G == GRID then
    local down = lib.scroll >= (lib.lastScroll or 0)
    lib.lastScroll = lib.scroll
    local from = down and (r1 + 1) * LIB_COLS + 1 or math.max(1, (r0 - 2) * LIB_COLS + 1)
    local to = down and math.min(#items, (r1 + 3) * LIB_COLS) or math.min(#items, r0 * LIB_COLS)
    for k = from, to do prefetch(items[k]) end
  end
  mark("prefetch")
  if lib.tab == "retro" then
    if G == GRID then drawRetroHeader(1) end
  else
    drawToolbar(1, tabsEnd)
  end
  if lib.tab == "custom" then drawSysStrip(e, true) end
  mark("header")
  if not firstDraw.done then
    firstDraw.done = true
    local took = now_ms() - firstDraw.t0
    if took >= 50 then log(string.format("library: first draw %d ms (%s)", took, table.concat(firstDraw, ", "))) end
  end

  if lib.panel then drawPanel(); return end
  if lib.menu then drawMenu(); return end
  if lib.focus == "bar" then
    ui.drawHints({ { { ui.backGlyph() }, L.back }, { { ui.enterGlyph() }, L.select } }, nil, nil, 1 - under)
    return
  end
  local it = home.current()
  local back = lib.query ~= "" and L.libClearSearch or L.back
  local act = it and home.actionText(it) or ""
  local bg, eg = ui.backGlyph(), ui.enterGlyph()
  local hc = drawCache.hints
  -- the hint list is made again only when what it says changes (not a table per frame)
  if not hc or hc.it ~= (it ~= nil) or hc.back ~= back or hc.act ~= act or hc.bg ~= bg or hc.eg ~= eg
     or hc.lang ~= L.switchTab or hc.retro ~= (lib.tab == "retro") then
    local retro = lib.tab == "retro"
    local hints = { { { IMG.g_l, IMG.g_r }, L.switchTab }, { { IMG.g_select }, L.libSearch } }
    if it then hints[#hints + 1] = { { IMG.g_square }, L.info } end
    if retro then hints[#hints + 1] = { { IMG.g_triangle }, L.menu }
    elseif it then hints[#hints + 1] = { { IMG.g_triangle }, L.options } end
    hints[#hints + 1] = { { bg }, back }
    if it then hints[#hints + 1] = { { eg }, act } end
    hc = { it = it ~= nil, back = back, act = act, bg = bg, eg = eg, lang = L.switchTab, retro = retro, list = hints }
    drawCache.hints = hc
  end
  ui.drawHints(hc.list, nil, nil, 1 - under)
end

---------------------------------------------------------------- input and animation

-- Enter acts on what is on screen: not in a frame that moved the highlight (see homeInput).
local function menuInput(P)
  local m = lib.menu
  local cols = menuCols()
  local col, row = m.col, m.rows[m.col]
  if P.up then m.rows[m.col] = math.max(1, m.rows[m.col] - 1) end
  if P.down then m.rows[m.col] = math.min(#cols[m.col], m.rows[m.col] + 1) end
  if P.left then m.col = math.max(1, m.col - 1) end
  if P.right then m.col = math.min(#cols, m.col + 1) end
  local moved = m.col ~= col or m.rows[m.col] ~= row
  if P.enter then if not moved then menuChoose(m.col, m.rows[m.col]) end
  elseif P.back or P.tri or P.select or P.start then closeMenu() end
end

local function barInput(P)
  local bar = lib.bar
  if P.left then lib.bar = 1 end
  if P.right then lib.bar = 2 end
  if P.down or P.back then setFocus("grid") end
  if P.enter and lib.bar == bar and lib.focus == "bar" then
    if lib.bar == 1 then startSearch() else openMenu() end
  end
end

-- First letter of a title for the jump: A-Z, else "#".
local function firstLetter(it)
  local c = (it.title or ""):sub(1, 1):upper()
  return c:match("%a") and c or "#"
end

-- Left/Right in the list: sorted by name, to the start of the previous or next letter (and the
-- letter shows big for a moment); other sorts, a page (6 rows). Held, it repeats (input.lua).
local function letterJump(dir)
  local items, k = lib.items, lib.sel[lib.tab]
  if #items == 0 then return end
  if view().sort ~= "name" then libSelect(k + dir * 6); return end
  local j = k
  if dir > 0 then
    local cur = firstLetter(items[k])
    while j < #items and firstLetter(items[j]) == cur do j = j + 1 end
  else
    if j > 1 and firstLetter(items[j - 1]) == firstLetter(items[j]) then j = j - 1 else j = math.max(1, j - 1) end
    local c = firstLetter(items[j])
    while j > 1 and firstLetter(items[j - 1]) == c do j = j - 1 end
  end
  libSelect(j)
  lib.jump = { letter = firstLetter(items[lib.sel[lib.tab]]), at = now_ms() }
end

local function listInput(P)
  local k = lib.sel[lib.tab]
  if P.down then libSelect(k + 1) end
  if P.up then libSelect(k - 1) end
  if P.right then letterJump(1) elseif P.left then letterJump(-1) end
  local moved = lib.sel[lib.tab] ~= k
  if P.enter then if not moved then ctx.splash.launch() end
  elseif P.square then if not moved then ctx.home.openInfo(ctx.home.current()) end
  elseif P.tri then openPanel()
  elseif P.back then
    if lib.query ~= "" then setQuery("") else closeLibrary() end
  end
end

local function gridInput(P)
  local k = lib.sel[lib.tab]
  if P.right then libSelect(k + 1) end
  if P.left then libSelect(k - 1) end
  if P.down and #lib.items > 0 then
    local row, rows = math.floor((k - 1) / LIB_COLS), math.floor((#lib.items - 1) / LIB_COLS)
    if row < rows then libSelect(math.min(k + LIB_COLS, #lib.items)) end
  end
  if P.up then
    if k > LIB_COLS then libSelect(k - LIB_COLS) elseif lib.tab ~= "retro" then setFocus("bar") end
  end
  -- Enter, Square and Triangle act on the selected title: not in a frame that moved the
  -- selection or the focus, before it was seen (Back still goes)
  local moved = lib.sel[lib.tab] ~= k or lib.focus ~= "grid"
  if P.enter then if not moved then ctx.splash.launch() end
  elseif P.square then if not moved then ctx.home.openInfo(ctx.home.current()) end
  elseif P.tri and lib.tab == "retro" then openPanel()
  elseif P.tri then if not moved then ctx.overlays.openOptions(ctx.home.current()) end
  elseif P.back then
    if lib.query ~= "" then setQuery("") else closeLibrary() end
  end
end

local function libraryInput(P)
  local pressed = false
  for _, v in pairs(P) do if v then pressed = true; break end end
  if pressed and drag.mode == "glide" then endDrag() end
  if lib.panel then panelInput(P); return end
  if lib.menu then menuInput(P); return end
  gridTouch()
  -- one action per frame: the keyboard or the quick menu takes over from here
  if P.select then startSearch(); return end
  if P.start then ctx.quickmenu.open(); if st.overlay then return end end
  -- a tab switch goes first and ends the frame: no button acts on a tab not seen yet (homeInput)
  local tab = lib.tab
  -- in Retro, L/R go through its systems first (All, GBA, GBC...), then on to the next tab
  if tab == "retro" and (P.l or P.r) then
    local ss = retroSystems()
    local i = indexAt(ss, lib.sys or "*") or 1
    if P.r and i < #ss then setRetroSystem(ss[i + 1]); return end
    if P.l and i > 1 then setRetroSystem(ss[i - 1]); return end
  end
  -- in Custom, the same through its categories (All, then each one)
  if tab == "custom" and (P.l or P.r) then
    local cs = catKeys()
    local i = indexAt(cs, lib.cat or "*") or 1
    if P.r and i < #cs then setCategory(cs[i + 1]); return end
    if P.l and i > 1 then setCategory(cs[i - 1]); return end
  end
  local ti = indexAt(lib.tabs, tab)
  if P.l and ti > 1 then libSwitchTab(lib.tabs[ti - 1]) end
  if P.r and ti < #lib.tabs then libSwitchTab(lib.tabs[ti + 1]) end
  if lib.tab ~= tab then
    if lib.tab == "custom" then
      local cs = catKeys()
      setCategory(P.l and cs[#cs] or "*")
    end
    -- into Retro from the right (L): its last system; from the left (R): All
    if lib.tab == "retro" then
      local ss = retroSystems()
      setRetroSystem(P.l and ss[#ss] or "*")
    end
    return
  end
  if lib.focus == "bar" then barInput(P) elseif G == LIST then listInput(P) else gridInput(P) end
end

-- k: seconds since the last frame
-- Nothing moving (the opening, a menu or panel coming in, the scroll, a drag or glide, the
-- keyboard, the jump letter): index.lua need not draw the library again every frame.
local function still()
  return lib.t >= 1 and (not lib.menu or lib.menu.t >= 1) and (not lib.panel or lib.panel.t >= 1)
    and math.abs(lib.scroll - lib.scrollT) < 0.25 and drag.mode == nil and kb == nil and lib.jump == nil
end

-- From when Home is up, every ROM's own part of a Retro list (the region read from the file name,
-- the sort keys: retroList's per-ROM work, ~260 ms for Amiga's 1,592 on the Vita) made a few at a
-- time, 4 ms a frame (12 left alone) and none in a frame that is busy already, so a system opened the first time
-- (before warmStep has built it) only filters and sorts: Amiga's was 394 ms.
local prep = { list = nil, n = 0, i = 1 }
local function prepStep()
  local all = st.allRoms
  if not all or st.launching or (st.screen ~= "home" and st.screen ~= "library") then return end
  if prep.list ~= all or prep.n ~= #all then prep.list, prep.n, prep.i, prep.t0, prep.ms = all, #all, 1, now_ms(), 0 end
  if prep.i > #all or U.frameBusy() then return end
  local t0 = now_ms()
  -- (more while the pad and screen are left alone: 6,960 ROMs at ~0.2 ms each)
  local budget = t0 - (st.lastInputAt or 0) >= 1000 and 12 or 4
  local i = prep.i
  while i <= #all do
    local it = all[i]
    if it.rom then regionOf(it) end
    local t = it.title
    if t then
      if it.sortFor ~= t then it.sortKey, it.sortFor, it.nameKey = t:lower(), t, nil end
      if not it.nameKey then it.nameKey = it.sortKey .. "\0" .. it.id end
    end
    i = i + 1
    if i % 8 == 0 and now_ms() - t0 >= budget then break end
  end
  prep.i = i
  prep.ms = prep.ms + (now_ms() - t0)
  if i > #all then
    log(string.format("library: every ROM's sort keys ready (%d) in %d ms (%d ms of work)", #all, now_ms() - prep.t0, prep.ms))
  end
end

local function update(k)
  prepStep()
  warmStep()
  stepKeyboard()
  lib.t = math.min(1, lib.t + k / 0.3)
  if lib.menu then lib.menu.t = math.min(1, lib.menu.t + k / 0.15) end
  if lib.panel then lib.panel.t = math.min(1, lib.panel.t + k / 0.15) end
  stepDrag(k)
  lib.scroll = approach(lib.scroll, lib.scrollT, k, 14)
end

return {
  lib = lib, TABS = FILTERS, SORTS = SORTS, build = buildLibrary, select = libSelect,
  switchTab = libSwitchTab, open = openLibrary, close = closeLibrary, setSort = setSort,
  setQuery = setQuery, startSearch = startSearch, openMenu = openMenu, closeMenu = closeMenu,
  maxScroll = maxScroll, drag = drag, draw = drawLibrary, input = libraryInput, update = update,
  typing = function() return kb ~= nil end, still = still, -- the search keyboard is up (agent.lua)
  allCache = function() return allSorted end, -- (the kept All list: tools/sim_regress.py)
  restoreView = restoreView, reopen = reopen, openCategory = openCategory, refreshTabs = refreshTabs, openPanel = openPanel, closePanel = closePanel, panelChoose = panelChoose,
  view = view, listMode = listMode, visibleItems = visibleItems, regionOf = regionOf, letterJump = letterJump,
}

end
