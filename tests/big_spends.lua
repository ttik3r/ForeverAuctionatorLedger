-- Tests for FAL-416: big spends get their own source names (Riding, Respec, Dual spec, Mount), also inside an addon
-- restriction, instead of "Unexplained (restricted)" or "Unattributed". The event sequences follow the probe's log on
-- Forever: ADDON_RESTRICTION_STATE_CHANGED(0, 1) .. (0, 0) around combat, PLAYER_MONEY per change, GOSSIP_CONFIRM's
-- third value the cost, PLAYER_TALENT_UPDATE after a talent change.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local O, OG = A.Other, A.OtherGold
  local GOLD = 10000

  -- ## The paid gossip tracker
  do
    local g = O.NewGossipTracker(function() return "Test Trainer" end)
    eq(g:Money(-50 * GOLD, 10), nil, "gossip: nothing confirmed, nothing taken")
    g:Confirm(50 * GOLD, 10)
    eq(g:Money(-49 * GOLD, 11), nil, "gossip: another amount is not the confirmed one")
    eq(g:Money(50 * GOLD, 11), nil, "gossip: a gain is not a purchase")
    local out = g:Money(-50 * GOLD, 12)
    eq(out and out[1].source, "Unattributed", "gossip: a paid option alone stays Unattributed")
    eq(out and out[1].detail, "Test Trainer", "gossip: with what was open")
    eq(out and out[1].kind, "other", "gossip: kind other")
    local rec = g:Grew(12 + O.DUAL_WINDOW)
    eq(rec == out[1], true, "gossip: a second talent group just after renames that line")
    eq(out[1].source .. "/" .. tostring(out[1].detail), "Dual spec/nil", "gossip: it is the dual spec")
    eq(g:Grew(13), nil, "gossip: renamed once")

    g = O.NewGossipTracker()
    g:Confirm(50 * GOLD, 10); g:Grew(10.5)
    out = g:Money(-50 * GOLD, 11)
    eq(out and out[1].source, "Dual spec", "gossip: talent groups grew first, then the gold left: Dual spec")

    g = O.NewGossipTracker()
    g:Confirm(50 * GOLD, 10)
    eq(g:Money(-50 * GOLD, 10 + O.RESPEC_WINDOW + 1), nil, "gossip: a confirm too old is forgotten")
    g:Confirm(50 * GOLD, 200); out = g:Money(-50 * GOLD, 201)
    eq(g:Grew(201 + O.DUAL_WINDOW + 1), nil, "gossip: talent groups growing long after rename nothing")
    eq(out[1].source, "Unattributed", "gossip: the line stays Unattributed")
    g:Confirm(50 * GOLD, 300); g:Cancel()
    eq(g:Money(-50 * GOLD, 301), nil, "gossip: a declined dialog takes no gold")
  end

  -- ## A waiting Unattributed drop named by a dual spec
  do
    local u = O.NewUnattributedTracker()
    u:Money(-50 * GOLD, 100, "Test Trainer", 1000)
    eq(u:Name("Dual spec", 100.5), true, "unattributed: the waiting drop takes the name")
    local out = u:Settle(100 + O.UNATTRIBUTED_HOLD)
    eq(out and (out[1].source .. "/" .. tostring(out[1].detail) .. "/" .. out[1].amount), "Dual spec/nil/" .. -50 * GOLD,
      "unattributed: booked as Dual spec, no detail")
    u = O.NewUnattributedTracker()
    u:Money(30 * GOLD, 100)
    eq(u:Name("Dual spec", 100.5), false, "unattributed: a gain is no purchase")
    u:Money(-30 * GOLD, 100)
    eq(u:Name("Dual spec", 100 + O.DUAL_WINDOW + 1), false, "unattributed: a drop too old keeps its line")
    u = O.NewUnattributedTracker()
    u:Money(-50 * GOLD, 100); u:Money(-12 * GOLD, 100.5); u:Money(-3000, 101)
    eq(u:Name("Dual spec", 101), true, "unattributed: a drop takes the name")
    out = u:Settle(101 + O.UNATTRIBUTED_HOLD)
    local named = {}
    for _, r in ipairs(out) do named[r.amount] = r.source end
    eq(named[-50 * GOLD] .. "/" .. named[-12 * GOLD], "Dual spec/Unattributed",
      "unattributed: the largest drop is the dual spec")
  end

  -- ## Vendor: a mount, and declared-only matching
  do
    eq(O.MountSource("Reins of the Black Ram"), "Mount: Reins of the Black Ram", "mount source")
    eq(O.MountSource(nil), "Mount", "mount source with no name")
    eq(O.IsMountItem(15, 5), true, "a Miscellaneous/Mount item is a mount")
    eq(O.IsMountItem(15, 0), false, "junk is not"); eq(O.IsMountItem(nil, nil), false, "unknown is not")
    eq(O.SourceText("Dual spec", "other"), "Dual spec", "dual spec label")
    eq(O.SourceText("Mount: Reins of the Black Ram", "other"), "Mount: Reins of the Black Ram", "mount label")
    eq(O.SourceText("Mount", "other"), "Mount", "bare mount label")

    local v = O.NewVendorTracker()
    v:Open(10)
    eq(v:Money(4 * GOLD, 11, true), nil, "vendor declared-only: an undeclared gain at a merchant is not taken")
    v:Declare("mount", "Mount: Reins of the Black Ram", 80 * GOLD, 12)
    eq(v:Money(-79 * GOLD, 13, true), nil, "vendor declared-only: no split of a change the buy does not explain")
    local out = v:Money(-80 * GOLD, 13, true)
    eq(out and (out[1].kind .. "/" .. out[1].source .. "/" .. out[1].amount), "other/Mount: Reins of the Black Ram/" .. -80 * GOLD,
      "vendor: a mount bought is kind other, named Mount")
  end

  -- ## The recorder
  fresh()
  local names = { "GetTime", "GetMoney", "C_Timer", "UnitName", "time", "hooksecurefunc", "GetTrainerServiceCost",
    "GetTrainerServiceInfo", "GetNumTalentGroups", "GetMerchantItemInfo", "GetMerchantItemID", "GetItemInfoInstant",
    "C_MerchantFrame", "C_Trainer", "C_Item", "BuyTrainerService", "BuyMerchantItem" }
  local saved = {}
  for _, n in ipairs(names) do saved[n] = rawget(_G, n) end
  local clock, money, wall = 200000, 2000 * GOLD, 1700100000
  local queue, hooks = {}, {}
  GetTime = function() return clock end
  GetMoney = function() return money end
  time = function() return wall end
  C_Timer = { After = function(sec, fn) queue[#queue + 1] = { at = clock + sec, fn = fn } end }
  UnitName = function(unit) if unit == "npc" then return "Test Trainer", nil end end
  C_MerchantFrame, C_Trainer, C_Item = nil, nil, nil
  BuyTrainerService, BuyMerchantItem = function() end, function() end
  hooksecurefunc = function(owner, name, fn) if owner == _G then hooks[name] = fn end end
  local service = { cost = 0, name = "" }
  GetTrainerServiceCost = function() return service.cost end
  GetTrainerServiceInfo = function() return service.name end
  local groups = 1
  GetNumTalentGroups = function() return groups end
  local ware = { name = "Reins of the Black Ram", price = 80 * GOLD, id = 5872, class = 15, sub = 5 }
  GetMerchantItemInfo = function() return ware.name, nil, ware.price, 1 end
  GetMerchantItemID = function() return ware.id end
  GetItemInfoInstant = function() return ware.id, "Miscellaneous", "Mount", "", 0, ware.class, ware.sub end
  OG.InstallHooks()

  local db = A.DB.Get()
  local function pm(delta) money = money + delta; A.Events.Dispatch("PLAYER_MONEY") end
  local function advance(sec)
    clock = clock + sec; wall = wall + sec
    table.sort(queue, function(a, b) return a.at < b.at end)
    while queue[1] and queue[1].at <= clock do table.remove(queue, 1).fn() end
  end
  local function lines()
    local out = {}
    for _, r in ipairs(db.other) do out[#out + 1] = r.kind .. ":" .. r.source .. ":" .. r.amount end
    return table.concat(out, ";")
  end
  local function reset() advance(O.RESPEC_WINDOW + 10); db.other = {} end
  local function combat(on) A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, on and 1 or 0) end
  local function afterCombat() combat(false); advance(O.LOOT_WINDOW + 0.7) end
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); A.Events.Dispatch("MERCHANT_CLOSED")
  A.Events.Dispatch("PLAYER_LOGIN")
  advance(O.UNATTRIBUTED_HOLD + 0.5) -- past the hold after the AH closed
  -- talents that load just after login are the baseline, not a dual spec learned
  A.Events.Dispatch("GOSSIP_SHOW"); pm(-20 * GOLD)
  groups = 2; A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  A.Events.Dispatch("GOSSIP_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -20 * GOLD, "a second talent group read at login names no drop")
  groups = 1; A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  advance(10)

  -- Riding learned in combat: the trainer's line, not Unexplained (restricted); loot in the same fight stays loot
  reset()
  combat(true)
  service.cost, service.name = 35 * GOLD, "Apprentice Riding"
  hooks.BuyTrainerService(1); pm(-35 * GOLD)
  pm(4 * GOLD); OG.Add({ kind = "loot", amount = 4 * GOLD, source = "Loot" })
  afterCombat()
  eq(lines(), "trainer:Riding:" .. -35 * GOLD .. ";loot:Loot:" .. 4 * GOLD, "riding in combat is Riding, loot is loot, nothing unexplained")

  -- what nobody declared is still the reconcile's, at its own amount
  reset()
  combat(true)
  hooks.BuyTrainerService(2); pm(-35 * GOLD)
  pm(-30 * GOLD)
  afterCombat()
  eq(lines(), "trainer:Riding:" .. -35 * GOLD .. ";other:Unexplained (restricted):" .. -30 * GOLD,
    "only the undeclared 30g is Unexplained (restricted)")

  -- a respec in combat
  reset()
  combat(true)
  A.Events.Dispatch("CONFIRM_TALENT_WIPE", 10 * GOLD); pm(-10 * GOLD)
  afterCombat()
  eq(lines(), "respec:Talent respec:" .. -10 * GOLD, "a respec in combat is a respec")

  -- dual spec at the class trainer: GOSSIP_CONFIRM with its cost, the gold, then the second talent group
  reset()
  A.Events.Dispatch("GOSSIP_SHOW")
  A.Events.Dispatch("GOSSIP_CONFIRM", 12345, "Purchase a Dual Talent Specialization?", 50 * GOLD)
  pm(-50 * GOLD)
  groups = 2; A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  A.Events.Dispatch("GOSSIP_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Dual spec:" .. -50 * GOLD, "a dual spec bought at the trainer is Dual spec")
  eq(db.other[1].detail, nil, "the trainer's name is not kept on it")
  eq(O.SourceText(db.other[1].source, db.other[1].kind), "Dual spec", "shown as Dual spec")

  -- the client sends no GOSSIP_CONFIRM: the waiting Unattributed drop is named when the talent groups grow
  reset(); groups = 1; A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  A.Events.Dispatch("GOSSIP_SHOW")
  pm(-50 * GOLD)
  groups = 2; A.Events.Dispatch("ACTIVE_TALENT_GROUP_CHANGED", 1, 1)
  A.Events.Dispatch("GOSSIP_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Dual spec:" .. -50 * GOLD, "a dual spec with no gossip confirm is Dual spec too")

  -- a paid gossip that adds no talent group stays Unattributed with the NPC
  reset()
  A.Events.Dispatch("GOSSIP_SHOW")
  A.Events.Dispatch("GOSSIP_CONFIRM", 999, "Pay for the service?", 5 * GOLD)
  pm(-5 * GOLD); A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  A.Events.Dispatch("GOSSIP_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD, "a paid gossip with no new talent group stays Unattributed")
  eq(db.other[1].detail, "Test Trainer", "with the NPC")

  -- dual spec in combat (the player is still flagged at the trainer)
  reset(); groups = 1; A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  combat(true)
  A.Events.Dispatch("GOSSIP_CONFIRM", 12345, "Purchase a Dual Talent Specialization?", 50 * GOLD)
  pm(-50 * GOLD)
  groups = 2; A.Events.Dispatch("PLAYER_TALENT_UPDATE")
  afterCombat()
  eq(lines(), "other:Dual spec:" .. -50 * GOLD, "a dual spec in combat is Dual spec, not Unexplained (restricted)")

  -- a mount bought from a vendor, out of combat and in combat
  reset()
  A.Events.Dispatch("GOSSIP_CONFIRM", 999, "Pay for the service?", 80 * GOLD) -- left open, then a merchant
  A.Events.Dispatch("MERCHANT_SHOW")
  hooks.BuyMerchantItem(3, 1); pm(-80 * GOLD)
  eq(lines(), "other:Mount: Reins of the Black Ram:" .. -80 * GOLD, "a mount bought is Mount")
  reset()
  A.Events.Dispatch("GOSSIP_CONFIRM", 999, "Pay for the service?", 80 * GOLD)
  A.Events.Dispatch("GOSSIP_CONFIRM_CANCEL")
  combat(true)
  hooks.BuyMerchantItem(3, 1); pm(-80 * GOLD)
  pm(2 * GOLD) -- a coin looted in the same fight, not the merchant's
  afterCombat()
  eq(lines(), "other:Mount: Reins of the Black Ram:" .. -80 * GOLD .. ";other:Unexplained (restricted):" .. 2 * GOLD,
    "a mount bought in combat is Mount; the merchant takes no undeclared change in a restriction")
  ware.class, ware.sub, ware.name, ware.price = 0, 0, "Haunch of Meat", 25
  reset()
  hooks.BuyMerchantItem(4, 1); pm(-25)
  eq(lines(), "vendor:Haunch of Meat:-25", "anything else bought stays a Vendor line")
  A.Events.Dispatch("MERCHANT_CLOSED")

  advance(O.RESPEC_WINDOW + 10) -- runs the queued view refresh, so the next test's timer starts clean
  for _, n in ipairs(names) do _G[n] = saved[n] end
  OG.vendor.open, OG.vendor.closedAt = false, nil -- later tests run on an earlier clock
  fresh()
end
