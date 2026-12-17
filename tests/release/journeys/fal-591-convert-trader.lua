-- FAL-591: the Trader and Full presets of the Tooltip Editor show Convert first ("Worth more as") with no key held, as the
-- first line under the Ledger header, on ore or cloth that sells for more as bars or bolts. Minimal still leaves it out.
local CLOTH, BOLT, RECIPE = 2589, 2996, 2963
local BOLT_NAME = "Bolt of Linen Cloth"

local post
local function hoverItem(P, id)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
  end)
end

-- The tooltip's lines as the player reads them, the right side of a double line after the left.
local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end

-- The line right under the "Ledger" header, and the whole tooltip for the failure message.
local function firstLedgerLine(P)
  local all = rows(P)
  for i, r in ipairs(all) do
    if r:find("^Ledger") then return all[i + 1], table.concat(all, "\n") end
  end
  return nil, table.concat(all, "\n")
end

local function hasRow(P, label)
  for _, r in ipairs(rows(P)) do if r:find(label, 1, true) then return true end end
  return false
end

return {
  name = "fal-591-convert-trader",
  title = "A player picks the Trader, then the Full tooltip preset, and the Worth more as row is the first Ledger line with no key held",
  covers = { "fal-591-convert-trader" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T, TE = A.Tooltip, A.UI.TooltipEditor
    local db = P.db()

    P.step("linen cloth that a two-cloth recipe turns into a bolt worth far more")
    P.game("Bolt of Linen Cloth is a cached one-reagent recipe, and its Auctionator price is ten times what it was", function()
      db.recipes[RECIPE] = { n = BOLT_NAME, o = BOLT, q = 1, r = { { CLOTH, 2 } }, p = "Tailoring" }
      local d, k = P.PG.data, tostring(BOLT)
      for _, e in ipairs(d.hist[k]) do e.minSeen, e.maxSeen = e.minSeen * 10, e.maxSeen * 10 end
      d.cur[k] = d.cur[k] * 10
      Auctionator.Database.db[k] = { m = d.cur[k] }
      A.ItemStats.Invalidate(); A.History.Bump()
    end)
    P.expect(A.Convert.ForItem(CLOTH, time()), "the add-on finds the cloth worth more as the bolt")
    P.eq(T.PresetOf(T.Config()), "minimal", "a fresh config is on the Minimal preset")

    P.step("on Minimal the cloth's tooltip has no Worth more as row")
    hoverItem(P, CLOTH)
    P.expect(not hasRow(P, "Worth more as"), "Minimal leaves Convert first out with no key held", P.tooltip())

    P.step("pick Trader in the Tooltip Editor: Convert first is On, and the cloth's tooltip leads with it")
    P.tipEditor()
    P.press("list every line", TE.SetOnlyItem, false)
    P.click(TE.Presets().trader)
    P.eq(T.PresetOf(T.Config()), "trader", "Trader is the preset now")
    P.expect(TE.Rows().convert.modes.always.selected, "its Convert first line is on On in the list")
    hoverItem(P, CLOTH)
    local first, text = firstLedgerLine(P)
    P.expect(first and first:find("^Worth more as") and first:find(BOLT_NAME, 1, true) and first:find("each net", 1, true),
      "with no key held the first Ledger line is Worth more as the bolt, per unit net", text)

    P.step("pick Full: the same, with no key held")
    P.click(TE.Presets().full)
    P.eq(T.PresetOf(T.Config()), "full", "Full is the preset now")
    P.expect(TE.Rows().convert.modes.always.selected, "its Convert first line is on On in the list")
    hoverItem(P, CLOTH)
    first, text = firstLedgerLine(P)
    P.expect(first and first:find("^Worth more as") and first:find(BOLT_NAME, 1, true) and first:find("each net", 1, true),
      "with no key held the first Ledger line is Worth more as the bolt, per unit net", text)

    P.step("back to Minimal: the row goes again")
    P.click(TE.Presets().minimal)
    hoverItem(P, CLOTH)
    P.expect(not hasRow(P, "Worth more as"), "Minimal shows no Worth more as row", P.tooltip())
    P.escape()
  end,
}
