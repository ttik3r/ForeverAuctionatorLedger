-- An item you never posted and no scan covers reads "no data yet" on its tooltip's Sell chance line, not a percent
-- from the average of everything you posted; once Auctionator's scans cover it, the line reads the scans' chance.
local THIN = 2997 -- Bolt of Woolen Cloth, never posted in the playground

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

-- Hourly scan entries { t, units, lowest price } of the last `n` hours: `share` of the units clear each hour.
local function ring(units, share, n)
  local r, now = {}, time()
  for i = 0, n do
    r[#r + 1] = { now - (n - i) * 3600, math.floor(units + 0.5), 100 + (share > 0 and i or 0) }
    units = units * (1 - share)
  end
  return r
end

return {
  name = "fal-558-sell-chance-no-data",
  title = "A player hovers an item no one ever posted and no scan covers: the sell chance says no data yet; the scans then give it a chance",
  covers = { "fal-558-sell-chance-no-data" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local b = A.SellChance.Build(P.db(), time())
    if not P.expect(not b.byItem[THIN], "the player never posted the bolt in the playground") then return end

    P.step("Settings > Prices and deals > Item tooltip lines: show the sell chance line")
    P.tipLine("rate", "always")
    P.escape()

    P.step("hover the bolt: nothing of the player's and no scan behind it")
    hoverItem(P, THIN)
    local chance, label = right(P, "Sell chance")
    P.expect(chance == "no data yet", "the Sell chance line reads no data yet, not a percent: " .. tostring(chance), P.tooltip())
    P.expect(label and not label:find("estimate", 1, true), "and carries no estimate badge: " .. tostring(label), P.tooltip())

    P.step("Auctionator's scans of the last 16 hours now cover the bolt")
    P.game("Auctionator's scans are stored", function()
      local db = P.db()
      db.scanDiff = db.scanDiff or {}
      local house = A.ScanDiff.House()
      db.scanDiff[house] = db.scanDiff[house] or {}
      db.scanDiff[house][THIN] = ring(200, 0.03, 16)
      A.ScanDiff.version = A.ScanDiff.version + 1
      A.Data.Changed(); A.ItemStats.Invalidate()
    end)
    hoverItem(P, THIN)
    chance, label = right(P, "Sell chance")
    P.expect(chance and chance:find("%d+%%") and chance:find("(24h)", 1, true), "the line reads a percent for 24h: " .. tostring(chance), P.tooltip())
    P.expect(label and label:find("inferred", 1, true), "badged inferred, from the scans", P.tooltip())
  end,
}
