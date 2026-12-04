-- Headless UI run against your own saves (see playground/README.md, "Real data"):
--   lua5.1 scripts/real_smoke.lua [saves dir] [--generated]
-- Loads the WoW UI mock, the saves from the folder (default: $FAL_SAVES, else playground/data/real) and the addon, then
-- opens every page, Stats and Settings section, Goldmaking tool, Activity view, Market selection and AH panel tab, in
-- both modes, and again across skins and the smallest window with the largest text size a player can pick. It reports a
-- Lua error, an addon error message, "nil"/"NaN"/"inf"/"table:" in drawn text or tooltips, a control that leaves the
-- window, and two labelled controls drawn over each other. It also times the heavy refreshes for scripts/bench.lua to be
-- compared with.
-- The exit code means "your data broke something": it runs itself again with --generated and fails (exit 1) only on
-- problems the generated data does not show too; those are printed as "also on generated data" notes, being bugs of the
-- UI itself. --generated alone runs the same checks on the playground's generated data and fails on every problem.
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
local generated, quiet, dir = false, false, nil
for _, a in ipairs(arg or {}) do
  if a == "--generated" then generated = true
  elseif a == "--print-problems" then quiet = true -- for the parent run: only PROBLEM lines on stdout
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
  -- overlap only between controls that carry a label (hit areas laid over a tile are not labels)
  local labelled = {}
  for _, c in ipairs(list) do
    local text = c.f._fs and c.f._fs.GetText and c.f._fs:GetText()
    if c.f._cname == "EditBox" or (text and text ~= "") then labelled[#labelled + 1] = c end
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
  tick(1)
  states = states + 1
  drain(where)
  if not quiet then checkText(where); if win and win:IsShown() then checkGeometry(where) end end
end

-- ---------------------------------------------------------------- driving
win = A.UI.GetWindow()
if not (win and win:IsShown()) then fail("boot", "the window did not open") end
local view = win.view
local function openPage(key, where)
  A.UI.OpenPage(key)
  tick(1)
  if view.page ~= key then fail(where, "page " .. key .. " did not open (on " .. tostring(view.page) .. ")") return false end
  return true
end

-- One pass over the pages and everything inside them in the current mode, skin and size. `deep` also walks the
-- sections, tools and selections; the style matrix only needs the pages.
local function pass(tag, deep)
  local pro = A.Mode.Pro()
  local function w(s) return tag .. " / " .. s end
  for _, p in ipairs(A.UI.PAGES) do
    if A.UI.PageShown(p.key) and p.key ~= "goldmaking" then
      timed(w(p.key .. " open"), openPage, p.key, w(p.key))
      inspect(w(p.key))
      if deep then hoverSweep(w(p.key)) end
    end
  end
  if pro then
    for _, m in ipairs(A.UI.GOLD_MODES or {}) do
      local ok = A.Modules.ForTool(m[1]) == nil or A.Modules.On(A.Modules.ForTool(m[1]))
      if ok then
        timed(w("goldmaking " .. m[1] .. " open"), function() view:SetTrade(m[1]); tick(1) end)
        inspect(w("goldmaking " .. m[1]))
        if deep then hoverSweep(w("goldmaking " .. m[1])) end
      end
    end
  end
  if not deep then return end
  -- Stats: every section, over a short and the full range
  for _, range in ipairs({ "7d", "all" }) do
    A.UI.SetRange(range)
    if openPage("stats", w("stats " .. range)) then
      for _, d in ipairs(A.Stats.SECTIONS) do
        timed(w("stats " .. d.key .. " " .. range), function() view.pages.stats:Select(d.key); tick(1) end)
        inspect(w("stats " .. d.key .. " " .. range))
      end
    end
  end
  A.UI.SetRange("30d")
  -- Activity: AH records grouped every way, then the other-money view
  if openPage("activity", w("activity")) then
    local ap = view.pages.activity
    for _, g in ipairs({ "none", "item", "char", "day", "type" }) do
      if ap.SetGroup then pcall(ap.SetGroup, ap, g); inspect(w("activity group " .. g)) end
    end
    for _, v in ipairs({ "ah", "other" }) do ap:SetView(v, true); inspect(w("activity " .. v)) end
    ap:SetView("ah", true)
  end
  -- Market: gold, then the busiest items
  if openPage("market", w("market")) then
    local db = A.DB.Get()
    local picks = A.Market.DefaultWatchlist(db, time(), 4)
    for _, key in ipairs(picks) do
      timed(w("market item"), function() view.pages.market:Select(key); tick(1) end)
      inspect(w("market item"))
    end
  end
  -- Settings: every section (the cog), then back
  A.UI.ToggleSettings(view)
  tick(1)
  if view.page ~= "settings" then fail(w("settings"), "the cog did not open Settings") else
    for _, s in ipairs(A.Settings.SECTIONS) do
      if not s.pro or pro then
        view.pages.settings:Select(s.key)
        inspect(w("settings " .. s.key))
      end
    end
    view:CloseSettings()
    tick(1)
  end
end

-- AH mode: the panel beside the Auction House, every tab
local function ahPass(tag)
  PG.setMode("ah")
  tick(2)
  drain(tag .. " / ah open")
  local f = A.UI.AHPanelFrame and A.UI.AHPanelFrame()
  if not f then fail(tag, "AH panel did not open"); PG.setMode("standalone"); return end
  win = f
  inspect(tag .. " / ah panel")
  for i, tab in ipairs(f.tabs or {}) do
    if tab:IsVisible() then
      timed(tag .. " / ah tab " .. tostring(tab.key), function() PG.clickFrame(tab); tick(1) end)
      inspect(tag .. " / ah tab " .. tostring(tab.key))
    end
  end
  PG.setMode("standalone")
  tick(1)
  win = A.UI.GetWindow()
  view = win.view
end

local Sk = A.UI.Skin
local function theme(name) Sk.SetTheme(name); tick(1) end

local t0 = clock()
for _, pro in ipairs({ false, true }) do
  A.Mode.Set(pro)
  tick(1)
  pass(pro and "goblinomics" or "ledger", true)
end
ahPass("ah")
-- skins and window sizes: the pages of both modes at the default size, then the smallest the window allows (Window.lua
-- MIN_W x MIN_H) with the largest text
local maxText = 0
for _, t in ipairs(A.Settings.TEXT_SIZES) do maxText = math.max(maxText, t.offset) end
local SIZES = { { 960, 588, 0, "960x588" }, { 840, 498, maxText, "840x498 +" .. maxText } }
for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
  theme(skin)
  for _, sz in ipairs(SIZES) do
    win:SetSize(sz[1], sz[2]); Sk.ApplyTextSize(sz[3]); tick(1)
    for _, pro in ipairs({ false, true }) do
      A.Mode.Set(pro); tick(1)
      pass(skin .. " " .. sz[4] .. (pro and " goblinomics" or " ledger"), false)
    end
  end
end
local runS = clock() - t0

-- slash commands and a scan, as a player would do them
for _, cmd in ipairs({ "/ahl", "/ahl stats", "/ahl market", "/ahl activity", "/ahl bags", "/ahl settings", "/ahl help" }) do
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
  bench("Sniper.RestockCandidates", function() A.Sniper.RestockCandidates() end, 1)
  bench("RefreshAHPanel parts (Totals today, OpenListings, Activity)", function()
    Q.Totals(db, "today", nil, now, extra); Q.OpenListings(db, now, nil, extra); Q.Activity(db, "all", nil, now, extra, 30)
  end)
  for _, key in ipairs({ "plan", "restock", "de" }) do
    bench("Goldmaking " .. key .. " page refresh", function() A.Data.Changed(); view:SetTrade(key); tick(1) end, 2)
  end
end
drain("end")

say(string.format("\n%d states checked in %.1fs (skin/size matrix included); hovered %d frames, %d tooltips", states, runS, hovered, tips))
say("cold refreshes, as after a recorded event (ms, cpu; best of 3; compare scripts/bench.lua):")
for _, t in ipairs(timings) do if t[1]:find("^cold ") then say(string.format("  %8.1f  %s", t[2], t[1]:sub(6))) end end
say("slowest page opens (ms, cpu):")
local pages = {}
for _, t in ipairs(timings) do if not t[1]:find("^cold ") then pages[#pages + 1] = t end end
table.sort(pages, function(a, b) return a[2] > b[2] end)
for i = 1, math.min(#pages, 8) do say(string.format("  %8.1f  %s", pages[i][2], pages[i][1])) end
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
say("real_smoke: OK")
