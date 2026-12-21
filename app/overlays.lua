-- Panels drawn over the current screen: Options (side panel), Information and the confirm dialog
-- (Uninstall), plus the overlay plumbing every panel uses (open, close, the ease in and out). The
-- Settings panel's own drawing and input are in settings.lua.
--
-- The open panel is ctx.st.overlay (nil when none). Exports: open, close, ease, openOptions,
-- openInfo, openList, confirm, addOptions, stampText, playText, playDuration, draw, input, update.
--
-- addOptions(fn): other modules add rows to Options. fn(it, add) is called each time Options opens
-- on a title (not on the Game Library or Homebrew tiles) and calls add(text, onSelect) for each row
-- it wants; they go above Settings.
--
-- openList{ item, items = { { text =, fn = } ... }, back = fn }: a panel that looks like Options with
-- other rows (custom.lua's Customise); Back runs back (nil: closes).
--
-- confirm{ item, title, ask, body, okText, busyText, onOk }: a question with Cancel (selected
-- first) and okText. onOk(dialog) runs a couple of frames after it is chosen, with busyText on
-- screen, so it may block (System.uninstallApp does); then the dialog closes. An item put in
-- dialog.releaseIcon has its icon texture freed (titles.freeIcon) once the dialog is gone.

return function(ctx)

local U, st, HB = ctx.util, ctx.st, ctx.HB
local L, S = ctx.L, ctx.settings.S
local W, H = ctx.W, ctx.H
local text, textWidth, fitText, wrapText, white, withAlpha = U.text, U.textWidth, U.fitText, U.wrapText, U.white, U.withAlpha
local clamp, easeOut, now_ms, drawIcon = U.clamp, U.easeOut, U.now_ms, U.drawIcon
local IMG, F, WHITE = U.IMG, U.F, U.WHITE

local function overlayEase(o)
  if o.closing then return 1 - easeOut((now_ms() - o.closing) / 160) end
  return easeOut((now_ms() - o.t0) / 220)
end

local function openOverlay(o)
  o.t0 = now_ms()
  st.overlay = o
end

local function closeOverlay()
  local overlay = st.overlay
  if overlay and not overlay.closing then overlay.closing = now_ms() end
end

---------------------------------------------------------------- dates and play time

-- y, m, d from days since 1970-01-01 (Howard Hinnant's civil_from_days; util.daysFromCivil is
-- the other way).
local function civilFromDays(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  local y = yoe + era * 400
  if m <= 2 then y = y + 1 end
  return y, m, d
end

-- A U.clockStamp() time as "Today, 10:30", "Yesterday, 9:05 PM" or "3 Dec 2026, 21:05", with the
-- clock setting's 12 or 24 hours.
local function stampText(stamp)
  local day, secs = math.floor(stamp / 86400), stamp % 86400
  local h, mi = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
  local clock
  if S.clock24 then
    clock = string.format("%02d:%02d", h, mi)
  else
    local h12 = h % 12
    if h12 == 0 then h12 = 12 end
    clock = string.format("%d:%02d %s", h12, mi, h < 12 and "AM" or "PM")
  end
  local now = U.clockStamp()
  local today = now and math.floor(now / 86400)
  local date
  if today == day then date = L.today
  elseif today == day + 1 then date = L.yesterday
  else
    local y, m, d = civilFromDays(day)
    local names = {}
    for w in L.months:gmatch("%S+") do names[#names + 1] = w end
    date = string.format("%d %s %d", d, names[m] or tostring(m), y)
  end
  return string.format(L.playedAt, date, clock)
end

-- Play seconds as "3 h 20 m" (at least a minute); playText adds "≈ … (estimate)" unless the time
-- is exact (measured by BetterTrackPlug: titles.stats' tracked).
local function playDuration(secs)
  local mins = math.max(1, math.floor(secs / 60 + 0.5))
  local h, m = math.floor(mins / 60), mins % 60
  return h > 0 and string.format(L.playHM, h, m) or string.format(L.playM, m)
end
local function playText(secs, exact)
  return exact and playDuration(secs) or string.format(L.playEstimate, playDuration(secs))
end

---------------------------------------------------------------- opening the panels

local openInfo, openConfirm
local optionsFollow -- below

local optionHooks = {}
local function addOptions(fn) optionHooks[#optionHooks + 1] = fn end

-- Only real ux0:app titles can go: not Vita Home, the system's own apps, or PSP game files.
local function canUninstall(it)
  local id = it.id
  if it.lib or it.store or it.psp or type(id) ~= "string" or not id:match("^[%w_]+$") then return false end
  if id == ctx.APP_ID or id:match("^NPXS") then return false end
  return System.doesDirExist("ux0:app/" .. id)
end

-- System.uninstallApp (the system's promoter, as the LiveArea's Delete) blocks until it is done
-- and says nothing: whether the title is gone is checked after. o: the confirm dialog, still
-- drawing the icon while it closes (its texture is freed after that).
local function uninstall(it, o)
  local id = it.id
  U.log("uninstall " .. id)
  local ok, err = pcall(System.uninstallApp, id)
  if not ok then U.log("uninstallApp " .. id .. ": " .. tostring(err)) end
  local okApp, inDb = pcall(System.doesAppExist, id)
  local still = System.doesDirExist("ux0:app/" .. id) or (okApp and inDb == true)
  if still then
    U.log("uninstall " .. id .. ": still installed" .. (okApp and "" or " (" .. tostring(inDb) .. ")"))
    ctx.ui.toast(L.uninstallFailed)
    return false
  end
  local gone = ctx.titles.removeTitle(id, true)
  if o and gone then o.releaseIcon = gone end
  ctx.ui.toast(L.uninstalled)
  return true
end

-- Games <-> Apps. The choice is kept in classes.txt (the Homebrew screen only records a group
-- for a title without a line, so it never undoes this).
local function moveTitle(it)
  local to = it.game and "apps" or "games"
  ctx.titles.setClass(it.id, to)
  ctx.ui.toast(to == "games" and L.movedGames or L.movedApps)
end

-- selText: the row to select (by its text), e.g. Customise when coming back from it
local function openOptions(it, selText)
  if not it then return end
  local titles, home = ctx.titles, ctx.home
  titles.ensureIcon(it)
  local items = {}
  local function add(label, fn) items[#items + 1] = { text = label, fn = fn } end
  if it.cat and ctx.categories then return ctx.categories.openFolder(it.cat) end -- a category's folder
  if it.lib then
    add(L.open, function() closeOverlay(); if it.store then HB.open() else ctx.library.open() end end)
  else
    add(home.actionText(it), function() closeOverlay(); ctx.splash.launch(it) end)
    add(titles.favs[it.id] and L.removeFav or L.addFav, function() closeOverlay(); titles.toggleFav(it) end)
    add(L.info, function() openInfo(it) end)
    if st.screen == "home" then
      add(L.library, function() closeOverlay(); ctx.library.open() end)
    end
    if not it.psp and not it.rom then
      add(it.game and L.optMoveApps or L.optMoveGames, function() closeOverlay(); moveTitle(it) end)
    end
    local hidden = titles.isHidden(it.id)
    add(hidden and L.optUnhide or L.optHide, function()
      closeOverlay()
      if titles.setHidden(it.id, not hidden) then ctx.ui.toast(hidden and L.unhiddenToast or L.hiddenToast) end
    end)
    if canUninstall(it) then
      add(L.optUninstall, function()
        openConfirm({ item = it, title = it.title, ask = L.uninstallAsk, body = L.uninstallBody,
                      okText = L.optUninstall, busyText = L.uninstalling, onOk = function(o) uninstall(it, o) end })
      end)
    end
    for _, fn in ipairs(optionHooks) do
      local ok, err = pcall(fn, it, add)
      if not ok then U.log("options hook: " .. tostring(err)) end
    end
  end
  add(L.settings, function() ctx.settings.open() end)
  local o = { kind = "options", item = it, items = items, sel = 1, scroll = 0, scrollT = 0 }
  for i, row in ipairs(items) do if selText and row.text == selText then o.sel = i end end
  if o.sel > 1 then optionsFollow(o); o.scroll = o.scrollT end
  openOverlay(o)
end

local function openList(o)
  o.kind, o.sel, o.scroll, o.scrollT = "options", o.sel or 1, 0, 0
  if o.sel > 1 then optionsFollow(o); o.scroll = o.scrollT end -- the selected row in view
  openOverlay(o)
  ctx.input.panelChanged()
end

openInfo = function(it)
  local titles = ctx.titles
  titles.ensureIcon(it)
  local ver = (it.version and it.version ~= "" and it.version:gsub("^0(%d)", "%1")) or "-"
  local s = titles.stats(it.id)
  local group = it.game and L.games or L.apps
  if titles.isHidden(it.id) then group = string.format(L.infoHidden, group) end
  local rows = {
    { L.titleId, titles.shownId(it) ~= "" and titles.shownId(it) or "-" },
    { L.version, ver },
  }
  if it.rom then
    -- a ROM: its file, region and size (its ID is PVITA's own, and it has no version)
    local lib = ctx.library
    if lib and lib.regionOf then pcall(lib.regionOf, it) end
    local mb = ctx.roms and ctx.roms.shownSize and ctx.roms.shownSize(it) or tonumber(it.rom.size) or 0
    rows = { { L.romFile, it.rom.file or "-" } }
    if it.rom.regionLabel then rows[#rows + 1] = { L.romSortRegion, it.rom.regionLabel } end
    if mb > 0 then
      rows[#rows + 1] = { L.romSortSize, mb >= 1048576 and string.format("%.1f MB", mb / 1048576)
                                         or string.format("%d KB", math.max(1, math.floor(mb / 1024))) }
    end
  end
  for _, r in ipairs({
    { L.type, it.typeLabel or ctx.titles.kindLabel(it) or (it.game and L.typeGame or L.typeApp) },
    { L.infoGroup, group },
    { L.favourite, titles.favs[it.id] and L.yes or L.no },
    { L.infoLaunches, s and s.launches > 0 and tostring(s.launches) or "-" },
    { L.infoLastPlayed, s and s.last > 0 and stampText(s.last) or "-" },
    { L.infoPlayTime, s and s.playSecs > 0 and playText(s.playSecs, s.tracked) or "-" },
  }) do rows[#rows + 1] = r end
  openOverlay({ kind = "info", item = it, rows = rows })
end

-- The Information panel's look with other rows (label, value), sub under the title: the
-- controls guide (roms.lua).
local function openRows(it, rows, sub)
  ctx.titles.ensureIcon(it)
  openOverlay({ kind = "info", item = it, rows = rows, sub = sub })
end

openConfirm = function(c)
  c.kind, c.sel = "confirm", 1 -- 1: Cancel, 2: okText
  openOverlay(c)
end

---------------------------------------------------------------- Options

local OPT_W = 300
local ROW_TOP, ROW_GAP, ROW_H = 120, 46, 40
local LIST_BOTTOM = H - 50 -- the hints are below

local function optionsMaxScroll(o)
  return math.max(0, (#o.items - 1) * ROW_GAP + ROW_H - (LIST_BOTTOM - ROW_TOP))
end

-- Scroll so the selected row is in view, with half a row of the next one when there is more.
function optionsFollow(o)
  local top, view, m = (o.sel - 1) * ROW_GAP, LIST_BOTTOM - ROW_TOP, ROW_GAP / 2
  if top - m < o.scrollT then o.scrollT = top - m
  elseif top + ROW_H + m > o.scrollT + view then o.scrollT = top + ROW_H + m - view end
  o.scrollT = clamp(o.scrollT, 0, optionsMaxScroll(o))
end

-- A finger dragged up or down on the panel scrolls the list (then it is not a tap).
local function optionsTouch(o)
  local t = ctx.input.touch
  if not t.active then o.dragT0 = nil; return end
  local maxScroll = optionsMaxScroll(o)
  if t.x0 < W - OPT_W or maxScroll <= 0 then return end
  if o.dragT0 ~= t.t0 then o.dragT0, o.dragFrom = t.t0, o.scrollT end
  if t.moved and math.abs(t.dy) >= math.abs(t.dx) then
    t.claimed = "options"
    o.scrollT = clamp(o.dragFrom - t.dy, 0, maxScroll)
    o.scroll = o.scrollT
  end
end

local function drawOptions(o, e)
  local ui = ctx.ui
  local hit = ui.hit
  local px = W - OPT_W * e
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 110 * e))
  Graphics.fillRect(px, W, 0, H, withAlpha(18, 20, 28, 246))
  Graphics.fillRect(px, px + 1, 0, H, white(30))
  hit(0, 0, W, H, function() closeOverlay() end)
  hit(px, 0, W, H, function() end) -- taps on the panel itself don't close it

  local it = o.item
  drawIcon(it.lib and HB.tile(it) or it.icon or IMG.noicon, px + 24, 30, 56)
  local tl = wrapText(F.label, it.title, OPT_W - 24 - 56 - 14 - 18, 2)
  local ty = (#tl == 1) and 40 or 32
  for i, l in ipairs(tl) do text(F.label, px + 94, ty + (i - 1) * 20, l, WHITE) end
  if #tl == 1 then text(F.meta, px + 94, 62, fitText(F.meta, ctx.home.heroMeta(it), OPT_W - 112), white(160)) end
  Graphics.fillRect(px + 20, W - 20, 104, 105, white(30))

  -- the rows scroll when they don't all fit; rows cut by the list's edges fade (no clipping)
  local maxScroll = optionsMaxScroll(o)
  for i, row in ipairs(o.items) do
    local y = ROW_TOP + (i - 1) * ROW_GAP - o.scroll
    local f = 1
    if y < ROW_TOP then f = clamp(1 - (ROW_TOP - y) / 30, 0, 1)
    elseif y + ROW_H > LIST_BOTTOM then f = clamp(1 - (y + ROW_H - LIST_BOTTOM) / 30, 0, 1) end
    if f > 0.01 then
      local on = (i == o.sel)
      if on then Graphics.drawImage(px + 14, y, IMG.rowsel_s, white(255 * f)) end
      local fg = on and withAlpha(17, 17, 17, 255 * f) or white(225 * f)
      local room = row.check ~= nil and 220 or 250
      text(F.label, px + 32, y + 20 - F.label.size / 2 - 2, row.check ~= nil and fitText(F.label, row.text, room) or row.text, fg)
      if row.check then Graphics.drawImage(px + 262, y + 12, IMG.i_check, fg) end -- (categories.lua)
      if f > 0.6 then hit(px + 14, y, px + 14 + 272, y + 40, function() o.sel = i; row.fn() end) end
    end
  end
  if maxScroll > 0 then
    local trackH = LIST_BOTTOM - ROW_TOP
    local total = trackH + maxScroll
    local barH = math.max(24, trackH * trackH / total)
    local by = ROW_TOP + (trackH - barH) * (o.scroll / maxScroll)
    Graphics.fillRect(W - 7, W - 4, ROW_TOP, LIST_BOTTOM, white(30 * e))
    Graphics.fillRect(W - 7, W - 4, by, by + barH, white(150 * e))
  end
  ui.drawHints({ { { ui.enterGlyph() }, L.select }, { { ui.backGlyph() }, L.close } }, W - 20 + OPT_W * (1 - e), H - 38)
end

---------------------------------------------------------------- Information

local function drawInfo(o, e)
  local ui = ctx.ui
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 150 * e))
  ui.hit(0, 0, W, H, function() closeOverlay() end)
  local it = o.item
  local mx, my = 180, 72 + 16 * (1 - e)
  local a = 255 * e
  Graphics.drawImage(mx, my, IMG.modal_l, white(a))
  drawIcon(it.icon or IMG.noicon, mx + 28, my + 28, 96, white(a))
  local tl = wrapText(F.head, it.title, 600 - 146 - 28, 2)
  for i, l in ipairs(tl) do text(F.head, mx + 146, my + 34 + (i - 1) * 28, l, white(a)) end
  if o.sub then text(F.status, mx + 146, my + 34 + #tl * 28 + 4, fitText(F.status, o.sub, 600 - 146 - 28), white(a * 0.6)) end
  for i, r in ipairs(o.rows) do
    local y = my + 144 + (i - 1) * 26
    text(F.status, mx + 28, y, r[1], white(a * 0.6))
    -- a row as low as the Close hint stops short of it
    text(F.status, mx + 200, y, fitText(F.status, r[2], 600 - 200 - 28 - (y + 22 > my + 360 and 120 or 0)), white(a))
  end
  ui.drawHints({ { { ui.backGlyph() }, L.close } }, mx + 600 - 24, my + 400 - 40, e)
end

---------------------------------------------------------------- confirm dialog

-- Once the dialog is closing, working or no longer in front, nothing can choose in it again
-- (a finger let go over the button after Back must not run the action).
local function confirmChoose(o)
  if o.closing or o.busy or o.done or st.overlay ~= o then return end
  if o.sel == 2 then o.busy, o.busyFrames = true, 0 else closeOverlay() end
end

-- A pill button (the look of the Homebrew screen's): white when selected. Returns its width.
local function drawPill(x, y, label, on, a)
  local tw = textWidth(F.label, label)
  local w = math.max(150, tw + 44)
  Graphics.drawScaleImage(x, y, on and IMG.play or IMG.pill2, w / 150, 1, white(a))
  text(F.label, x + (w - tw) / 2, y + 21 - F.label.size / 2 - 2, label, on and withAlpha(17, 17, 17, a) or white(a))
  return w
end

local function drawConfirm(o, e)
  local hit = ctx.ui.hit
  local it = o.item
  local a = 255 * e
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 150 * e))
  local mx, my = 200, 122 + 16 * (1 - e)
  if o.busy then
    hit(0, 0, W, H, function() end) -- nothing to tap while it works
  else
    hit(0, 0, W, H, function() closeOverlay() end)
    hit(mx, my, mx + 560, my + 300, function() end) -- taps on the panel itself do nothing
  end
  Graphics.drawImage(mx, my, IMG.modal_s, white(a))
  local tx = mx + 28
  if it then
    drawIcon(it.lib and HB.tile(it) or it.icon or IMG.noicon, mx + 28, my + 28, 80, white(a))
    tx = mx + 128
  end
  text(F.head, tx, my + 36, fitText(F.head, o.title or "", mx + 532 - tx), white(a))
  if o.ask then text(F.status, tx, my + 70, fitText(F.status, o.ask, mx + 532 - tx), white(a * 0.82)) end
  local y = my + 124
  for _, l in ipairs(wrapText(F.status, o.body or "", 504, 4)) do
    text(F.status, mx + 28, y, l, white(a * 0.7))
    y = y + 22
  end
  local by = my + 226
  if o.busy then
    o.busyFrames = o.busyFrames + 1
    text(F.label, mx + 28, by + 21 - F.label.size / 2 - 2, o.busyText or "", white(a))
    local t = now_ms()
    local dx = mx + 40 + textWidth(F.label, o.busyText or "")
    for d = 0, 2 do
      local p = 0.5 + 0.5 * math.sin(t / 140 - d * 0.9)
      Graphics.fillCircle(dx + d * 14, by + 21, 3.2, white(a * (0.3 + 0.7 * p)))
    end
    return
  end
  local bx = mx + 28
  local w1 = drawPill(bx, by, L.confirmCancel, o.sel == 1, a)
  local cx = bx + w1 + 12
  local w2 = drawPill(cx, by, o.okText or L.select, o.sel == 2, a)
  if e > 0.5 and not o.closing then
    hit(bx, by, bx + w1, by + 42, function() o.sel = 1; confirmChoose(o) end)
    hit(cx, by, cx + w2, by + 42, function() if o.sel == 2 then confirmChoose(o) else o.sel = 2 end end)
  end
end

---------------------------------------------------------------- drawing, input, update

local function drawOverlay()
  local o = st.overlay
  if not o then return end
  local e = overlayEase(o)
  if o.kind == "options" then drawOptions(o, e)
  elseif o.kind == "info" then drawInfo(o, e)
  elseif o.kind == "confirm" then drawConfirm(o, e)
  elseif o.kind == "settings" then ctx.settings.draw(o, e)
  elseif o.draw then o.draw(o, e) end -- a panel that brings its own (quickmenu.lua)
end

-- Pad input while a panel is open (P: see input.lua).
local function overlayInput(P)
  local o = st.overlay
  if o.closing then return end
  if o.kind == "options" then
    if P.up then o.sel = clamp(o.sel - 1, 1, #o.items); optionsFollow(o) end
    if P.down then o.sel = clamp(o.sel + 1, 1, #o.items); optionsFollow(o) end
    if P.enter then o.items[o.sel].fn()
    elseif P.back and o.back then o.back() -- a sub-panel (custom.lua): back to the one it came from
    elseif P.back or P.tri then closeOverlay() end
  elseif o.kind == "info" then
    if P.back or P.enter or P.tri then closeOverlay() end
  elseif o.kind == "confirm" then
    if o.busy then return end
    local was = o.sel
    if P.left or P.up then o.sel = 1 end
    if P.right or P.down then o.sel = 2 end
    -- the button under a held finger now does something else (a tap on the focused one acts):
    -- that finger does nothing more (input.panelChanged)
    if o.sel ~= was then ctx.input.panelChanged() end
    if P.enter then confirmChoose(o)
    elseif P.back then closeOverlay() end
  elseif o.kind == "settings" then
    ctx.settings.input(o, P)
  elseif o.input then o.input(o, P) -- a panel that brings its own (quickmenu.lua)
  end
end

-- Each frame: the Options list scrolls, a chosen confirm action runs once its busy text has been
-- drawn, and a panel that has finished closing goes away (Settings saves what changed).
local function update()
  local overlay = st.overlay
  if not overlay then return end
  if overlay.kind == "options" and not overlay.closing then
    optionsTouch(overlay)
    overlay.scroll = overlay.scroll + (overlay.scrollT - overlay.scroll) * 0.3
    if math.abs(overlay.scrollT - overlay.scroll) < 0.5 then overlay.scroll = overlay.scrollT end
  elseif overlay.kind == "confirm" and overlay.busy and not overlay.done and not overlay.closing
      and overlay.busyFrames >= 2 then
    overlay.done = true
    local ok, err = pcall(overlay.onOk, overlay)
    if not ok then U.log("confirm: " .. tostring(err)) end
    if st.overlay == overlay then closeOverlay() end
  end
  if overlay.closing and now_ms() - overlay.closing >= 170 then
    if overlay.kind == "settings" and overlay.dirty then ctx.settings.save() end
    -- the item's icon, and anything still being read for it, through titles.freeIcon (once)
    local gone = overlay.releaseIcon
    overlay.releaseIcon = nil
    if gone then ctx.titles.freeIcon(gone, IMG.noicon) end
    if st.overlay == overlay then st.overlay = nil end
  end
end

return {
  open = openOverlay, close = closeOverlay, ease = overlayEase, openOptions = openOptions,
  openInfo = openInfo, openRows = openRows, openList = openList, confirm = openConfirm, addOptions = addOptions, stampText = stampText,
  playText = playText, playDuration = playDuration, draw = drawOverlay, input = overlayInput, update = update,
}

end
