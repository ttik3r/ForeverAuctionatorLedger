-- Headless UI smoke test: lua5.1 tests/ui_smoke.lua  (run from the repo root)
-- Loads the WoW UI mock, dummy data and the addon (in .toc order), then drives the UI
-- through the mock's real hit-test/click path. Fails on any Lua error or addon error message.
local say = print
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
dofile("playground/wow/load.lua")
local PG = PG
local failures = {}
local function fail(msg) failures[#failures + 1] = msg; say("FAIL: " .. msg) end
local function check(cond, msg) if not cond then fail(msg) end end

PG.boot({ seed = 1 })
local A = AHLedger
check(A and A.UI and A.UI.GetWindow, "addon namespace/UI not loaded")

local function textOf(f) return f.GetText and f:GetText() or nil end
-- All visible frames whose Text/FontString equals text (buttons) in draw order.
local function findButton(text)
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._cname == "Button" and f._fs and f._fs:GetText() == text then return f end
  end
end
local function visibleTexts()
  local t = {}
  for _, p in ipairs(PG.drawList()) do if p.k == "t" then t[#t + 1] = p.s end end
  return table.concat(t, "")
end
local function click(f, what)
  check(f, "missing control: " .. what)
  if not f then return end
  local got = PG.clickFrame(f)
  check(got == f, string.format("click on %s landed on %s", what, got and (got._ctype .. "#" .. got._seq) or "nothing"))
end
local function checkNoErrors(stage)
  for _, e in ipairs(PG.errors) do
    if not e.reported then e.reported = true; fail(stage .. ": Lua error: " .. e.msg .. "\n" .. e.tb) end
  end
  for _, line in ipairs(PG.chat) do
    if not PG.chatSeen then PG.chatSeen = {} end
    if not PG.chatSeen[line] and (line:lower():find("error") or line:lower():find("could not") or line:lower():find("failed")) then
      PG.chatSeen[line] = true
      fail(stage .. ": addon message: " .. line)
    end
  end
end
local function tickSeconds(n) for _ = 1, n * 4 do PG.tick(0.25) end end

checkNoErrors("load")
local win = A.UI.GetWindow()
check(win and win:IsShown(), "standalone window did not open")
tickSeconds(1)
local text = visibleTexts()
check(text:find("Auctionator Ledger Forever", 1, true), "window title not drawn")
check(#PG.drawList() > 100, "draw list suspiciously small: " .. #PG.drawList())

-- Market tab: rows exist, chart drawn
local view = win.view
check(view and view.market, "market view missing")
local mv = view.market
check(view.tab == "market", "default tab should be market")
local lines = 0
for _, p in ipairs(PG.drawList()) do if p.k == "l" then lines = lines + 1 end end
check(lines > 5 or mv.sel == AHLedger.Market.GOLD_KEY, "market chart has no lines (price line expected): " .. lines)
checkNoErrors("market open")

-- outer tabs
for _, label in ipairs({ "Summary", "Sales", "Purchases", "Posting", "Failed", "Items", "Market" }) do
  click(findButton(label), "outer tab " .. label)
  tickSeconds(0.5)
  checkNoErrors("tab " .. label)
  local t = visibleTexts()
  if label ~= "Market" then check(t:find("You ") or t:find("No records"), "tab " .. label .. " shows no footer/list text") end
end

-- Summary inner tabs
click(findButton("Summary"), "outer tab Summary")
for _, label in ipairs({ "By Character", "By Day", "By Month", "By Type" }) do
  click(findButton(label), "inner tab " .. label)
  tickSeconds(0.5)
  checkNoErrors("summary " .. label)
end
click(findButton("Market"), "outer tab Market")
tickSeconds(0.5)

-- select a market item (first item row), check selection moves and the chart redraws
local function rowWhere(pred)
  local found
  mv.frame:IsShown()
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._pgData and pred(f._pgData) and f._parent and f._parent._cname == "ScrollBox" then found = f; break end
  end
  return found
end
local itemRow = rowWhere(function(d) return d.kind == "item" end)
check(itemRow, "no item row in the watchlist")
if itemRow then
  local key = itemRow._pgData.key
  click(itemRow, "market item row")
  check(mv.sel == key, "item row click did not select " .. tostring(key) .. " (sel=" .. tostring(mv.sel) .. ")")
  tickSeconds(0.5)
  checkNoErrors("select item")
  -- tooltip on hover
  PG.mouseMove(itemRow:GetCenter())
end
-- line <-> candles
click(findButton("Line"), "Line button")
check(findButton("Candles"), "mode did not switch to Candles")
tickSeconds(0.5); checkNoErrors("candles")
click(findButton("Candles"), "Candles button")
check(findButton("Line"), "mode did not switch back to Line")
-- range buttons
for _, r in ipairs({ "7d", "90d", "All", "30d" }) do click(findButton(r), "range " .. r); checkNoErrors("range " .. r) end
-- Your AH gold
local gold = rowWhere(function(d) return d.kind == "gold" end)
click(gold, "Your AH gold row")
check(mv.sel == AHLedger.Market.GOLD_KEY, "gold row did not select __gold")
tickSeconds(0.5); checkNoErrors("gold")
-- back to an item for search
click(itemRow, "market item row (again)")

-- search box: click to focus, type
local search
for _, e in ipairs(PG.frameOrder()) do
  local f = e.f
  if f._cname == "EditBox" and f.Instructions and f.Instructions:GetText() == "Search items" then search = f; break end
end
check(search, "market search box not found")
if search then
  click(search, "market search box")
  check(PG.focus == search, "clicking the search box did not focus it")
  for ch in ("linen"):gmatch(".") do PG.char(ch) end
  tickSeconds(0.5)
  check(mv.query == "linen", "typing did not reach the market search (query=" .. tostring(mv.query) .. ")")
  check(visibleTexts():find("Search results", 1, true), "no 'Search results' header after typing")
  check(visibleTexts():find("Linen Cloth", 1, true), "Linen Cloth missing from search results")
  PG.key("Backspace"); PG.key("Escape")
  checkNoErrors("search")
end

-- dropdown (range) opens and picks
click(findButton("Summary"), "outer tab Summary")
local dd
for _, e in ipairs(PG.frameOrder()) do
  if e.f._cname == "DropdownButton" and e.f.Text and e.f.Text:GetText():find("days") then dd = e.f; break end
end
if dd then
  click(dd, "range dropdown")
  check(PG.menu and PG.menu:IsShown(), "dropdown menu did not open")
  local rows = {}
  for _, r in ipairs(PG.menu._rows) do if r:IsShown() then rows[#rows + 1] = r end end
  check(#rows > 1, "dropdown menu has no entries")
  if rows[2] then click(rows[2], "dropdown entry") end
  check(not (PG.menu and PG.menu:IsShown()), "dropdown did not close after picking")
  checkNoErrors("dropdown")
end

-- list scroll via wheel
PG.wheel(640, 400, -1); tickSeconds(0.2); checkNoErrors("wheel")

-- slash commands, scan, timers, minimap button
PG.slash("/ahl stats"); PG.slash("/ahl prices"); PG.slash("/ahl dump 3")
PG.data.fireScan()
tickSeconds(2)
checkNoErrors("scan + slash")
local mm = AHLedgerMinimapButton
check(mm and mm:IsShown(), "minimap button missing")
if mm then click(mm, "minimap button"); check(not win:IsShown(), "minimap click should toggle the window off"); click(mm, "minimap button"); check(win:IsShown(), "minimap click should toggle the window on") end

-- Escape closes the window
PG.key("Escape"); check(not win:IsShown(), "Escape did not close the window")

-- Auction House tab mode
PG.setMode("ah")
tickSeconds(1)
local ah = AuctionHouseFrame
check(ah and ah:IsShown(), "AuctionHouseFrame not shown")
check(ah and ah.AHLedgerTabFrame and ah.AHLedgerTabFrame:IsShown(), "Ledger tab frame not shown in AH mode")
local tabView = ah and ah.AHLedgerTabFrame and ah.AHLedgerTabFrame.view
check(tabView, "Ledger tab view not created (OnLoad failed?)")
checkNoErrors("ah mode")
if tabView then
  for _, label in ipairs({ "Summary", "Sales", "Market" }) do
    local btn = findButton(label)
    click(btn, "AH outer tab " .. label)
    tickSeconds(0.5); checkNoErrors("ah tab " .. label)
  end
end
click(findButton("Buy"), "AH Buy tab")
click(findButton("Ledger"), "AH Ledger tab")
check(ah.AHLedgerTabFrame:IsShown(), "Ledger tab did not reopen")
PG.setMode("standalone")
check(win:IsShown() and not ah:IsShown(), "switching back to standalone failed")
checkNoErrors("end")

-- report
say("")
say(string.format("draw list: %d primitives, %d frames", #PG.drawList(), #PG.frames))
local json = PG.json(PG.drawList())
check(#json > 1000, "draw list JSON too short")
if #PG.warnOrder == 0 then say("missing-API warnings: none")
else
  say("missing-API warnings (" .. #PG.warnOrder .. "):")
  for _, k in ipairs(PG.warnOrder) do say("  " .. k .. "  x" .. PG.warnings[k]) end
end
if #failures > 0 then
  say(string.format("\n%d failure(s)", #failures))
  os.exit(1)
end
say("ui_smoke: OK")
