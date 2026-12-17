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
  t4:Show("Mo"); t4:Money(0, 500); t4:Items(1, 0, { [8079] = 20 })
  r = t4:Complete(300)[1]
  eq(r.service, "conjure", "conjured water handed over"); eq(r.conjured[8079], 20, "...the item and its count kept")
  t4:Show("Mo"); t4:Money(0, 500); t4:Items(1, 0, { [8079] = 20 }); t4:Cast("portal", 305, 11416)
  r = t4:Complete(306)[1]
  eq(r.service, "portal", "a portal cast wins over the water"); eq(r.conjured, nil, "...and keeps no conjured items")
  eq(r.spell, 11416, "the portal's spell is kept")
  eq(O.CONJURED[8079], true, "Conjured Crystal Water is conjured"); eq(O.CONJURED[159], nil, "Refreshing Spring Water is not")
  eq(O.TradeService(nil, nil, { [5350] = 1 }), "conjure", "conjure service"); eq(O.TradeService(true, nil, { [5350] = 1 }), "enchant", "enchant first")
  -- water and food in one trade: both kept; a later empty reading (the window clears first) keeps them
  t4:Show("Mo"); t4:Money(0, 900); t4:Items(2, 0, { [8079] = 20, [8076] = 10 }); t4:Items(0, 0, nil)
  r = t4:Complete(400)[1]
  eq(r.conjured[8079], 20, "the water"); eq(r.conjured[8076], 10, "...and the food")
  -- the cast's details: a portal cast after the trade completed names the written record's spell
  local t5 = O.NewTradeTracker()
  t5:Show("Ann"); t5:Money(0, 700)
  local done5 = t5:Complete(500)
  t5:Cast("portal", 510, 11420)
  eq(done5[1].service, "portal", "portal after the trade"); eq(done5[1].spell, 11420, "...with its spell")
  -- a closed trade that completes later takes the tag back, spell included
  t5:Show("Ann"); t5:Money(0, 800)
  local early = t5:Complete(600)
  t5:Show("Ben"); t5:Money(0, 900); t5:Closed(605)
  t5:Cast("portal", 606, 11416)
  eq(early[1].spell, 11416, "the last completed trade is tagged meanwhile")
  local late = t5:Complete(607)
  eq(late[1].spell, 11416, "the closed trade that completed owns the portal"); eq(early[1].service, nil, "the earlier trade's tag is taken back")
  eq(early[1].spell, nil, "...and its spell")
  -- a lockbox in the partner's slot 7: kept only with a Pick Lock cast
  local t6 = O.NewTradeTracker()
  t6:Show("Rog"); t6:Money(0, 1500); t6:Lock(4636); t6:Cast("lockpick", 700, 1804)
  r = t6:Complete(701)[1]
  eq(r.service, "lockpick", "Pick Lock during the trade"); eq(r.item, 4636, "...the lockbox kept")
  eq(r.spell, nil, "a lockpick keeps no spell")
  t6:Show("Rog"); t6:Money(0, 1500); t6:Lock(4636)
  r = t6:Complete(800)[1]
  eq(r.service, nil, "a lockbox shown with no Pick Lock is no service"); eq(r.item, nil, "...and keeps no item")
  t6:Cast("lockpick", 810, 1804)
  eq(r.service, "lockpick", "Pick Lock after the trade tags it"); eq(r.item, 4636, "...with that trade's lockbox")
  -- the static tables
  for spell, item in pairs(O.CONJURE_SPELLS) do eq(O.CONJURED[item], true, "conjure spell " .. spell .. " makes a conjured item") end
  eq(O.CONJURE_SPELLS[28612], 22895, "Conjure Food rank 7 makes Cinnamon Rolls"); eq(O.CONJURED[22895], true, "...which are conjured")
  for i = 2, #O.LOCKBOXES do
    eq(O.LOCKBOXES[i][2] >= O.LOCKBOXES[i - 1][2], true, "lockbox skills never fall: " .. O.LOCKBOXES[i][1])
  end
  eq(O.PORTAL_IDS[11416], true, "Portal: Ironforge"); eq(O.SUMMON_ID, 698, "Ritual of Summoning"); eq(O.LOCKPICK_ID, 1804, "Pick Lock")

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

  -- ## What a character can offer (Recorder/Services.lua)
  fresh()
  local sdb, me = A.DB.Get(), A.Util.Char()
  local spSaved = { IsPlayerSpell, IsSpellKnown, GetNumSkillLines, GetSkillLineInfo }
  local known = { [10140] = true, [11416] = true, [1804] = true }
  local lines = { { "Weapon Skills", true }, { "Daggers", false, false, 150 }, { "Lockpicking", false, false, 140 } }
  IsPlayerSpell, IsSpellKnown = function(id) return known[id] == true end, nil
  GetNumSkillLines = function() return #lines end
  GetSkillLineInfo = function(i) local l = lines[i]; return l[1], l[2], l[3], l[4] end
  A.ServiceRecorder.Record()
  local got = 0
  for _ in pairs(sdb.serviceSpells[me]) do got = got + 1 end
  eq(got, 3, "exactly the known service spells"); eq(sdb.serviceSpells[me][11416], true, "...a portal among them")
  eq(sdb.lockpicking[me], 140, "Pick Lock known: the Lockpicking skill read")
  -- a burst of events reads once, after the delay
  local SR = A.ServiceRecorder
  local timerSaved, recordSaved, queued, reads = C_Timer, SR.Record, {}, 0
  C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
  SR.Record = function() reads = reads + 1; recordSaved() end
  local function runQueued() local q = queued; queued = {}; for _, fn in ipairs(q) do fn() end end
  known[11416] = nil
  A.Events.Dispatch("SPELLS_CHANGED"); A.Events.Dispatch("SKILL_LINES_CHANGED"); A.Events.Dispatch("LEARNED_SPELL_IN_TAB")
  eq(reads, 0, "nothing read before the delay"); eq(sdb.serviceSpells[me][11416], true, "...the old set stays")
  runQueued()
  eq(reads, 1, "a burst of spell and skill events reads once")
  eq(sdb.serviceSpells[me][11416], nil, "a spell no longer known drops out")
  A.Events.Dispatch("SKILL_LINES_CHANGED"); runQueued()
  eq(reads, 2, "the next burst reads again")
  C_Timer, SR.Record = timerSaved, recordSaved
  known[1804] = true; lines[3] = nil
  A.ServiceRecorder.Record()
  eq(sdb.lockpicking[me], 140, "no Lockpicking line (a collapsed header): the skill read before stays")
  known[1804] = nil
  A.ServiceRecorder.Record()
  eq(sdb.lockpicking[me], nil, "Pick Lock no longer known: the skill is dropped")
  known = {}
  A.ServiceRecorder.Record()
  eq(sdb.serviceSpells[me], nil, "no service spell: nothing kept for the character")
  IsPlayerSpell, IsSpellKnown, GetNumSkillLines, GetSkillLineInfo = unpack(spSaved, 1, 4)

  -- ## Pages (FAL-523): row keys, a summary per page, the pages a character offers, price lists and posts per page
  fresh()
  local pdb = A.DB.Get()
  pdb.gold = {}
  local spellSaved, cSpellSaved = GetSpellInfo, C_Spell
  local spellNames = { [10059] = "Portal: Stormwind", [11416] = "Portal: Ironforge", [11417] = "Portal: Orgrimmar",
    [698] = "Ritual of Summoning" }
  GetSpellInfo, C_Spell = function(id) return spellNames[id] end, nil
  local function tr(i, amount, f)
    local r = { id = "sv" .. i, t = NOW - i * 60, char = me, kind = "trade", amount = amount, source = "P" .. i }
    for k, v in pairs(f) do r[k] = v end
    table.insert(pdb.other, 1, r) -- oldest first
  end
  tr(1, 5000, { service = "portal", spell = 11416 })
  tr(2, 7000, { service = "portal", spell = 11416 })
  tr(3, 9000, { service = "portal" }) -- an older record: no spell
  tr(4, 2000, { service = "conjure", conjured = { [8079] = 20, [8076] = 10 } })
  tr(5, 1000, { service = "conjure", conjured = { [8079] = 5, [8076] = 5 } })
  tr(6, 3000, { service = "lockpick", item = 4636 })
  tr(7, 4000, { service = "summon" })
  tr(8, 6000, { service = "enchant", spell = 7418 })
  local ps = Sv.Summary(pdb, "all", nil, NOW, "portal")
  eq(ps.byService["portal:11416"].times, 2, "a portal counts under its spell"); eq(ps.byService["portal:11416"].label, "Portal: Ironforge", "...named by it")
  eq(ps.byService.portal.times, 1, "an older record counts under the bare key"); eq(ps.tips, 21000, "...and in the page's tips")
  eq(ps.byService["enchant:7418"], nil, "a page holds only its service")
  local cs = Sv.Summary(pdb, "all", nil, NOW, "conjure")
  eq(cs.byService["conjure:8079"].times, 1, "conjure: the item with the most units"); eq(cs.byService["conjure:8076"].times, 1, "...a tie takes the lower ID")
  local cfeed
  for _, f in ipairs(cs.feed) do if f.tip == 2000 then cfeed = f["for"] end end
  eq(cfeed and cfeed:find("x20", 1, true) ~= nil and cfeed:find("x10", 1, true) ~= nil, true, "the feed names every conjured item")
  eq(Sv.Summary(pdb, "all", nil, NOW, "lockpick").byService["lockpick:4636"].times, 1, "lockpick: under the lockbox")
  local ov = Sv.Summary(pdb, "all", nil, NOW, "overview")
  local pagesOn = 0
  for _ in pairs(ov.byService) do pagesOn = pagesOn + 1 end
  eq(pagesOn, 5, "Overview: one entry per page"); eq(ov.byService.portal.times, 3, "...every portal")
  eq(ov.byService.portal.label, Sv.PageLabel("portal"), "...named by the page"); eq(ov.tips, 37000, "...every tip")
  eq(Sv.Summary(pdb, "all", nil, NOW).byService["portal:11416"].times, 2, "no page: every service by its row key")

  -- the pages a character offers: by class, by known spells, by tips on record
  local function pages(char) return table.concat(Sv.Pages(pdb, char, NOW), ",") end
  eq(pages("Nobody-Realm"), "overview", "a character with nothing: Overview only")
  pdb.classes = { ["Mage-Realm"] = "MAGE", ["Lock-Realm"] = "WARLOCK", ["War-Realm"] = "WARRIOR" }
  eq(pages("Mage-Realm"), "overview,conjure,portal", "a mage: water and food, portals")
  eq(pages("Lock-Realm"), "overview,summon", "a warlock: summons"); eq(pages("War-Realm"), "overview", "a warrior: none")
  pdb.serviceSpells = { ["Rogue-Realm"] = { [1804] = true } }
  eq(pages("Rogue-Realm"), "overview,lockpick", "no class read: the known spells")
  eq(pages(me), "overview,enchant,conjure,portal,summon,lockpick", "tips on record keep every page")
  eq(pages(nil), "overview,enchant,conjure,portal,summon,lockpick", "All characters: any of yours")

  -- price lists per page
  pdb.serviceSpells = { [me] = { [10140] = true, [10145] = true, [10144] = true, [11416] = true, [11417] = true,
    [698] = true, [1804] = true } }
  pdb.lockpicking = { [me] = 140 }
  local rune = function(id) return id == 17032 and 1000 or nil end
  local function rowsBy(page, priceOf)
    local out, list = {}, Sv.PriceList(pdb, me, priceOf or rune, NOW, page)
    for _, r in ipairs(list) do out[r.key] = r end
    return out, list
  end
  local pr, plist = rowsBy("portal")
  eq(#plist, 2, "Portals: each portal known"); eq(pr["portal:11416"].mats, 1000, "...the Rune of Portals")
  eq(pr["portal:11416"].tip, 6000, "...your average tip, old records left out"); eq(pr["portal:11416"].charge, 7000, "...the charge")
  eq(pr["portal:11417"].tip, nil, "a portal never sold: no tip"); eq(pr["portal:11417"].charge, 1000, "...the rune alone")
  eq(rowsBy("portal", function() return nil end)["portal:11416"].charge, nil, "no rune price: no charge")
  local cr, clist = rowsBy("conjure")
  eq(#clist, 3, "Water & Food: an item per known spell"); eq(cr["conjure:8079"].mats, 0, "...no materials")
  eq(cr["conjure:8079"].tip, 2000, "...the average tip of its trades")
  local sr = rowsBy("summon")
  eq(sr.summon and sr.summon.tip, 4000, "Summons: one row with the summon tips")
  local lr, llist = rowsBy("lockpick")
  eq(#llist, 4, "Lockboxes: those the skill opens"); eq(llist[4].key, "lockpick:4636", "...by skill")
  eq(lr["lockpick:4636"].tip, 3000, "...the lockbox's average tip")
  pdb.lockpicking = {}
  eq(#Sv.PriceList(pdb, me, rune, NOW, "lockpick"), #O.LOCKBOXES, "skill not read: every lockbox")
  eq(#Sv.PriceList(pdb, "Other-Realm", rune, NOW, "portal"), 0, "another character knows no portal")
  -- the average as a price to post: to the silver
  table.insert(pdb.other, { id = "svr1", t = NOW - 30, char = me, kind = "trade", amount = 14567, source = "R1",
    service = "portal", spell = 11417 })
  eq(rowsBy("portal")["portal:11417"].tip, 14600, "an average of 1g 45s 67c suggests 1g 46s")
  table.insert(pdb.other, { id = "svr2", t = NOW - 20, char = me, kind = "trade", amount = 30, source = "R2",
    service = "lockpick", item = llist[1].key:match("%d+") + 0 })
  local _, llist2 = rowsBy("lockpick")
  eq(Sv.Summary(pdb, "all", nil, NOW, "lockpick").byService[llist2[1].key].tips, 30, "a 30c tip on the first lockbox")
  eq(llist2[1].tip, nil, "an average under 50c: no tip"); eq(llist2[1].charge, 0, "...a charge of 0")
  Sv.SetTicked(llist2[1].key, true)
  local none, noneWhy = Sv.PostText(llist2, Sv.Ticked(), nil, "lockpick")
  eq(none, nil, "a ticked row with no materials and no tip posts nothing, never 0c")
  eq(noneWhy, A.L["Tick a row with a price to post."], "...and says why")
  Sv.SetTicked(llist2[1].key, nil)

  -- tips and ticks by row key; enchants keep their spell ID
  Sv.SetTip("portal:11416", 500)
  eq(rowsBy("portal")["portal:11416"].charge, 1500, "your tip on a portal")
  Sv.SetTip(7418, 300); eq(pdb.settings.serviceTips[7418], 300, "an enchant's tip keeps its number key")
  Sv.SetTicked("portal:11416", true); Sv.SetTicked(7418, true)
  local _, plist2 = rowsBy("portal")
  eq(Sv.PostText(plist2, Sv.Ticked(), nil, "portal"), "Portals: Ironforge 15s", "Portals: the place, only the portal ticked")
  local text2, why2 = Sv.PostText(plist2, {}, nil, "portal")
  eq(text2, nil, "nothing ticked: no text"); eq(why2, A.L["Tick a row with a price to post."], "...and why")
  Sv.SetTicked("conjure:8079", true)
  local _, clist2 = rowsBy("conjure")
  eq(Sv.PostText(clist2, Sv.Ticked(), nil, "conjure"):sub(1, #A.L["Water & Food: "]), A.L["Water & Food: "], "a page's prefix")

  -- ## Tip modes (FAL-620): Average, Gold, Free, Their choice
  local K, K2, KC = "portal:11416", "portal:11417", "conjure:8079"
  local st = pdb.settings
  eq(Sv.TipMode(K), "gold", "a saved amount with no mode is Gold (what the box did before modes)")
  eq(Sv.TipMode(K2), "avg", "no amount, no mode: Average"); eq(rowsBy("portal")[K2].mode, "avg", "...on the row")
  Sv.SetTipMode(K, "free")
  local fr = rowsBy("portal")[K]
  eq(fr.mode, "free", "Free row"); eq(fr.tip, nil, "Free: no tip"); eq(fr.charge, 1000, "Free: the charge is the mats")
  eq(st.serviceTips[K], 500, "Free keeps the Gold amount to return to")
  Sv.SetTipMode(K, "any")
  fr = rowsBy("portal")[K]
  eq(fr.mode, "any", "Their choice row"); eq(fr.tip, nil, "Their choice: no tip"); eq(fr.charge, 1000, "...the charge is the mats")
  Sv.SetTipMode(K, "gold"); eq(rowsBy("portal")[K].tip, 500, "back to Gold: the amount is back")
  eq(rowsBy("portal")[K].charge, 1500, "...in the charge")
  Sv.SetTipMode(K, "free"); Sv.SetTip(K, 700)
  eq(Sv.TipMode(K), "gold", "typing an amount on a Free row makes it Gold"); eq(rowsBy("portal")[K].charge, 1700, "...and charges it")
  Sv.SetTipMode(K, "avg")
  eq(st.serviceTips[K], nil, "Average clears the amount"); eq(st.serviceTipMode[K], nil, "...and the mode")
  fr = rowsBy("portal")[K]
  eq(fr.mode, "avg", "Average row"); eq(fr.tip, 6000, "...your average tip again"); eq(fr.charge, 7000, "...charged")
  Sv.SetTipMode(K2, "gold")
  fr = rowsBy("portal")[K2]
  eq(fr.mode, "gold", "Gold with no amount typed yet"); eq(fr.tip, nil, "...no tip"); eq(fr.charge, 1000, "...charges the mats")
  Sv.SetTipMode(K2, "avg")
  Sv.SetTipMode(KC, "free")
  fr = rowsBy("conjure")[KC]
  eq(fr.tip, nil, "Free ignores the average of a row"); eq(fr.charge, 0, "a row without mats: free is 0")
  Sv.SetTipMode(KC, "avg")
  eq(rowsBy("portal", function() return nil end)[K2].charge, nil, "no price known: no charge, whatever the mode")
  Sv.SetTipMode(K, "free")
  eq(rowsBy("portal", function() return nil end)[K].charge, nil, "...also on a Free row")
  Sv.SetTipMode(K, "avg")

  -- the placeholder examples: the same row always gets the same one, rows differ
  local seen, count = {}, 0
  for i = 1, 40 do
    local ex = Sv.TipExample("portal:" .. i)
    eq(ex, Sv.TipExample("portal:" .. i), "an example is stable per row")
    if not seen[ex] then seen[ex], count = true, count + 1 end
  end
  eq(count, #Sv.TIP_EXAMPLES, "every example is used across rows"); eq(Sv.TipExample(7443), Sv.TipExample("7443"), "an enchant's number key and its text agree")
  for ex in pairs(seen) do eq(Sv.Money(A.Cost.ParseMoney(ex)) ~= nil, true, "an example is an amount the box reads: " .. ex) end

  -- the post per mode (rows as the price list builds them)
  local function row(key, name, charge, mode) return { key = key, name = name, charge = charge, mode = mode or "avg" } end
  local mrows = { row("a", "Crusader", 1200000, "free"), row("b", "Portal", 0, "free"), row("c", "Summon", nil, "free"),
    row("d", "Fiery", 1200000, "any"), row("e", "Water", 0, "any"), row("f", "Plain", 0, "avg"), row("g", "Gold", 15000, "gold") }
  local all = { a = true, b = true, c = true, d = true, e = true, f = true, g = true }
  eq(Sv.PostText(mrows, { a = true }, nil, "enchant"), "Enchants: Crusader 120g (mats only)", "Free with mats says mats only")
  eq(Sv.PostText(mrows, { b = true }, nil, "enchant"), "Enchants: Portal free", "Free with no mats says free, not skipped")
  eq(Sv.PostText(mrows, { c = true }, nil, "enchant"), nil, "Free with unknown mats posts nothing")
  eq(Sv.PostText(mrows, { d = true }, nil, "enchant"), "Enchants: Fiery 120g + tips welcome", "Their choice with mats")
  eq(Sv.PostText(mrows, { e = true }, nil, "enchant"), "Enchants: Water tips welcome", "Their choice with no mats")
  eq(Sv.PostText(mrows, { f = true }, nil, "enchant"), nil, "Average with a charge of 0 is still skipped")
  eq(Sv.PostText(mrows, { g = true }, nil, "enchant"), "Enchants: Gold 1g 50s", "Gold as before")
  eq(Sv.PostText(mrows, all, nil, "enchant"),
    "Enchants: Crusader 120g (mats only), Portal free, Fiery 120g + tips welcome, Water tips welcome, Gold 1g 50s", "modes mix in list order")
  -- the cut keeps whole entries, whatever the mode
  local many, mt = {}, {}
  for i = 1, 30 do many[i] = row(i, "Enchant Number " .. i, 12345, i % 2 == 0 and "any" or "free"); mt[i] = true end
  local mtext, _, minfo = Sv.PostText(many, mt, nil, "enchant")
  eq(#mtext <= 255, true, "a long list of Free and Their choice rows fits 255 bytes")
  eq(mtext:sub(-#"1g 23s 45c (mats only)") == "1g 23s 45c (mats only)" or mtext:sub(-#"+ tips welcome") == "+ tips welcome", true, "cut on a whole entry")
  eq(minfo.entries, 30, "the info counts every row"); eq(minfo.shown + minfo.cut, 30, "...shown and cut add up"); eq(minfo.cut > 0, true, "...some cut")
  eq(minfo.bytes, #mtext, "...and the bytes are the message's")

  -- ## The message template (per page, plain text, {list} where the rows go)
  local trows, tt1 = { row(2, "Enchant Number 2", 12345), row(3, "Enchant Number 3", 5000) }, { [2] = true }
  eq(Sv.Template("enchant"), "Enchants: {list}", "the default is the page's prefix and the list")
  eq(Sv.DefaultTemplate("portal"), A.L["Portals: "] .. "{list}", "...in the game's language")
  eq(Sv.CanPost("enchant"), true, "a posting page"); eq(Sv.CanPost("overview"), false, "Overview posts nothing")
  eq(Sv.CanPost("disenchanting"), false, "...nor Disenchanting")
  eq(Sv.SetTemplate("enchant", "WTS enchants, whisper me: {list}"), "WTS enchants, whisper me: {list}", "a wording is saved")
  eq(Sv.PostText(trows, tt1, nil, "enchant"), "WTS enchants, whisper me: Enchant Number 2 1g 23s 45c", "{list} is the ticked rows")
  eq(Sv.PostText(trows, tt1, nil, "portal"), "Portals: Enchant Number 2 1g 23s 45c", "another page keeps its own wording")
  eq(Sv.PostText(trows, { [2] = true, [3] = true }, nil, "enchant"),
    "WTS enchants, whisper me: Enchant Number 2 1g 23s 45c, Enchant Number 3 50s", "...with every ticked row")
  Sv.SetTemplate("enchant", "{list} - thanks!")
  eq(Sv.PostText(trows, tt1, nil, "enchant"), "Enchant Number 2 1g 23s 45c - thanks!", "text after {list}")
  Sv.SetTemplate("enchant", "Hello, I enchant:")
  eq(Sv.PostText(trows, tt1, nil, "enchant"), "Hello, I enchant: Enchant Number 2 1g 23s 45c", "no {list}: the rows end the message")
  Sv.SetTemplate("enchant", "A {list} B {list} C")
  eq(Sv.PostText(trows, tt1, nil, "enchant"), "A Enchant Number 2 1g 23s 45c B  C", "only the first {list} counts")
  -- plain text, one line
  eq(Sv.CleanTemplate("|cffff0000Red|r |Hitem:1|h[x]|h {list}"), "cffff0000Redr Hitem:1h[x]h {list}", "escapes lose their pipes")
  eq(Sv.CleanTemplate("one\ntwo\r\nthree\tfour"), "one two three four", "one line")
  eq(Sv.CleanTemplate("  padded  "), "padded", "trimmed")
  eq(Sv.SetTemplate("enchant", "|cffff0000Sale|r {list}"), "cffff0000Saler {list}", "a saved wording is the cleaned one")
  eq(st.servicePostTemplate.enchant:find("|", 1, true), nil, "...with no pipe in storage")
  eq(Sv.PostText(trows, tt1, nil, "enchant"):find("|", 1, true), nil, "...nor in the message")
  -- default or empty: nothing is stored, the default is used
  eq(Sv.SetTemplate("enchant", "Enchants: {list}"), "Enchants: {list}", "the default typed in")
  eq(st.servicePostTemplate.enchant, nil, "...stores nothing")
  Sv.SetTemplate("enchant", "Mine {list}"); eq(Sv.Template("enchant"), "Mine {list}", "a saved wording is the page's")
  eq(Sv.SetTemplate("enchant", ""), "Enchants: {list}", "empty goes back to the default"); eq(st.servicePostTemplate.enchant, nil, "...and clears it")
  Sv.SetTemplate("enchant", "   "); eq(Sv.Template("enchant"), "Enchants: {list}", "blanks are empty")
  -- the cap: a long wording is cut to MAX_TEMPLATE bytes, on a character boundary
  eq(#Sv.CleanTemplate(("x"):rep(300)), Sv.MAX_TEMPLATE, "a long wording is capped")
  local accents = Sv.CleanTemplate(("é"):rep(100))
  eq(#accents <= Sv.MAX_TEMPLATE and #accents % 2 == 0, true, "...never through a two-byte character")
  -- Cyrillic and CJK wording cut at the byte limit, on a whole character (the wording box limits bytes the same way)
  local ru = Sv.CleanTemplate(("ж"):rep(80))
  eq(ru, ("ж"):rep(Sv.MAX_TEMPLATE / 2), "a Cyrillic wording keeps as many whole characters as fit the limit")
  eq(Sv.CleanTemplate(("字"):rep(50)), ("字"):rep(math.floor(Sv.MAX_TEMPLATE / 3)), "a CJK wording keeps whole three-byte characters")
  eq(Sv.CleanTemplate("a" .. ("字"):rep(50)), "a" .. ("字"):rep(39), "...one that starts off the boundary is cut before the broken character, never through it")
  -- the cut counts the wording: a long wording leaves room for fewer rows, still whole entries
  Sv.SetTemplate("enchant", ("W"):rep(100) .. " {list} " .. ("Z"):rep(10))
  local ltext, _, linfo = Sv.PostText(list, tick, nil, "enchant")
  eq(#ltext <= 255, true, "a long wording and the rows fit 255 bytes"); eq(ltext:sub(1, 100), ("W"):rep(100), "...the wording stays whole")
  eq(ltext:sub(-10), ("Z"):rep(10), "...its end too"); eq(linfo.cut > 0, true, "...rows are left out")
  eq(linfo.bytes, #ltext, "...the bytes are the message's")
  eq(ltext:find("1g 23s 45c " .. ("Z"):rep(10), 1, true) ~= nil, true, "...cut on a whole entry")
  local shortMax = Sv.PostText(trows, tt1, 30, "enchant")
  eq(shortMax, nil, "a wording that leaves no room for the first row posts nothing")
  Sv.SetTemplate("enchant", "")
  st.serviceTipMode, st.servicePostTemplate = nil, nil
  GetSpellInfo, C_Spell = spellSaved, cSpellSaved
end
