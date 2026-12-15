-- Tests for FAL-538: the tooltip editor's pure parts (presets, chips) and the preview tooltip's skip in the hooks.
-- Loaded by tests/run.lua; the panel itself is covered by tests/ui_smoke.lua.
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
    for _, key in ipairs({ "mobWorth", "mobMore", "mobSkin", "nodeHerb", "nodeOre" }) do eq(p.lines[key], nil, name .. ": no preset mode for " .. key) end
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

  -- ## PresetOf and ApplyPreset
  fresh()
  local cfg = T.Config()
  eq(T.PresetOf(cfg), "minimal", "a fresh config is Minimal")
  cfg.lines.mobWorth, cfg.lines.mobMore, cfg.lines.nodeHerb = "off", "always", "alt"
  eq(T.PresetOf(cfg), "minimal", "the mob and node lines don't count")
  cfg.lines.sold = "alt"
  eq(T.PresetOf(cfg), nil, "a changed line matches no preset")
  eq(T.ApplyPreset(cfg, "trader"), true, "apply trader")
  eq(T.PresetOf(cfg), "trader", "trader reads back as trader")
  eq(cfg.lastTrades, true, "trader turns Last sold and last bought on")
  eq(cfg.lines.mobWorth .. cfg.lines.mobMore .. cfg.lines.nodeHerb, "offalwaysalt", "a preset leaves the mob and node lines")
  T.ApplyPreset(cfg, "full"); eq(T.PresetOf(cfg), "full", "full reads back as full")
  cfg.lastTrades = false
  eq(T.PresetOf(cfg), nil, "Last sold and last bought off no longer matches full")
  eq(T.ApplyPreset(cfg, "nope"), false, "an unknown preset changes nothing")
  T.ApplyPreset(cfg, "minimal"); eq(T.PresetOf(cfg), "minimal", "back to minimal")
  eq(cfg.lastTrades, false, "minimal turns them off")

  -- ## The chip table, per switch position
  local function state(mode, view)
    local checked, dim, tag = T.ChipState(mode, view)
    return tostring(checked) .. "," .. tostring(dim) .. "," .. tostring(tag)
  end
  eq(state("always", "always"), "true,false,nil", "No key: a line on no key is ticked")
  eq(state("shift", "always"), "false,false,Shift", "No key: a Shift line is unticked and tagged")
  eq(state("alt", "always"), "false,false,Alt", "No key: an Alt line is unticked and tagged")
  eq(state("off", "always"), "false,false,nil", "No key: an off line is unticked")
  eq(state("shift", "shift"), "true,false,nil", "Shift: a Shift line is ticked")
  eq(state("always", "shift"), "true,true,On", "Shift: an always line is ticked, dimmed and tagged On")
  eq(state("alt", "shift"), "false,false,Alt", "Shift: an Alt line is unticked, tagged Alt")
  eq(state("off", "shift"), "false,false,nil", "Shift: an off line is unticked")
  eq(state("alt", "alt"), "true,false,nil", "Alt: an Alt line is ticked")
  eq(state("always", "alt"), "true,true,On", "Alt: an always line is ticked, dimmed and tagged On")
  eq(state("shift", "alt"), "false,false,Shift", "Alt: a Shift line is tagged Shift")
  for _, view in ipairs(T.VIEWS) do
    eq(T.ChipClick(view, view), "off", view .. ": a click on a line under this key turns it off")
    for _, mode in ipairs(T.MODES) do
      if mode ~= view then eq(T.ChipClick(mode, view), view, view .. ": a click on a " .. mode .. " line moves it here") end
    end
    eq(T.VIEW_LABEL[view] ~= nil and T.VIEW_HEAD[view] ~= nil, true, view .. ": has a label and a heading")
  end
  for _, l in ipairs(itemLines()) do eq(type(T.CHIP_LABEL[l.key]) == "string", true, l.key .. ": has a chip label") end
  eq(T.CHIP_LABEL.mobWorth, nil, "no chip for a mob line"); eq(T.CHIP_LABEL.nodeOre, nil, "no chip for a node line")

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

  -- ## The fixed sample items (UI/TooltipPreview.lua TP.FIXED: BoE green 3202, vendor recipe 2697, Light Leather 2318) are in the shipped Classic data
  do -- read in a bare table: A.RecipeData and A.DropData stay unbuilt for the tests that check it
    local real = AHLedger
    AHLedger = {}
    dofile("ForeverAuctionatorLedger/Source/Data/RecipeSources.lua")
    local recipes = AHLedger.RecipeDataBuild().recipes
    AHLedger = {}
    dofile("ForeverAuctionatorLedger/Source/Data/DropSources.lua")
    local drops = AHLedger.DropDataBuild()
    AHLedger = real
    eq(recipes[2697] and recipes[2697][3], "v", "the fixed recipe is a vendor recipe in the shipped data")
    local found = false
    for _, id in ipairs(drops.ids) do if id == 3202 then found = true end end
    eq(found, true, "the fixed BoE green is in the shipped drop data")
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
