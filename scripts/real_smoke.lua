-- Headless UI run against your own saves (see playground/README.md, "Real data"):
--   lua5.1 scripts/real_smoke.lua [saves dir] [--generated] [--report-layout] [--layout-only] [--list-layout]
-- Walks both modes, their pages, Activity views, Settings and Stats sections, tool pages, item peek, craft
-- detail and AH tabs with four skins at normal and largest text. The window is checked at default and minimum size.
-- Layout findings fail the run, on generated data (where tests/layout_known.lua lists what is allowed, and a stale
-- entry fails too) and on real saves (reported by widget path, without drawn text). --report-layout (or
-- REAL_SMOKE_REPORT_LAYOUT=1) only reports them on real saves. --list-layout lists each finding once with its cells
-- (and, on generated data, its text). FAL_LOCALE=<locale> runs the client in that locale (tests/ui_smoke.lua sweeps
-- every locale the toc loads).
-- Other problems (Lua errors, bad text and controls out of bounds) on real data still fail only if the generated
-- data doesn't also show them. It also times the heavy refreshes for scripts/bench.lua to be compared with.
-- Without saves it prints a note and exits 0 (so nothing breaks where the folder does not exist); a folder you name
-- that has none exits 2.
-- The problem lines can contain text from the saves (a chat message, a tooltip): do not paste them into issues or PRs.
-- This is a developer tool on purpose, not part of scripts/test.sh: the saves are personal data and are never in the repo.
local say = print
io.stdout:setvbuf("no")
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local generated, quiet, layoutOnly, updateKnown, listLayout, dir = false, false, false, false, false, nil
local reportLayout = os.getenv("REAL_SMOKE_REPORT_LAYOUT") == "1"
for _, a in ipairs(arg or {}) do
  if a == "--generated" then generated = true
  elseif a == "--print-problems" then quiet = true -- for the parent run: only PROBLEM lines on stdout
  elseif a == "--report-layout" then reportLayout = true
  elseif a == "--layout-only" then layoutOnly = true; generated = true
  elseif a == "--update-known" then updateKnown = true
  elseif a == "--list-layout" then listLayout = true
  else dir = a end
end
if quiet then say = function() end end
local named = dir ~= nil or os.getenv("FAL_SAVES") ~= nil
dir = dir or os.getenv("FAL_SAVES") or "playground/data/real"

dofile("playground/wow/load.lua")
local PG = PG
if not generated then
  PG.realDir = dir:gsub("/*$", "") .. "/"
  if not PG.real.available(PG.realDir) then
    say("real_smoke: no saves in " .. dir .. " (scripts/fetch-saves.sh copies them from the PC); skipped")
    os.exit(named and 2 or 0)
  end
end

