local A = AHLedger

local function collect()
  local db, all = A.DB.Get(), {}
  for _, p in pairs(db.postings) do all[#all + 1] = { kind = "post", r = p } end
  for _, r in ipairs(db.sales) do all[#all + 1] = { kind = "sale", r = r } end
  for _, r in ipairs(db.purchases) do all[#all + 1] = { kind = "buy", r = r } end
  for _, r in ipairs(db.failures) do all[#all + 1] = { kind = r.kind, r = r } end
  table.sort(all, function(a, b)
    if a.r.t ~= b.r.t then return a.r.t < b.r.t end
    return a.r.id < b.r.id
  end)
  return all
end

local function describe(e)
  local r, m = e.r, A.Util.Money
  local name = r.itemName or "?"
  local head = string.format("#%d %s %s x%d", r.id, date("%m-%d %H:%M", r.t), name, r.qty)
  if e.kind == "post" then
    return string.format("%s POST %s [%s] unit %s deposit %s", head, r.state, r.house, m(r.unit), m(r.deposit))
  elseif e.kind == "sale" then
    return string.format("%s SALE gross %s cut %s deposit back %s%s", head, m(r.gross), m(r.cut),
      m(r.depositBack), r.postingId and "" or " (unmatched)")
  elseif e.kind == "buy" then
    return string.format("%s BUY %s", head, m(r.price))
  end
  return string.format("%s %s deposit lost %s%s", head, string.upper(e.kind),
    r.depositLost and m(r.depositLost) or "?", r.postingId and "" or " (unmatched)")
end

local function dump(n)
  local all = collect()
  local first = math.max(1, #all - n + 1)
  if #all == 0 then A.Print("no records") end
  for i = first, #all do print(describe(all[i])) end
end

local function stats()
  local db, m = A.DB.Get(), A.Util.Money
  local gross, cut, lost, spent, np = 0, 0, 0, 0, 0
  for _ in pairs(db.postings) do np = np + 1 end
  for _, r in ipairs(db.sales) do gross = gross + (r.gross or 0); cut = cut + (r.cut or 0) end
  for _, r in ipairs(db.failures) do lost = lost + (r.depositLost or 0) end
  for _, r in ipairs(db.purchases) do spent = spent + (r.price or 0) end
  A.Print(string.format("%d postings, %d sales, %d purchases, %d failures",
    np, #db.sales, #db.purchases, #db.failures))
  local ar = A.Archive.Counts(db)
  if ar.sales + ar.purchases + ar.failures + ar.postings > 0 then
    A.Print(string.format("archived: %d postings, %d sales, %d purchases, %d failures",
      ar.postings, ar.sales, ar.purchases, ar.failures))
  end
  A.Print(string.format("%d other records (quests, loot, mail, trades), %d archived", #db.other, ar.other))
  A.Print("gross " .. m(gross) .. ", AH cut " .. m(cut) ..
    ", deposits lost " .. m(lost) .. ", purchases spent " .. m(spent))
end

-- Rough Lua 5.1 heap cost of a value: table header, array slots, hash nodes, each unique string once.
-- seen holds tables and strings already counted (shared values count once).
local function estimate(v, seen)
  local tv = type(v)
  if tv == "string" then
    if seen[v] then return 0 end
    seen[v] = true
    return 25 + #v
  elseif tv ~= "table" or seen[v] then return 0 end
  seen[v] = true
  local n, arr = 56, #v
  for k, x in pairs(v) do
    local isArr = type(k) == "number" and k >= 1 and k <= arr and k % 1 == 0
    n = n + (isArr and 16 or 40) + estimate(k, seen) + estimate(x, seen)
  end
  return n
end
A.MemEstimate = estimate

-- Sizes of each AHLEDGER_DB table, biggest first: { {key, entries, bytes} }.
function A.MemReport(db)
  local seen, out = {}, {}
  for k, v in pairs(db) do
    local entries = 0
    if type(v) == "table" then for _ in pairs(v) do entries = entries + 1 end end
    out[#out + 1] = { key = tostring(k), entries = entries, bytes = estimate(v, seen) }
  end
  table.sort(out, function(a, b) return a.bytes > b.bytes end)
  return out
end

local function addonKB()
  if not (UpdateAddOnMemoryUsage and GetAddOnMemoryUsage) then return nil end
  UpdateAddOnMemoryUsage()
  return GetAddOnMemoryUsage("ForeverAuctionatorLedger")
end

local function mem()
  local before = addonKB()
  collectgarbage("collect")
  local after = addonKB()
  if before then
    A.Print(string.format("addon memory %.1f MB, %.1f MB after garbage collection", before / 1024, after / 1024))
  end
  local db, total = A.DB.Get(), 0
  local rows = A.MemReport(db)
  for _, r in ipairs(rows) do total = total + r.bytes end
  A.Print(string.format("saved data about %.1f MB:", total / 1048576))
  for i, r in ipairs(rows) do
    if i > 12 or r.bytes < 10240 then break end
    print(string.format("  %-16s %7d entries  %8.1f MB", r.key, r.entries, r.bytes / 1048576))
  end
  local s = A.Prices.Status()
  A.Print(string.format("candles: %d items, %d item-days (record all prices %s, keep %d days)", s.items, s.candles,
    db.settings.recordAllPrices and "on" or "off", A.Prices.CandleDays()))
end

local function handler(msg)
  local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)%s*$")
  if not A.DB.ready then return A.Print("not loaded yet") end
  if cmd == "" then
    if A.UI and A.UI.Toggle then A.UI.Toggle() else A.Print("window not available") end
  elseif cmd == "desk" or cmd == "activity" or cmd == "market" or cmd == "sniper" or cmd == "stats" then
    if not (A.UI and A.UI.OpenPage and A.UI.OpenPage(cmd)) then A.Print("window not available") end
  elseif cmd == "other" then
    A.DB.Get().settings.activityView = "other" -- Activity page, Other view (quests, loot, mail, trades)
    if not (A.UI and A.UI.OpenPage and A.UI.OpenPage("activity")) then A.Print("window not available") end
    if A.Data and A.Data.Changed then A.Data.Changed() end
  elseif cmd == "minimap" then
    if A.UI and A.UI.ToggleMinimap then A.UI.ToggleMinimap() end
  elseif cmd == "dump" then dump(tonumber(arg) or 10)
  elseif cmd == "stats" then stats()
  elseif cmd == "mem" then mem()
  elseif cmd == "prices" then
    local s = A.Prices.Status()
    A.Print(string.format("%d items tracked, %d candles stored (%d items), %d passes%s", s.tracked, s.candles, s.items,
      s.passes, A.Prices.registered and "" or " (Auctionator hook not registered)"))
    if s.lastT then
      A.Print(string.format("last pass %s, took %.2fs", date("%Y-%m-%d %H:%M:%S", s.lastT), s.lastDuration or 0))
    else A.Print("no pass yet this session (runs after an Auctionator scan)") end
  elseif cmd == "options" then
    if A.UI and A.UI.ToggleSettings then A.UI.ToggleSettings() else A.Print("settings not available") end
  elseif cmd == "config" then
    if A.Options and A.Options.Open then A.Options.Open() else A.Print("options not available") end
  elseif cmd == "import" then
    if arg == "journalator" then A.JImport.Run()
    elseif arg == "tsm" then A.UI.ShowTSMImport()
    elseif arg == "auctionator" then A.AuctionatorPosts.Run()
    elseif arg == "undo" then
      local c = A.ImportLog.Undo(A.DB.Get())
      if c then
        A.Print(string.format("undid the last import (%s): %d sales, %d purchases, %d failures, %d postings, %d other activity records removed",
          A.ImportLog.Describe(c.entry), c.sales, c.purchases, c.failures, c.postings, c.other))
      else A.Print("no import to undo") end
    else A.Print("/ahl import journalator | tsm | auctionator | undo") end
  elseif cmd == "craft" then
    if arg == "probe" then
      for _, line in ipairs(A.Mastercraft.Probe()) do A.Print(line) end
    elseif arg == "scan" then
      local ok, why = A.Recipes.Scan()
      A.Print(ok and "scanning the open profession window..." or ("cannot scan: " .. tostring(why)))
    else
      A.Print(string.format("%d recipes cached%s. /ahl craft scan (profession window open) | probe (Mastercraft data)",
        A.Crafting.Count(A.DB.Get()), A.Mastercraft.Loaded() and ", Mastercraft loaded" or ", Mastercraft not loaded"))
    end
  elseif cmd == "cost" then
    local item, value = A.Cost.ParseCommand(arg)
    if not item then return A.Print("/ahl cost <item link or name> <gold, e.g. 12g 5s | clear>") end
    A.Cost.SetOverride(A.DB.Get(), item, value or nil)
    A.Print(value and ("cost of " .. (item.name or item.itemID) .. " set to " .. A.Util.Money(value))
      or ("cost override of " .. (item.name or item.itemID) .. " cleared"))
  elseif cmd == "archive" then
    local db = A.DB.Get()
    if arg == "restore" then
      local m = A.Archive.Restore(db)
      A.Print(string.format("restored %d sales, %d purchases, %d failures, %d postings", m.sales, m.purchases, m.failures, m.postings))
    else
      local months = tonumber(arg) or A.Archive.Setting(db.settings)
      if months <= 0 then return A.Print("/ahl archive <months> | restore  (moves records older than that into the archive)") end
      local m = A.Archive.Run(db, months, time())
      A.Print(string.format("archived %d sales, %d purchases, %d failures, %d postings older than %d months",
        m.sales, m.purchases, m.failures, m.postings, months))
    end
  elseif cmd == "reset" then
    if arg == "confirm" then A.DB.Reset(); A.Print("data erased")
    else A.Print("this erases all records. Type /ahl reset confirm") end
  else A.Print("/ahl (window) | desk | activity | market | sniper | stats (open that page) | other (Activity, Other view) | dump [n] | stats | prices | mem | options | config | import journalator|tsm|auctionator|undo | craft [scan|probe] | archive <months|restore> | cost <item> <gold|clear> | minimap | reset confirm") end
end

A.SlashHandler = handler
SLASH_AHLEDGER1 = "/ahl"
SlashCmdList["AHLEDGER"] = handler
