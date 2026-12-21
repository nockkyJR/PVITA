-- Agent mode: what an agent testing PVITA over Wi-Fi needs so that it never presses blind
-- (tools/vita_test.py). Off unless ux0:data/VitaHome/agent_mode is there (its first word is the
-- run's token); looked for once a second, so nothing is read or written per frame otherwise.
--
-- While on, agent_state.txt says where PVITA is, one line:
--   <token> <seq> screen=home tab=games sys=- sel=PCSE01056 block=- launching=0 enter=circle reply=-
-- seq goes up with each write. block names what takes the pad first (an overlay's kind, the
-- library's menu or panel, the search keyboard, "splash"), "-" when nothing does. It is written
-- when that line changes, at most every WRITE_MS, the last change always (a change inside the
-- wait is written once the wait is over), and at once when agent mode comes on.
--
-- agent_cmd.txt, one command, taken (deleted) at the next check:
--   show <ID>   the Game Library with that title selected (Retro at its system for a ROM; else All,
--               or Hidden for a hidden title), whatever was open closed; reply=show:<ID>:ok or
--               :notfound (no such title); :busy (a launch, the splash or the Homebrew screen)
--               leaves the command for the next check
--   gc <nonce>  a full garbage collection; reply=gc:<nonce>,<Lua KB>/<icons held>:ok (a soak checkpoint)
--   failtest    (Home, nothing open) launch a title that is not there and exit, as a launch that
--               fails: Return to Launcher should open PVITA again (tools/build_rtl.py, seventh change)
-- The reply stays in the state line until the next command. A launch is still guarded by
-- agent_launch.txt (splash.lua): the agent arms it for the title it means to start.
return function(ctx)

local U, st = ctx.util, ctx.st
local DATA_DIR = ctx.DATA_DIR
local now_ms, log, exists, readText, writeText = U.now_ms, U.log, U.exists, U.readText, U.writeText

local MODE_FILE = DATA_DIR .. "/agent_mode"
local STATE_FILE = DATA_DIR .. "/agent_state.txt"
local CMD_FILE = DATA_DIR .. "/agent_cmd.txt"
local CHECK_MS = 1000
local WRITE_MS = 250
local FAIL_URI = "psgm:play?titleid=VHFAIL000" -- failtest: no such title

local a = { on = false, token = nil, seq = 0, written = nil, wroteAt = 0, checkAt = 0, reply = "-" }

local function blocker()
  local o = st.overlay
  if o then return o.kind or "panel" end
  if st.screen == "splash" then return "splash" end
  local lib = ctx.library.lib
  if st.screen == "library" then
    if ctx.library.typing and ctx.library.typing() then return "keyboard" end
    if lib.panel then return "menu" end
    if lib.menu then return "sortmenu" end
  end
  return "-"
end

local function stateLine()
  local lib = ctx.library.lib
  local inLib = st.screen == "library"
  local okC, cur = pcall(ctx.home.current)
  return table.concat({
    "screen=" .. tostring(st.screen),
    "tab=" .. tostring(inLib and lib.tab or st.tab),
    "sys=" .. tostring(inLib and lib.sys or "-"),
    "sel=" .. tostring(okC and cur and cur.id or "-"),
    "block=" .. blocker(),
    "launching=" .. (st.launching and "1" or "0"),
    "enter=" .. (st.ENTER == SCE_CTRL_CIRCLE and "circle" or "cross"),
    "reply=" .. a.reply,
  }, " ")
end

local function write(line)
  a.seq = a.seq + 1
  local ok, err = pcall(writeText, STATE_FILE, a.token .. " " .. a.seq .. " " .. line .. "\n")
  if not ok then log("agent: state not written: " .. tostring(err)) end
  a.written, a.wroteAt = line, now_ms()
end

-- show <ID>: the library at that title.
local function show(id)
  if st.launching or st.screen == "splash" or st.screen == "store" then return "busy" end
  local it = ctx.titles.find(id)
  if not it or it.lib or it.store then return "notfound" end
  if st.overlay then ctx.overlays.close() end
  if st.screen == "library" and ctx.library.lib.panel then ctx.library.closePanel() end
  local tabs
  if it.rom then tabs = { { "retro", it.rom.system } }
  elseif ctx.titles.isHidden(id) then tabs = { { "hidden" } }
  else tabs = { { "all" } } end
  for _, t in ipairs(tabs) do
    ctx.library.reopen(t[1], t[2], id, "")
    local cur = ctx.home.current()
    if cur and cur.id == id then return "ok" end
  end
  return "notfound"
end

-- A command that finds PVITA busy stays for the next check (reply ...:busy meanwhile).
local function runCommand()
  local text = readText(CMD_FILE) or ""
  local cmd, arg = text:match("^%s*(%S+)%s*(%S*)")
  if not cmd then return end -- empty: still being written (the next check reads it)
  local res
  if cmd == "show" and arg ~= "" then
    local ok, r = pcall(show, arg)
    res = ok and r or "failed"
    if not ok then log("agent: show " .. arg .. ": " .. tostring(r)) end
  elseif cmd == "failtest" and st.screen == "home" and not st.launching and not st.overlay then
    -- Return to Launcher's failed-launch reopen (tools/build_rtl.py): a launch of a title that is not
    -- there, then PVITA exits as after any launch; RTL should open PVITA again
    pcall(System.deleteFile, CMD_FILE)
    log("agent: failtest: launching " .. FAIL_URI .. " and exiting")
    pcall(System.executeUri, FAIL_URI)
    System.exit()
    return
  elseif cmd == "gc" then
    -- a soak test's checkpoint: a full collection, then the Lua heap (KB) and the icons held
    collectgarbage("collect")
    local icons = ctx.titles.liveIcons and ctx.titles.liveIcons() or -1
    arg = string.format("%s,%d/%d", arg ~= "" and arg or "-", math.floor(collectgarbage("count")), icons)
    res = "ok"
  else
    res = "unknown"
  end
  if res ~= "busy" then pcall(System.deleteFile, CMD_FILE) end
  local reply = tostring(cmd) .. ":" .. (arg ~= "" and arg or "-") .. ":" .. res
  if reply ~= a.reply then log("agent: " .. reply) end
  a.reply = reply
end

local function step()
  local n = now_ms()
  if n >= a.checkAt then
    a.checkAt = n + CHECK_MS
    local on = exists(MODE_FILE)
    if on and not a.on then
      a.on, a.token, a.seq, a.reply = true, ((readText(MODE_FILE) or ""):match("%S+") or "-"), 0, "-"
      log("agent: agent mode on (token " .. a.token .. ")")
      write(stateLine())
    elseif not on and a.on then
      a.on, a.written = false, nil
      pcall(System.deleteFile, STATE_FILE)
      log("agent: agent mode off")
    end
    if a.on and exists(CMD_FILE) then runCommand() end
  end
  if not a.on then return end
  local line = stateLine()
  if line ~= a.written and n - a.wroteAt >= WRITE_MS then write(line) end
end

local function update()
  local ok, err = pcall(step)
  if not ok then log("agent: " .. tostring(err)); a.checkAt = now_ms() + 10 * CHECK_MS end
end

return { update = update, isOn = function() return a.on end }

end
