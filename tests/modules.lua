-- Tests for Core/Modules.lua (each module's card switch): the registry, what a switch persists, the saved-variable migration of
-- the old toggles, the dependency notes, and what each module stops. Loaded by tests/run.lua; the window and the
-- Settings page are covered in tests/ui_smoke.lua.
return function(A, eq, fresh, NOW)
  local M, DB = A.Modules, A.DB

  -- ## Registry
  local seen, groups = {}, {}
  for _, g in ipairs(M.GROUPS) do groups[g.key] = true end
  local bad
  for _, m in ipairs(M.LIST) do
    if seen[m.key] or not groups[m.group] or not (m.label and m.note and m.note ~= "") then bad = bad or m.key end
    seen[m.key] = m
  end
  eq(bad, nil, "every module has a unique key, a known group, a label and a note")
  local badUse
  for _, m in ipairs(M.LIST) do
    for _, u in ipairs(m.uses or {}) do if not seen[u[1]] or u[1] == m.key or not u[2] then badUse = badUse or m.key end end
  end
  eq(badUse, nil, "every dependency names another module and what is lost without it")
  eq(seen.activity, nil, "Activity is core, not a module")
  eq(seen.ledger, nil, "the Ledger page is core, not a module")
  eq(M.ForPage("market"), "market", "Market is a page module"); eq(M.ForPage("activity"), nil, "Activity has no module")
  eq(M.ForTool("snipe"), "sniper", "the snipe tool is the Sniper module"); eq(M.ForTool("plan"), nil, "Home has no module")

  -- ## On, Set and what is saved
  fresh()
  for _, m in ipairs(M.LIST) do if not M.On(m.key) then bad = m.key end end
  eq(bad ~= nil and bad or "none", "none", "every module is on in a fresh save")
  eq(M.On("nope"), true, "an unknown key reads as on")
  local s = DB.Get().settings
  eq(s.modules, nil, "a fresh save stores no modules table")
  local fired
  M.Subscribe(function(key) fired = key end)
  eq(M.Set("bags", false), true, "Set returns true"); eq(M.On("bags"), false, "bags is off"); eq(fired, "bags", "subscribers hear which module changed")
  eq(s.modules.bags, false, "off is saved as false")
  eq(M.PageOn("bags"), false, "the Bags page follows"); eq(M.PageOn("stats"), true, "other pages are untouched")
  eq(M.Sig() ~= string.rep("1", #M.LIST), true, "the signature changes with a switch")
  eq(M.Set("nope", false), false, "an unknown key is refused")
  M.Set("bags", true)
  eq(s.modules.bags, nil, "on drops the key"); eq(M.On("bags"), true, "bags is on again")
  eq(M.AnyOn("bags", "stats"), true, "AnyOn: one on is enough")
  M.Set("bags", false); M.Set("stats", false)
  eq(M.AnyOn("bags", "stats"), false, "AnyOn: none on"); M.Set("bags", true); M.Set("stats", true)

  -- ## Notes: what a module that is on loses, and what an off module costs the others
  eq(M.Lost("ahpanel"), nil, "nothing lost while everything is on")
  eq(M.Effects("bags"), nil, "an on module has no effects line")
  M.Set("bags", false)
  eq(M.Lost("ahpanel") ~= nil and M.Lost("ahpanel"):find("Bags is off", 1, true) ~= nil, true, "the AH panel says Bags is off")
  eq(M.Effects("bags") ~= nil and M.Effects("bags"):find("AH panel", 1, true) ~= nil, true, "Bags off names the AH panel's loss")
  M.Set("ahpanel", false)
  eq(M.Lost("ahpanel"), nil, "an off module has nothing to lose")
  M.Set("bags", true); M.Set("ahpanel", true)

  -- ## Migration of the old toggles
  local function offs(mods)
    local out = {}
    for k, v in pairs(mods or {}) do out[#out + 1] = k .. "=" .. tostring(v) end
    table.sort(out)
    return table.concat(out, ",")
  end
  local function migrated(old)
    local t = old
    DB.MigrateSettings(t)
    return t
  end
  local t = migrated({ minimap = { hide = true, angle = 40 }, tooltip = { enabled = false, period = "30d" }, ahPanel = false,
    mailExpiryWarn = false, cooldownNotice = false })
  eq(offs(t.modules), "ahpanel=false,cooldowns=false,mailexpiry=false,minimap=false,tooltip=false", "every old off becomes a module off")
  eq(t.minimap.hide, nil, "the old minimap flag is gone"); eq(t.minimap.angle, 40, "the button's place is kept")
  eq(t.tooltip.enabled, nil, "the old tooltip flag is gone"); eq(t.tooltip.period, "30d", "the other tooltip settings are kept")
  eq(t.ahPanel, nil, "the old panel flag is gone"); eq(t.mailExpiryWarn, nil, "the old mail flag is gone"); eq(t.cooldownNotice, nil, "the old cooldown flag is gone")
  t = migrated({ minimap = { hide = false }, tooltip = { enabled = true }, ahPanel = true, mailExpiryWarn = true, cooldownNotice = true })
  eq(t.modules, nil, "old on values need no module entry")
  t = migrated({ showTab = false })
  eq(offs(t.modules), "ahpanel=false", "the oldest tab switch lands on the AH panel module")
  t = migrated({ modules = { bags = false, stats = true, junk = 3 } })
  eq(offs(t.modules), "bags=false", "only offs are kept")
  t = migrated({ modules = "x" })
  eq(t.modules, nil, "a broken modules value is dropped")
  t = migrated({ ahPanel = false, modules = { bags = false } })
  eq(offs(t.modules), "ahpanel=false,bags=false", "an old off joins the modules already saved")

  -- Turning Bags off before a queued scan step stops the actual reads, not only the tab.
  fresh()
  local SA = A.SellAdvisor
  local read, queue = 0, {}
  local realAfter, realContainer = SA.after, _G.C_Container
  _G.C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
    GetContainerItemInfo = function() read = read + 1 end,
  }
  SA.after = function(_, fn) queue[#queue + 1] = fn end
  eq(SA.Scan(), true, "Bags on starts reading bag slots")
  M.Set("bags", false)
  for _, fn in ipairs(queue) do fn() end
  eq(read, 0, "Bags off cancels the queued bag reads")
  eq(SA.Scan(), false, "Bags off refuses a manual scan")
  SA.after = realAfter
  M.Set("bags", true)
  eq(read, 1, "Bags on again resumes reading bag slots")
  _G.C_Container = realContainer

  -- ## Vendor and Disenchant off: the bag verdict loses that way
  fresh()
  local H = A.History
  local realVP, realDestroy = H.VendorPrice, A.ItemStats.Destroy
  H.VendorPrice = function() return 5000 end
  local function verdict(canDE)
    local ctx = SA.Context(DB.Get(), NOW, "faction")
    ctx.canDE = canDE
    return SA.Evaluate({ itemID = 777001, name = "Test Item" }, ctx)
  end
  local v = verdict(false)
  eq(v and v.best, "vendor", "Vendor on: the vendor way wins with no market price")
  M.Set("vendor", false)
  v = verdict(false)
  eq(v == nil or (v.options and v.options.vendor == nil), true, "Vendor off: no vendor way")
  M.Set("vendor", true)
  A.ItemStats.Destroy = function() return { de = 9000 } end
  v = verdict(true)
  eq(v and v.best, "de", "Disenchant on: the disenchant way wins")
  M.Set("disenchant", false)
  v = verdict(true)
  eq(v and v.options and v.options.de, nil, "Disenchant off: no disenchant way")
  M.Set("disenchant", true)
  H.VendorPrice, A.ItemStats.Destroy = realVP, realDestroy

  -- ## Plan: an off module's inputs are not computed and its rows are gone
  fresh()
  local db, P = DB.Get(), A.Plan
  local char = A.Util.Char()
  local asked = {}
  local function plan()
    asked = {}
    return P.Refresh(db, NOW, { char = char, settings = db.settings, range = "30d",
      crafts = function() asked.crafts = true; return {} end, buys = function() asked.buys = true; return {} end })
  end
  plan()
  eq(asked.crafts and asked.buys, true, "every module on: every input is computed")
  for _, k in ipairs({ "crafts", "sniper" }) do M.Set(k, false) end
  plan()
  eq(asked.crafts, nil, "Crafts off: no craft rows"); eq(asked.buys, nil, "Sniper off: no buy list")
  for _, k in ipairs({ "crafts", "sniper" }) do M.Set(k, true) end

  -- ## Sniper off: the engine refuses, and a scan in flight stops
  fresh()
  local S = A.Sniper
  eq(S.Ready(), false, "no Auction House is open: not ready")
  M.Set("sniper", false)
  local ok, why = S.Start({ { itemID = 100, mode = "pct", pct = 0.7 } })
  eq(ok, false, "Sniper off: a scan will not start"); eq(why, "Sniper is off", "Sniper off: the reason says so")
  eq(S.Ready(), false, "Sniper off: never ready, so the deal rows use the shopping list")
  eq(select(1, S.Step()), false, "Sniper off: Step refuses")
  M.Set("sniper", true)

  -- ## Cooldowns off: nothing is recorded, the login line is silent, the recipe cache stays while Crafts is on
  fresh()
  eq(A.Cooldowns.Enabled(), true, "cooldown alerts are on by default")
  M.Set("cooldowns", false)
  eq(A.Cooldowns.Enabled(), false, "cooldown alerts off")
  eq(M.AnyOn("crafts", "cooldowns"), true, "the recipe scan still runs for Crafts")
  M.Set("crafts", false)
  eq(M.AnyOn("crafts", "cooldowns"), false, "the recipe scan stops when neither needs it")
  eq(M.AnyOn("crafts", "cooldowns", "recipes"), true, "Recipe sources still needs the recipe scan")
  M.Set("recipes", false)
  local okScan, scanWhy = A.Recipes.Scan()
  eq(okScan, false, "the recipe scan refuses when no module needs it")
  eq(type(scanWhy) == "string" and scanWhy:find("off", 1, true) ~= nil, true, "and says why")
  M.Set("crafts", true); M.Set("cooldowns", true); M.Set("recipes", true)

  -- ## Crafts off: no convert line; Targets pushes while Crafts or the Sniper is on
  fresh()
  M.Set("crafts", false)
  local T = A.Targets
  local gen, oldAfter = T.state.gen, T.after
  T.after = function() end
  T.Schedule()
  eq(T.state.gen, gen + 1, "Crafts off, Sniper on: Targets still schedules a push")
  M.Set("sniper", false)
  T.Schedule()
  eq(T.state.gen, gen + 1, "Crafts and Sniper off: Targets does not schedule a push")
  T.after = oldAfter
  M.Set("sniper", true)
  eq(A.Convert.ForItem(100, NOW), nil, "Crafts off: no convert verdict")
  local rows, st = A.VendorDeals.CraftCompute({})
  eq(#rows, 0, "Crafts off: Vendor's craft section is empty"); eq(st.seen, 0, "Crafts off: nothing is evaluated")
  M.Set("crafts", true)

  -- ## Disenchant / Vendor off: the deal lists are not computed
  fresh()
  M.Set("disenchant", false); M.Set("vendor", false)
  local drows = A.DEDeals.Compute({})
  eq(#drows, 0, "Disenchant off: no deal rows")
  local vrows, vst = A.VendorDeals.Compute({})
  eq(#vrows, 0, "Vendor off: no deal rows"); eq(vst.seen, 0, "Vendor off: nothing evaluated")
  M.Set("disenchant", true); M.Set("vendor", true)

  -- ## Crates off: no tab, no tool, no tooltip line, nothing learned
  fresh()
  eq(M.ForTool("crates"), "crates", "the crates tool is the Crates module")
  M.Set("crates", false)
  eq(M.ToolOn("crates"), false, "Crates off: the tool is off (no Goblinomics tab, no AH panel tab)")
  eq(A.Tooltip.Gather({ itemID = 248682, name = "Crate" }, nil, A.Tooltip.Config({}), NOW).crate, nil, "Crates off: no tooltip line")
  local saveQL = C_QuestLog
  C_QuestLog = { GetQuestObjectives = function() return { { numRequired = 4 } } end }
  A.FavorRec.OnAccepted("QUEST_ACCEPTED", 94004)
  C_QuestLog = saveQL
  eq(next(A.Favor.Trade(A.DB.Get()).writs), nil, "Crates off: the recorder learns nothing")
  M.Set("crates", true)
  eq(M.ToolOn("crates"), true, "Crates on: the tool is back")

  -- ## The removed Restock tool: saved settings move on, records stay
  local S = { goldTab = "restock", settingsGoblinTab = "restock", restockBelow = 0.8, restockLevel = 40,
    modules = { restock = false, bags = false } }
  DB.MigrateSettings(S)
  eq(S.goldTab, "sniper", "the saved Restock tool opens Sniper"); eq(S.settingsGoblinTab, "crafts", "the Restock settings tab is Crafts")
  eq(S.restockBelow, nil, "restockBelow dropped"); eq(S.restockLevel, nil, "restockLevel dropped")
  eq(S.modules.restock, nil, "the Restock module switch dropped"); eq(S.modules.bags, false, "other switches stay")
  S = { modules = { restock = false } }; DB.MigrateSettings(S)
  eq(S.modules, nil, "an emptied modules table is gone")
  S = { goldTab = "crafts", settingsGoblinTab = "vendor" }; DB.MigrateSettings(S)
  eq(S.goldTab == "crafts" and S.settingsGoblinTab == "vendor", true, "other tabs stay")
  S = { settingsGoblinTab = "ah", priceAdvice = false }; DB.MigrateSettings(S)
  eq(S.settingsGoblinTab, "sniper", "the gone AH panel settings tab opens the first one"); eq(S.priceAdvice, nil, "the gone price advice switch is dropped")
  S = { statsSection = "perday" }; DB.MigrateSettings(S); eq(S.statsSection, nil, "the cut Items per day section is forgotten")
  S = { statsSection = "money" }; DB.MigrateSettings(S); eq(S.statsSection, "money", "other Stats sections stay")
  S = { goldTab = "restock" }; DB.MigrateSettings(S); DB.MigrateSettings(S)
  eq(S.goldTab, "sniper", "the migration is idempotent")
  fresh()
  AHLEDGER_DB = { version = 3, settings = { goldTab = "restock", restockBelow = 0.8 },
    sales = { { itemID = 1, itemName = "Kept", qty = 1, gross = 10, cut = 1, t = NOW, id = 1, char = "A-B" } } }
  DB.Init()
  eq(DB.Get().settings.goldTab, "sniper", "Init migrates the saved tool"); eq(DB.Get().settings.restockBelow, nil, "Init drops the old setting")
  eq(#DB.Get().sales, 1, "records are untouched")
  fresh()

  -- ## The chat line for a way in
  local lines = {}
  local realPrint = A.Print
  A.Print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
  M.Tell("crafts")
  A.Print = realPrint
  eq(lines[1], "Crafts is off. Turn it on in Settings > Crafting > Crafts.", "the one line names the module and where to turn it on")
  fresh()
end
