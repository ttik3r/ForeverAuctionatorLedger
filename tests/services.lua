-- Tests for Services (Ledger/Services.lua, FAL-284): which trade a service belongs to, the tips summary, the enchant
-- price list and the Trade post. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local O, Sv = A.Other, A.Services
  local STATIC = 7443 -- an enchant a recipe item teaches (static data, materials 1 x 10938)

  -- ## Capture: the trade a service belongs to
  local tt = O.NewTradeTracker()
  tt:Show("Bob"); tt:Money(0, 5000); tt:Spell(STATIC); tt:Enchant("Minor Mana"); tt:Closed(10)
  local r = tt:Complete(11)[1]
  eq(r.service, "enchant", "enchant during the trade"); eq(r.spell, STATIC, "the enchant's spell is kept")
  eq(r.enchant, "Minor Mana", "the slot's enchant text is kept")
  tt:Show("Bob"); tt:Money(0, 3000); tt:Closed(20)
  r = tt:Complete(21)[1]
  eq(r.service, nil, "no cast, no enchant: no service"); eq(r.spell, nil, "...and no spell")
  -- a cast before the trade opened tags the last completed trade (within the window), not a new one
  local t2 = O.NewTradeTracker()
  t2:Show("Amy"); t2:Money(0, 2000)
  local first = t2:Complete(100)
  t2:Cast("portal", 130)
  eq(first[1].service, "portal", "cast after the trade completed tags it")
  t2:Show("Zed"); t2:Money(0, 4000)
  local second = t2:Complete(140)
  eq(second[1].service, nil, "two trades in a row: the next trade keeps no earlier cast")
  eq(first[1].service, "portal", "...and the first keeps its own")
  -- a spell cast with no enchantment shown is not an enchant service
  local t3 = O.NewTradeTracker()
  t3:Show("Kim"); t3:Money(0, 900); t3:Spell(STATIC)
  r = t3:Complete(200)[1]
  eq(r.service, nil, "an enchant spell alone does not make a service"); eq(r.spell, nil, "...nor names one")
  -- conjured food and water handed over; a cast or an enchant wins over it
  local t4 = O.NewTradeTracker()
  t4:Show("Mo"); t4:Money(0, 500); t4:Items(1, 0, true)
  eq(t4:Complete(300)[1].service, "conjure", "conjured water handed over")
  t4:Show("Mo"); t4:Money(0, 500); t4:Items(1, 0, true); t4:Cast("portal", 305)
  eq(t4:Complete(306)[1].service, "portal", "a portal cast wins over the water")
  eq(O.CONJURED[8079], true, "Conjured Crystal Water is conjured"); eq(O.CONJURED[159], nil, "Refreshing Spring Water is not")
  eq(O.TradeService(nil, nil, true), "conjure", "conjure service"); eq(O.TradeService(true, nil, true), "enchant", "enchant first")

  -- ## Summary
  fresh()
  local db = A.DB.Get()
  db.gold = { ["Alt-Realm"] = {} }
  local function add(t, amount, source, service, extra)
    local rec = { id = #db.other + 1, t = NOW - t, char = "Hero-Realm", kind = "trade", amount = amount, source = source,
      service = service }
    for k, v in pairs(extra or {}) do rec[k] = v end
    table.insert(db.other, 1, rec) -- added oldest last: keep the list oldest first
  end
  add(10, 20000, "Bob", "enchant", { spell = STATIC })
  add(20, 10000, "Amy", "portal")
  add(30, -5000, "Amy", "portal") -- gold given away is no tip
  add(40, 50000, "Alt", "summon") -- an alt: a transfer, never a tip
  add(50, 7000, "Cid", nil)
  add(60, 4000, "Bob", "enchant", { spell = STATIC })
  add(400000, 99999, "Old", "lockpick") -- outside the day
  local s = Sv.Summary(db, "1d", nil, NOW)
  eq(s.tips, 34000, "tips: positive service gold, no transfer, no outgoing"); eq(s.services, 3, "three tipped services")
  eq(s.avg, 11333, "average tip"); eq(s.best.name, "Bob", "best customer"); eq(s.best.tips, 24000, "...with their tips")
  eq(s.noService, 7000, "gold with no service")
  eq(s.byService["enchant:" .. STATIC].times, 2, "enchant counted per spell"); eq(s.byService["enchant:" .. STATIC].tips, 24000, "...tips")
  eq(s.byService.portal.times, 1, "portal once"); eq(s.byService.summon, nil, "transfer has no service row")
  eq(#s.feed, 3, "feed: one line per tip"); eq(s.feed[1].from, "Bob", "newest first"); eq(s.feed[1].tip, 20000, "feed tip")
  eq(s.feed[2]["for"], s.byService.portal.label, "feed names the service")
  eq(Sv.Summary(db, "all", nil, NOW).byService.lockpick.tips, 99999, "all time reaches the old one")
  eq(Sv.Summary(db, "1d", "Other-Realm", NOW).tips, 0, "another character has none")

  -- ## Price list
  db.knownRecipes = { ["Hero-Realm"] = { [STATIC] = true, [2259] = true } } -- 2259: not an enchant
  Sv.Remember(db, 7418, { reagentSlotSchematics = { { reagents = { { itemID = 10940 } }, quantityRequired = 1 } } },
    "Enchant Bracer - Minor Health", "Hero-Realm")
  Sv.Remember(db, 2330, { outputItemID = 118, reagentSlotSchematics = {} }, "Minor Healing Potion", "Hero-Realm")
  eq(db.enchants[2330], nil, "a recipe with a product is no enchant")
  local prices = { [10938] = 300, [10940] = 150 }
  local rows = Sv.PriceList(db, "Hero-Realm", function(id) return prices[id] end, NOW)
  eq(#rows, 2, "the static enchant and the window's enchant")
  local by = {}
  for _, row in ipairs(rows) do by[row.spellID] = row end
  eq(by[STATIC].mats, 300, "mats from the static data"); eq(by[STATIC].tip, 12000, "tip: your average for it")
  eq(by[STATIC].charge, 12300, "charge = mats + tip")
  eq(by[7418].mats, 150, "mats from the window"); eq(by[7418].tip, nil, "no tip yet"); eq(by[7418].charge, 150, "charge = mats")
  Sv.SetTip(7418, 5000)
  by[7418] = nil
  for _, row in ipairs(Sv.PriceList(db, "Hero-Realm", function(id) return prices[id] end, NOW)) do by[row.spellID] = row end
  eq(by[7418].tip, 5000, "saved tip wins"); eq(by[7418].charge, 5150, "...in the charge")
  Sv.SetTip(7418, nil); eq((db.settings.serviceTips or {})[7418], nil, "clearing the tip")
  eq(#Sv.PriceList(db, "Other-Realm", function(id) return prices[id] end, NOW), 0, "another character knows none")
  local none = Sv.PriceList(db, "Hero-Realm", function() return nil end, NOW)
  eq(none[1].mats, nil, "no price, no mats"); eq(none[1].charge, nil, "...and no charge")

  -- ## Post text
  local list = {}
  for i = 1, 30 do list[i] = { spellID = i, name = "Enchant Number " .. i, charge = 12345 } end
  local tick = {}
  for i = 1, 30 do tick[i] = true end
  local text = Sv.PostText(list, tick)
  eq(#text <= 255, true, "post fits 255 bytes")
  eq(text:sub(-#"1g 23s 45c"), "1g 23s 45c", "cut on a whole entry")
  eq(Sv.PostText(list, { [2] = true }), "Enchants: Enchant Number 2 1g 23s 45c", "only ticked rows")
  eq(Sv.PostText(list, {}), nil, "nothing ticked, nothing to post")
  eq(select(2, Sv.PostText(list, {})), "Tick an enchant with a price to post.", "...and says to tick one")
  -- 255 is bytes: a zh name is 3 bytes a character, and the cut never splits one
  local zh = {}
  for i = 1, 30 do zh[i] = { spellID = i, name = "附魔护腕：初级生命" .. i, charge = 12345 } end
  text = Sv.PostText(zh, tick)
  eq(#text <= 255 and #text > 200, true, "a zh post fills up to 255 bytes")
  eq(text:sub(-#"1g 23s 45c"), "1g 23s 45c", "...cut on a whole entry")
  local long = { { spellID = 1, name = string.rep("x", 260), charge = 100 } }
  local none, why = Sv.PostText(long, { [1] = true })
  eq(none, nil, "a first entry over 255 posts nothing")
  eq(why, "The first ticked enchant is too long for one message.", "...and says why")
  eq(Sv.Money(350000), "35g", "no zero parts"); eq(Sv.Money(0), "0c", "zero")
  eq(Sv.PostToTrade(nil), false, "nothing to post is refused")
  -- the Trade channel by the server's channel names (localized), not the TRADE button text; a disabled one is skipped
  local saved = { enum = rawget(_G, "EnumerateServerChannels"), list = rawget(_G, "GetChannelList"),
    name = rawget(_G, "GetChannelName"), trade = rawget(_G, "TRADE") }
  TRADE = "Comerciar"
  EnumerateServerChannels = function() return "General", "Comercio", "DefensaLocal" end
  GetChannelList = function() return 1, "General - Ventormenta", false, 2, "Comercio - Ciudad", false end
  GetChannelName = function(name) return name == "Comercio - Ciudad" and 2 or 0 end
  eq(Sv.TradeChannel(), 2, "esES: Comercio - Ciudad is the Trade channel")
  GetChannelList = function() return 1, "General - Ventormenta", false, 2, "Comercio - Ciudad", true end
  eq(Sv.TradeChannel(), nil, "a disabled Trade channel is skipped")
  EnumerateServerChannels = nil
  GetChannelList = function() return 2, "Trade - City", false end
  GetChannelName = function(name) return name == "Trade - City" and 2 or 0 end
  eq(Sv.TradeChannel(), 2, "no server channel list: Trade")
  EnumerateServerChannels, GetChannelList, GetChannelName, TRADE = saved.enum, saved.list, saved.name, saved.trade

  -- the recipe scan remembers an enchant from the Enchanting window only, with its basic reagents
  local RC, savedTS = A.Recipes, rawget(_G, "C_TradeSkillUI")
  local savedAfter = RC.after
  RC.after = function(_, fn) fn() end
  local prof = { professionName = "Alchemy", professionID = 171 }
  C_TradeSkillUI = { GetAllRecipeIDs = function() return { 13538 } end,
    GetRecipeSchematic = function() return { reagentSlotSchematics = {
      { reagents = { { itemID = 11083 } }, quantityRequired = 2, reagentType = 1 },
      { reagents = { { itemID = 99999 } }, quantityRequired = 1, reagentType = 0 } } } end,
    GetRecipeInfo = function() return { name = "Enchant Chest - Lesser Absorption", learned = true } end,
    GetBaseProfessionInfo = function() return prof end }
  db = A.DB.Get(); db.enchants = nil
  eq(RC.Scan(), true, "the Alchemy scan runs")
  eq(db.enchants, nil, "another profession's no-product recipe is no enchant")
  prof = { professionName = "Enchanting", professionID = 333 }
  eq(RC.Scan(), true, "the Enchanting scan runs")
  db = A.DB.Get()
  local e = (db.enchants or {})[13538] or {}
  eq(e.n, "Enchant Chest - Lesser Absorption", "the Enchanting window's enchant is kept")
  eq(#(e.r or {}), 1, "...with its basic reagent only"); eq(e.r and e.r[1][1], 11083, "...the dust")
  C_TradeSkillUI, RC.after = savedTS, savedAfter

  -- erasing records keeps the enchants, like the recipes
  A.DB.EraseRecords()
  eq((A.DB.Get().enchants or {})[13538] ~= nil, true, "erase keeps the enchants")
  Sv.SetTicked(5, true); eq(Sv.Ticked()[5], true, "tick saved"); Sv.SetTicked(5, false); eq(Sv.Ticked()[5], nil, "untick")
end
