-- Tests for kept items (Source/Ledger/Kept.lua, AHL-211): the marks, the bag advisor's Keep group, the tooltip's KEEP
-- word, /fal kept and the export string.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local K, SA, T, X = A.Kept, A.SellAdvisor, A.Tooltip, A.Export
  local names = { [100] = "beta", [101] = "Alpha", [102] = "gamma" }
  local realNameOf = A.Market.NameOf
  A.Market.NameOf = function(id) return names[id] end

  -- ## Marks: account-wide by item ID
  fresh()
  local db = A.DB.Get()
  eq(K.Is(db, 100), false, "nothing kept on a new save")
  eq(K.Set(db, 100, true, NOW), true, "marking changes"); eq(K.Is(db, 100), true, "marked")
  eq(db.kept[100], NOW, "the mark holds when it was made")
  eq(K.Set(db, 100, true), false, "marking twice changes nothing")
  eq(K.Set(db, "100", true), false, "only item IDs are marked")
  eq(K.Toggle(db, 100), false, "toggle lets it go"); eq(K.Is(db, 100), false, "let go")
  K.Set(db, 100, true); K.Set(db, 101, true); K.Set(db, 102, true); K.Set(db, 999, true)
  eq(table.concat(K.List(db), ","), "101,100,102,999", "listed by name, case-insensitive, unnamed items last")
  eq(K.Clear(db), 4, "clear says how many went"); eq(#K.List(db), 0, "nothing kept after clear")
  eq(K.Clear(db), 0, "clearing nothing")

  -- ## The bag advisor: kept items go to a Keep group after the ways, outside the total and the unpriced count
  local function item(id, count, v) return { itemID = id, count = count, verdict = v } end
  local items = {
    item(1, 2, { best = "ah", net = 1000 }),
    item(2, 1, { best = "vendor", net = 50 }),
    item(3, 3, { best = "ah", net = 400 }),
    item(4, 1, nil),
    item(5, 1, nil),
  }
  items[3].kept, items[5].kept = true, true
  local R = SA.Group(items)
  eq(#R.groups, 3, "AH, vendor and Keep")
  eq(R.groups[3].action, SA.KEEP, "Keep comes after the ways")
  eq(R.total, 2050, "kept items stay out of the total")
  eq(R.unpriced, 1, "a kept item without a price is not counted as unpriced")
  local keep = SA.KeepGroup(R)
  eq(keep == R.groups[3], true, "KeepGroup finds it")
  eq(#keep.items, 2, "kept items listed, priced or not"); eq(keep.count, 4, "kept units")
  eq(keep.total, 1200, "the Keep total is what they are worth at their best way")
  eq(keep.items[1].itemID, 3, "priced kept item first"); eq(keep.items[2].total, 0, "an unpriced kept item is worth 0")
  for _, g in ipairs(R.groups) do
    if g.action ~= SA.KEEP then
      for _, it in ipairs(g.items) do eq(it.kept, nil, "no kept item in " .. g.action) end
    end
  end
  eq(SA.KeepGroup(SA.Group({ item(1, 1, { best = "ah", net = 1 }) })), nil, "nothing kept: no Keep group")

  -- A mark regroups the last pass at once, without reading the bags, and tells the listeners
  for _, it in ipairs(items) do it.kept = nil end
  local last = SA.Group(items)
  last.items, last.skipped, last.t, last.ah = items, { count = 0 }, NOW, "faction"
  local realState, realListeners = SA.state.result, SA.listeners
  SA.state.result, SA.listeners = last, {}
  local got
  SA.Subscribe(function(r) got = r end)
  K.Set(db, 1, true)
  eq(got ~= nil and got == SA.state.result, true, "listeners get the regrouped result")
  eq(SA.KeepGroup(got) and SA.KeepGroup(got).items[1].itemID, 1, "the marked item moved to Keep")
  eq(got.total, 50 + 1200, "and left the total")
  eq(got.skipped == last.skipped and got.ah == "faction", true, "skips and AH carried over")
  local units = {}
  for _, it in ipairs(got.items) do units[it.itemID] = (units[it.itemID] or 0) + (it.count or 1) end
  for _, it in ipairs(items) do eq(units[it.itemID], it.count, "regroup keeps the units of item " .. it.itemID) end
  K.Set(db, 1, false)
  eq(SA.KeepGroup(SA.state.result), nil, "let go: back in its way")
  eq(SA.state.result.total, 2000 + 50 + 1200, "back in the total")
  SA.state.result, SA.listeners = realState, realListeners

  -- ## Tooltip: a kept item says KEEP, with no runner-up and no convert hint
  eq(T.VerdictWord(T.KEPT):find("KEEP", 1, true) ~= nil, true, "the KEEP word")
  local cfg = T.Config({})
  cfg.lines.runnerUp, cfg.lines.convert = "always", "always"
  K.Set(db, 100, true)
  A.ItemStats.Invalidate()
  local S = T.Gather({ itemID = 100, name = "beta" }, nil, cfg, NOW)
  eq(S.verdict == T.KEPT, true, "a kept item's verdict is KEEP")
  local lines = T.BuildLines(S, nil, cfg, true, NOW)
  eq(lines.header and lines.header.text:find("KEEP", 1, true) ~= nil, true, "KEEP on the header")
  for _, l in ipairs(lines) do
    eq(l.key ~= "runnerUp" and l.key ~= "convert", true, "no sell advice line for a kept item (" .. l.key .. ")")
  end
  cfg.verdictAt = "line"
  local found
  for _, l in ipairs(T.BuildLines(S, nil, cfg, true, NOW)) do if l.key == "verdict" then found = l.text .. " " .. l.right end end
  eq(found and found:find("Sell verdict", 1, true) ~= nil and found:find("KEEP", 1, true) ~= nil, true, "on its own line: Sell verdict KEEP")
  cfg.lines.verdict = "off"
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict, nil, "verdict off: no KEEP")
  cfg.lines.verdict = "always"
  K.Set(db, 100, false)
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict ~= T.KEPT, true, "let go: no KEEP")

  -- ## /fal kept
  local said = {}
  local realPrint = A.Print
  A.Print = function(m) said[#said + 1] = m end
  A.SlashHandler("kept")
  eq(said[#said]:find("nothing kept", 1, true) ~= nil, true, "empty list says how to keep")
  A.SlashHandler("kept 101")
  eq(K.Is(db, 101), true, "kept by item ID"); eq(said[#said]:find("keeping Alpha", 1, true) ~= nil, true, "names the item")
  A.SlashHandler("kept |cffffffff|Hitem:102::::::::70:::::|h[gamma]|h|r")
  eq(K.Is(db, 102), true, "kept by link")
  A.SlashHandler("kept")
  eq(said[#said], "kept (2): Alpha, gamma", "lists the kept items by name")
  A.SlashHandler("kept 101")
  eq(K.Is(db, 101), false, "the same item again lets it go"); eq(said[#said]:find("no longer keeping Alpha", 1, true) ~= nil, true, "says so")
  A.SlashHandler("kept nosuchitem")
  eq(said[#said]:find("/fal kept", 1, true) ~= nil, true, "unknown item: usage")
  A.SlashHandler("kept CLEAR")
  eq(K.Is(db, 102), false, "clear lets everything go"); eq(said[#said], "1 kept items released", "clear says how many")
  A.Print = realPrint

  -- ## Saved with the export string, merged on import, kept by Erase records
  K.Set(db, 100, true, NOW); K.Set(db, 101, true, NOW)
  local str = X.Build(db, NOW)
  local parsed = assert(X.Parse(str))
  eq(parsed.data.kept and parsed.data.kept[100], NOW, "the export string holds the marks")
  fresh()
  db = A.DB.Get()
  K.Set(db, 102, true, NOW)
  X.Merge(db, parsed.data)
  eq(K.Is(db, 100) and K.Is(db, 101) and K.Is(db, 102), true, "a merge import adds the marks to the ones here")
  A.DB.EraseRecords()
  eq(K.Is(A.DB.Get(), 100), true, "erasing records keeps the marks")

  -- ## Targets' keep rows (FAL-226): units below the keep are held back from the sell ways, outside the totals
  fresh()
  db = A.DB.Get()
  local TG, me = A.Targets, A.Util.Char()
  local function stock(bags, bank, other)
    db.inv = { [me] = { bags = bags, bank = bank or {}, mail = {} } }
    if other then db.inv.Alt = { bags = {}, bank = other, mail = {} } end
    A.Data.Changed()
  end
  local ah = { best = "ah", net = 100 }
  local function pass(count)
    local list = SA.HoldBack(db, { item(100, count, ah) }, NOW)
    return list, SA.Group(list)
  end
  stock({ [100] = 6 })
  local list, G = pass(6)
  eq(G.total, 600, "no keep row: everything sells")
  eq(SA.KeepGroup(G), nil, "no keep row: no Keep group")
  TG.SetKeep(db, 100, 5)
  stock({ [100] = 6 }, nil, { [100] = 2 })
  list, G = pass(6)
  eq(#list, 2, "a surplus splits the stack")
  eq(G.total, 300, "keep 5, 2 elsewhere, 6 in bags: 3 to sell")
  eq(SA.KeepGroup(G).count, 3, "and 3 held back"); eq(SA.KeepGroup(G).total, 300, "held worth shown outside the total")
  eq(G.groups[1].count, 3, "the surplus keeps its way")
  stock({ [100] = 6 }, nil, { [100] = 9 })
  list, G = pass(6)
  eq(G.total, 600, "more held elsewhere than the keep: all 6 sell"); eq(SA.KeepGroup(G), nil, "nothing held back")
  stock({ [100] = 3 })
  list, G = pass(3)
  eq(G.total, 0, "under the keep: nothing sells"); eq(SA.KeepGroup(G).count, 3, "all of it is held")
  eq(list[1].held, true, "marked held")
  stock({ [100] = 5 })
  list, G = pass(5)
  eq(G.total, 0, "bag units == keep, nothing elsewhere: nothing sells"); eq(SA.KeepGroup(G).count, 5, "all 5 held")
  -- a keep mark and its release regroup the held units too
  stock({ [100] = 6 }, nil, { [100] = 2 })
  list, G = pass(6)
  G.items, G.skipped, G.t, G.ah = list, { count = 0 }, NOW, "faction"
  local realRes, realLis = SA.state.result, SA.listeners
  SA.state.result, SA.listeners = G, {}
  K.Set(db, 100, true)
  eq(SA.state.result.total, 0, "marked kept: all 6 in Keep"); eq(SA.KeepGroup(SA.state.result).count, 6, "6 kept")
  K.Set(db, 100, false)
  eq(SA.state.result.total, 300, "released: the surplus 3 sells again"); eq(SA.KeepGroup(SA.state.result).count, 3, "3 still held for Targets")
  SA.Regroup(db)
  eq(SA.state.result.total, 300, "regrouping twice does not double the held units")
  -- a keep row change regroups the last pass at once, without a new scan
  TG.SetKeep(db, 100, nil)
  eq(SA.state.result.total, 600, "keep row cleared: all 6 sell at once"); eq(SA.KeepGroup(SA.state.result), nil, "nothing held")
  TG.SetKeep(db, 100, 4)
  eq(SA.state.result.total, 400, "keep 4, 2 elsewhere: 4 sell at once"); eq(SA.KeepGroup(SA.state.result).count, 2, "2 held")
  local gone = TG.AddSet(db, "Gone", "2000-01-01")
  TG.SetKeep(db, 100, 5, { set = gone })
  eq(SA.state.result.total, 600, "moved into an ended set: all 6 sell at once")
  TG.EditSet(db, gone, nil, "2999-01-01")
  eq(SA.state.result.total, 300, "its set edited to a live day: the keep holds again, 3 sell at once")
  eq(SA.KeepGroup(SA.state.result).count, 3, "3 held")
  TG.EditSet(db, gone, nil, "2000-01-01")
  eq(SA.state.result.total, 600, "its set edited back to an ended day: all 6 sell at once")
  TG.EditSet(db, gone, nil, "2999-01-01")
  eq(SA.state.result.total, 300, "live again: 3 sell")
  TG.RemoveSet(db, gone)
  eq(SA.state.result.total, 600, "set removed with its keep row: all 6 sell at once, no bag event")
  eq(SA.KeepGroup(SA.state.result), nil, "nothing held after the set is gone")
  TG.SetKeep(db, 100, 5)
  eq(SA.state.result.total, 300, "keep 5 again: 3 sell")
  SA.state.result, SA.listeners = realRes, realLis
  -- a bound copy and a free one of the item: the held units come off the first entry, then the next
  stock({ [100] = 5 })
  list, G = SA.HoldBack(db, { item(100, 3, ah), item(100, 2, ah) }, NOW), nil
  local sold, held = 0, 0
  for _, it in ipairs(list) do if it.held then held = held + it.count else sold = sold + it.count end end
  eq(held, 5, "keep 5 holds 5 across two entries"); eq(sold, 0, "none sold")
  -- an ended set no longer holds items back; an active one does
  TG.SetKeep(db, 100, nil)
  local sid = TG.AddSet(db, "Old night", "2000-01-01")
  TG.SetKeep(db, 100, 5, { set = sid })
  stock({ [100] = 3 })
  list, G = pass(3)
  eq(G.total, 300, "ended set: sellable again")
  TG.SetKeep(db, 100, nil)
  sid = TG.AddSet(db, "Tonight", date("%Y-%m-%d", NOW))
  TG.SetKeep(db, 100, 5, { set = sid })
  list, G = pass(3)
  eq(G.total, 0, "active set: held back")
  -- the Sniper's stock cap does not count
  TG.SetKeep(db, 100, nil)
  TG.SetCap(db, 10)
  list, G = pass(3)
  eq(G.total, 300, "the stock cap holds nothing back")
  TG.SetCap(db, 0)
  -- tooltip: KEEP at or under the keep, the normal verdict above it
  TG.SetKeep(db, 100, 5)
  A.ItemStats.Invalidate()
  stock({ [100] = 5 })
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict, T.KEPT, "have == keep: KEEP")
  stock({ [100] = 3 })
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict, T.KEPT, "have < keep: KEEP")
  stock({ [100] = 6 })
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict ~= T.KEPT, true, "have > keep: the normal verdict")
  stock({})
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict ~= T.KEPT, true, "have 0 with a row: the normal verdict")
  TG.SetKeep(db, 100, nil)
  stock({ [100] = 3 })
  eq(T.Gather({ itemID = 100 }, nil, cfg, NOW).verdict ~= T.KEPT, true, "no row: the normal verdict")

  A.Market.NameOf = realNameOf
  fresh(); A.Data.Changed()
end