local clock = os.clock
local failures, seenFail = {}, {}
local function fail(where, msg)
  msg = msg:gsub("[\t\r\n]+", " ")
  local key = where .. "\0" .. msg
  if seenFail[key] then seenFail[key].n = seenFail[key].n + 1; return end
  seenFail[key] = { where = where, msg = msg, n = 1, key = key }
  failures[#failures + 1] = seenFail[key]
end
local timings = {}
local function timed(name, fn, ...)
  local t0 = clock()
  local a, b = fn(...)
  local ms = (clock() - t0) * 1000
  timings[#timings + 1] = { name, ms }
  return a, b, ms
end

-- ---------------------------------------------------------------- boot
local bootS = clock()
PG.boot({ seed = 1, real = not generated })
say(string.format("boot: %.2fs (%s)", clock() - bootS, generated and "generated data" or "real data"))
if not generated then
  if PG.realError then say("real_smoke: " .. tostring(PG.realError)); os.exit(1) end
  local keys = {}
  for k in pairs(PG.real.timings) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do say(string.format("  load  %-34s %6.0f ms", k, PG.real.timings[k] * 1000)) end
  local i = PG.real.info
  say(string.format("  %d price entries, %d named items, %d shopping lists", i.prices, i.namedItems, i.shoppingLists))
end

local A = AHLedger
local function drain(where)
  for _, e in ipairs(PG.errors) do
    if not e.reported then
      e.reported = true
      local at = {}
      for line in (e.tb or ""):gmatch("[^\n]+") do
        local f = line:match("(ForeverAuctionatorLedger/[%w_/]+%.lua:%d+)")
        if f then at[#at + 1] = f; if #at == 3 then break end end
      end
      fail(where, "Lua error: " .. tostring(e.msg) .. (#at > 0 and ("  [" .. table.concat(at, " < ") .. "]") or ""))
    end
  end
  PG.chatSeen = PG.chatSeen or {}
  for _, line in ipairs(PG.chat) do
    local l = line:lower()
    if not PG.chatSeen[line] and (l:find("error") or l:find("could not") or l:find("failed")) then
      PG.chatSeen[line] = true
      fail(where, "addon message: " .. line)
    end
  end
end
local function tick(n) for _ = 1, (n or 1) * 4 do PG.tick(0.25) end end

-- ---------------------------------------------------------------- checks per state
local win
local BAD_TEXT = { { "%f[%w]nil%f[%W]", "nil" }, { "%f[%a][Nn]a[Nn]%f[%A]", "NaN" }, { "%f[%a]inf%f[%A]", "inf" },
  { "table: ", "table:" }, { "function: ", "function:" }, { "%%[sdf]", "unfilled %s/%d/%f" } }
local function visibleTextRuns()
  local runs = {}
  for _, p in ipairs(PG.drawList()) do if p.k == "t" and p.s then runs[#runs + 1] = p.s end end
  return runs
end
local function checkText(where)
  for _, s in ipairs(visibleTextRuns()) do
    local plain = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h", ""):gsub("|h", "")
    for _, bad in ipairs(BAD_TEXT) do
      if plain:find(bad[1]) then fail(where, "drawn text contains '" .. bad[2] .. "'") end
    end
  end
end

local function under(f, anc)
  while f do if f == anc then return true end; f = f._parent end
  return false
end
-- Visible parts of the controls (Button, CheckButton, EditBox) under the window: { f, l, b, r, t }.
local function controls()
  local out = {}
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    local c = f._cname
    if (c == "Button" or c == "CheckButton" or c == "EditBox") and under(f, win) then
      local l, b, w, h = f:GetRect()
      if l and w > 2 and h > 2 and (f:GetAlpha() or 1) > 0.05 then
        local r, t = l + w, b + h
        if e.clip then
          l, b = math.max(l, e.clip[1]), math.max(b, e.clip[2])
          r, t = math.min(r, e.clip[1] + e.clip[3]), math.min(t, e.clip[2] + e.clip[4])
        end
        if r - l > 2 and t - b > 2 then out[#out + 1] = { f = f, l = l, b = b, r = r, t = t, clipped = e.clip ~= nil } end
      end
    end
  end
  return out
end
local function label(f)
  local text = f._fs and f._fs.GetText and f._fs:GetText()
  return (f._cname or "?") .. ((f.key or f._name) and (" " .. tostring(f.key or f._name)) or "") .. (text and (" '" .. tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 24) .. "'") or "")
end
local function checkGeometry(where)
  local wl, wb, ww, wh = win:GetRect()
  local list = controls()
  -- the window's corner emblem hangs a few px out on purpose; the AH panel has an Open Ledger button hung below it
  if win == A.UI.GetWindow() then
    for _, c in ipairs(list) do
      if c.l < wl - 16 or c.r > wl + ww + 16 or c.b < wb - 16 or c.t > wb + wh + 16 then
        fail(where, "control leaves the window: " .. label(c.f))
      end
    end
  end
  -- overlap only between controls that carry a label (hit areas laid over a tile are not labels); the nav's Shopping
  -- list button carries an icon instead and is counted with them
  local labelled = {}
  local shop = win.view and win.view.shopBtn
  for _, c in ipairs(list) do
    local text = c.f._fs and c.f._fs.GetText and c.f._fs:GetText()
    if c.f._cname == "EditBox" or (text and text ~= "") or c.f == shop then labelled[#labelled + 1] = c end
  end
  list = labelled
  for i = 1, #list do
    local a = list[i]
    for j = i + 1, #list do
      local b = list[j]
      local ox, oy = math.min(a.r, b.r) - math.max(a.l, b.l), math.min(a.t, b.t) - math.max(a.b, b.b)
      if ox > 3 and oy > 3 and not under(a.f, b.f) and not under(b.f, a.f) then
        fail(where, "controls overlap (" .. math.floor(ox) .. "x" .. math.floor(oy) .. " px): " .. label(a.f) .. " / " .. label(b.f))
      end
    end
  end
end

-- Moves the mouse over what a player would hover (every visible mouse-enabled frame under the window, 60 at most, the
-- first of each size so list rows are sampled) and checks the tooltip it raises: Lua errors, and the bad text above.
local hovered, tips = 0, 0
local function hoverSweep(where)
  local seen, n = {}, 0
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._mouse and under(f, win) and n < 60 then
      local l, b, w, h = f:GetRect()
      local key = l and (math.floor(w) .. "x" .. math.floor(h) .. (f._cname or ""))
      if key and w > 2 and h > 2 and not seen[key] then
        seen[key] = true; n = n + 1; hovered = hovered + 1
        local x, y = f:GetCenter()
        PG.mouseMove(x, PG.SH - y)
        PG.tick(0)
        if GameTooltip and GameTooltip:IsShown() then
          tips = tips + 1
          local t = {}
          for _, ln in ipairs(GameTooltip._lines or {}) do t[#t + 1] = (ln.text or "") .. " " .. (ln.right or "") end
          local plain = table.concat(t, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
          for _, bad in ipairs(BAD_TEXT) do
            if plain:find(bad[1]) then fail(where, "tooltip contains '" .. bad[2] .. "' (hovering " .. label(f) .. ")") end
          end
        end
        drain(where .. " hover")
      end
    end
  end
  PG.mouseMove(2, 2)
  PG.tick(0)
end

local states = 0
local function inspect(where, quiet)
  states = states + 1
  drain(where)
  if not quiet then checkText(where); if win and win:IsShown() then checkGeometry(where) end end
end

-- The same deterministic generated sweep runs in the offline UI suite.
win = A.UI.GetWindow()
if not (win and win:IsShown()) then error("boot: the window did not open") end
local Scan = dofile("tests/layout_scan.lua")
local Sweep = dofile("tests/layout_sweep.lua")
local layout = not quiet and Scan.collector(generated and not updateKnown and dofile("tests/layout_known.lua") or nil, not generated)
local t0 = clock()
Sweep.run({
  PG = PG, A = A, tick = tick, fail = fail, hover = hoverSweep,
  state = function(cell, roots, errorsOnly)
    win = roots[1]
    local where = table.concat({ cell.skin, cell.size, cell.textSize, cell.page }, " ")
    inspect(where, errorsOnly or layoutOnly)
    if layout and not errorsOnly then layout:scan(PG, roots, cell) end
  end,
}, { hover = not layoutOnly, extraRanges = { "7d", "all" }, picks = 4 })
local runS = clock() - t0
local layoutFailed = false
if layout then
  layout:summarize(say, not generated or listLayout)
  if updateKnown then
    layout:write("tests/layout_known.lua")
    say("wrote tests/layout_known.lua")
  elseif generated then
    layout:compare(function(where, message)
      say("  [" .. where .. "] " .. message)
      layoutFailed = true
    end)
  elseif not reportLayout and #layout.entries > 0 then
    layoutFailed = true
  end
end
if layoutOnly then
  for _, f in ipairs(failures) do say("  [" .. f.where .. "] " .. f.msg) end
  os.exit((layoutFailed or #failures > 0) and 1 or 0)
end
win = A.UI.GetWindow()
local view = win.view

-- slash commands and a scan, as a player would do them
for _, cmd in ipairs({ "/fal", "/fal stats", "/fal market", "/fal activity", "/fal bags", "/fal settings", "/fal help" }) do
  PG.slash(cmd); inspect("slash " .. cmd, true)
end
timed("scan (price database callbacks)", function() PG.data.fireScan(); tick(1) end)
inspect("scan")

-- ---------------------------------------------------------------- timings
-- Same calls as scripts/bench.lua's composites, on this data: each after Data.Changed(), so the caches are cold.
do
  A.Mode.Set(true)
  local db, now = A.DB.Get(), time()
  local Q, M = A.Query, A.Market
  local extra = { house = A.Util.House and A.Util.House() or nil }
  local function bench(name, fn, runs)
    runs = runs or 3
    local best = 1e9
    for _ = 1, runs do
      A.Data.Changed()
      local a = clock(); local ok, err = pcall(fn); local ms = (clock() - a) * 1000
      if not ok then fail("timing " .. name, tostring(err)); return end
      if ms < best then best = ms end
    end
    timings[#timings + 1] = { "cold " .. name, best }
  end
  bench("Q.Totals 7d", function() Q.Totals(db, "7d", nil, now, extra) end)
  bench("Q.Totals all", function() Q.Totals(db, "all", nil, now, extra) end)
  bench("Q.Items 30d", function() Q.Items(db, "30d", nil, now, extra) end)
  bench("Q.Items all", function() Q.Items(db, "all", nil, now, extra) end)
  bench("Q.Activity all (100)", function() Q.Activity(db, "all", nil, now, extra, 100) end)
  bench("Stats.Compute all", function() A.Stats.Compute(db, "all", nil, now, extra) end)
  bench("Market.OurItems", function() M.OurItems(db, now) end)
  bench("Market.NetSeries all", function() M.NetSeries(Q.Scoped(db, nil, now, extra), nil, now, M.Day0()) end)
  bench("RefreshAHPanel parts (Totals today, OpenListings, Activity)", function()
    Q.Totals(db, "today", nil, now, extra); Q.OpenListings(db, now, nil, extra); Q.Activity(db, "all", nil, now, extra, 30)
  end)
  for _, key in ipairs({ "plan", "snipe", "de" }) do
    bench("Goldmaking " .. key .. " page refresh", function() A.Data.Changed(); view:SetTrade(key); tick(1) end, 2)
  end
end
drain("end")

say(string.format("\n%d states checked in %.1fs (skin/size matrix included); hovered %d frames, %d tooltips", states, runS, hovered, tips))
say("cold refreshes, as after a recorded event (ms, cpu; best of 3; compare scripts/bench.lua):")
for _, t in ipairs(timings) do if t[1]:find("^cold ") then say(string.format("  %8.1f  %s", t[2], t[1]:sub(6))) end end
for _, t in ipairs(timings) do if not t[1]:find("^cold ") then say(string.format("  %8.1f  %s", t[2], t[1])) end end
if quiet then
  for _, f in ipairs(failures) do io.stdout:write(string.format("PROBLEM\t%s\t%s\n", f.where, f.msg)) end
  os.exit(0)
end
-- what the generated data reports too is the UI's own, not the saves'
local shared = {}
if not generated and #failures > 0 then
  local interp, script = arg and arg[-1], arg and arg[0]
  local pipe = interp and script and io.popen(string.format("'%s' '%s' --generated --print-problems", interp, script), "r")
  if pipe then
    for line in pipe:lines() do
      local where, msg = line:match("^PROBLEM\t([^\t]*)\t(.*)$")
      if where then shared[where .. "\0" .. msg] = true end
    end
    pipe:close()
  else
    say("real_smoke: could not run the generated-data baseline; every problem counts")
  end
end
local own, also = {}, {}
for _, f in ipairs(failures) do table.insert(shared[f.key] and also or own, f) end
local function show(list)
  for _, f in ipairs(list) do say(string.format("  [%s] %s%s", f.where, f.msg, f.n > 1 and (" (x" .. f.n .. ")") or "")) end
end
if #also > 0 then
  say(string.format("\nalso on generated data (%d, the UI's own, not the saves'):", #also))
  show(also)
end
if #own > 0 then
  say(string.format("\nreal_smoke: %d problem(s)%s:", #own, generated and "" or " the generated data does not show"))
  show(own)
  os.exit(1)
end
if layoutFailed then os.exit(1) end
say("real_smoke: OK")
