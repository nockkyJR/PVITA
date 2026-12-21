-- Downloads in the Vita's own queue (LiveArea's background downloads, SceDownload): what PKGj
-- queues for Vita games, DLC, demos and themes runs there, not in PKGj, so PVITA reads it here.
--
-- Each queued download is a folder ux0:bgdl/t/<8 hex digits> (the queue order) holding the
-- package as it downloads and two copies of its record, d0.pdb and d1.pdb, which the system
-- writes in turn. A record is "\0\0\0\0" then tags: u32 tag, u32 size, u32 size again, the value
-- (little-endian). The tags read here, checked on a Vita on 2026-12-17 (fw 3.60):
--   0x69 title (as PKGj named it), 0xDC title ID, 0xCE total bytes (u64), 0xD0 bytes downloaded
--   (u64), 0x6D state: 0 waiting its turn, 2 downloading, 4 downloaded (the system installs it
--   and removes the folder). Other states (paused, failed) were not seen: shown as "paused".
--   0x6F kind: 3 for a game update the Vita queues by itself after a game PKGj queued (PKGj's own
--   entries carry its bgdl type there, 0x16 for a game).
-- Of the two copies the one further along wins (more bytes, then the later state).
-- Finished ones (state 4, or every byte in) are left out: the folder can stay in the queue a
-- while after the download (until the system installs it), and they would take the places of
-- the downloads still to come.
--
-- Read at most every READ_MS (FAST_MS while the quick menu shows them), and only when someone
-- asks: the status bar on home/library and the quick menu's Downloads item.
--
-- Exports: list (the downloads not finished, queue order), summary (count, the one downloading), STATE,
-- parse (for tests), formatProgress, percent.

return function(ctx)

local U = ctx.util
local now_ms, log = U.now_ms, U.log

local DIR = "ux0:bgdl/t"
local READ_MS, FAST_MS = 3000, 1000
local MAX_RECORD = 16384

local STATE = { [0] = "waiting", [2] = "downloading", [4] = "installing" }

local function u32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  if not d then return nil end
  return a + b * 256 + c * 65536 + d * 16777216
end

local function u64(s)
  if not s or #s < 8 then return nil end
  return u32(s, 1) + u32(s, 5) * 4294967296
end

-- tag -> value string, or nil when it is not a record.
local function parse(s)
  if type(s) ~= "string" or #s < 16 or u32(s, 1) ~= 0 then return nil end
  local t, i, n = {}, 5, #s
  while i + 11 <= n do
    local tag, size, again = u32(s, i), u32(s, i + 4), u32(s, i + 8)
    if size ~= again or i + 11 + size > n then break end
    t[tag] = s:sub(i + 12, i + 11 + size)
    i = i + 12 + size
  end
  return t
end

local function readFile(path)
  if not U.exists(path) then return nil end
  local ok, h = pcall(System.openFile, path, FREAD)
  if not ok or type(h) ~= "number" or h < 0 then return nil end
  local ok2, s = pcall(function()
    local size = System.sizeFile(h)
    if size <= 0 or size > MAX_RECORD then return nil end
    return System.readFile(h, size)
  end)
  System.closeFile(h)
  return ok2 and s or nil
end

local function cstr(v) return v and (v:gsub("%z.*$", "")) or nil end

-- One download from one copy of its record, or nil.
local function entry(id, s)
  local t = parse(s)
  if not t then return nil end
  local total, done = u64(t[0xCE]), u64(t[0xD0])
  local code = t[0x6D] and u32(t[0x6D], 1)
  if not total or not code then return nil end
  local name = cstr(t[0x69])
  if not name or name == "" then name = cstr(t[0xDC]) or id end
  return { id = id, name = name, titleId = cstr(t[0xDC]), total = total,
           done = math.min(done or 0, total), code = code, state = STATE[code] or "paused",
           update = t[0x6F] ~= nil and u32(t[0x6F], 1) == 3 }
end

local function better(a, b)
  if not a then return b end
  if not b then return a end
  if a.done ~= b.done then return a.done > b.done and a or b end
  return a.code >= b.code and a or b
end

local cache, readAt, lastCount = {}, nil, -1

local function readAll()
  local out = {}
  local ok, list = pcall(System.listDirectory, DIR)
  for _, e in pairs(ok and type(list) == "table" and list or {}) do
    if e.directory and type(e.name) == "string" and e.name:match("^%x%x%x%x%x%x%x%x$") then
      local dir = DIR .. "/" .. e.name
      local it = better(entry(e.name, readFile(dir .. "/d0.pdb")), entry(e.name, readFile(dir .. "/d1.pdb")))
      if it and it.state ~= "installing" and it.done < it.total then out[#out + 1] = it end
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  if #out ~= lastCount then
    lastCount = #out
    local parts = {}
    for _, it in ipairs(out) do
      parts[#parts + 1] = string.format("%s %s%s %s %d/%d", it.id, it.titleId or "?", it.update and " update" or "",
        it.state, it.done, it.total)
    end
    log("downloads: " .. #out .. (#out > 0 and (": " .. table.concat(parts, ", ")) or ""))
  end
  return out
end

-- The downloads, in queue order (read again when older than READ_MS, or FAST_MS with fast).
local function list(fast)
  local n = now_ms()
  if not readAt or n - readAt >= (fast and FAST_MS or READ_MS) then
    cache, readAt = readAll(), n
  end
  return cache
end

-- count, and the download to show first (the one downloading, else the first in the queue).
local function summary(fast)
  local all = list(fast)
  local first
  for _, it in ipairs(all) do
    if it.state == "downloading" then first = it; break end
  end
  return #all, first or all[1]
end

-- "53.0 / 117.0 MB": done and total in the total's unit.
local function formatProgress(done, total)
  if total >= 1024 ^ 3 then return string.format("%.2f / %.2f GB", done / 1024 ^ 3, total / 1024 ^ 3) end
  if total >= 1024 ^ 2 then return string.format("%.1f / %.1f MB", done / 1024 ^ 2, total / 1024 ^ 2) end
  return string.format("%d / %d KB", math.floor(done / 1024 + 0.5), math.floor(total / 1024 + 0.5))
end

local function percent(it)
  if not it or it.total <= 0 then return 0 end
  return math.floor(it.done * 100 / it.total)
end

return { list = list, summary = summary, STATE = STATE, parse = parse, formatProgress = formatProgress,
         percent = percent }

end
