-- Tests for Source/Import/Profiteer.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
-- Synthetic data only; the shape is Forever Profiteer's ForeverProfiteerDB.ledger.
return function(A, eq, fresh, NOW)
  local P = A.ProfiteerImport
  local C = "Hero Smith-CAMWOWUS2Realm8PvP"
  local ME = "Hero Smith-PvP"
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
  local function ledger()
    return {
      chars = { [C] = { faction = "Horde", level = 30 } },
      tx = {
        -- linen posted at the faction AH, then sold: mail = 1000 gross - 50 cut + 60 deposit back
        { type = "deposit", t = NOW - 5000, char = C, amount = 60, itemID = 2589, name = "Linen Cloth", qty = 20, hours = 24, ah = "f" },
        { type = "sale", t = NOW - 3000, char = C, amount = 1010, itemID = 2589, name = "Linen Cloth", qty = 20, refund = 60,
          note = "AH cut 0g 0s 50c", ah = "f", other = "Buyer" },
        -- wool posted at Blackwater, expired
        { type = "deposit", t = NOW - 4900, char = C, amount = 40, itemID = 2592, name = "Wool Cloth", qty = 10, hours = 8, ah = "bw" },
        { type = "expired", t = NOW - 1000, char = C, amount = 0, itemID = 2592, name = "Wool Cloth", qty = 10, ah = "bw" },
        -- a sale with no cut noted and no AH: keeps no AH
        { type = "sale", t = NOW - 500, char = C, amount = 300, itemID = 999, name = "Thing", qty = 1 },
        -- a commodity bought at two prices; one bought from its mail alone (no price)
        { type = "buy", t = NOW - 2000, char = C, amount = 860, itemID = 2589, name = "Linen Cloth", qty = 8,
          tiers = { { 100, 5 }, { 120, 3 } }, other = "Seller" },
        { type = "buy", t = NOW - 1900, char = C, amount = 20, itemID = 2589, name = "Linen Cloth", qty = 20, note = "price not in the mail" },
        -- other gold
        { type = "vsale", t = NOW - 1800, char = C, amount = 55, itemID = 4306, name = "Silk Cloth", qty = 2 },
        { type = "repair", t = NOW - 1790, char = C, amount = 120 },
        { type = "mailin", t = NOW - 1780, char = C, amount = 1000, other = "Alt" },
        { type = "mailout", t = NOW - 1770, char = C, amount = 30, other = "Alt" },
        { type = "mailout", t = NOW - 1760, char = C, amount = 5000, other = "Alt" },
        { type = "quest", t = NOW - 1750, char = C, amount = 200, note = "A Quest" },
        { type = "loot", t = NOW - 1400, char = C, amount = 77, n = 3 },
        { type = "flight", t = NOW - 1300, char = C, amount = 50 },
        { type = "train", t = NOW - 1200, char = C, amount = 100 },
        { type = "otherin", t = NOW - 1100, char = C, amount = 10, note = "trade" },
        -- unusable: a deposit from before Profiteer 0.5.5 (no count), an unknown type, a character with no name
        { type = "deposit", t = NOW - 900, char = C, amount = 10 },
        { type = "bogus", t = NOW - 800, char = C, amount = 5 },
        { type = "repair", t = NOW - 700, char = "?-?", amount = 5 },
      },
    }
  end
  local function find(list, pred) for _, r in ipairs(list) do if pred(r) then return r end end end
  local function other(plan, kind, amount) return find(plan.other, function(r) return r.kind == kind and r.amount == amount end) end

  -- character keys: Profiteer's game realm -> our ruleset
  eq(P.Char(C), ME, "pf char PvP realm")
  eq(P.Char("Hero Smith-CAMWOWUS2Realm3RPPvP"), "Hero Smith-RPPvP", "pf char RPPvP realm")
  eq(P.Char("Hero Smith-CAMWOWUS2Realm1PvE"), "Hero Smith-Normal", "pf char PvE realm is Normal")
  eq(P.Char("Hero-PvP"), "Hero-PvP", "pf char plain ruleset")
  eq(P.Char("Hero Smith-?"), "Hero Smith-" .. (A.Util.KnownRuleset() or "Unknown"), "pf char unknown realm")
  eq(P.Char("?-?"), nil, "pf char no name")
  eq(P.Cut("AH cut 1g 2s 3c"), 10203, "pf cut parse"); eq(P.Cut("AH cut 5c"), 5, "pf cut copper"); eq(P.Cut("trade"), nil, "pf cut none")

  -- availability
  fresh()
  ForeverProfiteerDB = nil
  eq((P.Available()), false, "pf unavailable without Profiteer")
  ForeverProfiteerDB = { ledger = ledger() }
  eq((P.Available()), true, "pf available")
  eq(A.Setup.HistorySource(), "profiteer", "pf setup offers Profiteer without Journalator")
  local st = A.Setup.NewState(); A.Setup.ImportDefaults(st)
  eq(st.imports.profiteer, true, "pf setup switch on by default")
  ForeverProfiteerDB = nil
  eq(A.Setup.HistorySource(), "journalator", "pf setup history tile is Journalator without Profiteer")

  -- mapping
  fresh()
  local plan = P.Map(ledger())
  local s = plan.stats
  eq(s.postings, 2, "pf postings"); eq(s.sales, 2, "pf sales"); eq(s.purchases, 2, "pf purchases (two tiers)")
  eq(s.failures, 1, "pf failures"); eq(s.invalid, 4, "pf unusable (no-price buy, no-count deposit, bogus, no name)")
  eq(s.dup, 0, "pf no dup"); eq(s.native, 0, "pf no native")
  local sale = find(plan.sales, function(r) return r.itemID == 2589 end)
  eq(sale.gross, 1000, "pf sale gross"); eq(sale.cut, 50, "pf sale cut"); eq(sale.depositBack, 60, "pf sale deposit back")
  eq(sale.buyer, "Buyer", "pf sale buyer"); eq(sale.ah, "faction", "pf sale AH from Profiteer")
  eq(sale.char, ME, "pf sale char"); eq(sale.house, "PvP-Horde", "pf sale house"); eq(sale.src, "profiteer", "pf src")
  eq(sale._post ~= nil and sale._post.itemID, 2589, "pf sale paired to its posting")
  eq(sale._post.state, "sold", "pf posting sold"); eq(sale._post.deposit, 60, "pf posting deposit")
  eq(sale._post.duration, 3, "pf posting duration"); eq(sale._post.ah, "faction", "pf posting AH")
  local plain = find(plan.sales, function(r) return r.itemID == 999 end)
  eq(plain.ah, nil, "pf sale with no cut keeps no AH"); eq(plain.gross, 300, "pf sale with no cut gross")
  local fail = plan.failures[1]
  eq(fail.kind, "expired", "pf failure kind"); eq(fail.ah, "blackwater", "pf failure AH")
  eq(fail._post ~= nil and fail._post.state, "expired", "pf posting expired")
  local b1 = find(plan.purchases, function(r) return r.qty == 5 end)
  local b2 = find(plan.purchases, function(r) return r.qty == 3 end)
  eq(b1.price, 500, "pf tier 1 price"); eq(b1.unit, 100, "pf tier 1 unit"); eq(b1.seller, "Seller", "pf buy seller")
  eq(b2.price, 360, "pf tier 2 price"); eq(b2.unit, 120, "pf tier 2 unit")
  eq(b1.key ~= b2.key, true, "pf tiers keep distinct keys")
  local v = other(plan, "vendor", 55)
  eq(v.source, A.Other.ItemSource("Silk Cloth", 2), "pf vendor source"); eq(v.itemID, 4306, "pf vendor item"); eq(v.itemCount, 2, "pf vendor count")
  eq(other(plan, "repair", -120).source, "Repair", "pf repair")
  eq(other(plan, "mail", 1000).source, "Alt", "pf mail in")
  eq(other(plan, "mail", -30).source, "Postage to Alt", "pf postage")
  eq(other(plan, "mail", -5000).source, "To Alt", "pf mail out")
  eq(other(plan, "quest", 200).source, "A Quest", "pf quest")
  eq(other(plan, "loot", 77).source, "Loot", "pf loot")
  eq(other(plan, "taxi", -50).source, "Flight", "pf flight")
  eq(other(plan, "trainer", -100).source, "Training", "pf training")
  eq(other(plan, "other", 10).source, "Unattributed", "pf other in")
  eq(#plan.other, 10, "pf other count")
  eq(count(AHLEDGER_DB.postings) + #AHLEDGER_DB.sales + #AHLEDGER_DB.other, 0, "pf map writes nothing")

  -- import, re-import, a grown ledger, undo
  fresh()
  local said = {}
  local oldPrint = A.Print
  A.Print = function(m) said[#said + 1] = m end
  local got
  P.Import(ledger(), function(stats) got = stats end)
  eq(got and got.sales, 2, "pf import done callback")
  eq(#AHLEDGER_DB.sales, 2, "pf sales stored"); eq(#AHLEDGER_DB.purchases, 2, "pf purchases stored")
  eq(#AHLEDGER_DB.failures, 1, "pf failures stored"); eq(count(AHLEDGER_DB.postings), 2, "pf postings stored")
  eq(#AHLEDGER_DB.other, 10, "pf other stored")
  local stored = find(AHLEDGER_DB.sales, function(r) return r.itemID == 2589 end)
  eq(AHLEDGER_DB.postings[stored.postingId] ~= nil, true, "pf stored sale links its posting")
  eq(said[#said], "Forever Profiteer import done: 2 sales, 2 purchases, 2 postings, 1 failures, 10 other gold added. Skipped 0 already imported, 0 already recorded, 4 unusable.", "pf summary")
  eq(AHLEDGER_DB.imports[1].source, "profiteer", "pf logged")
  eq(A.ImportLog.Describe(A.ImportLog.Last(AHLEDGER_DB)):find("Forever Profiteer", 1, true) ~= nil, true, "pf log label")
  P.Import(ledger())
  eq(#AHLEDGER_DB.sales + #AHLEDGER_DB.purchases + #AHLEDGER_DB.failures + #AHLEDGER_DB.other, 15, "pf re-import adds nothing")
  eq(count(AHLEDGER_DB.postings), 2, "pf re-import adds no posting")
  eq(said[#said], "Forever Profiteer import done: 0 sales, 0 purchases, 0 postings, 0 failures, 0 other gold added. Skipped 17 already imported, 0 already recorded, 4 unusable.", "pf re-import summary")
  eq(#AHLEDGER_DB.imports, 1, "pf re-import logs nothing")
  local grown = ledger()
  table.insert(grown.tx, { type = "quest", t = NOW - 10, char = C, amount = 300, note = "Later" })
  P.Import(grown)
  eq(#AHLEDGER_DB.other, 11, "pf grown ledger adds only the new entry")
  A.Print = oldPrint
  A.ImportLog.Undo(AHLEDGER_DB)
  A.ImportLog.Undo(AHLEDGER_DB)
  eq(#AHLEDGER_DB.sales + #AHLEDGER_DB.purchases + #AHLEDGER_DB.failures + #AHLEDGER_DB.other, 0, "pf undo removes everything")
  eq(count(AHLEDGER_DB.postings), 0, "pf undo removes postings"); eq(count(AHLEDGER_DB.importedKeys), 0, "pf undo forgets keys")

  -- what we recorded ourselves is not imported again
  fresh()
  A.Match.RecordSale({ itemName = "Linen Cloth", itemID = 2589, qty = 20, gross = 1000, cut = 50, depositBack = 60, t = NOW - 3010 })
  local function own(r) r.char = ME; table.insert(AHLEDGER_DB.other, r) end
  own({ t = NOW - 1785, kind = "repair", amount = -120, source = "Repair" })
  own({ t = NOW - 1500, kind = "loot", amount = 5, source = "Loot" }) -- inside Profiteer's folded loot entry
  local p2 = P.Map(ledger())
  eq(p2.stats.sales, 1, "pf native sale skipped"); eq(p2.stats.native, 3, "pf native sale, repair and folded loot")
  eq(other(p2, "repair", -120), nil, "pf native repair skipped"); eq(other(p2, "loot", 77), nil, "pf folded loot skipped")

  -- a Journalator import afterwards does not count Profiteer's sale and quest again
  fresh()
  P.Import(ledger())
  local jsrc = { character = "Hero Smith", realm = "PvP", faction = "Horde" }
  local jp = A.JImport.Map({ { id = "Logs-1", logs = {
    Invoices = { { invoiceType = "seller", itemName = "Linen Cloth", count = 20, value = 1000, deposit = 60, consignment = 50,
      time = NOW - 3000, source = jsrc, playerName = "Buyer" } },
    Questing = { { questName = "A Quest", rewardMoney = 200, time = NOW - 1750, source = jsrc } },
  } } })
  eq(jp.stats.sales, 0, "pf journalator after: sale already imported"); eq(jp.stats.other.quest, 0, "pf journalator after: quest already imported")
  eq(jp.stats.native, 2, "pf journalator after: both claimed")

  -- a new sale like one imported before (same item, count, gold, weeks apart) is added, not taken for the old one
  fresh()
  local first = { chars = {}, tx = { { type = "sale", t = NOW - 86400 * 10, char = C, amount = 1010, itemID = 2589,
    name = "Linen Cloth", qty = 20, refund = 60, note = "AH cut 0g 0s 50c" },
    { type = "quest", t = NOW - 86400 * 10, char = C, amount = 200 } } }
  P.Import(first)
  local again = { chars = {}, tx = { first.tx[1], first.tx[2],
    { type = "sale", t = NOW - 100, char = C, amount = 1010, itemID = 2589, name = "Linen Cloth", qty = 20, refund = 60,
      note = "AH cut 0g 0s 50c" },
    { type = "quest", t = NOW - 100, char = C, amount = 200 } } }
  local pa = P.Map(again)
  eq(pa.stats.sales, 1, "pf identical later sale added"); eq(pa.stats.other.quest, 1, "pf identical later quest added")
  eq(pa.stats.native, 0, "pf earlier Profiteer records claim nothing"); eq(pa.stats.dup, 2, "pf earlier ones skipped by key")

  -- fields of the wrong type are unusable entries, not a failed import
  fresh()
  local okBad, bad = pcall(P.Map, { tx = { { type = "repair", t = NOW, char = C },
    { type = "quest", t = NOW, char = C, amount = 5, name = { "x" }, qty = {}, itemID = true },
    { type = "sale", t = NOW, char = C, itemID = 2589, name = "Linen Cloth", qty = 1 },
    { type = "buy", t = NOW, char = C, itemID = 2589, name = "Linen Cloth", qty = 1 } } })
  eq(okBad, true, "pf wrongly typed fields do not throw")
  eq(okBad and bad.stats.invalid, 3, "pf repair, sale and buy with no amount are unusable")
  eq(okBad and bad.stats.other.quest, 1, "pf odd fields keep the quest")

  -- Profiteer 0.9.0 sync: an entry from another computer keeps only t, type, char, item, qty, amount, refund and name,
  -- plus synced = true and own = true for gold between your own characters (no AH, cut note, hours or other side)
  fresh()
  local function synced()
    return { chars = { [C] = { faction = "Horde" } }, tx = {
      { type = "deposit", t = NOW - 5000, char = C, amount = 60, itemID = 2589, name = "Linen Cloth", qty = 20, synced = true },
      { type = "sale", t = NOW - 3000, char = C, amount = 1010, itemID = 2589, name = "Linen Cloth", qty = 20, refund = 60,
        synced = true },
      { type = "mailin", t = NOW - 2000, char = C, amount = 5000, own = true, synced = true },
      { type = "mailout", t = NOW - 1990, char = C, amount = 7000, own = true, synced = true },
      { type = "mailout", t = NOW - 1980, char = C, amount = 30, own = true, synced = true },
      { type = "mailin", t = NOW - 1970, char = C, amount = 400, synced = true },
    } }
  end
  local okS, ps = pcall(P.Map, synced())
  eq(okS, true, "pf synced entries map without errors")
  local ss, sp = okS and ps.sales[1] or {}, okS and ps.postings[1] or {}
  local wantGross = math.floor(950 / (1 - A.Util.Cut("faction")) + 0.5)
  eq(ss.gross, wantGross, "pf synced sale gross from the learned cut")
  eq(ss.cut, wantGross - 950, "pf synced sale cut from the learned cut"); eq((ss.cut or 0) > 0, true, "pf synced sale cut not 0")
  eq(ss.depositBack, 60, "pf synced sale deposit back"); eq(ss.ah, nil, "pf synced sale AH unknown")
  eq(sp.deposit, 60, "pf synced deposit"); eq(sp.duration, nil, "pf synced deposit has no duration")
  eq(sp.ah, nil, "pf synced deposit AH not read from an estimated cut")
  eq(ss._post == sp and sp.state, "sold", "pf synced sale paired to its deposit")
  local tin, tout = okS and other(ps, "transfer", 5000), okS and other(ps, "transfer", -7000)
  eq(tin and A.Other.Kind(tin), "transfer", "pf own mail in is a transfer")
  eq(tout and A.Other.Kind(tout), "transfer", "pf own mail out is a transfer")
  -- the transfer's "To Unknown" reads in the player's language, as a mail's does
  local L = A.L
  local toWas, unknownWas = rawget(L, "To %s"), rawget(L, "Unknown")
  rawset(L, "To %s", "A %s"); rawset(L, "Unknown", "Desconocido")
  eq(tout and A.Other.SourceText(tout.source, tout.kind), "A Desconocido", "pf transfer source text translated")
  rawset(L, "To %s", toWas); rawset(L, "Unknown", unknownWas)
  eq(okS and other(ps, "mail", -30) and other(ps, "mail", -30).source, "Postage to Unknown", "pf own postage stays postage")
  eq(okS and other(ps, "mail", 400) and other(ps, "mail", 400).source, "Unknown", "pf synced mail from someone else stays mail")
  -- our own record of that mail claims the synced transfer
  fresh()
  table.insert(AHLEDGER_DB.other, { t = NOW - 2002, char = ME, kind = "mail", amount = 5000, source = "Alt" })
  local pc = P.Map(synced())
  eq(other(pc, "transfer", 5000), nil, "pf recorded mail claims the synced transfer"); eq(pc.stats.native, 1, "pf transfer claim counted")

  -- Profiteer rewrites an entry after logging it (a purchase settled at what left, a stack part joined, a group of
  -- non-stacking auctions cut to one, more loot folded in): importing again adds nothing
  fresh()
  local function live()
    return { chars = {}, tx = {
      { type = "buy", t = NOW - 3000, char = C, amount = 860, itemID = 2589, name = "Linen Cloth", qty = 8,
        tiers = { { 100, 5 }, { 120, 3 } }, await = 8 },
      { type = "buy", t = NOW - 2000, char = C, amount = 300, itemID = 2592, name = "Wool Cloth", qty = 5, await = 5 },
      { type = "buy", t = NOW - 1500, char = C, amount = 4500, itemID = 4500, name = "Traveler's Backpack", qty = 15, await = 15 },
      { type = "loot", t = NOW - 600, char = C, amount = 40, n = 2 },
    } }
  end
  P.Import(live())
  eq(#AHLEDGER_DB.purchases, 4, "pf live purchases imported")
  eq(#AHLEDGER_DB.other, 0, "pf loot Profiteer can still fold into waits")
  local l2 = live()
  l2.tx[1].amount, l2.tx[1].tiers = 850, nil
  l2.tx[2].qty, l2.tx[2].await, l2.tx[2].amount = 7, 7, 420
  l2.tx[3].qty, l2.tx[3].await, l2.tx[3].amount = 1, 1, 300
  l2.tx[4].amount, l2.tx[4].n, l2.tx[4].t = 90, 5, NOW - 100
  local pr = P.Map(l2)
  eq(pr.stats.purchases, 0, "pf rewritten purchases not imported again"); eq(pr.stats.dup, 3, "pf rewritten purchases known")
  eq(#pr.other, 0, "pf growing loot still waits")
  local realTime = time
  time = function() return NOW + 1000 end
  P.Import(l2)
  eq(#AHLEDGER_DB.other, 1, "pf loot imported once it can no longer grow"); eq(AHLEDGER_DB.other[1].amount, 90, "pf loot whole")
  local pr2 = P.Map(l2)
  eq(P.NewRecords(pr2.stats), 0, "pf third import adds nothing")
  time = realTime

  -- keys saved by 0.1.7 (with the amount and count in the hash) still count as imported
  fresh()
  AHLEDGER_DB.importedKeys = AHLEDGER_DB.importedKeys or {}
  AHLEDGER_DB.importedKeys[A.JImport.Hash("profiteer|quest|" .. (NOW - 500) .. "|" .. C .. "|200||||#1")] = true
  local po = P.Map({ chars = {}, tx = { { type = "quest", t = NOW - 500, char = C, amount = 200 } } })
  eq(po.stats.dup, 1, "pf 0.1.7 key still known"); eq(#po.other, 0, "pf 0.1.7 import not doubled")
  -- a record matched by its 0.1.7 key gets its new key too, so a later rewrite by Profiteer is still known
  fresh()
  local function k017(ty, t, amount, itemID, name, qty, part)
    return A.JImport.Hash(table.concat({ "profiteer", ty, t, C, amount, itemID or "", name or "", qty or "", part or "" }, "|")
      .. "#1")
  end
  local function old()
    return { chars = {}, tx = {
      { type = "sale", t = NOW - 3000, char = C, amount = 1010, itemID = 2589, name = "Linen Cloth", qty = 20, refund = 60,
        note = "AH cut 0g 0s 50c" },
      { type = "buy", t = NOW - 2000, char = C, amount = 860, itemID = 2589, name = "Linen Cloth", qty = 8,
        tiers = { { 100, 5 }, { 120, 3 } }, await = 8 },
      { type = "deposit", t = NOW - 5000, char = C, amount = 60, itemID = 2589, name = "Linen Cloth", qty = 20, hours = 24 },
    } }
  end
  AHLEDGER_DB.importedKeys = AHLEDGER_DB.importedKeys or {}
  for _, k in ipairs({ k017("sale", NOW - 3000, 1010, 2589, "Linen Cloth", 20),
    k017("buy", NOW - 2000, 860, 2589, "Linen Cloth", 8, 1), k017("buy", NOW - 2000, 860, 2589, "Linen Cloth", 8, 2),
    k017("deposit", NOW - 5000, 60, 2589, "Linen Cloth", 20) }) do
    AHLEDGER_DB.importedKeys[k] = true
  end
  local pk = P.Map(old())
  eq(P.NewRecords(pk.stats), 0, "pf 0.1.7 import: nothing new"); eq(pk.stats.dup, 4, "pf 0.1.7 keys all known")
  eq(count(AHLEDGER_DB.importedKeys), 4, "pf map writes no key")
  P.Import(old())
  local settled = old()
  settled.tx[2].amount, settled.tx[2].tiers = 850, nil
  local pk2 = P.Map(settled)
  eq(P.NewRecords(pk2.stats), 0, "pf purchase settled after a 0.1.7 import not added again")

  -- XE's day totals (Profiteer's /fp importxe: a day's sum per source and item, at noon) are skipped and counted;
  -- XE's single records import
  fresh()
  local px = P.Map({ chars = {}, tx = {
    { type = "loot", t = NOW - 86400 * 30, char = C, amount = 5000, n = 40, note = "mob, day total", xe = true },
    { type = "sale", t = NOW - 86400 * 30, char = C, amount = 9500, itemID = 2589, name = "Linen Cloth", qty = 60,
      note = "AH cut 5s, day total", xe = true },
    { type = "quest", t = NOW - 86400 * 20, char = C, amount = 300, note = "A Quest", xe = true },
  } })
  eq(px.stats.xeDays, 2, "pf XE day totals counted"); eq(px.stats.sales, 0, "pf XE day total sale skipped")
  eq(#px.other, 1, "pf XE day total loot skipped"); eq(px.stats.other.quest, 1, "pf XE single record imported")
  eq(P.Summary(px.stats):find("Skipped 2 day totals from XE", 1, true) ~= nil, true, "pf summary names XE day totals")
  eq(P.Summary(s):find("XE", 1, true), nil, "pf summary without XE day totals says nothing of them")

  ForeverProfiteerDB = nil
  fresh()
end
