-- Small helpers every module uses: clock, colours, easing, files, the log, fonts, text and images.
--
-- index.lua loads this first with dofile("app0:/util.lua")(ctx). Everything here is a function or
-- a table that is filled in place (F, IMG, CACHE_FILES), so other modules can keep local copies.
--
-- Files: readText never raises (nil on any failure), as readFull; readHead reads a file's first
-- bytes. Images: loadImage checks a file that is not a built-in asset before it is read (magic
-- bytes, at most 2048 px a side and 6 MB: imageInfo, imageProblem), and remembers which textures
-- came from a real PNG (isPngTex): prepareIcon and every pixel read check that, since getPixel /
-- drawPixel on a JPEG texture crash the Vita.
--
-- Also: the Reduce motion switch (reducedMotion, read by easeOut, easeOutBack and approach), custom
-- art (loadImage of an app0:/assets file takes ux0:data/VitaHome/ui/<name>.png first; assetPath,
-- resetOverrides, which Rebuild cache calls to pick up changed art; loadBuiltin skips it) and
-- CACHE_FILES, what Rebuild cache deletes.

return function(ctx)

local DATA_DIR = ctx.DATA_DIR

-- Round the corners of every icon texture once, at load time.
-- If icons ever look wrong on the Vita, set this to false.
local ROUND_ICONS = true

---------------------------------------------------------------- small helpers

local now_ms
do
  local clock = Timer.new()
  now_ms = function() return Timer.getTime(clock) end
end

local function rgba(r, g, b, a) return Color.new(r, g, b, a or 255) end
local WHITE = rgba(255, 255, 255)
local BLACK = rgba(0, 0, 0)
local DARK = rgba(17, 17, 17)

local function withAlpha(r, g, b, a)
  if a < 0 then a = 0 elseif a > 255 then a = 255 end
  return Color.new(r, g, b, math.floor(a))
end
local function white(a) return withAlpha(255, 255, 255, a) end

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end

-- Reduce motion (Settings, S.reduceMotion): the one switch for decorative movement. Every module
-- eases through these three functions, so with it on, without any change of their own, eased
-- transitions (panels, fades, slides) finish in a third of the time, nothing overshoots
-- (easeOutBack eases like easeOut) and approach() settles three times faster. background.lua
-- also drops its slow push-in and shortens its cross-fade, and the quick menu and the Settings
-- panel fade in place instead of sliding.
local MOTION_SPEEDUP = 3
local function reducedMotion()
  local s = ctx.settings
  return s ~= nil and s.S.reduceMotion == true
end

local function easeOut(t)
  if reducedMotion() then t = t * MOTION_SPEEDUP end
  t = clamp(t, 0, 1)
  return 1 - (1 - t) * (1 - t) * (1 - t)
end
local function easeOutBack(t)
  if reducedMotion() then return easeOut(t) end
  t = clamp(t, 0, 1) - 1
  return 1 + 2.70158 * t * t * t + 1.70158 * t * t
end
local function approach(v, target, dt, speed)
  if reducedMotion() then speed = speed * MOTION_SPEEDUP end
  return v + (target - v) * (1 - math.exp(-dt * speed))
end

local function exists(path) return System.doesFileExist(path) end

-- ux0:data/VitaHome/log.txt: each line is appended (FWRITE does not truncate; seek to the end).
-- Past LOG_MAX bytes the file becomes log.old.txt and a new one starts.
local LOG_FILE, LOG_OLD, LOG_MAX = DATA_DIR .. "/log.txt", DATA_DIR .. "/log.old.txt", 64 * 1024

