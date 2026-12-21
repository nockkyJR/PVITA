-- Pad and touch input: button edges with key repeat, then the screen in front (or the open
-- panel) gets them. Taps go to the touch targets ui.lua collected while drawing.
--
-- P, the table each screen's input(P) gets: right, left, up, down (with repeat), enter, back,
-- tri, square, l, r, select, start (true on the frame the button goes down).
--
-- touch (shared, read it through input.touch): the front-panel finger, in screen pixels
-- (960 x 544: Controls.readTouch already scales the panel's 1920 x 1088 reports down).
--   active      a finger is down
--   x0, y0, t0  where and when (now_ms) it went down
--   x, y        where it is now; dx, dy = x - x0, y - y0
--   vx, vy      velocity in pixels per second (smoothed; kept after the release, for flicks)
--   moved       it went TAP_SLOP pixels or more from (x0, y0): this touch is not a tap
--   released    true on the one frame the finger came up
--   claimed     set it (to any value) while a screen uses the drag (a swipe): no tap on release
--   panelChanged()  the same as input.panelChanged (store.lua gets only this table)
-- A tap is dispatched on the release, at (x0, y0), when the finger stayed within TAP_SLOP
-- pixels, was down less than TAP_MS and nobody claimed it.
--
-- A finger belongs to what was in front when it went down: st.screen, st.overlay (a closing one
-- counts as gone) with the question box inside it (overlay.confirm: quick menu, Settings), and
-- the panel generation. A screen calls panelChanged() when a panel inside it opens or closes or
-- what is under the finger is replaced without st.screen or st.overlay changing (the library's
-- Sort and filter menu, toolbar focus, a tab, a search; the Homebrew dialog and pages, and its
-- grid filled again), and when the selection moves, so that a held Play, tile or hint would act
-- on another title (Home's row and the library grid moved by the pad or by a glide, the Homebrew
-- grid and detail buttons moved by the pad) - but not when the finger itself moves it (its swipe
-- or drag). When any of it changes while the finger is down, that touch is lost: active goes
-- false (no tap, no drag, no swipe or glide carries on into what is in front now) and the finger
-- is ignored until it lifts; the next touch starts afresh.
--
-- Input block: setBlocked(true, who) makes the app ignore the pad and the touch (the system
-- keyboard is open, for example: touches still reach the app under it). After the last block is
-- lifted, input stays ignored until every button, the stick and the touch are released. The
-- system keyboard (Keyboard.getState() == RUNNING) blocks by itself.
--
-- Button hints are tappable: ui.drawHints calls press(name) (a P key, like "tri"), and the next
-- frame's P has it, as if that button had gone down. SELECT is Search in the Game Library and
-- nothing elsewhere.
--
-- Exports: handle (once per frame, before update), touch, setBlocked, isBlocked, press,
-- panelChanged.

return function(ctx)

local U, st, HB = ctx.util, ctx.st, ctx.HB
local DATA_DIR = ctx.DATA_DIR
local now_ms, log, exists, hex = U.now_ms, U.log, U.exists, U.hex

local TAP_SLOP, TAP_MS = 16, 700

local held = {}
-- t: now (ms), read once for the pass by readPad
local function edge(key, isDown, repeatable, t)
  local s = held[key]
  if not isDown then held[key] = nil; return false end
  if not s then held[key] = { next = t + 380 }; return true end
  if repeatable and t >= s.next then s.next = t + 85; return true end
  return false
end

-- Input trace for development: with ux0:data/VitaHome/debug_input.txt present, every change of
-- the pad bits is logged with a timestamp (used to measure injected button presses).
local DEBUG_INPUT = exists(DATA_DIR .. "/debug_input.txt")
local lastPad = 0

-- The presses of this frame. One table, filled again every frame (no garbage per frame): the
-- screens read it during the frame and keep nothing of it.
local P = {}
local function readPad(pad, ax, ay)
  local on, t = Controls.check, now_ms()
  P.right = edge("right", on(pad, SCE_CTRL_RIGHT) or ax > 200, true, t)
  P.left = edge("left", on(pad, SCE_CTRL_LEFT) or ax < 55, true, t)
  P.up = edge("up", on(pad, SCE_CTRL_UP) or ay < 55, true, t)
  P.down = edge("down", on(pad, SCE_CTRL_DOWN) or ay > 200, true, t)
  P.enter = edge("enter", on(pad, st.ENTER), false, t)
  P.back = edge("back", on(pad, st.BACK), false, t)
  P.tri = edge("tri", on(pad, SCE_CTRL_TRIANGLE), false, t)
  P.square = edge("square", on(pad, SCE_CTRL_SQUARE), false, t)
  P.l = edge("l", on(pad, SCE_CTRL_LTRIGGER), false, t)
  P.r = edge("r", on(pad, SCE_CTRL_RTRIGGER), false, t)
  P.select = edge("select", on(pad, SCE_CTRL_SELECT), false, t)
  P.start = edge("start", on(pad, SCE_CTRL_START), false, t)
  return P
end

---------------------------------------------------------------- touch

local touch = {
  active = false, x0 = 0, y0 = 0, t0 = 0, x = 0, y = 0, dx = 0, dy = 0, vx = 0, vy = 0,
  moved = false, released = false, claimed = nil, TAP_SLOP = TAP_SLOP, TAP_MS = TAP_MS,
}
local lastTouchAt = 0

-- Whose the finger is (see the top). panelGen: the panel generation (panelChanged).
local panelGen = 0
local function panelChanged() panelGen = panelGen + 1 end
touch.panelChanged = panelChanged

-- What is in front now: screen, panel, the panel's question box, panel generation.
local function owner()
  local o = st.overlay
  if o and o.closing then o = nil end
  return st.screen, o or false, (o and o.confirm) or false, panelGen
end

local function setOwner(t) t[1], t[2], t[3], t[4] = owner() end

local function isOwner(t)
  local s, o, c, g = owner()
  return t[1] == s and t[2] == o and t[3] == c and t[4] == g
end

local touchOwner = {} -- owner() when the finger went down
local lost = false    -- the finger that is down lost its owner: ignored until it lifts

-- This touch does nothing more (input blocked, or its owner changed); stillDown: ignore the
-- finger until it lifts.
local function dropTouch(stillDown)
  touch.active, touch.released, touch.moved, touch.vx, touch.vy = false, false, false, 0, 0
  lost = stillDown or false
end

-- Follow the finger; returns the tap point on the frame a tap ends.
local function trackTouch(tx, ty)
  local n = now_ms()
  touch.released = false
  if tx then
    if lost then return nil end
    if not touch.active then
      touch.active, touch.x0, touch.y0, touch.t0 = true, tx, ty, n
      touch.x, touch.y, touch.dx, touch.dy, touch.vx, touch.vy = tx, ty, 0, 0, 0, 0
      touch.moved, touch.claimed = false, nil
      setOwner(touchOwner)
    elseif not isOwner(touchOwner) then
      dropTouch(true)
      return nil
    else
      local dt = math.max(n - lastTouchAt, 1)
      touch.vx = touch.vx * 0.5 + (tx - touch.x) * 1000 / dt * 0.5
      touch.vy = touch.vy * 0.5 + (ty - touch.y) * 1000 / dt * 0.5
      touch.x, touch.y = tx, ty
      touch.dx, touch.dy = tx - touch.x0, ty - touch.y0
      if touch.dx * touch.dx + touch.dy * touch.dy >= TAP_SLOP * TAP_SLOP then touch.moved = true end
    end
    lastTouchAt = n
    return nil
  end
  lost = false
  if not touch.active then return nil end
  if not isOwner(touchOwner) then dropTouch(); return nil end
  touch.active, touch.released = false, true
  -- how long it was down: up to the last frame it was seen (a slow frame does not lengthen it)
  if not touch.moved and touch.claimed == nil and lastTouchAt - touch.t0 < TAP_MS then return touch.x0, touch.y0 end
  return nil
end

---------------------------------------------------------------- tapped button hints

local queued = {} -- P keys pressed by a tap on their hint, for the next frame

local queuedFor = nil -- owner() when they were tapped: they press only if it is still in front
local function press(name)
  queued[name] = true
  queuedFor = queuedFor or {}
  setOwner(queuedFor)
end

---------------------------------------------------------------- input block

local blockedBy = {}    -- who is blocking input: "keyboard", or a name given to setBlocked
local waitRelease = false

local function setBlocked(on, who)
  blockedBy[who or "app"] = on and true or nil
  if on then waitRelease = true end
end

local function isBlocked() return waitRelease or next(blockedBy) ~= nil end

local function keyboardOpen()
  if not Keyboard or not Keyboard.getState or RUNNING == nil then return false end
  local ok, state = pcall(Keyboard.getState)
  return ok and state == RUNNING
end

local PAD_BUTTONS = { SCE_CTRL_SELECT, SCE_CTRL_START, SCE_CTRL_UP, SCE_CTRL_RIGHT, SCE_CTRL_DOWN,
                      SCE_CTRL_LEFT, SCE_CTRL_LTRIGGER, SCE_CTRL_RTRIGGER, SCE_CTRL_TRIANGLE,
                      SCE_CTRL_CIRCLE, SCE_CTRL_CROSS, SCE_CTRL_SQUARE }

local function anythingDown(pad, ax, ay, tx)
  if tx ~= nil or ax > 200 or ax < 55 or ay > 200 or ay < 55 then return true end
  for _, b in ipairs(PAD_BUTTONS) do
    if Controls.check(pad, b) then return true end
  end
  return false
end

---------------------------------------------------------------- each frame

local function handleInput()
  local pad = Controls.read()
  if DEBUG_INPUT and pad ~= lastPad then
    lastPad = pad
    log(string.format("pad %s t=%d", hex(pad), now_ms()))
  end
  local ax, ay = Controls.readLeftAnalog()
  ax, ay = ax or 128, ay or 128
  local tx, ty = Controls.readTouch()

  blockedBy.keyboard = keyboardOpen() or nil
  if next(blockedBy) ~= nil then waitRelease = true end
  if waitRelease then
    if next(blockedBy) ~= nil or anythingDown(pad, ax, ay, tx) then
      dropTouch()
      for k in pairs(queued) do queued[k] = nil end
      return
    end
    waitRelease = false
    held = {}
  end

  local P = readPad(pad, ax, ay)
  -- a hint tapped last frame presses its button now, if the same screen and panel are in front
  if queuedFor and isOwner(queuedFor) then
    for k in pairs(queued) do P[k] = true end
  end
  for k in pairs(queued) do queued[k] = nil end
  queuedFor = nil
  local tapX, tapY = trackTouch(tx, ty)
  if tx ~= nil then st.lastInputAt = now_ms() end
  for _, v in pairs(P) do if v then st.lastInputAt = now_ms(); break end end

  if st.launching then return end

  if st.screen == "splash" then
    local splash = ctx.splash
    if (P.enter or P.back or P.start or tapX) and splash.state.loaded and now_ms() - splash.state.t0 > 600 then splash.startOut() end
    return
  end

  if st.overlay then ctx.overlays.input(P)
  elseif st.screen == "home" then ctx.home.input(P)
  elseif st.screen == "library" then ctx.library.input(P)
  elseif st.screen == "store" then HB.mod.input(P) end

  -- a button that launched, opened the keyboard or changed what is in front this frame wins
  -- over a tap let go in it
  if tapX and not st.launching and not isBlocked() and isOwner(touchOwner) then ctx.ui.dispatchTap(tapX, tapY) end
end

return { handle = handleInput, touch = touch, setBlocked = setBlocked, isBlocked = isBlocked, press = press,
         panelChanged = panelChanged }

end
