-- FAL-590: the Tooltip Editor's preview row offers eight samples (Gear, BoE, Trade good, Consumable, Recipe, Crate, Mob,
-- Node), each from the player's bags when they carry one; the Herb nodes and Mining nodes lines are one Nodes line and the
-- setting a player had for them is kept.
local ORDER = { "gear", "boe", "trade", "consumable", "recipe", "crate", "mob", "node" }
local LABEL = { gear = "Gear", boe = "BoE", trade = "Trade good", consumable = "Consumable", recipe = "Recipe", crate = "Crate",
  mob = "Mob", node = "Node" }
local FORGE_BRACERS, GORETUSK_RECIPE = 3202, 2697

local function previewText(TE)
  local out, tip = {}, TE.Tooltip()
  for i = 1, tip:NumLines() do
    local fs = _G["FALPreviewTooltipTextLeft" .. i]
    out[#out + 1] = fs and fs:GetText() or ""
  end
  return table.concat(out, "\n")
end

local function sample(TE, key)
  for _, s in ipairs((TE.Samples())) do if s.key == key then return s end end
end

local function selectedKey(TE)
  local list, i = TE.Samples()
  return list[i] and list[i].key
end

-- The button a player sees for a sample: its label, shown in the row under the preview.
local function sampleButton(P, TE, key)
  for i, s in ipairs((TE.Samples())) do
    if s.key == key then
      for _, c in ipairs(P.all({ within = TE.Frame() })) do
        if c.f.teSample == i and c.f:IsVisible() then return c.f end
      end
    end
  end
end

local function reopen(P, TE)
  P.press("close the Tooltip Editor", TE.Close)
  return P.tipEditor()
end

return {
  name = "fal-590-tooltip-editor-samples",
  title = "A player steps through the Tooltip Editor's eight samples, from their bags, and its one Nodes line",
  covers = { "fal-590-tooltip-editor-samples" },
  features = { "Selling", "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T = A.Tooltip

    P.step("the editor's preview row offers Gear, BoE, Trade good, Consumable, Recipe, Crate, Mob and Node")
    local TE = P.tipEditor()
    if not P.expect(TE, "the Tooltip Editor opens") then return end
    local samples = TE.Samples()
    P.eq(#samples, #ORDER, "eight samples")
    for i, key in ipairs(ORDER) do
      P.eq(samples[i] and samples[i].key, key, "sample " .. i .. " is " .. key)
      P.expect(sampleButton(P, TE, key), "the row has a button for " .. LABEL[key])
      P.expect(P.sees(LABEL[key]), "the label " .. LABEL[key] .. " is on screen")
    end
    P.look("the Tooltip Editor's eight samples")

    P.step("each sample is picked with its button and draws its item or unit with its lines")
    for _, key in ipairs(ORDER) do
      P.tipSample(key)
      P.eq(selectedKey(TE), key, key .. " is selected after its button is clicked")
      local text = previewText(TE)
      P.expect(TE.Tooltip():NumLines() > (key == "crate" and 0 or 1), key .. " draws its name and lines", text)
      local s = sample(TE, key)
      if key == "crate" then -- the mock's item data has no Waylaid Crate: the client names it, here it reads Loading
        P.expect(TE.Tooltip():NumLines() > 0, "the crate draws a tooltip")
      elseif s.unit then
        local name = s.unit == "mob" and "Timber Wolf" or "Copper Vein"
        P.expect(text:find(name, 1, true), key .. " shows " .. name, text)
      else
        local name = C_Item.GetItemNameByID(s.id)
        P.expect(name and text:find(name, 1, true), key .. " shows the item's name " .. tostring(name), text)
      end
    end

    P.step("the bags give Gear, Trade good and Consumable; BoE and Recipe fall back to fixed items; the Crate is fixed")
    local function from(key) local s = sample(TE, key); return s and (s.fixed and "fixed" or "bags") end
    P.eq(from("gear"), "bags", "Gear is a soulbound piece the player carries")
    P.eq(from("trade"), "bags", "Trade good is a trade good the player carries")
    P.eq(from("consumable"), "bags", "Consumable is a consumable the player carries")
    P.eq(from("boe"), "fixed", "no BoE in the bags: a fixed sample")
    P.eq(from("recipe"), "fixed", "no recipe in the bags: a fixed sample")
    P.eq(from("crate"), "fixed", "the Crate is always the fixed one")
    P.eq(sample(TE, "boe").id, FORGE_BRACERS, "the fixed BoE is Forest Leather Bracers")
    P.eq(sample(TE, "recipe").id, GORETUSK_RECIPE, "the fixed recipe is Recipe: Goretusk Liver Pie")

    P.step("a BoE piece and a recipe the player picks up take the BoE and Recipe samples next time")
    P.press("close the Tooltip Editor", TE.Close)
    P.game("the client says the bracers bind when equipped", function()
      local info = C_Item.GetItemInfo
      C_Item.GetItemInfo = function(x, ...)
        local r = { info(x, ...) }
        if r[1] and (x == FORGE_BRACERS or tostring(x):find("item:" .. FORGE_BRACERS .. ":", 1, true)) then r[14] = 2 end
        return unpack(r, 1, 17)
      end
    end)
    P.bagAdd(FORGE_BRACERS, 1)
    P.bagAdd(GORETUSK_RECIPE, 1)
    TE = P.tipEditor()
    P.eq(from("boe"), "bags", "the bracers in the bags are the BoE sample")
    P.eq(from("recipe"), "bags", "the recipe in the bags is the Recipe sample")
    P.eq(sample(TE, "boe").id, FORGE_BRACERS, "the BoE sample is the bracers")
    P.eq(sample(TE, "gear").id ~= FORGE_BRACERS, true, "a BoE piece is not also the soulbound Gear sample")
    P.tipSample("boe")
    P.expect(previewText(TE):find("Forest Leather Bracers", 1, true), "the BoE sample draws the bracers", previewText(TE))
    P.tipSample("recipe")
    P.expect(previewText(TE):find("Recipe: Goretusk Liver Pie", 1, true), "the Recipe sample draws the recipe", previewText(TE))

    P.step("the Herb nodes and Mining nodes lines are one Nodes line, in the list under the Node sample")
    P.tipSample("node")
    P.press("list every line", TE.SetOnlyItem, false)
    P.expect(TE.Rows().node, "the list has a Nodes line")
    P.expect(not TE.Rows().nodeHerb and not TE.Rows().nodeOre, "the Herb nodes and Mining nodes lines are gone")
    P.tipLine("node", "always")
    local label = TE.Rows().node.label
    P.eq(label:GetText(), "Nodes", "the one line is named Nodes")
    P.expect(label:IsVisible(), "the Nodes line is on screen in the list")
    P.notSee("Herb nodes: what a gather gives", "no Herb nodes line")
    P.notSee("Mining nodes: what a gather gives", "no Mining nodes line")
    P.expect(previewText(TE):find("Copper Vein", 1, true), "the one Node sample shows a vein", previewText(TE))
    P.tipLine("node", "off")
    P.eq(T.Config().lines.node, "off", "the Nodes line's Off button turns the one line off")
    P.expect(TE.Rows().node.modes.off.selected, "its Off button is marked")
    local off = previewText(TE)
    P.tipLine("node", "always")
    P.expect(#previewText(TE) > #off, "On brings the node lines back into the preview", off)
    P.press("close the Tooltip Editor", TE.Close)

    P.step("a player who had set a node line keeps the setting: the one they changed from On, Herbs first")
    local function saved(herb, ore, order)
      local s = P.db().settings
      s.tooltip.lines.node, s.tooltip.lines.nodeHerb, s.tooltip.lines.nodeOre = nil, herb, ore
      s.tooltip.order = order
      P.game("the saved settings load after the update", A.DB.MigrateSettings, s)
      return s.tooltip
    end
    P.eq(saved("always", "shift").lines.node, "shift", "Herbs On and Mining on Shift: the Nodes line is on Shift")
    P.eq(saved("off", "shift").lines.node, "off", "Herbs Off and Mining on Shift: Herbs come first, Off")
    P.eq(saved("always", "always").lines.node, "always", "both On: the Nodes line is On")
    local t = saved("alt", nil)
    P.eq(t.lines.node, "alt", "only the herb line saved: its setting is kept")
    P.expect(t.lines.nodeHerb == nil and t.lines.nodeOre == nil, "the two old lines are gone from the saved settings")
    t = saved("off", "off", { mobs = { "mobWorth", "nodeHerb", "nodeOre" } })
    P.eq(t.order.mobs[2], "node", "the Nodes line keeps the Herb line's place in a saved order")
    saved("shift", "alt")
    TE = P.tipEditor()
    P.tipSample("node")
    P.press("list every line", TE.SetOnlyItem, false)
    P.expect(TE.Rows().node.modes.shift.selected, "the editor shows the kept setting on the Nodes line")
    P.look("the Nodes line with its kept setting")
  end,
}
