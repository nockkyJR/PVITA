-- The quick menu: START on the home screen and in the Game Library (not over a panel, on the
-- Homebrew screen or during the splash). A panel slides up from the bottom (it fades in place
-- with Reduce motion) with a row of items; the focused item's name, a line about it and, for some,
-- what it shows sit above the row. Pad: left/right along the row, up into Recently played,
-- Enter to use, Circle/back (or START) to close. Touch: a tap focuses an item, a tap on the
-- focused item uses it; a tap above the panel closes it.
--
-- Items, all real: Home, Recently played (the last titles launched, launchable), Battery &
-- storage (the status bar's reading and ux0: free/total), Wi-Fi (on/off and connected/connecting through wifi.lua), Settings,
-- Downloads (the Vita's download queue, downloads.lua: what PKGj queued, with progress), the Vita's Photos, Music,
-- Video and Trophies apps (System.executeUri: Lua Player Plus's sceAppMgrLaunchAppByUri(0xFFFFF,
-- uri), then System.exit(), as a game launch does), Standby, Power off, Restart (each asks first,
-- Cancel selected) and Exit to LiveArea (System.exit()).
--
-- Also here: the yes/no question box both this menu and Settings use (newConfirm, drawConfirm,
-- confirmInput) and Rebuild cache (rebuildCache: deletes util.CACHE_FILES, scans again).
--
-- The open menu is ctx.st.overlay (overlays.lua opens, eases and closes it; it calls o.draw and
-- o.input): { kind = "quick", sel (item index), level ("bar" or "recent": focus in the
-- Recently played icons), rsel, recent (titles), free, total (bytes on ux0:, nil if unreadable),
-- storageAt, resumes, confirm, wifi (wifi.lua's last answer, read when Wi-Fi is first focused;
-- false: it could not be read) }.
--
-- Exports: open, ITEMS, URIS, newConfirm, drawConfirm, confirmInput, rebuildCache, readStorage,
-- formatBytes.

return function(ctx)

local U, st, HB = ctx.util, ctx.st, ctx.HB
local L = ctx.L
local W, H = ctx.W, ctx.H
local text, textWidth, textCentered, fitText, wrapText = U.text, U.textWidth, U.textCentered, U.fitText, U.wrapText
local white, withAlpha, clamp, easeOut, now_ms, log = U.white, U.withAlpha, U.clamp, U.easeOut, U.now_ms, U.log
local IMG, F, DARK = U.IMG, U.F, U.DARK

local SHEET_H = 232             -- the panel, from the bottom of the screen
local CELL, GROUP_GAP = 62, 24  -- the row of items: cell width, gap between groups
local RECENT_MAX, RECENT_SIZE, RECENT_STEP = 7, 60, 76
local STORAGE_MS = 10000        -- ux0: free space is read again this often while the menu is open

-- Vita system apps opened by URI. Sources: photo:, music:, pstc: (Trophies, NPXS10008) are what
-- other Vita launchers send for those apps; video:browse?category=ALL is listed by the
-- vita-uriCaller tool. No URI for Content Manager could be confirmed, so it is not offered.
local URIS = { photos = "photo:", music = "music:", video = "video:browse?category=ALL", trophies = "pstc:" }

-- name / desc: keys in L. power: System.<power> after a yes to ask. In Lua Player Plus,
-- System.standby is scePowerRequestSuspend (sleep), System.shutdown is scePowerRequestStandby
-- (power off) and System.reboot is scePowerRequestColdReset.
local ITEMS = {
  { id = "home", icon = "qm_home", group = 1, name = "qmHome", desc = "qmHomeDesc" },
  { id = "recent", icon = "qm_recent", group = 1, name = "qmRecent", desc = "qmRecentDesc" },
  { id = "power", icon = "qm_battery", group = 1, name = "qmPower", desc = "qmPowerDesc" },
  { id = "wifi", icon = "qm_wifi", group = 1, name = "qmWifi" },
  { id = "settings", icon = "qm_settings", group = 1, name = "settings", desc = "qmSettingsDesc" },
  { id = "downloads", icon = "qm_downloads", group = 1, name = "qmDownloads" },
  { id = "photos", icon = "qm_photos", group = 2, name = "qmPhotos", uri = URIS.photos },
  { id = "music", icon = "qm_music", group = 2, name = "qmMusic", uri = URIS.music },
  { id = "video", icon = "qm_video", group = 2, name = "qmVideo", uri = URIS.video },
  { id = "trophies", icon = "qm_trophies", group = 2, name = "qmTrophies", uri = URIS.trophies },
  { id = "standby", icon = "qm_standby", group = 3, name = "qmStandby", desc = "qmStandbyDesc",
    power = "standby", ask = "askStandby", body = "askStandbyBody" },
  { id = "poweroff", icon = "qm_power", group = 3, name = "qmPowerOff", desc = "qmPowerOffDesc",
    power = "shutdown", ask = "askPowerOff", body = "askCloseBody" },
  { id = "restart", icon = "qm_restart", group = 3, name = "qmRestart", desc = "qmRestartDesc",
    power = "reboot", ask = "askRestart", body = "askCloseBody" },
  { id = "exit", icon = "qm_exit", group = 3, name = "qmExit", desc = "qmExitDesc" },
}
local ROW_W = #ITEMS * CELL + (ITEMS[#ITEMS].group - 1) * GROUP_GAP
local ROW_X = math.floor((W - ROW_W) / 2)

local function cellX(i) return ROW_X + (i - 1) * CELL + (ITEMS[i].group - 1) * GROUP_GAP end

---------------------------------------------------------------- reading the system

local function formatBytes(b)
  if b >= 1024 ^ 3 then return string.format("%.1f GB", b / 1024 ^ 3) end
  return string.format("%d MB", math.floor(b / 1024 ^ 2 + 0.5))
end

-- ux0: free and total bytes (System.getFreeSpace / getTotalSpace), nil when unreadable.
local function readStorage()
  local okF, free = pcall(System.getFreeSpace, "ux0:")
  local okT, total = pcall(System.getTotalSpace, "ux0:")
  if okF and okT and type(free) == "number" and type(total) == "number" and total > 0
     and free >= 0 and free <= total then
    return free, total
  end
  return nil, nil
end

local function refreshStorage(o)
  o.free, o.total = readStorage()
  o.storageAt, o.resumes = now_ms(), ctx.ui.status.resumes
end

-- The last titles launched that are still installed, newest first.
local function recentTitles()
  local out, titles = {}, ctx.titles
  for _, id in ipairs(titles.readRecent()) do
    local it = titles.find(id)
    if it and not titles.isHidden(id) then out[#out + 1] = it end -- hidden: out of sight here too
    if #out >= RECENT_MAX then break end
  end
  return out
end

---------------------------------------------------------------- the question box

-- A yes/no question: title, body (wrapped), the yes button's label, onYes(). Cancel is selected
-- first. The owner draws it with drawConfirm, passes input to confirmInput while it is up, and
-- drops it once c.done is set.
local function newConfirm(title, body, yes, onYes)
  return { title = title, body = body, yes = yes, onYes = onYes, sel = 1, t0 = now_ms(), done = false }
end

local function answer(c, yes)
  if c.done then return end
  c.done = true
  if yes then c.onYes() end
end

local BOX_W, BOX_H, BTN_W = 480, 210, 200

local function drawConfirm(c, e)
  if c.done then return end
  local hit = ctx.ui.hit
  local k = easeOut((now_ms() - c.t0) / 160) * (e or 1)
  local a = 255 * k
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 110 * k))
  hit(0, 0, W, H, function() answer(c, false) end)
  local x, y = (W - BOX_W) / 2, (H - BOX_H) / 2 + (U.reducedMotion() and 0 or 10 * (1 - k))
  Graphics.drawScaleImage(x, y, IMG.modal_s, BOX_W / 560, BOX_H / 300, white(a))
  hit(x, y, x + BOX_W, y + BOX_H, function() end)
  textCentered(F.head, W / 2, y + 26, fitText(F.head, c.title, BOX_W - 48), white(a))
  local lines = wrapText(F.status, c.body or "", BOX_W - 64, 3)
  for i, l in ipairs(lines) do textCentered(F.status, W / 2, y + 66 + (i - 1) * 21, l, white(a * 0.7)) end
  local by = y + BOX_H - 62
  for i, label in ipairs({ L.cancel, c.yes }) do
    local bx = W / 2 + (i == 1 and -(BTN_W + 10) or 10)
    local on = (c.sel == i)
    Graphics.drawScaleImage(bx, by, IMG.rowsel_s, BTN_W / 272, 1, on and white(a) or white(a * 0.14))
    textCentered(F.label, bx + BTN_W / 2, by + 20 - F.label.size / 2 - 2, fitText(F.label, label, BTN_W - 20),
      on and withAlpha(17, 17, 17, a) or white(a * 0.9))
    hit(bx, by, bx + BTN_W, by + 40, function() c.sel = i; answer(c, i == 2) end)
  end
