-- Categories: lists the user makes and names (Shooter, Sports, Co-op...), any kind of title in them
-- (Vita, PSP, PS1, ports, apps, ROMs), a title in as many as it likes. They all live under one
-- tab, Custom, so the tab row stays short however many there are: on Home its row is a folder tile
-- per category, and in the Game Library its tab is a grid of the same folders; a folder opens that
-- category's titles there (Back goes up to the folders again).
--
--   Options > Categories     the title's categories, ticked; Enter adds or takes it out; the last
--                            row, New category, names one (the system keyboard) and puts it in
--   Options on a folder      Rename, Move up / down, Delete (also Settings > Categories)
--
-- Kept in ux0:data/VitaHome/categories.txt (user data: Rebuild cache leaves it, and a damaged file
-- is read from its previous copy), one category a line, in their order, editable by hand:
--   <name><TAB><title IDs, comma separated>
-- Lines starting with # are notes. A title ID that is not installed stays (it shows once it is).
--
-- A category's key (kept in the library's state) is "cat" and a number made from its name: the
-- same after a restart, a move or another one deleted.
--
-- Exports: all (the list, in order), isKey, name, has, shownCounts, folders, folderOf, forget,
-- openFor, openFolder, openManage, update, abort, reload.

return function(ctx)

local U, st = ctx.util, ctx.st
local L = ctx.L
local DATA_DIR = ctx.DATA_DIR
local readText, writeText, log, now_ms = U.readText, U.writeText, U.log, U.now_ms

local FILE = DATA_DIR .. "/categories.txt"
local MAX_CATS, MAX_NAME = 30, 24

