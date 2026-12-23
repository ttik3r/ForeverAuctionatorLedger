-- Tests for FAL-538 and FAL-552: the Tooltip Editor's pure parts (presets, labels, samples) and the preview tooltip's skip in the hooks.
-- Loaded by tests/run.lua; the window itself is covered by tests/ui_smoke.lua.
return function(A, eq, fresh, NOW)
  local T = A.Tooltip
  local function itemLines()
    local out = {}
    for _, l in ipairs(T.LINES) do if not l.unit then out[#out + 1] = l end end
    return out
  end

  -- ## Every preset has a mode for every item line, and none for a mob line
  for _, name in ipairs({ "minimal", "trader", "full" }) do
    local p = T.PRESETS[name]
    eq(p ~= nil, true, name .. ": a preset")
    for _, l in ipairs(itemLines()) do
      local m = p.lines[l.key]
      local ok = false
      for _, v in ipairs(T.MODES) do if v == m then ok = true end end
      eq(ok, true, name .. ": " .. l.key .. " has a mode (" .. tostring(m) .. ")")
    end
    for _, key in ipairs({ "mobWorth", "mobMore", "mobSkin", "node" }) do eq(p.lines[key], nil, name .. ": no preset mode for " .. key) end
    local n = 0
    for _ in pairs(p.lines) do n = n + 1 end
    eq(n, #itemLines(), name .. ": no line that is not an item line")
  end

  -- ## Minimal is the defaults (item lines and Last sold / bought)
  local d = T.Defaults()
  for _, l in ipairs(itemLines()) do eq(T.PRESETS.minimal.lines[l.key], d.lines[l.key], "minimal: " .. l.key .. " is its default") end
  eq(T.PRESETS.minimal.lastTrades, d.lastTrades, "minimal: Last sold and last bought as the default")
  eq(T.PRESETS.trader.lastTrades and T.PRESETS.full.lastTrades, true, "trader and full show Last sold and last bought")
  eq(T.PRESETS.trader.lines.rate .. T.PRESETS.trader.lines.sold .. T.PRESETS.trader.lines.owned .. T.PRESETS.trader.lines.sparks,
    "alwaysshiftaltoff", "trader: spot checks")
  eq(T.PRESETS.full.lines.sparks .. T.PRESETS.full.lines.droppedBy, "shiftalt", "full: spot checks")
  eq(T.PRESETS.trader.lines.convert .. T.PRESETS.full.lines.convert, "alwaysalways", "FAL-591: trader and full show Convert first with no key held")

  -- ## PresetOf and ApplyPreset
  fresh()
  local cfg = T.Config()
  eq(T.PresetOf(cfg), "minimal", "a fresh config is Minimal")
  cfg.lines.mobWorth, cfg.lines.mobMore, cfg.lines.node = "off", "always", "alt"
  eq(T.PresetOf(cfg), "minimal", "the mob and node lines don't count")
  cfg.lines.sold = "alt"
  eq(T.PresetOf(cfg), nil, "a changed line matches no preset")
  eq(T.ApplyPreset(cfg, "trader"), true, "apply trader")
  eq(T.PresetOf(cfg), "trader", "trader reads back as trader")
  eq(cfg.lastTrades, true, "trader turns Last sold and last bought on")
  eq(cfg.lines.mobWorth .. cfg.lines.mobMore .. cfg.lines.node, "offalwaysalt", "a preset leaves the mob and node lines")
  T.ApplyPreset(cfg, "full"); eq(T.PresetOf(cfg), "full", "full reads back as full")
  cfg.lastTrades = false
  eq(T.PresetOf(cfg), nil, "Last sold and last bought off no longer matches full")
  eq(T.ApplyPreset(cfg, "nope"), false, "an unknown preset changes nothing")
  T.ApplyPreset(cfg, "minimal"); eq(T.PresetOf(cfg), "minimal", "back to minimal")
  eq(cfg.lastTrades, false, "minimal turns them off")

  -- ## Every line has a short label for the editor's list, the mob and node lines too
  for _, l in ipairs(T.LINES) do eq(type(T.CHIP_LABEL[l.key]) == "string", true, l.key .. ": has a short label") end

  -- ## The editor's mob and node samples draw their lines
  fresh()
  for _, case in ipairs({ { "mob", "mob", "mobWorth" }, { "node", "node", "node" } }) do
    local data, unit, sub = T.SampleUnit(case[1])
    eq(unit, case[2], case[1] .. ": the sample's unit kind")
    eq(type(data and data.name) == "string" and type(sub) == "string", true, case[1] .. ": a name and a second line")
    eq(T.HasLine(data, nil, T.Config(), case[3], NOW, unit), true, case[1] .. ": the sample has " .. case[3])
  end

  -- ## AddBlock marks each row with its line, the header with the verdict, and leaves the hint out
  fresh()
  local c2 = T.Config()
  c2.lines.market, c2.lines.rate = "always", "always"
  local S, Mk = T.Sample(NOW)
  local added = {}
  local tt = { AddLine = function(_, l) added[#added + 1] = l end, AddDoubleLine = function(_, l, r) added[#added + 1] = l .. "|" .. r end,
    NumLines = function() return #added end }
  local marks = {}
  eq(T.AddBlock(tt, S, Mk, c2, {}, NOW, false, marks), true, "a block was added")
  local keys = {}
  for _, m in ipairs(marks) do
    keys[#keys + 1] = m.key
    eq(added[m.line] ~= nil, true, m.key .. ": the mark's line is a tooltip line")
  end
  local joined = table.concat(keys, ",")
  eq(joined:find("verdict", 1, true) == 1, true, "the header carries the verdict: " .. joined)
  eq(joined:find("rate", 1, true) ~= nil and joined:find("market", 1, true) ~= nil, true, "the rows are marked: " .. joined)
  eq(joined:find("hint", 1, true), nil, "the hint row has no mark")
  eq(added[marks[1].line]:find("Ledger", 1, true) ~= nil, true, "the first mark is the header line")

  -- ## FAL-682: each topic under its own "Ledger <topic>" header, the rows indented; Off: the one Ledger header
  eq(T.Defaults().groupHeads, true, "topic headers on by default")
  eq(T.Config({ tooltip = { groupHeads = "x" } }).groupHeads, true, "config repairs the switch")
  local function headsOf(lines)
    local out = {}
    for _, l in ipairs(lines) do if l:find("Ledger", 1, true) then out[#out + 1] = T.Plain(l) end end
    return table.concat(out, ",")
  end
  local function lineOf(key, ms)
    for _, m in ipairs(ms) do if m.key == key then return m.line end end
  end
  eq(headsOf(added):find("^Ledger|") ~= nil and headsOf(added):find(",Ledger Market|", 1, true) ~= nil, true,
    "the advice header reads Ledger and carries the verdict, Market has its own header: " .. headsOf(added))
  local mkLine = lineOf("market", marks)
  eq(added[mkLine]:sub(1, #T.HEAD_INDENT), T.HEAD_INDENT, "a row is indented under its header")
  local gh = lineOf("groupHeads", marks)
  eq(gh ~= nil and T.Plain(added[gh]):find("^Ledger Market|") ~= nil and gh < lineOf("rate", marks), true,
    "the Market header is marked groupHeads, above its rows")
  c2.groupHeads = false
  added, marks = {}, {}
  T.AddBlock(tt, S, Mk, c2, {}, NOW, false, marks)
  eq(headsOf(added):find("^Ledger|") ~= nil and headsOf(added):find("Ledger Market", 1, true) == nil, true,
    "Off: the one Ledger header: " .. headsOf(added))
  eq(added[lineOf("market", marks)]:sub(1, #T.HEAD_INDENT) ~= T.HEAD_INDENT, true, "Off: the rows are not indented")
  eq(lineOf("groupHeads", marks), nil, "Off: no topic header to mark")
  c2.groupHeads = true

  -- ## The saved order of a block (FAL-552): filled, mended, followed by the rows, moved by MoveLine
  local function keysOf(rows)
    local out = {}
    for _, r in ipairs(rows) do out[#out + 1] = r.key end
    return table.concat(out, ",")
  end
  local function defaultKeys(g)
    local out = {}
    for _, l in ipairs(T.LINES) do if l.group == g then out[#out + 1] = l.key end end
    return out
  end
  fresh()
  local oc = T.Config()
  eq(oc.order, nil, "a fresh config saves no order")
  for _, g in ipairs(T.GROUPS) do
    eq(table.concat(T.OrderOf(oc, g.key), ","), table.concat(defaultKeys(g.key), ","), g.key .. ": a block without a saved order follows T.LINES")
  end
  eq(T.OrderIsDefault(oc), true, "no saved order is the default")
  T.MoveLine(oc, "convert", "verdict")
  local before = oc.order.advice
  eq(oc.order.market, nil, "a move saves the order of its own block only")
  T.Config()
  eq(oc.order.advice, before, "a valid order is kept as it is (no new table each refresh)")
  local settings = { tooltip = { order = { advice = { "convert", "nope", "verdict", "convert", "market", 7 }, gone = { "verdict" }, market = "x" } } }
  local mended = T.Config(settings).order
  eq(table.concat(mended.advice, ","), "convert,verdict,runnerUp,disenchant",
    "unknown, repeated, other-block and non-string keys are dropped; a missing one follows the line it follows in T.LINES")
  eq(mended.market, nil, "a block saved as a non-table is dropped: it follows T.LINES")
  eq(mended.gone, nil, "a block that no longer exists is dropped")
  eq(table.concat(T.Config({ tooltip = { order = { advice = { "disenchant", "verdict" } } } }).order.advice, ","),
    "disenchant,convert,verdict,runnerUp", "lines added since the save go in after their T.LINES neighbour, not at the end")
  eq(table.concat(T.Config({ tooltip = { order = { advice = { [1] = "convert", [3] = "disenchant", [4] = "runnerUp", [5] = "verdict" } } } }).order.advice, ","),
    "convert,disenchant,runnerUp,verdict", "a saved order with a hole is mended, its keys kept in their places")
  eq(T.Config({ tooltip = { order = 5 } }).order, nil, "an order that is not a table is dropped")

  -- every line on, no saved order: the rows come in T.LINES order
  fresh()
  local ac = T.AllOn(T.Config())
  ac.verdictAt = "line"
  ac.lines.runnerUp = "off" -- it sits in the verdict row
  local Sa, Mka = T.Sample(NOW)
  local seenKey, gotKeys = {}, {}
  for _, r in ipairs(T.BuildLines(Sa, Mka, ac, {}, NOW)) do
    if not seenKey[r.key] and r.key ~= "hint" then seenKey[r.key] = true; gotKeys[#gotKeys + 1] = r.key end
  end
  local wantKeys = {}
  for _, l in ipairs(T.LINES) do if seenKey[l.key] then wantKeys[#wantKeys + 1] = l.key end end
  eq(#gotKeys > 5, true, "the sample shows many lines: " .. table.concat(gotKeys, ","))
  eq(table.concat(gotKeys, ","), table.concat(wantKeys, ","), "the default rows follow T.LINES order")

  -- the runner-up moved before the verdict still sits in the verdict row only
  fresh()
  local rc = T.Config()
  rc.verdictAt, rc.lines.verdict, rc.lines.runnerUp = "line", "always", "always"
  local function count(rows, key)
    local n = 0
    for _, r in ipairs(rows) do if r.key == key then n = n + 1 end end
    return n
  end
  local plain = T.BuildLines(Sa, Mka, rc, {}, NOW)
  eq(count(plain, "runnerUp"), 0, "the runner-up has no row of its own beside the verdict")
  eq(T.MoveLine(rc, "runnerUp", "verdict"), true, "the runner-up moves before the verdict")
  local moved = T.BuildLines(Sa, Mka, rc, {}, NOW)
  eq(count(moved, "runnerUp"), 0, "moved first, it still has no row of its own")
  local vrow
  for _, r in ipairs(moved) do if r.key == "verdict" then vrow = r end end
  eq(vrow and vrow.right and #vrow.right > 0, true, "the verdict row carries the runner-up")
  eq(count(T.BuildLines(Sa, Mka, rc, {}, NOW, nil, { all = true }), "runnerUp"), 0, "nor in the edit view")
  rc.lines.verdict = "shift"
  eq(count(T.BuildLines(Sa, Mka, rc, {}, NOW), "runnerUp"), 1, "with the verdict hidden the runner-up has its own row")

  fresh()
  local mc = T.Config()
  mc.lines.rate, mc.lines.market, mc.lines.marketVolatility, mc.lines.sold = "always", "always", "always", "always"
  local S2, Mk2 = T.Sample(NOW)
  local function built(c) return keysOf(T.BuildLines(S2, Mk2, c, {}, NOW)) end
  eq(built(mc):find("rate.*market.*marketVolatility.*sold") ~= nil, true, "the default order: " .. built(mc))
  eq(T.MoveLine(mc, "marketVolatility", "rate"), true, "volatility moves before the sell chance")
  eq(built(mc):find("marketVolatility.*rate.*market.*sold") ~= nil, true, "the rows follow the new order: " .. built(mc))
  eq(T.OrderIsDefault(mc), false, "a moved line is no longer the default order")
  eq(T.MoveLine(mc, "rate", "market", true), true, "the sell chance moves after the market value")
  eq(built(mc):find("marketVolatility.*market.*rate.*sold") ~= nil, true, "after: " .. built(mc))
  local o = table.concat(mc.order.market, ",")
  eq(o:find("marketVolatility,rateSpeed,rateStop,market,rate,", 1, true) == 1, true, "the hidden lines between keep their places: " .. o)
  eq(T.MoveLine(mc, "rate", "sold"), false, "a line does not move into another block")
  eq(T.MoveLine(mc, "rate", "nope"), false, "nor next to an unknown line")
  eq(T.MoveLine(mc, "rate", "rate"), false, "nor next to itself")
  eq(T.MoveLine(mc, "market", "rate"), false, "nothing moves when it already sits there")
  eq(table.concat(mc.order.market, ","), o, "a refused move changes nothing")
  eq(T.PresetOf(mc), nil, "the moved config is not a preset (its modes changed)")
  T.ApplyPreset(mc, "minimal")
  eq(T.PresetOf(mc), "minimal", "the order does not count for a preset")
  eq(table.concat(mc.order.market, ","), o, "a preset leaves the order")
  local hand = { lines = T.Defaults().lines, hint = true, verdictAt = "line" }
  hand.lines.rate = "always"
  eq(built(hand):find("verdict", 1, true) == 1, true, "a config without an order builds in T.LINES order: " .. built(hand))

  -- ## The edit view: hidden lines come dimmed with their mode, the first row only
  fresh()
  local ec = T.Config()
  ec.lines.market, ec.lines.rate, ec.lines.sold, ec.lines.owned = "always", "alt", "off", "shift"
  local on = T.AllOn(ec)
  eq(on.lines.sold .. ec.lines.sold .. tostring(on.period == ec.period), "alwaysofftrue", "AllOn turns every line on in a copy, the rest as it is")
  local S3, Mk3 = T.Sample(NOW)
  local rows = T.BuildLines(S3, Mk3, ec, {}, NOW, nil, { all = true })
  local byKey = {}
  for _, r in ipairs(rows) do if r.first then byKey[r.key] = r end end
  eq(rows.header and rows.header.key, "verdict", "the verdict sits on the header")
  eq(rows.header.mode .. tostring(rows.header.dim), "alwaysnil", "a shown header is not dimmed")
  eq(byKey.market and byKey.market.mode .. tostring(byKey.market.dim) .. byKey.market.group, "alwaysnilmarket", "a shown line has its mode and block")
  eq(byKey.rate and byKey.rate.mode .. tostring(byKey.rate.dim), "alttrue", "a line waiting for Alt comes dimmed")
  eq(byKey.sold and byKey.sold.mode .. tostring(byKey.sold.dim), "offtrue", "an off line comes dimmed")
  local soldRows = 0
  for _, r in ipairs(rows) do if r.key == "sold" then soldRows = soldRows + 1 end end
  eq(soldRows, 1, "a dimmed line shows its first row only")
  local full = T.BuildLines(S3, Mk3, T.AllOn(ec), {}, NOW)
  local fullSold = 0
  for _, r in ipairs(full) do if r.key == "sold" then fullSold = fullSold + 1 end end
  eq(byKey.sold.more, fullSold - 1, "more counts the rows left out")
  eq(byKey.hint and byKey.hint.mode .. tostring(byKey.hint.dim), "alwaysnil", "the hint shows, lines wait for keys")
  eq(keysOf(T.BuildLines(S3, Mk3, ec, {}, NOW)):find("sold", 1, true), nil, "without the edit view an off line stays out")
  ec.hint = false
  local nohint = T.BuildLines(S3, Mk3, ec, {}, NOW, nil, { all = true })
  eq(nohint[#nohint].key .. nohint[#nohint].mode .. tostring(nohint[#nohint].dim), "hintofftrue", "a hint switched off comes dimmed and off")
  ec.hint = true
  for k in pairs(ec.lines) do ec.lines[k] = "always" end
  local none = T.BuildLines(S3, Mk3, ec, {}, NOW, nil, { all = true })
  eq(none[#none].key .. tostring(none[#none].dim), "hinttrue", "with nothing hidden the hint still comes, dimmed")
  eq(T.HasLine(S3, Mk3, ec, "sold", NOW), true, "the sample has sales")
  eq(T.HasLine(S3, Mk3, ec, "crate", NOW), false, "the sample is no crate")
  eq(T.HasLine(S3, Mk3, ec, "mobWorth", NOW), false, "a mob line is not on an item")

  -- the edit view's marks: dimmed rows drawn grey, each row and the hint marked with mode and block
  fresh()
  local dc = T.Config()
  dc.lines.sold = "off"
  local drawn, colours = {}, {}
  local dt = { AddLine = function(_, l) drawn[#drawn + 1] = l end,
    AddDoubleLine = function(_, l, r, lr) drawn[#drawn + 1] = l .. "|" .. tostring(r); colours[#drawn] = lr end,
    NumLines = function() return #drawn end }
  local dm = {}
  T.AddBlock(dt, S3, Mk3, dc, {}, NOW, nil, dm, { all = true })
  local soldMark, hintMark
  for _, m in ipairs(dm) do
    if m.key == "sold" then soldMark = m end
    if m.key == "hint" then hintMark = m end
  end
  eq(soldMark and soldMark.mode .. tostring(soldMark.dim) .. soldMark.group, "offtruetrades", "the off line is marked dimmed in its block")
  eq(colours[soldMark.line], 0.5, "the dimmed row is drawn grey")
  eq(drawn[soldMark.line]:find("|cff", 1, true), nil, "without its colour codes")
  eq(hintMark ~= nil, true, "the hint row is marked in the edit view")
  -- FAL-682: a topic whose rows are all dimmed (Trades: every line Off) has its header drawn grey too; the advice one
  -- ("Ledger"), with the verdict shown, stays lit
  local tradesAt, adviceAt
  for i, l in ipairs(drawn) do
    if l:find("^Ledger Trades|") then tradesAt = i end
    if T.Plain(l):find("^Ledger|") then adviceAt = i end
  end
  eq(tradesAt ~= nil and colours[tradesAt], 0.5, "the all-dimmed Trades header is grey")
  eq(adviceAt ~= nil and colours[adviceAt] == nil and drawn[adviceAt]:find("|cff", 1, true) ~= nil, true, "the advice header keeps its colour")

  -- ## The fixed sample items (UI/TooltipEditor.lua TE.FIXED: BoE green 3202, vendor recipe 2697, Peacebloom 2447, the
  -- Apprentice Herbs crate 248682) are in the shipped Classic data; the soulbound Cruel Barb 5191 is not (the drop data
  -- skips Binds when picked up), nor is Superior Mana Potion 13443
  do -- read in a bare table: A.RecipeData and A.DropData stay unbuilt for the tests that check it
    local real = FAL
    FAL = {}
    dofile("ForeverAuctionatorLedger/Source/Data/RecipeSources.lua")
    local recipes = FAL.RecipeDataBuild().recipes
    FAL = {}
    dofile("ForeverAuctionatorLedger/Source/Data/DropSources.lua")
    local drops = FAL.DropDataBuild()
    FAL = real
    eq(recipes[2697] and recipes[2697][3], "v", "the fixed recipe is a vendor recipe in the shipped data")
    local found = false
    for _, id in ipairs(drops.ids) do if id == 3202 then found = true end end
    eq(found, true, "the fixed BoE green is in the shipped drop data")
    local crate = A.CrateData.CRATES[248682]
    eq(crate ~= nil, true, "the fixed crate is a shipped crate")
    eq(crate and crate.bundles[1][1], 2447, "the fixed herb is in that crate's bundles")
  end

  -- ## The preview tooltip gets no block from the hooks
  fresh()
  local c3 = T.Config()
  c3.lines.sold, c3.lines.verdict = "always", "always"
  c3.lastTrades = true
  A.DB.Get().sales[1] = { id = 1, t = NOW - 100, qty = 2, gross = 200, cut = 10, itemID = 100, itemName = "Foo", char = "A-R" }
  A.ItemStats.Invalidate()
  local function hooked(skip)
    local texts = {}
    local tip = { GetItem = function() return "Foo", "|cffffffff|Hitem:100::::::::70:::::|h[Foo]|h|r" end, Show = function() end,
      AddLine = function(_, l) texts[#texts + 1] = l end, AddDoubleLine = function(_, l, r) texts[#texts + 1] = l .. "|" .. tostring(r) end }
    if skip then T.SkipTooltip(tip) end
    T.Process(tip, nil)
    return table.concat(texts, "\n")
  end
  eq(hooked(false):find("Ledger", 1, true) ~= nil, true, "a regular tooltip gets the block")
  eq(hooked(true), "", "the preview tooltip gets nothing from the hook")
end
