-- Sell chance for an item you have never sold: with no postings of yours, the item tooltip's sell chance reads
-- Auctionator's scans as a unit posted at or under the lowest, first in the queue the market clears
-- (SellChance.ScanChance). A trade good that clears steadily from a deep listing reads 90%, the most the
-- scans alone show, as its Speed line says; an item with two units listed that never clears stays low.
local BUSY, THIN = 2449, 2997 -- Earthroot and Bolt of Woolen Cloth, never posted in the playground

local post
local function install(P)
  if post then return end
  local processor, enums = TooltipDataProcessor, Enum
  TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
  Enum = { TooltipDataType = { Item = 0 } }
  P.A.Tooltip.Install()
  TooltipDataProcessor, Enum = processor, enums
end

-- The game fills the item tooltip and runs the add-on's post call, then the tooltip's next frame.
local function hoverItem(P, id)
  P.game("the game shows the item tooltip", function()
    install(P)
    local tip = GameTooltip
    tip.IsForbidden = function() return false end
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

-- The right side of the tooltip line whose left side starts with label, as the player reads it.
local function right(P, label)
  for _, ln in ipairs(GameTooltip._lines or {}) do
    if P.Ids.plain(ln.text or ""):find(label, 1, true) == 1 then return P.Ids.plain(ln.right or ""), P.Ids.plain(ln.text) end
  end
end

local function pct(s) return tonumber((s or ""):match("(%d+)%%")) end

-- Hourly scan entries { t, units, lowest price } of the last `n` hours: `share` of the units clear each hour while the
-- lowest price rises (Recorder/ScanDiff reads that as units sold or gone).
local function ring(units, share, n)
  local r, now = {}, time()
  for i = 0, n do
    r[#r + 1] = { now - (n - i) * 3600, math.floor(units + 0.5), 100 + (share > 0 and i or 0) }
    units = units * (1 - share)
  end
  return r
end

return {
  name = "fal-sell-chance-inferred",
  title = "A player who never sold Earthroot hovers it: its sell chance follows how fast the AH clears it, and a thin item stays low",
  covers = { "fal-sell-chance-inferred" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local SC = A.SellChance
    local b = SC.Build(P.db(), time())
    if not P.expect(not b.byItem[BUSY] and not b.byItem[THIN], "the player never posted either item in the playground") then return end

    P.step("Auctionator's scans of the last 16 hours: Earthroot clears steadily from a deep listing, the bolt never moves")
    P.game("Auctionator's scans are stored", function()
      local db = P.db()
      db.scanDiff = db.scanDiff or {}
      local house = A.ScanDiff.House()
      db.scanDiff[house] = db.scanDiff[house] or {}
      db.scanDiff[house][BUSY] = ring(2000, 0.03, 16)
      db.scanDiff[house][THIN] = ring(2, 0, 16)
      A.ScanDiff.version = A.ScanDiff.version + 1
      A.Data.Changed(); A.ItemStats.Invalidate()
    end)

    P.step("Settings > Prices and deals > Item tooltip lines: show the sell chance and speed lines")
    P.tipLine("rate", "always")
    P.tipLine("rateSpeed", "always")
    P.escape()

    P.step("hover Earthroot: a steady seller reads the 90% cap")
    hoverItem(P, BUSY)
    local chance, label = right(P, "Sell chance")
    P.expect(label and label:find("inferred", 1, true), "the chance is badged inferred: no sales of the player's own", P.tooltip())
    P.expect((pct(chance) or 0) >= 90, "Earthroot's sell chance in 24h is 90% or more", P.tooltip())
    P.expect(chance and chance:find("(24h)", 1, true), "the chance names its 24 hours", P.tooltip())
    P.expect((right(P, "Speed") or ""):find("inferred", 1, true), "the Speed line reads the same scans", P.tooltip())

    P.step("hover the bolt: two units listed that never cleared stay low")
    hoverItem(P, THIN)
    local thin = right(P, "Sell chance")
    P.expect(thin and (pct(thin) or 100) < 20, "the bolt's sell chance stays under 20%", P.tooltip())
  end,
}
