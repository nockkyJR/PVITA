-- Shared screen furniture: touch targets, the toast, the live status bar (clock, battery, Wi-Fi,
-- settings button), tabs, button hints and the battery warning.
--
-- Exports: hit, dispatchTap, endFrame, toast, drawToast, clockText, readStatus (the status table:
-- see "live status" below), refreshStatus, status, drawStatus, drawWifi, drawBattery, drawTabs,
-- drawHints, enterGlyph, backGlyph, batt, checkBattery.
-- Also: hintButton, hintTargets (tappable hints), pill and PILL_H (the round toolbar buttons).

return function(ctx)

local U, st = ctx.util, ctx.st
local L, S = ctx.L, ctx.settings.S
local W, H = ctx.W, ctx.H
local text, textWidth, white, rgba, clamp = U.text, U.textWidth, U.white, U.rgba, U.clamp
local IMG, F, WHITE, now_ms = U.IMG, U.F, U.WHITE, U.now_ms

---------------------------------------------------------------- touch targets
-- Drawing code registers what can be tapped; a tap goes to the topmost target (drawn last).

-- Each target remembers the screen and panel it was drawn for: a tap is dropped when they are no
-- longer what is in front (a button pressed in the same frame changed them) or the panel is
-- closing, so a release never acts on a screen the user has already left. input.lua only hands
-- out a tap whose finger went down on what is still in front (touch ownership, there).
-- The entries are reused from frame to frame (nHits, nNext: how many are this frame's), so drawing
-- makes no garbage for them; one past the count is stale.
local hits, hitsNext, nHits, nNext = {}, {}, 0, 0
local function hit(x1, y1, x2, y2, fn)
  nNext = nNext + 1
  local h = hitsNext[nNext]
  if not h then h = {}; hitsNext[nNext] = h end
  h[1], h[2], h[3], h[4], h[5], h[6], h[7] = x1, y1, x2, y2, fn, st.screen, st.overlay
end

local function current(h)
  local o = st.overlay
  return h[6] == st.screen and h[7] == o and not (o and o.closing)
end

-- A tap at (x, y) in screen pixels: the topmost target of the last frame drawn gets it.
local function dispatchTap(x, y)
  for i = nHits, 1, -1 do
    local h = hits[i]
    if x >= h[1] and x <= h[3] and y >= h[2] and y <= h[4] then
      if current(h) then h[5]() end
      return
    end
  end
end

-- The hint targets of the last frame drawn, { x1, y1, x2, y2, button } (for tests and logs);
-- reused as the hits are (nHint, nHintNext).
local hintHits, hintHitsNext, nHint, nHintNext = {}, {}, 0, 0
local function hintTargets()
  local out = {}
  for i = 1, nHint do out[i] = hintHits[i] end
  return out
end

-- After Screen.flip: this frame's targets are the ones taps go to. A long gap since the last
-- frame means the app was suspended: the status is read again (see readStatus).
local lastFrameAt, onResume = nil, nil
local function endFrame()
  -- the old list's entries past this frame's count let go of what they held
  for i = nNext + 1, nHits do local h = hits[i]; h[5], h[7] = nil, nil end
  hits, hitsNext, nHits, nNext = hitsNext, hits, nNext, 0
  hintHits, hintHitsNext, nHint, nHintNext = hintHitsNext, hintHits, nHintNext, 0
  local n = now_ms()
  if lastFrameAt and n - lastFrameAt > 3000 and onResume then onResume("no frame for " .. (n - lastFrameAt) .. " ms") end
  lastFrameAt = n
end

---------------------------------------------------------------- toast

local toastMsg, toastUntil = nil, 0

local function toast(msg, ms)
  toastMsg, toastUntil = msg, now_ms() + (ms or 1800)
end

local function drawToast()
  if not toastMsg then return end
  local left = toastUntil - now_ms()
  if left <= 0 then toastMsg = nil; return end
  local a = clamp(left / 200, 0, 1)
  local tw = textWidth(F.status, toastMsg)
  local w = math.max(220, tw + 40)
  local k = w / 420
  local y = H - 92
  Graphics.drawScaleImage((W - w) / 2, y, IMG.toast, k, 1, white(255 * a))
  text(F.status, (W - tw) / 2, y + 10, toastMsg, white(255 * a))
end

---------------------------------------------------------------- button glyphs

local function enterGlyph() return st.ENTER == SCE_CTRL_CIRCLE and IMG.g_circle or IMG.g_cross end
local function backGlyph() return st.ENTER == SCE_CTRL_CIRCLE and IMG.g_cross or IMG.g_circle end

---------------------------------------------------------------- status bar, tabs, hints

-- The clock as the status bar shows it (h, m: a reading already made; else the clock is read).
local function clockText(h, m)
  if not h then h, m = System.getTime() end
  h, m = h or 0, m or 0
  if S.clock24 then return string.format("%02d:%02d", h, m) end
  local h12 = h % 12
  if h12 == 0 then h12 = 12 end
  return string.format("%d:%02d %s", h12, m, h < 12 and "AM" or "PM")
end

-- The live system status: clock, battery and Wi-Fi, read from the Vita, never made up.
--   clock     the clock text (12/24-hour setting; a change shows on the next frame)
--   pct       battery percent 0-100; nil when the reading failed or is out of range ("—%")
--   charging  System.isBatteryCharging (Lua Player Plus has no "charger connected" reading)
--   low       pct at or under LOW_PCT and not charging (drawn red)
--   wifi      nil: unknown (Network would not start; not drawn), false: Wi-Fi off or not
--             connected, 0-100: connected, the signal (Network.getWifiLevel)
--   resumes   resumes seen so far: whoever caches a system reading reads it again when it changes
-- Clock and battery are read at most once a second, Wi-Fi every WIFI_MS (the status bar is drawn
-- every frame, on the Homebrew screen too). After a resume from standby or from another app - a
-- gap of RESUME_GAP ms between two frames, or the Vita's clock moving on further than the app's
-- timer did - everything is read again at once.
local LOW_PCT, WIFI_MS, RESUME_GAP = 15, 2000, 3000
local status = { at = nil, clock24 = nil, clock = "", pct = nil, charging = false, low = false,
                 wifi = nil, wifiAt = nil, stamp = nil, resumes = 0 }
local netReady = nil -- nil: Network.init not tried yet; true / false: it worked / it failed

local function markResumed(why)
  status.at, status.wifiAt = nil, nil
  status.resumes = status.resumes + 1
  U.log("status: resumed (" .. why .. "), reading again")
end
onResume = markResumed

-- Seconds on the Vita's clock, from one getTime and one getDate.
local function stampOf(h, m, s)
  local ok, _, d, mo, yr = pcall(System.getDate)
  if not (ok and yr and h) then return nil end
  return U.daysFromCivil(yr, mo, d) * 86400 + h * 3600 + m * 60 + (s or 0)
end

local warmNet = false -- warmHome asks for Network.init during the splash's greeting
local function readWifi()
  if netReady == nil then
    if st.screen == "splash" and not warmNet then return nil end -- not while the boot is busy
    local t0 = now_ms()
    local ok, err = pcall(Network.init)
    -- the Homebrew screen may have started it first ("Network is already inited")
    netReady = ok or tostring(err):find("already") ~= nil
    U.log(string.format("status: Network.init %s in %d ms", netReady and "ok" or ("failed: " .. tostring(err)),
      now_ms() - t0))
  end
  if not netReady then return nil end
  local ok, on = pcall(Network.isWifiEnabled) -- true while connecting or connected
  if not ok then return nil end
  if not on then return false end
  local ok2, lv = pcall(Network.getWifiLevel)
  if not ok2 or type(lv) ~= "number" or lv < 0 or lv > 100 then return 0 end
  return lv
end

local function readStatus()
  local n = now_ms()
  if status.at and n - status.at < 1000 and status.clock24 == S.clock24 then return status end
  local h, m, sec = System.getTime()
  local stamp = stampOf(h, m, sec)
  -- the clock went on much further than our timer: the app was suspended (standby, another app)
  if status.at and status.stamp and stamp and stamp - status.stamp > (n - status.at) / 1000 + RESUME_GAP / 1000 + 1 then
    markResumed("clock jumped " .. (stamp - status.stamp) .. " s")
  end
  status.at, status.clock24, status.stamp = n, S.clock24, stamp
  status.clock = clockText(h, m)
  local okP, pct = pcall(System.getBatteryPercentage)
  if not okP or type(pct) ~= "number" or pct < 0 or pct > 100 or pct ~= pct then pct = nil end
  local okC, ch = pcall(System.isBatteryCharging)
  status.pct = pct and math.floor(pct + 0.5) or nil
  status.charging = okC and ch == true
  status.low = status.pct ~= nil and status.pct <= LOW_PCT and not status.charging
  if not status.wifiAt or n - status.wifiAt >= WIFI_MS then
    status.wifi, status.wifiAt = readWifi(), n
  end
  return status
end

-- Read everything again on the next frame (tests, and after something changed it).
local function refreshStatus() status.at, status.wifiAt = nil, nil end

local STATUS_FG = rgba(255, 255, 255, 235)
local LOW_FG = rgba(255, 92, 92, 255)
local LOW_EDGE = rgba(0, 0, 0, 110)
local CHARGE_FG = rgba(120, 220, 140, 255)
local EDGE_OFFSETS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }

-- Wi-Fi: an angled wedge, its point and three bands (app0:/assets/st_wifi0-3.png, 20 x 15, white: tinted
-- here; loaded at boot). Connected: the point and as many bands as the signal (1-3) lit, the rest dim; off or not
-- connected: all dim. Its bottom lines up with the battery's. Returns its width.
local WIFI_PARTS = { "st_wifi0", "st_wifi1", "st_wifi2", "st_wifi3" }
local function drawWifi(x, by, wifi)
  local arcs = wifi and math.max(1, math.ceil(clamp(wifi, 0, 100) / 34)) or 0
  local dim = white(wifi == false and 60 or 90)
  for i, name in ipairs(WIFI_PARTS) do
    local img = IMG[name]
    if img then Graphics.drawImage(x, by - 2, img, (wifi and i - 1 <= arcs) and STATUS_FG or dim) end
  end
  return 20
end

-- Battery icon (24 x 12): fill by level, green while charging, red when low; outline only when
-- the reading failed.
local function drawBattery(bx, by, s)
  local edge = s.low and LOW_FG or rgba(255, 255, 255, 220)
  Graphics.fillEmptyRect(bx, bx + 21, by, by + 11, edge)
  Graphics.fillRect(bx + 21, bx + 23, by + 3, by + 8, edge)
  if s.pct then
    local fill = math.max(1, math.floor(17 * s.pct / 100 + 0.5))
    Graphics.fillRect(bx + 2, bx + 2 + fill, by + 2, by + 9, s.charging and CHARGE_FG or s.low and LOW_FG or WHITE)
  end