local function log(msg)
  pcall(function()
    local line = msg .. "\n"
    local h = exists(LOG_FILE) and System.openFile(LOG_FILE, FWRITE) or -1
    if h >= 0 and System.sizeFile(h) >= LOG_MAX then
      System.closeFile(h)
      h = -1
      if exists(LOG_OLD) then System.deleteFile(LOG_OLD) end
      System.rename(LOG_FILE, LOG_OLD)
      if exists(LOG_FILE) then System.deleteFile(LOG_FILE) end -- the move did not happen
    end
    if h >= 0 then System.seekFile(h, 0, END) else h = System.openFile(LOG_FILE, FCREATE) end
    if h < 0 then return end
    System.writeFile(h, line, #line)
    System.closeFile(h)
  end)
end

-- The user's own data (not caches that a rescan makes again): writeText keeps the text a write
-- replaces as <file>.prev, and readText takes the .prev instead when the file has NUL bytes in it.
-- PVITA's text files never have one; a file of zeros the size of its text is what the Vita left
-- of recent.txt once (2026-12-19), the data not yet on the card when it slept or went off.
local KEEP_PREV = {}
for _, n in ipairs({ "settings.txt", "recent.txt", "stats.txt", "favourites.txt", "hidden.txt", "names.txt",
                     "classes.txt", "roms/choice.txt", "categories.txt" }) do KEEP_PREV[DATA_DIR .. "/" .. n] = true end

local readRaw
-- A file's text, or nil when it is not there or cannot be opened or read (a card read error).
-- Never raises; the file is closed whatever happens. A short read gives what was read. One of
-- KEEP_PREV with NUL bytes in it: its .prev when that reads clean (logged), else nil.
local function readText(path)
  local s = readRaw(path)
  if s and KEEP_PREV[path] and s:find("%z") then
    local prev = readRaw(path .. ".prev")
    local good = prev and not prev:find("%z")
    log(path .. " is damaged (NUL bytes): " .. (good and "read from its .prev" or "no clean .prev, read as missing"))
    return good and prev or nil
  end
  return s
end

function readRaw(path)
  if not exists(path) then return nil end
  local opened, h = pcall(System.openFile, path, FREAD)
  if not opened or type(h) ~= "number" or h < 0 then return nil end
  local ok, s = pcall(function()
    local size = System.sizeFile(h)
    local got = size > 0 and System.readFile(h, size) or ""
    return type(got) == "string" and got or nil
  end)
  pcall(System.closeFile, h)
  return ok and s or nil
end

-- The first n bytes of a file and its size, or nil. Never raises.
local function readHead(path, n)
  local opened, h = pcall(System.openFile, path, FREAD)
  if not opened or type(h) ~= "number" or h < 0 then return nil end
  local ok, s, size = pcall(function()
    local size = System.sizeFile(h)
    local got = size > 0 and System.readFile(h, math.min(n, size)) or ""
    return got, size
  end)
  pcall(System.closeFile, h)
  if ok and type(s) == "string" then return s, size end
  return nil
end

-- Size of a file in bytes, or nil when it is not there or cannot be opened.
local function fileSize(path)
  if not exists(path) then return nil end
  local ok, n = pcall(function()
    local h = System.openFile(path, FREAD)
    local size = System.sizeFile(h)
    System.closeFile(h)
    return size
  end)
  return ok and n or nil
end

-- Write a file in place (FCREATE does not truncate, so delete it first).
local function rawWrite(path, s)
  if exists(path) then System.deleteFile(path) end
  local h = System.openFile(path, FCREATE)
  if type(h) ~= "number" or h < 0 then error("cannot open " .. path .. " for writing") end
  System.writeFile(h, s, #s)
  System.closeFile(h)
end

-- All of a file, or nil when it is not there, cannot be opened or read, or reads short of its
-- size. Never raises; the file is closed whatever happens.
local function readFull(path)
  if not exists(path) then return nil end
  local opened, h = pcall(System.openFile, path, FREAD)
  if not opened or type(h) ~= "number" or h < 0 then return nil end
  local ok, s = pcall(function()
    local size = System.sizeFile(h)
    local got = size > 0 and System.readFile(h, size) or ""
    if type(got) == "string" and #got == size then return got end
  end)
  pcall(System.closeFile, h)
  return ok and s or nil
end

-- Copy src to dst: src must read whole and dst must read back the same. A copy that does not
-- check out is deleted, so it never stands in for the real file. Never raises.
local function copyFile(src, dst)
  local s = readFull(src)
  if not s then return false end
  if exists(dst) then pcall(System.deleteFile, dst) end
  if pcall(rawWrite, dst, s) and readFull(dst) == s then return true end
  if exists(dst) then pcall(System.deleteFile, dst) end
  return false
end

-- Move src to dst. Lua Player Plus's System.rename gives no status, so check on disk; if the
-- move did not happen, copy instead (copyFile) and remove src only once dst checks out; src
-- stays where it was otherwise. Never raises.
local function moveFile(src, dst)
  pcall(System.rename, src, dst)
  if not exists(src) and exists(dst) then return true end
  if not copyFile(src, dst) then return false end
  pcall(System.deleteFile, src)
  return true
end

-- Replace a file so that a crash or a full card never leaves it half-written and the old one is
-- never lost: write path.tmp and read it back, move the old file to path.bak, move the new one in
-- and check it, then drop the .bak (each move a copy that is read back when System.rename does
-- nothing). If the old file cannot be backed up nothing is changed and this raises; if the new
-- one cannot be put in place the old one comes back from .bak and this raises.
-- A crash can stop it anywhere; recoverFile() then finishes the job, trusting what every step
-- here keeps true on disk:
--   * a .bak next to a .tmp: the .tmp is the whole new text (read back before the old file
--     becomes .bak, and kept until the file is whole again); the .bak and the file may each be
--     a copy cut short
--   * a .bak next to the file, no .tmp: the file is whole (moved in, or copied and read back)
--   * a .bak alone: whole (moved, or copied and read back). Few things leave one (an older Vita
--     Home; a failed write whose .tmp was already renamed in), and putting it back by a copy
--     that a crash cuts short is the one case these rules cannot tell from a whole file
--   * a .tmp without a .bak: a write that never reached the old file
-- A write first finishes one a crash cut short, and refuses while a .bak that cannot be put back
-- is still there (the file the app read may not be the one in that .bak). When that first step
-- does put a file back (or puts its .tmp in), the app has read it without that text (the start
-- could not put it back: a card read error, say), so what it would write was made without it:
-- the file is held, this write and every later one to it this session are refused (logged once)
-- and the next start reads it. Leftovers of this session's own failed writes do not hold a file.
-- Known limit, accepted: with System.rename doing nothing, a copy that puts a .bak back can be cut
-- short, and if that partial file then cannot be deleted, "the file and a .bak, no .tmp" is left:
-- the next start takes it for a finished write and deletes the good .bak. Telling the two apart
-- needs a marker kept until the copy reads back whole. It takes three faults at once (no rename,
-- a short write, a failed delete), and on the Vita rename works, so a .bak never comes back by a
-- copy there. A file that is a prefix of its .bak is not taken for a copy cut short either: a
-- crash just after a write that dropped the last lines (the last favourite) leaves that, whole.
local recoverFile
local session = {} -- path -> "wrote" (written this session) or "held" (put back after the start)
local function writeText(path, s)
  local tmp, bak = path .. ".tmp", path .. ".bak"
  if session[path] == "held" then error(path .. " was put back after the start: not written over") end
  if (exists(bak) or exists(tmp)) and recoverFile(path) and session[path] ~= "wrote" then
    session[path] = "held"
    log("put back " .. path .. " from an interrupted write after the start read it: "
      .. "not written again until the next start")
    error(path .. " was put back after the start: not written over")
  end
  if exists(bak) then error("could not put back or clear " .. bak) end
  session[path] = "wrote"
  rawWrite(tmp, s)
  if readFull(tmp) ~= s then pcall(System.deleteFile, tmp); error("could not write " .. tmp) end
  local backedUp = exists(path)
  if backedUp and not moveFile(path, bak) then
    pcall(System.deleteFile, tmp)
    error("could not back up " .. path)
  end
  if moveFile(tmp, path) and fileSize(path) == #s then
    if backedUp then
      -- the user's data: the text replaced stays as .prev (readText takes it if this one is damaged)
      -- unless that text is itself damaged; anything else, or a .prev that will not go, is dropped
      local keep = KEEP_PREV[path] and not (readRaw(bak) or "\0"):find("%z")
      if keep then
        if exists(path .. ".prev") then pcall(System.deleteFile, path .. ".prev") end
        keep = not exists(path .. ".prev") and moveFile(bak, path .. ".prev")
      end
      if not keep then pcall(System.deleteFile, bak) end
    end
    return
  end
  -- the new file did not go in: the old one goes back. The .tmp goes only once it has, so that
  -- a copy of it cut short is never taken for the whole file; if it cannot go back, the .tmp is
  -- put in by recoverFile instead.
  if backedUp then
    if exists(path) then pcall(System.deleteFile, path) end
    if moveFile(bak, path) then pcall(System.deleteFile, tmp) end
  else
    pcall(System.deleteFile, tmp)
  end
  error("could not write " .. path)
end

-- Finish a write a crash cut short (at startup, and before each write), by writeText's rules: a
-- .bak with a .tmp: the .tmp goes in (when it reads whole; else nothing is touched), never the
-- .bak, which may be a copy cut short; a .bak with the file: the .bak goes; a .bak alone comes
-- back as the file; a .tmp alone goes. What cannot be put back stays and is logged (writeText
-- then refuses to write over it). True when the file was put back; never raises.
-- "The file and a .bak, no .tmp" is always taken for a finished write, so the .bak goes: after a
-- recovery copy cut short whose partial file could not be deleted, that is wrong and the good
-- .bak is lost. It takes three faults at once, and rename works on the Vita: see writeText.
function recoverFile(path)
  local tmp, bak = path .. ".tmp", path .. ".bak"
  if not exists(bak) then
    if exists(tmp) then pcall(System.deleteFile, tmp) end
    return false
  end
  if exists(tmp) then
    if readFull(tmp) then
      if exists(path) then pcall(System.deleteFile, path) end
      if moveFile(tmp, path) then pcall(System.deleteFile, bak); return true end
    end
  elseif exists(path) then
    pcall(System.deleteFile, bak)
    return false
  elseif moveFile(bak, path) then
    return true
  end
  log("could not finish an interrupted write of " .. path .. ", kept its .bak"
    .. (exists(tmp) and " and .tmp" or ""))
  return false
end

-- Days from 1970-01-01 to y-m-d in the Gregorian calendar (Howard Hinnant's days_from_civil).
local function daysFromCivil(y, m, d)
  if m <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

-- Seconds since 1970-01-01 00:00 on the Vita's clock (local time; Lua Player Plus has no
-- os.time), so the age of a stamp is right across month and year ends.
local function clockStamp()
  local ok, _, d, mo, y = pcall(System.getDate)
  local ok2, h, mi, sec = pcall(System.getTime)
  if not (ok and ok2 and y and h) then return nil end
  return daysFromCivil(y, mo, d) * 86400 + h * 3600 + mi * 60 + sec
end

local function hex(n)
  if type(n) ~= "number" then return tostring(n) end
  if bit and bit.tohex then return "0x" .. bit.tohex(n):upper() end
  return tostring(n)
end

---------------------------------------------------------------- fonts

-- The Vita's own fonts: ltn0 = sans regular, ltn4 = sans bold.
local FONT_REGULAR = { "sa0:data/font/pvf/ltn0.pvf", "app0:/assets/font.ttf" }
local FONT_BOLD = { "sa0:data/font/pvf/ltn4.pvf", "sa0:data/font/pvf/ltn0.pvf", "app0:/assets/font.ttf" }

local function loadFont(paths, size)
  for _, p in ipairs(paths) do
    if exists(p) then
      local ok, f = pcall(Font.load, p)
      if ok and f then
        pcall(Font.setPixelSizes, f, size)
        return { id = f, size = size }
      end
    end
  end
  return { id = nil, size = size } -- falls back to Graphics.debugPrint
end

local F = {}

local function textWidth(font, s)
  if font.id then return Font.getTextWidth(font.id, s) end
  return #s * 8
end

local function text(font, x, y, s, color)
  if font.id then Font.print(font.id, x, y, s, color)
  else Graphics.debugPrint(x, y, s, color) end
end

local function textCentered(font, cx, y, s, color)
  text(font, cx - textWidth(font, s) / 2, y, s, color)
end

-- Drop ™ ® © (the system fonts may not have them); "PlayStation®Vita" -> "PlayStation Vita".
local function cleanTitle(s)
  s = s:gsub("\194\174(%w)", " %1"):gsub("\226\132\162(%w)", " %1")
  s = s:gsub("\194\174", ""):gsub("\226\132\162", ""):gsub("\194\169", "")
  s = s:gsub("[\r\n]+", " "):gsub("%s+", " ")
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function chopLastChar(s) return (s:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")) end

local function fitText(font, s, maxw)
  if textWidth(font, s) <= maxw then return s end
  while #s > 1 and textWidth(font, s .. "...") > maxw do s = chopLastChar(s) end
  return s .. "..."
end

local function wrapText(font, s, maxw, maxLines)
  local lines, cur, rest = {}, "", {}
  local words = {}
  for w in s:gmatch("%S+") do words[#words + 1] = w end
  local i = 1
  while i <= #words do
    local try = (cur == "") and words[i] or (cur .. " " .. words[i])
    if textWidth(font, try) <= maxw or cur == "" then
      cur = try; i = i + 1
    else
      lines[#lines + 1] = cur; cur = ""
      if #lines == maxLines - 1 then
        for j = i, #words do rest[#rest + 1] = words[j] end
        break
      end
    end
  end
  if #rest > 0 then cur = table.concat(rest, " ") end
  if cur ~= "" then lines[#lines + 1] = fitText(font, cur, maxw) end
  return lines
end

---------------------------------------------------------------- images

local IMG = {}

-- Custom art: ux0:data/VitaHome/ui/<name>.png (or the asset's own file name, e.g. <name>.jpg)
-- is used instead of app0:/assets/<name>.<ext>. The folder is listed once (resetOverrides()
-- lists it again and reads IMG's custom art again); an override that will not load falls back to
-- the built-in image.
local UI_DIR = DATA_DIR .. "/ui"
local uiOverrides = nil -- lower-case file name -> path
local customTex = {}    -- textures loadImage read from custom art -> true (see resetOverrides)

local function overrideList()
  if uiOverrides then return uiOverrides end
  uiOverrides = {}
  if System.doesDirExist(UI_DIR) then
    for _, e in pairs(System.listDirectory(UI_DIR) or {}) do
      if e.name and not e.directory then uiOverrides[e.name:lower()] = UI_DIR .. "/" .. e.name end
    end
  end
  return uiOverrides
end

-- The file to read for the built-in asset `name` ("gear.png", "homebrew_bg.jpg"): its override in
-- ux0:data/VitaHome/ui when there is one, else app0:/assets/<name>.
local function assetPath(name)
  local o = overrideList()
  local base = (name:match("^(.+)%.%w+$") or name):lower()
  return o[base .. ".png"] or o[name:lower()] or ("app0:/assets/" .. name)
end

-- What a file holds, read from its first bytes (Lua Player Plus picks the decoder by them, not by
-- the name): { kind = "png" | "jpg" | nil, w, h (when known), size }, or nil when it cannot be
-- read. A JPEG's size is looked for in its first 64 KB.
local PNG_MAGIC = "\137PNG\r\n\26\n"
local MAX_IMAGE_PX, MAX_IMAGE_BYTES = 2048, 6 * 1024 * 1024

local function be16(s, i) local a, b = s:byte(i, i + 1); return a * 256 + b end
local function be32(s, i) return be16(s, i) * 65536 + be16(s, i + 2) end

local function jpegSize(s)
  local i = 3 -- after SOI
  while i + 8 <= #s do
    if s:byte(i) ~= 0xFF then return nil end
    local m = s:byte(i + 1)
    if m == 0xFF then
      i = i + 1
    elseif m >= 0xC0 and m <= 0xCF and m ~= 0xC4 and m ~= 0xC8 and m ~= 0xCC then
      return be16(s, i + 7), be16(s, i + 5) -- SOFn: length, precision, height, width
    else
      i = i + 2 + be16(s, i + 2)
    end
  end
  return nil
end

local function imageInfo(path)
  local head, size = readHead(path, 32)
  if not head then return nil end
  local info = { size = size }
  if head:sub(1, 8) == PNG_MAGIC then
    info.kind = "png"
    if #head >= 24 then info.w, info.h = be32(head, 17), be32(head, 21) end
  elseif head:sub(1, 2) == "\255\216" then
    info.kind = "jpg"
    local more = readHead(path, 65536)
    if more then info.w, info.h = jpegSize(more) end
  end
  return info
end

-- A PNG by its first 8 bytes (whatever its name says).
local function isPng(path)
  return readHead(path, 8) == PNG_MAGIC
end

-- Why an image is not loaded (it would take too much of the Vita's memory: vita2d makes a
-- w x h x 4 texture of it), or nil when it is fine.
local function tooBig(info)
  if info.size and info.size > MAX_IMAGE_BYTES then
    return string.format("%d KB on disk (at most %d KB)", math.floor(info.size / 1024), math.floor(MAX_IMAGE_BYTES / 1024))
  end
  if info.w and info.h and (info.w > MAX_IMAGE_PX or info.h > MAX_IMAGE_PX) then
    return string.format("%dx%d (at most %d px a side)", info.w, info.h, MAX_IMAGE_PX)
  end
  return nil
end

-- Textures read from a real PNG -> true: the only ones whose pixels may be read or written
-- (getPixel / drawPixel on a JPEG texture crash the Vita: covers/GTASA0000.jpg). Freeing a
-- texture forgets it (Graphics.freeImage is wrapped below), so a later texture at the same
-- address is never taken for a PNG.
local pngTex = {}
do
  local rawFree = Graphics.freeImage
  Graphics.freeImage = function(img, ...)
    if img ~= nil then pngTex[img] = nil end
    return rawFree(img, ...)
  end
end
local function isPngTex(img) return img ~= nil and pngTex[img] == true end

-- Built-in assets (app0:) are trusted: PNG by their name, no size check. Anything else is
-- checked first: what it is (magic bytes) and its size (tooBig, refused and logged).
local function loadRaw(path)
  local png
  if path:sub(1, 5) == "app0:" then
    if not exists(path) then return nil end
    png = path:lower():match("%.png$") ~= nil
  else
    -- (no exists first: imageInfo's open fails for a file that is not there, and every lookup in
    -- a folder of hundreds of covers costs ~10-25 ms)
    local info = imageInfo(path)
    if not info then return nil end
    local why = tooBig(info)
    if why then log("image " .. path .. ": too big, " .. why); return nil end
    png = info.kind == "png"
  end
  local ok, img = pcall(Graphics.loadImage, path)
  if ok and img then
    pcall(Graphics.setImageFilters, img, FILTER_LINEAR, FILTER_LINEAR)
    if png then pngTex[img] = true end
    return img
  end
  return nil
end

-- A texture loaded in the async slot (titles.lua's icons) made as loadRaw makes its own: linear
-- filters, and marked a PNG (its pixels may be read) only when imageInfo said it is one.
local function adoptImage(img, png)
  pcall(Graphics.setImageFilters, img, FILTER_LINEAR, FILTER_LINEAR)
  if png then pngTex[img] = true end
  return img
end

-- A user image (a picture to choose, custom art): nil when it is fine to load, else why not.
local function imageProblem(path, pngOnly)
  local info = imageInfo(path)
  if not info then return "cannot be read" end
  if pngOnly and info.kind ~= "png" then return "not a PNG" end
  if not info.kind then return "not a PNG or JPEG" end
  return tooBig(info)
end

-- An image as shipped (app0:/assets/...), never custom art: for working textures that are drawn
-- into at fixed sizes (psp.lua's canvas).
local function loadBuiltin(path) return loadRaw(path) end

local function loadImage(path)
  local asset = path:match("^app0:/assets/(.+)$")
  if asset then
    local over = assetPath(asset)
    if over ~= path then
      local img = loadRaw(over)
      if img then customTex[img] = true; log("custom art: " .. over); return img end
      log("custom art: " .. over .. " would not load, using the built-in one")
    end
  end
  return loadRaw(path)
end

-- Files Rebuild cache (Settings) deletes: what Vita Home can make again by itself. A string is a
-- file, deleted with its .tmp and .bak (writeText); { dir = folder, names = { pattern, ... } } is
-- the files in that folder whose names match one of the Lua patterns: only names Vita Home makes,
-- so a file the user put there stays. Never settings, favourites, recent, classes, stats, hidden
-- lists, logs or user art. A module with a cache of its own adds it here when it loads:
-- table.insert(ctx.util.CACHE_FILES, path or { dir =, names = }).
-- A Homebrew title ID as store.lua takes it from the catalogue: exactly nine letters, digits or _
-- (so store/icons/backup.png or store/shots/trip_1.img, which the store never makes, stay).
local TID = string.rep("[%w_]", 9)
local CACHE_FILES = {
  DATA_DIR .. "/apps.txt",                 -- titles and versions from the last scan
  DATA_DIR .. "/store/catalog.tsv",        -- the Homebrew catalogue, parsed
  DATA_DIR .. "/store/catalog.json",       -- the Homebrew catalogue, as downloaded
  DATA_DIR .. "/store/icon_tmp.png",       -- an icon read out of icons.pak
  -- Homebrew icons downloaded one by one (<title ID>.png) and screenshots (<title ID>_<n>.img),
  -- and the .part a download writes first (store.lua: iconFile, shotFile, startDownload)
  { dir = DATA_DIR .. "/store/icons", names = { "^" .. TID .. "%.png$", "^" .. TID .. "%.png%.part$" } },
  { dir = DATA_DIR .. "/store/shots", names = { "^" .. TID .. "_%d+%.img$", "^" .. TID .. "_%d+%.img%.part$" } },
}

-- Images that only menus use are read the first time they are drawn, or while the user is idle
-- (LATER_ASSETS): the home screen comes up sooner.
setmetatable(IMG, { __index = function(t, k)
  local img = loadImage("app0:/assets/" .. k .. ".png")
  if not img then error("missing asset: " .. k .. ".png") end
  rawset(t, k, img)
  return img
end })
local LATER_ASSETS = { "rowsel_s", "modal_s", "toast", "fav", "rowsel_l", "modal_l",
                       "qm_home", "qm_recent", "qm_battery", "qm_settings", "qm_photos", "qm_music",
                       "qm_video", "qm_trophies", "qm_standby", "qm_power", "qm_restart", "qm_exit",
                       "qm_wifi", "qm_wifi_off", "qm_downloads" }

local function roundCorners(img, r)
  if not pngTex[img] then return end
  local w, h = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
  if w < r * 2 or h < r * 2 then return end
  local clear = Color.new(0, 0, 0, 0)
  for cy = 0, r - 1 do
    for cx = 0, r - 1 do
      local dx, dy = r - cx - 0.5, r - cy - 0.5
      local cover = r - math.sqrt(dx * dx + dy * dy) + 0.5
      if cover < 1 then
        local pts = { cx, cy, w - 1 - cx, cy, cx, h - 1 - cy, w - 1 - cx, h - 1 - cy }
        for p = 1, 8, 2 do
          local x, y = pts[p], pts[p + 1]
          if cover <= 0 then
            Graphics.drawPixel(x, y, clear, img)
          else
            local c = Graphics.getPixel(x, y, img)
            Graphics.drawPixel(x, y, Color.new(Color.getR(c), Color.getG(c), Color.getB(c),
              math.floor(Color.getA(c) * cover)), img)
          end
        end
      end
    end
  end
end

-- Rounds a texture's corners in place; only a PNG's (isPngTex): any other is left as it is.
local function prepareIcon(img)
  if img and ROUND_ICONS and pngTex[img] then
    local w = Graphics.getImageWidth(img)
    pcall(roundCorners, img, math.floor(w * 0.18 + 0.5))
  end
  return img
end

-- A true-colour PNG (RGBA, stored deflate blocks: no compression, but no palette either:
-- Graphics.saveImage's PNG drops to 256 colours and loses alpha), made row by row as the pixels
-- are worked out, so making one never reads a texture back (getPixel) and its checksums cost a
-- little each frame: pngWriter(w, h) gives { row = function(s), finish = function() }; row takes
-- each row's w * 4 bytes (r, g, b, a) top to bottom, finish returns the file's bytes (nil when
-- the rows were not all given). For small textures that cost a lot to make (a cover sampled
-- down: titles.lua's cover cache); reading the file back is one plain Graphics.loadImage. Needs
-- Lua 5.3 bitwise operators or the bit library for the CRC: without either pngWriter is nil.
local crc32
do
  -- compiled from a string, so a Lua without the 5.3 operators still loads this file
  local okLoad, maker = pcall(load, [[
    local T = {}
    for n = 0, 255 do
      local c = n
      for _ = 1, 8 do
        if c & 1 == 1 then c = 0xEDB88320 ~ (c >> 1) else c = c >> 1 end
      end
      T[n] = c
    end
    return function(s, c)
      c = (c or 0) ~ 0xFFFFFFFF
      local byte = string.byte
      for i = 1, #s do c = T[(c ~ byte(s, i)) & 0xFF] ~ (c >> 8) end
      return c ~ 0xFFFFFFFF
    end]])
  if okLoad and type(maker) == "function" then
    local ok, fn = pcall(maker)
    if ok and type(fn) == "function" and fn("IEND") == 0xAE426082 then crc32 = fn end
  end
  if not crc32 and bit and bit.bxor then
    local band, bxor, rshift = bit.band, bit.bxor, bit.rshift
    local T = {}
    for n = 0, 255 do
      local c = n
      for _ = 1, 8 do
        if band(c, 1) == 1 then c = bxor(0xEDB88320, rshift(c, 1)) else c = rshift(c, 1) end
      end
      T[n] = c
    end
    local fn = function(s, c)
      c = bxor(c or 0, 0xFFFFFFFF)
      for i = 1, #s do c = bxor(T[band(bxor(c, s:byte(i)), 0xFF)], rshift(c, 8)) end
      return bxor(c, 0xFFFFFFFF) % 4294967296
    end
    if fn("IEND") == 0xAE426082 then crc32 = fn end
  end
end

local function u32be(n)
  n = n % 4294967296
  return string.char(math.floor(n / 16777216) % 256, math.floor(n / 65536) % 256,
                     math.floor(n / 256) % 256, n % 256)
end

local function pngChunk(kind, data)
  return u32be(#data) .. kind .. data .. u32be(crc32(kind .. data))
end

local function pngWriter(w, h)
  if not crc32 then return nil end
  local char, floor, byte = string.char, math.floor, string.byte
  local parts, crc = {}, crc32("IDAT")
  local left = (1 + w * 4) * h -- raw bytes still to come (each row: filter byte 0, then pixels)
  local block, a, b = 0, 1, 0   -- bytes left in this stored block; Adler-32
  local function emit(piece)
    parts[#parts + 1] = piece
    crc = crc32(piece, crc)
  end
  emit("\120\1") -- zlib header: deflate, 32 KB window, no dictionary
  local function raw(piece)
    local pos = 1
    while pos <= #piece do
      if block == 0 then
        block = math.min(65535, left)
        emit(char(left == block and 1 or 0, block % 256, floor(block / 256),
                  (65535 - block) % 256, floor((65535 - block) / 256)))
      end
      local take = math.min(block, #piece - pos + 1)
      local s = piece:sub(pos, pos + take - 1)
      emit(s)
      for i = 1, #s, 5552 do
        for k = i, math.min(i + 5551, #s) do
          a = a + byte(s, k)
          b = b + a
        end
        a, b = a % 65521, b % 65521
      end
      block, left, pos = block - take, left - take, pos + take
    end
  end
  return {
    row = function(pixels) raw("\0" .. pixels) end,
    finish = function()
      if left ~= 0 then return nil end
      emit(u32be(b * 65536 + a))
      local idat = table.concat(parts)
      return PNG_MAGIC .. pngChunk("IHDR", u32be(w) .. u32be(h) .. "\8\6\0\0\0")
        .. u32be(#idat) .. "IDAT" .. idat .. u32be(crc) .. pngChunk("IEND", "")
    end,
  }
end

-- The 4 bytes (r, g, b, a) of a colour as Color.new and getPixel pack it (r in the low byte;
-- a signed 32-bit number on the Vita, so arithmetic, not bit operations).
local function colorBytes(c)
  return string.char(c % 256, math.floor(c / 256) % 256, math.floor(c / 65536) % 256,
                     math.floor(c / 16777216) % 256)
end

local function drawIcon(img, x, y, size, color)
  local iw = Graphics.getImageWidth(img)
  Graphics.drawScaleImage(x, y, img, size / iw, size / iw, color or WHITE)
end

-- IMG entries resetOverrides leaves as they are: textures other modules hold on to. noicon is
-- every title's icon until its own is read (titles.freeIcon and psp.lua tell it apart by
-- identity, and old title tables keep it); index.lua keeps homebrew, rounded, as the Homebrew
-- tile. Custom art for these shows from the next start.
local IMG_HELD = { noicon = true, homebrew = true }
-- IMG entries drawn as icons: index.lua rounds their corners when it reads them at boot, so one
-- read again here is rounded too
local IMG_ROUNDED = { library = true }

-- Rebuild cache: list ux0:data/VitaHome/ui again, and read again each loaded IMG image that is
-- custom art or now has custom art, so art that was added, changed or removed shows at once. The
-- new texture takes the old one's place before the old one is freed, and every module but the
-- IMG_HELD ones reads IMG.<name> each time it draws, so nothing draws a freed texture. An image
-- that will not load again keeps its old texture.
local function resetOverrides()
  uiOverrides = nil
  for k, img in pairs(IMG) do
    local asset = "app0:/assets/" .. k .. ".png"
    if not IMG_HELD[k] and (customTex[img] or assetPath(k .. ".png") ~= asset) then
      local new = loadImage(asset)
      if new then
        if IMG_ROUNDED[k] then prepareIcon(new) end
        IMG[k] = new
        customTex[img] = nil
        pcall(Graphics.freeImage, img)
      end
    end
  end
  -- other modules' custom art is theirs to free: only IMG's is remembered
  local still = {}
  for _, img in pairs(IMG) do still[img] = customTex[img] end
  customTex = still
end


-- This pass has spent 40 ms or more already (index.lua's st.passAt): background work that can wait
-- a frame (a PSP step, the ROM folder check, the idle cover search) starts next frame instead.
local FRAME_BUSY_MS = 40
local function frameBusy()
  local at = ctx.st and ctx.st.passAt
  return at ~= nil and now_ms() - at >= FRAME_BUSY_MS
end

return {
  now_ms = now_ms, rgba = rgba, WHITE = WHITE, BLACK = BLACK, DARK = DARK,
  withAlpha = withAlpha, white = white, clamp = clamp, easeOut = easeOut, easeOutBack = easeOutBack,
  approach = approach, exists = exists, readText = readText, writeText = writeText, log = log,
  fileSize = fileSize, readFull = readFull, recoverFile = recoverFile, copyFile = copyFile,
  clockStamp = clockStamp, daysFromCivil = daysFromCivil, hex = hex,
  FONT_REGULAR = FONT_REGULAR, FONT_BOLD = FONT_BOLD, loadFont = loadFont, F = F,
  frameBusy = frameBusy,
  textWidth = textWidth, text = text, textCentered = textCentered, cleanTitle = cleanTitle,
  fitText = fitText, wrapText = wrapText,
  IMG = IMG, LATER_ASSETS = LATER_ASSETS, loadImage = loadImage, loadBuiltin = loadBuiltin,
  roundCorners = roundCorners, readHead = readHead, imageInfo = imageInfo, isPng = isPng, tooBig = tooBig, adoptImage = adoptImage,
  isPngTex = isPngTex, pngWriter = pngWriter, colorBytes = colorBytes, imageProblem = imageProblem, PNG_MAGIC = PNG_MAGIC,
  MAX_IMAGE_PX = MAX_IMAGE_PX, MAX_IMAGE_BYTES = MAX_IMAGE_BYTES,
  prepareIcon = prepareIcon, drawIcon = drawIcon,
  reducedMotion = reducedMotion, assetPath = assetPath, resetOverrides = resetOverrides,
  CACHE_FILES = CACHE_FILES,
}

end
