-- PSP games through Adrenaline (Settings > PSP games, off by default; off, nothing here runs
-- but the put-back of a borrowed bubble below).
--
-- On, the Games row and the library also list:
--   bubble  an Adrenaline bubble (Adrenaline Bubble Manager): an ordinary ux0:app title whose ID
--           starts with PSPEMU, or with data/boot.bin (320 bytes, "ABB\0", the game's path at
--           0x40) or the older data/boot.inf. It moves from Apps to Games (unless classes.txt
--           keeps it in Apps).
--   iso     <ms>/ISO/*.iso and *.cso (and one folder below ISO, not VIDEO); title, icon and
--           background from PSP_GAME/PARAM.SFO, ICON0.PNG and PIC1.PNG of the ISO9660 image. A
--           .cso is compressed: it gets its file name, no icon and no background.
--   eboot   <ms>/PSP/GAME/<folder>/EBOOT.PBP; title, icon and background from the PBP's
--           PARAM.SFO, ICON0.PNG and PIC1.PNG (PS1 games, CATEGORY ME, too).
-- <ms> is Adrenaline's memory stick: ux0:pspemu, uma0:pspemu or imc0:pspemu (all that exist).
-- A bubble's "ms0:" path is on the one Adrenaline's settings name (canonicalPath).
-- An ISO or EBOOT a bubble points to is left out (that file: the same path on another memory
-- stick is another game): the bubble stands for it.
--
-- What was read is kept in ux0:data/VitaHome/psp/cache.txt, keyed by path and size, so a boot
-- reads no game file that has not changed; icons are copied out beside it as <hash>.png, the game's
-- own background (PIC1.PNG, 480 x 272) as <hash>_pic1.png: background.lua shows it (picPath). Files
-- not in the cache are read during the boot splash (or, when the setting is switched on later,
-- one per frame while the user is idle). Icons are copied, squared and badged a step at a time.
-- The ID each file was given is kept apart, in psp/ids.txt (path -> ID), which Rebuild cache
-- leaves alone: a game keeps its ID, and with it its hidden state, favourite, stats and cover.
-- Only a file known to be gone (its folder listed, the file not in it) or read whole with another
-- DISC_ID gives its ID up: one in a folder that could not be listed, on a memory stick that is not
-- there, or that could not be read keeps it (and is not listed till it is read).
--
-- Item fields (the contract with the other modules):
--   id         "PSP_<DISC_ID>" (made unique; "PSP_<hash of the path>" without a DISC_ID), kept
--              for that path (ids.txt); a bubble keeps its title ID
--   title, version, game = true
--   typeLabel  L.pspType* (Information's Type); refreshed when the language changes
--   platform   "PSP" or "PS1"
--   psp        { kind = "bubble" | "iso" | "eboot", path (the file; a bubble: its target or
--              nil), size, discId, category, cso, iconFile (the extracted ICON0.PNG), bootBin
--              (bubble: has a usable boot.bin) }
-- ISO/EBOOT icons are set here (it.icon: a square texture with a small "PSP" badge drawn on);
-- titles.loadIcon gives them noicon until then. Bubbles keep their system icon, badged here. A
-- title with a cover (titles.hasCover) is left alone: the cover is its icon, unbadged.
--
-- Launching: splash.fireLaunch asks launchTarget(it) which title to start:
--   bubble   the bubble itself.
--   iso/eboot with RetroFlow Adrenaline Launcher (RETROLNCR) installed: its data/boot.bin gets
--            the game's path and RETROLNCR starts (the protocol RetroFlow, MIT, uses).
--   else an Adrenaline bubble is borrowed: psp/borrow.txt records the bubble and fingerprints
--            of the boot.bin about to be written and of the original, its boot.bin is backed up
--            to psp/borrow_boot.bin (both read back), the game's path is written at 0x40 and read
--            back, and the bubble starts. The next start of Vita Home puts the original back (at
--            once, if the launch did not happen: putBackBorrowed), only from a backup that is the
--            original and only over the boot.bin it wrote: one changed since is left alone and
--            the files kept (logged). While any of those files (or a .bak or .tmp of one) is
--            there, no bubble is borrowed (a toast says so) and the backup is never written over.
--   else nil, after opening a dialog: no PSP launcher; Open Adrenaline (pick the game there) or
--            Cancel; without Adrenaline it only explains.
--
-- When a full pass finds no work left, work() stops scanning the items each frame (state.idle)
-- until a tile on screen needs work, a scan, the setting or Rebuild cache; an icon the LRU in
-- titles.lua freed (it.iconEvicted) is made again only when its tile is drawn.
--
-- index.lua calls update() once per frame, every screen (guarded: an error stops the work here
-- and is logged). titles.lua's icon-seen hook (setIconSeen) says which PSP tiles are on screen:
-- their icons first (during the boot splash, the tiles the home screen opens with); a tile only
-- scrolled past gets no file read for its icon until the user stops, the selected one at once.
-- The no-launcher dialog is an overlay that brings its own draw and input (overlays.lua).
-- PIC1.PNG is copied out after the icons on screen: the selected game's once the user has
-- stopped on it for 100 ms (background.lua asks for art at 140 ms), the others one a step while
-- the user is idle. If background.lua had already found no art for that title (the boot splash
-- asks early), it forgets that and is asked again.
--
-- Icons made here are freed through titles.freeIcon (it.pspTex / it.pspOwn: an item's own, or the
-- shared badged no-icon, which only this module frees). Rebuild cache calls reset().
--
-- Exports: join, launchTarget, update, enable, disable, reset, items, drawDialog, dialogInput,
-- parseSfo, bootPath, putBackBorrowed, picPath.

return function(ctx)

local U, st = ctx.util, ctx.st
local L, S = ctx.L, ctx.settings.S
local DATA_DIR, W, H = ctx.DATA_DIR, ctx.W, ctx.H
local exists, readText, writeText, log, now_ms = U.exists, U.readText, U.writeText, U.log, U.now_ms
local white, withAlpha, text, IMG, F = U.white, U.withAlpha, U.text, U.IMG, U.F
local band, bor, lshift, rshift = bit.band, bit.bor, bit.lshift, bit.rshift

local PSP_DIR = DATA_DIR .. "/psp"
local CACHE_FILE = PSP_DIR .. "/cache.txt"
local IDS_FILE = PSP_DIR .. "/ids.txt"
local BORROW_FILE, BORROW_BAK = PSP_DIR .. "/borrow.txt", PSP_DIR .. "/borrow_boot.bin"
local ADRENALINE, LAUNCHER = "PSPEMUCFW", "RETROLNCR"
local ROOTS = { "ux0:pspemu", "uma0:pspemu", "imc0:pspemu" }
local SECTOR = 2048
local BOOT_SIZE, BOOT_PATH_AT, BOOT_PATH_MAX = 320, 0x40, 256
-- PSP icons are 144 x 80: they are copied into a blank square texture this size, loaded from a
-- transparent 144 x 144 PNG (Graphics.createImage makes a render target, too heavy per icon),
-- never from custom art (util.loadBuiltin) and checked for its size before a pixel is written
local CANVAS, CANVAS_FILE = 144, "app0:/assets/psp_canvas.png"
local PNG_MAGIC = "\137PNG\r\n\26\n"
local ICON_MAX, PIC_MAX = 512 * 1024, 1024 * 1024 -- largest ICON0.PNG / PIC1.PNG copied out
local BADGE_WHITE = Color.new(255, 255, 255, 255)

local state = {
  applied = nil,      -- S.psp as last applied to the title lists (nil: not yet)
  cache = nil,        -- path -> entry, as read from CACHE_FILE
  cacheText = nil,    -- CACHE_FILE as last read or written
  notBubble = {},     -- title ID -> appSig: checked and found not to be a bubble
  ids = nil,          -- path -> the ID that ISO/EBOOT was given, as read from IDS_FILE
  idsText = nil,      -- IDS_FILE as last read or written
  idsLocked = false,  -- IDS_FILE is there but could not be read: never written over
  halted = false,     -- an error stopped the background work (halt): till off, Rebuild cache or a restart
  current = nil,      -- the item the background work is on (dropped by halt)
  entries = {},       -- path -> entry: what the cache will hold
  byPath = {},        -- path -> item, kept across scans (and its icon with it)
  items = {},         -- every PSP item in the title lists now
  probe = {},         -- files still to read (found after the boot)
  probed = {},        -- read since, waiting to be added together
  job = nil,          -- the icon being squared
  saves = {},         -- squared icons to save (sqFile): { file, rows, i, png }, one a frame at a time
  noicon = nil,       -- noicon with the badge, shared by items without an icon
  lang = nil,         -- L.pspTypeIso when the labels were set
  dirty = false, savedAt = 0,
  borrowing = nil,    -- a bubble whose boot.bin this run changed for a launch
  msRoot = nil,       -- the root "ms0:" means this scan (adrenalineMs; false: not known)
  frame = 0,          -- update() count; it.pspSeen: the frame a tile last drew the item
  idle = false,       -- the last full pass of work() found nothing to do: till a tile on screen
                      -- needs work, a scan, a probe or the setting changes, work() skips its scans
}

---------------------------------------------------------------- small helpers

local function u16(s, i) local a, b = s:byte(i, i + 1); return (a or 0) + (b or 0) * 256 end
local function u32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return (a or 0) + (b or 0) * 256 + (c or 0) * 65536 + (d or 0) * 16777216
end
local function le32(n)
  return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
end

-- The zero-terminated string at index i.
local function cstr(s, i)
  local z = s:find("\0", i, true)
  return s:sub(i, (z or #s + 1) - 1)
end

-- FNV-1a, 32 bits, as 8 hex digits (16777619 = 2^24 + 403 keeps the product exact).
local function hash(s)
  local h = 0x811C9DC5
  for i = 1, #s do
    h = bit.bxor(h, s:byte(i))
    h = bit.tobit(lshift(h, 24) + h * 403)
  end
  return bit.tohex(h):upper()
end

local function ensureDir()
  if not System.doesDirExist(PSP_DIR) then System.createDirectory(PSP_DIR) end
end

-- An open file for reading, or nil (Lua Player Plus raises when it cannot open one).
local function openRead(path)
  local ok, h = pcall(System.openFile, path, FREAD)
  if ok and type(h) == "number" and h >= 0 then return h end
  return nil
end

local function readAt(h, off, n)
  System.seekFile(h, off, SET)
  return System.readFile(h, n) or ""
end

-- A whole small file (1 to max bytes), or nil and why: "missing", "size" (empty or too big) or
-- "unreadable" (it is there but could not be read, or read short of its size: maybe only this
-- time).
local function readSmall(path, max)
  if not exists(path) then return nil, "missing" end
  local h = openRead(path)
  if not h then return nil, "unreadable" end
  local ok, s = pcall(function()
    local size = System.sizeFile(h)
    if size <= 0 or size > max then return false end
    local got = readAt(h, 0, size)
    return #got == size and got or nil
  end)
  System.closeFile(h)
  if not ok or s == nil then return nil, "unreadable" end
  if s == false then return nil, "size" end
  return s
end

-- Write data at offset into a file that is there (open read/write: nothing else changes).
local function patchFile(path, offset, data)
  local ok, h = pcall(System.openFile, path, FRDWR)
  if not ok or type(h) ~= "number" or h < 0 then return false end
  local wrote = pcall(function()
    System.seekFile(h, offset, SET)
    System.writeFile(h, data, #data)
  end)
  System.closeFile(h)
  return wrote
end

-- The path the way a bubble's boot.bin holds it: "ux0:pspemu/iso/game.iso" (no slash after the
-- device, lower case), as RetroFlow writes it for its launcher.
local function bootPath(path)
  return (path:gsub("\\", "/"):gsub("^(%w+):/+", "%1:"):lower())
end

-- Adrenaline's memory stick (its Memory Stick Location setting), from its settings file
-- ux0:app/PSPEMUCFW/adrenaline.bin as Adrenaline 6.9 and 7 save it: little-endian 32-bit words,
-- the two magic words 0x31483943 0x334F4E33 first, the location at byte 24 (0 to 4: ux0, ur0,
-- imc0, xmc0, uma0, each <device>:pspemu). nil when the file is not there (Adrenaline has not
-- saved its settings) or not in that format.
local MS_ROOTS = { [0] = "ux0:pspemu", "ur0:pspemu", "imc0:pspemu", "xmc0:pspemu", "uma0:pspemu" }
local function adrenalineMs()
  local s = readSmall("ux0:app/" .. ADRENALINE .. "/adrenaline.bin", 4096)
  if not s or #s < 28 or u32(s, 1) ~= 0x31483943 or u32(s, 5) ~= 0x334F4E33 then return nil end
  return MS_ROOTS[u32(s, 25)]
end

-- A file as a bubble's target is compared with the files found: the full path as bootPath writes
-- it. "ms0:" is Adrenaline's memory stick: the one its settings name (read once a scan:
-- state.msRoot); without them, the first of ROOTS that has the file (else the first that exists,
-- else ux0:pspemu), which can be the wrong one when the same path is on two memory sticks.
local function canonicalPath(path)
  local rest = path:gsub("\\", "/"):match("^[mM][sS]0:/*(.*)$")
  if not rest then return bootPath(path) end
  if state.msRoot == nil then state.msRoot = adrenalineMs() or false end
  local pick = state.msRoot or nil
  if not pick then
    for _, root in ipairs(ROOTS) do
      if exists(root .. "/" .. rest) then pick = root; break end
    end
  end
  if not pick then
    for _, root in ipairs(ROOTS) do
      if System.doesDirExist(root) then pick = root; break end
    end
  end
  return bootPath((pick or ROOTS[1]) .. "/" .. rest)
end

-- A path without its memory stick (the part after pspemu/): what an ID made from a path hashes,
-- so a game keeps its ID when the memory stick moves.
local function relOf(path)
  local p = path:lower():gsub("\\", "/")
  return p:match("pspemu/(.*)$") or p:match("^ms0:/*(.*)$") or p
end

---------------------------------------------------------------- PARAM.SFO, ISO9660, PBP

-- PARAM.SFO (PSF): "\0PSF", version, key table offset, data table offset, entry count, then
-- 16-byte entries: key offset (u16), format (u16), length, maximum length, data offset.
local function parseSfo(s)
  if type(s) ~= "string" or #s < 20 or s:sub(1, 4) ~= "\0PSF" then return nil end
  local keys, data, n = u32(s, 9), u32(s, 13), u32(s, 17)
  if n > 512 then return nil end
  local out = {}
  for i = 0, n - 1 do
    local e = 21 + i * 16
    if e + 15 > #s then break end
    local kpos = keys + u16(s, e) + 1
    if kpos > #s then break end
    local key = cstr(s, kpos)
    local fmt, len, dpos = u16(s, e + 2), u32(s, e + 4), data + u32(s, e + 12) + 1
    if fmt == 0x0404 then out[key] = u32(s, dpos)
    else out[key] = cstr(s:sub(dpos, dpos + len - 1), 1) end
  end
  return out
end

-- n bytes at off of the file being read (e: its size): an error when fewer come back than the
-- file holds there (it could not be read: that says nothing about the file).
local function readIn(h, e, off, n)
  local s = readAt(h, off, n)
  if #s < math.min(n, e.size - off) then error(string.format("read short at %.0f", off)) end
  return s
end

-- The entries of one ISO9660 directory: NAME -> { lba, size, dir }.
local function isoDir(h, e, lba, len)
  local d = readIn(h, e, lba * SECTOR, math.min(len, 16 * SECTOR))
  local out, pos = {}, 1
  while pos + 33 <= #d do
    local rl = d:byte(pos)
    if rl == 0 then
      pos = (math.floor((pos - 1) / SECTOR) + 1) * SECTOR + 1 -- records do not cross sectors
    else
      local name = d:sub(pos + 33, pos + 32 + d:byte(pos + 32)):gsub(";%d*$", ""):upper()
      out[name] = { lba = u32(d, pos + 2), size = u32(d, pos + 10), dir = band(d:byte(pos + 25), 2) ~= 0 }
      pos = pos + rl
    end
  end
  return out
end

-- Primary volume descriptor at sector 16; its root directory record at byte 156.
local function probeIso(h, e)
  local pvd = readIn(h, e, 16 * SECTOR, SECTOR)
  if pvd:sub(1, 6) ~= "\1CD001" then return end
  local game = isoDir(h, e, u32(pvd, 159), u32(pvd, 167)).PSP_GAME
  if not (game and game.dir) then return end
  local files = isoDir(h, e, game.lba, game.size)
  local sfo, icon, pic = files["PARAM.SFO"], files["ICON0.PNG"], files["PIC1.PNG"]
  if sfo and sfo.size > 0 and sfo.size <= 65536 then e.sfo = parseSfo(readIn(h, e, sfo.lba * SECTOR, sfo.size)) end
  if icon and icon.size > 0 then e.iconOff, e.iconLen = icon.lba * SECTOR, icon.size end
  if pic and pic.size > 0 then e.picOff, e.picLen = pic.lba * SECTOR, pic.size end
end

-- EBOOT.PBP: "\0PBP", version, then the offsets of PARAM.SFO, ICON0.PNG, ICON1.PMF, PIC0.PNG,
-- PIC1.PNG, SND0.AT3, DATA.PSP and DATA.PSAR (each part ends where the next starts).
local function probePbp(h, e)
  local head = readIn(h, e, 0, 40)
  if #head < 40 or head:sub(1, 4) ~= "\0PBP" then return end
  local o = {}
  for i = 1, 8 do o[i] = u32(head, 5 + i * 4) end
  local function part(i)
    local a, b = o[i], o[i + 1]
    if a >= 40 and b > a and b <= e.size then return a, b - a end
  end
  local a, n = part(1)
  if a and n <= 65536 then e.sfo = parseSfo(readIn(h, e, a, n)) end
  a, n = part(2)
  if a then e.iconOff, e.iconLen = a, n end
  a, n = part(5)
  if a then e.picOff, e.picLen = a, n end
end

-- Read a file's title, IDs and where its icon and PIC1 are (e: kind, path, size, name, cso). A file that
-- cannot be opened, or reads short or with an error (maybe only this time), gives no answer:
-- e.unread says why, and it is not listed until a later read works; meanwhile it keeps the ID it
-- has (ids.txt), which only a file read whole with another DISC_ID, or gone, gives up.
local function probe(e)
  e.title, e.discId, e.version, e.category, e.icon, e.pic = e.name, "", "", "", "none", "none"
  e.unread, e.iconOff, e.iconLen, e.picOff, e.picLen = nil, nil, nil, nil, nil
  if not e.cso then
    local h = openRead(e.path)
    if h then
      local ok, err = pcall(e.kind == "iso" and probeIso or probePbp, h, e)
      if not ok then e.unread = tostring(err) end
      System.closeFile(h)
    else
      e.unread = "cannot be opened"
    end
    if e.unread then
      e.sfo, e.iconOff, e.iconLen, e.picOff, e.picLen = nil, nil, nil, nil, nil
      log("psp: " .. e.path .. " could not be read (" .. e.unread .. "): not listed till it is, its ID kept")
      return
    end
  end
  local sfo = e.sfo
  e.sfo = nil
  if sfo then
    if type(sfo.TITLE) == "string" and sfo.TITLE ~= "" then e.title = sfo.TITLE end
    e.discId = (tostring(sfo.DISC_ID or ""):upper():gsub("[^%w]", ""))
    local ver = sfo.DISC_VERSION or sfo.APP_VER
    e.version = type(ver) == "string" and (ver:gsub("[^%w%.]", "")) or ""
    e.category = type(sfo.CATEGORY) == "string" and (sfo.CATEGORY:gsub("[^%w]", "")) or ""
  end
  if e.iconOff and e.iconLen and e.iconLen > 0 and e.iconLen <= ICON_MAX then e.icon = "" end
  if e.picOff and e.picLen and e.picLen > 0 and e.picLen <= PIC_MAX then e.pic = "" end
  e.title = (U.cleanTitle(e.title):gsub("[\t\r\n]", " "))
  if e.title == "" then e.title = e.name end
end

---------------------------------------------------------------- the cache

-- One line per file: kind, size, id, icon (""= not copied yet, "png", "none"), icon offset,
-- icon length, disc ID, category, version, path, title, then the same three for PIC1.PNG (pic,
-- offset, length; an older line has 11 fields, and that file is read again).
-- "-<tab>ID<tab>SIG": a title that is no
-- bubble, as long as its title, version and data/boot.bin hash to SIG (appSig; a line without one
-- is checked again).
local function encode(e)
  return table.concat({ e.kind, string.format("%.0f", e.size), e.id or "", e.icon,
    string.format("%.0f", e.iconOff or 0), string.format("%.0f", e.iconLen or 0),
    e.discId, e.category, e.version, e.path, e.title,
    e.pic, string.format("%.0f", e.picOff or 0), string.format("%.0f", e.picLen or 0) }, "\t")
end

local function decode(line)
  local f = {}
  for v in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
  if #f ~= 14 or (f[1] ~= "iso" and f[1] ~= "eboot") then return nil end
  local size, off, len, poff, plen = tonumber(f[2]), tonumber(f[5]), tonumber(f[6]), tonumber(f[13]), tonumber(f[14])
  if not (size and off and len and poff and plen) or f[10] == "" then return nil end
  local icon = (f[4] == "png" or f[4] == "none") and f[4] or ""
  local pic = (f[12] == "png" or f[12] == "none") and f[12] or ""
  return { kind = f[1], size = size, id = f[3] ~= "" and f[3] or nil, icon = icon, iconOff = off,
           iconLen = len, discId = f[7], category = f[8], version = f[9], path = f[10], title = f[11],
           pic = pic, picOff = poff, picLen = plen, cso = f[10]:lower():match("%.cso$") ~= nil }
end

local function fileKey(e) return PSP_DIR .. "/" .. hash(e.path:lower() .. "|" .. string.format("%.0f", e.size)) end
local function iconFile(e) return fileKey(e) .. ".png" end
local function picFile(e) return fileKey(e) .. "_pic1.png" end
-- The squared, badged icon (before its corners are rounded), saved once (sqIcon): a version in the
-- name, raised when the canvas, its bands or the badge are drawn differently.
local SQ_VERSION = "v1"
local function sqFile(e, label) return fileKey(e) .. "_sq_" .. SQ_VERSION .. "_" .. label .. ".png" end
local SQ_LABELS = { "PSP", "PS1" }
local SAVES_MAX = 4 -- squared icons waiting to be saved, at most

-- psp/ids.txt, "<ID><tab><path>" a line: the ID each ISO and EBOOT was given. It is not a cache
-- (Rebuild cache keeps it): read again, files would sort differently (a copy found later can sort
-- first) and the IDs, and what goes by them, would move to other games.
local function loadIds()
  if state.ids then return end
  state.ids = {}
  if U.recoverFile(IDS_FILE) then log("recovered psp/ids.txt from its .bak") end
  local s, why = readSmall(IDS_FILE, 4 * 1024 * 1024)
  if why == "unreadable" or (why == "size" and (U.fileSize(IDS_FILE) or 0) > 0) then
    state.idsLocked = true
    log("psp: psp/ids.txt cannot be read; it is not written this run")
  end
  state.idsText = s or ""
  for line in (s or ""):gmatch("[^\r\n]+") do
    local id, path = line:match("^(PSP_[%w_]+)\t(.+)$")
    if id then state.ids[path] = id end
  end
end

local function saveIds()
  if not state.ids or state.idsLocked then return end
  local lines = {}
  for path, id in pairs(state.ids) do lines[#lines + 1] = id .. "\t" .. path end
  table.sort(lines)
  local s = #lines > 0 and table.concat(lines, "\n") .. "\n" or ""
  if s == state.idsText then return end
  ensureDir()
  local ok, err = pcall(writeText, IDS_FILE, s)
  if ok then state.idsText = s else log("psp: ids: " .. tostring(err)) end
end

local function loadCache()
  if state.cache then return end
  loadIds()
  state.cache = {}
  if U.recoverFile(CACHE_FILE) then log("recovered psp/cache.txt from its .bak") end
  local s = readText(CACHE_FILE)
  state.cacheText = s
  local owner = {}
  for path, id in pairs(state.ids) do owner[id] = path end
  for line in (s or ""):gmatch("[^\r\n]+") do
    local id, sig = line:match("^%-\t([%w_]+)\t?(%x*)$")
    if id then state.notBubble[id] = sig
    else
      local e = decode(line)
      if e then
        state.cache[e.path] = e
        -- a cache from before ids.txt: its IDs go there
        if e.id and not state.ids[e.path] and not owner[e.id] then
          state.ids[e.path], owner[e.id], state.dirty = e.id, e.path, true
        end
      end
    end
  end
end

local function saveCache()
  saveIds()
  local lines = {}
  for _, e in pairs(state.entries) do lines[#lines + 1] = encode(e) end
  for id, sig in pairs(state.notBubble) do lines[#lines + 1] = "-\t" .. id .. "\t" .. sig end
  table.sort(lines)
  local s = table.concat(lines, "\n") .. "\n"
  state.dirty, state.savedAt = false, now_ms()
  if s == state.cacheText then return end
  ensureDir()
  local ok, err = pcall(writeText, CACHE_FILE, s)
  if ok then state.cacheText = s else log("psp: cache: " .. tostring(err)) end
end

---------------------------------------------------------------- finding PSP games

-- What "not a bubble" is remembered with: the title and version the scan gave and what
-- data/boot.bin was ("missing", "size", or "other": not a bubble's), so an app that changes
-- (replaced by a bubble with the same ID, updated) is looked at again.
local function appSig(it, boot)
  return hash((it.realTitle or it.title or "") .. "\0" .. (it.version or "") .. "\0" .. boot)
end

-- A title that is an Adrenaline bubble: { bootBin, target } (nil when it is none). data/boot.bin,
-- which Adrenaline Bubble Manager writes into every bubble it makes, is looked at on every scan
-- (one look when it is not there): an app replaced by such a bubble is found whatever its title
-- and version say, also on a quick return, whose titles and versions come from apps.txt. What is
-- remembered (appSig) only spares the look for the older data/boot.inf, so a bubble with a
-- boot.inf alone that took an app's place with the same title and version is found after Rebuild
-- cache. A boot.bin that is there but could not be read (or read short) is no answer: nothing is
-- remembered, the next scan looks.
local function bubbleInfo(it)
  local id = it.id
  if id == ADRENALINE or id == LAUNCHER then return nil end
  local dir = "ux0:app/" .. id .. "/data/"
  local boot, why = readSmall(dir .. "boot.bin", 4096)
  if boot and #boot >= BOOT_SIZE and boot:sub(1, 4) == "ABB\0" then
    local target = cstr(boot, BOOT_PATH_AT + 1)
    return { bootBin = true, target = target ~= "" and target or nil }
  end
  if id:match("^PSPEMU") then return { bootBin = false } end
  local sig = why ~= "unreadable" and appSig(it, why or "other")
  if sig and state.notBubble[id] == sig then return nil end
  if exists(dir .. "boot.inf") then return { bootBin = false } end
  if not sig then
    log("psp: " .. dir .. "boot.bin could not be read (looked at again next time)")
    return nil
  end
  state.notBubble[id], state.dirty = sig, true
  return nil
end

local function labelFor(it)
  local p = it.psp
  if p.kind == "bubble" then return L.pspTypeBubble end
  if p.category == "ME" then return L.pspTypePs1 end
  if p.cso then return L.pspTypeCso end
  return p.kind == "iso" and L.pspTypeIso or L.pspTypeEboot
end

local function refreshLabels()
  state.lang = L.pspTypeIso
  for _, it in ipairs(state.items) do it.typeLabel = labelFor(it) end
end

-- Bubbles in the title lists (hidden: the hidden titles, or nil): tagged, and moved from apps to
-- games (a hidden one only becomes a game: it stays in the hidden list). Returns their targets.
local function findBubbles(games, apps, hidden)
  local targets, seen = {}, {}
  state.msRoot = nil -- Adrenaline's settings are read again (when a bubble says ms0:)
  for _, list in ipairs({ games, apps, hidden or {} }) do
    for i = #list, 1, -1 do
      local it = list[i]
      seen[it.id] = true
      local b = not it.psp and bubbleInfo(it)
      if b then
        it.psp = { kind = "bubble", path = b.target, bootBin = b.bootBin }
        it.platform = "PSP"
        it.typeLabel = labelFor(it)
        if b.target then targets[canonicalPath(b.target)] = true end
        if not it.game and ctx.titles.getClass(it.id) ~= "apps" then
          it.game, it.pspMoved = true, true
          if list == apps then
            table.remove(apps, i)
            games[#games + 1] = it
          end
        end
        state.items[#state.items + 1] = it
      end
    end
  end
  for id in pairs(state.notBubble) do -- forget titles no longer installed
    if not seen[id] then state.notBubble[id], state.dirty = nil, true end
  end
  return targets
end

-- A folder's entries: {} when it is not there, nil when it is there but could not be listed
-- (Lua Player Plus gives nil, or it raises): what is in it is not known this time.
local function listDir(path)
  local ok, list = pcall(System.listDirectory, path)
  if ok and type(list) == "table" then return list end
  if System.doesDirExist(path) then return nil end
  return {}
end

local function fileEntry(kind, path, size, name)
  return { kind = kind, path = path, size = size or 0, name = name, cso = path:lower():match("%.cso$") ~= nil }
end

-- Every ISO, CSO and EBOOT.PBP on Adrenaline's memory stick(s), sorted by path; and the folders
-- whose files are not known this time (lower case, "/" after): a memory stick that is not there,
-- a folder that could not be listed. A file in one is not gone: it keeps its ID.
local function listFiles()
  local found, unknown = {}, {}
  local function listDir2(dir)
    local list = listDir(dir)
    if list then return list end
    unknown[#unknown + 1] = dir:lower() .. "/"
    log("psp: " .. dir .. " could not be listed; the games in it keep their IDs")
    return {}
  end
  for _, root in ipairs(ROOTS) do
    if not System.doesDirExist(root) then
      unknown[#unknown + 1] = root:lower() .. "/"
    else
      local function isos(dir, depth)
        for _, f in pairs(listDir2(dir)) do
          local name = type(f) == "table" and f.name
          if name and not name:find("[\t\r\n]") and name:sub(1, 1) ~= "." then
            local low = name:lower()
            if f.directory then
              if depth == 0 and low ~= "video" then isos(dir .. "/" .. name, 1) end
            elseif low:match("%.[ic]so$") then
              found[#found + 1] = fileEntry("iso", dir .. "/" .. name, f.size, (name:gsub("%.[^%.]+$", "")))
            end
          end
        end
      end
      isos(root .. "/ISO", 0)
      local gameDir = root .. "/PSP/GAME"
      for _, d in pairs(listDir2(gameDir)) do
        local name = type(d) == "table" and d.directory and d.name
        if name and not name:find("[\t\r\n]") and name:sub(1, 1) ~= "." and name:upper() ~= "UPDATE" then
          for _, f in pairs(listDir2(gameDir .. "/" .. name)) do
            if type(f) == "table" and not f.directory and f.name and f.name:upper() == "EBOOT.PBP" then
              found[#found + 1] = fileEntry("eboot", gameDir .. "/" .. name .. "/" .. f.name, f.size, name)
            end
          end
        end
      end
    end
  end
  table.sort(found, function(a, b) return a.path:lower() < b.path:lower() end)
  return found, unknown
end

-- The item for a file's entry (the same table as before for the same path and size).
local function itemFor(e)
  local it = state.byPath[e.path]
  if not it or it.psp.size ~= e.size then
    if it then ctx.titles.freeIcon(it, nil) end -- the file changed: a new item, a new icon
    it = { psp = {} }
    state.byPath[e.path] = it
  end
  it.id, it.title, it.version, it.game = e.id, e.title, e.version, true
  it.platform = e.category == "ME" and "PS1" or "PSP"
  local p = it.psp
  p.kind, p.path, p.size, p.discId, p.category, p.cso = e.kind, e.path, e.size, e.discId, e.category, e.cso
  p.entry, p.iconFile = e, e.icon == "png" and iconFile(e) or nil
  it.typeLabel = labelFor(it)
  return it
end

-- The ID a file is given: PSP_<DISC_ID> (PSP_<hash of the path> without one), with _2, _3...
local function baseId(e) return "PSP_" .. (e.discId ~= "" and e.discId or hash(relOf(e.path))) end

local function ofBase(id, base)
  return id == base or (id:sub(1, #base + 1) == base .. "_" and id:sub(#base + 2):match("^%d+$") ~= nil)
end

-- IDs for entries (in path order). A file keeps the ID it was given (ids.txt; before there was
-- one, the cache) while that is free and still made from its DISC_ID (another game put at that
-- path gets one of its own); else it gets its base ID, with _2, _3... when that is taken by a
-- title or kept in ids.txt for another file. ids.txt follows.
local function assignIds(list, used)
  local ids, owner, keep = state.ids, {}, {}
  for path, id in pairs(ids) do owner[id] = path end
  for _, e in ipairs(list) do
    local id = ids[e.path] or e.id
    if id and not used[id] and (owner[id] or e.path) == e.path and ofBase(id, baseId(e)) then
      used[id], keep[e] = true, true
      if e.id ~= id then e.id, state.dirty = id, true end
    end
  end
  for _, e in ipairs(list) do
    if not keep[e] then
      local base = baseId(e)
      local id, n = base, 1
      while used[id] or (owner[id] or e.path) ~= e.path do n = n + 1; id = base .. "_" .. n end
      used[id], e.id, state.dirty = true, id, true
    end
    if ids[e.path] ~= e.id then ids[e.path], state.dirty = e.id, true end
  end
end

-- The IDs taken: shown titles and hidden ones (a hidden PSP game keeps its ID).
local function usedIds(games, apps, hidden)
  local used = {}
  for _, list in ipairs({ games, apps, hidden or {} }) do
    for _, it in ipairs(list) do used[it.id] = it end
  end
  return used
end

-- An entry from the cache if the file is the same (path and size); an icon or PIC1 copied before
-- the cache was saved counts.
local function cached(f)
  local e = state.cache[f.path]
  if not e or e.size ~= f.size or e.kind ~= f.kind then return nil end
  if e.icon == "" and exists(iconFile(e)) then e.icon = "png"; state.dirty = true end
  if e.pic == "" and exists(picFile(e)) then e.pic = "png"; state.dirty = true end
  return e
end

-- Add the PSP games to the title lists (scanApps calls this with its own lists, before it sorts
-- them and takes the hidden titles out; enable() with the current ones and the hidden titles, then
-- titles.peelHidden). tick: the splash's progress callback, or nil.
local function joinFiles(games, apps, tick, hidden)
  local t0 = now_ms()
  loadCache()
  state.items, state.entries, state.probe, state.probed = {}, {}, {}, {}
  state.idle = false
  local targets = findBubbles(games, apps, hidden)
  local sync = st.screen == "splash"
  local list, nRead, nLeftOut = {}, 0, 0
  local files, unknown = listFiles()
  local found = {}
  for _, f in ipairs(files) do found[f.path] = true end
  for path in pairs(state.ids) do -- the IDs of files that are gone (from a folder listed now)
    local keep = found[path]
    for _, dir in ipairs(unknown) do keep = keep or path:lower():sub(1, #dir) == dir end
    if not keep then state.ids[path], state.dirty = nil, true end
  end
  for _, f in ipairs(files) do
    local e = cached(f)
    if targets[bootPath(f.path)] then
      nLeftOut = nLeftOut + 1
      if e then state.entries[f.path] = e end
    elseif e then
      list[#list + 1] = e
    elseif sync then
      probe(f)
      nRead = nRead + 1
      if f.unread then
        state.probe[#state.probe + 1] = f -- read once more after the boot
      else
        list[#list + 1] = f
        state.dirty = true
      end
      if tick then tick() end
    else
      state.probe[#state.probe + 1] = f
    end
  end
  assignIds(list, usedIds(games, apps, hidden))
  for _, e in ipairs(list) do
    state.entries[e.path] = e
    local it = itemFor(e)
    games[#games + 1] = it
    state.items[#state.items + 1] = it
  end
  -- the icons and PIC1s of files that are gone or changed (a changed file's have new names), and
  -- the items of files that are gone
  for path, e in pairs(state.cache) do
    local now = state.entries[path]
    if not (now and fileKey(now) == fileKey(e)) then
      if e.icon == "png" then pcall(System.deleteFile, iconFile(e)) end
      if e.pic == "png" then pcall(System.deleteFile, picFile(e)) end
      for _, lb in ipairs(SQ_LABELS) do
        local f = sqFile(e, lb)
        if exists(f) then pcall(System.deleteFile, f) end
      end
    end
  end
  for path in pairs(state.byPath) do
    if not state.entries[path] then state.byPath[path] = nil end
  end
  state.cache = state.entries -- what a later scan compares with (probeOne adds to it)
  refreshLabels()
  if state.dirty or state.cacheText == nil then saveCache() end
  log(string.format("psp: %d bubbles, %d games (%d read, %d hidden, %d to read) in %d ms",
    #state.items - #list, #list, nRead, nLeftOut, #state.probe, now_ms() - t0))
end

-- The icon being squared, given up (an error, the setting went off, Rebuild cache): the textures
-- the job still holds go, once each. The job holds a texture from the moment it is made until it
-- is freed or handed to the item (setIcon); its field is cleared right then, so this is safe at
-- any point of the job.
local function cancelJob()
  local j = state.job
  state.job = nil
  if not j then return end
  local src, dst = j.src, j.dst
  j.src, j.dst = nil, nil
  if src then pcall(Graphics.freeImage, src) end
  if dst then pcall(Graphics.freeImage, dst) end
end

-- An error in the work here is logged and stops it (state.halted) until Vita Home starts again,
-- the setting is switched off or Rebuild cache: the job and the item it was for are dropped. The
-- titles found so far stay listed.
local function halt(err)
  if not state.halted then log("psp: stopped after an error: " .. tostring(err)) end
  state.halted = true
  local it = state.current
  state.current = nil
  cancelJob()
  state.saves = {}
  if it then it.pspIconDone, it.pspBadged = true, it.icon end
end

local function join(games, apps, tick, hidden)
  state.applied = S.psp
  if not S.psp then return end
  local ok, err = pcall(joinFiles, games, apps, tick, hidden)
  if not ok then halt(err) end
end

-- Files found after the boot: read one, and when all are read add them to the lists together. One
-- that cannot be read is left for the next scan (it keeps its ID).
local function probeOne()
  local f = table.remove(state.probe, 1)
  probe(f)
  if not f.unread then
    state.probed[#state.probed + 1] = f
    state.entries[f.path] = f
    state.dirty = true
  end
  if #state.probe > 0 then return end
  local list = state.probed
  state.probed = {}
  if #list == 0 then return end
  local titles = ctx.titles
  assignIds(list, usedIds(st.allGames, st.allApps, titles.hiddenItems()))
  for _, e in ipairs(list) do
    local it = itemFor(e)
    st.allGames[#st.allGames + 1] = it
    state.items[#state.items + 1] = it
  end
  titles.peelHidden(st.allGames, st.allApps)
  table.sort(st.allGames, titles.byRecent)
  titles.listsChanged()
  log(string.format("psp: %d games read and added", #list))
end

---------------------------------------------------------------- icons

-- Colour values are A8B8G8R8 (R in the low byte); bit ops keep them 32-bit.
local function rgbOf(c) return band(c, 255), band(rshift(c, 8), 255), band(rshift(c, 16), 255) end

-- The colour (r, g, b) at opacity k (0..1) laid over pixel c (straight alpha).
local function blend(c, r, g, b, k)
  local a = rshift(c, 24) / 255
  local oa = k + a * (1 - k)
  if oa <= 0 then return 0 end
  local cr, cg, cb = rgbOf(c)
  local d = a * (1 - k)
  return bor(math.floor((r * k + cr * d) / oa + 0.5), lshift(math.floor((g * k + cg * d) / oa + 0.5), 8),
    lshift(math.floor((b * k + cb * d) / oa + 0.5), 16), lshift(math.floor(oa * 255 + 0.5), 24))
end

-- Pixel c (straight alpha) laid over the opaque colour m: opaque.
local function over(c, m)
  local a = rshift(c, 24) / 255
  local cr, cg, cb = rgbOf(c)
  return bor(math.floor(cr * a + m[1] * (1 - a) + 0.5), lshift(math.floor(cg * a + m[2] * (1 - a) + 0.5), 8),
    lshift(math.floor(cb * a + m[3] * (1 - a) + 0.5), 16), lshift(255, 24))
end

-- 3 x 5 letters for the badge; each row a 3-bit mask, 4 = the left column.
local GLYPHS = {
  P = { 7, 5, 7, 4, 4 }, S = { 7, 4, 7, 1, 7 }, ["1"] = { 2, 6, 2, 2, 7 },
}

-- A dark pill with "PSP" (or "PS1") in white, drawn into a square texture: centred near the
-- bottom, or centred in the band from y0 when the caller gives one.
local function badgeUnit(size) return math.max(1, math.floor(size * 0.35 / 17 + 0.5)) end -- ~35 % wide

-- Nothing is drawn when the pill would not fit inside the texture (a small or odd image).
local function drawBadge(img, size, label, y0)
  -- (a JPEG under a .png name: its pixels must never be read or written, the Vita crashes)
  if not U.isPngTex(img) then return end
  local u = badgeUnit(size)
  local pw, ph = 17 * u, 9 * u
  local x0 = math.floor((size - pw) / 2)
  y0 = y0 or (size - ph - math.floor(size * 0.07 + 0.5))
  if x0 < 0 or y0 < 0 or x0 + pw > Graphics.getImageWidth(img) or y0 + ph > Graphics.getImageHeight(img) then return end
  local bx, by = x0, y0 -- (returned: the rectangle drawn in)
  local r = ph / 2
  for y = 0, ph - 1 do
    local dy = y + 0.5 - r
    for x = 0, pw - 1 do
      local cx = x + 0.5
      if cx < r then cx = r elseif cx > pw - r then cx = pw - r end
      local dx = x + 0.5 - cx
      local cover = r - math.sqrt(dx * dx + dy * dy) + 0.5
      if cover > 0 then
        local px, py = x0 + x, y0 + y
        Graphics.drawPixel(px, py, blend(Graphics.getPixel(px, py, img), 14, 16, 22, 0.8 * math.min(cover, 1)), img)
      end
    end
  end
  local tx = x0 + 3 * u
  for i = 1, #label do
    local g = GLYPHS[label:sub(i, i)]
    if g then
      for gy = 1, 5 do
        for gx = 0, 2 do
          if band(g[gy], rshift(4, gx)) ~= 0 then
            for yy = 0, u - 1 do
              for xx = 0, u - 1 do
                Graphics.drawPixel(tx + gx * u + xx, y0 + 2 * u + (gy - 1) * u + yy, BADGE_WHITE, img)
              end
            end
          end
        end
      end
    end
    tx = tx + 4 * u
  end
  return bx, by, pw, ph
end

-- The item's icon from now on (own: made for it alone, freed with it; else the shared no-icon).
-- Whatever it showed before is freed through titles.freeIcon (never noicon or the shared one).
local function setIcon(it, tex, own)
  if it.icon ~= tex then ctx.titles.freeIcon(it, nil) end
  it.icon, it.pspTex, it.pspOwn, it.pspIconDone = tex, tex, own, true
  if own then ctx.titles.noteIcon(it) end -- counted under titles.lua's icon cap
end

-- Give an item its icon back to titles.lua (the setting went off): an ISO/EBOOT's goes, a bubble
-- whose system icon got the badge drawn in reads a clean one again.
local function dropIcon(it)
  if not (it.psp and it.psp.kind == "bubble") or it.pspBadged then ctx.titles.freeIcon(it, nil) end
  it.pspTex, it.pspOwn, it.pspIconDone, it.pspBadged = nil, nil, nil, nil
end

local function freeNoIcon()
  if state.noicon and state.noicon ~= IMG.noicon then pcall(Graphics.freeImage, state.noicon) end
  state.noicon = nil
end

-- noicon.png with the badge, shared by PSP items without an icon: custom art when it is square
-- (32 px or more, what the badge is drawn into), else the built-in picture; IMG.noicon, unbadged,
-- if neither loads. Each image is held (state.noicon: freeNoIcon frees it) from the moment it is
-- loaded, before anything is asked of it, so an error while it is looked at or badged leaves
-- nothing behind; one that is not square is let go and freed.
local function sharedNoIcon()
  if state.noicon then return state.noicon end
  local file = "app0:/assets/noicon.png"
  for _, loader in ipairs({ U.loadImage, U.loadBuiltin }) do
    state.noicon = loader(file)
    local img = state.noicon
    if img then
      local w = Graphics.getImageWidth(img)
      if w >= 32 and w == Graphics.getImageHeight(img) and U.isPngTex(img) then
        drawBadge(img, w, "PSP")
        U.prepareIcon(img)
        return img
      end
      state.noicon = nil
      pcall(Graphics.freeImage, img)
    end
  end
  state.noicon = IMG.noicon
  return state.noicon
end

-- The blank 144 x 144 canvas a PSP icon is squared into, as the job's j.dst: always the built-in
-- file (custom art in ui/ is not used for it), and none unless it is exactly that size. It is the
-- job's from the moment it is loaded, so an error while its size is read frees it (cancelJob).
local function loadCanvas(j)
  j.dst = U.loadBuiltin(CANVAS_FILE)
  local img = j.dst
  if img and Graphics.getImageWidth(img) == CANVAS and Graphics.getImageHeight(img) == CANVAS then return end
  j.dst = nil
  if img then pcall(Graphics.freeImage, img) end
  log("psp: " .. CANVAS_FILE .. " is missing or not " .. CANVAS .. " px square")
end

-- The average colour of one row (the band above or below the icon continues it).
local function avgRow(img, y, w)
  local r, g, b, n = 0, 0, 0, 0
  for x = 0, w - 1, 3 do
    local c = Graphics.getPixel(x, y, img)
    if rshift(c, 24) > 32 then
      local cr, cg, cb = rgbOf(c)
      r, g, b, n = r + cr, g + cg, b + cb, n + 1
    end
  end
  if n == 0 then return { 38, 42, 54 } end
  return { r / n, g / n, b / n }
end

-- One pixel's 4 bytes (r, g, b, 255) of colour c at k (0..1) of its brightness.
local function shade(c, k)
  return string.char(math.floor(c[1] * k), math.floor(c[2] * k), math.floor(c[3] * k), 255)
end

-- A pixel's 4 bytes (r, g, b, a) as getPixel gives it (A8B8G8R8).
local function pixelBytes(c)
  return string.char(band(c, 255), band(rshift(c, 8), 255), band(rshift(c, 16), 255), rshift(c, 24))
end

local function badgeLabel(it) return it.platform == "PS1" and "PS1" or "PSP" end

-- Copy the item's extracted ICON0.PNG: a square one is badged as it is; a 144 x 80 one goes into
-- the middle of a square canvas, the bands above and below in the colour of its edge rows. The
-- job is registered (state.job) before anything is loaded, and each texture goes into it as it
-- is loaded, so an error from then on frees what it holds (cancelJob); a texture handed to the
-- item leaves the job at once.
local function startIcon(it)
  local e = it.psp.entry
  local j = { it = it, y = 0 }
  state.job = j
  j.src = U.loadImage(iconFile(e))
  local src = j.src
  if not src then
    state.job = nil
    e.icon, state.dirty = "none", true
    return
  end
  if not U.isPngTex(src) then
    -- not a PNG (a JPEG under the name): used as it is, never sampled or badged (pixel reads of a
    -- JPEG texture crash the Vita)
    setIcon(it, src, true)
    j.src, state.job = nil, nil
    return
  end
  local w, h = Graphics.getImageWidth(src), Graphics.getImageHeight(src)
  if w ~= h and w <= CANVAS and h <= CANVAS then loadCanvas(j) end
  if j.dst and U.pngWriter then j.rows = {} end
  if not j.dst then
    if w == h then drawBadge(src, w, badgeLabel(it)) end
    U.prepareIcon(src)
    setIcon(it, src, true)
    j.src, state.job = nil, nil -- the item's now
    return
  end
  local top, bottom = avgRow(src, 0, w), avgRow(src, h - 1, w)
  j.w, j.h, j.ox, j.oy = w, h, math.floor((CANVAS - w) / 2), math.floor((CANVAS - h) / 2)
  j.top, j.bottom = top, bottom
  j.mid = { (top[1] + bottom[1]) / 2, (top[2] + bottom[2]) / 2, (top[3] + bottom[3]) / 2 }
end

-- Some rows of the canvas (about 5 ms); true when the icon is done.
local function stepJob(j, t0)
  local rows = 0
  local getPixel, concat = Graphics.getPixel, table.concat
  -- each row made as its bytes and written in one go (kept in j.rows for sqFile)
  while j.y < CANVAS do
    local y = j.y
    local iy = y - j.oy
    local row
    if iy < 0 then
      row = shade(j.top, 1 - 0.45 * (-iy / j.oy)):rep(CANVAS)
    elseif iy >= j.h then
      row = shade(j.bottom, 1 - 0.45 * ((iy - j.h + 1) / (CANVAS - j.oy - j.h))):rep(CANVAS)
    else
      local m = j.mid
      local pad = j.pad
      if not pad then pad = shade(m, 0.7); j.pad = pad end
      local parts, n = {}, 0
      if j.ox > 0 then n = 1; parts[1] = pad:rep(j.ox) end
      for x = 0, j.w - 1 do
        local c = getPixel(x, iy, j.src)
        if rshift(c, 24) ~= 255 then c = over(c, m) end
        n = n + 1
        parts[n] = pixelBytes(c)
      end
      local right = CANVAS - j.ox - j.w
      if right > 0 then parts[n + 1] = pad:rep(right) end
      row = concat(parts)
    end
    Graphics.overloadImage(j.dst, y * CANVAS * 4, CANVAS * 4, row)
    if j.rows then j.rows[y + 1] = row end
    j.y = y + 1
    rows = rows + 1
    if j.y < CANVAS and (rows >= 24 or now_ms() - t0 >= 5) then return false end
  end
  local src = j.src
  j.src = nil -- freed: no longer the job's (an error below frees the canvas alone)
  pcall(Graphics.freeImage, src)
  local below = CANVAS - j.oy - j.h
  local ph = 9 * badgeUnit(CANVAS)
  local label = badgeLabel(j.it)
  local bx, by, bw, bh = drawBadge(j.dst, CANVAS, label, below >= ph + 2 and j.oy + j.h + math.floor((below - ph) / 2) or nil)
  local rows = j.rows
  if rows and bx then
    -- the badge's pixels into the kept rows, read back before the corners are rounded
    local getPixel = Graphics.getPixel
    for y = by, by + bh - 1 do
      local parts = {}
      for x = bx, bx + bw - 1 do parts[#parts + 1] = pixelBytes(getPixel(x, y, j.dst)) end
      local r = rows[y + 1]
      rows[y + 1] = r:sub(1, bx * 4) .. table.concat(parts) .. r:sub((bx + bw) * 4 + 1)
    end
  end
  U.prepareIcon(j.dst)
  setIcon(j.it, j.dst, true)
  j.dst = nil -- the item's now
  -- a few at a time (~85 KB of rows each): one not queued is made again, and saved, next start
  local e = j.it.psp.entry
  local file = e and sqFile(e, label)
  local queued = false
  for _, sv in ipairs(state.saves) do if sv.file == file then queued = true end end
  if rows and #rows == CANVAS and file and not queued and #state.saves < SAVES_MAX then
    state.saves[#state.saves + 1] = { file = file, path = e.path, label = label, rows = rows, i = 1, id = j.it.id }
  end
  j.rows = nil
  return true
end

-- A squared icon saved before (sqFile) for the item: loaded, rounded and given it, in one step
-- (~40 ms on the Vita, against ~190 ms over two long steps to make it again). false: none.
local function loadSquare(it, e)
  local f = sqFile(e, badgeLabel(it))
  if not exists(f) then return false end
  local img = U.loadImage(f)
  if img and U.isPngTex(img) and Graphics.getImageWidth(img) == CANVAS and Graphics.getImageHeight(img) == CANVAS then
    U.prepareIcon(img)
    setIcon(it, img, true)
    return true
  end
  if img then pcall(Graphics.freeImage, img) end
  pcall(System.deleteFile, f)
  return false
end

-- Some of the first save's rows into its PNG (about 5 ms), or the file written. Its errors are
-- its own: logged, the save dropped, nothing else stops.
local function saveStep()
  local sv = state.saves[1]
  local ok, err = pcall(function()
    if not sv.png then
      sv.png = U.pngWriter and U.pngWriter(CANVAS, CANVAS)
      if not sv.png then error("no PNG writer", 0) end
      sv.t0, sv.ms = now_ms(), 0
    end
    local t0 = now_ms()
    while sv.i <= CANVAS do
      sv.png.row(sv.rows[sv.i])
      sv.rows[sv.i] = nil
      sv.i = sv.i + 1
      if sv.i <= CANVAS and now_ms() - t0 >= 5 then sv.ms = sv.ms + (now_ms() - t0); return end
    end
    table.remove(state.saves, 1)
    -- its game still listed with the same file (not taken out or changed by a scan meanwhile)
    local e = state.entries[sv.path]
    if not (e and sqFile(e, sv.label) == sv.file) then
      log("psp: " .. sv.id .. "'s squared icon not saved: its file changed")
      return
    end
    local data = sv.png.finish()
    if not data then error("rows missing", 0) end
    U.writeText(sv.file, data)
    log(string.format("psp: %s squared icon saved (%d ms of work)", sv.id, sv.ms + now_ms() - t0))
  end)
  if not ok then
    if state.saves[1] == sv then table.remove(state.saves, 1) end
    log("psp: saving " .. sv.id .. "'s squared icon: " .. tostring(err))
    pcall(System.deleteFile, sv.file)
  end
end

-- Copy len bytes at off of a game file out to file, if they are a PNG; true when copied.
local function copyOut(e, off, len, file, what)
  local data
  local h = openRead(e.path)
  if h then
    local ok, s = pcall(readAt, h, off, len)
    System.closeFile(h)
    data = ok and s or nil
  end
  state.dirty = true
  if not (data and #data == len and data:sub(1, 8) == PNG_MAGIC) then return false end
  ensureDir()
  local ok, err = pcall(writeText, file, data)
  if not ok then log("psp: " .. what .. " " .. e.path .. ": " .. tostring(err)) end
  return ok
end

-- Copy a file's ICON0.PNG out to psp/<hash>.png.
local function extractIcon(e)
  e.icon = copyOut(e, e.iconOff, e.iconLen, iconFile(e), "icon") and "png" or "none"
end

-- Copy a file's PIC1.PNG out to psp/<hash>_pic1.png; if background.lua had found no art for the
-- title, it looks again.
local function extractPic(it)
  local e = it.psp.entry
  e.pic = copyOut(e, e.picOff, e.picLen, picFile(e), "PIC1") and "png" or "none"
  log(string.format("psp: %s: PIC1.PNG %s", it.id, e.pic == "png" and string.format("copied, %d KB",
    math.floor(e.picLen / 1024 + 0.5)) or "not usable"))
  if e.pic ~= "png" then return end
  local bgm = ctx.background
  if bgm.forget(it.id) and ctx.home.current() == it then bgm.request(it) end
end

-- An ISO or EBOOT item whose PIC1.PNG is still to be copied out.
local function needsPic(it)
  local e = it and it.psp and it.psp.kind ~= "bubble" and it.psp.entry
  return e and e.pic == "" or false
end

-- The game's own background (PIC1.PNG copied out), or nil: none, or not copied yet. A copy that
-- has gone (deleted by hand) is made again.
local function picPath(it)
  local e = it and it.psp and it.psp.kind ~= "bubble" and it.psp.entry
  if not (e and e.pic == "png") then return nil end
  local f = picFile(e)
  if exists(f) then return f end
  e.pic, state.dirty = "", true
  return nil
end

-- A title with a cover (covers/<ID>.png) shows that, as titles.lua makes it: nothing is done here.
local function needsIcon(it)
  if ctx.titles.hasCover(it) then return false end
  if it.psp.kind == "bubble" then
    return it.icon ~= nil and it.icon ~= IMG.noicon and it.pspBadged ~= it.icon
  end
  return not it.pspIconDone
end

-- One step of icon work for an item.
local function iconStep(it)
  if it.psp.kind == "bubble" then
    local w = Graphics.getImageWidth(it.icon)
    if w == Graphics.getImageHeight(it.icon) then drawBadge(it.icon, w, "PSP") end
    it.pspBadged = it.icon
    return
  end
  local e = it.psp.entry
  if e.icon == "" then extractIcon(e); return end
  if e.icon == "png" then
    it.psp.iconFile = iconFile(e)
    if loadSquare(it, e) then return end
    startIcon(it)
  else
    setIcon(it, sharedNoIcon(), false)
  end
end

-- The item's next icon step reads a file (copies ICON0.PNG out of the game, loads the copy).
local function readsFile(it)
  local e = it.psp.kind ~= "bubble" and it.psp.entry
  return e and (e.icon == "" or e.icon == "png") or false
end

-- The next item whose icon needs work: one drawn on screen a moment ago first (seenOnly). While
-- the user is busy, a step that reads a file only for the selected tile (scrolling past a row of
-- PSP games reads none of them).
local function nextIconItem(seenOnly, busy)
  local recent = state.frame - 1
  local sel = busy and ctx.home.current()
  for _, it in ipairs(state.items) do
    if (not seenOnly or (it.pspSeen or -1) >= recent) and (seenOnly or not it.iconEvicted) and needsIcon(it)
      and (not busy or it == sel or not readsFile(it)) then
      return it
    end
  end
  return nil
end

-- A unit of background work per frame: tiles on screen first, the rest while the user is idle.
local function work()
  if state.halted then return end
  state.current = nil
  local n = now_ms()
  -- this pass is busy already (an icon read): next frame (a job's last step is ~60 ms on the Vita)
  if st.screen ~= "splash" and U.frameBusy() then
    if state.job then state.current = state.job.it end
    return
  end
  if state.job then
    state.current = state.job.it
    if stepJob(state.job, n) then state.job = nil end
    return
  end
  local idle = st.screen ~= "splash" and n - st.lastInputAt >= 450 and n >= st.iconIdleFrom
  local it = not state.idle and nextIconItem(true, not idle and st.screen ~= "splash")
  if it then state.current = it; iconStep(it); return end
  -- the selected game's PIC1 once the user stops on it, before background.lua asks (140 ms)
  local sel = ctx.home.current()
  if needsPic(sel) and (st.screen == "splash" or n - st.lastInputAt >= 100) then
    state.current = sel; extractPic(sel); return
  end
  if #state.saves > 0 then saveStep(); return end -- (after the icons on screen and that PIC1)
  if idle and not state.idle then
    if #state.probe > 0 then probeOne(); return end
    it = nextIconItem(false)
    if it then state.current = it; iconStep(it); return end
    for _, other in ipairs(state.items) do
      if needsPic(other) then state.current = other; extractPic(other); return end
    end
    state.idle = true -- nothing left: no more scans of state.items until something changes
  end
  if state.dirty and #state.probe == 0 and n - state.savedAt > 2000 then saveCache() end
end

---------------------------------------------------------------- the setting

local function sortLists()
  table.sort(st.allGames, ctx.titles.byRecent)
  table.sort(st.allApps, ctx.titles.byRecent)
end

local function enable()
  local titles = ctx.titles
  join(st.allGames, st.allApps, nil, titles.hiddenItems())
  titles.peelHidden(st.allGames, st.allApps)
  sortLists()
  titles.listsChanged()
end

-- A bubble is an ordinary app again; true when it goes back to Apps (it was moved to Games).
local function untag(it)
  dropIcon(it)
  it.psp, it.typeLabel, it.platform = nil, nil, nil
  if not it.pspMoved then return false end
  it.pspMoved, it.game = nil, false
  return true
end

-- Off: ISOs and EBOOTs leave every list, the hidden one too (the Hidden tab shows no PSP game
-- while it is off; hidden.txt keeps their IDs); bubbles are apps again (a hidden one stays hidden).
local function disable()
  state.applied = false
  cancelJob()
  state.saves = {}
  state.probe, state.probed = {}, {}
  local titles = ctx.titles
  for _, it in ipairs(titles.takeOut(function(it) return it.psp ~= nil and it.psp.kind ~= "bubble" end)) do
    dropIcon(it)
  end
  for i = #st.allGames, 1, -1 do
    local it = st.allGames[i]
    if it.psp and untag(it) then
      table.remove(st.allGames, i)
      st.allApps[#st.allApps + 1] = it
    end
  end
  for _, list in ipairs({ st.allApps, titles.hiddenItems() }) do
    for _, it in ipairs(list) do
      if it.psp then untag(it) end
    end
  end
  state.items = {}
  freeNoIcon()
  if state.dirty then saveCache() end
  -- nothing of the background work is left: switched on again, it starts over (also after halt)
  state.halted, state.current, state.idle = false, nil, false
  sortLists()
  ctx.titles.listsChanged()
  log("psp: off")
end

-- Rebuild cache, after titles.releaseIcons freed every item's own icon: give up the icon being
-- squared, free the shared no-icon, delete cache.txt and the icons copied out, and forget
-- everything read here (cache, items, titles found not to be bubbles), so the scan after reads it
-- all again; the background work starts again if an error had stopped it (halt), or the files
-- that scan leaves for later would never be read. Only the icons the cache names are deleted (a
-- file the user put in psp/ stays, whatever its name). ids.txt stays (saved first): each file
-- keeps its ID; so do a borrowed bubble's recovery files. Returns how many files were deleted.
local function reset()
  cancelJob()
  state.saves = {} -- (none written after their files are deleted below)
  freeNoIcon()
  state.idle = false
  local files = { [CACHE_FILE] = true }
  local ok, err = pcall(function()
    loadCache()
    saveIds()
    for _, set in ipairs({ state.cache, state.entries }) do
      for _, e in pairs(set) do
        if e.icon ~= "none" then files[iconFile(e)] = true end
        if e.pic ~= "none" then files[picFile(e)] = true end
        for _, lb in ipairs(SQ_LABELS) do files[sqFile(e, lb)] = true end
      end
    end
  end)
  if not ok then log("psp: rebuild cache: " .. tostring(err)) end
  local n = 0
  for file in pairs(files) do
    for _, p in ipairs({ file, file .. ".tmp", file .. ".bak" }) do
      if exists(p) then
        pcall(System.deleteFile, p)
        if not exists(p) then n = n + 1; log("rebuild cache: deleted " .. p) end
      end
    end
  end
  state.cache, state.cacheText, state.notBubble = nil, nil, {}
  state.entries, state.byPath, state.items, state.probe, state.probed = {}, {}, {}, {}, {}
  state.dirty, state.savedAt = false, 0
  state.halted, state.current = false, nil
  return n
end

---------------------------------------------------------------- launching

local function validBoot(s) return type(s) == "string" and #s >= BOOT_SIZE and s:sub(1, 4) == "ABB\0" end

local function padPath(path) return path .. string.rep("\0", BOOT_PATH_MAX - #path) end

-- Borrowing: psp/borrow.txt is the record, one line of tab-separated fields:
--   <bubble ID> <fingerprint written> <fingerprint of the original> <length of the original>
-- (fingerprint: hash() of the whole boot.bin: the one written for the launch, the one backed up);
-- psp/borrow_boot.bin is the bubble's boot.bin as it was. The record is written first and the
-- backup next, each read back, before the bubble is touched; once the original is back and read
-- back the backup goes first and the record last. So the record stands for the borrow, and while
-- any of the files is there (the record, the backup, or a .bak or .tmp of either) nothing else is
-- borrowed and the backup is never written over. A record left alone goes once the bubble's
-- boot.bin is the original (its fingerprint); a backup alone (its record lost) is left to the user.
-- Older records are still read: "<ID><tab><fingerprint written>" (0.4) is put back only over that
-- boot.bin; "<ID>" alone (0.4 test builds) never by itself, as the user's own edit of the path
-- cannot be told from Vita Home's: both files stay, logged, till the user sees to them.
local BORROW_FILES = { BORROW_FILE, BORROW_FILE .. ".bak", BORROW_FILE .. ".tmp",
                       BORROW_BAK, BORROW_BAK .. ".bak", BORROW_BAK .. ".tmp" }

-- The borrow's files that are there, as names in psp/.
local function borrowLeft()
  local left = {}
  for _, p in ipairs(BORROW_FILES) do
    if exists(p) then left[#left + 1] = p:match("[^/]+$") end
  end
  return left
end

-- Delete the borrow's files, the backup's first and the record last, stopping at one that will
-- not go (the record outlasts the others). True when none is left.
local function clearBorrow()
  for i = #BORROW_FILES, 1, -1 do
    local p = BORROW_FILES[i]
    if exists(p) then pcall(System.deleteFile, p) end
    if exists(p) then return false end
  end
  return true
end

-- The record: { id =, fp =, origFp =, origLen = } (fp, origFp, origLen nil: an older record), nil
-- when there is none, false when it is there but cannot be read.
local function readRecord()
  if not exists(BORROW_FILE) then return nil end
  local s = readSmall(BORROW_FILE, 256) or ""
  local id, fp, origFp, origLen = s:match("^([%w_]+)\t(%x+)\t(%x+)\t(%d+)%s*$")
  if not id then id, fp = s:match("^([%w_]+)\t(%x+)%s*$") end
  if not id then id = s:match("^([%w_]+)%s*$") end
  return id and { id = id, fp = fp, origFp = origFp, origLen = tonumber(origLen) } or false
end

-- boot.bin as a borrow writes it: the original with the game's path at 0x40.
local function patchedBoot(orig, target)
  return orig:sub(1, BOOT_PATH_AT) .. padPath(target) .. orig:sub(BOOT_PATH_AT + BOOT_PATH_MAX + 1)
end

-- The same as the original but for the path at 0x40.
local function onlyPathDiffers(cur, orig)
  return validBoot(cur) and #cur == #orig and cur:sub(1, BOOT_PATH_AT) == orig:sub(1, BOOT_PATH_AT)
    and cur:sub(BOOT_PATH_AT + BOOT_PATH_MAX + 1) == orig:sub(BOOT_PATH_AT + BOOT_PATH_MAX + 1)
end

-- Put a borrowed bubble's boot.bin back. True when there is no borrow left: none of its files is
-- there, or the bubble has its original (put back and read back, or already) and they are all
-- deleted. False keeps them for the next start, logged, and nothing is borrowed meanwhile: the
-- record is not there (only a .bak or .tmp of it that cannot be put back, or the backup alone) or
-- cannot be read, or holds the bubble's ID alone; the backup cannot be read or is not the boot.bin
-- the record says was backed up; the boot.bin cannot be written, or it is no longer what the
-- borrow wrote (the user changed or replaced it, or the bubble is gone): then it is left alone;
-- or a file cannot be deleted. ours: this run's own patch just failed, so a path field that
-- differs is this run's doing. A 0.4 record (no fingerprint of the original: the backup cannot be
-- checked) puts back only a boot.bin that is what was written and differs from the backup in the
-- path field alone.
local function restoreBorrowed(ours)
  state.borrowing = nil
  U.recoverFile(BORROW_FILE)
  U.recoverFile(BORROW_BAK)
  local left = borrowLeft()
  if #left == 0 then return true end
  local rec = readRecord()
  local function keep(why)
    log("psp: borrowed bubble " .. (rec and rec.id or "?") .. " not put back: " .. why .. "; psp/"
      .. table.concat(left, ", psp/") .. " kept, no bubble is borrowed while they are there, the next start tries again")
    return false
  end
  if rec == nil then return keep("psp/borrow.txt is not there, nor can it be put back from its .bak or .tmp") end
  if not rec then return keep("psp/borrow.txt cannot be read") end
  if not rec.fp then
    return keep("an older record with the bubble's ID alone (0.4 test builds): its boot.bin may hold the "
      .. "user's own path, so it is left for the user to put back")
  end
  local file = "ux0:app/" .. rec.id .. "/data/boot.bin"
  local cur = readSmall(file, 4096)
  if not cur then return keep("its boot.bin is not there or cannot be read") end
  local orig = readSmall(BORROW_BAK, 4096)
  local back -- the bubble has its original already
  if rec.origFp then back = #cur == rec.origLen and hash(cur) == rec.origFp:upper()
  else back = validBoot(orig) and cur == orig end
  if not back then
    if not validBoot(orig) then return keep("its backup cannot be read") end
    if rec.origFp and (#orig ~= rec.origLen or hash(orig) ~= rec.origFp:upper()) then
      return keep("its backup is not the boot.bin that was backed up")
    end
    if not rec.origFp and not onlyPathDiffers(cur, orig) then
      return keep("an older record, and its boot.bin and the backup differ outside the path")
    end
    if hash(cur) ~= rec.fp:upper() and not (ours and onlyPathDiffers(cur, orig)) then
      return keep("its boot.bin was changed since")
    end
    if not (patchFile(file, 0, orig) and readSmall(file, 4096) == orig) then return keep("boot.bin could not be written") end
    log("psp: put back " .. rec.id .. "'s boot.bin")
  end
  if clearBorrow() then return true end
  log("psp: " .. rec.id .. "'s boot.bin is back, but psp/" .. table.concat(borrowLeft(), ", psp/")
    .. " could not be deleted; kept, no bubble is borrowed while they are there, the next start tries again")
  return false
end

-- A launch that did not happen (splash.abortLaunch): the bubble this run borrowed for it gets its
-- boot.bin back now, not a frame later. True when no borrow is left.
local function putBackBorrowed()
  if state.borrowing then return restoreBorrowed() end
  return true
end

-- RetroFlow Adrenaline Launcher: its data/boot.bin, the game's path at 0x40, then RETROLNCR
-- starts. The one there (from RetroFlow's last launch) is the base: the per-game settings
-- RetroFlow writes go back to defaults (0x04 driver NP9660, 0x08 EBOOT.BIN, 0x18-0x2B suspend,
-- CPU speed, plugins, NoDRM, high memory: 0) with ABM's "BBD1" driver mark at 0x2C; 0x0C-0x17
-- (0x14: what the PS button does) and 0x30-0x3F stay. Without one, it is built from those.
local function writeLauncherBoot(target)
  local dir = "ux0:app/" .. LAUNCHER .. "/data"
  local file = dir .. "/boot.bin"
  local base = readSmall(file, 4096)
  if not validBoot(base) then base = "ABB\0" .. string.rep("\0", BOOT_SIZE - 4) end
  local zero4 = le32(0)
  local data = base:sub(1, 4) .. zero4 .. zero4 .. base:sub(13, 24) .. string.rep("\0", 20) .. "BBD1"
    .. base:sub(49, 64) .. padPath(target)
  if not System.doesDirExist(dir) then System.createDirectory(dir) end
  local ok, err = pcall(writeText, file, data)
  if ok and readSmall(file, 4096) == data then return true end
  log("psp: " .. file .. ": " .. tostring(err or "read back differs"))
  return false
end

-- The bubble to borrow: the first (by ID) with a boot.bin.
local function pickBubble()
  local best
  for _, it in ipairs(state.items) do
    if it.psp.kind == "bubble" and it.psp.bootBin and (not best or it.id < best) then best = it.id end
  end
  return best
end

-- Borrow bubble id for target: refused while any of the borrow's files is there (they are never
-- written over). The record written, then the original backed up, each read back, then the path
-- written and the whole file read back. False (logged) when something fails: before the bubble is
-- touched the files written go again; a patch that failed is put back at once.
local function borrowBubble(id, target)
  local left = borrowLeft()
  if #left > 0 then
    log("psp: " .. id .. " not borrowed: psp/" .. table.concat(left, ", psp/") .. " still there")
    return false
  end
  local file = "ux0:app/" .. id .. "/data/boot.bin"
  local orig = readSmall(file, 4096)
  if not validBoot(orig) then log("psp: " .. file .. " cannot be read"); return false end
  local want = patchedBoot(orig, target)
  if want == orig then return true end -- it starts that game already
  local rec = id .. "\t" .. hash(want) .. "\t" .. hash(orig) .. "\t" .. #orig .. "\n"
  ensureDir()
  local ok = pcall(writeText, BORROW_FILE, rec) and readSmall(BORROW_FILE, 256) == rec
  if not ok then
    log("psp: could not write psp/borrow.txt")
  else
    ok = pcall(writeText, BORROW_BAK, orig) and readSmall(BORROW_BAK, 4096) == orig
    if not ok then log("psp: could not back up " .. file) end
  end
  if not ok then
    -- nothing was changed yet: the files go (any left, the next start clears: the bubble has its original)
    if not clearBorrow() then log("psp: psp/" .. table.concat(borrowLeft(), ", psp/") .. " could not be deleted") end
    return false
  end
  state.borrowing = id
  if patchFile(file, BOOT_PATH_AT, padPath(target)) and readSmall(file, 4096) == want then return true end
  log("psp: could not write " .. file)
  restoreBorrowed(true)
  return false
end

local openDialog

-- The title to start for a PSP item (see the top), or nil when it cannot be started (a dialog
-- or a toast says why).
local function chooseTarget(it)
  local p = it.psp
  if p.kind == "bubble" then return it.id end
  if not exists(p.path) then
    ctx.ui.toast(L.pspMissing)
    return nil
  end
  local target = bootPath(p.path)
  if #target >= BOOT_PATH_MAX then
    log("psp: path too long for boot.bin: " .. p.path)
    ctx.ui.toast(L.launchFailed)
    return nil
  end
  if System.doesDirExist("ux0:app/" .. LAUNCHER) and writeLauncherBoot(target) then
    log("psp: " .. it.id .. " through " .. LAUNCHER .. ": " .. target)
    return LAUNCHER
  end
  local b = pickBubble()
  if b and not restoreBorrowed() then
    -- the last borrow is not put back (the log says why): no other until it is
    ctx.ui.toast(L.pspBorrowPending, 3500)
    return nil
  end
  if b and borrowBubble(b, target) then
    log("psp: " .. it.id .. " through bubble " .. b .. ": " .. target)
    return b
  end
  log("psp: no launcher for " .. it.id)
  openDialog(it)
  return nil
end

-- Guarded: an error (odd files) is logged and the launch does not happen (a toast says so).
local function launchTarget(it)
  local ok, id = pcall(chooseTarget, it)
  if ok then return id end
  log("psp: launching " .. tostring(it and it.id) .. ": " .. tostring(id))
  ctx.ui.toast(L.launchFailed)
  return nil
end

---------------------------------------------------------------- the no-launcher dialog

local function close() ctx.overlays.close() end

local function openAdrenaline(o)
  close()
  log("psp: opening Adrenaline for " .. o.item.id)
  ctx.splash.launch(o.adrenaline)
end

-- A button like the Homebrew screen's: the white pill is the one Enter presses.
local function pill(x, y, label, glyph, on, a, fn)
  local tw = U.textWidth(F.label, label)
  local w = math.max(150, tw + 28 + 44)
  Graphics.drawScaleImage(x, y, on and IMG.play or IMG.pill2, w / 150, 1, white(a))
  local fg = on and withAlpha(17, 17, 17, a) or white(a)
  local lx = x + (w - tw - 28) / 2
  Graphics.drawImage(lx, y + 10, glyph, fg)
  text(F.label, lx + 28, y + 21 - F.label.size / 2 - 2, label, fg)
  if a > 128 then ctx.ui.hit(x, y, x + w, y + 42, fn) end
  return w
end

local function drawDialog(o, e)
  local ui = ctx.ui
  local a = 255 * e
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 150 * e))
  ui.hit(0, 0, W, H, close)
  local mx, my = 200, 122 + 16 * (1 - e)
  Graphics.drawImage(mx, my, IMG.modal_s, white(a))
  ui.hit(mx, my, mx + 560, my + 300, function() end) -- taps on the panel itself do nothing
  local it, adr = o.item, o.adrenaline
  U.drawIcon(it.icon or IMG.noicon, mx + 28, my + 28, 80, white(a))
  text(F.head, mx + 128, my + 34, U.fitText(F.head, adr and L.pspNoLauncher or L.pspNoAdrenaline, 404), white(a))
  local body = adr and string.format(L.pspNoLauncherBody, it.title) or L.pspNoAdrenalineBody
  for i, line in ipairs(U.wrapText(F.status, body, 404, 5)) do
    text(F.status, mx + 128, my + 72 + (i - 1) * 22, line, white(a * 0.82))
  end
  local bx, by = mx + 28, my + 226
  if adr then
    local w1 = pill(bx, by, L.pspOpenAdrenaline, ui.enterGlyph(), true, a, function() openAdrenaline(o) end)
    pill(bx + w1 + 12, by, L.pspCancel, ui.backGlyph(), false, a, close)
  else
    pill(bx, by, L.close, ui.enterGlyph(), true, a, close)
  end
end

-- Pad input while the dialog is open (P: see input.lua).
local function dialogInput(o, P)
  if o.closing then return end
  if P.enter then
    if o.adrenaline then openAdrenaline(o) else close() end
  elseif P.back or P.tri then
    close()
  end
end

openDialog = function(it)
  local adr = ctx.titles.find(ADRENALINE)
  if not adr and System.doesDirExist("ux0:app/" .. ADRENALINE) then
    adr = { id = ADRENALINE, title = "Adrenaline", version = "" }
  end
  ctx.overlays.open({ kind = "psp", item = it, adrenaline = adr, draw = drawDialog, input = dialogInput })
end

---------------------------------------------------------------- each frame

-- During the boot splash: the PSP tiles the home screen will show first, once the splash has
-- read its own icons (titles.loadIcon would put noicon over one done before).
local function splashWork()
  local sp = ctx.splash.state
  if not (S.psp and state.applied) or (sp.queue and #sp.queue > 0) then return end
  for _, it in ipairs(ctx.home.list()) do
    if it.psp and it.tx and it.tx < W then it.pspSeen = state.frame end
  end
  work()
end

local function step()
  if st.launching then return end
  if st.screen == "splash" then splashWork(); return end
  -- a borrow for a launch that did not happen (launchApp failed): put it back now
  if state.borrowing then restoreBorrowed() end
  if S.psp ~= state.applied then
    if S.psp then enable() else disable() end
    return
  end
  if not S.psp or st.screen == "store" then return end
  if state.lang ~= L.pspTypeIso then refreshLabels() end
  work()
end

-- Once per frame (index.lua), every screen. Guarded: an error stops the background work (halt).
local function update()
  if state.applied == nil then state.applied = false end
  -- index.lua's frame count (it goes on only with frames drawn): a tile drawn at the last frame
  -- shown is still on screen while Home is not drawn again
  state.frame = st.frame or (state.frame + 1)
  local ok, err = pcall(step)
  if not ok then halt(err) end
end

-- A PSP tile on screen: its icon first.
ctx.titles.setIconSeen(function(it)
  if it.psp then
    it.pspSeen = state.frame
    if state.idle and needsIcon(it) then state.idle = false end
  end
end)

-- A bubble borrowed for the last launch gets its own boot.bin back as soon as Vita Home starts
-- (whatever the files say, Vita Home starts).
do
  local ok, err = pcall(restoreBorrowed)
  if not ok then log("psp: putting back a borrowed bubble: " .. tostring(err)) end
end

-- Nothing here is in util.CACHE_FILES: Rebuild cache calls reset(), which deletes cache.txt and
-- the icons it names (a name pattern would take any <8 hex digits>.png), never ids.txt, borrow.txt
-- or borrow_boot.bin.

return {
  join = join, launchTarget = launchTarget, update = update, enable = enable, disable = disable,
  reset = reset, items = function() return state.items end, drawDialog = drawDialog,
  dialogInput = dialogInput, parseSfo = parseSfo, bootPath = bootPath,
  putBackBorrowed = putBackBorrowed, picPath = picPath,
}

end