end

-- A pill (rounded both ends) h = 32 px high from x to x + w, in colour c (pill_l and pill_r are
-- its white ends, the middle is filled).
local PILL_H, PILL_R = 32, 16
local function pill(x, y, w, c)
  x, y = math.floor(x + 0.5), math.floor(y + 0.5)
  w = math.max(PILL_H, math.floor(w + 0.5))
  Graphics.drawImage(x, y, IMG.pill_l, c)
  if w > PILL_H then Graphics.fillRect(x + PILL_R, x + w - PILL_R, y, y + PILL_H, c) end
  Graphics.drawImage(x + w - PILL_R, y, IMG.pill_r, c)
end

-- Clock, battery (percent, icon, charging bolt), Wi-Fi and the settings button, right-aligned on
-- the top bar. A tap on the clock, battery or Wi-Fi opens the quick menu at Battery & storage.
local statusLeft = 690 -- where the status bar's gear was drawn last (Home's tabs stop before it)
-- the status bar's taps (made once)
local function openPower() if ctx.quickmenu then ctx.quickmenu.open("power") end end
local function openDownloads() if ctx.quickmenu then ctx.quickmenu.open("downloads") end end
local function openSettings() ctx.settings.open() end

local function drawStatus(y)
  local s = readStatus()
  local clock = s.clock
  local cw = textWidth(F.bar, clock)
  local cx = W - 30 - cw
  text(F.bar, cx, y + 1, clock, STATUS_FG)

  local fg = s.low and LOW_FG or STATUS_FG
  local pctW = textWidth(F.bar, "%")
  local pw = s.pct and textWidth(F.bar, s.pct .. "%") or (10 + pctW)
  local px = cx - 16 - pw
  local by = y + 5
  local bx = px - 6 - 24
  if s.low then
    -- a thin dark edge around the red percent and icon, so they read on red art too
    Graphics.fillEmptyRect(bx - 1, bx + 22, by - 1, by + 12, LOW_EDGE)
    Graphics.fillEmptyRect(bx + 1, bx + 20, by + 1, by + 10, LOW_EDGE)
    Graphics.fillRect(bx + 22, bx + 24, by + 2, by + 9, LOW_EDGE)
    if s.pct then
      for _, d in ipairs(EDGE_OFFSETS) do text(F.bar, px + d[1], y + 1 + d[2], s.pct .. "%", LOW_EDGE) end
    end
  end
  if s.pct then
    text(F.bar, px, y + 1, s.pct .. "%", fg)
  else
    -- "—%": the dash drawn, not printed (the Vita's fonts may not have it)
    local dy = y + 1 + math.floor(F.bar.size * 0.62)
    Graphics.fillRect(px, px + 8, dy, dy + 2, STATUS_FG)
    text(F.bar, px + 10, y + 1, "%", STATUS_FG)
  end
  drawBattery(bx, by, s)
  local left = bx
  if s.charging then
    local bolt = IMG.st_bolt
    left = bx - 3 - Graphics.getImageWidth(bolt)
    Graphics.drawImage(left, by + 6 - Graphics.getImageHeight(bolt) / 2, bolt, CHARGE_FG)
  end
  if s.wifi ~= nil then
    left = left - 12 - 20
    drawWifi(left, by, s.wifi)
  end
  local onMenuScreen = st.screen == "home" or st.screen == "library"
  if onMenuScreen then hit(left - 8, 0, W, 52, openPower) end
  -- a download in the Vita's queue (downloads.lua): the arrow and its percent; a tap opens the
  -- quick menu at Downloads
  local n, dl = 0, nil
  if onMenuScreen and ctx.downloads then n, dl = ctx.downloads.summary() end
  if dl then
    local label = ctx.downloads.percent(dl) .. "%"
    local lw = textWidth(F.bar, label)
    local right = left - 16
    text(F.bar, right - lw, y + 1, label, STATUS_FG)
    local arrow = IMG.st_dl
    local ax = right - lw - 5 - Graphics.getImageWidth(arrow)
    Graphics.drawImage(ax, by, arrow, dl.state == "downloading" and rgba(110, 170, 255, 255) or STATUS_FG)
    hit(ax - 8, 0, right + 6, 52, openDownloads)
    left = ax + 2
  end

  local gx = left - 18 - 22
  Graphics.drawImage(gx, y, IMG.gear, rgba(255, 255, 255, 230))
  hit(gx - 10, 0, gx + 32, 52, openSettings)
  statusLeft = gx - 10
end

-- tapFn(fn, key): one function that calls fn(key), made once per fn and key (no closure per frame).
-- Both levels are weak: a wrapper holds its fn, and LuaJIT's weak keys are not ephemerons, so a
-- strong wrapper would keep a callback made afresh each frame alive for ever.
local tapFns = setmetatable({}, { __mode = "k" })
local function tapFn(fn, key)
  local byKey = tapFns[fn]
  if not byKey then byKey = setmetatable({}, { __mode = "v" }); tapFns[fn] = byKey end
  local f = byKey[key]
  if not f then f = function() fn(key) end; byKey[key] = f end
  return f
end

local function drawTabs(tabs, active, x, y, onTap)
  for _, t in ipairs(tabs) do
    local on = (active == t[1])
    text(F.tab, x, y, t[2], on and WHITE or white(128))
    local w = textWidth(F.tab, t[2])
    hit(x - 8, y - 14, x + w + 8, y + 30, tapFn(onTap, t[1]))
    x = x + w + 26
  end
  return x - 26 -- where the last tab ends
end

-- The tab row keeps a few tabs (fixed: a set of keys) always shown; any other tab is shown only
-- while it is in front, in one last slot after them, so the row never grows past them and one more.
-- tabs: { {key, name}, ... } in L/R order. Returns the tabs to draw; the keys before and after the
-- one in front in that order (nil at either end); and the first tab after the last one drawn, which
-- is hidden (nil when none is): a > after the row says there is one, and a tap on it goes there.
local rolled = { tabs = nil, active = nil, out = {}, at = nil, more = nil }
local function rollTabs(tabs, active, fixed)
  local out, at = rolled.out, nil
  if rolled.tabs == tabs and rolled.active == active and rolled.fixed == fixed then
    at = rolled.at
  else
    for i = #out, 1, -1 do out[i] = nil end
    local lastShown = 0
    for i, t in ipairs(tabs) do
      if fixed[t[1]] or t[1] == active then out[#out + 1] = t; lastShown = i end
      if t[1] == active then at = i end
    end
    local more = tabs[lastShown + 1]
    rolled.tabs, rolled.active, rolled.fixed, rolled.at, rolled.more = tabs, active, fixed, at, more and more[1]
  end
  local prev = at and tabs[at - 1]
  local nxt = at and tabs[at + 1]
  return out, prev and prev[1], nxt and nxt[1], rolled.more
end

-- The pad button a hint glyph stands for (a key of input.lua's P), or nil.
local GLYPH_BUTTONS = { g_triangle = "tri", g_square = "square", g_l = "l", g_r = "r", g_start = "start",
                        g_select = "select" }
local function hintButton(img)
  if img == enterGlyph() then return "enter" end
  if img == backGlyph() then return "back" end
  for name, button in pairs(GLYPH_BUTTONS) do
    if rawget(IMG, name) == img then return button end
  end
  return nil
end

-- hints: list of { {glyph images}, text [, tap] }, drawn right to left from xr.
-- A tap on a hint does what its button does (input.press): with one glyph the whole hint is the
-- target; with more (L R) each glyph is its own, and the text goes with the last one. tap (a
-- function) replaces that for the whole hint.
-- y is the top of a 22 px row (the glyphs' size before 0.4): the 26 px glyphs and 15 px text are
-- centred on that row, so callers kept their y when the hints grew. The tap area is 50 px high.
local HINT_GAP = 22
-- a hint's tap presses its button: one function per button, made once
local pressFns = {}
local function pressFn(button)
  local f = pressFns[button]
  if not f then f = function() ctx.input.press(button) end; pressFns[button] = f end
  return f
end

local function drawHints(items, xr, y, alpha)
  local x = xr or (W - 30)
  y = y or (H - 38)
  alpha = alpha or 1
  local tappable = alpha > 0.5
  for _, h in ipairs(items) do
    local right = x + HINT_GAP / 2
    local tw = textWidth(F.hint, h[2])
    x = x - tw
    text(F.hint, x, y + 3, h[2], white(190 * alpha))
    x = x - 7
    for g = #h[1], 1, -1 do
      local img = h[1][g]
      x = x - Graphics.getImageWidth(img)
      Graphics.drawImage(x, y + (22 - Graphics.getImageHeight(img)) / 2, img, white(255 * alpha))
      local button = hintButton(img)
      if tappable and button and not h[3] then
        local left = (g == 1) and x - HINT_GAP / 2 or x - 1.5
        hit(left, y - 14, right, y + 36, pressFn(button))
        nHintNext = nHintNext + 1
        local t = hintHitsNext[nHintNext]
        if not t then t = {}; hintHitsNext[nHintNext] = t end
        t[1], t[2], t[3], t[4], t[5] = left, y - 14, right, y + 36, button
        right = left
      end
      x = x - 3
    end
    if tappable and h[3] then hit(x + 3 - HINT_GAP / 2, y - 14, right, y + 36, h[3]) end
    x = x - HINT_GAP
  end
end

---------------------------------------------------------------- battery warning

-- Once per low-battery episode: a toast at 10 % or less; charging or over 15 % ends the episode.
-- Uses the status bar's reading (a failed reading warns of nothing).
local batt = { checkAt = 0, warned = false }
local function checkBattery()
  local n = now_ms()
  if n < batt.checkAt then return end
  batt.checkAt = n + 10000
  local s = readStatus()
  local pct = s.pct
  if not pct then return end
  if s.charging or pct > 15 then batt.warned = false
  elseif pct <= 10 and not batt.warned then
    batt.warned = true
    toast(string.format(L.batteryLow, pct), 3500)
  end
end

-- What Home's first frame did on its own (~200 ms on the Vita, a pause as Home came in): Network.init
-- (57 ms), the tab and status bar letters made the first time they are drawn (~110 ms), and the
-- first read of the Vita's download queue (30 ms). Done instead while the splash waits (its
-- greeting, the icons loaded), a step a frame: warmHome() is true once all are done.
local WARM_STEPS = {
  function() warmNet = true; status.at, status.wifiAt = nil, nil; readStatus(); warmNet = false end,
  function()
    local names = {}
    for _, k in ipairs({ "recentTab", "favs", "vitaGames", "ports", "libPsp", "libPs1", "retro", "apps", "all",
                         "libHidden" }) do
      if type(L[k]) == "string" then names[#names + 1] = L[k] end
    end
    textWidth(F.tab, table.concat(names, " "))
  end,
  function() textWidth(F.bar, "0123456789:% " .. clockText(12, 34) .. clockText(23, 59)) end,
  function() if ctx.downloads then ctx.downloads.summary() end end,
}
local warmAt = 1
local function warmHome()
  local f = WARM_STEPS[warmAt]
  if not f then return true end
  warmAt = warmAt + 1
  local t0 = now_ms()
  local ok, err = pcall(f)
  warmNet = false -- (the first step sets it; an error must not leave it on)
  if not ok then U.log("ui: warm step " .. (warmAt - 1) .. ": " .. tostring(err)) end
  local took = now_ms() - t0
  if took >= 20 then U.log(string.format("ui: warm step %d took %d ms", warmAt - 1, took)) end
  return WARM_STEPS[warmAt] == nil
end

-- More of the same while the greeting still waits anyway (never on a quick return, never holding
-- the splash): the letters of the library's heading and small text (F.head, F.meta: the first
-- library frame of a run spent ~100 ms making them), a run of characters a step.
local ASCII = {}
for c = 32, 126 do ASCII[#ASCII + 1] = string.char(c) end
ASCII = table.concat(ASCII)
local MORE_STEPS = {
  function() textWidth(F.head, (L.library or "") .. "0123456789") end,
  function() textWidth(F.meta, ASCII:sub(1, 32)) end,
  function() textWidth(F.meta, ASCII:sub(33, 64)) end,
  function() textWidth(F.meta, ASCII:sub(65) .. "\194\183") end, -- (and the Retro header's middle dot)
}
local moreAt = 1
local function warmMore()
  local f = MORE_STEPS[moreAt]
  if not f then return true end
  moreAt = moreAt + 1
  local t0 = now_ms()
  local ok, err = pcall(f)
  if not ok then U.log("ui: warm more " .. (moreAt - 1) .. ": " .. tostring(err)) end
  local took = now_ms() - t0
  if took >= 20 then U.log(string.format("ui: warm more %d took %d ms", moreAt - 1, took)) end
  return MORE_STEPS[moreAt] == nil
end

return {
  warmHome = warmHome, warmMore = warmMore,
  hit = hit, dispatchTap = dispatchTap, endFrame = endFrame, toast = toast, drawToast = drawToast,
  toastShown = function() return toastMsg ~= nil end,
  enterGlyph = enterGlyph, backGlyph = backGlyph, clockText = clockText, readStatus = readStatus,
  refreshStatus = refreshStatus, status = status, drawStatus = drawStatus, drawWifi = drawWifi,
  drawBattery = drawBattery,
  drawTabs = drawTabs, rollTabs = rollTabs, statusLeft = function() return statusLeft end, drawHints = drawHints, batt = batt, checkBattery = checkBattery,
  hintButton = hintButton, hintTargets = hintTargets, pill = pill, PILL_H = PILL_H,
}

end