end

local function confirmInput(c, P)
  if c.done then return end
  if P.left then c.sel = 1 end
  if P.right then c.sel = 2 end
  if P.enter then answer(c, c.sel == 2)
  elseif P.back or P.start then answer(c, false) end
end

---------------------------------------------------------------- actions

local function close() ctx.overlays.close() end

local function launchRecent(o, it)
  close()
  log("quick menu: launch " .. it.id)
  ctx.splash.launch(it)
end

local function activate(o)
  local item = ITEMS[o.sel]
  local id = item.id
  if id == "home" then
    close()
    if st.screen == "library" then ctx.library.close() end
  elseif id == "recent" then
    if #o.recent > 0 then o.level, o.rsel = "recent", clamp(o.rsel or 1, 1, #o.recent) end
  elseif id == "power" then
    refreshStorage(o)
    ctx.ui.refreshStatus()
  elseif id == "wifi" then
    local was = o.wifi or ctx.wifi.query()
    if not was then o.wifi = false; ctx.ui.toast(L.wifiFailed); return end
    if was.blocked then o.wifi = was; ctx.ui.toast(L.wifiFailed); return end
    local want = not was.on
    local a, why = ctx.wifi.set(want)
    o.wifi = a or false
    log("quick menu: wifi " .. (want and "on" or "off") .. ": " .. (a and a.raw or tostring(why)))
    ctx.ui.toast((a and a.switched) and (want and L.wifiTurnedOn or L.wifiTurnedOff) or L.wifiFailed)
    ctx.ui.refreshStatus()
  elseif id == "settings" then
    ctx.settings.open() -- takes the overlay's place
  elseif item.uri then
    -- The Vita closes Vita Home to open these, and while Vita Home runs it first asks ("The
    -- following application will close"). Quitting right after the request, like a game launch
    -- (splash.lua), opens the app straight away.
    local ok, err = pcall(System.executeUri, item.uri)
    log("quick menu: executeUri " .. item.uri .. (ok and "" or ": " .. tostring(err)))
    if ok then System.exit(); return end
    close()
    ctx.ui.toast(L.launchFailed)
  elseif item.power then
    o.confirm = newConfirm(L[item.ask], L[item.body], L[item.name], function()
      log("quick menu: " .. item.power)
      close()
      local ok, err = pcall(System[item.power])
      if not ok then log("quick menu: " .. item.power .. ": " .. tostring(err)) end
    end)
  elseif id == "exit" then
    log("quick menu: exit to LiveArea")
    System.exit()
  end
end

-- Another cell focused (a tap on the focused one acts, so a finger held on this one does nothing
-- more: input.panelChanged).
local function focus(o, i)
  if i == o.sel then return end
  ctx.input.panelChanged()
  o.sel, o.level = i, "bar"
  if ITEMS[i].id == "power" then refreshStorage(o) end
end

---------------------------------------------------------------- drawing

local function drawRecent(o, x, y, a)
  local hit = ctx.ui.hit
  local titles = ctx.titles
  if #o.recent == 0 then return end
  local kk = RECENT_SIZE / ctx.home.BIG
  for i, it in ipairs(o.recent) do
    local ix = x + (i - 1) * RECENT_STEP
    local on = o.level == "recent" and o.rsel == i
    if on then Graphics.drawScaleImage(ix - 24 * kk, y - 24 * kk, IMG.shadow, kk, kk, white(a * 0.9)) end
    U.drawIcon(titles.iconOf(it), ix, y, RECENT_SIZE, white(a * ((o.level ~= "recent" or on) and 1 or 0.55)))
    if on then Graphics.drawScaleImage(ix - 8 * kk, y - 8 * kk, IMG.selframe, kk, kk, white(a)) end
    hit(ix, y, ix + RECENT_SIZE, y + RECENT_SIZE, function()
      if o.confirm then return end
      if o.level == "recent" and o.rsel == i then launchRecent(o, it)
      else o.sel, o.level, o.rsel = 2, "recent", i end
    end)
  end
end

-- Up to three downloads side by side, in queue order: name, a bar, "12.0 / 117.0 MB" and the
-- state with the percent. Finished ones are not listed (downloads.lua), so the next comes up.
-- Read every second while shown.
local DL_SHOWN, DL_W, DL_GAP = 3, 280, 20
local DL_STATE = { waiting = "dlWaiting", downloading = "dlDownloading", installing = "dlInstalling",
                   paused = "dlPaused" }

local function drawDownloads(o, x, y, a, all)
  local D = ctx.downloads
  for i = 1, math.min(DL_SHOWN, #all) do
    local it = all[i]
    local dx = x + (i - 1) * (DL_W + DL_GAP)
    local pct = D.percent(it)
    local active = it.state == "downloading"
    text(F.label, dx, y, fitText(F.label, it.update and string.format(L.dlUpdate, it.name) or it.name, DL_W), white(a))
    Graphics.fillRect(dx, dx + DL_W, y + 32, y + 38, white(a * 0.16))
    if it.done > 0 then
      Graphics.fillRect(dx, dx + math.max(2, DL_W * it.done / math.max(1, it.total)), y + 32, y + 38,
        active and withAlpha(72, 144, 255, a) or white(a * 0.6))
    end
    local right = L[DL_STATE[it.state] or "dlPaused"] .. "  ·  " .. pct .. "%"
    local rw = textWidth(F.status, right)
    text(F.status, dx, y + 46, fitText(F.status, D.formatProgress(it.done, it.total), DL_W - rw - 12), white(a * 0.7))
    text(F.status, dx + DL_W - rw, y + 46, right, active and white(a) or white(a * 0.7))
  end
end

local function drawPower(o, x, y, a)
  local ui = ctx.ui
  local s = ui.readStatus()
  if now_ms() - (o.storageAt or 0) > STORAGE_MS or o.resumes ~= ui.status.resumes then refreshStorage(o) end
  -- battery: the big number, the icon and its state beside it
  text(F.status, x, y, L.battery, white(a * 0.6))
  local bx
  if s.pct then
    local big = s.pct .. "%"
    text(F.title, x, y + 18, big, s.low and withAlpha(255, 92, 92, a) or white(a))
    bx = x + textWidth(F.title, big) + 14
  else -- "—%", the dash drawn (the Vita's fonts may not have it)
    Graphics.fillRect(x, x + 20, y + 40, y + 44, white(a))
    text(F.title, x + 24, y + 18, "%", white(a))
    bx = x + 24 + textWidth(F.title, "%") + 14
  end
  ui.drawBattery(bx, y + 36, s)
  local sx = bx + 34
  if s.charging then
    local bolt = IMG.st_bolt
    Graphics.drawImage(bx + 30, y + 35, bolt, withAlpha(120, 220, 140, a))
    sx = sx + Graphics.getImageWidth(bolt) + 4
  end
  text(F.status, sx, y + 34, s.pct and (s.charging and L.charging or L.onBattery) or L.unavailable, white(a * 0.8))
  -- storage: ux0: free of total, and a bar of what is used
  local mx = x + 380
  text(F.status, mx, y, L.memCard, white(a * 0.6))
  if o.free then
    text(F.label, mx, y + 26, string.format(L.storageFree, formatBytes(o.free), formatBytes(o.total)), white(a))
    local bw = 320
    local used = 1 - o.free / o.total
    Graphics.fillRect(mx, mx + bw, y + 54, y + 60, white(a * 0.16))
    Graphics.fillRect(mx, mx + math.max(2, bw * used), y + 54, y + 60, white(a * 0.85))
  else
    text(F.label, mx, y + 26, L.unavailable, white(a * 0.8))
  end
end

-- The panel is see-through (65 %) so the art behind blends in; what Home and the Game Library
-- draw under it (titles, tiles, hints) fades as it rises (cover), so only the art shows there.
local PANEL_ALPHA = 166

-- How far the open quick menu has risen (0 to 1, its ease) and the panel's top once open.
local function cover()
  local o = st.overlay
  if not (o and o.kind == "quick") then return 0, H end
  return ctx.overlays.ease(o), H - SHEET_H
end

local function drawQuick(o, e)
  local ui = ctx.ui
  local hit = ui.hit
  if o.confirm and o.confirm.done then o.confirm = nil end
  local reduced = U.reducedMotion()
  -- slides up; with Reduce motion it fades in place
  local y0 = H - SHEET_H * (reduced and 1 or e)
  local a = 255 * (reduced and e or 1)
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 120 * e))
  hit(0, 0, W, H, function() close() end)
  Graphics.fillRect(0, W, y0, H, withAlpha(18, 20, 28, PANEL_ALPHA * (reduced and e or 1)))
  Graphics.fillRect(0, W, y0, y0 + 1, white(a * 0.16))
  hit(0, y0, W, H, function() end) -- taps on the panel itself don't close it

  local item = ITEMS[o.sel]
  text(F.head, 40, y0 + 18, L[item.name], white(a))
  local desc
  if item.id == "recent" then
    if #o.recent == 0 then desc = L.qmRecentNone
    elseif o.level == "recent" then desc = o.recent[o.rsel].title
    else desc = L.qmRecentDesc end
  elseif item.uri then
    desc = string.format(L.qmSysApp, L[item.name])
  elseif item.id == "downloads" then
    local all = ctx.downloads.list(true)
    desc = #all == 0 and L.qmDownloadsNone
      or #all > DL_SHOWN and string.format(L.qmDownloadsMore, #all, #all - DL_SHOWN)
      or string.format(L.qmDownloadsSome, #all)
  elseif item.id == "wifi" then
    if o.wifi == nil then o.wifi = ctx.wifi.query() or false end
    local w = o.wifi
    if not w then desc = L.qmWifiNone
    elseif w.blocked then desc = L.qmWifiBlocked
    elseif not w.on then desc = L.qmWifiOff
    else -- on: the live link (cheap, no file I/O), falling back to the plain "on"
      local lk = ctx.wifi.link and ctx.wifi.link()
      desc = lk == "up" and L.qmWifiConnected or lk == "connecting" and L.qmWifiConnecting or nil
      desc = desc or L.qmWifiOn
    end
  else
    desc = L[item.desc]
  end
  text(F.status, 40, y0 + 50, fitText(F.status, desc, W - 80), white(a * 0.7))
  local useLabel = ((item.id == "recent" and o.level == "recent") or item.uri or item.id == "settings")
    and L.open or L.select
  ui.drawHints({ { { ui.backGlyph() }, L.close }, { { ui.enterGlyph() }, useLabel } }, W - 30, y0 + 20, a / 255)

  if item.id == "recent" then drawRecent(o, 40, y0 + 78, a)
  elseif item.id == "power" then drawPower(o, 40, y0 + 80, a)
  elseif item.id == "downloads" then drawDownloads(o, 40, y0 + 82, a, ctx.downloads.list(true)) end

  -- the row of items
  local cy = y0 + SHEET_H - 46
  for i, it in ipairs(ITEMS) do
    local x = cellX(i)
    local cx = x + CELL / 2
    if i > 1 and ITEMS[i - 1].group ~= it.group then
      Graphics.fillRect(x - GROUP_GAP / 2 - 1, x - GROUP_GAP / 2, cy - 16, cy + 16, white(a * 0.16))
    end
    local on = (i == o.sel)
    local img = IMG[it.icon]
    if it.id == "wifi" and o.wifi and not o.wifi.on then img = IMG.qm_wifi_off end
    local iw, ih = Graphics.getImageWidth(img), Graphics.getImageHeight(img)
    if on then
      Graphics.fillCircle(cx, cy, 27, white(o.level == "recent" and a * 0.25 or a * 0.95))
    end
    local tint = (on and o.level ~= "recent") and withAlpha(17, 17, 17, a) or white(a * (on and 1 or 0.72))
    Graphics.drawImage(cx - iw / 2, cy - ih / 2, img, tint)
    hit(x, cy - 30, x + CELL, cy + 30, function()
      if o.confirm then return end
      if o.sel == i and o.level == "bar" then activate(o) else focus(o, i) end
    end)
  end

  if o.confirm then drawConfirm(o.confirm, e) end
end

---------------------------------------------------------------- input

local function quickInput(o, P)
  if o.confirm then
    if o.confirm.done then o.confirm = nil else confirmInput(o.confirm, P) end
    return
  end
  if o.level == "recent" then
    local was = o.rsel
    if P.left then o.rsel = clamp(o.rsel - 1, 1, #o.recent) end
    if P.right then o.rsel = clamp(o.rsel + 1, 1, #o.recent) end
    if o.rsel ~= was then ctx.input.panelChanged() end -- as focus()
    if P.enter and o.recent[o.rsel] then launchRecent(o, o.recent[o.rsel])
    elseif P.back or P.down then o.level = "bar"
    elseif P.start then close() end
    return
  end
  if P.left then focus(o, clamp(o.sel - 1, 1, #ITEMS)) end
  if P.right then focus(o, clamp(o.sel + 1, 1, #ITEMS)) end
  if P.up and ITEMS[o.sel].id == "recent" and #o.recent > 0 then o.level, o.rsel = "recent", o.rsel or 1 end
  if P.enter then activate(o)
  elseif P.back or P.start then close() end
end

---------------------------------------------------------------- opening

-- Open the menu (focusId: the item to focus first, e.g. "power" from a tap on the status bar).
local function open(focusId)
  if st.overlay or st.launching or (st.screen ~= "home" and st.screen ~= "library") then return end
  local o = { kind = "quick", sel = 1, level = "bar", rsel = 1, recent = recentTitles(),
              draw = drawQuick, input = quickInput }
  for i, it in ipairs(ITEMS) do if it.id == focusId then o.sel = i end end
  refreshStorage(o) -- recent icons not read yet are read one a frame as they are drawn (titles.iconOf)
  ctx.overlays.open(o)
end

---------------------------------------------------------------- Rebuild cache

-- Delete what util.CACHE_FILES names (a file: with its .tmp and .bak; a folder entry: the files
-- in it whose names match its patterns, nothing else). Returns how many were deleted.
-- A folder's files are counted in one log line: each line is a file append on the card, and with
-- 1471 old Homebrew icons (0.3 unpacked them) a line per file doubled a 4.7-minute rebuild.
local function deleteCacheFiles()
  local exists, n = U.exists, 0
  local function del(p, quiet)
    if exists(p) then
      pcall(System.deleteFile, p)
      if not exists(p) then
        n = n + 1
        if not quiet then log("rebuild cache: deleted " .. p) end
        return true
      end
    end
  end
  for _, p in ipairs(U.CACHE_FILES) do
    if type(p) == "table" then
      local ok, list = pcall(System.listDirectory, p.dir)
      local inDir = 0
      for _, e in pairs(ok and type(list) == "table" and list or {}) do
        local name = not e.directory and e.name
        for _, pat in ipairs(name and p.names or {}) do
          if name:match(pat) then
            if del(p.dir .. "/" .. name, true) then inDir = inDir + 1 end
            break
          end
        end
      end
      if inDir > 0 then log(string.format("rebuild cache: deleted %d files in %s", inDir, p.dir)) end
    else
      del(p); del(p .. ".tmp"); del(p .. ".bak")
    end
  end
  return n
end

-- Settings > Rebuild cache: delete Vita Home's caches, then scan the apps again, read every
-- title's art and icon again and look for custom art again. Refused (false) while something holds
-- the async slot, on the Homebrew screen or during a launch. Returns true, games, apps.
local function rebuildCache()
  local bgm = ctx.background
  if st.screen == "store" or st.screen == "splash" or st.launching or bgm.busy()
     or (HB.mod and HB.mod.busy and HB.mod.busy()) or (ctx.roms and ctx.roms.busy and ctx.roms.busy()) then
    log("rebuild cache: refused, busy")
    return false
  end
  local t0 = now_ms()
  local deleted = deleteCacheFiles()
  -- the Homebrew screen starts over next time: catalogue, icon index, screenshots
  HB.mod = nil
  U.resetOverrides()
  bgm.reset()
  local titles = ctx.titles
  -- the old title tables go: every icon is freed once (hidden titles' too; a table still on
  -- screen shows the blank icon), both icon queues are emptied, covers/ is listed again, and
  -- psp.lua frees what it shares, deletes its cache and the icons it names and forgets what it
  -- read (not psp/ids.txt, not a borrowed bubble's backup)
  titles.releaseIcons()
  if ctx.psp then deleted = deleted + ctx.psp.reset() end
  st.allGames, st.allApps = titles.scanApps(nil, false)
  local q = titles.iconQueue
  for _, group in ipairs({ st.allGames, st.allApps }) do
    for _, it in ipairs(group) do q[#q + 1] = it end
  end
  titles.listsChanged()
  log(string.format("rebuild cache: %d files deleted, %d games, %d apps in %d ms", deleted,
    #st.allGames, #st.allApps, now_ms() - t0))
  return true, #st.allGames, #st.allApps
end

return {
  open = open, ITEMS = ITEMS, URIS = URIS, newConfirm = newConfirm, drawConfirm = drawConfirm,
  confirmInput = confirmInput, rebuildCache = rebuildCache, readStorage = readStorage,
  formatBytes = formatBytes, cover = cover,
}

end
