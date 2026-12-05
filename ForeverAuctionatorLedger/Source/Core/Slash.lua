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

local function handler(msg)
  local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)%s*$")
  if not A.DB.ready then return A.Print("not loaded yet") end
  if cmd == "" then
    if A.UI and A.UI.Toggle then A.UI.Toggle() else A.Print("window not available") end
  elseif cmd == "desk" or cmd == "ledger" or cmd == "activity" or cmd == "market" or cmd == "stats" or cmd == "bags"
    or ((cmd == "sniper" or cmd == "goldmaking") and A.Mode.Pro()) then
    if cmd == "sniper" and not A.Modules.On("sniper") then return A.Modules.Tell("sniper") end
    if not (A.UI and A.UI.OpenPage and A.UI.OpenPage(cmd)) then A.Print("window not available") end
  elseif cmd == "plan" and A.Mode.Pro() then
    local page = A.UI and A.UI.OpenPage and A.UI.OpenPage("goldmaking") and A.UI.sniperPage
    if page then page:SetMode("plan") else A.Print("window not available") end
  elseif cmd == "sniper" or cmd == "goldmaking" or cmd == "plan" then
    A.Print(A.Mode.OffHint()) -- never flips the mode silently
  elseif cmd == "panel" then
    if not A.Modules.On("ahpanel") then return A.Modules.Tell("ahpanel") end
    if not A.UI.ShowAHPanel() then A.Print("the Ledger panel shows beside the Auction House: open the Auction House first") end
  elseif cmd == "pro" then
    local want
    if arg == "on" then want = true elseif arg == "off" then want = false
    elseif arg == "" then want = not A.Mode.Pro()
    else return A.Print("/ahl pro on | off (empty toggles)") end
    A.Mode.Set(want)
    A.Print(want and "Goblinomics mode on: the window keeps your page and adds the Goblinomics tools row; the Auction House panel adds the tool tabs and price advice."
      or "Goblinomics mode off: the ledger pages only, staying on your page (the Ledger page if you were on a Goblinomics-only one). Your records and settings are kept.")
  elseif cmd == "debug" then
    local s = A.DB.Get().settings
    if arg == "on" then s.debug = true elseif arg == "off" then s.debug = false
    elseif arg ~= "" then return A.Print("/ahl debug on | off (empty shows the state)") end
    A.Print("debug messages in chat are " .. (s.debug and "on" or "off") .. "; /ahl log lists the debug log either way.")
  elseif cmd == "pc" then
    local s = A.DB.Get().settings
    if arg == "on" then s.priceCheck = true elseif arg == "off" then s.priceCheck = nil
    elseif arg ~= "" then return A.Print("/ahl pc on | off (empty shows the state)") end
    A.Print("!pc price checks in chat are " .. (A.PriceCheck.Enabled(s) and "on" or "off") .. ".")
  elseif cmd == "cd" then
    if not A.Modules.On("cooldowns") then return A.Modules.Tell("cooldowns") end
    local lines = A.Cooldowns.Lines(A.DB.Get(), time())
    if #lines == 0 then return A.Print("no profession cooldowns recorded (open a profession window to record them)") end
    for _, line in ipairs(lines) do A.Print(line) end
  elseif cmd == "bug" then
    A.UI.ShowBugReport(A.BugReport.Build(A.DB.Get(), A.BugReport.Env()))
    A.Print("bug report ready: select all in the box and copy it into your GitHub issue.")
  elseif cmd == "log" then
    A.Print(string.format("debug log: %d lines, %d secret values skipped", #A.debugLog, A.skipped))
    for _, line in ipairs(A.debugLog) do A.Print(line) end
  elseif cmd == "other" then
    A.DB.Get().settings.activityView = "other" -- Activity page, Other view (quests, loot, mail, trades)
    if not (A.UI and A.UI.OpenPage and A.UI.OpenPage("activity")) then A.Print("window not available") end
    if A.Data and A.Data.Changed then A.Data.Changed() end
  elseif cmd == "minimap" then
    if A.UI and A.UI.ToggleMinimap then A.UI.ToggleMinimap() end
  elseif cmd == "dump" then dump(tonumber(arg) or 10)
  elseif cmd == "counts" then stats()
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
    elseif arg == "undo" then A.ImportLog.UndoAndReport(A.DB.Get())
    elseif arg == "string" then A.UI.ShowDataImport()
    else A.Print("/ahl import journalator | tsm | auctionator | string | undo") end
  elseif cmd == "export" then
    local str, counts = A.Export.Build(A.DB.Get(), time())
    A.Print(string.format("export string: %d records, %d characters. Copy it from the window (Ctrl+C).", counts.total, #str))
    A.UI.ShowExport(str, "Export string (Ctrl+C to copy)")
  elseif cmd == "size" then
    for _, line in ipairs(A.Export.SizeLines(A.Export.Size(A.DB.Get(), AHLEDGER_BAK))) do A.Print(line) end
  elseif cmd == "add" then
    local kind, rest = arg:match("^(%S+)%s+(.+)$")
    if not (kind and A.Manual.LIST[kind]) then
      return A.Print("/ahl add sale|purchase|other <item or text> <qty> <gold>  (gold: 12g 5s or 12.5; other may be negative)")
    end
    local f, why = A.Manual.Parse(rest)
    if not f then return A.Print(why) end
    local rec, err = A.Manual.Add(A.DB.Get(), kind, f)
    if not rec then return A.Print(err) end
    A.Print(string.format("added a manual %s: %s x%d, %s", kind, f.name, f.qty, A.Util.Money(f.amount)))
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
  elseif cmd == "keep" or cmd == "craftlist" or cmd == "levelup" then
    if not A.Modules.On("crafts") then return A.Modules.Tell("crafts") end
    if cmd == "keep" then A.CraftStock.SlashKeep(arg)
    elseif cmd == "craftlist" then A.CraftStock.SlashList(arg)
    else A.LevelUp.Slash(arg) end
  elseif cmd == "cost" then
    local item, value = A.Cost.ParseCommand(arg)
    if not item then return A.Print("/ahl cost <item link or name> <gold, e.g. 12g 5s | clear>") end
    A.Cost.SetOverride(A.DB.Get(), item, value or nil)
    A.Print(value and ("cost of " .. (item.name or item.itemID) .. " set to " .. A.Util.Money(value))
      or ("cost override of " .. (item.name or item.itemID) .. " cleared"))
  elseif cmd == "goal" then
    local db = A.DB.Get()
    local v = A.DeskData.ParseGoal(arg)
    if arg == "" then
      local g = db.settings.goldGoal
      return A.Print(g and ("gold goal " .. A.Util.Money(g)) or "no gold goal. /ahl goal <gold, e.g. 500000 or 12g 5s | clear>")
    end
    if v == nil then return A.Print("/ahl goal <gold, e.g. 500000 or 12g 5s | clear>") end
    A.DeskData.SetGoal(db.settings, v or nil)
    A.Data.Changed()
    A.Print(v and ("gold goal set to " .. A.Util.Money(v)) or "gold goal cleared")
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
  elseif cmd == "phase" then
    local P, st = A.Phases, A.DB.Get().settings
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    if sub == "add" then
      local d, label = rest:match("^(%S+)%s*(.-)$")
      local m, err = P.Add(st, d, label)
      if m then A.Data.Changed(); A.Print(string.format("marker %s added: %s %s", m.id, d, m.label))
      else A.Print("/ahl phase add <YYYY-MM-DD> <label>: " .. err) end
    elseif sub == "del" then
      local ok, err = P.Remove(st, rest)
      if ok then A.Data.Changed(); A.Print("marker " .. rest .. " removed") else A.Print("/ahl phase del <id>: " .. err) end
    elseif sub == "target" then
      local id, q = rest:match("^(%d+)%s*(%S*)$")
      local qty = q == "default" and "default" or tonumber(q)
      if not id or qty == nil then return A.Print("/ahl phase target <itemID> <quantity|default>") end
      local ok, err = P.SetTarget(st, tonumber(id), qty ~= "default" and qty or nil)
      if ok then A.Data.Changed(); A.Print(string.format("raid prep target for %s is %d", id, P.Target(st, tonumber(id))))
      else A.Print("/ahl phase target: " .. err) end
    elseif sub == "watch" then
      local n = P.Watch(st, A.DB.Get(), time())
      A.Data.Changed(); A.Print(n .. " raid prep items pinned to the watchlist")
    elseif sub == "list" then
      local H = A.History
      local rows, T = P.RaidPrep(A.DB.Get(), st, time(), function(id) return A.Market.CurrentPrice(tostring(id)) end, A.Market.NameOf)
      local specs = P.ShoppingSpecs(rows)
      if #specs == 0 then return A.Print("raid prep: every target is met") end
      local n, err = H.CreateShoppingList(P.LIST_NAME, specs)
      if n then A.Print(string.format("shopping list \"%s\" created in Auctionator with %d items (%s to fill)", P.LIST_NAME, n, A.Util.CoinsShort(T.cost)))
      else A.Print("could not create the shopping list: " .. tostring(err)) end
    else
      for _, m in ipairs(P.Markers(st)) do A.Print(string.format("%s  %s  [%s]", date("%Y-%m-%d", m.t), m.label, m.id)) end
      local rows, T = P.RaidPrep(A.DB.Get(), st, time(), function(id) return A.Market.CurrentPrice(tostring(id)) end, A.Market.NameOf)
      for _, r in ipairs(rows) do
        if r.gap > 0 then A.Print(string.format("raid prep: %s owned %d / %d, gap %d%s", r.name, r.owned, r.target, r.gap, r.price and (", " .. A.Util.CoinsShort(r.cost)) or "")) end
      end
      A.Print(string.format("raid prep: cost to fill %s. /ahl phase add|del|target|watch|list", A.Util.CoinsShort(T.cost)))
    end
  elseif cmd == "group" then
    local W, st = A.Watch, A.DB.Get().settings
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    -- the group named at the start of the text (longest name wins, case-insensitive) and the text after it
    local function prefixGroup(text)
      local lo, best, tail = text:lower(), nil, nil
      for _, g in ipairs(W.Groups(st)) do
        local n = g.name:lower()
        if lo:sub(1, #n) == n and (#lo == #n or lo:sub(#n + 1, #n + 1) == " ") and (not best or #n > #best.name) then
          best, tail = g, text:sub(#n + 1):match("^%s*(.-)$")
        end
      end
      return best, tail
    end
    if sub == "" or sub == "list" then
      local parts = {}
      for _, g in ipairs(W.Groups(st)) do parts[#parts + 1] = string.format("%s %d", g.name, #g.items) end
      A.Print("watch groups: " .. table.concat(parts, ", "))
    elseif sub == "new" then
      local id, err = W.Create(st, rest)
      if id then A.Data.Changed(); A.Print("watch group " .. rest .. " created")
      else A.Print("/ahl group new <name>: " .. err) end
    elseif sub == "rename" then
      local g, new = prefixGroup(rest)
      if not g or new == "" then return A.Print("/ahl group rename <name> <new name>") end
      local ok, err = W.Rename(st, g.id, new)
      if ok then A.Data.Changed(); A.Print("watch group " .. g.name .. " renamed to " .. new)
      else A.Print("/ahl group rename: " .. err) end
    elseif sub == "delete" then
      local id = W.Find(st, rest)
      if not id then return A.Print("no watch group named " .. rest) end
      local ok, err = W.Delete(st, id)
      if ok then A.Data.Changed(); A.Print("watch group " .. rest .. " deleted; its items are in Ungrouped")
      else A.Print("/ahl group delete: " .. err) end
    elseif sub == "move" then
      local item, group = rest:match("|Hitem:(%d+)[^|]*|h%[[^%]]*%]|h|r%s*(.*)$")
      if not item then item, group = rest:match("^(%d+)%s+(.+)$") end
      local id = group and W.Find(st, group)
      if not id then return A.Print("/ahl group move <item link or itemID> <group>") end
      local ok, err = W.Move(st, item, id)
      if ok then A.Data.Changed(); A.Print("item " .. item .. " moved to " .. group)
      else A.Print("/ahl group move: " .. err) end
    else
      A.Print("/ahl group [list|new|rename|delete|move]")
    end
  elseif cmd == "profile" or cmd == "profiles" then
    local P = A.Profiles
    local function list()
      local parts = {}
      for i, n in ipairs(P.List()) do parts[#parts + 1] = i == 1 and (n .. " (active)") or n end
      A.Print("profiles: " .. table.concat(parts, ", "))
    end
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    if arg == "" or arg == "list" then list()
    elseif sub == "new" then
      local ok, res = P.Create(rest, "blank")
      if not ok then return A.Print("/ahl profile new <name>: " .. res) end
      P.Switch(res); A.Print("profile " .. P.Active() .. " created and active")
    else
      local ok, err = P.Switch(arg)
      if ok then A.Print("profile " .. P.Active() .. " active")
      else A.Print(err); list() end
    end
  elseif cmd == "reset" then
    if arg == "confirm" then
      if A.DB.Reset() then
        A.Print("reset complete. The safety copy can restore records and settings, but not price history, inventory, gold or recipes (/ahl restore safety)")
      else A.Print("reset complete. There were no records, so no safety copy was made") end
    elseif A.DB.Counts(A.DB.Get()).total > 0 then
      A.Print("this erases all records, settings, price history, inventory, gold and recipes; only the records and settings get a safety copy. Type /ahl reset confirm")
    else
      A.Print("this erases all settings, price history, inventory, gold and recipes; there are no records, so no safety copy is made. Type /ahl reset confirm")
    end
  elseif cmd == "restore" then
    local which, confirm = arg:match("^(%S*)%s*(.-)$")
    if which == "confirm" then which, confirm = "prev", "confirm" end
    if which == "" or which == "previous" then which = "prev" end
    if which ~= "prev" and which ~= "safety" then return A.Print("/ahl restore [previous|safety] [confirm]") end
    local e = A.DB.BackupInfo()[which]
    local name = which == "prev" and "previous-session" or "safety"
    if not e then return A.Print("no " .. name .. " backup holds records") end
    local line = string.format("%s backup: %d records, %s (%s)", name, e.counts.total, date("%Y-%m-%d %H:%M", e.t or 0), e.reason or "?")
    if confirm == "confirm" then
      A.DB.Restore(which); A.Print("restored from the " .. line .. ". Price history and inventory were kept.")
    else
      A.Print(line .. ". This replaces all records and settings. Type /ahl restore " .. which .. " confirm")
    end
  elseif cmd == "setup" then
    if A.UI and A.UI.OpenSetup then A.UI.OpenSetup() else A.Print("window not available") end
  else A.Print("/ahl (window) | ledger (desk is the old name) | activity | market | bags | goldmaking (sniper is the old name; Goblinomics mode) | plan (Goblinomics Plan page) | stats (open that page) | panel (the Auction House panel again after its X) | pro [on|off] (Goblinomics mode) | other (Activity, Other view) | debug [on|off] (debug messages in chat) | log (debug log) | dump [n] | counts (record counts and totals) | prices | options | config | import journalator|tsm|auctionator|string|undo | export | size | add sale|purchase|other <item or text> <qty> <gold> | craft [scan|probe] | keep [<item> <n|clear>] | craftlist [<item> <crafts>|clear] | levelup [<target skill>] [list] | archive <months|restore> | cost <item> <gold|clear> | phase [add|del|target|watch|list] | group [list|new|rename|delete|move] | profile [<name>|new <name>] | setup (first-run setup again) | goal <gold|clear> | minimap | restore [previous|safety] | reset confirm") end
end

A.SlashHandler = handler
SLASH_AHLEDGER1 = "/ahl"
SlashCmdList["AHLEDGER"] = handler
