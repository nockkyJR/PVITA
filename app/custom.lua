-- Customise (Options > Customise): give a title (a game, port, app, PSP or PS1 game) another name,
-- icon or background art, and put back the original.
--
-- Where it is kept, all user data that Rebuild cache leaves alone:
--   name        ux0:data/VitaHome/names.txt (titles.setName; applied to every scan by titles.lua)
--   icon        ux0:data/VitaHome/covers/<ID>.png (titles.lua's covers: any size, the middle square
--               is used). PNG only: Lua Player Plus's JPEG textures cannot be read pixel by pixel,
--               and an icon is (sampled down, corners rounded): that crashed the Vita (C2-12828-1)
--   background  ux0:data/VitaHome/backgrounds/<ID>.png or .jpg (background.lua's custom art)
-- <ID> is the title's ID in the lists: PSP_<DISC_ID> for a PSP or PS1 file. Files put there by hand
-- work the same way and show here as customised.
--
-- Pictures to choose from (PNG for an icon, PNG or JPG for a background): ux0:data/VitaHome/images (copied there over FTP, folders one level
-- down too) and ux0:picture (the Vita's photos and screenshots, A-Z, listed a few folders a frame). The chosen file is
-- copied, so it can be deleted afterwards. The rename uses the system keyboard (as the Game
-- Library's search); an empty name puts the title's own back.
--
-- A picture is checked before it is read (util.imageProblem): at most 2048 px a side and 6 MB, and
-- for an icon a real PNG by its first bytes (a JPEG named .png would be read pixel by pixel).
--
-- Exports: canCustomise, open, update, isCustomised, pictures, abort.

return function(ctx)

local U, st = ctx.util, ctx.st
local L, S = ctx.L, ctx.settings.S
local W, H, DATA_DIR = ctx.W, ctx.H, ctx.DATA_DIR
local text, textWidth, fitText, wrapText = U.text, U.textWidth, U.fitText, U.wrapText
local white, withAlpha, clamp, now_ms, log, exists = U.white, U.withAlpha, U.clamp, U.now_ms, U.log, U.exists
local IMG, F, WHITE = U.IMG, U.F, U.WHITE

local IMAGES_DIR = DATA_DIR .. "/images"
local PICTURE_DIR = "ux0:picture"
local COVERS_DIR, BG_DIR = DATA_DIR .. "/covers", DATA_DIR .. "/backgrounds"
local MAX_PICTURES = 400

local function canCustomise(it)
  return it ~= nil and not it.lib and type(it.id) == "string" and it.id:match("^[%w_]+$") ~= nil
end

local function imageExt(name)
  local ext = type(name) == "string" and name:match("%.(%w+)$")
  ext = ext and ext:lower()
  if ext == "png" then return "png" end
  if ext == "jpg" or ext == "jpeg" then return "jpg" end
  return nil
end

-- The files in dir named <id>.png / .jpg / .jpeg (any case): a title's custom icon or art (a .jpg
-- icon is never used, but it is cleared with the rest).
local function filesFor(dir, id)
  local out = {}
  if type(id) ~= "string" or id == "" or not System.doesDirExist(dir) then return out end
  for _, e in pairs(System.listDirectory(dir) or {}) do
    local base = not e.directory and type(e.name) == "string" and imageExt(e.name) and e.name:match("^(.+)%.%w+$")
    if base and base:upper() == id:upper() then out[#out + 1] = dir .. "/" .. e.name end
  end
  return out
end

-- The IDs a title's custom art can be under: its own, and a PSP file's disc ID (background.lua).
local function bgIds(it)
  local ids = { it.id }
  local shown = ctx.titles.shownId(it)
  if shown ~= "" and shown ~= it.id then ids[2] = shown end
  return ids
end

local function bgFiles(it)
  local out = {}
  for _, id in ipairs(bgIds(it)) do
    for _, p in ipairs(filesFor(BG_DIR, id)) do out[#out + 1] = p end
  end
  return out
end

local function hasIcon(it) return ctx.titles.coverPath(it.id) ~= nil end
local function hasBg(it) return #bgFiles(it) > 0 end
local function isCustomised(it)
  return ctx.titles.customName(it.id) ~= nil or hasIcon(it) or hasBg(it)
end

local function deleteAll(paths)
  local ok = true
  for _, p in ipairs(paths) do
    pcall(System.deleteFile, p)
    if exists(p) then ok = false; log("custom: could not delete " .. p) end
  end
  return ok
end

local function refreshIcon(it) ctx.titles.refreshCover(it) end
local function refreshBg(it)
  local cur = ctx.home.current()
  ctx.background.refresh(it.id, cur == it and it or nil)
  for _, id in ipairs(bgIds(it)) do if id ~= it.id then ctx.background.refresh(id) end end
end

---------------------------------------------------------------- pictures to choose from

-- The PNGs and JPGs in one folder ({ path, name, where } added to into, up to MAX_PICTURES), and
-- its folders queued for later ({ dir, depth, where }) while depth allows.
local function listFolder(dir, depth, where, into, queue, pngOnly)
  if #into >= MAX_PICTURES or not System.doesDirExist(dir) then return end
  local ok, entries = pcall(System.listDirectory, dir)
  if not ok or not entries then return end
  local subs = {}
  for _, e in pairs(entries) do
    if type(e.name) == "string" and e.name:sub(1, 1) ~= "." then
      if e.directory then subs[#subs + 1] = e.name
      elseif #into < MAX_PICTURES and (pngOnly and imageExt(e.name) == "png" or not pngOnly and imageExt(e.name)) then
        into[#into + 1] = { path = dir .. "/" .. e.name, name = e.name, where = where }
      end
    end
  end
  if depth > 0 then
    table.sort(subs)
    for _, d in ipairs(subs) do queue[#queue + 1] = { dir .. "/" .. d, depth - 1, where .. "/" .. d, pngOnly } end
  end
end

-- The pictures to choose from: ux0:data/VitaHome/images (and its folders) at once, A-Z; ux0:picture
-- a few folders a frame (scanStep): it can hold hundreds of photos in many folders, seconds of
-- listing on the Vita. files is the list the picker shows; the photos join it at the end.
-- ux0:picture as last listed, by pngOnly (true / false): kept for the session, as PVITA starts again
-- after every game and the Vita's own screenshots are taken outside it
local photoCache = {}

local function startPictures(pngOnly)
  local mine, q = {}, {}
  listFolder(IMAGES_DIR, 1, "images", mine, q, pngOnly)
  for _, d in ipairs(q) do listFolder(d[1], d[2], d[3], mine, {}, pngOnly) end
  table.sort(mine, function(a, b) return a.path:lower() < b.path:lower() end)
  local cached = photoCache[pngOnly == true]
  return { files = mine, photos = cached or {}, cached = cached ~= nil, pngOnly = pngOnly == true,
           queue = cached and {} or { { PICTURE_DIR, 3, "picture", pngOnly } }, t0 = now_ms() }
end

-- List folders of ux0:picture for about 6 ms. True when all are listed: the photos are then added
-- to files, A-Z (the Vita names a screenshot after its game, in a folder of its own).
local function scanStep(sc)
  local t0 = now_ms()
  while #sc.queue > 0 do
    local d = table.remove(sc.queue, 1)
    listFolder(d[1], d[2], d[3], sc.photos, sc.queue, d[4])
    if now_ms() - t0 >= 6 then return false end
  end
  if not sc.cached then
    table.sort(sc.photos, function(a, b)
      local na, nb = a.name:lower(), b.name:lower()
      if na ~= nb then return na < nb end
      return a.path < b.path
    end)
    photoCache[sc.pngOnly] = sc.photos
  end
  for _, f in ipairs(sc.photos) do
    if #sc.files >= MAX_PICTURES then break end
    sc.files[#sc.files + 1] = f
  end
  return true
end

-- Every picture at once (the simulator's checks); pngOnly: those an icon can be made from.
local function listPictures(pngOnly)
  local sc = startPictures(pngOnly)
  while not scanStep(sc) do end
  return sc.files
end

---------------------------------------------------------------- applying

-- Copy the picture in as the title's icon ("icon") or art ("bg"). True when it is in place.
local function apply(it, what, src)
  local dir = what == "icon" and COVERS_DIR or BG_DIR
  local ext = imageExt(src)
  if not ext or (what == "icon" and ext ~= "png") then return false end
  if not System.doesDirExist(dir) then pcall(System.createDirectory, dir) end
  local old = what == "icon" and filesFor(COVERS_DIR, it.id) or bgFiles(it)
  local dst = dir .. "/" .. it.id .. "." .. ext
  -- the old ones go first: a .png would win over the new .jpg
  if not deleteAll(old) then return false end
  if not U.copyFile(src, dst) then log("custom: could not copy " .. src .. " to " .. dst); return false end
  log("custom: " .. what .. " of " .. it.id .. " from " .. src)
  return true
end

local function restore(it, what)
  if what == "icon" then
    deleteAll(filesFor(COVERS_DIR, it.id))
    refreshIcon(it)
  elseif what == "bg" then
    deleteAll(bgFiles(it))
    refreshBg(it)
  end
  log("custom: " .. what .. " of " .. it.id .. " back to the original")
end

---------------------------------------------------------------- the rename keyboard

local kb = nil -- { it, at } while the system keyboard is up for a rename

local function startRename(it)
  if kb or not Keyboard or not Keyboard.start then return end
  local ok, err = pcall(Keyboard.start, L.custRenameTitle, it.title or "", 80, TYPE_DEFAULT, MODE_TEXT)
  if not ok then log("custom: keyboard: " .. tostring(err)); return end
  kb = { it = it, at = now_ms() }
  ctx.input.setBlocked(true, "custom")
end

local openPanel -- below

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
  local it = kb.it
  kb = nil
  ctx.input.setBlocked(false, "custom")
  if typed == nil then return end
  local had = ctx.titles.customName(it.id)
  ctx.titles.setName(it, typed)
  local now = ctx.titles.customName(it.id)
  if now then ctx.ui.toast(L.custRenamed)
  elseif had then ctx.ui.toast(L.custNameRestored) end
  -- the panel shows the new name (and Restore original, now that there is something to restore)
  local o = st.overlay
  if o and o.custom == it and not o.closing then openPanel(it, o.sel) end
end

---------------------------------------------------------------- the picture picker

local ROWS, ROW_H = 9, 30
local picker = nil -- the picker panel while it is open (its preview texture is freed with it)

local function freePreview(p)
  if p.preview then pcall(Graphics.freeImage, p.preview) end
  p.preview, p.previewFor, p.previewBad = nil, nil, nil
end

-- The picture of the selected row (nil on the Use the original row).
local function pickedFile(p)
  local i = p.sel - (p.original and 1 or 0)
  return p.files[i]
end

local function loadPreview(p)
  local f = pickedFile(p)
  if p.previewFor == p.sel then return end
  freePreview(p)
  p.previewFor = p.sel
  if not f then return end
  local why = U.imageProblem(f.path, p.what == "icon")
  if why then
    p.previewBad = true
    log("custom: " .. f.path .. ": " .. why)
    return
  end
  local ok, img = pcall(Graphics.loadImage, f.path)
  if ok and img then
    pcall(Graphics.setImageFilters, img, FILTER_LINEAR, FILTER_LINEAR)
    p.preview = img
    p.pw, p.ph = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
  else
    p.previewBad = true
    log("custom: " .. f.path .. " will not load")
  end
end

local function pickerChoose(p)
  local it = p.item
  local f = pickedFile(p)
  if not f then
    restore(it, p.what)
    ctx.ui.toast(L.custRestored)
    openPanel(it, p.from)
    return
  end
  loadPreview(p)
  if not p.preview then ctx.ui.toast(L.custBadImage); return end
  freePreview(p) -- before the icon or art is read again: one big texture at a time
  if not apply(it, p.what, f.path) then ctx.ui.toast(L.custSaveFailed); return end
  if p.what == "icon" then
    refreshIcon(it)
    ctx.ui.toast(L.custIconSet)
  else
    refreshBg(it)
    ctx.ui.toast(S.artBg and L.custBgSet or L.custBgOff)
  end
  openPanel(it, p.from)
end

local function pickerMove(p, d)
  local n = #p.files + (p.original and 1 or 0)
  if n == 0 then return end
  local sel = clamp(p.sel + d, 1, n)
  if sel ~= p.sel then p.sel, p.selAt = sel, now_ms() end
  if p.sel <= p.top then p.top = math.max(0, p.sel - 2)
  elseif p.sel > p.top + ROWS then p.top = p.sel - ROWS + (p.sel < n and 1 or 0) end
  p.top = clamp(p.top, 0, math.max(0, n - ROWS))
end

local function pickerInput(p, P)
  if P.up then pickerMove(p, -1) end
  if P.down then pickerMove(p, 1) end
  if P.left or P.l then pickerMove(p, -ROWS) end
  if P.right or P.r then pickerMove(p, ROWS) end
  if P.enter then pickerChoose(p)
  elseif P.back then openPanel(p.item, p.from)
  elseif P.tri then ctx.overlays.close() end
end

local function drawPicker(p, e)
  local ui = ctx.ui
  local hit = ui.hit
  local a = 255 * e
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 150 * e))
  hit(0, 0, W, H, function() openPanel(p.item, p.from) end)
  local mx, my = 180, 72 + 16 * (1 - e)
  Graphics.drawImage(mx, my, IMG.modal_l, white(a))
  hit(mx, my, mx + 600, my + 400, function() end)
  text(F.head, mx + 28, my + 26, fitText(F.head, p.what == "icon" and L.custPickIcon or L.custPickBg, 540), white(a))
  text(F.meta, mx + 28, my + 56, fitText(F.meta, p.item.title, 540), white(a * 0.6))

  -- the preview, on the left
  local n = #p.files + (p.original and 1 or 0)
  local bx, by, bw, bh = mx + 28, my + 92, 240, p.what == "icon" and 240 or 136
  if n > 0 then Graphics.fillRect(bx, bx + bw, by, by + bh, white(18 * e)) end
  if p.preview then
    local sc = math.min(bw / p.pw, bh / p.ph)
    local dw, dh = p.pw * sc, p.ph * sc
    Graphics.drawScaleImage(bx + (bw - dw) / 2, by + (bh - dh) / 2, p.preview, sc, sc, white(a))
    text(F.meta, bx, by + bh + 10, string.format("%d x %d", p.pw, p.ph), white(a * 0.6))
    if p.what == "icon" and p.pw ~= p.ph then
      text(F.meta, bx, by + bh + 28, fitText(F.meta, L.custIconHint, bw), white(a * 0.6))
    end
  elseif p.previewBad then
    local y = by + bh / 2 - 20
    for _, l in ipairs(wrapText(F.meta, L.custBadImage, bw - 20, 2)) do
      text(F.meta, bx + 10, y, l, white(a * 0.7)); y = y + 18
    end
  elseif not pickedFile(p) and p.original then
    U.drawIcon(p.item.icon or IMG.noicon, bx + bw / 2 - 48, by + bh / 2 - 48, 96, white(a * 0.35))
  end

  -- the list, on the right
  local lx, ly, lw = mx + 290, my + 92, 282
  if n == 0 and not p.scan then
    lx, lw = mx + 28, 540
    local y = ly
    for _, l in ipairs(wrapText(F.status, p.what == "icon" and L.custNoIcons or L.custNoImages, lw, 8)) do
      text(F.status, lx, y, l, white(a * 0.75)); y = y + 22
    end
  end
  for r = 1, ROWS do
    local i = p.top + r
    if i == n + 1 and p.scan then -- ux0:picture is still being listed
      text(F.status, lx, ly + (r - 1) * ROW_H + 6, L.custLoading, white(a * 0.5))
    end
    if i > n then break end
    local y = ly + (r - 1) * ROW_H
    local on = i == p.sel
    if on then Graphics.fillRect(lx - 8, lx + lw, y, y + ROW_H - 2, white(a * 0.92)) end
    local f = p.files[i - (p.original and 1 or 0)]
    local label = f and f.name or L.custUseOriginal
    local col = on and withAlpha(17, 17, 17, a) or white(a * (f and 0.85 or 1))
    text(F.status, lx, y + 6, fitText(F.status, label, f and lw - 96 or lw - 8), col)
    if f then
      local where = fitText(F.meta, f.where, 88)
      text(F.meta, lx + lw - 6 - textWidth(F.meta, where), y + 8, where,
           on and withAlpha(17, 17, 17, a * 0.6) or white(a * 0.4))
    end
    if e > 0.6 then
      hit(lx - 8, y, lx + lw, y + ROW_H - 2, function()
        if p.sel == i then pickerChoose(p) else p.sel, p.selAt = i, now_ms() end
      end)
    end
  end
  if n > ROWS then
    local trackH = ROWS * ROW_H
    local barH = math.max(20, trackH * ROWS / n)
    local y = ly + (trackH - barH) * (p.top / (n - ROWS))
    Graphics.fillRect(mx + 584, mx + 587, ly, ly + trackH, white(30 * e))
    Graphics.fillRect(mx + 584, mx + 587, y, y + barH, white(150 * e))
  end
  ui.drawHints({ { { ui.enterGlyph() }, L.select }, { { ui.backGlyph() }, L.back } }, mx + 600 - 24, my + 400 - 40, e)
end

local function openPicker(it, what, from)
  local sc = startPictures(what == "icon")
  local p = { kind = "custom_pick", item = it, what = what, from = from, sel = 1, top = 0, selAt = now_ms(),
              files = sc.files, scan = sc,
              original = (what == "icon" and hasIcon(it)) or (what == "bg" and hasBg(it)) or nil,
              draw = drawPicker, input = pickerInput }
  if picker then freePreview(picker) end
  picker = p
  ctx.overlays.open(p)
  ctx.input.panelChanged()
  log(string.format("custom: the %s of %s: %d pictures in images", what, it.id, #p.files))
end

---------------------------------------------------------------- the Customise panel

function openPanel(it, sel)
  local items = {}
  local function add(label, fn) items[#items + 1] = { text = label, fn = fn } end
  add(L.custRename, function() startRename(it) end)
  add(L.custIcon, function() openPicker(it, "icon", 2) end)
  add(L.custBg, function() openPicker(it, "bg", 3) end)
  if isCustomised(it) then
    add(L.custRestore, function()
      if ctx.titles.customName(it.id) then ctx.titles.setName(it, nil) end
      if hasIcon(it) then restore(it, "icon") end
      if hasBg(it) then restore(it, "bg") end
      ctx.ui.toast(L.custRestored)
      openPanel(it, 1)
    end)
  end
  ctx.titles.ensureIcon(it)
  ctx.overlays.openList({ item = it, custom = it, items = items, sel = math.min(sel or 1, #items),
                          back = function() ctx.overlays.openOptions(it, L.optCustomise) end })
end

ctx.overlays.addOptions(function(it, add)
  if canCustomise(it) then add(L.optCustomise, function() openPanel(it) end) end
end)

-- Each frame: the rename keyboard, the picker's preview (read once the selection has rested a
-- moment), and the preview freed once the picker is gone.
local function update()
  stepKeyboard()
  local p = picker
  if not p then return end
  if st.overlay ~= p or p.closing then
    freePreview(p)
    if st.overlay ~= p then picker = nil end
    return
  end
  if p.scan and scanStep(p.scan) then
    log(string.format("custom: %d pictures in all (ux0:picture listed in %d ms)", #p.files, now_ms() - p.scan.t0))
    p.scan = nil
  end
  if p.previewFor ~= p.sel and now_ms() - p.selAt >= 180 then loadPreview(p) end
end

-- After an error (index.lua's recovery): the picture's texture goes, the rename keyboard is let go.
local function abort()
  if picker then freePreview(picker); picker = nil end
  if kb then
    kb = nil
    pcall(Keyboard.clear)
    ctx.input.setBlocked(false, "custom")
  end
end

return {
  canCustomise = canCustomise, open = openPanel, update = update, isCustomised = isCustomised,
  pictures = listPictures, abort = abort,
}

end
