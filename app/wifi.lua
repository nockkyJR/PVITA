-- Wi-Fi. Lua Player Plus reads the Wi-Fi state (Network.isWifiEnabled) but cannot switch it or
-- ask the Vita to connect, so this goes through app0:/plugins/vhwifi.suprx (native/vhwifi, our own
-- module, built by tools/build_wifi.py): System.loadUserPlugin runs its one job in module_start,
-- then System.unloadUserPlugin takes it out again (about 40 ms on the Vita). The request goes in
-- wifi_req.txt ("on", "off", "icm" or "query"); the module answers in wifi_state.txt:
--   config=0x... on=0|1 blocked=0|1 set=0x... reg=0x... after=0x... net=N ip=X icm=0x... via=X
-- on: the radio was on when asked; blocked: the Vita does not let it be switched now; set: the
-- switch's result (0: done, 1: not tried); reg: the Settings switch kept in step (same codes);
-- after: the flags once the request was handled; net: netctl state (3 connected, 1-2 connecting,
-- 0 disconnected, -1 unknown); ip: the address or "-"; icm/via: the reconnect ("turbo": Wi-Fi
-- Turbo's mailbox took it, "net": our own IcmConnect, "busy"/"none": not sent, "up": already
-- connected, "off": radio off, "-": not asked). Older modules leave out net..via: parse() copes.
--
-- Reconnect. After a PSP/PS1 game the radio is still on, but the Vita has left the access point
-- and stock firmware (or Wi-Fi Turbo's slow 30 s retries) takes 50-80 s to rejoin. So while PVITA
-- runs, when the status bar's reading (ui.status.wifi, polled every 2 s; no file I/O here) says
-- "not connected" for FIRST_MS - after Wi-Fi Turbo's own 5 s same-AP rejoin - this sends one
-- "icm", then backs off (GAPS_MS). After a launch (noteLaunch, from splash.lua) the first one may
-- go RETURN_FIRST_MS after PVITA starts again. A radio the user turned off is left alone.
--
-- Exports: query(), set(on) -> answer table (raw, on, blocked, set, reg, switched, config, after,
-- net, ip, icm, via) or nil, why; reconnect() (same); link() -> "up" | "connecting" | "down" |
-- nil (unknown), cheap; noteLaunch(kind, titleId) (kind "psp" | "emu" | "vita"); notePspLaunch()
-- (= noteLaunch("psp")); update() (every frame, from index.lua).

return function(ctx)

local U, L = ctx.util, ctx.L
local log, now_ms, readText, writeText, exists = U.log, U.now_ms, U.readText, U.writeText, U.exists

local PLUGIN = "app0:/plugins/vhwifi.suprx"
local DIR = ctx.DATA_DIR
local REQ_FILE, STATE_FILE = DIR .. "/wifi_req.txt", DIR .. "/wifi_state.txt"
local LAUNCH_FILE, OLD_PSP_FILE = DIR .. "/wifi_launch.txt", DIR .. "/wifi_psp.txt"
local TICK_MS = 1000          -- update() looks at the status at most this often
local FIRST_MS = 8000         -- link down this long (Wi-Fi Turbo rejoins at 5 s) before the first send
local RETURN_FIRST_MS = 6000  -- after a launch: first send this long after PVITA starts, if still down
local GAPS_MS = { 20000, 40000, 60000 } -- between sends in one outage; the last repeats
local STABLE_MS = 30000       -- link up this long: the next outage starts the back-off afresh
local SWITCH_ON_MS = 6000     -- after the quick menu turns Wi-Fi on (stock firmware does not rejoin)
local FAIL_MAX = 3            -- module failures in a row before sends drop to the longest gap
local CONNECTING_MS = 20000   -- "connecting" shown this long after a send while still down

local function parse(s)
  if type(s) ~= "string" then return nil end
  local t = {}
  for k, v in s:gmatch("(%a+)=(%S+)") do t[k] = v end
  if not t.config then return nil end
  t.raw = (s:gsub("%s+$", ""))
  t.on, t.blocked = t.on == "1", t.blocked == "1"
  t.set, t.reg = tonumber(t.set), tonumber(t.reg)
  t.switched = t.set == 0
  t.net = tonumber(t.net) -- nil from an older module
  t.icm = tonumber(t.icm)
  if t.ip == "-" then t.ip = nil end
  return t
end

local function run(req)
  if not System.loadUserPlugin then return nil, "no loadUserPlugin" end
  if not exists(PLUGIN) then return nil, "no " .. PLUGIN end
  pcall(System.deleteFile, STATE_FILE)
  local okW, errW = pcall(writeText, REQ_FILE, req)
  if not okW then return nil, "request: " .. tostring(errW) end
  local ok, id = pcall(System.loadUserPlugin, PLUGIN)
  if not ok then return nil, "load: " .. tostring(id) end
  if type(id) ~= "number" or id < 0 then return nil, "load returned " .. tostring(id) end
  local okU, errU = pcall(System.unloadUserPlugin, id)
  if not okU then log("wifi: unload: " .. tostring(errU)) end
  local answer = parse(readText(STATE_FILE))
  if not answer then return nil, "no answer" end
  return answer
end

local function guarded(req)
  local ok, a, why = pcall(run, req)
  if not ok then return nil, a end
  return a, why
end

-- The reconnect state for this run of PVITA.
--   downAt    when the status bar first read "not connected" in this outage (nil: up / unknown)
--   upAt      when the link came up (nil: down / unknown)
--   sends     reconnects tried since the link was last up for STABLE_MS (back-off index)
--   lastAt    the last try; sentAt: the last one that went out, until the link has a signal
--   nextAt    no send before this (nil: none planned)
--   paused    nil, or "off": the radio is off, no sends until it is seen on
--   fails     module failures in a row (no answer); from FAIL_MAX on, sends wait the longest gap
--   back      a launch PVITA came back from: { kind, id, up } (nil: a plain start)
local rc = { downAt = nil, upAt = nil, sends = 0, lastAt = nil, sentAt = nil, nextAt = nil, paused = nil, back = nil,
             fails = 0, tickAt = 0, startAt = now_ms() }

do -- the launch PVITA came back from, if any (one read at start-up, never per frame)
  local s = exists(LAUNCH_FILE) and readText(LAUNCH_FILE)
  pcall(System.deleteFile, OLD_PSP_FILE) -- left by 0.4.x
  if s then
    pcall(System.deleteFile, LAUNCH_FILE)
    local kind, id, up = s:match("^(%S+)%s+(%S+)%s+(%d)")
    if kind then
      rc.back = { kind = kind, id = id, up = up == "1" }
      rc.nextAt = rc.startAt + RETURN_FIRST_MS
      log(string.format("wifi: back from a %s launch (%s), link was %s before", kind, id,
        rc.back.up and "up" or "down"))
    end
  end
end

local function query() return guarded("query") end

-- After a switch the answer's on is still the state before it; on is updated when it switched.
local function set(on)
  local a, why = guarded(on and "on" or "off")
  if a and a.switched then
    a.on = on
    if on then
      -- stock firmware does not rejoin after the switch: plan a reconnect after Wi-Fi Turbo's own
      -- 5 s rejoin has had its chance
      rc.paused, rc.sends, rc.downAt = nil, 0, rc.downAt or now_ms()
      rc.nextAt = now_ms() + SWITCH_ON_MS
    else
      rc.paused, rc.nextAt = "off", nil
    end
  end
  return a, why
end

local function reconnect()
  local a, why = guarded("icm")
  return a, why
end

local function statusWifi()
  local s = ctx.ui and ctx.ui.status
  if type(s) ~= "table" then return nil end
  return s.wifi
end

-- Cheap: the status bar's reading plus what this module did last. Never touches a file.
local function link()
  local w = statusWifi()
  if type(w) == "number" then
    if w > 0 or (rc.upAt and now_ms() - rc.upAt > 3000) then return "up" end
    return "connecting" -- isWifiEnabled is true while connecting too; the level comes once joined
  end
  if w == false then
    if rc.sentAt and now_ms() - rc.sentAt < CONNECTING_MS and not rc.paused then return "connecting" end
    return "down"
  end
  return nil
end

local function noteLaunch(kind, titleId)
  local up = type(statusWifi()) == "number"
  local ok, err = pcall(writeText, LAUNCH_FILE,
    string.format("%s %s %d", tostring(kind or "vita"), tostring(titleId or "-"), up and 1 or 0))
  if not ok then log("wifi: before a launch: " .. tostring(err)) end
  log(string.format("wifi: before a %s launch (%s), link %s", tostring(kind), tostring(titleId),
    up and "up" or "down"))
end

local function notePspLaunch() noteLaunch("psp", "-") end

local function send(n)
  rc.sends = rc.sends + 1
  local a, why = reconnect()
  log(string.format("wifi: reconnect %d (down %d s): %s", rc.sends,
    rc.downAt and math.floor((n - rc.downAt) / 1000) or -1, a and a.raw or tostring(why)))
  if not a then
    -- the module could not run (a file or load error, maybe passing): back off as usual; after
    -- FAIL_MAX in a row keep trying, but only at the longest gap
    rc.fails, rc.lastAt = rc.fails + 1, n
    rc.nextAt = n + (rc.fails >= FAIL_MAX and GAPS_MS[#GAPS_MS] or GAPS_MS[math.min(rc.sends, #GAPS_MS)])
    return
  end
  rc.fails = 0
  if a.via == "off" then
    rc.paused, rc.nextAt = "off", nil
    log("wifi: radio off, not reconnecting")
    return
  end
  rc.lastAt = n
  if a.via == "turbo" or a.via == "net" then
    rc.sentAt = n
    if rc.sends == 1 and rc.back and rc.back.kind == "psp" then ctx.ui.toast(L.wifiReconnecting or "Wi-Fi") end
  end
  -- "up", "busy", "none": nothing went out; try again after the same back-off
  rc.nextAt = n + GAPS_MS[math.min(rc.sends, #GAPS_MS)]
end

local function update()
  local n = now_ms()
  if n < rc.tickAt or ctx.st.screen == "splash" then return end
  rc.tickAt = n + TICK_MS
  local w = statusWifi()
  if type(w) == "number" then -- connected, or connecting (level 0)
    if rc.downAt then
      log(string.format("wifi: link back after %d s, %d sent", math.floor((n - rc.downAt) / 1000), rc.sends))
    end
    if w > 0 and rc.sentAt then ctx.ui.toast(L.wifiReconnected or "Wi-Fi"); rc.sentAt = nil end
    rc.downAt, rc.upAt = nil, rc.upAt or n
    if rc.paused == "off" then rc.paused = nil end -- turned on elsewhere (Settings)
    if n - rc.upAt >= STABLE_MS then rc.sends, rc.sentAt = 0, nil end
    rc.nextAt, rc.back = nil, nil
    return
  end
  if w ~= false then return end -- unknown: Network not started (yet)
  rc.upAt = nil
  if not rc.downAt then -- a new outage
    rc.downAt = n
    local at = n + FIRST_MS
    if rc.nextAt then at = math.min(at, rc.nextAt) end -- after a launch / a switch-on: sooner
    if rc.lastAt then at = math.max(at, rc.lastAt + GAPS_MS[math.min(math.max(rc.sends, 1), #GAPS_MS)]) end
    rc.nextAt = at
  end
  if rc.paused or not rc.nextAt or n < rc.nextAt then return end
  send(n)
end

return { query = query, set = set, reconnect = reconnect, link = link, noteLaunch = noteLaunch,
         notePspLaunch = notePspLaunch, update = update }

end
