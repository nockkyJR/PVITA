-- Homebrew: browse the PSVitaAlive homebrew catalogue and install VPKs from inside Vita Home.
--
-- Catalogue: https://raw.githubusercontent.com/VegettoSan/PSVitaAlive/main/catalog.json
-- "Homebrew catalog curation and original metadata: PS Vita Alive Store (PSVitaAlive) and
-- contributors" (CC0 / CC BY 4.0). Only "Download / VPK" links are used: game-data bundles,
-- "Game Files" links and PSVitaAlive's commercial-game catalogues are left out on purpose.
--
-- Lua Player Plus runs one async task at a time (image loads, downloads, unzip), shared with
-- Vita Home's background art loader, so every job here goes through one slot and only starts
-- when ctx.asyncIdle() says Vita Home is not using it.
--
-- index.lua loads this file with dofile("app0:/store.lua")(ctx) and calls Store.open, update
-- (every frame), input and draw (on the "store" screen). Store.open(tid) opens that title's page
-- (HB.open(tid): the Retro category's missing-emulator dialog), once the catalogue has it.
--
-- Lua Player Plus reports neither curl's result nor what sceIoRemove, sceIoRename or installApp
-- made of it, so nothing here trusts a download, a delete, an unzip or an install until the files
-- say so: a VPK must be a whole ZIP (its end-of-archive record is there) and must really have
-- replaced the old download.vpk, the unpacking folder must be new and empty, the unpacked folder
-- must have sce_sys/param.sfo and eboot.bin, and after installApp ux0:app/<id> must carry the
-- unpacked APP_VER and the unpacked eboot.bin. A download can't be cancelled either: one that
-- stops growing for a minute is shown as stalled, and the user may leave; it keeps the async slot
-- until it really ends, and is then thrown away.

return function(ctx)

local W, H = ctx.W, ctx.H
local F, IMG = ctx.F, ctx.IMG
local text, textWidth, textCentered = ctx.text, ctx.textWidth, ctx.textCentered
local fitText, wrapText = ctx.fitText, ctx.wrapText
local white, withAlpha, clamp, easeOut, approach = ctx.white, ctx.withAlpha, ctx.clamp, ctx.easeOut, ctx.approach
local now_ms, log, toast = ctx.now_ms, ctx.log, ctx.toast
local readText, writeText, exists = ctx.readText, ctx.writeText, ctx.exists
local WHITE = ctx.WHITE

local CATALOG_URL = "https://raw.githubusercontent.com/VegettoSan/PSVitaAlive/main/catalog.json"
local DIR = ctx.DATA_DIR .. "/store"
local CACHE = DIR .. "/catalog.tsv"
local STATE_FILE = DIR .. "/state.txt"
local JSON_FILE = DIR .. "/catalog.json"
local ICON_DIR = DIR .. "/icons"
local SHOT_DIR = DIR .. "/shots"
-- tools/store_icons.py builds icons.pak on the PC (every catalogue icon, 96 px) and sends it
-- over. Icons are read out of it one at a time as tiles need them: unpacking 1600 small files
-- onto the memory card took about 4 minutes on the Vita.
local PAK_FILE = DIR .. "/icons.pak"
local PAK_TMP = DIR .. "/icon_tmp.png" -- Graphics.loadImage only takes a path
local WALL = "app0:/assets/homebrew_bg.jpg" -- also behind the Homebrew tile on the home screen
local VPK_FILE = DIR .. "/download.vpk"
local PKG_DIR = DIR .. "/pkg"
local REFRESH_AFTER = 6 * 3600 -- seconds
local MAX_ICONS = 64           -- icon textures kept in memory
local STALL_MS = 60000         -- a VPK download that has not grown for this long is stalled
local DRAG_SLOP = 10           -- pixels a finger moves before the page follows it (and it is no tap)
local UNZIP_WAIT_MS = 3000     -- how long an unzip refused as "busy" with the slot free is retried
local GUARD_CAP_MS = 4000      -- the keyboard guard's time limit, only if the controls can't be read
local PROOF_CHUNK = 4096       -- bytes of eboot.bin read at its start, middle and end (proofOf)

-- the PSVitaAlive download server may not be used by other apps (its CATALOG_LICENSE.md)
local BLOCKED_HOSTS = { ["downloads.vegettosandev.com"] = true }

---------------------------------------------------------------- text

local STRINGS = {
  en = {
    title = "Homebrew", all = "All", games = "Games", ports = "Ports", emulators = "Emulators",
    utilities = "Utilities", media = "Media", category = "Category",
    sortVerified = "Verified first", sortNewest = "Newest", sortAZ = "A-Z", sort = "Sort",
    count = "%d apps", search = "Search", searchFor = "\"%s\"", details = "Details", back = "Back",
    clear = "Clear search", install = "Install", reinstall = "Reinstall", open = "Open",
    installed = "Installed", screenshots = "Screenshots", noShots = "No screenshots",
    gettingCatalog = "Getting the catalogue...", gotBytes = "%s downloaded",
    preparing = "Preparing the catalogue...", updating = "Updating...",
    noNetwork = "No network. Turn on Wi-Fi, then try again.",
    catalogFailed = "Couldn't get the catalogue.", tryAgain = "Try again",
    noResults = "Nothing found", noResultsHint = "Try another word, or another category.",
    about = "About", requirements = "Requirements",
    titleId = "Title ID", version = "Version", size = "Size", status = "Status", source = "Source",
    downloading = "Downloading  %s / %s", unpacking = "Unpacking...", installing = "Installing...",
    keepOpen = "Keep PVITA open until this finishes.",
    installedToast = "%s is installed", failed = "Install failed: %s",
    noSpace = "not enough free space on ux0:", notVpk = "the download is not a VPK",
    noDownload = "the download did not finish", noSfo = "no param.sfo in the VPK",
    promoteFailed = "the system did not install it", busy = "Another download is running",
    noEboot = "no eboot.bin in the VPK", badSfo = "the VPK's param.sfo is damaged",
    unpackFailed = "the VPK could not be unpacked",
    saveFailed = "the download could not be saved on ux0:",
    stagingFailed = "old unpacked files could not be removed",
    update = "Update", updateAvailable = "Update available", installedVersion = "Installed version",
    updatedToast = "%s is updated", cancel = "Cancel", from = "From", freeAfter = "Free space after",
    approx = "about %s", unknown = "-",
    confirmInstall = "Download and install this homebrew?",
    confirmReinstall = "Download it again and reinstall it?",
    confirmUpdate = "Update from version %s to %s?",
    stalled = "Download stalled. You can leave; it will be discarded.", leave = "Leave",
    stuck = "The stalled download has not ended yet. Try again later.",
    credit = "Catalogue: PS Vita Alive Store (PSVitaAlive) and contributors, CC BY 4.0",
    st = { Verified = "Developer verified", Legacy = "Older project", Archive = "Preserved record" },
    cat = { ports = "Port", games = "Game", demos = "Demo", emulators = "Emulator", media = "Media",
            utilities = "Utility", networking = "Network", system = "System", customization = "Customisation",
            plugins = "Plugin", development = "Development", modding = "Modding", education = "Education",
            accessibility = "Accessibility" },
  },
}
local S = STRINGS.en

local TABS = { "all", "games", "ports", "emulators", "utilities", "media" }
local GROUP = { games = "games", demos = "games", ports = "ports", emulators = "emulators", media = "media" }
local function groupOf(cid) return GROUP[cid] or "utilities" end
-- which home row an installed title belongs on (ctx.onInstalled)
local function homeGroup(cid) return (cid == "games" or cid == "demos" or cid == "ports") and "games" or "apps" end

local SORTS = { "verified", "newest", "az" }
local SORT_NAME = { verified = "sortVerified", newest = "sortNewest", az = "sortAZ" }

---------------------------------------------------------------- layout (same grid as the Game Library)

local COLS, TILE, PX, PY = 7, 96, 124, 134
local X0 = (W - ((COLS - 1) * PX + TILE)) / 2
local TOP, BOTTOM, CELL_H = 104, 496, 122

---------------------------------------------------------------- state

local Store = {}
local items = {}  -- installable catalogue entries
local view = {}   -- the current tab, search and sort
local st = { tab = "all", sel = 1, scroll = 0, scrollT = 0, t = 1, sort = "verified", query = "" }
local mode = "grid"   -- "grid" or "detail"
local detail = nil    -- { item, btn, scroll, scrollT, shot, t }
local catalog = { stamp = nil, want = false, busy = false, failed = false, co = nil, err = nil }
local packIdx = nil  -- title ID -> { offset, length } in icons.pak
local wall = nil     -- the wallpaper texture (false if it would not load)
local job = nil       -- the async task this module is running
local inst = nil      -- install in progress
local confirm = nil   -- the "Install?" dialog: { item, kind, free, t }
local kb = false      -- the system keyboard is open
local guard = nil     -- the keyboard just closed: input waits until everything is let go
local focus = false   -- Store.input ran this frame (the store is on screen, nothing over it)
local drawnAt = -1000 -- last frame the store was drawn (icons only download while it is)
local netInit = false
-- What Vita Home installed (kept in state.txt): catalogue title ID -> { id = the title ID the
-- VPK really installed, ver = its APP_VER, v = the catalogue version at the time }.
local records = {}
local verCache = {}   -- title ID -> APP_VER of the installed app (false: unreadable)
-- touch scrolling: the finger, and the glide after it lets go
local drag = { down = false, moving = false, obj = nil, y0 = 0, y = 0, s0 = 0, vel = 0, glide = nil }

local function fmtSize(n)
  n = tonumber(n) or 0
  if n >= 1024 * 1024 * 1024 then return string.format("%.1f GB", n / 1073741824) end
  if n >= 1024 * 1024 then return string.format("%.1f MB", n / 1048576) end
  if n >= 1024 then return string.format("%d KB", math.floor(n / 1024)) end
  return string.format("%d B", n)
end

local function stamp()
  local ok, _, d, mo, y = pcall(System.getDate)
  local ok2, h, mi, sec = pcall(System.getTime)
  if not (ok and ok2 and y and h) then return 0 end
  return (((y * 12 + mo) * 31 + d) * 24 + h) * 3600 + mi * 60 + sec
end

local function mkdir(p)
  if not System.doesDirExist(p) then pcall(System.createDirectory, p) end
end

local function fileSize(p)
  local ok, n = pcall(function()
    local h = System.openFile(p, FREAD)
    local size = System.sizeFile(h)
    System.closeFile(h)
    return size
  end)
  return ok and tonumber(n) or 0
end

local function fileHead(p, n)
  local ok, s = pcall(function()
    local h = System.openFile(p, FREAD)
    local s = System.readFile(h, n)
    System.closeFile(h)
    return s
  end)
  return ok and s or ""
end

local function u16(s, i) local a, b = s:byte(i, i + 1); return a + b * 256 end
local function u32(s, i) local a, b, c, d = s:byte(i, i + 3); return a + b * 256 + c * 65536 + d * 16777216 end

-- A whole ZIP ends with its end-of-central-directory record (22 bytes and a comment of up to
-- 64 KB) pointing back at the central directory; a download cut short has neither. The
-- catalogue's sizes can't tell: about one in eight differs from the file the link serves (rounded
-- "x.y MB" values, files replaced since), by up to three quarters.
local function zipComplete(p, size)
  if size < 22 then return false end
  local ok, res = pcall(function()
    local h = System.openFile(p, FREAD)
    local n = math.min(size, 22 + 65535)
    local base = size - n -- file offset of tail's first byte
    System.seekFile(h, base, SET)
    local tail = System.readFile(h, n)
    local found = {}
    local from = 1
    while true do
      local i = tail:find("PK\5\6", from, true)
      if not i then break end
      found[#found + 1] = i
      from = i + 1
    end
    local good = false
    for k = #found, 1, -1 do
      local i = found[k]
      if i + 21 <= #tail then
        local pos = base + i - 1
        local entries, cdSize, cdOff = u16(tail, i + 10), u32(tail, i + 12), u32(tail, i + 16)
        if pos + 22 + u16(tail, i + 20) <= size then
          if cdOff == 0xFFFFFFFF or entries == 0xFFFF then good = true -- ZIP64: the record is enough
          elseif cdOff + cdSize <= pos then
            System.seekFile(h, cdOff, SET)
            good = entries == 0 or System.readFile(h, 4) == "PK\1\2"
          end
        end
      end
      if good then break end
    end
    System.closeFile(h)
    return good
  end)
  return ok and res == true
end

-- What an eboot.bin is, cheaply: its size and PROOF_CHUNK bytes from its start (the SELF header,
-- which differs from one build to the next), middle and end, as one string. installApp moves the
-- unpacked files into ux0:app/<id> as they are, so afterwards the installed eboot.bin must give
-- the same string. nil if the file can't be read.
local function proofOf(p)
  local okO, h = pcall(System.openFile, p, FREAD)
  if not okO or not h then return nil end
  local ok, res = pcall(function()
    local size = tonumber(System.sizeFile(h)) or 0
    local parts = { tostring(size) }
    if size > 0 then
      for _, off in ipairs({ 0, math.floor(size / 2), size - PROOF_CHUNK }) do
        off = math.max(0, off)
        System.seekFile(h, off, SET)
        parts[#parts + 1] = System.readFile(h, math.min(PROOF_CHUNK, size - off))
      end
    end
    return table.concat(parts, "|")
  end)
  pcall(System.closeFile, h)
  return ok and type(res) == "string" and res or nil
end

-- true if the folder is there and has nothing in it
local function emptyDir(p)
  local ok, list = pcall(System.listDirectory, p)
  if not ok or type(list) ~= "table" then return false end
  for _, e in pairs(list) do
    if type(e) ~= "table" or (e.name ~= "." and e.name ~= "..") then return false end
  end
  return true
end

local function freeSpace()
  local ok, free = pcall(System.getFreeSpace, "ux0:")
  if ok and type(free) == "number" and free > 0 then return free end
  return nil
end

local function spaceNeeded(it) return (it.sz or 0) * 2.2 + 16 * 1048576 end -- VPK, unpacked copy, margin

-- the title ID it is installed under: the one its VPK really had, if Vita Home installed it
local function installedId(it)
  local rec = records[it.tid]
  if rec and ctx.isInstalled(rec.id) then return rec.id end
  return it.tid
end

local function isInstalled(it)
  return ctx.isInstalled(installedId(it))
end

-- APP_VER of an installed app, read once per visit (nil if it can't be read)
local function installedVer(id)
  local v = verCache[id]
  if v == nil then
    local ok, info = pcall(System.extractSfo, "ux0:app/" .. id .. "/sce_sys/param.sfo")
    v = ok and type(info) == "table" and tostring(info.version or "") or false
    verCache[id] = v
  end
  return v or nil
end

-- Homebrew often keeps APP_VER 01.00 for ever, and "1.2" against "01.20" can't be told apart, so
-- versions are not compared. An update is offered only for a title Vita Home installed, when the
-- catalogue's version string has changed since, and the app still has the APP_VER it was given
-- (if something else has replaced it since, nothing is claimed).
local function updateAvail(it)
  local rec = records[it.tid]
  if not rec or it.v == "" or rec.v == it.v or not ctx.isInstalled(rec.id) then return false end
  local cur = installedVer(rec.id)
  if not cur or (rec.ver ~= "" and cur ~= rec.ver) then return false end
  return true
end

local function multiLine(s) return (s:gsub("\\n", "\n")) end

---------------------------------------------------------------- JSON (runs in a coroutine: yields so the screen keeps moving)

local sliceStart = 0

local function decodeJSON(s)
  local find, sub, byte, char = string.find, string.sub, string.byte, string.char
  local floor = math.floor
  local pos, len, count, sinceYield = 1, #s, 0, 0
  local ESC = { [34] = '"', [92] = "\\", [47] = "/", [98] = "\b", [102] = "\f", [110] = "\n", [114] = "\r", [116] = "\t" }

  local function fail(msg) error(string.format("JSON %s at %d", msg, pos), 0) end

  local function utf8(cp)
    if cp < 0x80 then return char(cp) end
    if cp < 0x800 then return char(0xC0 + floor(cp / 64), 0x80 + cp % 64) end
    if cp < 0x10000 then return char(0xE0 + floor(cp / 4096), 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64) end
    return char(0xF0 + floor(cp / 262144), 0x80 + floor(cp / 4096) % 64, 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
  end

  local function skip()
    pos = find(s, "[^ \t\r\n]", pos) or (len + 1)
  end

  local function str()
    local i, parts, n = pos + 1, nil, 0
    while true do
      local j = find(s, '["\\]', i)
      if not j then fail("unterminated string") end
      if byte(s, j) == 34 then
        pos = j + 1
        if not parts then return sub(s, i, j - 1) end
        n = n + 1; parts[n] = sub(s, i, j - 1)
        return table.concat(parts)
      end
      parts = parts or {}
      n = n + 1; parts[n] = sub(s, i, j - 1)
      local c = byte(s, j + 1)
      if c == 117 then -- \uXXXX, with surrogate pairs
        local cp = tonumber(sub(s, j + 2, j + 5), 16) or 63
        i = j + 6
        if cp >= 0xD800 and cp <= 0xDBFF and sub(s, i, i + 1) == "\\u" then
          local lo = tonumber(sub(s, i + 2, i + 5), 16)
          if lo and lo >= 0xDC00 and lo <= 0xDFFF then
            cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
            i = i + 6
          end
        end
        n = n + 1; parts[n] = utf8(cp)
      else
        n = n + 1; parts[n] = ESC[c] or char(c or 63)
        i = j + 2
      end
    end
  end

  local value

  local function tick()
    count, sinceYield = count + 1, sinceYield + 1
    if count % 256 == 0 and (now_ms() - sliceStart > 12 or sinceYield > 40000) then
      sinceYield = 0
      coroutine.yield(pos / len)
    end
  end

  value = function()
    skip()
    local c = byte(s, pos)
    tick()
    if c == 34 then return str()
    elseif c == 123 then -- {
      local obj = {}
      pos = pos + 1
      skip()
      if byte(s, pos) == 125 then pos = pos + 1; return obj end
      while true do
        skip()
        if byte(s, pos) ~= 34 then fail("expected key") end
        local k = str()
        skip()
        if byte(s, pos) ~= 58 then fail("expected ':'") end
        pos = pos + 1
        obj[k] = value()
        skip()
        local d = byte(s, pos)
        pos = pos + 1
        if d == 125 then return obj end
        if d ~= 44 then fail("expected ',' or '}'") end
      end
    elseif c == 91 then -- [
      local arr, n = {}, 0
      pos = pos + 1
      skip()
      if byte(s, pos) == 93 then pos = pos + 1; return arr end
      while true do
        n = n + 1
        arr[n] = value()
        skip()
        local d = byte(s, pos)
        pos = pos + 1
        if d == 93 then return arr end
        if d ~= 44 then fail("expected ',' or ']'") end
      end
    elseif c == 116 and sub(s, pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif c == 102 and sub(s, pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif c == 110 and sub(s, pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local a, b = find(s, "^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not a then fail("unexpected character") end
      pos = b + 1
      return tonumber(sub(s, a, b))
    end
  end

  local v = value()
  return v
end

---------------------------------------------------------------- catalogue

local function clean(s) return (tostring(s or ""):gsub("\r", ""):gsub("\t", " "):gsub("\n", "\\n")) end
local function url(u) return type(u) == "string" and u:match("^https?://") and (u:gsub(" ", "%%20")) or nil end
local function hostOf(u) return (u:match("^%a+://([^/:]+)") or ""):lower() end

local function vpkLink(e)
  if type(e.l) ~= "table" then return nil end
  for _, l in ipairs(e.l) do
    if type(l) == "table" and l.t == "Download" and l.n == "VPK" then
      local u = url(l.u)
      if u and not BLOCKED_HOSTS[hostOf(u)] then return u end
    end
  end
  return nil
end

local function fromJSON(list)
  local out = {}
  for _, e in ipairs(list) do
    if type(e) == "table" and type(e.tid) == "string" and #e.tid == 9 and e.tid:match("^[%w_]+$") then
      local vpk = vpkLink(e)
      if vpk then
        local ic, shots = url(e.ic) or "", {}
        if type(e.ss) == "table" then
          for _, u in ipairs(e.ss) do
            u = url(u)
            if u and u ~= ic and #shots < 5 then shots[#shots + 1] = u end
          end
        end
        local au = {}
        if type(e.aids) == "table" then for _, a in ipairs(e.aids) do au[#au + 1] = tostring(a) end end
        out[#out + 1] = {
          tid = e.tid, name = clean(ctx.cleanTitle(tostring(e.n or e.tid))), cid = clean(e.cid),
          v = clean(e.v), vd = clean(e.vd), sz = tonumber(e.sz) or 0, st = clean(e.st),
          au = clean(table.concat(au, ", ")), ic = ic, vpk = vpk, ss = shots,
          d = clean(e.d), ld = clean(e.ld), req = clean(e.req),
        }
      end
    end
  end
  return out
end

local function saveCache(list, when)
  local out = { "#VHSTORE1\t" .. when .. "\t" .. #list }
  for _, it in ipairs(list) do
    out[#out + 1] = table.concat({ it.tid, it.name, it.cid, it.v, it.vd, tostring(it.sz), it.st, it.au,
      it.ic, it.vpk, table.concat(it.ss, " "), it.d, it.ld, it.req }, "\t")
  end
  pcall(writeText, CACHE, table.concat(out, "\n"))
end

-- slices: run in a coroutine (Store.open's): yields when this frame's slice is used up, with
-- how far it got
local function loadCache(slices)
  local s = readText(CACHE)
  local when = s and tonumber(s:match("^#VHSTORE1\t(%d+)"))
  if not when then return nil end
  local total = tonumber(s:match("^#VHSTORE1\t%d+\t(%d+)")) or 0
  local list, first = {}, true
  for line in s:gmatch("[^\n]+") do
    if slices and #list % 32 == 0 and now_ms() - sliceStart > 12 then
      coroutine.yield(total > 0 and #list / total or 0)
    end
    if first then first = false else
      local f, n, i = {}, 0, 1
      while true do
        local j = line:find("\t", i, true)
        n = n + 1
        if not j then f[n] = line:sub(i); break end
        f[n] = line:sub(i, j - 1)
        i = j + 1
      end
      if n >= 14 then
        local ss = {}
        for u in f[11]:gmatch("%S+") do ss[#ss + 1] = u end
        list[#list + 1] = { tid = f[1], name = f[2], cid = f[3], v = f[4], vd = f[5], sz = tonumber(f[6]) or 0,
          st = f[7], au = f[8], ic = f[9], vpk = f[10], ss = ss, d = f[12], ld = f[13], req = f[14] }
      end
    end
  end
  return list, when
end

-- state.txt: "sort=<sort>", then "inst=<catalogue ID>\t<installed ID>\t<APP_VER>\t<catalogue
-- version>" for every title Vita Home has installed.
local function loadState()
  local s = readText(STATE_FILE) or ""
  local sort = s:match("sort=(%a+)")
  for _, v in ipairs(SORTS) do if v == sort then st.sort = sort end end
  records = {}
  for tid, id, ver, v in s:gmatch("inst=([%w_]+)\t([%w_]+)\t([^\t\n]*)\t([^\n]*)") do
    records[tid] = { id = id, ver = ver, v = v }
  end
end

local function saveState()
  local out = { "sort=" .. st.sort }
  local tids = {}
  for tid in pairs(records) do tids[#tids + 1] = tid end
  table.sort(tids)
  for _, tid in ipairs(tids) do
    local r = records[tid]
    out[#out + 1] = "inst=" .. tid .. "\t" .. r.id .. "\t" .. r.ver .. "\t" .. r.v
  end
  pcall(writeText, STATE_FILE, table.concat(out, "\n") .. "\n")
end

---------------------------------------------------------------- filtering and sorting

local ST_RANK = { Verified = 1, Legacy = 2, Archive = 3 }

local function lname(it)
  if not it.lname then it.lname = it.name:lower() end
  return it.lname
end

local function byName(a, b)
  local x, y = lname(a), lname(b)
  if x ~= y then return x < y end
  return a.tid < b.tid
end

local COMPARE = {
  az = byName,
  newest = function(a, b)
    if a.vd ~= b.vd then return a.vd > b.vd end
    return byName(a, b)
  end,
  verified = function(a, b)
    local ra, rb = ST_RANK[a.st] or 4, ST_RANK[b.st] or 4
    if ra ~= rb then return ra < rb end
    if a.vd ~= b.vd then return a.vd > b.vd end
    return byName(a, b)
  end,
}

local function scrollTo(snap)
  local r = math.floor((st.sel - 1) / COLS)
  local top = r * PY
  if top < st.scrollT then st.scrollT = top
  elseif TOP + top + CELL_H - st.scrollT > BOTTOM then st.scrollT = TOP + top + CELL_H - BOTTOM end
  if snap then st.scroll = st.scrollT end
end

local function rebuild(keepTid)
  local q = st.query:lower()
  local out = {}
  for _, it in ipairs(items) do
    if st.tab == "all" or groupOf(it.cid) == st.tab then
      if q == "" then
        out[#out + 1] = it
      else
        if not it.key then it.key = (it.name .. " " .. it.au .. " " .. it.tid):lower() end
        if it.key:find(q, 1, true) then out[#out + 1] = it end
      end
    end
  end
  table.sort(out, COMPARE[st.sort])
  view = out
  -- a drag on the old grid ends here (notePanel: its finger does nothing more till it lifts)
  drag.down, drag.moving, drag.glide = false, false, nil
  st.sel = 1
  if keepTid then
    for i, it in ipairs(view) do if it.tid == keepTid then st.sel = i; break end end
  end
  st.scrollT = 0
  scrollTo(true)
end

local function selected() return view[st.sel] end

local applyFocus -- below: opens the page Store.open(focus) asked for
local afterCache, stepCache -- below: Store.open's kept catalogue, read a slice a frame

local function setItems(list, when)
  local keep = selected()
  items = list
  catalog.stamp = when
  rebuild(keep and keep.tid)
  if applyFocus then applyFocus() end
end

---------------------------------------------------------------- the async slot

local function slotFree() return job == nil and ctx.asyncIdle() end

local function ensureNetwork()
  if netInit then return true end
  local ok, err = pcall(Network.init)
  if not ok and not tostring(err):find("already") then
    log("store: Network.init: " .. tostring(err))
    return false
  end
  netInit = true
  return true
end

local function wifiOn()
  local ok, on = pcall(Network.isWifiEnabled)
  return not ok or on ~= false
end

-- Download url to dest (through dest .. ".part"); onDone(ok, why) runs when it has finished.
-- check(part, size), if given, says whether the file that arrived is usable (true, or false and
-- a reason); dest is only replaced by a download that is.
local function startDownload(kind, u, dest, onDone, check)
  if not slotFree() or not ensureNetwork() then return false end
  -- Lua Player Plus copies the URL with sprintf(asyncUrl, url) into 512 bytes: a format string
  -- there, so every % (the %20 of url() above) goes in as %%, and a longer URL is not started
  if #u >= 500 then log("store: " .. kind .. " URL too long: " .. u); return false end
  local part = dest .. ".part"
  pcall(System.deleteFile, part)
  local ok, err = pcall(Network.downloadFileAsync, (u:gsub("%%", "%%%%")), part)
  if not ok then
    log("store: " .. kind .. " download refused: " .. tostring(err))
    return false
  end
  job = { kind = kind, part = part, dest = dest, onDone = onDone, check = check, t0 = now_ms() }
  return true
end

-- true if it started; false while the slot is taken; false and Lua Player Plus's error if it
-- refused with the slot free
local function startUnzip(src, dst, onDone)
  if not slotFree() then return false end
  local ok, err = pcall(System.extractZipAsync, src, dst)
  if not ok then return false, tostring(err) end
  job = { kind = "unzip", onDone = onDone, t0 = now_ms() }
  return true
end

local function pollJob()
  if not job then return end
  local state = System.getAsyncState()
  if state == 0 then return end
  local j = job
  job = nil
  if j.discard then
    -- an install the user left while it was stalled: whatever arrived goes, nothing goes on
    pcall(System.deleteFile, j.part)
    pcall(System.deleteFile, j.dest)
    log(string.format("store: %s ended after it was left (state=%s, %d ms): discarded", j.kind,
      tostring(state), now_ms() - j.t0))
    return
  end
  local ok, why = state == 1, nil
  if j.part then
    local size = ok and exists(j.part) and fileSize(j.part) or 0
    if size <= 0 then ok = false end
    if ok and j.check then ok, why = j.check(j.part, size) end
    if ok then
      -- the old file goes only now, for one that is known to be good. Neither the delete nor the
      -- rename says whether it worked (and a rename onto a file that is still there fails), so
      -- each step is checked on the card: an old file that stayed must never pass for the new one
      if exists(j.dest) then pcall(System.deleteFile, j.dest) end
      if exists(j.dest) then
        ok, why = false, "replace"
      else
        pcall(System.rename, j.part, j.dest)
        ok = not exists(j.part) and exists(j.dest) and fileSize(j.dest) == size
        if not ok then why = "rename" end
      end
    end
    if not ok then pcall(System.deleteFile, j.part) end
  end
  if not ok then
    log(string.format("store: %s failed, state=%s %s(%d ms)", j.kind, tostring(state),
      why and (tostring(why) .. " ") or "", now_ms() - j.t0))
  end
  j.onDone(ok, why)
end

---------------------------------------------------------------- catalogue download and parse

local function startParse()
  catalog.co = coroutine.create(function()
    local s = readText(JSON_FILE)
    if not s then error("catalog.json missing", 0) end
    local data = decodeJSON(s)
    s = nil
    if type(data) ~= "table" then error("catalog.json is not a list", 0) end
    return fromJSON(data)
  end)
  catalog.progress, catalog.t0 = 0, now_ms()
end

local function stepParse()
  local co = catalog.co
  if not co then return end
  sliceStart = now_ms()
  local ok, res = coroutine.resume(co)
  if not ok then
    catalog.co, catalog.busy = nil, false
    catalog.failed = #items == 0
    catalog.err = S.catalogFailed
    log("store: catalogue parse failed: " .. tostring(res))
    pcall(System.deleteFile, JSON_FILE)
  elseif coroutine.status(co) == "dead" then
    catalog.co, catalog.busy = nil, false
    pcall(System.deleteFile, JSON_FILE)
    if type(res) == "table" and #res > 0 then
      local when = stamp()
      log(string.format("store: catalogue %d apps, parsed in %d ms", #res, now_ms() - catalog.t0))
      setItems(res, when)
      saveCache(res, when)
      collectgarbage()
    else
      catalog.failed = #items == 0
      catalog.err = S.catalogFailed
    end
  else
    catalog.progress = tonumber(res) or catalog.progress
  end
end

local function refreshCatalog()
  if catalog.busy then return end
  catalog.busy, catalog.want, catalog.failed, catalog.err = true, true, false, nil
  catalog.got = 0
end

local function startCatalogDownload()
  if not wifiOn() then
    catalog.busy, catalog.want = false, false
    catalog.failed = #items == 0
    catalog.err = S.noNetwork
    return
  end
  if startDownload("catalogue", CATALOG_URL, JSON_FILE, function(ok)
    if ok then
      startParse() -- a cut-short file fails to parse; the cached catalogue stays
    else
      catalog.busy = false
      catalog.failed = #items == 0
      catalog.err = S.catalogFailed
      pcall(System.deleteFile, JSON_FILE)
    end
  end, function(part)
    if fileHead(part, 1) == "[" then return true end
    return false, "not a JSON list"
  end) then
    catalog.want = false
  end
end

---------------------------------------------------------------- icons

local onDisk = nil                           -- tid -> true for icons already saved
local visLast = 0                            -- last grid index drawn: icons after it are fetched ahead
local freeIcons, loadPack, iconOf, scanIconDir, stepIcons
-- (in a block, as Lua allows this function 200 local variables: the rest are only used here)
do

local icons, iconUse, iconUseN = {}, {}, 0 -- tid -> texture or false; tid -> last use
local iconWant = {}                          -- tiles drawn without their icon, in screen order

local function iconFile(it) return ICON_DIR .. "/" .. it.tid .. ".png" end

local function evictIcons()
  local n = 0
  for _ in pairs(iconUse) do n = n + 1 end
  while n > MAX_ICONS do
    local oldest, at = nil, math.huge
    for tid, u in pairs(iconUse) do if u < at then oldest, at = tid, u end end
    if not oldest then break end
    if icons[oldest] then pcall(Graphics.freeImage, icons[oldest]) end
    icons[oldest], iconUse[oldest] = nil, nil
    n = n - 1
  end
end

function freeIcons()
  for tid, tex in pairs(icons) do if tex then pcall(Graphics.freeImage, tex) end end
  icons, iconUse = {}, {}
end

local function keepIcon(it, img)
  if Graphics.getImageWidth(img) <= 160 then ctx.prepareIcon(img) end
  icons[it.tid] = img
  iconUseN = iconUseN + 1
  iconUse[it.tid] = iconUseN
  evictIcons()
end

local function loadIconFile(it)
  local img = ctx.loadImage(iconFile(it))
  if img then
    keepIcon(it, img)
  else
    icons[it.tid] = false
    onDisk[it.tid] = nil
    pcall(System.deleteFile, iconFile(it))
  end
end

-- icons.pak: "VHPAK1 <count> <header length>\n", then "<title ID> <offset> <length>\n" for each
-- icon, then the PNGs one after another (offsets count from the end of the header).
function loadPack()
  packIdx = nil
  if not exists(PAK_FILE) then return end
  local t0 = now_ms()
  local ok, err = pcall(function()
    local h = System.openFile(PAK_FILE, FREAD)
    local first = System.readFile(h, 32)
    local line, n, hlen = first:match("^(VHPAK1 (%d+) (%d+)\n)")
    if not line then System.closeFile(h); error("not an icon pack") end
    System.seekFile(h, 0, SET)
    local head = System.readFile(h, tonumber(hlen))
    System.closeFile(h)
    local idx, count = {}, 0
    hlen = tonumber(hlen)
    for tid, off, len in head:sub(#line + 1):gmatch("([%w_]+) (%d+) (%d+)\n") do
      idx[tid] = { hlen + tonumber(off), tonumber(len) }
      count = count + 1
    end
    packIdx = idx
    log(string.format("store: icons.pak, %d of %d icons indexed in %d ms", count, tonumber(n), now_ms() - t0))
  end)
  if not ok then log("store: icons.pak: " .. tostring(err)) end
end

-- Every handle opened here is closed whatever fails (a read error used to leave PAK_FILE open).
-- Only a real PNG is written out (its magic bytes), into a fresh file (FCREATE does not truncate).
local function loadPackIcon(it)
  local e = packIdx[it.tid]
  local ok = pcall(function()
    local png
    local h = System.openFile(PAK_FILE, FREAD)
    if type(h) ~= "number" or h < 0 then error("cannot open " .. PAK_FILE) end
    local okRead, err = pcall(function()
      System.seekFile(h, e[1], SET)
      png = System.readFile(h, e[2])
    end)
    pcall(System.closeFile, h)
    if not okRead then error(err, 0) end
    if type(png) ~= "string" or #png ~= e[2] then error("short read") end
    if png:sub(1, 8) ~= "\137PNG\r\n\26\n" then error("not a PNG") end
    if exists(PAK_TMP) then System.deleteFile(PAK_TMP) end
    h = System.openFile(PAK_TMP, FCREATE)
    if type(h) ~= "number" or h < 0 then error("cannot open " .. PAK_TMP) end
    local okWrite, werr = pcall(System.writeFile, h, png, #png)
    pcall(System.closeFile, h)
    if not okWrite then error(werr, 0) end
  end)
  local img = ok and ctx.loadImage(PAK_TMP)
  if img then keepIcon(it, img) else packIdx[it.tid] = nil end -- download it instead
end

local function packed(it) return packIdx ~= nil and packIdx[it.tid] ~= nil end

function iconOf(it)
  local tex = icons[it.tid]
  if tex then
    iconUseN = iconUseN + 1
    iconUse[it.tid] = iconUseN
    return tex
  end
  if tex == nil then iconWant[#iconWant + 1] = it end
  return IMG.noicon
end

function scanIconDir()
  onDisk = {}
  mkdir(ICON_DIR)
  for _, e in pairs(System.listDirectory(ICON_DIR) or {}) do
    local tid = e.name and e.name:match("^([%w_]+)%.png$")
    if tid and not e.directory then onDisk[tid] = true end
  end
end

-- One step a frame: load one icon (saved, or out of icons.pak), or start one download, for the
-- tiles on screen. With nothing on screen left to fetch, the next three rows are fetched ahead,
-- so they are on the card by the time the user scrolls there (archive.org takes seconds each).
function stepIcons()
  if now_ms() - drawnAt > 200 then iconWant = {}; return end
  local want = iconWant
  iconWant = {}
  for _, it in ipairs(want) do
    if icons[it.tid] == nil then
      if onDisk[it.tid] then loadIconFile(it); return end
      if packed(it) then loadPackIcon(it); return end
    end
  end
  if not slotFree() or catalog.co or inst then return end
  for _, it in ipairs(want) do
    if icons[it.tid] == nil and not onDisk[it.tid] and not packed(it) then
      if it.ic == "" then icons[it.tid] = false; return end
      startDownload("icon", it.ic, iconFile(it), function(ok)
        if ok then onDisk[it.tid] = true; loadIconFile(it) else icons[it.tid] = false end
      end)
      return
    end
  end
  if mode ~= "grid" or #want > 0 then return end
  for k = visLast + 1, math.min(#view, visLast + COLS * 3) do
    local it = view[k]
    if icons[it.tid] == nil and not onDisk[it.tid] and not packed(it) and it.ic ~= "" then
      startDownload("icon", it.ic, iconFile(it), function(ok)
        if ok then onDisk[it.tid] = true else icons[it.tid] = false end
      end)
      return
    end
  end
end

end

---------------------------------------------------------------- screenshots (detail page)

local shot = { tex = nil, key = nil, failed = {} }

local function shotFile(it, i) return SHOT_DIR .. "/" .. it.tid .. "_" .. i .. ".img" end

local function freeShot()
  if shot.tex then pcall(Graphics.freeImage, shot.tex) end
  shot.tex, shot.key = nil, nil
end

local function stepShot()
  if mode ~= "detail" or not detail then return end
  local it, i = detail.item, detail.shot
  if #it.ss == 0 then return end
  local key = it.tid .. "_" .. i
  if shot.key == key or shot.failed[key] then return end
  if detail.shotWait and now_ms() < detail.shotWait then return end
  local path = shotFile(it, i)
  if exists(path) then
    freeShot()
    local img = ctx.loadImage(path)
    if img then shot.tex, shot.key, shot.at = img, key, now_ms()
    else shot.failed[key] = true; pcall(System.deleteFile, path) end
  elseif slotFree() and not inst then
    startDownload("screenshot", it.ss[i], path, function(ok)
      if not ok then shot.failed[key] = true end
    end)
  end
end

local function trimShots()
  local list = System.listDirectory(SHOT_DIR) or {}
  local n = 0
  for _ in pairs(list) do n = n + 1 end
  if n > 40 then
    for _, e in pairs(list) do pcall(System.deleteFile, SHOT_DIR .. "/" .. e.name) end
  end
end

---------------------------------------------------------------- install

local function failInstall(reason)
  log("store: install " .. inst.item.tid .. " failed: " .. reason)
  toast(string.format(S.failed, reason), 3500)
  pcall(System.deleteFile, VPK_FILE)
  pcall(System.deleteDirectory, PKG_DIR)
  inst = nil
end

-- The confirm dialog comes first: what, how big, from where, and the space left after it.
local function openConfirm(it, kind)
  if inst or confirm then return end
  if job and job.discard then toast(S.stuck, 3000); return end
  if job and job.kind == "catalogue" then toast(S.busy); return end
  local free = freeSpace()
  if free and free < spaceNeeded(it) then
    toast(string.format(S.failed, S.noSpace), 3500)
    return
  end
  confirm = { item = it, kind = kind, free = free, t = 0 }
end

local function startInstall(it, kind)
  if inst then return end
  local now = now_ms()
  -- grewAt: the last time the download moved on (the watchdog counts from here; it also covers
  -- waiting for a slot held by a download that has stalled)
  inst = { item = it, kind = kind or "install", phase = "download", want = true, t0 = now, got = 0,
           frames = 0, grewAt = now }
  log("store: install " .. it.tid .. " from " .. it.vpk)
end

local function vpkCheck(part, size)
  if fileHead(part, 4) ~= "PK\3\4" then return false, S.notVpk end
  if not zipComplete(part, size) then return false, S.noDownload end
  local sz = inst and inst.item.sz or 0
  if sz > 0 and math.abs(size - sz) > sz * 0.02 then
    log(string.format("store: VPK is %d bytes, the catalogue says %d", size, sz)) -- not an error
  end
  return true
end

local function afterUnzip(ok)
  if not inst then return end
  if not ok then return failInstall(S.unpackFailed) end
  local sfo = PKG_DIR .. "/sce_sys/param.sfo"
  if not exists(sfo) then return failInstall(S.noSfo) end
  if not exists(PKG_DIR .. "/eboot.bin") then return failInstall(S.noEboot) end
  local okSfo, info = pcall(System.extractSfo, sfo)
  local id = okSfo and type(info) == "table" and tostring(info.titleid or info.title_id or "") or ""
  if #id ~= 9 or not id:match("^[%w_]+$") then return failInstall(S.badSfo) end
  inst.id = id
  inst.ver = tostring(info.version or ""):gsub("[\t\r\n]", " ")
  -- read now: installApp takes the unpacked files away
  inst.proof = proofOf(PKG_DIR .. "/eboot.bin")
  if not inst.proof then return failInstall(S.unpackFailed) end
  inst.phase, inst.frames = "install", 0
end

local function afterDownload(ok, why)
  if not inst then return end
  -- ("replace", "rename": pollJob could not put a download that arrived whole in place)
  if not ok then return failInstall((why == "replace" or why == "rename") and S.saveFailed or why or S.noDownload) end
  -- An earlier install's unpacked folder must be gone first: unpacked into, its files (an
  -- eboot.bin the new VPK doesn't have) would pass for the new package's. deleteDirectory says
  -- nothing, so the card is asked.
  pcall(System.deleteDirectory, PKG_DIR)
  if System.doesDirExist(PKG_DIR) then return failInstall(S.stagingFailed) end
  mkdir(PKG_DIR)
  if not emptyDir(PKG_DIR) then return failInstall(S.stagingFailed) end
  inst.phase, inst.want, inst.stalled = "unzip", true, false
end

-- System.installApp blocks until the system has installed the app: it runs once the
-- "Installing..." frame has been on screen for a moment. It returns no status, and homebrew often
-- keeps APP_VER 01.00 from one release to the next, so an installApp that silently did nothing
-- can leave an old install that still looks right. The app must be there afterwards with the
-- unpacked APP_VER and the unpacked eboot.bin (proofOf). A package that differs from the old
-- install can't match both, so that also shows an update or a reinstall replaced it; a reinstall
-- of the very same package is done either way. Only then is the new version recorded.
local function runPromote()
  local id = inst.id
  local appEboot = "ux0:app/" .. id .. "/eboot.bin"
  local before = proofOf(appEboot)
  local t0 = now_ms()
  local ok, err = pcall(System.installApp, PKG_DIR)
  log(string.format("store: installApp %s -> %s %s (%d ms)", id, tostring(ok), tostring(err or ""), now_ms() - t0))
  pcall(System.deleteFile, VPK_FILE)
  pcall(System.deleteDirectory, PKG_DIR)
  local there = false
  local okE, e = pcall(System.doesAppExist, id)
  if okE and e then there = true end
  if not there then there = System.doesDirExist("ux0:app/" .. id) end
  verCache[id] = nil
  local ver = there and installedVer(id)
  local now = there and proofOf(appEboot)
  if not ok or not there or ver ~= inst.ver or now ~= inst.proof then
    if there then
      log(string.format("store: %s has APP_VER %s (the VPK %s), eboot.bin %s", id, tostring(ver), inst.ver,
        not now and "unreadable" or now == inst.proof and "as unpacked" or now == before and "unchanged"
        or "different"))
    end
    return failInstall(S.promoteFailed)
  end
  if before == inst.proof then
    log("store: " .. id .. " has the same eboot.bin as before (the same package again)")
  end
  local it, kind = inst.item, inst.kind
  records[it.tid] = { id = id, ver = inst.ver, v = it.v }
  saveState()
  inst = nil
  ctx.onInstalled(id, { group = homeGroup(it.cid) })
  toast(string.format(kind == "update" and S.updatedToast or S.installedToast, fitText(F.status, it.name, 300)), 3000)
end

-- The user leaves a stalled install. A download already running can't be stopped: it keeps the
-- slot (Store.busy) and is thrown away when it ends (pollJob), never unpacked.
local function abandonInstall()
  log(string.format("store: install %s left while stalled (%d bytes)", inst.item.tid, inst.got))
  if job and job.kind == "vpk" then job.discard = true end
  inst = nil
end

local function stepInstall()
  if not inst then return end
  inst.frames = inst.frames + 1
  if inst.phase == "download" then
    if inst.want then
      if startDownload("vpk", inst.item.vpk, VPK_FILE, afterDownload, vpkCheck) then
        inst.want, inst.checkAt, inst.grewAt, inst.stalled = false, 0, now_ms(), false
      end
    elseif now_ms() >= (inst.checkAt or 0) then
      inst.checkAt = now_ms() + 300
      local got = fileSize(VPK_FILE .. ".part")
      if got > inst.got then
        inst.got, inst.grewAt = got, now_ms()
        if inst.stalled then
          inst.stalled = false
          log("store: download of " .. inst.item.tid .. " moving again")
        end
      end
    end
    if not inst.stalled and now_ms() - inst.grewAt >= STALL_MS then
      inst.stalled = true
      log(string.format("store: download of %s stalled at %d bytes", inst.item.tid, inst.got))
    end
  elseif inst.phase == "unzip" and inst.want then
    local started, err = startUnzip(VPK_FILE, PKG_DIR, afterUnzip)
    if started then
      inst.want = false
    elseif err then
      -- Refused with the slot free. "cannot start more async tasks" may only mean Lua Player Plus
      -- has not quite let go of the download that just ended, so that is waited out for a while;
      -- anything else would be refused again every frame, with Back doing nothing.
      if not inst.refusedAt then
        inst.refusedAt = now_ms()
        log("store: unzip refused: " .. err)
      end
      if not err:lower():find("async task", 1, true) or now_ms() - inst.refusedAt > UNZIP_WAIT_MS then
        return failInstall(S.unpackFailed)
      end
    end
  elseif inst.phase == "install" then
    if inst.frames > 3 then runPromote() end
  end
end

---------------------------------------------------------------- moving around

local function setTab(t)
  if t == st.tab then return end
  local keep = selected()
  st.tab, st.t = t, 0
  rebuild(keep and keep.tid)
end

local function moveSel(k)
  if #view == 0 then return end
  k = clamp(k, 1, #view)
  if k == st.sel then return end
  st.sel = k
  scrollTo(false)
end

local function cycleSort()
  local keep = selected()
  for i, v in ipairs(SORTS) do
    if v == st.sort then st.sort = SORTS[i % #SORTS + 1]; break end
  end
  saveState()
  rebuild(keep and keep.tid)
  toast(S.sort .. ": " .. S[SORT_NAME[st.sort]], 1200)
end

local function setQuery(q)
  q = (q or ""):gsub("[\r\n\t]", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if q == st.query then return end
  st.query, st.t = q, 0
  rebuild()
end

local function startSearch()
  if not Keyboard then return end
  local ok, err = pcall(Keyboard.start, S.search, st.query, 40, TYPE_DEFAULT, MODE_TEXT)
  if ok then kb = true else log("store: keyboard: " .. tostring(err)) end
end

local function stepKeyboard()
  if not kb then return end
  local ok, state = pcall(Keyboard.getState)
  if not ok then kb = false; return end
  if state == FINISHED or state == CANCELED then
    local okI, s = true, nil
    if state == FINISHED then okI, s = pcall(Keyboard.getInput) end
    pcall(Keyboard.clear)
    kb = false
    -- the button or the touch that closed the keyboard may still be held: wait for it to go
    guard = { at = now_ms() }
    if state == FINISHED and okI then setQuery(tostring(s or "")) end
  end
end

local function openDetail(it)
  if not it then return end
  mode = "detail"
  local about = multiLine(it.ld ~= "" and it.ld or it.d)
  detail = { item = it, btn = 1, scroll = 0, scrollT = 0, shot = 1, t = 0, about = about,
             req = multiLine(it.req), shotWait = now_ms() + 250 }
end

local function closeDetail()
  mode = "grid"
  detail = nil
  freeShot()
end

local function detailButtons(it)
  if updateAvail(it) then
    return { { S.update, function() openConfirm(it, "update") end },
             { S.open, function() ctx.launchTitle(installedId(it)) end } }
  end
  if isInstalled(it) then
    return { { S.open, function() ctx.launchTitle(installedId(it)) end },
             { S.reinstall, function() openConfirm(it, "reinstall") end } }
  end
  return { { S.install, function() openConfirm(it, "install") end } }
end

---------------------------------------------------------------- touch: taps on release, drag to scroll

-- the pad buttons that count as held (SCE_CTRL_* are globals in Lua Player Plus)
local HELD = {}
for _, n in ipairs({ "UP", "DOWN", "LEFT", "RIGHT", "CROSS", "CIRCLE", "SQUARE", "TRIANGLE", "LTRIGGER",
                     "RTRIGGER", "START", "SELECT" }) do
  local b = rawget(_G, "SCE_CTRL_" .. n)
  if b then HELD[#HELD + 1] = b end
end

-- The front touch in screen pixels (960 x 544; LPP scales the 1920 x 1088 panel): x and y, or nil and nil; the third
-- value is false if it couldn't be read.
local function readFinger()
  local ok, tx, ty = pcall(Controls.readTouch)
  if not ok then return nil, nil, false end
  if tx and ty then return tx, ty, true end -- LPP already scales the panel to 960 x 544
  return nil, nil, true
end

-- true while a button, the stick or a finger is held, false once all are let go, nil if that
-- can't be told (the controls can't be read)
local function anythingHeld(fingerDown, touchOk)
  if fingerDown then return true end
  local ok, held = pcall(function()
    local pad = Controls.read()
    for _, b in ipairs(HELD) do if Controls.check(pad, b) then return true end end
    local ax, ay = Controls.readLeftAnalog()
    return ax ~= nil and ay ~= nil and (ax < 55 or ax > 200 or ay < 55 or ay > 200)
  end)
  if not ok then return nil end
  if held then return true end
  if not touchOk then return nil end
  return false
end

-- Taps. A finger that comes down on a tile or a button may be starting a drag, so a tap acts only
-- when the finger lifts, and only if it stayed within DRAG_SLOP pixels of where it came down.
-- Every ctx.hit callback here goes through tapped(), whenever index.lua calls it: while the finger
-- is still down (on touch-down) it waits for the release; after the release it acts unless that
-- touch moved too far.
local finger = { down = false, x0 = 0, y0 = 0, far = false } -- the touch now, or the last one
local pendingTap = nil -- what the finger that is down will do when it lifts

local function tapped(fn)
  if readFinger() then pendingTap = fn
  elseif not finger.far then fn() end
end

local function hit(x1, y1, x2, y2, fn)
  ctx.hit(x1, y1, x2, y2, function() tapped(fn) end)
end

-- every frame, with the finger Store.update read (x and y, or nil)
local function stepTap(x, y, hasFocus)
  if x then
    if not finger.down then
      finger.down, finger.x0, finger.y0, finger.far = true, x, y, false
    elseif math.abs(x - finger.x0) > DRAG_SLOP or math.abs(y - finger.y0) > DRAG_SLOP then
      finger.far = true
    end
  elseif finger.down then
    finger.down = false
    local fn = pendingTap
    pendingTap = nil
    if fn and hasFocus and not finger.far then fn() end
  end
  if not hasFocus then pendingTap = nil end
end

local function maxScroll(o)
  if o ~= st then return o.maxScroll or 0 end
  if #view == 0 then return 0 end
  local rows = math.floor((#view - 1) / COLS) + 1
  return math.max(0, TOP + (rows - 1) * PY + CELL_H - BOTTOM)
end

-- The page (the grid, or the detail page's text) follows the finger once it has moved
-- DRAG_SLOP pixels, then glides on and slows down after it lets go.
local function stepDrag(dt, y)
  local g = drag
  local o = (mode == "detail" and detail) or st
  if g.glide and g.glide ~= o then g.glide = nil end
  if y and not g.down then
    g.down, g.moving, g.obj, g.y0, g.y, g.vel, g.glide = true, false, o, y, y, 0, nil
  elseif y and g.obj == o then
    if not g.moving and math.abs(y - g.y0) > DRAG_SLOP then
      g.moving, g.y0, g.s0 = true, y, o.scroll
    end
    if g.moving then
      local v = dt > 0 and (g.y - y) * 1000 / dt or 0
      g.vel = g.vel * 0.5 + v * 0.5
      o.scrollT = clamp(g.s0 - (y - g.y0), 0, maxScroll(o))
      o.scroll = o.scrollT
    end
    g.y = y
  elseif not y and g.down then
    if g.moving and g.obj == o and math.abs(g.vel) > 80 then g.glide = o end
    g.down, g.moving = false, false
  end
  if g.glide and not g.down then
    local k = dt / 1000
    local top = maxScroll(o)
    o.scrollT = o.scrollT + g.vel * k
    g.vel = g.vel * math.exp(-k * 4.5)
    if o.scrollT <= 0 or o.scrollT >= top then o.scrollT = clamp(o.scrollT, 0, top); g.glide = nil end
    if math.abs(g.vel) < 25 then g.glide = nil end
    o.scroll = o.scrollT
  end
end

local function stopDrag()
  drag.down, drag.moving, drag.glide = false, false, nil
end

-- A finger belongs to what was in front when it went down (input.lua): when the dialog, the
-- install screen (or its Leave button) or a detail page comes or goes, the finger that is down
-- does nothing more until it lifts - no tap, and no drag here (ctx.touch.active goes false).
-- So too, while the store is in front (inFront), when what a tap would do changes under it: the
-- grid filled again (a tab, the sort, a search, a new catalogue), another tile selected or another
-- detail button focused by the pad (a tap on the selected one opens it, on another only selects).
-- The store's own drag changes none of these. (One table: this file's function is near LuaJIT's
-- limit of 200 locals.)
local shown = { panel = false, stalled = false, view = view, sel = st.sel, btn = false }
local function notePanel(inFront)
  local p, stalled = inst or confirm or detail or false, (inst and inst.stalled) or false
  local btn = detail and detail.btn or false
  local moved = view ~= shown.view or st.sel ~= shown.sel or btn ~= shown.btn
  shown.view, shown.sel, shown.btn = view, st.sel, btn
  if p == shown.panel and stalled == shown.stalled and not (moved and inFront) then return end
  shown.panel, shown.stalled = p, stalled
  if ctx.touch and ctx.touch.panelChanged then ctx.touch.panelChanged() end
end

-- the finger for the drag: none while input.lua says this touch is lost (or input is held back)
local function dragFinger(y)
  if y and ctx.touch and not ctx.touch.active then return nil end
  return y
end

---------------------------------------------------------------- public: open, update, input

-- focus: a title ID whose page opens (now, or when the catalogue that has it is in)
local focusTid = nil
function applyFocus()
  if not focusTid or #items == 0 then return end
  for _, it in ipairs(items) do
    if it.tid == focusTid then
      focusTid = nil
      st.tab, st.query = "all", ""
      rebuild(it.tid)
      openDetail(it)
      return
    end
  end
end

function Store.open(focus)
  S = STRINGS[ctx.lang()] or STRINGS.en
  focusTid = focus
  mode, detail, confirm, pendingTap = "grid", nil, nil, nil
  st.t = 0
  verCache = {} -- apps may have been changed while the store was closed
  stopDrag()
  mkdir(DIR)
  mkdir(SHOT_DIR)
  if not onDisk and not catalog.cacheCo then
    loadState()
    pcall(trimShots)
  end
  if wall == nil then wall = ctx.loadImage(WALL) or false end
  -- the catalogue kept from last time: read a slice a frame (Store.update), the screen showing
  -- "Preparing" meanwhile (at once, it held the first open ~1.1 s on the Vita); then whether to
  -- fetch it again, and the page asked for
  -- (with it, the icons saved and icons.pak's index: ~110 and ~70 ms, needed only for the grid)
  if #items == 0 and not catalog.cacheCo and exists(CACHE) then
    catalog.cacheCo = coroutine.create(function()
      if not onDisk then scanIconDir(); coroutine.yield(0) end
      loadPack()
      coroutine.yield(0)
      return loadCache(true)
    end)
    catalog.cacheT0, catalog.progress = now_ms(), 0
  elseif not catalog.cacheCo then
    if not onDisk then scanIconDir() end
    loadPack()
  end
  if not catalog.cacheCo then afterCache() end
end

afterCache = function()
  local age = catalog.stamp and (stamp() - catalog.stamp) or math.huge
  if not catalog.busy and (#items == 0 or age < 0 or age > REFRESH_AFTER) then refreshCatalog() end
  applyFocus()
end

stepCache = function()
  local co = catalog.cacheCo
  sliceStart = now_ms()
  local ok, list, when = coroutine.resume(co)
  if ok and coroutine.status(co) ~= "dead" then catalog.progress = tonumber(list) or catalog.progress; return end
  catalog.cacheCo = nil
  if not ok then log("store: the kept catalogue: " .. tostring(list))
  elseif type(list) == "table" and #list > 0 and #items == 0 then
    setItems(list, when)
    log(string.format("store: %d apps from the cache in %d ms", #list, now_ms() - catalog.cacheT0))
  end
  afterCache()
end

function Store.close()
  if inst and not inst.stalled then return end -- "Keep PVITA open until this finishes"
  if inst then abandonInstall() end
  confirm, pendingTap = nil, nil
  focusTid = nil -- (a page asked for opens only while the screen is up: the kept catalogue or a
                 -- download can arrive after it closed)
  stopDrag()
  closeDetail()
  freeIcons()
  ctx.close()
end

-- true while a task of this module holds Lua Player Plus's one async slot (also a download left
-- behind when the user walked away from a stalled install, until it ends)
function Store.busy() return job ~= nil end

function Store.update(dt)
  local k = dt / 1000
  st.t = math.min(1, st.t + k / 0.3)
  st.scroll = approach(st.scroll, st.scrollT, k, 14)
  if detail then
    detail.t = math.min(1, detail.t + k / 0.3)
    detail.scroll = approach(detail.scroll, detail.scrollT, k, 16)
  end
  if confirm then confirm.t = math.min(1, confirm.t + k / 0.2) end
  local hasFocus = focus
  focus = false
  local fx, fy, touchOk = readFinger()
  stepTap(fx, fy, hasFocus)
  if guard then
    -- only once everything is let go, however long that takes; the time limit is only for
    -- controls that can't be read
    local held = anythingHeld(fx ~= nil, touchOk)
    if held == false or (held == nil and now_ms() - guard.at > GUARD_CAP_MS) then guard = nil end
  end
  if hasFocus and not (inst or confirm or kb or guard) then stepDrag(dt, dragFinger(fy)) else stopDrag() end
  pollJob()
  stepKeyboard()
  if catalog.cacheCo then stepCache() end
  if catalog.co then stepParse() end
  stepInstall()
  if catalog.want and slotFree() and not inst then startCatalogDownload() end
  if catalog.busy and job and job.kind == "catalogue" and now_ms() >= (catalog.checkAt or 0) then
    catalog.checkAt = now_ms() + 300
    catalog.got = fileSize(JSON_FILE .. ".part")
  end
  if now_ms() - drawnAt < 200 then
    stepShot()
    stepIcons()
  end
  notePanel(hasFocus)
end

local function gridInput(P)
  if #items == 0 then
    if P.enter and catalog.failed then refreshCatalog() end
    if P.back then Store.close() end
    return
  end
  local k = st.sel
  if P.right then moveSel(k + 1) end
  if P.left then moveSel(k - 1) end
  if P.down and #view > 0 then
    local row, rows = math.floor((k - 1) / COLS), math.floor((#view - 1) / COLS)
    if row < rows then moveSel(math.min(k + COLS, #view)) end
  end
  if P.up and k > COLS then moveSel(k - COLS) end
  if P.enter then openDetail(selected()) end
  if P.tri then startSearch() end
  if P.square then cycleSort() end
  if P.back then
    if st.query ~= "" then setQuery("") else Store.close() end
  end
  local ti = 1
  for i, t in ipairs(TABS) do if t == st.tab then ti = i end end
  if P.l and ti > 1 then setTab(TABS[ti - 1]) end
  if P.r and ti < #TABS then setTab(TABS[ti + 1]) end
end

local function detailInput(P)
  local it = detail.item
  local btns = detailButtons(it)
  detail.btn = clamp(detail.btn, 1, #btns)
  if P.left then detail.btn = clamp(detail.btn - 1, 1, #btns) end
  if P.right then detail.btn = clamp(detail.btn + 1, 1, #btns) end
  if P.down then detail.scrollT = detail.scrollT + 63 end
  if P.up then detail.scrollT = math.max(0, detail.scrollT - 63) end
  local n = #it.ss
  if n > 1 and (P.l or P.r) then
    detail.shot = (detail.shot - 1 + (P.r and 1 or -1)) % n + 1
    detail.shotWait = now_ms() + 200
  end
  if P.enter then btns[detail.btn][2]() end
  if P.back then closeDetail() end
end

local function confirmYes()
  local c = confirm
  confirm = nil
  if c then startInstall(c.item, c.kind) end
end

local function confirmNo() confirm = nil end

local function leaveStalled()
  if inst and inst.stalled then Store.close() end
end

local function storeInput(P)
  if kb or guard then return end
  for _, v in pairs(P) do if v then drag.glide, pendingTap = nil, nil; break end end
  if inst then
    if P.back then leaveStalled() end
    return
  end
  if confirm then
    if P.enter then confirmYes() elseif P.back then confirmNo() end
    return
  end
  if P.start then ctx.openSettings(); return end
  if mode == "detail" and detail then detailInput(P) else gridInput(P) end
end

function Store.input(P)
  focus = true
  storeInput(P)
  notePanel(true) -- before input.lua hands out a tap let go in this frame
end

---------------------------------------------------------------- drawing

local UPDATE_RGB = { 40, 128, 240 }

-- The "update" mark: badge_ok's shape (22 px, dark rim) in blue with a white arrow. Painted once
-- into a texture, 4 x 4 samples a pixel; drawn with shapes if that can't be done.
local updTex = nil
local function paintUpdateBadge(img)
  local n, ss = 22, 4
  local c = n / 2
  for y = 0, n - 1 do
    for x = 0, n - 1 do
      local r, g, b, a = 0, 0, 0, 0
      for sy = 0, ss - 1 do
        for sx = 0, ss - 1 do
          local px, py = x + (sx + 0.5) / ss, y + (sy + 0.5) / ss
          local dx, dy = px - c, py - c
          local d = math.sqrt(dx * dx + dy * dy)
          if d <= c then
            local head = py >= 4.8 and py <= 10.8 and math.abs(dx) <= (py - 4.8) * 0.9
            local shaft = math.abs(dx) <= 1.5 and py >= 10 and py <= 16.6
            if d <= 9 and (head or shaft) then r, g, b = r + 255, g + 255, b + 255
            elseif d <= 9 then r, g, b = r + UPDATE_RGB[1], g + UPDATE_RGB[2], b + UPDATE_RGB[3]
            else r, g, b = r + 20, g + 22, b + 28 end
            a = a + 1
          end
        end
      end
      if a > 0 then
        Graphics.drawPixel(x, y, Color.new(math.floor(r / a + 0.5), math.floor(g / a + 0.5),
          math.floor(b / a + 0.5), math.floor(255 * a / (ss * ss) + 0.5)), img)
      end
    end
  end
end

local function drawUpdateBadge(x, y, alpha)
  if updTex == nil then
    updTex = false
    local ok, img = pcall(Graphics.createImage, 22, 22, Color.new(0, 0, 0, 0))
    if ok and img then
      if pcall(paintUpdateBadge, img) then updTex = img else pcall(Graphics.freeImage, img) end
    end
  end
  if updTex then Graphics.drawImage(x, y, updTex, white(alpha)); return end
  Graphics.fillCircle(x + 11, y + 11, 11, withAlpha(20, 22, 28, alpha))
  Graphics.fillCircle(x + 11, y + 11, 9, withAlpha(UPDATE_RGB[1], UPDATE_RGB[2], UPDATE_RGB[3], alpha))
  Graphics.fillRect(x + 9.5, x + 12.5, y + 10, y + 16.5, white(alpha))
  for i = 0, 5 do Graphics.fillRect(x + 11 - i, x + 11 + i, y + 5 + i, y + 6 + i, white(alpha)) end
end

-- A button: the white pill when it is the one Enter presses, the dim one otherwise, with an
-- optional glyph before the label. Returns its width.
local function drawPill(x, y, label, glyph, on, a)
  local gw = glyph and 28 or 0
  local tw = textWidth(F.label, label)
  local w = math.max(150, tw + gw + 44)
  Graphics.drawScaleImage(x, y, on and IMG.play or IMG.pill2, w / 150, 1, white(a))
  local fg = on and withAlpha(17, 17, 17, a) or white(a)
  local lx = x + (w - tw - gw) / 2
  if glyph then
    Graphics.drawImage(lx, y + 10, glyph, fg)
    lx = lx + gw
  end
  text(F.label, lx, y + 21 - F.label.size / 2 - 2, label, fg)
  return w
end

local function drawBg(art)
  if art then
    local iw, ih = Graphics.getImageWidth(art), Graphics.getImageHeight(art)
    local sc = math.max(W / iw, H / ih)
    Graphics.drawScaleImage((W - iw * sc) / 2, (H - ih * sc) / 2, art, sc, sc, WHITE)
    Graphics.fillRect(0, W, 0, H, withAlpha(8, 9, 14, 205))
  elseif wall then
    Graphics.drawImage(0, 0, wall, WHITE)
    Graphics.fillRect(0, W, 0, H, withAlpha(8, 9, 14, 165))
  else
    Graphics.drawScaleImage(0, 0, IMG.splash_bg, 2, 2, WHITE)
    Graphics.fillRect(0, W, 0, H, withAlpha(8, 9, 14, 170))
  end
  Graphics.drawScaleImage(0, 0, IMG.shade, 2, 2) -- half size, see make_assets.py
end

local function drawDots(cx, y, a)
  local t = now_ms()
  for d = -1, 1 do
    local p = 0.5 + 0.5 * math.sin(t / 140 - d * 0.9)
    Graphics.fillCircle(cx + d * 14, y, 3.2, white(a * (0.3 + 0.7 * p)))
  end
end

local function drawBar(x1, x2, y, frac, a)
  Graphics.fillRect(x1, x2, y, y + 4, white(50 * a))
  if frac then
    Graphics.fillRect(x1, x1 + (x2 - x1) * clamp(frac, 0, 1), y, y + 4, white(255 * a))
  else
    -- no size known: a segment sweeping across
    local w = (x2 - x1) * 0.25
    local p = (now_ms() % 1400) / 1400
    local s = x1 + (x2 - x1 + w) * p - w
    Graphics.fillRect(math.max(x1, s), math.min(x2, s + w), y, y + 4, white(255 * a))
  end
end

local function drawLoading()
  local e = easeOut(st.t)
  local a = 255 * e
  if catalog.failed then
    textCentered(F.label, W / 2, 214, catalog.err or S.catalogFailed, white(a))
    local hint = S.tryAgain
    local hx = (W - (textWidth(F.hint, hint) + 32)) / 2
    Graphics.drawImage(hx, 246, ctx.enterGlyph(), white(a))
    text(F.hint, hx + 32, 251, hint, white(190 * e))
    hit(hx - 10, 238, hx + 44 + textWidth(F.hint, hint), 282, function() refreshCatalog() end)
  elseif catalog.co or catalog.cacheCo then
    textCentered(F.label, W / 2, 214, S.preparing, white(a))
    drawBar(W / 2 - 150, W / 2 + 150, 250, catalog.progress, e)
  else
    textCentered(F.label, W / 2, 214, S.gettingCatalog, white(a))
    if (catalog.got or 0) > 0 then
      textCentered(F.meta, W / 2, 240, string.format(S.gotBytes, fmtSize(catalog.got)), white(170 * e))
    end
    drawDots(W / 2, 276, a)
  end
  textCentered(F.meta, W / 2, 470, S.credit, white(120 * e))
end

local function drawGrid()
  drawBg()
  text(F.head, 40, 14, S.title, WHITE)
  ctx.drawStatus(18)
  local tabs = {}
  for i, t in ipairs(TABS) do tabs[i] = { t, S[t] } end
  -- a tab's tap: one function kept in st (ui.drawTabs keeps one wrapper per callback and tab; this
  -- chunk has no room for another local)
  st.tapTab = st.tapTab or function(t) tapped(function() setTab(t) end) end
  ctx.drawTabs(tabs, st.tab, 40, 60, st.tapTab)

  if #items == 0 then
    drawLoading()
    ctx.drawHints({ { { ctx.backGlyph() }, S.back } })
    return
  end

  local caption = string.format(S.count, #view) .. "  ·  " .. S[SORT_NAME[st.sort]]
  if st.query ~= "" then caption = string.format(S.searchFor, fitText(F.meta, st.query, 160)) .. "  ·  " .. caption end
  if catalog.busy then caption = S.updating .. "  ·  " .. caption end
  text(F.meta, W - 30 - textWidth(F.meta, caption), 63, caption, white(170))

  local e = easeOut(st.t)
  if #view == 0 then
    textCentered(F.label, W / 2, 230, S.noResults, white(230 * e))
    textCentered(F.meta, W / 2, 258, S.noResultsHint, white(170 * e))
  end
  local slide = 18 * (1 - e)
  visLast = 0
  for k, it in ipairs(view) do
    local r, c = math.floor((k - 1) / COLS), (k - 1) % COLS
    local x = X0 + c * PX
    local y = TOP + r * PY - st.scroll + slide
    if y + CELL_H > TOP - 60 and y < BOTTOM + 10 then
      visLast = k
      local a = e
      if y < TOP then a = a * clamp(1 - (TOP - y) / 50, 0, 1) end
      if y + TILE > BOTTOM then a = a * clamp(1 - (y + TILE - BOTTOM) / 60, 0, 1) end
      if a > 0.01 then
        local on = (k == st.sel)
        local kk = TILE / 88
        if on then Graphics.drawScaleImage(x - 24 * kk, y - 24 * kk, IMG.shadow, kk, kk, white(230 * a)) end
        ctx.drawIcon(iconOf(it), x, y, TILE, white(255 * a))
        if isInstalled(it) then
          if updateAvail(it) then drawUpdateBadge(x + TILE - 16, y - 6, 255 * a)
          else Graphics.drawImage(x + TILE - 16, y - 6, IMG.badge_ok, white(255 * a)) end
        end
        if on then Graphics.drawScaleImage(x - 8 * kk, y - 8 * kk, IMG.selframe, kk, kk, white(255 * a)) end
        if not it.label then
          it.label = fitText(F.meta, it.name, PX - 6)
          it.labelW = textWidth(F.meta, it.label)
        end
        text(F.meta, x + TILE / 2 - it.labelW / 2, y + TILE + 8, it.label, white((on and 255 or 150) * a))
        if a > 0.5 then
          hit(x, y, x + TILE, y + TILE, function()
            if k == st.sel then openDetail(it) else moveSel(k) end
          end)
        end
      end
    end
  end

  ctx.drawHints({
    { { IMG.g_l, IMG.g_r }, S.category },
    { { IMG.g_square }, S.sort },
    { { IMG.g_triangle }, S.search },
    { { ctx.backGlyph() }, st.query ~= "" and S.clear or S.back },
    { { ctx.enterGlyph() }, S.details },
  })
end

-- detail page geometry
local LX, LW = 40, 430           -- left column: icon, title, buttons, text
local RX, RW, RH = 500, 420, 236 -- right column: screenshot
local TEXT_TOP, TEXT_BOTTOM, LINE = 244, 492, 21

local function detailLines(d)
  if d.lines then return d.lines end
  local lines = {}
  local function add(s, font, color)
    for para in (s .. "\n"):gmatch("([^\n]*)\n") do
      para = para:gsub("^%s+", ""):gsub("%s+$", "")
      if para == "" then
        if #lines > 0 and lines[#lines].text ~= "" then lines[#lines + 1] = { text = "", font = font } end
      else
        for _, l in ipairs(wrapText(font, para, LW, 99)) do lines[#lines + 1] = { text = l, font = font, color = color } end
      end
    end
  end
  lines[#lines + 1] = { text = S.about, font = F.label, color = 255 }
  add(d.about ~= "" and d.about or d.item.d, F.status, 215)
  if d.req ~= "" and not d.req:match("^%-?%s*no data%s*$") then
    lines[#lines + 1] = { text = "", font = F.status }
    lines[#lines + 1] = { text = S.requirements, font = F.label, color = 255 }
    add(d.req, F.status, 215)
  end
  d.lines = lines
  return lines
end

local function drawDetail()
  local d = detail
  local it = d.item
  drawBg(shot.tex)
  local e = easeOut(d.t)
  local a = 255 * e
  local dy = 12 * (1 - e)
  text(F.head, 40, 14, S.title, white(200))
  ctx.drawStatus(18)

  -- icon, name, author
  local tex = iconOf(it)
  local k = 100 / 88
  Graphics.drawScaleImage(LX - 24 * k, 64 - 24 * k + dy, IMG.shadow, k, k, white(a * 0.9))
  ctx.drawIcon(tex, LX, 64 + dy, 100, white(a))
  local tx = LX + 116
  local tl = wrapText(F.head, it.name, LX + LW - tx, 2)
  local y = 68 + dy
  for _, l in ipairs(tl) do text(F.head, tx, y, l, white(a)); y = y + 27 end
  if it.au ~= "" then text(F.meta, tx, y + 4, fitText(F.meta, it.au, LX + LW - tx), white(a * 0.75)); y = y + 20 end
  local meta = (S.cat[it.cid] or it.cid)
  if it.v ~= "" then meta = meta .. "  ·  " .. S.version .. " " .. it.v end
  text(F.meta, tx, y + 4, fitText(F.meta, meta, LX + LW - tx), white(a * 0.75))
  local installed = isInstalled(it)
  if installed and updateAvail(it) then
    drawUpdateBadge(tx, y + 26, a)
    text(F.meta, tx + 28, y + 29, S.updateAvailable, withAlpha(120, 180, 255, a))
  elseif installed then
    Graphics.drawImage(tx, y + 26, IMG.badge_ok, white(a))
    text(F.meta, tx + 28, y + 29, S.installed, withAlpha(140, 230, 170, a))
  end

  -- buttons
  local btns = detailButtons(it)
  d.btn = clamp(d.btn, 1, #btns)
  local bx = LX
  for i, b in ipairs(btns) do
    local on = (i == d.btn)
    local w = math.max(150, textWidth(F.label, b[1]) + 44)
    local sx = w / 150
    Graphics.drawScaleImage(bx, 180 + dy, on and IMG.play or IMG.pill2, sx, 1, white(a))
    local tw = textWidth(F.label, b[1])
    text(F.label, bx + (w - tw) / 2, 180 + dy + 21 - F.label.size / 2 - 2, b[1], on and withAlpha(17, 17, 17, a) or white(a))
    local fn = b[2]
    hit(bx, 180, bx + w, 222, function() if d.btn == i then fn() else d.btn = i end end)
    bx = bx + w + 12
  end

  -- about and requirements, scrolled with up and down
  local lines = detailLines(d)
  local total = #lines * LINE
  local maxScroll = math.max(0, total - (TEXT_BOTTOM - TEXT_TOP))
  d.maxScroll = maxScroll -- for dragging (Store.update)
  d.scrollT = clamp(d.scrollT, 0, maxScroll)
  local ly = TEXT_TOP + dy - d.scroll
  for _, l in ipairs(lines) do
    if ly >= TEXT_TOP - 2 and ly + LINE <= TEXT_BOTTOM + 4 and l.text ~= "" then
      text(l.font, LX, ly, l.text, white((l.color or 215) * e))
    end
    ly = ly + LINE
  end
  if maxScroll > 0 then
    local trackH = TEXT_BOTTOM - TEXT_TOP
    local barH = math.max(24, trackH * trackH / total)
    local by = TEXT_TOP + (trackH - barH) * (d.scroll / maxScroll)
    Graphics.fillRect(LX + LW + 10, LX + LW + 13, TEXT_TOP, TEXT_BOTTOM, white(30 * e))
    Graphics.fillRect(LX + LW + 10, LX + LW + 13, by, by + barH, white(150 * e))
  end

  -- screenshot
  local sy = 64 + dy
  Graphics.fillRect(RX, RX + RW, sy, sy + RH, withAlpha(0, 0, 0, 120 * e))
  local n = #it.ss
  if shot.tex and shot.key == it.tid .. "_" .. d.shot then
    local iw, ih = Graphics.getImageWidth(shot.tex), Graphics.getImageHeight(shot.tex)
    local sc = math.min(RW / iw, RH / ih)
    local fa = easeOut((now_ms() - (shot.at or 0)) / 250)
    Graphics.drawScaleImage(RX + (RW - iw * sc) / 2, sy + (RH - ih * sc) / 2, shot.tex, sc, sc, white(a * fa))
  elseif n == 0 or shot.failed[it.tid .. "_" .. d.shot] then
    textCentered(F.meta, RX + RW / 2, sy + RH / 2 - 8, S.noShots, white(140 * e))
  else
    drawDots(RX + RW / 2, sy + RH / 2, a)
  end
  if n > 1 then
    local cap = string.format("%d / %d", d.shot, n)
    local cw = textWidth(F.meta, cap)
    local cx = RX + RW - cw
    text(F.meta, cx, sy + RH + 10, cap, white(170 * e))
    Graphics.drawImage(cx - 6 - 2 * 28, sy + RH + 4, IMG.g_l, white(a))
    Graphics.drawImage(cx - 6 - 28, sy + RH + 4, IMG.g_r, white(a))
    hit(RX, sy, RX + RW, sy + RH, function()
      d.shot = d.shot % n + 1
      d.shotWait = now_ms() + 200
    end)
  end
  text(F.meta, RX, sy + RH + 10, S.screenshots, white(150 * e))

  -- facts
  local rows = {
    { S.titleId, it.tid },
    { S.version, (it.v ~= "" and it.v or "-") .. (it.vd ~= "" and ("  (" .. it.vd .. ")") or "") },
  }
  if installed then
    -- what is on the Vita now, read from its param.sfo; not compared with the catalogue's version
    local id = installedId(it)
    local ver = installedVer(id)
    rows[#rows + 1] = { S.installedVersion, (ver and ver ~= "" and ver or "-") .. (id ~= it.tid and ("  (" .. id .. ")") or "") }
  end
  rows[#rows + 1] = { S.size, it.sz > 0 and fmtSize(it.sz) or "-" }
  rows[#rows + 1] = { S.status, S.st[it.st] or it.st }
  rows[#rows + 1] = { S.source, "PSVitaAlive  (CC BY 4.0)" }
  local fy = sy + RH + 42
  for i, r in ipairs(rows) do
    text(F.status, RX, fy + (i - 1) * 24, r[1], white(150 * e))
    text(F.status, RX + 130, fy + (i - 1) * 24, fitText(F.status, r[2], RW - 130), white(235 * e))
  end

  local hints = { { { ctx.backGlyph() }, S.back }, { { ctx.enterGlyph() }, btns[d.btn][1] } }
  if n > 1 then table.insert(hints, 1, { { IMG.g_l, IMG.g_r }, S.screenshots }) end
  ctx.drawHints(hints)
end

local function drawInstall()
  local i = inst
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 160))
  hit(0, 0, W, H, function() end) -- nothing underneath reacts while it installs
  local mx, my = 200, 150
  Graphics.drawImage(mx, my, IMG.modal_s)
  local it = i.item
  ctx.drawIcon(iconOf(it), mx + 28, my + 28, 80, WHITE)
  text(F.head, mx + 128, my + 36, fitText(F.head, it.name, 404), WHITE)
  local line, frac
  if i.phase == "download" then
    local total = it.sz or 0
    line = string.format(S.downloading, fmtSize(i.got), total > 0 and fmtSize(total) or "?")
    -- the catalogue's size is only a guide (see zipComplete)
    frac = total > 0 and math.min(1, i.got / total) or nil
  elseif i.phase == "unzip" then line = S.unpacking
  else line = S.installing end
  text(F.status, mx + 128, my + 72, line, white(210))
  if i.stalled then
    drawBar(mx + 28, mx + 532, my + 150, frac or 0, 0.5)
    textCentered(F.status, mx + 280, my + 172, fitText(F.status, S.stalled, 504), withAlpha(255, 200, 120, 255))
    local label = S.leave
    local w = math.max(150, textWidth(F.label, label) + 28 + 44)
    local bx, by = mx + 280 - w / 2, my + 222
    drawPill(bx, by, label, ctx.backGlyph(), false, 255)
    hit(bx, by, bx + w, by + 42, leaveStalled)
  else
    drawBar(mx + 28, mx + 532, my + 150, frac, 1)
    textCentered(F.meta, mx + 280, my + 240, S.keepOpen, white(150))
  end
end

-- "Install BrewStore?": what is coming, from where, and the room left on ux0: after it.
-- Enter (or the white button) goes ahead, Back (the other button, or a tap outside) does not.
local function drawConfirm()
  local c = confirm
  local it = c.item
  local e = easeOut(c.t)
  local a = 255 * e
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 150 * e))
  local mx, my = 200, 122 + 16 * (1 - e)
  hit(0, 0, W, H, confirmNo)
  hit(mx, my, mx + 560, my + 300, function() end) -- taps on the panel itself do nothing
  Graphics.drawImage(mx, my, IMG.modal_s, white(a))
  ctx.drawIcon(iconOf(it), mx + 28, my + 28, 80, white(a))
  text(F.head, mx + 128, my + 36, fitText(F.head, it.name, 404), white(a))
  local q
  if c.kind == "update" then
    local rec = records[it.tid]
    q = string.format(S.confirmUpdate, rec and rec.v ~= "" and rec.v or "?", it.v)
  else
    q = c.kind == "reinstall" and S.confirmReinstall or S.confirmInstall
  end
  text(F.status, mx + 128, my + 70, fitText(F.status, q, 404), white(a * 0.82))
  local after = S.unknown
  if c.free then
    after = string.format(S.approx, fmtSize(math.max(0, c.free - (it.sz or 0) * 1.25)))
  end
  local rows = {
    { S.size, it.sz > 0 and fmtSize(it.sz) or S.unknown },
    { S.from, hostOf(it.vpk) },
    { S.freeAfter, after .. "  (ux0:)" },
  }
  local vx = mx + 190
  for _, r in ipairs(rows) do vx = math.max(vx, mx + 28 + textWidth(F.status, r[1]) + 24) end
  for i, r in ipairs(rows) do
    local y = my + 124 + (i - 1) * 26
    text(F.status, mx + 28, y, r[1], white(a * 0.6))
    text(F.status, vx, y, fitText(F.status, r[2], mx + 532 - vx), white(a))
  end
  local label = c.kind == "update" and S.update or c.kind == "reinstall" and S.reinstall or S.install
  local by = my + 226
  local bx = mx + 28
  local w1 = drawPill(bx, by, label, ctx.enterGlyph(), true, a)
  local cx = bx + w1 + 12
  local w2 = drawPill(cx, by, S.cancel, ctx.backGlyph(), false, a)
  if e > 0.5 then
    hit(bx, by, bx + w1, by + 42, confirmYes)
    hit(cx, by, cx + w2, by + 42, confirmNo)
  end
end

function Store.draw()
  drawnAt = now_ms()
  S = STRINGS[ctx.lang()] or STRINGS.en
  if mode == "detail" and detail then drawDetail() else drawGrid() end
  if confirm then drawConfirm() end
  if inst then drawInstall() end
  -- the system keyboard is on top: taps on its keys must not reach the tiles underneath, nor
  -- the finger that was still on the screen when it closed
  if kb or guard then hit(0, 0, W, H, function() end) end
end

-- Tests and logs: what the module is doing right now ("key=value" words).
function Store.debugState()
  local it = detail and detail.item
  local btns = {}
  if it then for _, b in ipairs(detailButtons(it)) do btns[#btns + 1] = b[1] end end
  return string.format("items=%d view=%d mode=%s job=%s inst=%s busy=%s slot=%s sel=%d scroll=%.1f "
    .. "scrollT=%.1f max=%.1f dscroll=%.1f dmax=%.1f confirm=%s stalled=%s guard=%s kb=%s upd=%s btns=%s "
    .. "glide=%s tab=%s q=%s", #items, #view, mode, job and job.kind or "-", inst and inst.phase or "-",
    tostring(catalog.busy), tostring(job ~= nil), st.sel, st.scroll, st.scrollT, maxScroll(st),
    detail and detail.scroll or 0, detail and (detail.maxScroll or 0) or 0, confirm and confirm.kind or "-",
    tostring(inst and inst.stalled or false), tostring(guard ~= nil), tostring(kb),
    tostring(it and updateAvail(it) or false), (table.concat(btns, ","):gsub("%s", "_")),
    tostring(drag.glide ~= nil), st.tab, st.query == "" and "-" or (st.query:gsub("%s", "_")))
end

return Store
end
