-- Tests for FAL-307: the Journalator import pairs each sale, expiry and cancel with the posting it closed (by
-- deposit, quantity, unit price and time), links and tags them as the recorder does, puts other activity in time
-- order, and the one-time relink fixes what earlier imports left. FAL-642: the realm Journalator logs ("HC", "")
-- becomes our ruleset key. Made-up data. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local J = A.JImport
  local T0 = NOW - 60 * 86400
  local H = 3600
  local function src() return { character = "Hero", realm = "Realm", faction = "Alliance" } end
  local function post(name, unit, count, deposit, t)
    return { itemName = name, buyout = unit, count = count, deposit = deposit, time = t, source = src() }
  end
  local function sale(name, count, value, deposit, cut, t)
    return { invoiceType = "seller", itemName = name, count = count, value = value, deposit = deposit,
      consignment = cut, time = t, source = src(), playerName = "Buyer" }
  end
  local function fail(kind, name, count, t)
    return { failedType = kind, itemName = name, count = count, time = t, source = src() }
  end

  -- Every case uses its own item, so they all share one import.
  local function fixture()
    local P, I, F = {}, {}, {}
    -- two posts of one item at different prices, sold in the other order (different deposits)
    P[#P + 1] = post("Tin Ore", 100, 5, 20, T0)
    P[#P + 1] = post("Tin Ore", 90, 5, 18, T0 + 600)
    I[#I + 1] = sale("Tin Ore", 5, 450, 18, 22, T0 + H)
    I[#I + 1] = sale("Tin Ore", 5, 500, 20, 25, T0 + 2 * H)
    -- the same, with equal deposits: only the price tells them apart
    P[#P + 1] = post("Iron Ore", 100, 5, 20, T0)
    P[#P + 1] = post("Iron Ore", 90, 5, 20, T0 + 600)
    I[#I + 1] = sale("Iron Ore", 5, 450, 20, 22, T0 + H)
    I[#I + 1] = sale("Iron Ore", 5, 500, 20, 25, T0 + 2 * H)
    -- part of a post sells (at a 15% cut: Blackwater), the rest expires
    P[#P + 1] = post("Copper Ore", 50, 10, 20, T0)
    I[#I + 1] = sale("Copper Ore", 4, 200, 8, 30, T0 + H)
    F[#F + 1] = fail("expired", "Copper Ore", 6, T0 + 25 * H)
    -- two expired posts of one item: the quantity tells which expired
    P[#P + 1] = post("Linen Cloth", 30, 5, 10, T0)
    P[#P + 1] = post("Linen Cloth", 30, 3, 6, T0 + H)
    F[#F + 1] = fail("expired", "Linen Cloth", 3, T0 + 25 * H)
    F[#F + 1] = fail("expired", "Linen Cloth", 5, T0 + 26 * H)
    -- a cancelled post
    P[#P + 1] = post("Rune Sword", 900, 1, 7, T0)
    F[#F + 1] = fail("cancelled", "Rune Sword", 1, T0 + 600)
    -- a sale logged 40 days after the only post of its item: not that post's (an auction runs 24 h, its mail 30 days)
    P[#P + 1] = post("Silk Cloth", 80, 1, 4, T0)
    I[#I + 1] = sale("Silk Cloth", 1, 80, 4, 4, T0 + 40 * 86400)
    -- one sale drawing on two posts at one price
    P[#P + 1] = post("Mithril Bar", 200, 6, 12, T0)
    P[#P + 1] = post("Mithril Bar", 200, 4, 8, T0 + 60)
    I[#I + 1] = sale("Mithril Bar", 10, 2000, 20, 100, T0 + H)
    -- a post nothing closed
    P[#P + 1] = post("Peacebloom", 10, 20, 3, T0)
    return { { id = "Logs-1", logs = { Posting = P, Invoices = I, Failures = F } } }
  end

  local function byName(list)
    local out = {}
    for _, r in ipairs(list) do out[r.itemName] = out[r.itemName] or {}; table.insert(out[r.itemName], r) end
    for _, l in pairs(out) do table.sort(l, function(a, b) return a.t < b.t end) end
    return out
  end
  -- Imported postings by item, oldest first.
  local function postsOf(db)
    local out = {}
    for _, p in pairs(db.postings) do out[p.itemName] = out[p.itemName] or {}; table.insert(out[p.itemName], p) end
    for _, l in pairs(out) do table.sort(l, function(a, b) return a.t < b.t end) end
    return out
  end

  fresh()
  J.Import(fixture())
  local db = AHLEDGER_DB
  local sales, fails, posts = byName(db.sales), byName(db.failures), postsOf(db)

  -- ## Postings of one item at different prices, sold in the other order
  for _, item in ipairs({ "Tin Ore", "Iron Ore" }) do
    local first, second = posts[item][1], posts[item][2]
    local s1, s2 = sales[item][1], sales[item][2]
    eq(s1.postingId, second.id, item .. ": the earlier sale is the cheaper post's")
    eq(s2.postingId, first.id, item .. ": the later sale is the dearer post's")
    eq(first.state, "sold", item .. ": post state sold"); eq(second.state, "sold", item .. ": post 2 state sold")
    eq(first.deposit, s2.depositBack, item .. ": the refunded deposit is the post's")
    eq(second.deposit, s1.depositBack, item .. ": the refunded deposit is the post's (2)")
    eq(first.soldQty, 5, item .. ": soldQty"); eq(first.endT, s2.t, item .. ": endT is when the units went")
    eq(first.ah, "faction", item .. ": the cut tells the AH, the post takes it"); eq(s1.ah, "faction", item .. ": sale ah")
  end

  -- ## A post sold in part, the rest expired
  do
    local p, s, f = posts["Copper Ore"][1], sales["Copper Ore"][1], fails["Copper Ore"][1]
    eq(s.postingId, p.id, "partial: sale link"); eq(f.postingId, p.id, "partial: failure link")
    eq(p.state, "expired", "partial: the last outcome is the state"); eq(p.soldQty, 4, "partial: soldQty")
    eq(p.endT, f.t, "partial: endT is the expiry"); eq(p.remaining, 0, "partial: an import is never open")
    eq(f.depositLost, 12, "partial: the deposit of the 6 units that expired")
    eq(s.ah, "blackwater", "partial: a 15% cut is Blackwater"); eq(p.ah, "blackwater", "partial: post ah from its sale")
    eq(f.ah, "blackwater", "partial: failure ah from its post")
  end

  -- ## Two expired posts: the quantity picks the post
  do
    local big, small = posts["Linen Cloth"][1], posts["Linen Cloth"][2]
    eq(fails["Linen Cloth"][1].postingId, small.id, "expired 3 is the post of 3")
    eq(fails["Linen Cloth"][2].postingId, big.id, "expired 5 is the post of 5")
    eq(small.state, "expired", "small post expired"); eq(big.state, "expired", "big post expired")
    eq(fails["Linen Cloth"][1].depositLost, 6, "small post deposit lost"); eq(fails["Linen Cloth"][2].depositLost, 10, "big post deposit lost")
  end

  -- ## Cancelled
  do
    local p, f = posts["Rune Sword"][1], fails["Rune Sword"][1]
    eq(f.postingId, p.id, "cancelled: link"); eq(p.state, "cancelled", "cancelled: state"); eq(f.depositLost, 7, "cancelled: deposit")
    eq(p.soldQty, nil, "cancelled: nothing sold")
  end

  -- ## An outcome too long after the post is not its outcome
  eq(sales["Silk Cloth"][1].postingId, nil, "a sale 40 days after the post is not linked")
  eq(posts["Silk Cloth"][1].state, "imported", "...and the post has no outcome")
  eq(posts["Peacebloom"][1].state, "imported", "a post with no outcome stays imported")

  -- ## One sale on two posts: linked to the first, both closed and tagged
  do
    local a, b, s = posts["Mithril Bar"][1], posts["Mithril Bar"][2], sales["Mithril Bar"][1]
    eq(s.postingId, a.id, "two posts: the sale links the first")
    eq(a.state, "sold", "two posts: first sold"); eq(b.state, "sold", "two posts: second sold")
    eq(a.soldQty, 6, "two posts: first soldQty"); eq(b.soldQty, 4, "two posts: second soldQty")
    eq(a.ah, "faction", "two posts: first ah"); eq(b.ah, "faction", "two posts: second ah")
  end

  -- ## Every imported post with an outcome has one linked to it, except the ones a sale shares
  do
    local linked = {}
    for _, list in ipairs({ db.sales, db.failures }) do
      for _, r in ipairs(list) do if r.postingId then linked[r.postingId] = true end end
    end
    local closed, unlinked = 0, 0
    for id, p in pairs(db.postings) do
      if p.state ~= "imported" then closed = closed + 1; if not linked[id] then unlinked = unlinked + 1 end end
    end
    eq(closed, 10, "closed posts"); eq(unlinked, 1, "only the second post of the shared sale has no link")
  end

  -- ## The other-activity list is in time order after an import that brings older lines
  do
    fresh()
    local d = AHLEDGER_DB
    local native = { kind = "loot", source = "Native", amount = 5, char = "Hero-Realm", house = "Realm-Alliance", t = NOW - 10 }
    A.DB.Stamp(native); table.insert(d.other, native)
    local logs = { Questing = {
      { questName = "Old Quest", rewardMoney = 500, time = NOW - 5000, source = src() },
      { questName = "Newer Quest", rewardMoney = 700, time = NOW - 3000, source = src() } } }
    J.Import({ { id = "Logs-1", logs = logs } })
    eq(#d.other, 3, "other: imported")
    local sorted = true
    for i = 2, #d.other do if d.other[i].t < d.other[i - 1].t then sorted = false end end
    eq(sorted, true, "other: in time order after the import")
    eq(d.other[#d.other].source, "Native", "other: the newer line last")
  end

  -- ## Relink
  local function dump(v, out)
    if type(v) == "table" then
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
      out[#out + 1] = "{"
      for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "="; dump(v[k], out); out[#out + 1] = "," end
      out[#out + 1] = "}"
    else
      out[#out + 1] = tostring(v)
    end
  end
  -- Every record of a list or map as text, ours (no src) and imported apart.
  local function snapshot(db2, imported)
    local out = {}
    local function each(list, isMap)
      local iter = isMap and pairs or ipairs
      for _, r in iter(list or {}) do if (r.src == "journalator") == imported then dump(r, out); out[#out + 1] = "\n" end end
    end
    local function sortedText(list, isMap)
      local save = out; out = {}
      each(list, isMap)
      local t = table.concat(out); out = save
      local lines = {}
      for line in t:gmatch("[^\n]+") do lines[#lines + 1] = line end
      table.sort(lines)
      return table.concat(lines, "\n")
    end
    local parts = { sortedText(db2.postings, true), sortedText(db2.sales), sortedText(db2.failures) }
    for key, m in pairs(db2.archive or {}) do
      parts[#parts + 1] = key .. ":" .. sortedText(m.postings, true) .. sortedText(m.sales) .. sortedText(m.failures)
    end
    return table.concat(parts, "\n--\n")
  end
  -- What an earlier import left: oldest-first pairing, a link to the first post only, no tags.
  local function spoil(db2)
    local ids = {}
    local function eachPosting(f)
      for _, p in pairs(db2.postings) do f(p) end
      for _, m in pairs(db2.archive or {}) do for _, p in pairs(m.postings or {}) do f(p) end end
    end
    eachPosting(function(p)
      if p.src == "journalator" then
        ids[#ids + 1] = p.id
        p.state, p.soldQty, p.endT, p.ah = "imported", nil, nil, nil
      end
    end)
    table.sort(ids)
    local n = 0
    local function eachOutcome(f)
      for _, name in ipairs({ "sales", "failures" }) do
        for _, r in ipairs(db2[name]) do f(r) end
        for _, m in pairs(db2.archive or {}) do for _, r in ipairs(m[name] or {}) do f(r) end end
      end
    end
    eachOutcome(function(r)
      if r.src == "journalator" then
        n = n + 1
        r.postingId = ids[(n % #ids) + 1]
        r.ah = nil
        if r.kind then r.depositLost = 999 end
      end
    end)
  end

  fresh()
  J.Import(fixture())
  db = AHLEDGER_DB
  -- a record of ours must stay as it is
  local ourPost = A.Posting.Add({ itemID = 2771, link = "|cffffffff|Hitem:2771::::::::|h[Tin Ore]|h|r", qty = 5, unit = 100,
    duration = 2, deposit = 20 })
  ourPost.state = "open"
  local ourSale = A.Match.RecordSale({ itemName = "Tin Ore", qty = 1, gross = 100, cut = 5, depositBack = 4, t = NOW - 100 })
  ourSale.postingId = nil
  -- an archived month holding the Tin Ore records
  local month = { sales = {}, purchases = {}, failures = {}, postings = {}, other = {} }
  db.archive = { ["2026-12"] = month }
  for id, p in pairs(db.postings) do
    if p.itemName == "Tin Ore" and p.src == "journalator" then month.postings[id] = p; db.postings[id] = nil end
  end
  for i = #db.sales, 1, -1 do
    if db.sales[i].itemName == "Tin Ore" and db.sales[i].src == "journalator" then table.insert(month.sales, table.remove(db.sales, i)) end
  end
  local ours = snapshot(db, false)
  local pairedArchived = snapshot(db, true)

  spoil(db)
  eq(snapshot(db, true) ~= pairedArchived, true, "relink: the spoiled save differs")
  J.Relink(db)
  eq(snapshot(db, true), pairedArchived, "relink: pairs and tags as a new import does, archived records too")
  eq(snapshot(db, false), ours, "relink: our own records are not touched")
  J.Relink(db)
  eq(snapshot(db, true), pairedArchived, "relink: running again changes nothing")

  -- the other-activity lists, live and archived, come out in time order
  db.other = { { id = 91, t = NOW - 10, kind = "loot", amount = 1 }, { id = 92, t = NOW - 20, kind = "loot", amount = 1 },
    { id = 93, t = NOW - 30, kind = "loot", amount = 1 } }
  month.other = { { id = 94, t = NOW - 100, kind = "loot", amount = 1 }, { id = 95, t = NOW - 200, kind = "loot", amount = 1 } }
  J.Relink(db)
  eq(db.other[1].id, 93, "relink: other oldest first"); eq(db.other[3].id, 91, "relink: other newest last")
  eq(month.other[1].id, 95, "relink: archived other oldest first")

  -- the DB step runs it once at the next login, and again after Remigrate
  fresh()
  J.Import(fixture())
  db = AHLEDGER_DB
  local paired = snapshot(db, true)
  spoil(db)
  db.other = { { id = 91, t = NOW - 10, kind = "loot", amount = 1 }, { id = 92, t = NOW - 20, kind = "loot", amount = 1 } }
  A.DB.Init()
  db = AHLEDGER_DB
  eq(snapshot(db, true), paired, "the login step relinks an old save")
  eq(db.applied.journalatorPairs, true, "the step is marked done")
  eq(db.other[1].id, 92, "the login step sorts other")
  spoil(db)
  A.DB.Init()
  eq(snapshot(db, true) ~= paired, true, "a marked step does not run again")
  A.DB.Remigrate(); A.DB.Init()
  eq(snapshot(AHLEDGER_DB, true), paired, "after an import or merge (Remigrate) it runs once more")

  -- ## A relink never makes a merge duplicate imported records: their identity is the import key, not the
  -- fields the import and the relink derive
  do
    local X = A.Export
    fresh()
    J.Import(fixture())
    local d = AHLEDGER_DB
    A.Match.RecordSale({ itemName = "Native", qty = 1, gross = 5, cut = 0, depositBack = 0, t = NOW - 100 })
    spoil(d)
    local old = X.Build(d, NOW)               -- an export taken before the relink
    J.Relink(d)
    local total = A.DB.Counts(d).total
    local res = X.Import(old, "merge")
    eq(res.total, 0, "merge of an old export into a relinked save adds nothing")
    eq(A.DB.Counts(d).total, total, "...the counts are the same")
    local n = 0 for _ in pairs(d.postings) do n = n + 1 end
    eq(n, 12, "...no duplicate posts")  -- the 12 posts of the fixture, none of ours
    eq(#d.sales, 8, "...no duplicate sales (7 imported, 1 ours)"); eq(#d.failures, 4, "...no duplicate failures")
    -- the other way: an export taken after the relink, merged into a save that was not relinked yet
    local new = X.Build(d, NOW)
    spoil(d)
    eq(X.Import(new, "merge").total, 0, "merge of a relinked export into an old save adds nothing")
  end

  -- ## The deposit tells two posts of one price and quantity apart: the refund is the later post's
  do
    fresh()
    J.Import({ { id = "Logs-2", logs = {
      Posting = { post("Ruby", 100, 5, 20, T0), post("Ruby", 100, 5, 10, T0 + 600) },
      Invoices = { sale("Ruby", 5, 500, 10, 25, T0 + H) }, Failures = {} } } })
    local d = AHLEDGER_DB
    local ruby = postsOf(d).Ruby
    local s = d.sales[1]
    eq(s.postingId, ruby[2].id, "deposit: the sale is the post whose deposit it refunded")
    eq(ruby[2].state, "sold", "deposit: that post is sold")
    eq(ruby[1].state, "imported", "deposit: the other post is not")
  end

  -- ## A failure the relink cannot pair any more loses its link and its lost deposit
  do
    fresh()
    J.Import({ { id = "Logs-3", logs = {
      Posting = { post("Garnet", 100, 5, 40, T0) }, Invoices = {},
      Failures = { fail("expired", "Garnet", 5, T0 + 25 * H) } } } })
    local d = AHLEDGER_DB
    local f = d.failures[1]
    eq(f.depositLost, 40, "unlinked failure: paired it holds the deposit")
    f.t = T0 + 40 * 86400 -- logged after the mail's life: no longer this post's
    J.Relink(d)
    eq(f.postingId, nil, "unlinked failure: no link")
    eq(f.depositLost, nil, "unlinked failure: no lost deposit either")
    eq(f.ah, nil, "unlinked failure: no AH")
    eq(postsOf(d).Garnet[1].state, "imported", "unlinked failure: the post has no outcome")
  end

  -- ## A post that a recorded (not imported) sale closed keeps that, and imported outcomes pair with the others
  do
    fresh()
    J.Import({ { id = "Logs-4", logs = {
      Posting = { post("Pearl", 100, 5, 20, T0), post("Pearl", 100, 5, 20, T0 + 600) }, Invoices = {},
      Failures = { fail("expired", "Pearl", 5, T0 + 25 * H) } } } })
    local d = AHLEDGER_DB
    local pearls = postsOf(d).Pearl
    local mine = { id = A.DB.NextId(), t = T0 + H, char = pearls[1].char, house = pearls[1].house, itemName = "Pearl", qty = 5,
      gross = 500, cut = 25, depositBack = 20, postingId = pearls[1].id, ah = "faction" }
    d.sales[#d.sales + 1] = mine
    pearls[1].state, pearls[1].soldQty, pearls[1].endT, pearls[1].ah = "sold", 5, T0 + H, "faction"
    J.Relink(d)
    eq(mine.postingId, pearls[1].id, "native close: the recorded sale keeps its link")
    eq(pearls[1].state, "sold", "native close: the post stays sold")
    eq(pearls[1].soldQty, 5, "native close: soldQty kept")
    eq(pearls[1].endT, T0 + H, "native close: endT kept")
    eq(pearls[1].ah, "faction", "native close: ah kept")
    eq(d.failures[1].postingId, pearls[2].id, "native close: the imported expiry is the other post's")
    eq(pearls[2].state, "expired", "native close: the other post expired")
    J.Relink(d)
    eq(pearls[1].state .. d.failures[1].postingId, "sold" .. pearls[2].id, "native close: a second relink changes nothing")
  end

  -- ## At login the Journalator pairing runs before the native relink: an imported sale keeps the post it refunded,
  -- and an unlinked recorded sale of the same item takes the post left open
  do
    fresh()
    J.Import({ { id = "Logs-5", logs = {
      Posting = { post("Opal", 100, 5, 20, T0), post("Opal", 100, 5, 10, T0 + 600) },
      Invoices = { sale("Opal", 5, 500, 20, 25, T0 + 2 * H) }, Failures = {} } } })
    local d = AHLEDGER_DB
    local opals = postsOf(d).Opal
    spoil(d)
    local js = d.sales[1]
    local mine = { id = A.DB.NextId(), t = T0 + H, char = opals[1].char, house = opals[1].house, itemName = "Opal",
      qty = 5, gross = 500, cut = 25, depositBack = 0 }
    d.sales[#d.sales + 1] = mine
    A.DB.Remigrate()
    A.DB.Init()
    eq(js.postingId, opals[1].id, "login order: the imported sale keeps the post whose deposit it refunded")
    eq(mine.postingId, opals[2].id, "login order: the recorded sale takes the other post")
    eq(opals[1].state .. opals[2].state, "soldsold", "login order: both posts sold")
  end

  -- ## FAL-642: Journalator logs the ruleset as the realm ("RPPvP", "PvP", "RP", "HC", "PvE"); "HC" is Hardcore. A
  -- blank realm is a missing one: "Unknown", which the key repairs treat as they treat "", never a "Name-" key.
  do
    eq(A.Util.RulesetName("HC"), "Hardcore", "ruleset: HC is Hardcore")
    fresh()
    local function realmPost(realm, name)
      return { itemName = name, buyout = 10, count = 1, deposit = 1, time = T0,
        source = { character = "Hero", realm = realm, faction = "Alliance" } }
    end
    local plan = J.Map({ { id = "Logs-6", logs = { Posting = {
      realmPost("HC", "Thorium Ore"), realmPost("", "Arcanite Bar"), realmPost("PvE", "Dark Iron Ore") } } } })
    local by = {}
    for _, r in ipairs(plan.postings) do by[r.itemName] = r end
    eq(by["Thorium Ore"].char .. " " .. by["Thorium Ore"].house, "Hero-Hardcore Hardcore-Alliance",
      "realm HC: the Hardcore character and house")
    eq(by["Arcanite Bar"].char .. " " .. by["Arcanite Bar"].house, "Hero-Unknown Unknown-Alliance",
      "blank realm: the unknown realm, as a missing one")
    eq(by["Dark Iron Ore"].char .. " " .. by["Dark Iron Ore"].house, "Hero-Normal Normal-Alliance",
      "realm PvE: the Normal character and house")
  end

  -- ## FAL-652: Journalator before 20 Nov 2026 logged GetRealmName(), the Forever realm's full name
  -- ("CAMWOWUS2Realm8PvP"), which ends with its ruleset: imported as that ruleset, as the Profiteer import does. A realm
  -- that ends with none stays as it is.
  do
    fresh()
    local function realmPost(realm, name)
      return { itemName = name, buyout = 10, count = 1, deposit = 1, time = T0,
        source = { character = "Hero", realm = realm, faction = "Horde" } }
    end
    local plan = J.Map({ { id = "Logs-7", logs = { Posting = {
      realmPost("CAMWOWUS2Realm8PvP", "Thorium Ore"), realmPost("CAMWOWUS2 Realm3 RP-PvP", "Arcanite Bar"),
      realmPost("CAMWOWUS2Realm1PvE", "Dark Iron Ore"), realmPost("CAMWOWUS2Realm9Hardcore", "Iron Ore"),
      realmPost("Stormrage", "Tin Ore") } } } })
    local by = {}
    for _, r in ipairs(plan.postings) do by[r.itemName] = r.char .. " " .. r.house end
    eq(by["Thorium Ore"], "Hero-PvP PvP-Horde", "full realm name: its PvP ruleset")
    eq(by["Arcanite Bar"], "Hero-RPPvP RPPvP-Horde", "full realm name with spaces and RP-PvP: RPPvP, not PvP")
    eq(by["Dark Iron Ore"], "Hero-Normal Normal-Horde", "full realm name ending PvE: Normal")
    eq(by["Iron Ore"], "Hero-Hardcore Hardcore-Horde", "full realm name ending Hardcore: Hardcore")
    eq(by["Tin Ore"], "Hero-Stormrage Stormrage-Horde", "a realm with no ruleset at its end stays")
  end
end
