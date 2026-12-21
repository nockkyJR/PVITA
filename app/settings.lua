-- Settings: the values (S, ux0:data/VitaHome/settings.txt), their rows in the Settings panel, and
-- that panel's drawing and input. The panel is an overlay (overlays.lua opens and closes it).
--
-- Exports: S (one table for the whole run), load, save, ROWS, open(action: the action row to select,
-- optional), change, draw, input.

return function(ctx)

local U, st = ctx.util, ctx.st
local L, STRINGS = ctx.L, ctx.strings.STRINGS
local W, H, DATA_DIR = ctx.W, ctx.H, ctx.DATA_DIR
local text, textWidth, white, withAlpha = U.text, U.textWidth, U.white, U.withAlpha
local IMG, F = U.IMG, U.F
local readText, writeText = U.readText, U.writeText

-- ux0:data/VitaHome/settings.txt, one "key=value" per line
local S = { lang = "en", clock24 = true, artBg = true, homeLimit = 15, welcome = true, libSort = "recent" }
local SETTING_KEYS = { "lang", "clock24", "artBg", "homeLimit", "welcome", "libSort" }

local function loadSettings()
  local s = readText(DATA_DIR .. "/settings.txt")
  if s then
    for k, v in s:gmatch("([%w_]+)%s*=%s*([^\r\n]*)") do
      local cur = S[k]
      if type(cur) == "boolean" then S[k] = (v == "1" or v == "true")
      elseif type(cur) == "number" then S[k] = tonumber(v) or cur
      elseif type(cur) == "string" then S[k] = v end
    end
  else
    -- v0.1 kept the language in lang.txt
    local lang = (readText(DATA_DIR .. "/lang.txt") or ""):match("%a+")
    if lang then S.lang = lang:lower() end
  end
  if not STRINGS[S.lang] then S.lang = "en" end
  if not ({ recent = true, az = true, played = true, playtime = true })[S.libSort] then S.libSort = "recent" end
end

local function saveSettings()
  local out = {}
  for _, k in ipairs(SETTING_KEYS) do
    local v = S[k]
    if type(v) == "boolean" then v = v and "1" or "0" end
    out[#out + 1] = k .. "=" .. tostring(v)
  end
  pcall(writeText, DATA_DIR .. "/settings.txt", table.concat(out, "\n") .. "\n")
end

local function onOff(v) return v and L.on or L.off end

local SETTINGS_ROWS = {
  { key = "clock24", values = { true, false }, label = function() return L.clock end,
    show = function(v) return v and L.clock24 or L.clock12 end },
  { key = "artBg", values = { true, false }, label = function() return L.artBg end, show = onOff },
  { key = "homeLimit", values = { 10, 15, 20, 0 }, label = function() return L.homeItems end,
    show = function(v) return v <= 0 and L.all or tostring(v) end },
  { key = "welcome", values = { true, false }, label = function() return L.welcome end, show = onOff },
  { label = function() return L.about end, show = function() return "PVITA " .. ctx.VERSION end },
}

-- Settings added by later features. In your block: S.<key> = <default>,
-- SETTING_KEYS[#SETTING_KEYS + 1] = "<key>", and table.insert(SETTINGS_ROWS, #SETTINGS_ROWS, row)
-- to put a row above About.
-- [titles] settings: add below this line

-- [psp] settings: add below this line
S.psp = false -- PSP games (ISOs, EBOOTs, Adrenaline bubbles) in Games: psp.lua
SETTING_KEYS[#SETTING_KEYS + 1] = "psp"
table.insert(SETTINGS_ROWS, #SETTINGS_ROWS, { key = "psp", values = { false, true },
  label = function() return L.pspGames end, show = onOff })

-- [roms] settings: add below this line
-- Retro emulators: an action row (after PSP games, before Reduce motion) that opens roms.lua's list
-- of systems, each with the emulator and core its games start in (kept in roms/choice.txt, not here).
table.insert(SETTINGS_ROWS, #SETTINGS_ROWS, { action = "roms", label = function() return L.romEmulators end,
  show = function() return "" end })

-- Categories: an action row that opens categories.lua's list (kept in categories.txt, not here).
table.insert(SETTINGS_ROWS, #SETTINGS_ROWS, { action = "cats", label = function() return L.categories end,
  show = function()
    local n = ctx.categories and #ctx.categories.all() or 0
    return n == 1 and L.catOne or string.format(L.catCount, n)
  end })

-- [quick] settings: add below this line
-- Reduce motion: read by util (easeOut, easeOutBack, approach) and background.lua as they draw.
S.reduceMotion = false
SETTING_KEYS[#SETTING_KEYS + 1] = "reduceMotion"
table.insert(SETTINGS_ROWS, #SETTINGS_ROWS, { key = "reduceMotion", values = { false, true },
  label = function() return L.reduceMotion end, show = onOff })