local cats = { list = {}, byKey = {} } -- list: { key, name, ids = { [id] = true }, n, raw }
-- The title IDs are read from each line's text (raw) a few categories a frame once Home is up
-- (~20 us an ID on the Vita: 7,000 IDs were 150 ms of the start); anything that needs them before
-- that (Options > Categories, the library's Custom tab, a quick return to it) reads the rest at once.
local unread = 0
local gen = 0 -- counted up at every change (load, save): what shownCounts and folders keep goes stale

-- A key from the name: "cat" and a 31-bit hash of it in lower case (another number if taken).
local function keyFor(name, taken)
  local h, low = 5381, name:lower()
  for i = 1, #low do h = (h * 33 + low:byte(i)) % 2147483647 end
  local k = "cat" .. h
  while taken[k] do h = (h + 1) % 2147483647; k = "cat" .. h end
  return k
end

-- A name as typed: no tabs or line breaks (the file's separators), spaces trimmed, MAX_NAME bytes
-- at most (not cut inside a UTF-8 character). nil when nothing is left.
local function cleanName(s)
  -- (a # first would make the line a note: dropped)
  s = tostring(s or ""):gsub("%c", " "):gsub("^[%s#]+", ""):gsub("%s+$", "")
  if #s > MAX_NAME then
    local cut = MAX_NAME
    while cut > 0 and (s:byte(cut + 1) or 0) >= 0x80 and s:byte(cut + 1) < 0xC0 do cut = cut - 1 end
    s = s:sub(1, cut):gsub("%s+$", "")
  end
  return s ~= "" and s or nil
end

local function findByName(name)
  local low = name:lower()
  for _, c in ipairs(cats.list) do if c.name:lower() == low then return c end end
  return nil
end

local function index()
  local by = {}
  for _, c in ipairs(cats.list) do by[c.key] = c end
  cats.byKey = by
end

local function readIds(c)
  if not c.raw then return end
  local ids, n, prev, plain = {}, 0, "", true
  for id in c.raw:gmatch("[%w_]+") do
    if not ids[id] then ids[id] = true; n = n + 1 end
    if id <= prev then plain = false end
    prev = id
  end
  -- a line as save writes it (IDs sorted, once each, commas only): kept as its line, so the first
  -- save need not sort it again
  if plain and c.raw:find("^[%w_,]*$") then c.line = c.name .. "\t" .. c.raw end
  c.ids, c.n, c.raw = ids, n, nil
  unread = unread - 1
end
local ensure -- (below: the file read if it was not yet)
local function readAll()
  ensure()
  if unread > 0 then for _, c in ipairs(cats.list) do readIds(c) end end
end

local function load()
  -- a save a crash or power cut cut short is finished first (util.writeText)
  if U.recoverFile(FILE) then log("recovered categories.txt from its .bak") end
  local text = readText(FILE) or ""
  local list, taken, names = {}, {}, {}
  for line in text:gmatch("[^\r\n]+") do
    if not line:match("^%s*#") and #list < MAX_CATS then
      local name, ids = line:match("^([^\t]*)\t?(.*)$")
      name = cleanName(name)
      if name and not names[name:lower()] then -- (a name twice: the first one)
        names[name:lower()] = true
        local c = { name = name, ids = {}, n = 0, raw = ids or "" }
        c.key = keyFor(name, taken)
        taken[c.key] = true
        list[#list + 1] = c
      end
    end
  end
  cats.list, unread = list, #list
  index()
  gen = gen + 1
end

-- The file too is read once Home is up (a 90 KB one was ~55 ms of the start), or at once by
-- whatever needs the categories first.
local loaded = false
ensure = function()
  if not loaded then loaded = true; load() end
end

local function save()
  readAll()
  gen = gen + 1
  local out = { "# PVITA categories: name<TAB>title IDs, comma separated" }
  for _, c in ipairs(cats.list) do
    -- each category's line kept until it changes (setMember, rename): 30 lines of 240 IDs sorted
    -- at every save were ~90 ms on the Vita
    if not c.line then
      local ids = {}
      for id in pairs(c.ids) do ids[#ids + 1] = id end
      table.sort(ids)
      c.line = c.name .. "\t" .. table.concat(ids, ",")
    end
    out[#out + 1] = c.line
  end
  local ok, err = pcall(writeText, FILE, table.concat(out, "\n") .. "\n")
  if not ok then log("categories: not saved: " .. tostring(err)); ctx.ui.toast(L.catNotSaved) end
  return ok
end

local function isKey(t) ensure(); return type(t) == "string" and cats.byKey[t] ~= nil end
local function nameOf(t) ensure(); local c = cats.byKey[t]; return c and c.name or "" end
local function has(t, id) readAll(); local c = cats.byKey[t]; return c ~= nil and c.ids[id] == true end

local function setMember(c, id, on)
  if (c.ids[id] == true) == on then return end
  c.ids[id] = on or nil
  c.n = c.n + (on and 1 or -1)
  c.line = nil
end

-- After an uninstall (titles.removeTitle): out of every category.
local function forget(id)
  readAll()
  local changed = false
  for _, c in ipairs(cats.list) do
    if c.ids[id] then setMember(c, id, false); changed = true end
  end
  if changed then save() end
end

-- The installed titles (not hidden) in each category, by key: each ID looked up in titles.find's
-- table, made again only when a title list or a category changed.
local shown = {}
local function shownCounts()
  local g, a, r = st.allGames or {}, st.allApps or {}, st.allRoms or {}
  local c = shown
  if c.g == g and c.a == a and c.r == r and c.ng == #g and c.na == #a and c.nr == #r and c.lg == st.listsGen
     and c.gen == gen then
    return c.counts
  end
  readAll()
  local byId, hidden = ctx.titles.idIndex() -- (made first: not timed here)
  local t0 = now_ms()
  local counts, ids = {}, 0
  for _, cat in ipairs(cats.list) do
    local n = 0
    for id in pairs(cat.ids) do
      if byId[id] and not hidden[id] then n = n + 1 end
    end
    counts[cat.key], ids = n, ids + cat.n
  end
  local took = now_ms() - t0
  if took >= 20 then log(string.format("categories: counted %d IDs in %d categories in %d ms", ids, #cats.list, took)) end
  shown = { g = g, a = a, r = r, ng = #g, na = #a, nr = #r, lg = st.listsGen, gen = gen, counts = counts }
  return counts
end

-- The IDs in a category (key), or in any of them (nil: kept until a category changes), and how
-- many: the library's Custom tab filters its sorted All list with it when that is many.
local union = { gen = nil }
local function memberSet(key)
  readAll()
  if key then
    local c = cats.byKey[key]
    return c and c.ids or {}, c and c.n or 0
  end
  if union.gen ~= gen then
    local set, n = {}, 0
    for _, c in ipairs(cats.list) do
      for id in pairs(c.ids) do if not set[id] then set[id] = true; n = n + 1 end end
    end
    union = { gen = gen, set = set, n = n }
  end
  return union.set, union.n
end

-- One title put in or taken out of one category and saved: its count moved by one, when nothing
-- else changed since the counts were made (save counted gen up once), not every ID counted again.
local artFor = {} -- (artOf's, below: the art may be another title now)
local function bump(c, id, on)
  artFor[c.key] = nil
  local s = shown
  if s.counts and s.gen == gen - 1 then
    local byId, hidden = ctx.titles.idIndex()
    if byId[id] and not hidden[id] then s.counts[c.key] = (s.counts[c.key] or 0) + (on and 1 or -1) end
    s.gen = gen
  end
end

---------------------------------------------------------------- folders

-- The title whose art is behind a category's folder on Home: the one played last in it, else the
-- first installed one (kept until a title list or a category changes; the recent order changes
-- only at a scan, after a game: PVITA starts again).
local function artOf(key)
  ensure()
  local c = cats.byKey[key]
  if not c then return nil end
  local counts = shownCounts()
  local recentRank = ctx.titles.recentRank
  local a = artFor[key]
  if a and a.counts == counts then return a.it end
  local best, bestRank = nil, nil
  local byId, hidden = ctx.titles.idIndex()
  local ids = {}
  for id in pairs(c.ids) do ids[#ids + 1] = id end
  table.sort(ids) -- (the same one each time when none was played)
  for _, id in ipairs(ids) do
    local v = byId[id]
    if v and not hidden[id] then
      local r = recentRank(id)
      if not best or (r and (not bestRank or r < bestRank)) then best, bestRank = v, r end
    end
  end
  artFor[key] = { counts = counts, it = best }
  return best
end

-- The folder icon (assets/cat_folder.png, or ui/cat_folder.png), its corners rounded once. Read
-- from IMG each time it is drawn: Rebuild cache may put a new texture there and free the old one.
local rounded
local function folderIcon()
  local img = U.IMG.cat_folder
  if img ~= rounded then U.prepareIcon(img); rounded = img end
  return img
end

-- A category's tile (Home's Custom row): lib = true (no art, icon read or Information of its
-- own; index.lua's HB.tile draws it the folder), one table per category for the whole run (a tile
-- keeps its place on the row while it eases).
local tiles = {}
local function folderOf(c)
  local t = tiles[c]
  if not t then
    t = { lib = true, version = "", cat = c }
    tiles[c] = t
  end
  local n = shownCounts()[c.key] or 0
  t.id, t.catKey, t.title = "CAT_" .. c.key, c.key, c.name
  t.meta = n == 1 and L.romGame or string.format(L.romGames, n)
  return t
end

-- Every category's folder, in the user's order (a new list each time a category or title list
-- changed; the same one while nothing did).
local folderList = { gen = nil }
local function folders()
  local counts = shownCounts() -- (first: it may count gen up)
  if folderList.gen == gen and folderList.counts == counts and folderList.lang == L.romGames then
    return folderList.items
  end
  local items = {}
  for i, c in ipairs(cats.list) do items[i] = folderOf(c) end
  folderList = { gen = gen, counts = counts, lang = L.romGames, items = items }
  return items
end

-- Home and the library show what changed: Home's Custom row made again (only that row: the rest
-- did not change), the library's tabs and list too while it is open (keep: the title to keep
-- selected there).
local function refresh(keep)
  local home = ctx.home
  if home and home.rebuildCustom then
    home.rebuildCustom()
    if st.screen == "home" then home.onSelectionChanged(false) end
  end
  -- (the library's list only on its Custom tab: no other one shows categories; their tabs may go)
  local library = ctx.library
  if st.screen == "library" and library then
    if library.lib.tab == "custom" then library.build(keep) else library.refreshTabs() end
  end
end

---------------------------------------------------------------- the keyboard (new name, rename)

local kb = nil -- { mode = "new" | "rename", it (new), cat (rename), at } while it is up

local function startKeyboard(k)
  if kb or not Keyboard or not Keyboard.start then return end
  local title = k.mode == "rename" and L.catRenameTitle or L.catNewTitle
  local ok, err = pcall(Keyboard.start, title, k.mode == "rename" and k.cat.name or "", MAX_NAME, TYPE_DEFAULT, MODE_TEXT)
  if not ok then log("categories: keyboard: " .. tostring(err)); return end
  k.at = now_ms()
  kb = k
  ctx.input.setBlocked(true, "categories")
end

local openFor, openManage, openFolder -- below

-- A new category with this title in it (or, when one has that name, the title put in that one).
-- nil when it could not be saved (nothing changed then).
local function create(name, it)
  readAll()
  local c, made = findByName(name), false
  if not c then
    if #cats.list >= MAX_CATS then ctx.ui.toast(string.format(L.catTooMany, MAX_CATS)); return nil end
    local taken = {}
    for _, o in ipairs(cats.list) do taken[o.key] = true end
    c = { name = name, ids = {}, n = 0, key = keyFor(name, taken) }
    cats.list[#cats.list + 1] = c
    index()
    made = true
  end
  local was = it and c.ids[it.id]
  if it then setMember(c, it.id, true) end
  if save() then return c end
  if it and not was then setMember(c, it.id, false) end
  if made then cats.list[#cats.list] = nil; index() end
  gen = gen + 1
  return nil
end

local function rename(c, name)
  local other = findByName(name)
  if other and other ~= c then ctx.ui.toast(L.catNameTaken); return false end
  local taken = {}
  for _, o in ipairs(cats.list) do if o ~= c then taken[o.key] = true end end
  local was, wasName = c.key, c.name
  c.name, c.key, c.line = name, keyFor(name, taken), nil
  index()
  if not save() then c.name, c.key, c.line = wasName, was, nil; index(); gen = gen + 1; return false end
  local lib = ctx.library and ctx.library.lib
  if lib and lib.cat == was then lib.cat = c.key end -- the library inside it stays there
  return true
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
  local k = kb
  kb = nil
  ctx.input.setBlocked(false, "categories")
  local name = typed and cleanName(typed)
  if not name then return end
  local o = st.overlay
  local open = o and o.cats and not o.closing
  if k.mode == "new" then
    local c = create(name, k.it)
    if not c then return end
    ctx.ui.toast(string.format(L.catAdded, c.name))
    refresh(k.it and k.it.id)
    if open and k.it then openFor(k.it, #cats.list + 1) end
  elseif rename(k.cat, name) then
    refresh()
    if open then openFolder(k.cat, 1, k.back) end
  end
end

---------------------------------------------------------------- Options > Categories

-- The title's categories, each with a tick when the title is in it; Enter puts it in or takes it
-- out and the list stays open. sel: the row to select.
openFor = function(it, sel)
  readAll()
  local items = {}
  for _, c in ipairs(cats.list) do
    items[#items + 1] = { text = c.name, check = c.ids[it.id] == true, fn = function()
      local on = not c.ids[it.id]
      setMember(c, it.id, on)
      if not save() then setMember(c, it.id, not on); gen = gen + 1; return end
      bump(c, it.id, on)
      ctx.ui.toast(string.format(on and L.catAdded or L.catRemoved, c.name))
      refresh(it.id)
      local o = st.overlay
      if o and o.cats and not o.closing then
        for _, row in ipairs(o.items) do if row.text == c.name then row.check = on end end
      end
    end }
  end
  items[#items + 1] = { text = L.catNew, fn = function() startKeyboard({ mode = "new", it = it }) end }
  ctx.overlays.openList({ item = it, cats = true, items = items, sel = math.min(sel or 1, #items),
                          back = function() ctx.overlays.openOptions(it, L.catOption) end })
end

ctx.overlays.addOptions(function(it, add)
  if not it.lib and type(it.id) == "string" and it.id:match("^[%w_]+$") then
    add(L.catOption, function() openFor(it) end)
  end
end)

---------------------------------------------------------------- a folder's Options, Settings > Categories

-- What the Options panel shows at its top for the Settings list (no title of its own).
local panelItem = { id = "CATEGORIES", lib = true, title = "", version = "", folder = true }
local function panelMeta()
  ensure()
  panelItem.title = L.categories
  panelItem.meta = #cats.list == 1 and L.catOne or string.format(L.catCount, #cats.list)
  return panelItem
end

-- One category: Open (from Home), Rename, Move up, Move down, Delete. back: where Back goes (the
-- Settings list, or nothing: closes).
openFolder = function(c, sel, back)
  readAll()
  local items = {}
  local function add(text, fn) items[#items + 1] = { text = text, fn = fn } end
  if st.screen ~= "library" or not back then
    add(L.open, function() ctx.overlays.close(); ctx.library.openCategory(c.key) end)
  end
  add(L.catRename, function() startKeyboard({ mode = "rename", cat = c, back = back }) end)
  local at = 1
  for i, o in ipairs(cats.list) do if o == c then at = i end end
  local function move(to)
    table.remove(cats.list, at)
    table.insert(cats.list, to, c)
    if not save() then table.remove(cats.list, to); table.insert(cats.list, at, c); gen = gen + 1 end
    refresh("CAT_" .. c.key)
  end
  if at > 1 then add(L.catMoveUp, function() move(at - 1); openFolder(c, nil, back) end) end
  if at < #cats.list then add(L.catMoveDown, function() move(at + 1); openFolder(c, nil, back) end) end
  add(L.catDelete, function()
    ctx.overlays.confirm({ item = folderOf(c), title = c.name, ask = L.catDeleteAsk,
      body = c.n == 1 and L.catDeleteBodyOne or string.format(L.catDeleteBody, c.n),
      okText = L.catDelete, busyText = L.catDeleting, onOk = function()
        local at2
        for i, o in ipairs(cats.list) do if o == c then table.remove(cats.list, i); at2 = i; break end end
        index()
        if not save() then
          if at2 then table.insert(cats.list, at2, c) end
          index()
          gen = gen + 1
          return
        end
        local lib = ctx.library and ctx.library.lib
        if lib and lib.cat == c.key then lib.cat = nil end
        refresh()
        ctx.ui.toast(string.format(L.catDeleted, c.name))
      end })
  end)
  local o = ctx.overlays
  o.openList({ item = folderOf(c), cats = true, items = items, sel = math.min(sel or 1, #items), back = back })
end

-- Every category (none yet: how to make one). from: the category to select.
openManage = function(from)
  ensure()
  local items, sel = {}, 1
  for i, c in ipairs(cats.list) do
    items[#items + 1] = { text = c.name, fn = function() openFolder(c, nil, function() openManage(c) end) end }
    if c == from then sel = i end
  end
  if #items == 0 then items[1] = { text = L.catNoneYet, fn = function() ctx.ui.toast(L.catHowTo) end } end
  ctx.overlays.openList({ item = panelMeta(), cats = true, items = items, sel = sel,
                          back = function() ctx.settings.open("cats") end })
end

-- Each frame: the keyboard; the IDs not read yet, a few categories a frame (4 ms) while Home or the
-- library is up and the frame is not busy already; when the last is read, Home's Custom row.
-- (Read at once elsewhere, by a quick return to the library: Home's row is made all the same.)
local onHome = false
local function update()
  stepKeyboard()
  if onHome or (st.screen ~= "home" and st.screen ~= "library") or U.frameBusy() then return end
  if not loaded then ensure(); return end -- (the IDs from the next frame)
  local t0 = now_ms()
  for _, c in ipairs(cats.list) do
    if c.raw then readIds(c); if now_ms() - t0 >= 4 then break end end
  end
  if unread > 0 then return end
  onHome = true
  if #cats.list == 0 then return end
  ctx.home.rebuildCustom() -- (only a tab added: what is selected stays as it is)
end

-- After an error (index.lua's recovery): the keyboard is let go.
local function abort()
  if kb then
    kb = nil
    pcall(Keyboard.clear)
    ctx.input.setBlocked(false, "categories")
  end
end

return {
  all = function() readAll(); return cats.list end, ready = function() return loaded and unread == 0 end, isKey = isKey, name = nameOf, has = has, shownCounts = shownCounts,
  folders = folders, folderOf = folderOf, memberSet = memberSet, folderIcon = folderIcon, artOf = artOf, forget = forget, openFor = openFor, openFolder = openFolder,
  openManage = openManage, update = update, abort = abort, reload = function() loaded = true; load() end,
}

end
