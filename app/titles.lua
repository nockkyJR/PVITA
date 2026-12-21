-- Installed titles: the ux0:app scan, game/app classification, the recently played list,
-- favourites, play stats, hidden titles, cover overrides and icon loading (the queue read while
-- the user is idle).
--
-- The scan result lives in ctx.st.allGames / ctx.st.allApps (replaced by each scan: always read
-- them through st). Hidden titles are not in them: hiddenItems() lists those.
--
-- Games or Apps: ux0:data/VitaHome/classes.txt, one TITLEID=games or TITLEID=apps per line,
-- overrides the title ID rule (isGameId). setClass(id, group) changes it (group nil: back to the
-- rule) and rebuilds the rows; getClass(id) is the override or nil. The Homebrew screen passes
-- its catalogue category to onInstalled(id, { group = ... }), recorded when the ID has no line.
--
-- Kinds: a homebrew title's category in the Homebrew catalogue (ports, games, demos, emulators,
-- utilities, media), from ux0:data/VitaHome/kinds.txt: ID<TAB>category lines under the header of
-- the catalogue they came from, made again from store/catalog.tsv when its header changes (a
-- refresh in the Homebrew screen). With no line in classes.txt, a port, homebrew game or demo
-- goes with the Vita games; it.kind is the category (heroMeta and Information show it).
--
-- Play stats: ux0:data/VitaHome/stats.txt, one line per title, tab-separated: ID, launches, last
-- played, play seconds (times are U.clockStamp() seconds: the Vita's local time since 1970).
-- pushRecent (at each launch) counts the launch and sets the time; the play seconds are an
-- estimate added at the next start of Vita Home (addPlaySession, from the return marker); when
-- the BetterTrackPlug plugin is installed its records give the real play time instead (stats). A
-- launch that fails (launchApp raises) is taken back: undoLaunch(what pushRecent returned) puts
-- recent.txt, stats.txt and hidden.txt back as they were. A launch leaves alone a file it cannot
-- read whole first (or one a cut-short write left a .bak or .tmp of), and the undo does too.
-- stats(id) is { launches =, last =, playSecs =, tracked = } or nil (read it, don't change it).
--
-- Hidden: ux0:data/VitaHome/hidden.txt, one ID per line. A hidden title stays out of the rows and
-- the library until it is launched again (pushRecent unhides it) or setHidden(id, false). Titles
-- added after the scan go through peelHidden(games, apps) too; takeOut(fn) removes titles from
-- every list, the hidden one included.
--
-- Covers: ux0:data/VitaHome/covers/<TITLEID>.png, when there, is the title's icon (any size; PNG
-- only: a JPEG's texture cannot be read pixel by pixel, which sampling and rounding do), a PSP
-- game's too: psp.lua makes no icon for a title that has one (hasCover). refreshCover(it) lists
-- the folder again and reads the title's icon again (custom.lua, after it changed one).
--
-- Custom names: ux0:data/VitaHome/names.txt, ID<TAB>name lines (custom.lua writes it with
-- setName). Every path that puts titles in the lists goes through applyName (peelHidden, and
-- addOrRefresh), so a name survives a rescan and Rebuild cache: it.title is the custom name and
-- it.realTitle the title the scan gave (it.customName is set while one applies).
--
-- Icons: freeIcon(it, to) is the one way a title's icon texture is freed (it knows IMG.noicon,
-- psp.lua's textures and shared ones: it.iconShared); releaseIcons() frees them all for Rebuild
-- cache. Icons are read for what is drawn (iconOf), what is asked for ahead (prefetch) and the
-- boot's queue (iconQueue: the home rows and recently played only), and kept under ICON_CAP:
-- every icon texture a title owns is counted (noteIcon, liveIcons), iconOf stamps it.iconUse with
-- st.frame, and above the cap loadPendingIcons (in update, never while drawing) frees the least
-- recently drawn ones (not the selected title, the open panel's, the one launching, or one drawn
-- in the last 30 frames); a tile that draws one again asks for it again. A cover that is sampled
-- down is saved once to covers/.cache/<ID>_<file size>.png (true colour, made row by row as it is
-- sampled: util.pngWriter), so
-- reading it again is one plain load.
--
-- ROMs (roms.lua, when it is there): st.allRoms is a third list beside st.allGames / st.allApps,
-- filled by roms.join from scanApps. find, the hidden list, setHidden, takeOut, removeTitle and
-- releaseIcons include it; recent, favourites, stats and names are by ID anyway. A ROM's icon is
-- its cover (covers/<ID>.png), else what roms.iconSource(it) gives: a file (a cover, read and
-- sampled like ours) or a texture roms.lua owns (it.iconShared: never freed here).
--
-- Exports: isGameId, isGame, kindOf, kindLabel, getClass, setClass, listsChanged, readRecent, pushRecent, byTitle,
-- byRecent, scanApps, loadIcon, iconOf, ensureIcon, prefetch, iconQueue, iconMs, loadPendingIcons, freeIcon,
-- noteIcon, liveIcons, ICON_CAP, releaseIcons, hasCover, coverPath, refreshCover, applyName, setName, customName,
-- setIconSeen, favs, loadFavs, saveFavs, toggleFav, addOrRefresh, find, stats, reloadTracked, addPlaySession,
-- isHidden, setHidden, hiddenItems, peelHidden, takeOut, removeTitle, undoLaunch, recentRank,
-- shownId.

return function(ctx)

local U, st = ctx.util, ctx.st
local L = ctx.L
local DATA_DIR, APP_ID = ctx.DATA_DIR, ctx.APP_ID
local exists, readText, writeText, log, now_ms = U.exists, U.readText, U.writeText, U.log, U.now_ms
local IMG, loadImage, prepareIcon, cleanTitle = U.IMG, U.loadImage, U.prepareIcon, U.cleanTitle

-- Apps whose title ID looks like a game but are not games.
local NOT_GAMES = { PCSE00303 = true } -- Crunchyroll

---------------------------------------------------------------- app list

local function isGameId(id) return id:match("^PCS[A-H]%d%d%d%d%d$") ~= nil and not NOT_GAMES[id] end

local CATALOG_FILE = DATA_DIR .. "/store/catalog.tsv"
local KINDS_FILE = DATA_DIR .. "/kinds.txt"
local KIND_GAMES = { ports = true, games = true, demos = true }
local kinds -- id -> catalogue category, read when first needed

-- The catalogue's header line ("#VHSTORE1<TAB>time<TAB>count"), read without the rest of it.
local function catalogHeader()
  if not exists(CATALOG_FILE) then return nil end
  local ok, s = pcall(function()
    local h = System.openFile(CATALOG_FILE, FREAD)
    local head = System.readFile(h, 64)
    System.closeFile(h)
    return head
  end)
  return ok and s and s:match("^(#VHSTORE1\t%d+)") or nil
end

local function loadKinds()
  kinds = {}
  local head = catalogHeader()
  if not head then return end
  local t0 = now_ms()
  local cached = readText(KINDS_FILE)
  if cached and cached:sub(1, #head + 1) == head .. "\n" then
    local n = 0
    for id, cid in cached:gmatch("\n([%w_]+)\t(%a+)") do kinds[id] = cid; n = n + 1 end
    log(string.format("kinds: %d from kinds.txt in %d ms", n, now_ms() - t0))
    return
  end
  local out = { head }
  for id, cid in (readText(CATALOG_FILE) or ""):gmatch("\n([%w_]+)\t[^\t\n]*\t(%a+)\t") do
    if not kinds[id] then kinds[id] = cid; out[#out + 1] = id .. "\t" .. cid end
  end
  pcall(writeText, KINDS_FILE, table.concat(out, "\n") .. "\n")
  log(string.format("kinds: %d from the Homebrew catalogue in %d ms", #out - 1, now_ms() - t0))
end

-- A homebrew title's catalogue category, or nil (official titles, titles not in the catalogue).
local function kindOf(id)
  if id:match("^PCS[A-H]%d%d%d%d%d$") then return nil end
  if not kinds then loadKinds() end
  return kinds[id]
end

local CLASSES_FILE = DATA_DIR .. "/classes.txt"
local classes -- id -> "games" | "apps", read from CLASSES_FILE when first needed

local function loadClasses()
  classes = {}
  for line in (readText(CLASSES_FILE) or ""):gmatch("[^\r\n]+") do
    local id, group = line:match("^%s*([%w_]+)%s*=%s*(%a+)%s*$")
    group = group and group:lower()
    if group == "games" or group == "apps" then classes[id] = group end
  end
end

local function getClass(id)
  if not classes then loadClasses() end
  return classes[id]
end

-- A game (Games row) or not (Apps row): classes.txt first, then the title ID.
local function isGame(id)
  local c = getClass(id)
  if c then return c == "games" end
  return isGameId(id) or KIND_GAMES[kindOf(id)] == true
end

local RECENT_FILE = DATA_DIR .. "/recent.txt"

-- The IDs in recent.txt's text (nil or false: none), newest first, each once.
local function parseRecent(s)
  local list, seen = {}, {}
  for id in (s or ""):gmatch("[%w_]+") do
    if not seen[id] then list[#list + 1] = id; seen[id] = true end
  end
  return list
end

-- Recently played, newest first; empty (logged) when recent.txt cannot be read.
local function readRecent()
  local ok, s = pcall(readText, RECENT_FILE)
  if not ok then log("recent.txt: " .. tostring(s)); s = nil end
  return parseRecent(s)
end

-- A file as it is before a launch changes it, so a launch that fails can put it back (putBack):
-- its text; false when it is surely not there (no file, no .bak, no .tmp); or nil and why when
-- that is not known: it cannot be read whole, or a write a crash cut short could not be finished
-- (its .bak or .tmp is still there, and a later write may yet bring the old text back from it).
-- Leftovers are finished first (writeText would finish them anyway). Never raises.
local function snapshot(path)
  local ok, s, why = pcall(function()
    U.recoverFile(path)
    if exists(path .. ".bak") or exists(path .. ".tmp") then return nil, "an unfinished write is left" end
    if not exists(path) then return false end
    local text = readText(path)
    if type(text) ~= "string" or U.fileSize(path) ~= #text then return nil, "read short" end
    return text
  end)
  if not ok then return nil, tostring(s) end
  return s, why
end

-- Put a file back as snapshot() found it: its text written again, or deleted when it was surely
-- not there (false). Not known (nil): nothing is touched (false). True when done; never raises.
local function putBack(path, s)
  if s == false then
    pcall(System.deleteFile, path)
    return not exists(path)
  end
  return type(s) == "string" and (pcall(writeText, path, s))
end

---------------------------------------------------------------- play stats

local STATS_FILE = DATA_DIR .. "/stats.txt"
local statsById -- id -> { launches =, last =, playSecs = }, read from STATS_FILE when first needed
-- false when stats.txt could not be read whole (a card error, or an interrupted write that could
-- not be finished): what is in memory is then not all of it, so it is never saved over the file
-- this session (saveStats); the next start reads it again.
local statsRead
-- Goes up whenever the play stats or the Recent ranks in memory change: library.lua keeps the All
-- tab's sorted list while it stays the same.
local orderGen = 0

local function loadStats()
  orderGen = orderGen + 1
  statsById = {}
  local s, why = snapshot(STATS_FILE)
  statsRead = s ~= nil
  if not statsRead then log("stats.txt: " .. tostring(why) .. "; play stats are not saved until the next start") end
  for line in (s or ""):gmatch("[^\r\n]+") do
    local id, n, last, secs = line:match("^([^\t]+)\t(%d+)\t(%d+)\t(%d+)")
    if id then statsById[id] = { launches = tonumber(n), last = tonumber(last), playSecs = tonumber(secs) } end
  end
end

local function saveStats()
  orderGen = orderGen + 1 -- (every change to statsById is saved: the sorts by them are stale)
  if not statsRead then return end
  local out = {}
  for id, s in pairs(statsById) do
    out[#out + 1] = string.format("%s\t%d\t%d\t%d", id, s.launches, s.last, s.playSecs)
  end
  table.sort(out)
  pcall(writeText, STATS_FILE, table.concat(out, "\n") .. (#out > 0 and "\n" or ""))
end

-- stats.txt's own record of a title (the one launches change), or nil.
local function ownStats(id)
  if not statsById then loadStats() end
  return statsById[id]
end

-- BetterTrackPlug (a taiHEN kernel plugin by FMudanyali, GPL-3, not shipped here: the user
-- installs it) times every title the Vita runs, PSP games in Adrenaline too, wherever they were
-- started from. It writes ux0:data/TrackPlug/Records/<TITLEID>.bin when a title exits or is
-- suspended: the seconds played as a little-endian 32-bit number (the file has 8 bytes, the last
-- four are not meant to be read). Only the data is read here, once a start (Vita Home always
-- starts again after a game). The file's time (System.statFile, when this Lua Player Plus has
-- it) is when the title was last played; it is UTC, so the offset to the Vita's local clock is
-- taken from log.txt, which log() has just written.
local TRACK_DIR = "ux0:data/TrackPlug/Records"
local tracked     -- TITLEID -> { secs =, path =, at = local stamp, false, or nil until read }
local utcOffset   -- seconds to add to a file time for the Vita's local time; false: unknown

local function readTracked()
  tracked = {}
  local okDir, isDir = pcall(System.doesDirExist, TRACK_DIR)
  if not (okDir and isDir) then return end
  local ok, list = pcall(System.listDirectory, TRACK_DIR)
  if not ok or type(list) ~= "table" then return end
  local n = 0
  for _, e in ipairs(list) do
    local id = not e.directory and type(e.name) == "string" and e.name:match("^([%w_]+)%.bin$")
    if id then
      local path = TRACK_DIR .. "/" .. e.name
      local okRead, b = pcall(function()
        local h = System.openFile(path, FREAD)
        local s = System.readFile(h, 4)
        System.closeFile(h)
        return s
      end)
      if okRead and type(b) == "string" and #b == 4 then
        local b1, b2, b3, b4 = b:byte(1, 4)
        tracked[id] = { secs = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216, path = path }
        n = n + 1
      end
    end
  end
  log(string.format("play time: %d BetterTrackPlug records", n))
end

-- Read the records again at the next stats() (the sim's checks; a resume could use it).
local function reloadTracked() tracked, utcOffset = nil, nil; orderGen = orderGen + 1 end

-- A statFile date table as seconds since 1970 (on its own clock), or nil.
local function dateStamp(d)
  if type(d) ~= "table" or not (tonumber(d.year) and tonumber(d.month) and tonumber(d.day)) then return nil end
  if d.year < 2000 then return nil end
  return U.daysFromCivil(d.year, d.month, d.day) * 86400 + (tonumber(d.hour) or 0) * 3600
    + (tonumber(d.minute) or 0) * 60 + (tonumber(d.second) or 0)
end

local function modStamp(path)
  if not System.statFile then return nil end -- an older Lua Player Plus
  local ok, s = pcall(System.statFile, path)
  return ok and type(s) == "table" and dateStamp(s.mod_time) or nil
end

-- File times to local ones: log.txt was written a moment ago, so its time is now. Rounded to a
-- quarter of an hour (time zones are whole quarters).
local function fileClockOffset()
  if utcOffset ~= nil then return utcOffset end
  utcOffset = false
  log("play time: reading file times")
  local file, now = modStamp(DATA_DIR .. "/log.txt"), U.clockStamp()
  if file and now then utcOffset = math.floor((now - file) / 900 + 0.5) * 900 end
  return utcOffset
end

-- The plugin's record for a title, or nil. A PSP ISO or EBOOT (psp.lua: PSP_ULUS10041, a second
-- copy PSP_ULUS10041_2) has the record of its disc ID, which Adrenaline names it by; a bubble has
-- its own title ID's.
local function trackedFor(id)
  if tracked == nil then readTracked() end
  if type(id) ~= "string" then return nil end
  local r = tracked[id] or tracked[id:match("^PSP_(%u%u%u%u%d%d%d%d%d)$") or id:match("^PSP_(%u%u%u%u%d%d%d%d%d)_%d+$") or ""]
  if r and r.at == nil then
    r.at = false
    local file, off = modStamp(r.path), nil
    if file then off = fileClockOffset() end
    if file and off then r.at = file + off end
  end
  return r
end

-- { launches =, last =, playSecs =, tracked = } for a title, or nil when nothing is known of it.
-- With a BetterTrackPlug record, playSecs is the time it measured (tracked = true) and last the
-- later of the launch from here and the record's time; else playSecs is Vita Home's estimate.
-- A new table each time: read it, don't change it.
local function stats(id)
  local s, r = ownStats(id), trackedFor(id)
  if not r then
    return s and { launches = s.launches, last = s.last, playSecs = s.playSecs } or nil
  end
  local last = s and s.last or 0
  if r.at and r.at > last then last = r.at end
  return { launches = s and s.launches or 0, last = last, playSecs = r.secs, tracked = true }
end

local function statsFor(id)
  if not statsById then loadStats() end
  local s = statsById[id]
  if not s then s = { launches = 0, last = 0, playSecs = 0 }; statsById[id] = s end
  return s
end

-- A play session measured from the return marker: the title was launched at startedAt and Vita
-- Home started again at endedAt (U.clockStamp() seconds). Only a gap that looks like a return from
-- the game counts (0 to 12 hours: the quick-return window), at most 5 hours of it: the Vita may
-- have slept with the game open, so this is an estimate. Returns the seconds added.
local PLAY_CAP, PLAY_MAX_GAP = 5 * 3600, 12 * 3600
local function addPlaySession(id, startedAt, endedAt)
  if type(id) ~= "string" or id == "" or not startedAt or not endedAt then return 0 end
  local gap = endedAt - startedAt
  if gap < 0 or gap > PLAY_MAX_GAP then
    log(string.format("play time: %s ignored (%d s since the launch)", id, gap))
    return 0
  end
  local s = statsFor(id)
  local add = math.floor(math.min(gap, PLAY_CAP))
  if s.last == 0 then s.last = startedAt end -- launched by a Vita Home older than 0.4
  s.playSecs = s.playSecs + add
  saveStats()
  log(string.format("play time: %s +%d s", id, add))
  return add
end

local noteLaunch -- below: counts the launch and unhides the title

-- A launch, just before launchApp: the title goes first in recent.txt, the launch is counted and
-- the title is shown again if it was hidden (noteLaunch). Never raises: what cannot be recorded
-- (recent.txt cannot be read, say: then it is left as it is) is logged and the launch goes on.
-- Returns the undo record: what each change replaced, for undoLaunch when launchApp fails.
local function pushRecent(id)
  local undo = { id = id }
  local ok, err = pcall(function()
    local old, why = snapshot(RECENT_FILE)
    if old == nil then error("recent.txt cannot be read (" .. tostring(why) .. "), left as it is", 0) end
    local out = { id }
    for _, v in ipairs(parseRecent(old)) do if v ~= id and #out < 50 then out[#out + 1] = v end end
    undo.recent = old
    writeText(RECENT_FILE, table.concat(out, "\n"))
  end)
  if not ok then log("recent: " .. tostring(err)) end
  ok, err = pcall(noteLaunch, id, undo) -- the launch goes on whatever happens to the stats
  if not ok then log("stats: " .. tostring(err)) end
  return undo
end

local recentRank = {}
local scannedRecent = {} -- the Recent IDs the last scanApps read (index.lua's boot reads them again otherwise)

-- it.title lower-cased, kept on the item until its title changes (sorting thousands of titles
-- lower-cased both sides of every comparison)
local function sortKey(it)
  local t = it.title
  if it.sortFor ~= t then it.sortKey, it.sortFor, it.nameKey = t:lower(), t, nil end -- (nameKey: library.lua's)
  return it.sortKey
end

local function byTitle(a, b)
  local ta, tb = sortKey(a), sortKey(b)
  if ta ~= tb then return ta < tb end
  return a.id < b.id
end

-- Recently launched first (newest first), then A-Z: like a console home screen.
local function byRecent(a, b)
  local ra, rb = recentRank[a.id], recentRank[b.id]
  if ra and rb then return ra < rb end
  if ra or rb then return ra ~= nil end
  return byTitle(a, b)
end

---------------------------------------------------------------- icon textures

-- Free a title's icon texture, whoever made it, and forget it: it.icon becomes `to` (nil: read
-- again when a tile draws it; IMG.noicon: the blank icon from now on). The one place title icons
-- are freed (installs, uninstalls, Rebuild cache, psp.lua). IMG.noicon is never freed; a PSP icon
-- (psp.lua's it.pspTex) only when it is the item's own (it.pspOwn): the badged no-icon PSP items
-- share is psp.lua's to free. A bubble's badged icon is its system icon, freed like any other.
-- Nothing is left to be read for it either (dropPending), so it is safe on an item no list has
-- (an uninstalled title once its dialog is gone, splash.lua's Open Adrenaline) and twice on one.
local cancelCover -- below: gives up a cover being sampled down for an item (nil: for all)
local dropPending -- below: nothing more is read for an item (its cover, both icon queues)

-- Items holding an icon texture of their own (freed by freeIcon), and how many: the LRU's count.
local ICON_CAP = 192           -- about 12 MB of 128 px icons
local owned, ownedN = {}, 0

local function noteIcon(it)
  if it and not owned[it] then owned[it] = true; ownedN = ownedN + 1 end
end

local iconGone -- below: an icon in the async slot for it is freed when it ends
local function freeIcon(it, to)
  if not it then return end
  dropPending(it)
  if iconGone then iconGone(it) end
  if owned[it] then owned[it] = nil; ownedN = ownedN - 1 end
  local tex = it.icon
  if it.iconShared then
    tex = nil -- roms.lua's texture, not ours
  elseif it.pspTex then
    if it.pspOwn and it.pspTex ~= IMG.noicon then pcall(Graphics.freeImage, it.pspTex) end
    if tex == it.pspTex then tex = nil end
  end
  if tex and tex ~= IMG.noicon then pcall(Graphics.freeImage, tex) end
  it.icon, it.iconWanted, it.iconShared = to, nil, nil
  it.pspTex, it.pspOwn, it.pspIconDone, it.pspBadged = nil, nil, nil, nil
end

---------------------------------------------------------------- custom names

local NAMES_FILE = DATA_DIR .. "/names.txt"
local names -- id -> the name the user gave it, read from NAMES_FILE when first needed

local function loadNames()
  names = {}
  for line in (readText(NAMES_FILE) or ""):gmatch("[^\r\n]+") do
    local id, name = line:match("^([%w_]+)\t(.+)$")
    if id then names[id] = name end
  end
end

-- The title's custom name, or nil.
local function customName(id)
  if not names then loadNames() end
  return names[id]
end

-- it.title becomes its custom name, or what the scan gave when it has none (any more). A title
-- that the scan set again since (it.title is not the custom name) takes that as its real title.
local function applyName(it)
  if not it or it.lib then return end
  if not (it.customName and it.title == it.customName) then it.realTitle = it.title end
  local name = customName(it.id)
  local want = name or it.realTitle
  if name then it.customName = name else it.customName = nil end
  if want and it.title ~= want then it.title, it.libLabel, it.romCover = want, nil, nil end -- (a ROM's cover
  -- is looked for under its title too)
end

---------------------------------------------------------------- hidden titles

local HIDDEN_FILE = DATA_DIR .. "/hidden.txt"
local hidden            -- id -> true, read from HIDDEN_FILE when first needed
local hiddenList = {}   -- the installed titles that are hidden (not in st.allGames / st.allApps)

-- false when hidden.txt could not be read whole: never saved over this session (as statsRead).
local hiddenRead

local function loadHidden()
  hidden = {}
  local s, why = snapshot(HIDDEN_FILE)
  hiddenRead = s ~= nil
  if not hiddenRead then log("hidden.txt: " .. tostring(why) .. "; hidden titles are not saved until the next start") end
  for line in (s or ""):gmatch("[^\r\n]+") do
    local id = line:match("^%s*(.-)%s*$")
    if id ~= "" and id:sub(1, 1) ~= "#" then hidden[id] = true end
  end
end

local function saveHidden()
  if not hiddenRead then return end
  local out = {}
  for id in pairs(hidden) do out[#out + 1] = id end
  table.sort(out)
  pcall(writeText, HIDDEN_FILE, table.concat(out, "\n") .. (#out > 0 and "\n" or ""))
end

local function isHidden(id)
  if not hidden then loadHidden() end
  return hidden[id] == true
end

local byIdDirty = true -- find's table is made again at its next call (any list changed)

-- The hidden titles that are installed (ROMs too), A-Z (a new list each call).
local function hiddenItems()
  local out = {}
  for i, it in ipairs(hiddenList) do out[i] = it end
  table.sort(out, byTitle)
  return out
end

-- Move the titles hidden.txt names out of the lists given (games, apps, ROMs: any number) into
-- the hidden list. Every path that adds titles goes through here: scanApps, and psp.lua for the
-- PSP games it adds later (switched on, files read after the boot). Another item already hidden
-- with the same ID is replaced.
local function peelHidden(...)
  if not hidden then loadHidden() end
  byIdDirty = true
  for _, group in ipairs({ ... }) do
    for i = #group, 1, -1 do
      local it = group[i]
      applyName(it)
      if hidden[it.id] then
        table.remove(group, i)
        local at = #hiddenList + 1
        for k, v in ipairs(hiddenList) do
          if v.id == it.id then
            at = k
            if v ~= it then freeIcon(v, IMG.noicon) end
            break
          end
        end
        hiddenList[at] = it
      end
    end
  end
end

-- After a ROM scan of its own (roms.lua, a folder that changed since the cache): hidden ROMs
-- whose file is gone leave the hidden list, then the new ROM list goes through peelHidden (hidden
-- ones out, custom names on), as at the boot.
local function rescannedRoms(roms)
  if not hidden then loadHidden() end
  local ids = {}
  for _, it in ipairs(roms) do ids[it.id] = true end
  for i = #hiddenList, 1, -1 do
    local it = hiddenList[i]
    if it.rom and not ids[it.id] then table.remove(hiddenList, i); freeIcon(it, IMG.noicon) end
  end
  peelHidden(roms)
end

-- Take the titles fn(it) says yes to out of every list, shown and hidden (psp.lua, switched
-- off: its ISOs and EBOOTs). Returns them; nothing more is read for them (their icons are the
-- caller's to free).
local function takeOut(fn)
  local out = {}
  byIdDirty = true
  for _, group in ipairs({ st.allGames, st.allApps, st.allRoms or {}, hiddenList }) do
    for i = #group, 1, -1 do
      if fn(group[i]) then
        local it = table.remove(group, i)
        dropPending(it)
        out[#out + 1] = it
      end
    end
  end
  return out
end

-- Titles and versions from the last scan (id, version, title per line). Reading every
-- param.sfo takes a few hundred ms, so the quick boot after a game only reads new ones.
local APPS_CACHE = DATA_DIR .. "/apps.txt"

-- useCache: apps' titles from apps.txt (the quick return); romsCache: ROMs from roms/cache.txt,
-- their folders checked later (roms.lua; a Rebuild cache has deleted it: a full scan)
local function scanApps(tick, useCache, romsCache)
  local games, apps = {}, {}
  local tm = { now_ms() } -- the steps' times, logged at the end ("titles: scan ...")
  local old = readText(APPS_CACHE) or ""
  local cache, lines = {}, {}
  if useCache then
    for line in old:gmatch("[^\n]+") do
      local id, ver, title = line:match("^(%w+)\t([^\t]*)\t(.+)$")
      if id then cache[id] = { title = title, version = ver } end
    end
  end
  loadClasses()
  tm[2] = now_ms()
  local entries = System.listDirectory("ux0:app") or {}
  tm[3] = now_ms()
  for _, e in pairs(entries) do
    local id = e.name
    if tick then tick() end
    if e.directory and id and #id == 9 and id ~= APP_ID then
      local title, version
      if cache[id] then
        title, version = cache[id].title, cache[id].version
      else
        local sfo = "ux0:app/" .. id .. "/sce_sys/param.sfo"
        title, version = id, ""
        if exists(sfo) then
          local ok, info = pcall(System.extractSfo, sfo)
          if ok and info then
            title = info.title or info.short_title or id
            version = info.version or ""
          end
        end
        title = cleanTitle(title):gsub("[\t\r\n]", " ")
      end
      local item = { id = id, title = title, version = version, game = isGame(id), kind = kindOf(id) }
      if item.game then games[#games + 1] = item else apps[#apps + 1] = item end
      lines[#lines + 1] = id .. "\t" .. version .. "\t" .. title
    end
  end

  tm[4] = now_ms()
  -- [psp] extra titles (ISOs, EBOOTs) join games/apps here
  if ctx.psp then ctx.psp.join(games, apps, tick) end
  tm[5] = now_ms()
  -- ROMs (roms.lua) fill st.allRoms themselves, never games/apps
  if ctx.roms and ctx.roms.join then
    local ok, err = pcall(ctx.roms.join, games, apps, tick, isHidden, romsCache)
    if not ok then log("roms: join: " .. tostring(err)) end
  end
  if type(st.allRoms) ~= "table" then st.allRoms = {} end
  tm[6] = now_ms()

  table.sort(lines)
  local new = table.concat(lines, "\n")
  if new ~= old then pcall(writeText, APPS_CACHE, new) end

  -- hidden titles leave the rows (PSP ones too): hiddenItems() lists them
  tm[7] = now_ms()
  loadHidden()
  hiddenList = {}
  peelHidden(games, apps, st.allRoms)
  tm[8] = now_ms()

  for k in pairs(recentRank) do recentRank[k] = nil end
  scannedRecent = readRecent()
  for i, id in ipairs(scannedRecent) do recentRank[id] = i end
  orderGen = orderGen + 1
  table.sort(games, byRecent)
  table.sort(apps, byRecent)
  tm[9] = now_ms()
  log(string.format("titles: scan: cache+classes %d, list ux0:app %d, apps %d, psp %d, roms %d, apps.txt %d, hidden %d, recent+sort %d ms",
    tm[2] - tm[1], tm[3] - tm[2], tm[4] - tm[3], tm[5] - tm[4], tm[6] - tm[5], tm[7] - tm[6], tm[8] - tm[7], tm[9] - tm[8]))
  return games, apps
end

---------------------------------------------------------------- icons

-- Cover overrides: ux0:data/VitaHome/covers/<TITLEID>.png (any case) replaces the system icon.
-- A square cover up to 256 px is used as it is (icons are drawn scaled to their width); any other
-- is cut to its middle square and sampled down to a 128 px icon (2 x 2 samples per pixel when it
-- is at least twice as big), since Lua Player Plus cannot draw into a texture. Big covers would
-- also take a lot of video memory each. Sampling one down takes up to 65536 getPixel calls, so
-- outside the boot splash it is done a few rows a frame (COVER_ROWS, or about COVER_MS), one
-- cover at a time; the tile shows the blank icon meanwhile.
local COVERS_DIR = DATA_DIR .. "/covers"
local ICON_PX = 128
local COVER_ROWS, COVER_MS = 16, 6
local covers -- TITLEID (upper case) -> file name, listed when first needed

local function coverPath(id)
  if not covers then
    covers = {}
    if System.doesDirExist(COVERS_DIR) then
      for _, e in pairs(System.listDirectory(COVERS_DIR) or {}) do
        local base = not e.directory and type(e.name) == "string" and e.name:match("^(.+)%.[pP][nN][gG]$")
        if base then covers[base:upper()] = e.name end
      end
    end
  end
  local name = type(id) == "string" and covers[id:upper()]
  return name and (COVERS_DIR .. "/" .. name) or nil
end

-- A title with a cover that is not known to be broken (it.coverBad: it would not load).
local function hasCover(it) return not it.coverBad and coverPath(it.id) ~= nil end

-- The file a title's cover comes from: covers/<ID>.png, else a ROM's own (roms.iconSource, when
-- it names a file). nil: none.
local function coverSource(it)
  local p = coverPath(it.id)
  if p or not it.rom then return p end
  local roms = ctx.roms
  if not (roms and roms.iconSource) then return nil end
  local ok, src = pcall(roms.iconSource, it)
  if ok and type(src) == "string" and src ~= "" then return src end
  return nil
end

-- Covers sampled down, saved once: covers/.cache/<ID>_<size of the cover file>.png (a changed
-- cover has another size, so another file; refreshCover deletes a title's). Rebuild cache
-- deletes them all.
local CACHE_DIR = COVERS_DIR .. "/.cache"
table.insert(U.CACHE_FILES, { dir = CACHE_DIR, names = { "^[%w_]+_%d+%.png$", "^[%w_]+_%d+%.png%.tmp$",
                                                         "^[%w_]+_%d+%.png%.bak$" } })
local function cacheFile(it, size) return CACHE_DIR .. "/" .. it.id .. "_" .. size .. ".png" end

-- The IDs with a sampled copy in covers/.cache (listed once: a small folder), so a cover that
-- needs none (square, 256 px or less: most) is not looked for there, which cost a file lookup and
-- the cover's size (~24 ms of a ROM icon's ~110). false: the folder could not be listed (every
-- cover is looked for, as before). Kept up to date by the writes and forgetCache; releaseIcons
-- (Rebuild cache, which deletes the folder) drops it.
local cachedIds
local function cachedSet()
  if cachedIds == nil then
    if not System.doesDirExist(CACHE_DIR) then
      cachedIds = {}
    else
      local ok, list = pcall(System.listDirectory, CACHE_DIR)
      if ok and type(list) == "table" then
        cachedIds = {}
        for _, e in ipairs(list) do
          local id = type(e.name) == "string" and e.name:match("^([%w_]+)_%d+%.png$")
          if id then cachedIds[id] = true end
        end
      else
        cachedIds = false
      end
    end
  end
  return cachedIds
end

local function forgetCache(id)
  if cachedIds then cachedIds[id] = nil end
  if not System.doesDirExist(CACHE_DIR) then return end
  local ok, list = pcall(System.listDirectory, CACHE_DIR)
  for _, e in ipairs(ok and list or {}) do
    local name = type(e.name) == "string" and e.name
    if name and name:match("^([%w_]+)_%d+%.png$") == id then pcall(System.deleteFile, CACHE_DIR .. "/" .. name) end
  end
end

-- mix averages two packed colours byte by byte; the result stays a signed 32-bit number, as
-- Color.new and getPixel give them (a bigger number would not pass as an integer)
local mix
if bit then
  local band, bxor, rshift, tobit = bit.band, bit.bxor, bit.rshift, bit.tobit
  mix = function(a, b) return tobit(band(a, b) + rshift(band(bxor(a, b), 0xFEFEFEFE), 1)) end
end

-- Sampling the middle square of src (w x h) down to a new size x size texture: squareStart sets
-- it up, squareRows fills rows (at most `rows`, about COVER_MS; nil: all), true when done.
-- The new texture is a blank PNG read in (app0:/assets/cover_canvas.png, ICON_PX square, never
-- custom art), not Graphics.createImage: that makes a render target, and freeing one crashes the
-- Vita (C2-12828-1), while every icon is freed sooner or later (Rebuild cache, Customise).
local CANVAS_FILE = "app0:/assets/cover_canvas.png"
local function squareStart(src, w, h, size)
  local side = math.min(w, h)
  local out = U.loadBuiltin(CANVAS_FILE)
  if out and (Graphics.getImageWidth(out) ~= size or Graphics.getImageHeight(out) ~= size) then
    pcall(Graphics.freeImage, out)
    out = nil
  end
  if not out then error("no " .. size .. " px canvas in " .. CANVAS_FILE) end
  return { src = src, size = size, y = 0, step = side / size,
           x0 = math.floor((w - side) / 2), y0 = math.floor((h - side) / 2), out = out }
end

local function squareRows(j, rows, t0)
  local src, out, size, step, x0, y0 = j.src, j.out, j.size, j.step, j.x0, j.y0
  local getPixel, drawPixel = Graphics.getPixel, Graphics.drawPixel
  local floor = math.floor
  local quad = step >= 2 and mix
  local q = step / 4
  local n = 0
  -- each row also goes to the cache file being made (j.png: util.pngWriter), from the values
  -- worked out here: the texture is never read back
  local png, bytes, row = j.png, U.colorBytes, j.png and {} or nil
  while j.y < size do
    local y = j.y
    if quad then
      -- average of four samples, a quarter of a step in from each corner of the source block
      local ya, yb = y0 + floor(y * step + q), y0 + floor(y * step + 3 * q)
      for x = 0, size - 1 do
        local xa, xb = x0 + floor(x * step + q), x0 + floor(x * step + 3 * q)
        local c = mix(mix(getPixel(xa, ya, src), getPixel(xb, ya, src)),
                      mix(getPixel(xa, yb, src), getPixel(xb, yb, src)))
        drawPixel(x, y, c, out)
        if row then row[x + 1] = bytes(c) end
      end
    else
      local sy = y0 + floor((y + 0.5) * step)
      for x = 0, size - 1 do
        local c = getPixel(x0 + floor((x + 0.5) * step), sy, src)
        drawPixel(x, y, c, out)
        if row then row[x + 1] = bytes(c) end
      end
    end
    if row then png.row(table.concat(row)) end
    j.y, n = y + 1, n + 1
    if rows and j.y < size and (n >= rows or now_ms() - t0 >= COVER_MS) then return false end
  end
  return true
end

local coverJob        -- the cover being sampled down: squareStart's table and it, w, h, ms
local coverWait = {}  -- titles whose cover waits for coverJob

function cancelCover(it)
  local j = coverJob
  if j and (not it or j.it == it) then
    coverJob = nil
    pcall(Graphics.freeImage, j.src)
    pcall(Graphics.freeImage, j.out)
  end
  for i = #coverWait, 1, -1 do
    if not it or coverWait[i] == it then table.remove(coverWait, i) end
  end
end

local function coverFailed(it, why)
  it.coverBad = true
  log("cover " .. it.id .. ": " .. tostring(why))
end

-- The source is freed; the sampled texture is the icon, saved to the cache first (before its
-- corners are rounded).
local function coverDone(j)
  pcall(Graphics.freeImage, j.src)
  pcall(Graphics.setImageFilters, j.out, FILTER_LINEAR, FILTER_LINEAR)
  local saved = ""
  if j.cache and j.png then
    local t0 = now_ms()
    if not System.doesDirExist(CACHE_DIR) then pcall(System.createDirectory, CACHE_DIR) end
    local okEnc, data = pcall(j.png.finish)
    local ok = okEnc and data and pcall(U.writeText, j.cache, data)
    if ok and cachedIds then cachedIds[j.it.id] = true end
    saved = ok and string.format(", saved in %d ms", now_ms() - t0) or ", not saved"
  end
  log(string.format("cover %s: %dx%d to %d px in %d ms%s", j.it.id, j.w, j.h, ICON_PX, j.ms, saved))
  return j.out
end

-- The title's cover as a texture; false: it is being sampled down (or waits its turn) and becomes
-- the icon later; nil: no cover, or one that will not load. now: sample it down at once.
-- The last loadIcon's parts (ms), for the slow icon log: the cover looked up, the sampled copy
-- looked for, the image read, the corners rounded.
local iconParts = { find = 0, cache = 0, load = 0, round = 0 }

local function loadCover(it, now)
  local t0 = now_ms()
  local path = not it.coverBad and coverSource(it)
  local t1 = now_ms()
  iconParts.find = t1 - t0
  if not path then return nil end
  -- sampled down before: the saved copy (looked for only when covers/.cache has one for the ID)
  local known = cachedSet()
  local size, cache, there
  if known == false or known[it.id] then
    size = U.fileSize(path)
    cache = size and cacheFile(it, size)
    there = cache and exists(cache)
  end
  iconParts.cache = now_ms() - t1
  if there then
    local img = loadImage(cache)
    if img and U.isPngTex(img) and Graphics.getImageWidth(img) == ICON_PX and Graphics.getImageHeight(img) == ICON_PX then
      return img
    end
    if img then pcall(Graphics.freeImage, img) end
    pcall(System.deleteFile, cache)
  end
  if coverJob and not now then
    if coverJob.it == it then return false end
    for _, w in ipairs(coverWait) do
      if w == it then return false end
    end
    coverWait[#coverWait + 1] = it
    return false
  end
  local img = loadImage(path)
  if not img then coverFailed(it, "cannot be read"); return nil end
  -- its pixels are read (sampling, rounding): a JPEG under a .png name would crash the Vita
  if not U.isPngTex(img) then pcall(Graphics.freeImage, img); coverFailed(it, "not a PNG"); return nil end
  local w, h = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
  if w == h and w <= 256 then return img end
  -- to be sampled down: where its copy goes (the size not taken above when none was listed)
  if not size then
    size = U.fileSize(path)
    cache = size and cacheFile(it, size)
  end
  local t0 = now_ms()
  local ok, j = pcall(squareStart, img, w, h, ICON_PX)
  if not ok then
    pcall(Graphics.freeImage, img)
    coverFailed(it, j)
    return nil
  end
  j.it, j.w, j.h, j.ms, j.cache = it, w, h, 0, cache
  if cache then j.png = U.pngWriter(ICON_PX, ICON_PX) end
  if not now then coverJob = j; return false end
  local done, err = pcall(squareRows, j, nil, t0)
  if not done then
    pcall(Graphics.freeImage, img)
    pcall(Graphics.freeImage, j.out)
    coverFailed(it, err)
    return nil
  end
  j.ms = now_ms() - t0
  return coverDone(j)
end

local iconMs = { load = 0, round = 0 }

-- The title's icon: its cover, else its system icon, else the blank one. A PSP ISO or EBOOT has no
-- system icon (psp.lua makes one). During the boot splash a cover is sampled down at once.
local function loadIcon(it)
  if it.icon and it.icon ~= IMG.noicon then return end -- one there already (psp.lua's): kept
  iconParts.find, iconParts.cache, iconParts.load, iconParts.round = 0, 0, 0, 0
  local t1 = now_ms()
  local img = loadCover(it, st.screen == "splash")
  if img == false then return end -- the cover becomes the icon in a few frames
  if not img and it.rom then
    -- no cover: roms.lua's shared icon for its system (a texture it owns), else the blank one
    local roms = ctx.roms
    local ok, src = false, nil
    if roms and roms.iconSource then ok, src = pcall(roms.iconSource, it) end
    if ok and src ~= nil and type(src) ~= "string" then
      it.icon, it.iconShared = src, true
    else
      it.icon = IMG.noicon
    end
    return
  end
  if not img and not (type(it.psp) == "table" and it.psp.kind ~= "bubble") then
    img = loadImage("ur0:appmeta/" .. it.id .. "/icon0.png")
    if not img and not it.game then img = loadImage("ux0:app/" .. it.id .. "/sce_sys/icon0.png") end
  end
  local t2 = now_ms()
  if img then it.icon = prepareIcon(img); noteIcon(it) else it.icon = IMG.noicon end
  iconParts.load = (t2 - t1) - iconParts.find - iconParts.cache
  iconParts.round = now_ms() - t2
  iconMs.load, iconMs.round = iconMs.load + (t2 - t1), iconMs.round + (now_ms() - t2)
end

-- Some rows of the cover being sampled down; when there is none, the next waiting one starts.
local function stepCover()
  local j = coverJob
  if not j then
    local it = table.remove(coverWait, 1)
    if it then loadIcon(it) end
    return
  end
  local t0 = now_ms()
  local ok, done = pcall(squareRows, j, COVER_ROWS, t0)
  j.ms = j.ms + (now_ms() - t0)
  if ok and not done then return end
  coverJob = nil
  if ok then
    j.it.icon = prepareIcon(coverDone(j))
    noteIcon(j.it)
  else
    pcall(Graphics.freeImage, j.src)
    pcall(Graphics.freeImage, j.out)
    coverFailed(j.it, done)
    loadIcon(j.it) -- its system icon instead
  end
end

-- Reading an icon from ur0:appmeta takes ~80 ms, so only the icons on screen are read before
-- the home screen shows. The rest wait in iconQueue and load one per frame while the user is
-- not pressing anything. A tile drawn before its icon is in asks for it (iconWant): it is read
-- at once, ahead of the queue.
local iconQueue, iconWant, iconAhead = {}, {}, {}
local iconBg = { ms = 0, n = 0 }
local AHEAD_MAX = 48 -- prefetch asks kept (the newest)
local iconSeen -- psp.lua's (setIconSeen): told of every title a tile draws, to do those icons first
local function iconOf(it)
  if iconSeen then iconSeen(it) end
  it.iconUse, it.iconEvicted = st.frame, nil
  if it.icon then return it.icon end
  -- a ROM without a cover: roms.lua's system texture at once (no file is read for it)
  if it.rom then
    local roms = ctx.roms
    local tex = roms and roms.sharedIcon and roms.sharedIcon(it)
    if tex then it.icon, it.iconShared = tex, true; return tex end
  end
  if not it.iconWanted then it.iconWanted, it.iconSkip = true, nil; iconWant[#iconWant + 1] = it end
  return IMG.noicon
end
local function ensureIcon(it)
  if it and not it.lib and not it.icon then loadIcon(it); it.iconUse = st.frame end
end

-- Icons read in the async slot (Graphics.loadImageAsync: Lua Player Plus's one, shared with
-- background.lua's art, roms.lua's cover downloads and the Homebrew screen), so a tile's icon is
-- not decoded on the frame (~20-25 ms a 128 px cover on the Vita, up to ~140 ms: a stutter per
-- tile as the library scrolled). One at a time. On the frame still: the file's header (imageInfo,
-- ~5 ms: a JPEG under a .png name must never have its pixels read, and too big a file is refused)
-- and the corners rounded. Not for the splash (it reads its icons at once) or a launch, and not
-- while the art wants the slot; held by another for SLOT_WAIT_MS (a download), an icon is read on
-- the frame as before. A load that never ends or gives nothing when the frame's way works turns
-- this off for the session (background.lua's rule for its art).
local ASYNC_STUCK_MS, SLOT_WAIT_MS = 4000, 300
local iconJob          -- { it, path, png, kind, at, dead, stuck }: the icon in the slot
local iconAsyncOff = false
local slotWaitAt, slotWaitFrame = nil, -1 -- since when (and the last frame) an icon waits for the slot another holds

local function iconBusy() return iconJob ~= nil end
function iconGone(it) if iconJob and (it == nil or iconJob.it == it) then iconJob.dead = true end end

local function slotFree()
  local bgm, roms, hb = ctx.background, ctx.roms, ctx.HB and ctx.HB.mod
  if not bgm or bgm.busy() or not (bgm.asyncOk and bgm.asyncOk()) then return false end
  if bgm.wantsSlot and bgm.wantsSlot() then return false end
  if roms and roms.busy and roms.busy() then return false end
  if hb and hb.busy and hb.busy() == true then return false end
  return true
end

-- The files loadIcon would read the icon from, in order, and what they are ("cover", "app"); nil
-- when it reads none (a ROM's shared system icon, a PSP game's) or only its own way will do (a
-- cover that has a sampled-down copy, or one that is not square: it.iconSync).
local function iconFiles(it)
  if (it.icon and it.icon ~= IMG.noicon) or it.iconSync then return nil end
  local path = not it.coverBad and coverSource(it)
  if path then
    local known = cachedSet()
    if known == false or known[it.id] then return nil end
    return { path }, "cover"
  end
  if it.rom or (type(it.psp) == "table" and it.psp.kind ~= "bubble") then return nil end
  local files = { "ur0:appmeta/" .. it.id .. "/icon0.png" }
  if not it.game then files[2] = "ux0:app/" .. it.id .. "/sce_sys/icon0.png" end
  return files, "app"
end

-- The first of the files that is there, started in the slot: true. "none": an app with neither
-- file (the blank icon, nothing read). false: loadIcon's way instead (a cover that will not load
-- or is not a PNG: it says why; too big; the slot refused).
local function startIcon(it, files, kind)
  for _, p in ipairs(files) do
    local info = U.imageInfo(p)
    if info then
      if not info.kind or U.tooBig(info) then return false end
      -- a cover to sample down (not a square of at most 256 px) or not a PNG: loadCover's way
      if kind == "cover" and (info.kind ~= "png" or info.w ~= info.h or (info.w or 999) > 256) then
        it.iconSync = true
        return false
      end
      if not pcall(Graphics.loadImageAsync, p) then return false end
      iconJob = { it = it, path = p, png = info.kind == "png", kind = kind, at = now_ms() }
      return true
    end
  end
  if kind == "app" then it.icon = IMG.noicon; return "none" end
  return false
end

-- The icon in the slot, once it is done: the item's icon, or freed (its item's icon freed or read
-- another way meanwhile; a cover that is not a square of at most 256 px: loadIcon samples it down
-- the next time a tile asks). Every frame, on the Homebrew screen too (index.lua).
local function pollIcon()
  local j = iconJob
  if not j then return end
  local state = System.getAsyncState()
  if state == 0 then
    if not j.stuck and now_ms() - j.at > ASYNC_STUCK_MS then
      -- the slot stays ours until the load ends (its late texture freed then); this icon and the
      -- rest are read on the frame
      j.stuck, iconAsyncOff = true, true
      log("icons: an async load is stuck (" .. j.path .. "): icons are read on the frame from now")
      -- (and the art: it would wait for the slot, ours till the load ends, maybe never)
      local bgm = ctx.background
      if bgm and bgm.asyncFailed then bgm.asyncFailed() end
      if not j.dead and not j.it.icon then loadIcon(j.it) end
    end
    return
  end
  iconJob = nil
  -- (no texture: getAsyncResult gives no values at all, and tonumber() of nothing raises)
  local res = state == 1 and System.getAsyncResult() or nil
  local img = tonumber(res)
  local it = j.it
  if j.stuck or j.dead or (it.icon and it.icon ~= IMG.noicon) then
    if img then pcall(Graphics.freeImage, img) end
    return
  end
  if not img then
    -- the same file read on the frame: if that works, the slot is to blame (background.lua's rule);
    -- if not, the file is (a damaged one): its item gets its icon the old way, the slot stays on
    img = loadImage(j.path)
    if not img then loadIcon(it); return end
    iconAsyncOff = true
    log("icons: an async load gave nothing (" .. j.path .. ") where the frame's worked: icons are read on the frame from now")
  else
    U.adoptImage(img, j.png)
  end
  if j.kind == "cover" then
    local w, h = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
    if not (w == h and w <= 256) then pcall(Graphics.freeImage, img); it.iconSync = true; return end
  end
  local t0 = now_ms()
  it.icon = prepareIcon(img)
  noteIcon(it)
  iconMs.load, iconMs.round = iconMs.load + (t0 - j.at), iconMs.round + (now_ms() - t0)
end

-- An icon asked for: read in the slot or on the frame ("started", "done"), or "busy": it needs the
-- slot, which is not free yet (it stays first in its queue).
local function iconStep(it)
  local bgm = ctx.background
  -- (the slot broken for the art too: no icon waits for it)
  if not iconAsyncOff and st.screen ~= "splash" and bgm and bgm.asyncOk and bgm.asyncOk() then
    local files, kind = iconFiles(it)
    if files then
      if iconJob then return "busy" end
      if slotFree() then
        slotWaitAt = nil
        local r = startIcon(it, files, kind)
        if r == true then return "started" elseif r == "none" then return "done" end
      else
        local f = st.frame or 0
        if not slotWaitAt or f - slotWaitFrame > 1 then slotWaitAt = now_ms() end -- (a new wait)
        slotWaitFrame = f
        if now_ms() - slotWaitAt < SLOT_WAIT_MS then return "busy" end
        slotWaitAt = nil -- (read on the frame: the next icon waits afresh)
      end
    end
  end
  loadIcon(it)
  return "done"
end

-- A tile about to come on screen (the rows past the last one drawn, in the scroll direction): its
-- icon is read when no tile on screen waits for one and the user let go for a moment.
local function prefetch(it)
  if not it or it.lib or it.icon or it.iconWanted or it.iconAhead then return end
  it.iconAhead, it.iconSkip = true, nil
  iconAhead[#iconAhead + 1] = it
  if #iconAhead > AHEAD_MAX then table.remove(iconAhead, 1).iconAhead = nil end
end

-- Nothing more is read for it: its cover being sampled down (or waiting) is given up, and the
-- icon queues pass it by (it.iconSkip, cleared when a tile asks again: no search of the queues).
-- Its icon stays as it is; a tile that draws it again asks again (iconOf).
function dropPending(it)
  if not it then return end
  cancelCover(it)
  it.iconWanted, it.iconAhead, it.iconSkip = nil, nil, true
end

-- Above ICON_CAP, free the least recently drawn icons down to EVICT_TO (in update only: never
-- while a frame is drawn). Kept: the selected title, the open panel's, the one launching, a
-- cover being sampled down, and anything drawn in the last KEEP_FRAMES frames.
local EVICT_TO, KEEP_FRAMES = ICON_CAP - 16, 30
local SHARED_MS = 8
local evictBlocked = -1 -- ownedN when nothing could be freed (no new pass till it changes)
local function evictIcons()
  if ownedN <= ICON_CAP or ownedN == evictBlocked then return end
  local frame = st.frame or 0
  local cur = ctx.home and ctx.home.current and ctx.home.current()
  local o = st.overlay
  local oi, oc = o and o.item, o and o.custom
  local busy = coverJob and coverJob.it
  local li = type(st.launching) == "table" and st.launching.item or nil
  local cand = {}
  for it in pairs(owned) do
    if it ~= cur and it ~= oi and it ~= oc and it ~= li and it ~= busy
      and frame - (it.iconUse or -1e9) >= KEEP_FRAMES then
      cand[#cand + 1] = it
    end
  end
  if #cand == 0 then evictBlocked = ownedN; return end
  table.sort(cand, function(a, b)
    local ua, ub = a.iconUse or -1e9, b.iconUse or -1e9
    if ua ~= ub then return ua < ub end
    return tostring(a.id) < tostring(b.id)
  end)
  local n = 0
  for _, it in ipairs(cand) do
    if ownedN <= EVICT_TO then break end
    freeIcon(it, nil)
    it.iconEvicted = true
    n = n + 1
  end
  evictBlocked = -1
  log(string.format("icons: evicted %d, live %d (cap %d)", n, ownedN, ICON_CAP))
end

-- A cover file made square and ICON_PX in place, a few rows a frame while no cover on screen is
-- being sampled (roms.lua's downloads: full box art, which loadCover would sample down the first
-- time it is shown; a square of at most 256 px it draws as it is). Never during a launch.
local shrinkQueue, shrinkJob = {}, nil
local function shrinkFile(path)
  for _, p in ipairs(shrinkQueue) do if p == path then return end end
  shrinkQueue[#shrinkQueue + 1] = path
end

local function stepShrink()
  if coverJob or st.launching then return end
  local j = shrinkJob
  if not j then
    local path = table.remove(shrinkQueue, 1)
    if not path then return end
    local img = U.pngWriter and exists(path) and U.isPng(path) and loadImage(path)
    if not img then return end
    if not U.isPngTex(img) then pcall(Graphics.freeImage, img); return end
    local w, h = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
    if w == h and w <= 256 then pcall(Graphics.freeImage, img); return end
    local ok, nj = pcall(squareStart, img, w, h, ICON_PX)
    if not ok then pcall(Graphics.freeImage, img); log("shrink " .. path .. ": " .. tostring(nj)); return end
    nj.path, nj.w, nj.h, nj.ms, nj.png = path, w, h, 0, U.pngWriter(ICON_PX, ICON_PX)
    shrinkJob = nj
    return
  end
  local t0 = now_ms()
  local ok, done = pcall(squareRows, j, COVER_ROWS, t0)
  j.ms = j.ms + (now_ms() - t0)
  if ok and not done then return end
  shrinkJob = nil
  pcall(Graphics.freeImage, j.src)
  pcall(Graphics.freeImage, j.out)
  local okEnc, data = false, nil
  if ok then okEnc, data = pcall(j.png.finish) end
  -- written next to it, then put in its place: a half-written cover never replaces the box art
  local tmp = j.path .. ".tmp"
  if okEnc and data and pcall(U.writeText, tmp, data) and U.fileSize(tmp) == #data then
    pcall(System.deleteFile, j.path)
    pcall(System.rename, tmp, j.path)
    log(string.format("shrink %s: %dx%d to %d px in %d ms", j.path:match("[^/]+$"), j.w, j.h, ICON_PX, j.ms))
  else
    pcall(System.deleteFile, tmp)
    log("shrink " .. j.path .. ": " .. (ok and "not saved" or tostring(done)))
  end
end

-- A step over SLOW_ICON_MS is logged: what it was (cover, shrink, evict, want, ahead, queue, asset)
-- and for whom, so a hitch can be put down to a file.
local SLOW_ICON_MS = 100
local function slowIcon(what, t0, it)
  local ms = now_ms() - t0
  if ms >= SLOW_ICON_MS then
    local p = iconParts
    log(string.format("icons: %s took %d ms%s", what, ms, it and (": " .. tostring(it.id) .. " "
      .. tostring(it.rom and "rom" or it.psp and "psp" or "app")
      .. string.format(" (find %d, cache %d, load %d, round %d)", p.find, p.cache, p.load, p.round)) or ""))
  end
end

local function loadPendingIcons()
  if st.screen == "splash" then return end
  pollIcon()
  local t0 = now_ms()
  stepCover()
  slowIcon("cover sampling", t0)
  t0 = now_ms()
  stepShrink()
  slowIcon("cover shrink", t0)
  t0 = now_ms()
  evictIcons()
  slowIcon("evict", t0)
  if st.launching then return end
  -- a tile on screen without its icon: read it now, one per frame. A tile that went by (not drawn
  -- in the last few frames: scrolled past) is dropped; it asks again if it comes back.
  -- ROMs that get their system's shared icon read no image: more of those in the same frame, while
  -- under SHARED_MS (a Retro grid's first frames ask for twenty).
  local frame = st.frame or 0
  local tw, any = now_ms(), false
  -- Home's selected tile first (the big one, drawn after the row: it would wait for all of them)
  local cur = st.screen == "home" and ctx.home and ctx.home.current and ctx.home.current()
  -- (not while its cover is being sampled down or waits for that: it has no icon to read yet,
  -- and would take every frame's turn from the rest of the row)
  if cur and coverJob and coverJob.it == cur then cur = nil end
  if cur then for _, w in ipairs(coverWait) do if w == cur then cur = nil; break end end end
  if cur and cur.iconWanted and iconWant[1] ~= cur then
    for i = 2, #iconWant do
      if iconWant[i] == cur then table.remove(iconWant, i); table.insert(iconWant, 1, cur); break end
    end
  end
  while #iconWant > 0 do
    local it = iconWant[1]
    if not it.icon and not it.iconSkip and frame - (it.iconUse or frame) <= 2 then
      t0 = now_ms()
      local r = iconStep(it)
      if r == "busy" then return end
      table.remove(iconWant, 1)
      it.iconWanted, it.iconUse = nil, frame
      slowIcon("an icon on screen", t0, it)
      any = true
      if r == "started" or not it.iconShared or now_ms() - tw >= SHARED_MS then return end
    else
      table.remove(iconWant, 1)
      it.iconWanted = nil
    end
  end
  if any then return end
  -- then the tiles just ahead, once the user has let go for a moment
  if #iconAhead > 0 and now_ms() - st.lastInputAt >= 120 then
    while #iconAhead > 0 do
      local it = iconAhead[#iconAhead]
      if not it.icon and not it.iconSkip then
        t0 = now_ms()
        if iconStep(it) == "busy" then return end
        table.remove(iconAhead)
        it.iconAhead, it.iconUse = nil, st.frame
        slowIcon("an icon ahead", t0, it)
        return
      end
      table.remove(iconAhead)
      it.iconAhead = nil
    end
  end
  local LATER_ASSETS = U.LATER_ASSETS
  if #iconQueue == 0 and #LATER_ASSETS == 0 then return end
  local n = now_ms()
  if n - st.lastInputAt < 450 or n < st.iconIdleFrom then return end
  if #iconQueue == 0 then
    local name = table.remove(LATER_ASSETS, 1)
    local _ = IMG[name]
    slowIcon("asset " .. tostring(name), n)
    return
  end
  while #iconQueue > 0 do
    local it = iconQueue[1]
    if not it.icon and not it.iconSkip then
      if iconStep(it) == "busy" then return end
      table.remove(iconQueue, 1)
      iconBg.ms, iconBg.n = iconBg.ms + (now_ms() - n), iconBg.n + 1
      slowIcon("a queued icon", n, it)
      break
    end
    table.remove(iconQueue, 1)
  end
  if #iconQueue == 0 then
    log(string.format("icons in the background: %d in %d ms", iconBg.n, iconBg.ms))
  end
end
-- Rebuild cache, before the scan: free every installed title's icon (hidden ones and ROMs too),
-- give up the covers being sampled down, empty the icon queues, list covers/ again (a broken cover
-- is tried again) and call roms.reset(). The old tables keep IMG.noicon.
local function releaseIcons()
  cancelCover()
  iconGone(nil) -- (an icon in the slot: freed when its load ends)
  for i = #iconQueue, 1, -1 do iconQueue[i] = nil end
  for i = #iconWant, 1, -1 do iconWant[i] = nil end
  for i = #iconAhead, 1, -1 do iconAhead[i].iconAhead = nil; iconAhead[i] = nil end
  for _, group in ipairs({ st.allGames, st.allApps, st.allRoms or {}, hiddenList }) do
    for _, it in ipairs(group) do
      freeIcon(it, IMG.noicon)
      it.coverBad, it.iconSync = nil, nil
    end
  end
  -- icons of items no list holds any more
  local left = {}
  for it in pairs(owned) do left[#left + 1] = it end
  for _, it in ipairs(left) do freeIcon(it, IMG.noicon) end
  covers, cachedIds = nil, nil
  -- roms.lua forgets its scan and its shared icons (the ROM items above no longer point at them)
  if ctx.roms and ctx.roms.reset then
    local ok, err = pcall(ctx.roms.reset)
    if not ok then log("roms: reset: " .. tostring(err)) end
  end
end

-- A title's cover was added, changed or removed (custom.lua): list covers/ again and read its
-- icon again (the cover, else its own; a PSP game's psp.lua makes again when its tile asks).
local function refreshCover(it)
  covers = nil
  if not it then return end
  forgetCache(it.id)
  it.coverBad, it.iconSync = nil, nil
  freeIcon(it, nil)
  loadIcon(it)
end

---------------------------------------------------------------- favourites

local favs = {}
local function loadFavs()
  for id in (readText(DATA_DIR .. "/favourites.txt") or ""):gmatch("[%w_]+") do favs[id] = true end
end
local function saveFavs()
  local out = {}
  for id in pairs(favs) do out[#out + 1] = id end
  table.sort(out)
  pcall(writeText, DATA_DIR .. "/favourites.txt", table.concat(out, "\n"))
end

local function toggleFav(it)
  local toast = ctx.ui.toast
  if favs[it.id] then favs[it.id] = nil; toast(L.favRemoved) else favs[it.id] = true; toast(L.favAdded) end
  saveFavs()
  -- the Favourites row on Home (it comes and goes with the first and the last favourite)
  local home = ctx.home
  if home and home.rebuild then
    home.rebuild()
    if st.screen == "home" then home.onSelectionChanged(false) end
  end
  if st.screen == "library" and ctx.library.lib.tab == "favs" then ctx.library.build(it.id) end
end

---------------------------------------------------------------- installs

-- An app the Homebrew screen just installed: add it, or refresh it, without a full rescan
-- (that would drop every icon already loaded). The caller rebuilds the home rows.
local function addOrRefresh(id)
  local title, version = id, ""
  local ok, info = pcall(System.extractSfo, "ux0:app/" .. id .. "/sce_sys/param.sfo")
  if ok and info then
    title = cleanTitle(info.title or info.short_title or id):gsub("[\t\r\n]", " ")
    version = info.version or ""
  end
  local found
  for _, group in ipairs({ st.allGames, st.allApps, hiddenList }) do
    for _, it in ipairs(group) do if it.id == id then found = it end end
  end
  byIdDirty = true
  if found then
    found.title, found.version, found.libLabel, found.kind = title, version, nil, kindOf(id)
    found.customName = nil -- the title just read is its real one
    applyName(found)
    freeIcon(found, nil)
  else
    -- installed again: a title hidden before it went is shown (the user asked for it)
    if isHidden(id) then hidden[id] = nil; saveHidden() end
    local it = { id = id, title = title, version = version, game = isGame(id), kind = kindOf(id) }
    applyName(it)
    local group = it.game and st.allGames or st.allApps
    group[#group + 1] = it
    table.sort(group, byRecent)
  end
end

-- The installed title with this ID (hidden or not, ROMs too), or nil. byId is made again after
-- any change to the lists (byIdDirty); the first item with an ID wins, as a search in list order.
local byId = {}
local function find(id)
  if byIdDirty then
    byId = {}
    for _, group in ipairs({ st.allGames, st.allApps, st.allRoms or {}, hiddenList }) do
      for _, it in ipairs(group) do
        if it.id and byId[it.id] == nil then byId[it.id] = it end
      end
    end
    byIdDirty = false
  end
  return byId[id]
end

-- The title lists changed (install, class change): rebuild the home rows (they keep their
-- selection by ID) and the library if it is in front, and lay out the screen in front again.
local function listsChanged()
  byIdDirty = true
  st.listsGen = (st.listsGen or 0) + 1 -- (library.lua's per-system index and sorted lists go stale)
  local home = ctx.home
  home.rebuild()
  if st.screen == "library" then
    local cur = home.current()
    ctx.library.build(cur and cur.id)
  elseif st.screen == "home" then
    home.onSelectionChanged(false)
  end
end

local function saveClasses()
  local out = {}
  for id, group in pairs(classes) do out[#out + 1] = id .. "=" .. group end
  table.sort(out)
  pcall(writeText, CLASSES_FILE, table.concat(out, "\n") .. "\n")
end

-- Put a title in Games or Apps ("games" / "apps"; nil: back to the title ID rule), remember it
-- in classes.txt, move it if it is installed, and rebuild the rows.
local function setClass(id, group)
  if group ~= "games" and group ~= "apps" then group = nil end
  if not classes then loadClasses() end
  if classes[id] ~= group then
    classes[id] = group
    saveClasses()
  end
  local it = find(id)
  if not it or it.rom or it.game == isGame(id) then return end -- not installed, a ROM, or already in its row
  byIdDirty = true
  if isHidden(id) then
    it.game = not it.game -- a hidden title stays in the hidden list, in its new group
  else
    local from = it.game and st.allGames or st.allApps
    for i, v in ipairs(from) do if v == it then table.remove(from, i); break end end
    it.game = not it.game
    local to = it.game and st.allGames or st.allApps
    to[#to + 1] = it
    table.sort(to, byRecent)
  end
  -- games and apps look for their art and icon in different places
  ctx.background.forget(id)
  if it.icon == IMG.noicon then it.icon, it.iconWanted = nil, nil end
  listsChanged()
end

---------------------------------------------------------------- hide, launch, uninstall

-- Hide a title (on) or show it again, remember it in hidden.txt, and rebuild the rows. Returns
-- true when something changed.
local function setHidden(id, on)
  if not hidden then loadHidden() end
  on = on and true or nil
  if hidden[id] == on then return false end
  hidden[id] = on
  saveHidden()
  byIdDirty = true
  if on then
    for _, group in ipairs({ st.allGames, st.allApps, st.allRoms or {} }) do
      for i, v in ipairs(group) do
        if v.id == id then hiddenList[#hiddenList + 1] = table.remove(group, i); break end
      end
    end
  else
    for i, v in ipairs(hiddenList) do
      if v.id == id then
        table.remove(hiddenList, i)
        if v.rom then
          st.allRoms[#st.allRoms + 1] = v -- (no sort: every view sorts its own list)
        else
          local group = v.game and st.allGames or st.allApps
          group[#group + 1] = v
          table.sort(group, byRecent)
        end
        break
      end
    end
  end
  listsChanged()
  return true
end

-- A launch (pushRecent, just before launchApp): count it, note the time, and show the title
-- again if it was hidden (as a console does). What it was before goes in undo first. A file whose
-- snapshot is not known (see snapshot) is not changed, in the lists either: that part of the
-- launch is not recorded (logged), as for recent.txt, so a failed launch never has to put it back.
noteLaunch = function(id, undo)
  local statsText, why = snapshot(STATS_FILE)
  if statsText == nil then
    log("stats: stats.txt cannot be read (" .. tostring(why) .. "), the launch is not counted")
  else
    local was = ownStats(id)
    undo.stat = was and { was.launches, was.last, was.playSecs } or false
    undo.statsText = statsText
    local s = statsFor(id)
    s.launches = s.launches + 1
    s.last = U.clockStamp() or s.last
    saveStats()
  end
  if isHidden(id) then
    local hiddenText, whyHidden = snapshot(HIDDEN_FILE)
    if hiddenText == nil then
      log("hidden: hidden.txt cannot be read (" .. tostring(whyHidden) .. "), " .. id .. " stays hidden")
      return
    end
    undo.hiddenText, undo.unhid = hiddenText, true
    setHidden(id, false)
  end
end

-- launchApp failed after pushRecent: put back what it changed (undo: what it returned), in the
-- lists and on the card: recent.txt, stats.txt and hidden.txt byte for byte, or deleted when they
-- were surely not there. A file whose snapshot is not known is never written or deleted here (the
-- lists alone go back). Never raises; true when all went back.
local function undoLaunch(undo)
  if type(undo) ~= "table" then return true end
  local id, failed = undo.id, {}
  if undo.recent ~= nil and not putBack(RECENT_FILE, undo.recent) then failed[#failed + 1] = "recent.txt" end
  if undo.stat ~= nil and not pcall(function()
    if undo.stat then
      local s = statsFor(id)
      s.launches, s.last, s.playSecs = undo.stat[1], undo.stat[2], undo.stat[3]
    else
      statsById[id] = nil
    end
    if undo.statsText ~= nil and not putBack(STATS_FILE, undo.statsText) then saveStats() end
  end) then failed[#failed + 1] = "stats.txt" end
  if undo.unhid and not pcall(function()
    if not isHidden(id) then -- hidden again in the lists (peelHidden moves it); the file below
      hidden[id] = true
      peelHidden(st.allGames, st.allApps, st.allRoms)
      listsChanged()
    end
    if undo.hiddenText ~= nil and not putBack(HIDDEN_FILE, undo.hiddenText) then saveHidden() end
  end) then failed[#failed + 1] = "hidden.txt" end
  log("not started: " .. tostring(id) .. "'s recent, play count and hidden state put back"
    .. (#failed > 0 and (", but for " .. table.concat(failed, ", ")) or ""))
  return #failed == 0
end

-- After an uninstall: forget the title everywhere (rows, favourites, recently played, play stats,
-- Games/Apps class, hidden) and rebuild the rows. Its cover file stays. Nothing more is read for
-- it (its cover work is given up). Its icon texture is freed, unless keepIcon: then it stays for
-- the caller to draw, and to free with freeIcon once nothing draws it. Returns the item, or nil.
local function removeTitle(id, keepIcon)
  local it
  byIdDirty = true
  for _, group in ipairs({ st.allGames, st.allApps, st.allRoms or {}, hiddenList }) do
    for i, v in ipairs(group) do
      if v.id == id then it = table.remove(group, i); break end
    end
    if it then break end
  end
  if it then
    if keepIcon then dropPending(it) else freeIcon(it, IMG.noicon) end
  end
  if favs[id] then favs[id] = nil; saveFavs() end
  if ctx.categories then pcall(ctx.categories.forget, id) end
  if ownStats(id) then statsById[id] = nil; saveStats() end
  if getClass(id) then classes[id] = nil; saveClasses() end
  if isHidden(id) then hidden[id] = nil; saveHidden() end
  local recent, out = readRecent(), {}
  for _, v in ipairs(recent) do if v ~= id then out[#out + 1] = v end end
  if #out ~= #recent then pcall(writeText, DATA_DIR .. "/recent.txt", table.concat(out, "\n")) end
  recentRank[id] = nil
  orderGen = orderGen + 1
  ctx.background.forget(id)
  listsChanged()
  return it
end

-- Give a title a custom name (nil or "": its own again), remember it in names.txt, and sort and
-- rebuild the rows. Returns the name now shown.
local function setName(it, name)
  if not names then loadNames() end
  name = name and cleanTitle(tostring(name)):gsub("[%c]", " ") or ""
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if #name > 80 then name = name:sub(1, 80):gsub("[\192-\253][\128-\191]*$", "") end
  local id = it.id
  -- its own title again: no custom name
  if name == "" or name == (it.customName and it.realTitle or it.title) then name = nil end
  if names[id] ~= name then
    names[id] = name
    local out = {}
    for k, v in pairs(names) do out[#out + 1] = k .. "\t" .. v end
    table.sort(out)
    local ok, err = pcall(writeText, NAMES_FILE, table.concat(out, "\n") .. (#out > 0 and "\n" or ""))
    if not ok then log("names.txt: " .. tostring(err)) end
  end
  applyName(it)
  table.sort(st.allGames, byRecent)
  table.sort(st.allApps, byRecent)
  listsChanged()
  return it.title
end

-- The ID shown for a title (home hero, Information). PSP files have made-up IDs (PSP_...): their
-- disc ID instead ("" without one); a PSP bubble keeps its own title ID.
local function shownId(it)
  if it.psp and it.psp.kind ~= "bubble" then return it.psp.discId or "" end
  return it.id
end

return {
  isGameId = isGameId, isGame = isGame, kindOf = kindOf,
  kindLabel = function(it) return it.kind and L["kind_" .. it.kind] or nil end, getClass = getClass, setClass = setClass,
  listsChanged = listsChanged, readRecent = readRecent, pushRecent = pushRecent, byTitle = byTitle, sortKey = sortKey,
  byRecent = byRecent, scanApps = scanApps, loadIcon = loadIcon, iconOf = iconOf, ensureIcon = ensureIcon,
  prefetch = prefetch, iconQueue = iconQueue, iconMs = iconMs, loadPendingIcons = loadPendingIcons,
  iconBusy = iconBusy, pollIcon = pollIcon,
  -- a tile on screen waits for its icon: the art (background.lua) lets the icons have the slot
  -- first (blank tiles after a tab switch, filling in one by one, looked like the row moving)
  iconsWanted = function() return #iconWant > 0 end,
  freeIcon = freeIcon, noteIcon = noteIcon, liveIcons = function() return ownedN end, ICON_CAP = ICON_CAP, releaseIcons = releaseIcons, hasCover = hasCover, coverPath = coverPath,
  refreshCover = refreshCover, shrinkFile = shrinkFile, applyName = applyName, setName = setName, customName = customName,
  setIconSeen = function(fn) iconSeen = fn end,
  favs = favs, loadFavs = loadFavs, saveFavs = saveFavs, toggleFav = toggleFav,
  addOrRefresh = addOrRefresh, find = find,
  -- find's table (ID -> title, hidden ones too) and the hidden set, for a loop over many IDs
  -- (categories.lua); the tables are replaced, not changed, when a list changes: ask again then
  idIndex = function() find(""); if not hidden then loadHidden() end; return byId, hidden end,
  stats = stats, reloadTracked = reloadTracked, addPlaySession = addPlaySession, isHidden = isHidden, setHidden = setHidden,
  hiddenItems = hiddenItems, peelHidden = peelHidden, rescannedRoms = rescannedRoms, takeOut = takeOut, removeTitle = removeTitle,
  undoLaunch = undoLaunch, recentRank = function(id) return recentRank[id] end,
  scannedRecent = function() return scannedRecent end, shownId = shownId,
  orderGen = function() return orderGen end,
}

end