-- Rebuild cache: an action row (no key): Enter or a tap asks first, Cancel selected.
-- Its value shows what the last rebuild did (o.note on the open panel).
table.insert(SETTINGS_ROWS, #SETTINGS_ROWS, { action = "rebuild", label = function() return L.rebuildCache end,
  show = function(_, o) return o and o.note or "" end })

-- [library] settings: add below this line
-- libSort (above): the Game Library's order, "recent", "az", "played" (launches) or "playtime".
-- libFilter: its tab, "all", "games", "apps", "favs", "psp", "ps1", "ports", "emu", "retro" or "hidden"; one that is unknown or has
-- nothing to show opens as "games" (library.lua checks it when the library opens).
S.libFilter = "games"
SETTING_KEYS[#SETTING_KEYS + 1] = "libFilter"
-- romView: the Retro list's choices per system (library.lua: loadViews/saveViews), as
-- "<system or *>:<sort>:<0|1 reversed>:<regions shown, letters u e j o>:<0|1 played only>:<0|1 grid>" joined by ";".
S.romView = ""
SETTING_KEYS[#SETTING_KEYS + 1] = "romView"

-- action (optional): the action row to select ("roms": coming back from Retro emulators).
local function openSettings(action)
  local sel = 1
  for i, row in ipairs(SETTINGS_ROWS) do if action and row.action == action then sel = i end end
  ctx.overlays.open({ kind = "settings", sel = sel })
end

local function applySetting(key)
  local home = ctx.home
  if key == "lang" then
    ctx.strings.setLang(S.lang)
    home.LIB.title, home.LIB_PSP.title, home.LIB_PS1.title = L.library, L.library, L.library
    home.LIB_FAV.title = L.library
    if st.screen ~= "library" then home.onSelectionChanged(true) end
  elseif key == "homeLimit" then
    home.rebuild()
    if st.screen ~= "library" then home.onSelectionChanged(true) end
  elseif key == "artBg" and S.artBg then
    ctx.background.request(home.current())
  end
end

local function changeSetting(row, dir)
  if not row.key then return end
  local vals, idx = row.values, 1
  for i, v in ipairs(vals) do if v == S[row.key] then idx = i end end
  S[row.key] = vals[(idx - 1 + dir) % #vals + 1]
  st.overlay.dirty = true
  applySetting(row.key)
end

---------------------------------------------------------------- the Settings panel
-- Any number of rows: VISIBLE at a time, scrolled a whole row at a time (by the pad, which keeps
-- the selected row in view, or by a finger dragged up or down the list), with a scroll bar.
-- A tap on a row selects it, a tap on the selected row changes it (or runs it); the < and > of
-- every value row change it with one tap. Rows: { key, values, label(), show(value, o) } for a
-- value, { action = "rebuild", label(), show(_, o) } for an action (Enter or a tap).
-- The open panel (ctx.st.overlay): { kind = "settings", sel, top (first row shown), dirty,
-- confirm (a question, quickmenu.newConfirm), note (Rebuild cache's result), rebuild (frames
-- since "Rebuilding..." went up), drag (top when a finger started scrolling) }.

local PX, PY, PW, PH = 180, 72, 600, 400
local LIST_Y, ROW_STEP, ROW_H = 66, 46, 40
local VISIBLE = math.floor((PH - LIST_Y - 52) / ROW_STEP) -- 6

local function maxTop() return math.max(1, #SETTINGS_ROWS - VISIBLE + 1) end

local function keepInView(o)
  local top = o.top or 1
  if o.sel < top then top = o.sel elseif o.sel > top + VISIBLE - 1 then top = o.sel - VISIBLE + 1 end
  o.top = U.clamp(top, 1, maxTop())
end

local function runAction(o, row)
  if row.action == "roms" then
    if ctx.roms then
      if o.dirty then saveSettings(); o.dirty = false end -- this panel is replaced, not closed
      ctx.roms.openSettings()
    end
  elseif row.action == "cats" then
    if ctx.categories then
      if o.dirty then saveSettings(); o.dirty = false end -- this panel is replaced, not closed
      ctx.categories.openManage()
    end
  elseif row.action == "rebuild" then
    o.confirm = ctx.quickmenu.newConfirm(L.rebuildAsk, L.rebuildBody, L.rebuild, function()
      o.note, o.rebuild = L.rebuilding, 0
    end)
  end
end

-- Enter or a tap on the selected row: change a value forward, or run an action.
local function activate(o, row)
  if row.action then runAction(o, row) else changeSetting(row, 1) end
end

local function drawSettings(o, e)
  local ui = ctx.ui
  local hit = ui.hit
  if o.confirm and o.confirm.done then o.confirm = nil end
  if not o.top then keepInView(o) end
  Graphics.fillRect(0, W, 0, H, withAlpha(0, 0, 0, 150 * e))
  hit(0, 0, W, H, function() ctx.overlays.close() end)
  -- it drops in a little as it fades in (in place with Reduce motion)
  local mx, my = PX, PY + (U.reducedMotion() and 0 or 16 * (1 - e))
  local a = 255 * e
  Graphics.drawImage(mx, my, IMG.modal_l, white(a))
  hit(mx, my, mx + PW, my + PH, function() end) -- taps inside the panel don't close it
  text(F.head, mx + 28, my + 22, L.settings, white(a))
  local n = #SETTINGS_ROWS
  for i = o.top, math.min(n, o.top + VISIBLE - 1) do
    local row = SETTINGS_ROWS[i]
    local y = my + LIST_Y + (i - o.top) * ROW_STEP
    local on = (i == o.sel)
    local ty = y + ROW_H / 2 - F.label.size / 2 - 2
    if on then Graphics.drawImage(mx + 24, y, IMG.rowsel_l, white(a)) end
    local fg = on and withAlpha(17, 17, 17, a) or white(a * 0.9)
    local label = row.label()
    text(F.label, mx + 42, ty, label, fg)
    local vr = mx + PW - 58 -- the value's right edge
    local room = vr - (mx + 42 + textWidth(F.label, label) + 44)
    local v = U.fitText(F.status, row.show(row.key and S[row.key], o) or "", math.max(40, room))
    local vx = vr - textWidth(F.status, v)
    if row.key then
      local ac = on and fg or white(a * 0.4)
      text(F.label, vx - 22, ty, "<", ac)
      text(F.label, mx + PW - 46, ty, ">", ac)
    end
    text(F.status, vx, y + ROW_H / 2 - F.status.size / 2 - 2, v, on and fg or white(a * 0.65))
    hit(mx + 24, y, mx + 576, y + ROW_H, function()
      if o.sel == i then activate(o, row) else o.sel = i end
    end)
    if row.key then -- on top of the row: the arrows
      hit(vx - 44, y, vx - 2, y + ROW_H, function() o.sel = i; changeSetting(row, -1) end)
      hit(mx + PW - 60, y, mx + PW - 16, y + ROW_H, function() o.sel = i; changeSetting(row, 1) end)
    end
  end
  if n > VISIBLE then
    local bx, by = mx + PW - 14, my + LIST_Y
    local bh = VISIBLE * ROW_STEP - (ROW_STEP - ROW_H)
    local kh = math.max(24, bh * VISIBLE / n)
    local ky = by + (bh - kh) * (o.top - 1) / (maxTop() - 1)
    Graphics.fillRect(bx, bx + 4, by, by + bh, white(a * 0.12))
    Graphics.fillRect(bx, bx + 4, ky, ky + kh, white(a * 0.6))
  end
  local cur = SETTINGS_ROWS[o.sel]
  local hints = { { { ui.backGlyph() }, L.close } }
  if cur and (cur.key or cur.action) then hints[2] = { { ui.enterGlyph() }, cur.action and L.select or L.change } end
  ui.drawHints(hints, mx + PW - 24, my + PH - 40, e)
  if o.rebuild then o.rebuild = o.rebuild + 1 end
  if o.confirm then ctx.quickmenu.drawConfirm(o.confirm, e) end
end

-- Pad input while the Settings panel is open (P: see input.lua), and touch scrolling.
local function settingsInput(o, P)
  local clamp = U.clamp
  if o.rebuild then
    -- "Rebuilding..." has been on screen for a frame: now the slow part
    if o.rebuild >= 2 then
      o.rebuild = nil
      local ok, games, apps = ctx.quickmenu.rebuildCache()
      o.note = ok and string.format(L.rebuildDone, games, apps) or L.rebuildBusy
    end
    return
  end
  if o.confirm then
    if o.confirm.done then o.confirm = nil else ctx.quickmenu.confirmInput(o.confirm, P) end
    return
  end
  if not o.top then keepInView(o) end
  local t = ctx.input.touch
  if t.active then
    if not o.drag and t.moved and t.x0 >= PX and t.x0 <= PX + PW and t.y0 >= PY + LIST_Y
       and t.y0 <= PY + LIST_Y + VISIBLE * ROW_STEP then
      o.drag, t.claimed = o.top, "settings"
    end
    if o.drag then o.top = clamp(o.drag - math.floor(t.dy / ROW_STEP + 0.5), 1, maxTop()) end
  else
    o.drag = nil
  end
  local n = #SETTINGS_ROWS
  if P.up then o.sel = clamp(o.sel - 1, 1, n); keepInView(o) end
  if P.down then o.sel = clamp(o.sel + 1, 1, n); keepInView(o) end
  local row = SETTINGS_ROWS[o.sel]
  if row.key then
    if P.left then changeSetting(row, -1) end
    if P.right then changeSetting(row, 1) end
  end
  if P.enter then activate(o, row) end
  if P.back or P.start then ctx.overlays.close() end
end

return {
  S = S, load = loadSettings, save = saveSettings, ROWS = SETTINGS_ROWS, open = openSettings,
  change = changeSetting, draw = drawSettings, input = settingsInput,
}

end
