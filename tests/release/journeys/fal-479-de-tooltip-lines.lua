-- The item tooltip's Ledger block reads in two columns: labels left, amounts right, one fact per line. The Disenchant
-- lines show each result's icon in its quality colour, its count and chance, and its value after the AH cut, so the rows
-- add up to the total, and "beats" keeps the runner-up's value.
local SWORD = 15210

local post
local function hoverItem(P, id)
  P.press("hold Shift", P.PG.setMods, true, false, false)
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

-- Copper in a money string with coin icons (what the player reads as 22g 36s 5c).
local function copperOf(raw)
  local total = 0
  local unit = { Gold = 10000, Silver = 100, Copper = 1 }
  for n, kind in (raw or ""):gmatch("(%d+)|TInterface\\MoneyFrame\\UI%-(%a+)Icon") do total = total + tonumber(n) * unit[kind] end
  return total
end

local function plainLeft(P, ln) return P.Ids.plain(ln.text or "") end

-- The tooltip's lines below the "Ledger" title.
local function ledgerLines()
  local out, on = {}, false
  for _, ln in ipairs(GameTooltip._lines or {}) do
    if on then out[#out + 1] = ln end
    if (ln.text or ""):find("Ledger", 1, true) and not on then on = true end
  end
  return out
end

return {
  name = "fal-479-de-tooltip-lines",
  title = "A player holds Shift over disenchantable gear: labels on the left, amounts on the right, and each material's icon, count, chance and value after the cut",
  covers = { "fal-479-de-tooltip-lines" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local IS = A.ItemStats

    P.game("the lines that are Off by default are put on Shift", function()
      local l = A.Tooltip.Config().lines
      l.rate, l.marketLowest, l.owned, l.vendorPrice, l.runnerUp = "shift", "shift", "shift", "shift", "shift"
      IS.Invalidate()
    end)

    P.step("hold Shift over the Raider Shortsword")
    hoverItem(P, SWORD)
    local lines = ledgerLines()
    P.expect(#lines > 6, "the Ledger block has its lines", P.tooltip())

    P.step("every fact is one line: a grey label on the left, its amount on the right")
    local want = { "Market value", "Volatility", "Listed", "Trend 1d", "AH lowest", "Sell chance", "Owned", "AH net" }
    for _, label in ipairs(want) do
      local ln
      for _, l in ipairs(lines) do if plainLeft(P, l):find(label, 1, true) == 1 then ln = l break end end
      if P.expect(ln, "a " .. label .. " row shows", P.tooltip()) then
        P.expect(ln.right and P.Ids.plain(ln.right) ~= "", label .. " has its amount on the right", tostring(ln.right))
        P.expect(not (ln.text:find("MoneyFrame", 1, true) or ln.text:find("%d%%") or ln.text:find("/day", 1, true)), label .. "'s left side carries no amount", ln.text)
        P.expect(ln.text:find("^|cff9d9d9d"), label .. "'s label is grey", ln.text)
      end
    end

    P.step("the Disenchant header carries the value, one row per material follows")
    local d = IS.Destroy({ itemID = SWORD, link = select(2, C_Item.GetItemInfo(SWORD)) }, time())
    if not P.expect(d and d.net and d.mats and #d.mats >= 2, "the sword has a Disenchant value with materials") then return end
    local header, mats = nil, {}
    for i, l in ipairs(lines) do
      if plainLeft(P, l):find("^Disenchant %(") then
        header = l
        for j = i + 1, #lines do
          if lines[j].text:find("^    |T%d+:0|t ") then mats[#mats + 1] = lines[j] else break end
        end
        break
      end
    end
    if not P.expect(header, "a Disenchant row shows", P.tooltip()) then return end
    P.eq(copperOf(header.right), d.net, "the header's amount, on the right, is the value after the AH cut")
    P.eq(#mats, #d.mats, "one row for each material")

    P.step("each material: its icon, its name in its quality colour, count and chance, and what it is worth after the cut")
    local sum = 0
    for i, m in ipairs(d.mats) do
      local row = mats[i]
      if row then
        local name = C_Item.GetItemNameByID(m.id)
        local color = ITEM_QUALITY_COLORS[C_Item.GetItemQualityByID(m.id)].hex
        color = color:sub(1, 2) == "|c" and color or "|c" .. color
        P.expect(row.text:find(color .. name .. "|r", 1, true), name .. " is drawn in its quality colour", row.text)
        P.expect(row.text:find("|T" .. C_Item.GetItemIconByID(m.id) .. ":0|t", 1, true), name .. " has its icon", row.text)
        local lo, hi = m.low or m.qty, m.high or m.qty
        local count = lo == hi and tostring(lo) or (lo .. "-" .. hi)
        P.expect(P.Ids.plain(row.text):find(count .. "x " .. math.floor(m.chance * 100 + 0.5) .. "%", 1, true), name .. " shows its count and chance", P.Ids.plain(row.text))
        P.expect(not row.text:find("MoneyFrame", 1, true), name .. " has no unit price on the left", row.text)
        local value = copperOf(row.right)
        local expected = math.floor(m.price * (m.qty or (lo + hi) / 2) * m.chance * (1 - A.Util.Cut(d.ah)) + 0.5)
        P.eq(value, expected, name .. "'s amount is its expected value after the AH cut")
        sum = sum + value
      end
    end
    P.expect(math.abs(sum - d.net) <= #d.mats, "the rows add up to the total", sum .. " vs " .. d.net)

    P.step("\"beats\" names the runner-up with its value")
    local beats
    for _, l in ipairs(lines) do if l.text:find("beats", 1, true) then beats = l break end end
    if P.expect(beats, "a verdict row says what Disenchant beats", P.tooltip()) then
      local v = A.SellAdvisor.ForItem({ itemID = SWORD, link = select(2, C_Item.GetItemInfo(SWORD)), name = C_Item.GetItemNameByID(SWORD), held = "bags" }, time())
      P.expect(v and v.runnerNet and v.runnerNet > 0, "the verdict has a runner-up value")
      P.eq(copperOf(beats.text), v and v.runnerNet, "the runner-up's value is on the label")
      P.expect(copperOf(beats.right) > 0, "the margin is on the right", beats.right)
    end
    P.look("the Ledger tooltip block", { GameTooltip })
  end,
}
