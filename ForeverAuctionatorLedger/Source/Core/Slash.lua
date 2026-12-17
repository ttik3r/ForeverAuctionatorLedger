local A = FAL
local L = A.L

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
  if #all == 0 then A.Print(L["no records"]) end
  for i = first, #all do print(describe(all[i])) end
end

local function stats()
  local db, m = A.DB.Get(), A.Util.Money
  local gross, cut, lost, spent, np = 0, 0, 0, 0, 0
  for _ in pairs(db.postings) do np = np + 1 end
  for _, r in ipairs(db.sales) do gross = gross + (r.gross or 0); cut = cut + (r.cut or 0) end
  for _, r in ipairs(db.failures) do lost = lost + (r.depositLost or 0) end
  for _, r in ipairs(db.purchases) do spent = spent + (r.price or 0) end
  A.Print(L["%d postings, %d sales, %d purchases, %d failures"]:format(
    np, #db.sales, #db.purchases, #db.failures))
  local ar = A.Archive.Counts(db)
  if ar.sales + ar.purchases + ar.failures + ar.postings > 0 then
    A.Print(L["archived: %d postings, %d sales, %d purchases, %d failures"]:format(
      ar.postings, ar.sales, ar.purchases, ar.failures))
  end
  A.Print(L["%d other records (quests, loot, mail, trades), %d archived"]:format(#db.other, ar.other))
  A.Print(L["gross %s, AH cut %s, deposits lost %s, purchases spent %s"]:format(m(gross), m(cut), m(lost), m(spent)))
end

local USAGE = {
  L["/fal: open the window"],
  L["/fal ledger, activity, farming, market, bags, stats: open that page"],
  L["/fal goldmaking, plan: open that Goblinomics page"],
  L["/fal pro [on|off]: Goblinomics"],
  L["/fal panel: show the AH panel again"],
  L["/fal other: Activity, Other view"],
  L["/fal options: Settings"],
  L["/fal tooltips: open the Tooltip Editor"],
  L["/fal config: the game's options panel"],
  L["/fal setup: run setup again"],
  L["/fal help: questions and answers"],
  L["/fal new: what changed"],
  L["/fal shopping: open the Ledger Shopping List"],
  L["/fal target [<item> <n|clear>]: Targets"],
  L["/fal kept [<item>|clear]: items never suggested for sale"],
  L["/fal ignore [<item>|clear], unignore <item>: hide or show items in tool lists"],
  L["/fal craftlist [<item> <crafts>|clear]: crafts' materials on the Auctionator List"],
  L["/fal levelup [<profession>] [<target skill>] [list|replan]: leveling plan"],
  L["/fal craft [scan|probe]: cached recipes"],
  L["/fal cost <item> <gold|clear>: set an item's cost"],
  L["/fal add sale|purchase|other <item or text> <qty> <gold>: add a record"],
  L["/fal phase [add|del]: date markers"],
  L["/fal group [list|new|rename|delete|move]: Watchlist groups"],
  L["/fal profile [<name>|new <name>]: settings profiles"],
  L["/fal import journalator|profiteer|tsm|auctionator|string|undo: import records"],
  L["/fal export: all records as text"],
  L["/fal size: size of the saved data"],
  L["/fal archive <months|restore>: archive old records"],
  L["/fal restore [previous|safety]: restore a backup"],
  L["/fal reset confirm: erase everything"],
  L["/fal counts: record counts and totals"],
  L["/fal dump [n]: the latest records"],
  L["/fal prices: price history status"],
  L["/fal cd: profession cooldowns"],
  L["/fal pc [on|off]: !pc price checks in chat"],
  L["/fal badges [on|off]: sell badges on bag items"],
  L["/fal debug [on|off]: debug messages in chat"],
  L["/fal log: the debug log"],
  L["/fal minimap: show or hide the minimap button"],
  L["/fal bug: report a bug"],
}

-- The page words of /fal services: Overview, the services' pages, Disenchanting.
local function pageWords()
  local out = {}
  for _, p in ipairs(A.Services.PAGES) do out[#out + 1] = p end
  out[#out + 1] = "disenchanting"
  return out
end

local function usage()
  for _, line in ipairs(USAGE) do A.Print(line) end
  A.Print(L["/fal services [<page>]: the Services tab, or that page's own window (%s)"]:format(table.concat(pageWords(), ", ")))
end

-- /fal new without a window: the newest release's notes in chat.
local function printNews()
  local r = A.WhatsNew and A.WhatsNew[1]
  if not r then return A.Print(L["no release notes yet"]) end
  A.Print(L["What's new in %s:"]:format(tostring(r.version)))
  for _, item in ipairs(r.items or {}) do A.Print("- " .. A.Help.Full(item)) end
end

local function handler(msg)
  local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)%s*$")
  if not A.DB.ready then return A.Print(L["not loaded yet"]) end
  if cmd == "" then
    if A.UI and A.UI.Toggle then A.UI.Toggle() else A.Print(L["window not available"]) end
  elseif cmd == "desk" or cmd == "ledger" or cmd == "activity" or cmd == "farming" or cmd == "market" or cmd == "stats" or cmd == "bags"
    or ((cmd == "sniper" or cmd == "goldmaking") and A.Mode.Pro()) then
    if cmd == "sniper" and not A.Modules.On("sniper") then return A.Modules.Tell("sniper") end
    if not (A.UI and A.UI.OpenPage and A.UI.OpenPage(cmd)) then return A.Print(L["window not available"]) end
    if cmd == "farming" and A.Mode.Pro() then A.Print(L["Farming is a Ledger tab: it opens here without one; /fal pro off shows it in the tab row."]) end
  elseif cmd == "plan" and A.Mode.Pro() then
    local page = A.UI and A.UI.OpenPage and A.UI.OpenPage("goldmaking") and A.UI.sniperPage
    if page then page:SetMode("plan") else A.Print(L["window not available"]) end
  elseif cmd == "sniper" or cmd == "goldmaking" or cmd == "plan" then
    A.Print(A.Mode.OffHint()) -- never flips the mode silently
  elseif cmd == "services" then
    if not A.Modules.On("helpers") then return A.Modules.Tell("helpers") end
    if arg == "" then
      if not (A.UI and A.UI.OpenPage and A.UI.OpenPage("helpers")) then return A.Print(L["window not available"]) end
      if A.Mode.Pro() then A.Print(L["Services is a Ledger tab: it opens here without one; /fal pro off shows it in the tab row."]) end
    elseif A.UI and A.UI.ToggleHelperWindow then
      local word = arg:lower()
      if word == "disenchanting" then A.UI.ToggleHelperWindow("disenchanting")
      elseif A.Services.PageLabel(word) or word == "overview" then A.UI.ToggleHelperWindow("services", word)
      else A.Print(L["No page called %s. Pages: %s"]:format(arg, table.concat(pageWords(), ", "))) end
    else
      A.Print(L["window not available"])
    end
  elseif cmd == "panel" then
    if not A.Modules.On("ahpanel") then return A.Modules.Tell("ahpanel") end
    if not A.UI.ShowAHPanel() then A.Print(L["the AH panel shows at the AH: open the AH first"]) end
  elseif cmd == "pro" then
    local want
    if arg == "on" then want = true elseif arg == "off" then want = false
    elseif arg == "" then want = not A.Mode.Pro()
    else return A.Print(L["/fal pro on | off (empty toggles)"]) end
    A.Mode.Set(want)
    A.Print(want and L["Goblinomics on"] or L["Goblinomics off"])
  elseif cmd == "debug" then
    local s = A.DB.Get().settings
    if arg == "on" then s.debug = true elseif arg == "off" then s.debug = false
    elseif arg ~= "" then return A.Print(L["/fal debug on | off (empty shows the state)"]) end
    A.Print((s.debug and L["debug messages in chat are on; /fal log lists the debug log either way."] or L["debug messages in chat are off; /fal log lists the debug log either way."]))
  elseif cmd == "pc" then
    local s = A.DB.Get().settings
    if arg == "on" then s.priceCheck = true elseif arg == "off" then s.priceCheck = nil
    elseif arg ~= "" then return A.Print(L["/fal pc on | off (empty shows the state)"]) end
    A.Print(A.PriceCheck.Enabled(s) and L["!pc price checks in chat are on."] or L["!pc price checks in chat are off."])
  elseif cmd == "badges" then
    local s, BB = A.DB.Get().settings, A.BagBadges
    local want
    if arg == "on" then want = true elseif arg == "off" then want = false
    elseif arg == "" then want = not BB.Enabled(s)
    else return A.Print(L["/fal badges on | off (empty toggles)"]) end
    s.bagBadges = want or nil
    BB.Apply()
    A.Print(want and L["Sell badges on bag items are on."] or L["Sell badges on bag items are off."])
    if want and not A.Modules.On("bags") then A.Modules.Tell("bags") end
  elseif cmd == "cd" then
    if not A.Modules.On("cooldowns") then return A.Modules.Tell("cooldowns") end
    local lines = A.Cooldowns.Lines(A.DB.Get(), time())
    if #lines == 0 then
      if #A.Cooldowns.List(A.DB.Get(), time()) > 0 then return A.Print(L["no profession cooldown is running (Crafts > Transmutes lists them all)"]) end
      return A.Print(L["no profession cooldowns recorded (open a profession window to record them)"])
    end
    for _, line in ipairs(lines) do A.Print(line) end
  elseif cmd == "bug" then
    A.UI.ShowBugReport(A.BugReport.Env())
  elseif cmd == "log" then
    A.Print(L["debug log: %d lines, %d secret values skipped"]:format(#A.debugLog, A.skipped))
    for _, line in ipairs(A.debugLog) do A.Print(line) end
  elseif cmd == "other" then
    A.DB.Get().settings.activityView = "other" -- Activity page, Other view (quests, loot, mail, trades)
    if not (A.UI and A.UI.OpenPage and A.UI.OpenPage("activity")) then A.Print(L["window not available"]) end
    if A.Data and A.Data.Changed then A.Data.Changed() end
  elseif cmd == "minimap" then
    if A.UI and A.UI.ToggleMinimap then A.UI.ToggleMinimap() end
  elseif cmd == "dump" then dump(tonumber(arg) or 10)
  elseif cmd == "counts" then stats()
  elseif cmd == "prices" then
    local s = A.Prices.Status()
    A.Print(L["%d items tracked, %d candles stored (%d items), %d passes%s"]:format(s.tracked, s.candles, s.items,
      s.passes, A.Prices.registered and "" or L[" (Auctionator hook not registered)"]))
    if s.lastT then
      A.Print(L["last pass %s, took %.2fs"]:format(date("%Y-%m-%d %H:%M:%S", s.lastT), s.lastDuration or 0))
    else A.Print(L["no pass yet this session (runs after an Auctionator scan)"]) end
  elseif cmd == "options" then
    if A.UI and A.UI.ToggleSettings then A.UI.ToggleSettings() else A.Print(L["settings not available"]) end
  elseif cmd == "tooltips" then
    if A.UI and A.UI.TooltipEditor and A.UI.TooltipEditor.Open then A.UI.TooltipEditor.Open() else A.Print(L["window not available"]) end
  elseif cmd == "config" then
    if A.Options and A.Options.Open then A.Options.Open() else A.Print(L["options not available"]) end
  elseif cmd == "import" then
    if arg == "journalator" then A.JImport.Run()
    elseif arg == "profiteer" then A.ProfiteerImport.Run()
    elseif arg == "tsm" then A.UI.ShowTSMImport()
    elseif arg == "auctionator" then A.AuctionatorPosts.Run()
    elseif arg == "undo" then A.ImportLog.UndoAndReport(A.DB.Get())
    elseif arg == "string" then A.UI.ShowDataImport()
    else A.Print(L["/fal import journalator | profiteer | tsm | auctionator | string | undo"]) end
  elseif cmd == "export" then
    local str, counts = A.Export.Build(A.DB.Get(), time())
    A.Print(L["export string: %d records, %d characters. Copy it from the window (Ctrl+C)."]:format(counts.total, #str))
    A.UI.ShowExport(str, L["Export string (Ctrl+C to copy)"])
  elseif cmd == "size" then
    for _, line in ipairs(A.Export.SizeLines(A.Export.Size(A.DB.Get(), AHLEDGER_BAK))) do A.Print(line) end
  elseif cmd == "add" then
    local kind, rest = arg:match("^(%S+)%s+(.+)$")
    if not (kind and A.Manual.LIST[kind]) then
      return A.Print(L["/fal add sale|purchase|other <item or text> <qty> <gold>  (gold: 12g 5s or 12.5; other may be negative)"])
    end
    local f, why = A.Manual.Parse(rest)
    if not f then return A.Print(why) end
    local rec, err = A.Manual.Add(A.DB.Get(), kind, f)
    if not rec then return A.Print(err) end
    A.Print(L["added a manual %s: %s x%d, %s"]:format(kind, f.name, f.qty, A.Util.Money(f.amount)))
  elseif cmd == "craft" then
    if arg == "scan" then
      local ok, why = A.Recipes.Scan()
      A.Print(ok and L["scanning the open profession window..."] or L["cannot scan: %s"]:format(tostring(why)))
    else
      A.Print(L["%d recipes cached. /fal craft scan (profession window open)"]:format(A.Crafting.Count(A.DB.Get())))
    end
  elseif cmd == "target" or cmd == "keep" then -- "keep" is the old name of target, still typed
    if not A.Modules.AnyOn("crafts", "sniper") then return A.Modules.Tell("crafts") end
    A.Targets.SlashKeep(arg)
  elseif cmd == "kept" then
    A.Kept.Slash(arg)
  elseif cmd == "ignore" or cmd == "unignore" then
    A.IgnoredItems.Slash(arg, cmd == "unignore")
  elseif cmd == "shopping" then
    if not A.Modules.On("shopping") then return A.Modules.Tell("shopping") end
    A.Shopping.Slash()
  elseif cmd == "craftlist" or cmd == "levelup" then
    if not A.Modules.On("crafts") then return A.Modules.Tell("crafts") end
    if cmd == "craftlist" then A.CraftStock.SlashList(arg) else A.LevelUp.Slash(arg) end
  elseif cmd == "cost" then
    local item, value = A.Cost.ParseCommand(arg)
    if not item then return A.Print(L["/fal cost <item link or name> <gold, e.g. 12g 5s | clear>"]) end
    A.Cost.SetOverride(A.DB.Get(), item, value or nil)
    A.Print(value and L["cost of %s set to %s"]:format(item.name or item.itemID, A.Util.Money(value))
      or L["cost override of %s cleared"]:format(item.name or item.itemID))
  elseif cmd == "archive" then
    local db = A.DB.Get()
    if arg == "restore" then
      local m = A.Archive.Restore(db)
      A.Print(L["restored %d sales, %d purchases, %d failures, %d postings"]:format(m.sales, m.purchases, m.failures, m.postings))
    else
      local months = tonumber(arg) or A.Archive.Setting(db.settings)
      if months <= 0 then return A.Print(L["/fal archive <months> | restore  (moves records older than that into the archive)"]) end
      local m = A.Archive.Run(db, months, time())
      A.Print(L["archived %d sales, %d purchases, %d failures, %d postings older than %d months"]:format(
        m.sales, m.purchases, m.failures, m.postings, months))
    end
  elseif cmd == "phase" then
    local P, st = A.Phases, A.DB.Get().settings
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    if sub == "add" then
      local d, label = rest:match("^(%S+)%s*(.-)$")
      local m, err = P.Add(st, d, label)
      if m then A.Data.Changed(); A.Print(L["marker %s added: %s %s"]:format(m.id, d, m.label))
      else A.Print(L["/fal phase add <YYYY-MM-DD> <label>: %s"]:format(err)) end
    elseif sub == "del" then
      local ok, err = P.Remove(st, rest)
      if ok then A.Data.Changed(); A.Print(L["marker %s removed"]:format(rest)) else A.Print(L["/fal phase del <id>: %s"]:format(err)) end
    else
      for _, m in ipairs(P.Markers(st)) do A.Print(string.format("%s  %s  [%s]", date("%Y-%m-%d", m.t), m.label, m.id)) end
      A.Print(L["/fal phase add <YYYY-MM-DD> <label> | del <id>. Raid prep is a target set: Crafts or Sniper > Targets"])
    end
  elseif cmd == "group" then
    local W, st = A.Watch, A.DB.Get().settings
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    -- the group named at the start of the text (its stored or shown name; longest name wins, case-insensitive) and
    -- the text after it
    local function prefixGroup(text)
      local lo, best, bestLen, tail = text:lower(), nil, 0, nil
      for _, g in ipairs(W.Groups(st)) do
        for _, name in ipairs({ g.name, W.GroupName(g) }) do
          local n = name:lower()
          if lo:sub(1, #n) == n and (#lo == #n or lo:sub(#n + 1, #n + 1) == " ") and (not best or #n > bestLen) then
            best, bestLen, tail = g, #n, text:sub(#n + 1):match("^%s*(.-)$")
          end
        end
      end
      return best, tail
    end
    if sub == "" or sub == "list" then
      local parts = {}
      for _, g in ipairs(W.Groups(st)) do parts[#parts + 1] = string.format("%s %d", W.GroupName(g), #g.items) end
      A.Print(L["watch groups: %s"]:format(table.concat(parts, ", ")))
    elseif sub == "new" then
      local id, err = W.Create(st, rest)
      if id then A.Data.Changed(); A.Print(L["watch group %s created"]:format(rest))
      else A.Print(L["/fal group new <name>: %s"]:format(err)) end
    elseif sub == "rename" then
      local g, new = prefixGroup(rest)
      if not g or new == "" then return A.Print(L["/fal group rename <name> <new name>"]) end
      local ok, err = W.Rename(st, g.id, new)
      if ok then A.Data.Changed(); A.Print(L["watch group %s renamed to %s"]:format(g.name, new))
      else A.Print(L["/fal group rename: %s"]:format(err)) end
    elseif sub == "delete" then
      local id = W.Find(st, rest)
      if not id then return A.Print(L["no watch group named %s"]:format(rest)) end
      local ok, err = W.Delete(st, id)
      if ok then A.Data.Changed(); A.Print(L["watch group %s deleted; its items are in Ungrouped"]:format(rest))
      else A.Print(L["/fal group delete: %s"]:format(err)) end
    elseif sub == "move" then
      local item, group = rest:match("|Hitem:(%d+)[^|]*|h%[[^%]]*%]|h|r%s*(.*)$")
      if not item then item, group = rest:match("^(%d+)%s+(.+)$") end
      local id = group and W.Find(st, group)
      if not id then return A.Print(L["/fal group move <item link or itemID> <group>"]) end
      local ok, err = W.Move(st, item, id)
      if ok then A.Data.Changed(); A.Print(L["item %s moved to %s"]:format(item, group))
      else A.Print(L["/fal group move: %s"]:format(err)) end
    else
      A.Print(L["/fal group [list|new|rename|delete|move]"])
    end
  elseif cmd == "profile" or cmd == "profiles" then
    local P = A.Profiles
    local function list()
      local parts = {}
      for i, n in ipairs(P.List()) do parts[#parts + 1] = i == 1 and L["%s (active)"]:format(n) or n end
      A.Print(L["profiles: %s"]:format(table.concat(parts, ", ")))
    end
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    if arg == "" or arg == "list" then list()
    elseif sub == "new" then
      local ok, res = P.Create(rest, "blank")
      if not ok then return A.Print(L["/fal profile new <name>: %s"]:format(res)) end
      P.Switch(res); A.Print(L["profile %s created and active"]:format(P.Active()))
    else
      local ok, err = P.Switch(arg)
      if ok then A.Print(L["profile %s active"]:format(P.Active()))
      else A.Print(err); list() end
    end
  elseif cmd == "reset" then
    if arg == "confirm" then
      if A.DB.Reset() then
        A.Print(L["reset complete. The safety copy can restore records and settings, but not price history, inventory, gold or recipes (/fal restore safety)"])
      else A.Print(L["reset complete. There were no records, so no safety copy was made"]) end
    elseif A.DB.Counts(A.DB.Get()).total > 0 then
      A.Print(L["this erases all records, settings, price history, inventory, gold and recipes; only the records and settings get a safety copy. Type /fal reset confirm"])
    else
      A.Print(L["this erases all settings, price history, inventory, gold and recipes; there are no records, so no safety copy is made. Type /fal reset confirm"])
    end
  elseif cmd == "restore" then
    local which, confirm = arg:match("^(%S*)%s*(.-)$")
    if which == "confirm" then which, confirm = "prev", "confirm" end
    if which == "" or which == "previous" then which = "prev" end
    if which ~= "prev" and which ~= "safety" then return A.Print(L["/fal restore [previous|safety] [confirm]"]) end
    local e = A.DB.BackupInfo()[which]
    local name = which == "prev" and L["previous-session"] or L["safety"]
    if not e then return A.Print(L["no %s backup holds records"]:format(name)) end
    local line = L["%s backup: %d records, %s (%s)"]:format(name, e.counts.total, date("%Y-%m-%d %H:%M", e.t or 0), e.reason or "?")
    if confirm == "confirm" then
      A.DB.Restore(which); A.Print(L["restored from the %s. Price history and inventory were kept."]:format(line))
    else
      A.Print(L["%s. This replaces all records and settings. Type /fal restore %s confirm"]:format(line, which))
    end
  elseif cmd == "setup" then
    if A.UI and A.UI.OpenSetup then A.UI.OpenSetup() else A.Print(L["window not available"]) end
  elseif cmd == "help" then
    if not (A.UI and A.UI.OpenHelp and A.UI.OpenHelp()) then usage() end
  elseif cmd == "new" then
    A.Help.MarkSeen()
    if not (A.UI and A.UI.ShowWhatsNew and A.UI.ShowWhatsNew()) then printNews() end
  else usage() end
end

A.SlashHandler = handler
SLASH_FALEDGER1 = "/fal"
SlashCmdList["FALEDGER"] = handler
