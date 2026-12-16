-- Tests for the restricted-gold load repairs (Other.RepairRestricted, DB step "restrictedGold"): the loot twins of an
-- "Unexplained (restricted)" line and the phantom line that booked a whole balance out. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local O = A.Other
  local U = "Unexplained (restricted)"
  local DAY, GOLD = 86400, 10000
  local nextId
  local function rec(kind, amount, source, t, char)
    nextId = nextId + 1
    return { id = nextId, kind = kind, amount = amount, source = source, t = t, char = char or "Hero-Realm" }
  end
  local function db(other) return { other = other, archive = {}, gold = {}, sessions = {}, sales = {}, purchases = {}, failures = {}, postings = {} } end
  local function amounts(list)
    local out = {}
    for _, r in ipairs(list) do out[#out + 1] = r.kind .. ":" .. r.amount end
    return table.concat(out, ",")
  end

  -- ## Loot twins
  do
    nextId = 100
    local T = 5000000
    local list = {
      rec("other", 350, U, T), rec("loot", 350, "Loot", T + 1),                    -- exact twin, 1 s later: the line goes
      rec("other", 500, U, T + 100), rec("loot", 200, "Loot", T + 100), rec("loot", 300, "group share", T + 101), -- two records sum to it
      rec("other", 400, U, T + 200), rec("loot", 400, "Loot", T + 202),            -- 2 s later: not an exact twin, a sum not below the line either
      rec("other", 410, U, T + 300), rec("loot", 410, "Loot", T + 300, "Other-Realm"), -- another character's loot
    }
    local lootFirst = rec("loot", 430, "Loot", T + 500)
    local lateLine = rec("other", 430, U, T + 500)                                  -- id above the loot: no twin
    list[#list + 1] = lootFirst; list[#list + 1] = lateLine
    list[#list + 1] = rec("other", -350, U, T + 600); list[#list + 1] = rec("loot", 350, "Loot", T + 600) -- a loss is no twin
    list[#list + 1] = rec("other", 330, "Manual", T + 700); list[#list + 1] = rec("loot", 330, "Loot", T + 700) -- another source
    local d = db(list)
    local out = O.RepairRestricted(d)
    eq(out.twins, 2, "twins: the exact ones go")
    local left = {}
    for _, r in ipairs(d.other) do left[#left + 1] = r end
    local function has(amount, kind, src)
      for _, r in ipairs(left) do if r.amount == amount and r.kind == kind and r.source == src then return true end end
      return false
    end
    eq(has(350, "other", U), false, "twins: the line of one twin is gone"); eq(has(350, "loot", "Loot"), true, "twins: its loot stays")
    eq(has(500, "other", U), false, "twins: a line two records sum to is gone")
    eq(has(200, "loot", "Loot") and has(300, "loot", "group share"), true, "twins: both of its records stay")
    eq(has(400, "other", U), true, "twins: a loot 2 s later is no exact twin")
    eq(has(410, "other", U), true, "twins: another character's loot is no twin")
    eq(has(430, "other", U), true, "twins: a loot with a lower id is no twin")
    eq(has(-350, "other", U), true, "twins: a loss stays")
    eq(has(330, "other", "Manual"), true, "twins: another source stays")
    eq(out.shrunk, 0, "twins: no partial here")
    local before = amounts(d.other)
    out = O.RepairRestricted(d)
    eq(out.twins + out.shrunk + out.rebased + out.dropped, 0, "twins: a second run changes nothing")
    eq(amounts(d.other), before, "twins: the records are as they were")
  end

  -- A loot that settles a line settles one only; archive months are read with the live list
  do
    nextId = 200
    local T = 5100000
    local a, b = rec("other", 100, U, T), rec("other", 100, U, T)
    local l = rec("loot", 100, "Loot", T)
    local d = db({ a, b, l })
    O.RepairRestricted(d)
    eq(#d.other, 2, "one loot settles one line")
    local arch = { rec("other", 70, U, T + 50), rec("loot", 70, "Loot", T + 50) }
    local live = { rec("other", 80, U, T + 60) }
    d = db(live); d.archive["2026-01"] = { other = arch }
    O.RepairRestricted(d)
    eq(#arch, 1, "archive: the twin line goes"); eq(arch[1].kind, "loot", "archive: its loot stays"); eq(#live, 1, "archive: a lone live line stays")
    -- a twin across the month edge
    arch = { rec("other", 90, U, T + 70) }
    local liveLoot = { rec("loot", 90, "Loot", T + 71) }
    d = db(liveLoot); d.archive["2026-01"] = { other = arch }
    O.RepairRestricted(d)
    eq(#arch, 0, "archive: a twin across the month edge")
  end

  -- ## Partial twins: shrink by the loot that follows, only when the pairing is strict
  do
    nextId = 300
    local T = 5200000
    local line = rec("other", 500, U, T)
    local d = db({ line, rec("loot", 200, "Loot", T + 2) })
    local out = O.RepairRestricted(d)
    eq(out.shrunk, 1, "partial: shrunk once"); eq(line.amount, 300, "partial: by the loot")
    eq(line.twinned, true, "partial: marked")
    out = O.RepairRestricted(d)
    eq(out.shrunk, 0, "partial: a second run does not take the loot again"); eq(line.amount, 300, "partial: the amount stays")

    -- not within 2 s; not below the line; other character; a loot before the line
    local l2, l3, l4, l5 = rec("other", 500, U, T + 100), rec("other", 500, U, T + 200), rec("other", 500, U, T + 300), rec("other", 500, U, T + 400)
    d = db({ l2, rec("loot", 200, "Loot", T + 103), l3, rec("loot", 700, "Loot", T + 201), l4, rec("loot", 200, "Loot", T + 301, "Alt-Realm"),
      rec("loot", 200, "Loot", T + 399), l5 })
    out = O.RepairRestricted(d)
    eq(out.shrunk, 0, "partial: nothing shrinks")
    eq(l2.amount + l3.amount + l4.amount + l5.amount, 2000, "partial: the look-alikes stay")

    -- the loot belongs to the closer line: two lines, one loot after the second
    local first, second = rec("other", 500, U, T + 500), rec("other", 300, U, T + 501)
    d = db({ first, second, rec("loot", 100, "Loot", T + 502) })
    O.RepairRestricted(d)
    eq(first.amount, 500, "partial: the earlier line keeps its amount"); eq(second.amount, 200, "partial: the closer line takes it")
    -- one loot shrinks one line
    local x, y = rec("other", 500, U, T + 600), rec("other", 500, U, T + 600)
    d = db({ x, y, rec("loot", 100, "Loot", T + 601) })
    O.RepairRestricted(d)
    eq(x.amount + y.amount, 900, "partial: one loot shrinks one line")
  end

  -- ## Phantom lines
  local D0 = 20000
  local function phantom(opts)
    nextId = 400
    opts = opts or {}
    local char = "Hero-Realm"
    local t = (D0 + 1) * DAY + 3600
    local before = rec("quest", 90000, "Quest", t - 1800, char)
    local line = rec("other", opts.amount or -815000, U, t, char)
    local after1, after2 = rec("trainer", -100000, "Training", t + 100, char), rec("vendor", -10000, "Vendor", t + 200, char)
    local d = db({ before, line, after1, after2 })
    d.gold[char] = { [D0] = opts.prev or 730000 }
    if opts.noEnd ~= true then d.gold[char][D0 + 1] = opts.endSnap or 260000 end
    if opts.nextDay then d.gold[char][D0 + 3] = opts.nextDay end
    if opts.stop ~= false then d.sessions = { { char = char, start = t - 3000, stop = opts.stop or (t + 25) } } end
    if opts.after then for _, r in ipairs(opts.after) do d.other[#d.other + 1] = r(t, char) end end
    return d, line, t, char
  end

  do -- the shape: whole balance out 25 s before the logout, the wallet shows a smaller loss
    local d, line = phantom()
    local out = O.RepairRestricted(d)
    eq(out.rebased, 1, "phantom: rebased")
    -- wallet 730000 -> 260000 = -470000; the other flows +90000 -100000 -10000 = -20000; the rest is -450000
    eq(line.amount, -450000, "phantom: the day's wallet change less every other flow")
    eq(#d.other, 4, "phantom: the line stays, shrunk")
    out = O.RepairRestricted(d)
    eq(out.rebased + out.dropped, 0, "phantom: a second run changes nothing"); eq(line.amount, -450000, "phantom: amount after the second run")
  end
  do -- a spend of the whole balance the wallet confirms stays as it is
    local d, line = phantom({ endSnap = 730000 + 90000 - 815000 - 100000 - 10000 + 5000 })
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: a real spend shown by the wallet stays")
  end
  do -- a real spend that is a small part of the balance
    local d, line = phantom({ amount = -50000 })
    O.RepairRestricted(d)
    eq(line.amount, -50000, "phantom look-alike: a small line stays")
  end
  do -- not about the whole balance (half of it)
    local d, line = phantom({ amount = -400000 })
    O.RepairRestricted(d)
    eq(line.amount, -400000, "phantom look-alike: half the balance stays")
  end
  do -- a line more than a tenth above the balance
    local d, line = phantom({ amount = -1000000 })
    O.RepairRestricted(d)
    eq(line.amount, -1000000, "phantom look-alike: a line above the balance stays")
  end
  do -- a positive line follows within ten minutes: a give-back, not a phantom
    local d, line = phantom({ after = { function(t, c) return rec("other", 800000, U, t + 300, c) end } })
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: a give-back line follows")
  end
  do -- no logout near, the gold is not there: nothing to go on
    local d, line = phantom({ stop = false, endSnap = 50000 })
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: no logout near and the gold not seen")
    d, line = phantom({ endSnap = 50000 })
    O.RepairRestricted(d)
    eq(line.amount, -660000, "phantom: the same wallet with a logout near is rebased")
    d, line = phantom({ stop = false })
    O.RepairRestricted(d)
    eq(line.amount, -450000, "phantom: no logout, the gold seen (a quarter of the balance is there): rebased")
    local d2 = phantom({ stop = false, nextDay = 740000 })
    d2.gold["Hero-Realm"][D0 + 1] = nil -- no snapshot of the line's day: the next one proves the gold
    O.RepairRestricted(d2)
    eq(#d2.other, 3, "phantom: no snapshot of the day, the gold proven intact: the line goes")
  end
  do -- the logout was long after
    local d, line = phantom({ stop = (D0 + 1) * DAY + 3600 + 61, endSnap = 50000 })
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: logout 61 s later")
  end
  do -- without the snapshots: no previous one, none of the day and none after
    local d, line = phantom()
    d.gold["Hero-Realm"][D0] = nil
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: no previous snapshot")
    d, line = phantom({ noEnd = true })
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: no snapshot at or after the line")
    d, line = phantom({ noEnd = true, nextDay = 400000 })
    O.RepairRestricted(d)
    eq(line.amount, -815000, "phantom look-alike: the later snapshot does not prove the gold (half is gone)")
  end
  do -- wallet change no loss: the line goes when the gold is intact
    local d = phantom({ endSnap = 730000 + 90000 - 100000 - 10000 + 1000 })
    local out = O.RepairRestricted(d)
    eq(out.dropped, 1, "phantom: the wallet shows no loss, the gold intact: the line goes"); eq(#d.other, 3, "phantom: dropped")
  end
  do -- another character's records and snapshots do not count
    local d, line = phantom()
    d.other[#d.other + 1] = rec("other", -9999999, "Manual", (D0 + 1) * DAY + 4000, "Other-Realm")
    O.RepairRestricted(d)
    eq(line.amount, -450000, "phantom: another character's records are not flows")
  end
  do -- AH flows count: sales, purchases, deposits and cancel fees of the character in the interval
    local d, line, t, char = phantom()
    d.sales[1] = { char = char, t = t + 500, mailT = t + 500, gross = 20000, cut = 1000, depositBack = 500 }
    d.purchases[1] = { char = char, t = t + 600, price = 3000 }
    d.failures[1] = { char = char, t = t + 700, fee = 100, kind = "cancelled" }
    d.postings[1] = { char = char, t = t + 800, deposit = 400, state = "open" }
    d.postings[2] = { char = char, t = t + 800, deposit = 99999, state = "pending" }
    d.postings[3] = { char = char, t = t + 800, deposit = 99999, state = "open", imported = "auctionator" }
    d.archive["2026-01"] = { sales = { { char = char, t = t + 900, gross = 1000, cut = 50 } } }
    O.RepairRestricted(d)
    -- AH net: +19500 -3000 -100 -400 +950 = +16950
    eq(line.amount, -450000 - 16950, "phantom: AH flows are flows of the interval")
  end
  do -- archived lines are repaired too
    local d, line = phantom()
    local archived = { line }
    d.other[2] = nil
    -- the interval's other records live in the archive with the line
    for _, r in ipairs({ d.other[1], d.other[3], d.other[4] }) do archived[#archived + 1] = r end
    d.other = {}
    d.archive["2026-01"] = { other = archived }
    O.RepairRestricted(d)
    eq(line.amount, -450000, "phantom: an archived line is rebased")
  end

  -- ## The load step: a safety copy first, marked, once
  do
    fresh()
    local d = A.DB.Get()
    nextId = 900
    local T = 6000000
    d.other = { rec("other", 700, U, T), rec("loot", 700, "Loot", T + 1), rec("quest", 5, "Quest", T + 9) }
    d.applied.restrictedGold = nil
    d.restrictedFixed = true
    d.restrictedGoldFixed = nil
    A.DB.Init()
    d = A.DB.Get()
    eq(#d.other, 2, "step: the twin line is gone on load"); eq(d.applied.restrictedGold, true, "step: marked done")
    eq(AHLEDGER_BAK and AHLEDGER_BAK.safety ~= nil, true, "step: a safety copy was taken first")
    eq(AHLEDGER_BAK.safety.reason, "before migration", "step: the copy's reason")
    -- a save with nothing to repair takes no copy and still marks
    fresh()
    d = A.DB.Get()
    d.other = { rec("other", 700, U, T), rec("loot", 700, "Loot", T + 5) }
    d.applied.restrictedGold, d.restrictedGoldFixed = nil, nil
    AHLEDGER_BAK = nil
    A.DB.Init()
    eq(#A.DB.Get().other, 2, "step: nothing to repair, nothing changes")
    eq(A.DB.Get().applied.restrictedGold, true, "step: marked when nothing was to do")
    eq(AHLEDGER_BAK == nil or AHLEDGER_BAK.safety == nil, true, "step: no safety copy for nothing")
    eq(A.DB.Get().restrictedGoldFixed, true, "step: the once-per-save flag is set")
    -- what the fixed recorder writes on purpose (a reconcile line, its loot chat line 1 s after) survives a Remigrate
    local dd = A.DB.Get()
    dd.other = { rec("other", 900, U, T + 100), rec("loot", 300, "Loot", T + 101) }
    A.DB.Remigrate()
    eq(#A.DB.Get().other, 2, "rerun: records of the fixed recorder stay")
    eq(A.DB.Get().other[1].amount, 900, "rerun: the line is not shrunk by its loot")
  end
end
