-- Tests for FAL-545: the mob and node tooltip lines (Skinning, Herbs and Mining have a line each): the builders' rows and
-- counts, which lines each tooltip kind takes, and the world object hook. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local T, F, U = A.Tooltip, A.Farming, A.Util
  local PRICE = { [1] = 100, [2] = 50, [3] = 1000, [4] = 7, [5] = 900, [6] = 800, [7] = 700 }
  local function price(id) return PRICE[id] or 0 end
  local function money(c) return U.CoinsShort(U.Round(c)) end
  local function rec(t, id, o)
    return { t = t, char = "A", itemID = id, qty = o.qty or 1, source = o.source, sourceName = o.name, guid = o.guid,
      zone = "Z1", subzone = "S1", gather = o.gather }
  end
  local function rowText(r) return (r.text or "") .. " " .. (r.right or "") end
  local function has(rows, part)
    for _, r in ipairs(rows) do if rowText(r):find(part, 1, true) then return true end end
    return false
  end
  local function keys(lines)
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = l.key end
    return table.concat(out, ",")
  end

  -- ## the lines: mob lines are unit = "mob", node lines unit = "node", every other line has none
  local unitOf = {}
  for _, l in ipairs(T.LINES) do unitOf[l.key] = l.unit end
  eq(unitOf.mobWorth .. unitOf.mobMore .. unitOf.mobSkin, "mobmobmob", "the mob lines")
  eq(unitOf.node, "node", "the node line")
  eq(unitOf.verdict, nil, "an item line has no unit")
  for _, key in ipairs({ "mobWorth", "mobSkin", "node" }) do eq(T.Defaults().lines[key], "always", key .. " is On by default") end
  eq(T.Defaults().lines.mobMore, "shift", "mobMore keeps waiting for Shift")

  -- ## a mob with four corpses, three skinned (four kinds of skin)
  local loot = {}
  for i = 1, 4 do
    loot[#loot + 1] = rec(100 * i, 1, { source = "mob", name = "Boar", guid = "b" .. i })
    if i > 1 then
      loot[#loot + 1] = rec(100 * i + 1, 3 + (i - 2), { source = "mob", name = "Boar", guid = "b" .. i, gather = "skin", qty = 2 })
    end
  end
  loot[#loot + 1] = rec(900, 4, { source = "mob", name = "Boar", guid = "b2", gather = "skin" }) -- a second skin of one corpse
  loot[#loot + 1] = rec(901, 2, { source = "mob", name = "Boar", guid = "b3", gather = "skin" })
  local boar = F.Mobs(loot, {}, { price = price })[1]
  eq(boar.kills, 4, "four kills"); eq(boar.skinned, 3, "three skinned")
  local skin = T.MobSkinText(boar)
  local total = 0
  for _, d in pairs(boar.skins) do total = total + d.value end
  eq(skin[1].text:find("Skinning", 1, true) ~= nil, true, "the Skinning row")
  eq(skin[1].right, money(total / 3) .. " |cff9d9d9d(3 skinned)|r", "per skin: the skins' value over the corpses skinned, and the count")
  eq(#skin, 1 + T.MOB_DROPS_SHOWN, "the Skinning row and the best three skins")
  -- the skin worth the most: item 3 (2 x 1000 on one corpse), seen on 1 of 3 skinned corpses
  eq(skin[2].right, money(boar.skins[3].value / 3), "the best skin: its value over the corpses skinned")
  eq(skin[2].text:find("33%", 1, true) ~= nil, true, "and on how many of them it came: " .. skin[2].text)
  eq(T.MobSkinText(nil), nil, "no mob, no row")
  local unskinned = F.Mobs({ rec(1, 1, { source = "mob", name = "Wolf", guid = "w1" }) }, {}, { price = price })[1]
  eq(T.MobSkinText(unskinned), nil, "a mob never skinned has no Skinning row")

  -- skinning left mobMore, which keeps the next drops and the coin
  local more = T.MobMoreText(boar)
  eq(more, nil, "one drop only and no coin: nothing more to show")
  local many = {}
  for id = 1, 7 do many[#many + 1] = rec(10 + id, id, { source = "mob", name = "Ape", guid = "a1" }) end
  many[#many + 1] = rec(30, 2, { source = "mob", name = "Ape", guid = "a1", gather = "skin" })
  local ape = F.Mobs(many, { { t = 12, char = "A", amount = 50, source = "Ape" } }, { price = price })[1]
  more = T.MobMoreText(ape)
  eq(more ~= nil and not has(more, "Skinning"), true, "mobMore has no skinning")
  eq(has(more, "Coin a kill"), true, "mobMore keeps the coin")
  eq(#more >= 1 + 3, true, "and the next drops")

  -- ## nodes
  local nloot = {
    rec(1000, 1, { source = "node", name = "Peacebloom", guid = "p1", gather = "herb" }),
    rec(1001, 2, { source = "node", name = "Peacebloom", guid = "p1", gather = "herb" }),
    rec(1010, 1, { source = "node", name = "Peacebloom", guid = "p2", gather = "herb", qty = 2 }),
    rec(1100, 1, { source = "node", name = "Peacebloom", guid = "p3", gather = "herb" }),
    rec(1200, 5, { source = "node", name = "Peacebloom", guid = "p4", gather = "herb" }),
    rec(2000, 6, { source = "node", name = "Copper Vein", guid = "c1", gather = "ore" }),
  }
  local nodes = F.Nodes(nloot, { price = price })
  local byName = {}
  for _, n in ipairs(nodes) do byName[n.name] = n end
  local herb, ore = byName.Peacebloom, byName["Copper Vein"]
  local rows = T.NodeText(herb)
  eq(rows[1].text, "|cff9d9d9dPer gather|r", "the first row is Per gather")
  eq(rows[1].right, money(herb.value / 4) .. " |cff9d9d9d(4 gathers)|r", "the average and the gathers: " .. rows[1].right)
  eq(#rows, 1 + T.MOB_DROPS_SHOWN, "then the best three items")
  eq(rows[2].right, money(herb.items[5].value / 4), "the item worth the most a gather: its value over the gathers")
  eq(rows[2].text:find("25%", 1, true) ~= nil, true, "and how often a gather gave it (1 of 4): " .. rows[2].text)
  eq(rows[3].text:find("75%", 1, true) ~= nil, true, "item 1 came on 3 of 4 gathers: " .. rows[3].text)
  eq(rows[3].right, money(herb.items[1].value / 4), "its share of a gather")
  eq(T.NodeText(ore)[1].right, money(800) .. " |cff9d9d9d(1 gather)|r", "one gather is singular")
  eq(T.NodeText(nil), nil, "no node, no row")

  -- ## each tooltip kind takes its own lines
  local cfg = T.Defaults()
  eq(keys(T.BuildLines(herb, nil, cfg, {}, NOW, "node")), "node,node,node,node", "a herb node: Per gather and three items")
  eq(keys(T.BuildLines(ore, nil, cfg, {}, NOW, "node")), "node,node", "an ore node: the same line, Per gather and its one item")
  eq(keys(T.BuildLines(boar, nil, cfg, {}, NOW, "mob")), "mobWorth,mobWorth,mobSkin,mobSkin,mobSkin,mobSkin",
    "a skinned mob with no key: Per kill and Skinning show, nothing waits")
  eq(keys(T.BuildLines(ape, nil, cfg, {}, NOW, "mob")), "mobWorth,mobWorth,mobWorth,mobWorth,mobSkin,mobSkin,hint",
    "a mob with more to show: Per kill and Skinning, mobMore waits and the hint says so")
  eq(keys(T.BuildLines(ape, nil, cfg, { shift = true }, NOW, "mob")),
    "mobWorth,mobWorth,mobWorth,mobWorth,mobMore,mobMore,mobMore,mobMore,mobMore,mobSkin,mobSkin",
    "a mob with Shift: its rows in line order, skinning last, and no node line")
  cfg.lines.node = "shift"
  local held = T.BuildLines(herb, nil, cfg, {}, NOW, "node")
  eq(keys(held), "hint", "Shift: the line waits and the hint says so")
  eq(keys(T.BuildLines(herb, nil, cfg, { shift = true }, NOW, "node")):find("node", 1, true) == 1, true, "held: the rows show")
  eq(keys(T.BuildLines(ore, nil, cfg, {}, NOW, "node")), "hint", "the ore node waits for Shift too")
  cfg.lines.node = "off"
  eq(keys(T.BuildLines(herb, nil, cfg, { shift = true }, NOW, "node")), "", "Off: nothing")
  -- an item tooltip never takes a mob or node line
  local item = T.BuildLines({ soldQty = 0, lostQty = 0, boughtQty = 0, depositLost = 0 }, nil, T.Defaults(), { shift = true, alt = true }, NOW)
  for _, l in ipairs(item) do eq(unitOf[l.key], nil, "the item tooltip has no mob or node row: " .. l.key) end

  -- ## the world object hook: the node lines on the tooltip of a node you gathered, nothing on a unit, an item or another title
  do
    fresh(); local db = A.DB.Get()
    db.loot = {}
    for i = 1, 3 do
      db.loot[#db.loot + 1] = { t = NOW - 100 + i, char = "A", itemID = 2589, qty = 1, source = "node", sourceName = "Peacebloom",
        guid = "p" .. i, gather = "herb" }
    end
    A.Data.Changed()
    local ready, timer, combat = A.DB.ready, C_Timer, InCombatLockdown
    A.DB.ready, C_Timer, InCombatLockdown = true, nil, nil -- the build runs at once
    local function tip(title, o)
      o = o or {}
      local t = { lines = {}, shown = 0 }
      function t:GetName() return "FalNodeTip" end
      function t:IsForbidden() return false end
      function t:GetUnit() if o.unit then return o.unit, "mouseover" end end
      function t:GetItem() if o.item then return "Linen Cloth", "|Hitem:2589|h" end end
      function t:NumLines() return #self.lines end
      function t:AddLine(l) self.lines[#self.lines + 1] = l end
      function t:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. " " .. r end
      function t:Show() self.shown = self.shown + 1 end
      _G.FalNodeTipTextLeft1 = { GetText = function() return title end }
      return t
    end
    local function text(t) return table.concat(t.lines, "\n") end
    local t = tip("Peacebloom")
    T.ProcessNode(t)
    eq(text(t):find("Ledger", 1, true) ~= nil and text(t):find("Per gather", 1, true) ~= nil and text(t):find("(3 gathers)", 1, true) ~= nil, true,
      "a node you gathered: the Ledger header and Per gather: " .. text(t))
    eq(text(t):find(T.HeadText("mobs", "node"), 1, true) ~= nil and text(t):find("Ledger Mobs", 1, true) == nil, true,
      "FAL-682: a node's header names Nodes, not Mobs: " .. text(t))
    eq(t.shown, 1, "the tooltip is shown again to fit the rows")
    local n = #t.lines
    T.ProcessNode(t)
    eq(#t.lines, n, "a second call on the same fill adds nothing")
    t = tip("Peacebloom", { unit = "Peacebloom" }); T.ProcessNode(t); eq(#t.lines, 0, "a tooltip with a unit is no node")
    t = tip("Peacebloom", { item = true }); T.ProcessNode(t); eq(#t.lines, 0, "a tooltip with an item is no node")
    t = tip("Briarthorn"); T.ProcessNode(t); eq(#t.lines, 0, "a node never gathered: no block")
    t = tip(nil); T.ProcessNode(t); eq(#t.lines, 0, "no title: no block")
    t = tip(42); T.ProcessNode(t); eq(#t.lines, 0, "a title that is no string: no block")
    t = tip("Peacebloom"); t.GetUnit = function() error("odd tooltip") end; T.ProcessNode(t); eq(#t.lines, 0, "a tooltip that errors: no block, no error")
    t = tip("Peacebloom"); t.GetItem = nil; T.ProcessNode(t); eq(#t.lines, 0, "a tooltip with no GetItem: no block")
    t = tip("Peacebloom"); T.SkipTooltip(t); T.ProcessNode(t); eq(#t.lines, 0, "the editor's preview tooltip is left alone")
    t = tip("Peacebloom"); local button = {}; function t:GetOwner() return button end; T.ProcessNode(t)
    eq(#t.lines, 0, "a tooltip a button or list row owns (an item name in a list) is no node")
    do -- a client without RefreshData: a hover before the build was ready gets its block from the next key change
      local own, gt = A.Farming.OwnNode, GameTooltip
      t = tip("Peacebloom"); function t:IsShown() return true end
      _G.GameTooltip = t
      A.Farming.OwnNode = function() return nil, false end
      T.ProcessNode(t)
      eq(#t.lines, 0, "the build not ready: no block on the hover")
      A.Farming.OwnNode = own
      T.OnModifier(nil, "LSHIFT")
      eq(text(t):find("Per gather", 1, true) ~= nil, true, "no RefreshData: the key change adds the block: " .. text(t))
      local n2 = #t.lines
      T.OnModifier(nil, "LSHIFT")
      eq(#t.lines, n2, "a second key change adds it no second time")
      _G.GameTooltip = gt
    end
    A.Modules.Set("tooltip", false)
    t = tip("Peacebloom"); T.ProcessNode(t); eq(#t.lines, 0, "the tooltip module off: no block")
    A.Modules.Set("tooltip", true)
    T.Config().lines.node = "off"
    t = tip("Peacebloom"); T.ProcessNode(t); eq(#t.lines, 0, "the Nodes line Off: no block")
    T.Config().lines.node = "always"
    A.DB.ready, C_Timer, InCombatLockdown = ready, timer, combat
  end
end
