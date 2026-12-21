-- The full-screen game art behind the home screen and the library: finding it, loading it in the
-- background (Graphics.loadImageAsync, Lua Player Plus's one async slot), a small cache, the
-- cross-fade, and the colour fallback for titles without art.
--
-- The async slot is shared with the Homebrew screen (downloads, unzip), roms.lua (cover
-- downloads) and titles.lua (icons). This module starts a load only when none holds the slot
-- (HB.mod.busy(), roms.busy(), titles.iconBusy()); titles.lua starts an icon only while
-- wantsSlot() is false (the art first), and asyncIdle() is false from the
-- start of a load until the native operation has really ended, including a load it stopped
-- waiting for (see updateBackground).
--
-- A title's own art: ur0:appmeta/<ID>/pic0.png or a LiveArea bg*.png; a PSP ISO or EBOOT's is its
-- PIC1.PNG, copied out by psp.lua (psp.picPath; until then the title has none, and psp.lua calls
-- forget and request once it is there).
--
-- Custom art: ux0:data/VitaHome/backgrounds/<TITLEID>.png (or .jpg) is a title's art before its own
-- (a PSP file: the disc ID Information shows, ULUS10582.png, or its PSP_ ID; custom.lua writes it
-- under the ID and calls refresh(it)), and
-- ux0:data/VitaHome/wallpaper.png (or .jpg) is the background when game art is off or a title
-- has none. With Reduce motion on, the art does not drift and cross-fades in 150 ms.
--
-- A ROM's art (it.rom): its custom art, else roms.backgroundPath(it) (nil: none).
--
-- Limits: custom art and wallpapers over 2048 px a side or 6 MB are not read (util.imageProblem,
-- logged), and the cache keeps at most 5 backgrounds and BG_BUDGET bytes of texture (w x h x 4),
-- besides the ones on screen.
--
-- Exports: path, forget, request, update, artNow, setWantAt, draw, drawCover, hueColor, busy,
-- asyncIdle, reset, refresh, wallpaper.

return function(ctx)

local U, st = ctx.util, ctx.st
local S = ctx.settings.S
local W, H, DATA_DIR = ctx.W, ctx.H, ctx.DATA_DIR
local now_ms, log, exists, loadImage = U.now_ms, U.log, U.exists, U.loadImage
local clamp, easeOut, white, withAlpha, WHITE, IMG = U.clamp, U.easeOut, U.white, U.withAlpha, U.WHITE, U.IMG
local reducedMotion = U.reducedMotion

local bg = { cur = nil, curId = nil, prev = nil, fade = 1, start = 0 }
local bgCache, bgOrder = {}, {}
local bgWant, bgWantAt, bgLoading, bgLoadingAt = nil, 0, nil, 0
local bgAbandoned = nil -- { id, at }: a load given up on whose native operation still runs
local asyncBroken = false
local bgDiag = 0 -- how many background loads have been logged (kept short)
local retired = {} -- textures dropped by reset() while on screen: freed once they are not

-- backgrounds/<TITLEID>.png, listed once (reset() lists the folder again)
local OVERRIDE_DIR = DATA_DIR .. "/backgrounds"
local overrides = nil
local function overrideOf(id)
  if not overrides then
    overrides = {}
    if System.doesDirExist(OVERRIDE_DIR) then
      for _, e in pairs(System.listDirectory(OVERRIDE_DIR) or {}) do
        local name = not e.directory and type(e.name) == "string" and e.name
        local png = name and name:match("^([%w_]+)%.[pP][nN][gG]$")
        local tid = png or (name and name:match("^([%w_]+)%.[jJ][pP][eE]?[gG]$"))
        -- a .png and a .jpg for the same title: the .png
        if tid and (png or not overrides[tid:upper()]) then overrides[tid:upper()] = OVERRIDE_DIR .. "/" .. name end
      end
    end
  end
  local p = overrides[id:upper()]
  if p then
    local why = U.imageProblem(p)
    if why then
      log("bg " .. id .. ": custom art " .. p .. " not used: " .. why)
      overrides[id:upper()] = nil
      return nil
    end
  end
  return p
end

-- wallpaper.png / wallpaper.jpg: read the first time it is needed (nil: not looked for yet);
-- without the user's own, the built-in PVITA wallpaper (app0:/assets/wallpaper.jpg)
local wallTex = nil
-- The wallpaper's file, or nil, as wallpaper() would read it: the user's own (if it can be read),
-- else the built-in one or its custom art (ui/wallpaper.*: U.assetPath, as U.loadImage reads it).
local WALL_FILES = { DATA_DIR .. "/wallpaper.png", DATA_DIR .. "/wallpaper.jpg" }
local function wallPath()
  for _, p in ipairs(WALL_FILES) do
    if exists(p) and not U.imageProblem(p) then return p end
  end
  local builtin = "app0:/assets/wallpaper.jpg"
  local over = U.assetPath("wallpaper.jpg")
  if over and over ~= builtin and exists(over) and not U.imageProblem(over) then return over end
  return exists(builtin) and builtin or nil
end
-- (the async slot's item for the wallpaper, read ahead while idle: updateBackground)
local WALL = { id = "\0wallpaper" }
local wallTried = false
local function wallpaper()
  if wallTex == nil then
    wallTex = false
    for _, p in ipairs({ DATA_DIR .. "/wallpaper.png", DATA_DIR .. "/wallpaper.jpg", "app0:/assets/wallpaper.jpg" }) do
      if exists(p) then
        wallTex = loadImage(p) or false
        log("wallpaper: " .. p .. (wallTex and "" or " would not load"))
        if wallTex then break end
      end
    end
  end
  return wallTex or nil
end

local bgPathCache = {}
local function backgroundPath(it)
  if it.store then return U.assetPath("homebrew_bg.jpg") end
  if bgPathCache[it.id] ~= nil then return bgPathCache[it.id] or nil end
  local shown = ctx.titles.shownId(it)
  local over = overrideOf(it.id) or (shown ~= "" and shown ~= it.id and overrideOf(shown)) or nil
  if over then bgPathCache[it.id] = over; return over end
  local pic = it.psp and ctx.psp and ctx.psp.picPath(it)
  if pic then bgPathCache[it.id] = pic; return pic end
  if it.rom then
    local roms, rp = ctx.roms, nil
    if roms and roms.backgroundPath then
      local ok, r = pcall(roms.backgroundPath, it)
      if ok and type(r) == "string" and r ~= "" and not U.imageProblem(r) then rp = r end
    end
    bgPathCache[it.id] = rp or false
    return rp
  end
  local found = false
  local candidates = { "ur0:appmeta/" .. it.id .. "/pic0.png" }
  if not it.game then candidates[#candidates + 1] = "ux0:app/" .. it.id .. "/sce_sys/pic0.png" end
  for _, p in ipairs(candidates) do
    if exists(p) then found = p; break end
  end
  if not found then
    for _, dir in ipairs({ "ur0:appmeta/" .. it.id .. "/livearea/contents",
                           not it.game and ("ux0:app/" .. it.id .. "/sce_sys/livearea/contents") or nil }) do
      if dir and System.doesDirExist(dir) then
        for _, e in pairs(System.listDirectory(dir) or {}) do
          if e.name and e.name:lower():match("^bg.*%.png$") then found = dir .. "/" .. e.name; break end
        end
      end
      if found then break end
    end
  end
  bgPathCache[it.id] = found
  return found or nil
end

---------------------------------------------------------------- background loading

-- At most BG_MAX backgrounds and BG_BUDGET bytes of texture are kept (the ones on screen always).
local BG_MAX, BG_BUDGET = 5, 12 * 1024 * 1024
local bgBytes = {} -- id -> bytes of its cached texture

local function cacheBytes()
  local n = 0
  for _, id in ipairs(bgOrder) do n = n + (bgBytes[id] or 0) end
  return n
end

local function touchCache(id)
  for i, v in ipairs(bgOrder) do if v == id then table.remove(bgOrder, i); break end end
  bgOrder[#bgOrder + 1] = id
  local img = bgCache[id]
  if img and not bgBytes[id] then
    local ok, w, h = pcall(function() return Graphics.getImageWidth(img), Graphics.getImageHeight(img) end)
    bgBytes[id] = ok and w * h * 4 or 0
  end
  while #bgOrder > BG_MAX or (#bgOrder > 1 and cacheBytes() > BG_BUDGET) do
    local evicted = false
    for i, old in ipairs(bgOrder) do
      local tex = bgCache[old]
      if old ~= bg.curId and tex ~= bg.prev and tex ~= bg.cur and old ~= id then
        if tex then pcall(Graphics.freeImage, tex) end
        bgCache[old], bgBytes[old] = nil, nil
        table.remove(bgOrder, i)
        evicted = true
        break
      end
    end
    if not evicted then break end
  end
end

-- The same title again changes nothing, unless it had no art and now has (forget, then a load).
local function showBackground(id, img)
  if id == bg.curId and img == bg.cur then return end
  bg.prev, bg.prevId, bg.prevStart = bg.cur, bg.curId, bg.start
  bg.cur, bg.curId = img, id
  bg.fade, bg.start = 0, now_ms()
  for i = #retired, 1, -1 do
    local tex = retired[i]
    if tex ~= bg.cur and tex ~= bg.prev then pcall(Graphics.freeImage, tex); table.remove(retired, i) end
  end
end

local function requestBackground(it)
  -- behind a library tile, the art of the tile before it on its row (the row's last game), so
  -- coming back from the library never leaves art from another tab; Homebrew has its own wallpaper
  if it and it.catKey and ctx.categories then -- a category's folder: a game in it (categories.lua)
    it = ctx.categories.artOf(it.catKey)
  elseif it and it.lib and not it.store and st.screen ~= "library" then
    local row, prev = ctx.home.list(), nil
    for _, t in ipairs(row or {}) do
      if t == it then break end
      if not t.lib then prev = t end
    end
    it = prev
  elseif it and it.lib and not it.store then
    it = nil
  end
  if not it or not S.artBg then return end
  bgWant, bgWantAt = it, now_ms() + 140
end

-- The Homebrew screen has a download or unzip in the async slot.
local function storeBusy()
  local m = ctx.HB.mod
  return m ~= nil and m.busy ~= nil and m.busy() == true
end

-- roms.lua has a cover download in the slot, or titles.lua an icon: short, so the art waits for
-- it (no load on the frame).
local function romsBusy()
  local r, t = ctx.roms, ctx.titles
  return (r ~= nil and r.busy ~= nil and r.busy() == true) or (t ~= nil and t.iconBusy ~= nil and t.iconBusy() == true)
end

-- Tiles on screen still wait for their icons: they have the slot before the art (titles.lua).
local function iconsFirst()
  local t = ctx.titles
  return t ~= nil and t.iconsWanted ~= nil and t.iconsWanted() == true
end

-- A load we stopped waiting for still owns the slot until Lua Player Plus says it has ended;
-- then its texture (if it made one) is freed, and only then is the slot free again.
local function pollAbandoned()
  if not bgAbandoned or System.getAsyncState() == 0 then return end
  local res = System.getAsyncResult() -- no values at all when there is no texture
  local img = tonumber(res)
  if img then pcall(Graphics.freeImage, img) end
  log(string.format("bg %s: late async load %s after %d ms", bgAbandoned.id,
    img and "freed" or "ended", now_ms() - bgAbandoned.at))
  bgAbandoned = nil
end

-- pollOnly: finish what is in flight, start nothing (the Homebrew screen is in front).
local function updateBackground(pollOnly)
  pollAbandoned()
  if bgLoading then
    local st_ = System.getAsyncState()
    if st_ == 0 and now_ms() - bgLoadingAt > 4000 then
      -- async loader stuck: stop waiting and load this one directly (below, next frame). The
      -- native load still runs: pollAbandoned frees whatever it makes, and nothing new starts
      -- in the slot before that.
      log("async load timed out: " .. bgLoading.id)
      asyncBroken = true
      bgAbandoned = { id = bgLoading.id, at = bgLoadingAt }
      bgLoading = nil
      return
    end
    if st_ ~= 0 then
      local it = bgLoading
      bgLoading = nil
      local res = (st_ == 1) and System.getAsyncResult() or nil
      -- Lua Player Plus hands back the texture handle as a decimal string ("%i" of the pointer)
      local img = tonumber(res)
      if not img and bgDiag < 6 then
        bgDiag = bgDiag + 1
        log(string.format("bg %s: async state=%s result=%s (%s)", it.id, tostring(st_), tostring(res), type(res)))
      end
      if not img then
        -- the async loader gave nothing usable: load this one directly. Only if that works is
        -- async to blame (stop using it); a file neither can read (a system app's pic0.png,
        -- still encrypted) leaves async on, or every later background loads on the frame.
        img = loadImage((it == WALL and wallPath() or backgroundPath(it)) or "")
        if img then asyncBroken = true end
        if bgDiag < 6 then log("bg " .. it.id .. ": direct load " .. (img and "ok, async off" or "failed, unreadable file")) end
      end
      if it == WALL then
        -- read ahead: kept unless wallpaper() read it on its own meanwhile
        if img and wallTex == nil then
          pcall(Graphics.setImageFilters, img, FILTER_LINEAR, FILTER_LINEAR)
          wallTex = img
          log(string.format("wallpaper: read ahead in %d ms", now_ms() - bgLoadingAt))
        elseif img then
          pcall(Graphics.freeImage, img)
        end
        return
      end
      if img then
        pcall(Graphics.setImageFilters, img, FILTER_LINEAR, FILTER_LINEAR)
        bgCache[it.id] = img
        touchCache(it.id)
      else
        bgCache[it.id] = false
      end
      if bgWant == it then showBackground(it.id, img or nil); bgWant = nil end
    end
    return
  end

  if pollOnly then return end
  if not bgWant then
    -- idle: the wallpaper read ahead in the slot (~140 ms on the frame that first needed it: a
    -- ROM, a title with no art, art off), from the splash on (Home may open on a ROM), when it can
    -- be needed at all
    if wallTex == nil and not wallTried and not asyncBroken and not bgAbandoned
       and not storeBusy() and not romsBusy() and not iconsFirst() and (not S.artBg or #(st.allRoms or {}) > 0) then
      wallTried = true
      local path = wallPath()
      if path and pcall(Graphics.loadImageAsync, path) then bgLoading, bgLoadingAt = WALL, now_ms() end
    end
    return
  end
  if now_ms() < bgWantAt then return end
  local it = bgWant
  if bgCache[it.id] ~= nil then
    showBackground(it.id, bgCache[it.id] or nil)
    if bgCache[it.id] then touchCache(it.id) end
    bgWant = nil
    return
  end
  local path = backgroundPath(it)
  if path and (romsBusy() or iconsFirst()) and not asyncBroken then return end -- next frame, once the slot is free
  if not path then
    if bgDiag < 6 then bgDiag = bgDiag + 1; log("bg " .. it.id .. ": no art found") end
    bgCache[it.id] = false
    showBackground(it.id, nil)
    bgWant = nil
    return
  end
  -- the slot is the store's while it downloads or unzips: load this one directly then
  local ok = not asyncBroken and not bgAbandoned and not storeBusy() and pcall(Graphics.loadImageAsync, path)
  if ok then
    bgLoading, bgLoadingAt = it, now_ms()
  else
    local img = loadImage(path)
    bgCache[it.id] = img or false
    if img then touchCache(it.id) end
    showBackground(it.id, img)
    bgWant = nil
  end
end

-- The art for one title right now (for the launch screen): cached, or loaded on the spot.
-- The title's art now: the one on screen or cached, else loaded here. The second value is true
-- when it was loaded here: the caller owns that texture and frees it if it is not used up.
local function artNow(it)
  if bg.curId == it.id and bg.cur then return bg.cur, false end
  if bgCache[it.id] then return bgCache[it.id], false end
  if bgCache[it.id] == false or bgLoading then return nil, false end
  local path = backgroundPath(it)
  local img = path and loadImage(path) or nil
  return img, img ~= nil
end

-- Forget where a title's art was (it moved between Games and Apps, which look in different places;
-- a PSP game's PIC1 has been copied out). True when it had been found to have none.
local function forget(id)
  bgPathCache[id] = nil
  if bgCache[id] == false then bgCache[id] = nil; return true end
  return false
end

-- Wait before asking for the first art (the boot sets this to 0 once the home rows exist).
local function setWantAt(t) bgWantAt = t end

-- A background load (or one given up on) holds the async slot.
local function busy() return bgLoading ~= nil or bgAbandoned ~= nil end

-- Art due now (or the wallpaper to read ahead) that would load in the slot: titles.lua starts no
-- icon then, so the art waits for at most the one icon in flight. asyncOk: the slot works.
local function wantsSlot()
  if asyncBroken or bgAbandoned or iconsFirst() then return false end
  if bgWant then return now_ms() >= bgWantAt and bgCache[bgWant.id] == nil end
  return wallTex == nil and not wallTried and (not S.artBg or #(st.allRoms or {}) > 0)
end
local function asyncOk() return not asyncBroken end
-- titles.lua's icon load is stuck in the slot: the art loads on the frame from now (as after its own)
local function asyncFailed() asyncBroken = true end

---------------------------------------------------------------- drawing

local function hueColor(id, light)
  local h = 0
  for i = 1, #id do h = (h * 31 + id:byte(i)) % 360 end
  local c = light and 0.45 or 0.16
  local x = c * (1 - math.abs((h / 60) % 2 - 1))
  local r, g, b
  if h < 60 then r, g, b = c, x, 0 elseif h < 120 then r, g, b = x, c, 0
  elseif h < 180 then r, g, b = 0, c, x elseif h < 240 then r, g, b = 0, x, c
  elseif h < 300 then r, g, b = x, 0, c else r, g, b = c, 0, x end
  return math.floor(r * 255), math.floor(g * 255), math.floor(b * 255)
end

-- The library's dim (drawBackground's dim) is drawn into the colours of the layers under it, not
-- as a full-screen rectangle over them: one screen less for the GPU to fill each frame (the
-- library's scrolling: ~1 ms of ~8 of the frame's finish on the Vita). The same picture but the
-- rectangle's own tint, (8, 9, 14) at most, on black.
local tintK = 1 -- 1 - dim / 255 while drawBackground draws
local function tinted(r, g, b, a)
  local k = tintK
  if k == 1 then return withAlpha(r, g, b, a) end
  return withAlpha(math.floor(r * k + 0.5), math.floor(g * k + 0.5), math.floor(b * k + 0.5), a)
end

local function drawCover(img, alpha, s)
  local iw, ih = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
  local sc = math.max(W * s / iw, H * s / ih)
  local dw, dh = iw * sc, ih * sc
  Graphics.drawScaleImage((W - dw) / 2, (H - dh) / 2, img, sc, sc, tinted(255, 255, 255, alpha))
end

local function drawBackgroundImage(img, id, alpha, t0)
  local a = math.floor(255 * alpha)
  if a <= 0 then return end
  if img then
    -- slow push-in, like the console's home screen art (none with Reduce motion)
    drawCover(img, a, reducedMotion() and 1 or 1.04 - 0.04 * easeOut((now_ms() - t0) / 14000))
  elseif id then
    local wp = wallpaper()
    if wp then drawCover(wp, a, 1); return end
    local r, g, b = hueColor(id, false)
    Graphics.fillRect(0, W, 0, H, tinted(r, g, b, a))
    local r2, g2, b2 = hueColor(id, true)
    Graphics.fillCircle(W * 0.74, H * 0.38, 210, tinted(r2, g2, b2, a * 0.35))
  end
end

local function drawBackground(dim)
  tintK = 1 - (dim or 0) / 255
  if S.artBg then
    local dt = now_ms() - bg.start
    bg.fade = clamp(dt / (reducedMotion() and 150 or 450), 0, 1)
    -- cross-fade: the previous art stays underneath until the new one is fully in
    if bg.fade < 1 then drawBackgroundImage(bg.prev, bg.prevId, 1, bg.prevStart or 0) end
    drawBackgroundImage(bg.cur, bg.curId, bg.fade, bg.start)
  else
    local wp = wallpaper()
    if wp then
      drawCover(wp, 255, 1)
    else
      Graphics.drawScaleImage(0, 0, IMG.splash_bg, 2, 2, tinted(255, 255, 255, 255))
      Graphics.fillRect(0, W, 0, H, tinted(6, 6, 20, 120))
    end
  end
  tintK = 1
  Graphics.drawScaleImage(0, 0, IMG.shade, 2, 2) -- half size, see make_assets.py
end

-- Rebuild cache: forget every art path, the cached art and the custom art lists (the folders are
-- read again), and the wallpaper. Art on screen stays until the next title's art replaces it.
-- Call only while busy() is false.
local function reset()
  for _, img in pairs(bgCache) do
    if img then
      if img == bg.cur or img == bg.prev then retired[#retired + 1] = img
      else pcall(Graphics.freeImage, img) end
    end
  end
  for k in pairs(bgCache) do bgCache[k] = nil end
  for k in pairs(bgBytes) do bgBytes[k] = nil end
  for i = #bgOrder, 1, -1 do bgOrder[i] = nil end
  for k in pairs(bgPathCache) do bgPathCache[k] = nil end
  overrides = nil
  bg.curId, bgWant = nil, nil -- the next request shows its art again, even for the same title
  if wallTex then pcall(Graphics.freeImage, wallTex) end
  wallTex, wallTried = nil, false
end

-- A title's custom art was added, changed or removed (custom.lua): list backgrounds/ again, forget
-- its art (a texture on screen stays until the new art replaces it) and show the new art at once
-- when the title is the one in front (show: the item).
local function refresh(id, show)
  overrides = nil
  bgPathCache[id] = nil
  local img = bgCache[id]
  if img then
    if img == bg.cur or img == bg.prev then retired[#retired + 1] = img else pcall(Graphics.freeImage, img) end
    for i, v in ipairs(bgOrder) do if v == id then table.remove(bgOrder, i); break end end
  end
  bgCache[id], bgBytes[id] = nil, nil
  if bg.curId == id then bg.curId = nil end
  if show then requestBackground(show); bgWantAt = 0 end
end

-- Still: the art on screen is neither fading in nor in its slow push-in (index.lua then need not draw
-- it again).
local function still()
  if not S.artBg then return true end
  return now_ms() - bg.start >= ((reducedMotion() or not bg.cur) and 450 or 14000)
end

return {
  refresh = refresh, still = still,
  path = backgroundPath, forget = forget, request = requestBackground, update = updateBackground, artNow = artNow,
  setWantAt = setWantAt, busy = busy, asyncIdle = function() return not busy() end, wantsSlot = wantsSlot, asyncOk = asyncOk, asyncFailed = asyncFailed,
  draw = drawBackground, drawCover = drawCover, hueColor = hueColor, reset = reset, wallpaper = wallpaper,
}

end
