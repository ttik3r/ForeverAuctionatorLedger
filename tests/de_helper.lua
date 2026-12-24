-- Tests for the Disenchant helper's pick (Ledger/DEHelper.lua, AGB-291): which bag slot "Disenchant next" points at,
-- and what it leaves alone. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DH, SA = A.DEHelper, A.SellAdvisor

  local function de(net, best) return { best = best or "de", options = { de = { eligible = true, net = net } } } end
  -- an entry of the sell advisor's pass
  local function entry(id, count, net, extra)
    local e = { itemID = id, count = count or 1, verdict = de(net or 1000) }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local function slot(bag, n, id, extra)
    local s = { bag = bag, slot = n, itemID = id, link = "|cff0070dd|Hitem:" .. id .. "::::::::|h[Item " .. id .. "]|h|r", count = 1 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
  end
  local function pick(slots, items, o)
    o = o or {}
    return DH.Pick(slots, { items = items, opts = o.opts or { skipSold = true }, plan = o.plan or function() return {} end,
      quality = o.quality or function() return 3 end, usable = o.usable, skillOK = o.skillOK, ignored = o.ignored, sets = o.sets })
  end
  local function ids(P) local t = {} for _, e in ipairs(P.list) do t[#t + 1] = e.itemID end return table.concat(t, ",") end

  -- Order: the most worth disenchanting first, ties by bag then slot
  local P = pick({ slot(1, 2, 10), slot(0, 5, 20), slot(0, 1, 30), slot(0, 3, 40) },
    { entry(10, 1, 5000), entry(20, 1, 9000), entry(30, 1, 5000), entry(40, 1, 9000) })
  eq(ids(P), "40,20,30,10", "next is the one worth the most; equal worth goes by bag and slot")
  eq(P.list[1].bag .. ":" .. P.list[1].slot, "0:3", "the pick carries its own bag and slot")

  -- What is not in the pass is not offered (equipped gear is never in the bags; an item the pass never priced)
  eq(ids(pick({ slot(0, 1, 99) }, { entry(10) })), "", "an item the Bags page does not list is never offered")

  -- Locked: on the cursor, in a trade or attached to a mail
  eq(ids(pick({ slot(0, 1, 10, { locked = true }), slot(0, 2, 20) }, { entry(10), entry(20) })), "20", "a locked slot is skipped")

  -- The sell advisor's own skips (a quest item, an openable)
  eq(ids(pick({ slot(0, 1, 10), slot(0, 2, 20) }, { entry(10), entry(20) },
    { plan = function(s) return s.itemID == 10 and { skip = "quest" } or {} end })), "20", "what SellAdvisor skips is skipped")

  -- Kept and held back: of 3 copies with 1 free (a SkillUp route holds 2), one slot is offered
  P = pick({ slot(0, 1, 10), slot(0, 2, 10), slot(0, 3, 10) },
    { entry(10, 1, 5000), entry(10, 2, 5000, { held = true }) })
  eq(#P.list, 1, "units held back are not offered")
  eq(P.skipped.kept, 2, "the held units are counted as kept")
  P = pick({ slot(0, 1, 10) }, { entry(10, 1, 5000, { kept = true }) })
  eq(#P.list, 0, "a kept item is not offered")
  eq(P.skipped.kept, 1, "a kept item is counted")
  P = pick({ slot(0, 1, 10) }, { entry(10, 1, 5000, { kept = true, tool = true }) })
  eq(#P.list, 0, "a profession tool is never offered")

  -- An item Polestar says a quest or guide step needs (AGB-499): never offered, even when the pass is older than the answer
  P = pick({ slot(0, 1, 10), slot(0, 2, 20) }, { entry(10), entry(20) },
    { plan = function(s) return s.itemID == 10 and { polestar = true } or {} end })
  eq(ids(P), "20", "an item Polestar needs is not offered")
  eq(P.skipped.kept, 1, "it is counted as kept")
  P = pick({ slot(0, 1, 10) }, { entry(10, 1, 5000, { kept = true, polestar = true }) })
  eq(#P.list, 0, "an item the pass kept for Polestar is not offered")

  -- Ignored items and Equipment Manager sets
  P = pick({ slot(0, 1, 10), slot(0, 2, 20) }, { entry(10), entry(20) }, { ignored = function(id) return id == 10 end })
  eq(ids(P), "20", "an ignored item is not offered")
  eq(P.skipped.ignored, 1, "an ignored item is counted")
  P = pick({ slot(0, 1, 10), slot(0, 2, 20) }, { entry(10), entry(20) }, { sets = { [20] = true } })
  eq(ids(P), "10", "an item in an equipment set is not offered")
  eq(P.skipped.sets, 1, "a set item is counted")

  -- Worth more sold: left out unless the option is off
  local sold = { entry(10, 1, 5000, { verdict = de(5000, "ah") }) }
  P = pick({ slot(0, 1, 10) }, sold)
  eq(#P.list, 0, "an item worth more sold is left out")
  eq(P.skipped.sold, 1, "and counted")
  eq(#pick({ slot(0, 1, 10) }, sold, { opts = { skipSold = false } }).list, 1, "with the option off it is offered")

  -- No disenchant way for the bags (nobody can): nothing is offered, and nothing is counted as left out
  P = pick({ slot(0, 1, 10) }, { entry(10, 1, 0, { verdict = { best = "ah", options = { de = { eligible = false } } } }) })
  eq(#P.list, 0, "a verdict without a disenchant way offers nothing")

  -- Epics only when ticked
  local epic = function() return 4 end
  P = pick({ slot(0, 1, 10) }, { entry(10) }, { quality = epic })
  eq(#P.list, 0, "an epic is left out by default")
  eq(P.skipped.epic, 1, "and counted")
  eq(#pick({ slot(0, 1, 10) }, { entry(10) }, { quality = epic, opts = { skipSold = true, epics = true } }).list, 1, "ticked, the epic is offered")

  -- Soulbound: left out; with the option, only what this character cannot use; account-bound never
  local bound = { slot(0, 1, 10, { bound = true }) }
  P = pick(bound, { entry(10) })
  eq(#P.list, 0, "a soulbound item is left out")
  eq(P.skipped.bound, 1, "and counted")
  local o = { opts = { skipSold = true, soulUnusable = true } }
  o.usable = function() return false end
  P = pick(bound, { entry(10) }, o)
  eq(#P.list, 1, "a soulbound item this character cannot use is offered when ticked")
  eq(P.list[1].bound, true, "its label says it is soulbound")
  o.usable = function() return true end
  eq(#pick(bound, { entry(10) }, o).list, 0, "a soulbound item this character can use stays out even when ticked")
  o.usable = function() return nil end
  eq(#pick(bound, { entry(10) }, o).list, 0, "an unknown answer from the client keeps it out")
  o.usable = function() return false end
  eq(#pick({ slot(0, 1, 10, { bound = true, account = true }) }, { entry(10) }, o).list, 0, "an account-bound item is never offered")

  -- Beyond this character's Enchanting skill
  P = pick({ slot(0, 1, 10), slot(0, 2, 20) }, { entry(10), entry(20) }, { skillOK = function(s) return s.itemID ~= 10 end })
  eq(ids(P), "20", "an item the Enchanting skill is too low for is not offered")
  eq(P.skipped.skill, 1, "and counted")

  -- A bound copy and a free copy of one item are priced apart: the bound one has its own entry
  P = pick({ slot(0, 1, 10, { bound = true }), slot(0, 2, 10) },
    { entry(10, 1, 5000, { noAH = true, deSelf = true }), entry(10, 1, 5000) },
    { plan = function(s) return s.bound and { noAH = true, deSelf = true } or {} end })
  eq(ids(P), "10", "only the free copy is offered")
  eq(P.list[1].slot, 2, "the free copy is the one offered")

  -- Quality: the link's color code when the client has no item info
  eq(DH.Quality("|cffa335ee|Hitem:1::::::::|h[x]|h|r", 99999999), 4, "an epic link reads as quality 4")
  eq(DH.Quality("|cff0070dd|Hitem:1::::::::|h[x]|h|r", 99999999), 3, "a rare link reads as quality 3")
  eq(DH.Quality(nil, 99999999), nil, "no link and no client info: unknown")

  -- Build reads the bags again: a slot emptied since the Bags page's last pass is gone, the others stay
  fresh()
  local db = A.DB.Get()
  db.canDE = { [A.Util.Char()] = true }
  local saved = { C_Container = C_Container, result = SA.state.result, IsPlayerSpell = IsPlayerSpell, IsSpellKnown = IsSpellKnown,
    C_EquipmentSet = C_EquipmentSet }
  IsPlayerSpell, IsSpellKnown = nil, nil
  local bag = {
    [1] = { id = 10, hyperlink = slot(0, 1, 10).link },
    [2] = { id = 20, hyperlink = slot(0, 2, 20).link },
  }
  C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 3 or 0 end,
    GetContainerItemInfo = function(b, n)
      local it = b == 0 and bag[n]
      return it and { itemID = it.id, stackCount = 1, hyperlink = it.hyperlink } or nil
    end,
  }
  C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end, GetItemIDs = function() return { [1] = 20, [2] = 0, [3] = 1 } end }
  local R = { groups = { { action = "de", count = 2, total = 0 } },
    items = { entry(10, 1, 5000), entry(20, 1, 9000) }, total = 0, unpriced = 0, skipped = {}, t = NOW }
  SA.state.result = R
  local S = DH.Build(db, NOW)
  eq(S.count, 2, "the Bags page's Disenchant group count is carried")
  eq(#S.list, 1, "an item in an equipment set is not offered")
  eq(S.list[1].itemID, 10, "the other one is")
  eq(S.skipped.sets, 1, "the set item is counted")
  -- a set call that fails: the sets are unknown, so nothing is offered (a set item would be)
  C_EquipmentSet = { GetEquipmentSetIDs = function() return { 1 } end, GetItemIDs = function() error("boom") end }
  eq(DH.SetItems(), nil, "unreadable sets are unknown, not empty")
  S = DH.Build(db, NOW)
  eq(#S.list, 0, "with the sets unreadable nothing is offered")
  eq(S.setsUnread, true, "and the state says why")
  C_EquipmentSet = { GetEquipmentSetIDs = function() error("boom") end, GetItemIDs = function() return {} end }
  eq(DH.SetItems(), nil, "a failing set list is unknown too")
  C_EquipmentSet = nil
  bag[1] = nil
  S = DH.Build(db, NOW)
  eq(#S.list, 1, "a slot emptied since the last pass is not offered")
  eq(S.list[1].itemID, 20, "only what is still in the bag is")
  SA.state.result = nil
  eq(DH.Build(db, NOW).ready, false, "before the first bag pass there is no pick")
  C_Container, SA.state.result, IsPlayerSpell, IsSpellKnown, C_EquipmentSet = saved.C_Container, saved.result, saved.IsPlayerSpell,
    saved.IsSpellKnown, saved.C_EquipmentSet

  -- The session count: recorded disenchants since this session began, not other ways and not older ones
  fresh()
  db = A.DB.Get()
  local t0 = DH.sessionStart
  db.destroys = { { t = t0 - 100, method = "de", srcItemID = 1 }, { t = t0 + 5, method = "de", srcItemID = 2 },
    { t = t0 + 6, method = "de", srcItemID = 3 }, { t = t0 + 7, method = "prospect", srcItemID = 4 } }
  eq(DH.SessionCount(db), 2, "the session count is this session's disenchants")

  -- Settings: epics and soulbound off, skip-sold on, after-mail off by default
  fresh()
  eq(DH.Epics(), false, "epics are off by default")
  eq(DH.SoulUnusable(), false, "soulbound is off by default")
  eq(DH.SkipSold(), true, "items worth more sold are left out by default")
  eq(DH.AfterMail(), false, "the helper does not open after the mailbox by default")
  DH.SetSkipSold(false)
  eq(DH.SkipSold(), false, "unticking skip-sold sticks")
  DH.SetEpics(true)
  eq(DH.Options().epics, true, "ticking epics shows in the options")
end
