-- Sniper > Flips (FAL-450): items cheaper on one auction house than they resell for on the other, in both directions,
-- with the profit after the selling AH's cut, the margin, the age of the buy price and a trust level. Low-trust rows
-- stay hidden until the player shows them, and nothing on the list buys: to buy one the player opens the buy-side AH.
local LINEN, RUNECLOTH, MITHRIL = 2589, 14047, 3858

local function plain(P, s) return P.Ids.plain(s or "") end

-- The row of a window list (Lists.lua: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

-- The text of the cell of a list row under the column `key`.
local function cellText(P, list, row, key)
  for i, col in ipairs(list.columns) do
    if col.key == key then
      local c = row.cells and row.cells[i]
      return c and c.fs and plain(P, c.fs:GetText()) or ""
    end
  end
end

return {
  name = "fal-450-cross-ah-flips",
  title = "A Goblinomics player opens Sniper > Flips, reads both directions, shows the low-trust rows, and buys nothing from the list",
  covers = { "fal-450-cross-ah-flips" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local U, M = A.Util, A.Market
    local db = P.db()
    local day = M.DayOf(time())
    local now = time()

    P.game("three items have prices on both auction houses; the flip prices of each are fixed", function()
      local function both(id, home, bw)
        local k = tostring(id)
        db.candles[k], db.candlesBW[k] = {}, {}
        for d = 0, 3 do
          db.candles[k][day - d] = { o = home, h = home, l = home, c = home, n = 3, a = 40 }
          db.candlesBW[k][day - d] = { o = bw, h = bw, l = bw, c = bw, n = 3, a = 12 }
        end
      end
      db.candles, db.candlesBW, db.settings.sniperShowRisky = {}, {}, nil
      both(LINEN, 10000, 6000)      -- buy on Blackwater, sell on the faction AH
      both(RUNECLOTH, 10000, 15000) -- buy on the faction AH, sell on Blackwater
      both(MITHRIL, 100000, 30000)  -- far under its resale price: a bait
      -- the units listed and the age of the Blackwater price of Linen
      db.candlesBW[tostring(LINEN)][day] = { o = 6000, h = 6000, l = 6000, c = 6000, n = 3, a = 42, t = now - 5400 }
      A.Data.Changed()
    end)
    local start = P.mark()

    P.step("open the Sniper and its Flips view")
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    P.click(dp.flipsChip)
    P.expect(dp.flipsChip.selected and dp.flist.frame:IsVisible() and not dp.plist.frame:IsVisible(), "the Flips chip shows the Flips list")
    P.eq(A.UI.Settings().sniperView, "flips", "the view is remembered")
    for _, key in ipairs({ "Item", "Type", "Listed", "Buy", "Net", "Profit", "Margin", "Trust" }) do
      P.see(A.L[key]:upper(), "the Flips list has a " .. key .. " column")
    end

    P.step("the rows are the items that pay, with the profit after the selling AH's cut")
    local data, low = dp:FlipData(), 0
    for _, r in ipairs(data.rows) do if r.trust and r.trust.level == "low" then low = low + 1 end end
    P.eq(#data.rows, 3, "the three items each pay in one direction")
    P.expect(low >= 1, "the bait is rated low-trust")
    P.eq(#dp.flips, 3 - low, "low-trust rows are left out of the list")
    P.eq(dp.flipsHidden, low, "and counted")
    P.look("Sniper Flips, low-trust hidden")
    local linen = rowOf(P, dp.flist, function(d) return d.itemID == LINEN end)
    local rune = rowOf(P, dp.flist, function(d) return d.itemID == RUNECLOTH end)
    if not P.expect(linen and rune, "Linen Cloth and Runecloth are listed") then return end
    local ld, rd = linen.data, rune.data
    P.eq(ld.dir, "toHome", "Linen is bought on Blackwater and sold at home")
    P.eq(rd.dir, "toBW", "Runecloth is bought at home and sold on Blackwater")
    local function coinsOf(v) return plain(P, U.CoinsShort(math.floor(v + 0.5))) end
    P.expect(math.abs(ld.afterCut - 10000 * (1 - U.Cut("faction"))) < 1, "Linen sells for the median less the faction AH cut")
    P.expect(math.abs(rd.afterCut - 15000 * (1 - U.Cut("blackwater"))) < 1, "Runecloth sells for the median less the Blackwater cut")
    P.expect(math.abs(ld.profit - (ld.afterCut - 6000)) < 1 and math.abs(rd.profit - (rd.afterCut - 10000)) < 1,
      "the profit is the price after the cut less the buy price")
    P.eq(cellText(P, dp.flist, linen, "buy"), coinsOf(6000), "Buy shows the Blackwater price of Linen")
    P.eq(cellText(P, dp.flist, linen, "afterCut"), coinsOf(ld.afterCut), "Net shows what it sells for after the cut")
    P.eq(cellText(P, dp.flist, linen, "roi"), string.format("%+.0f%%", ld.roi * 100), "Margin is the profit over the buy price")
    P.expect(math.abs(ld.roi - ld.profit / 6000) < 1e-9, "the margin is profit / buy")
    local typeLinen, typeRune = cellText(P, dp.flist, linen, "typeText"), cellText(P, dp.flist, rune, "typeText")
    P.expect(typeLinen:find("Blackwater", 1, true) == 1 and typeLinen:find("%->") and typeLinen:find("Blackwater$") == nil,
      "Linen's Type reads Blackwater -> the faction AH", typeLinen)
    P.expect(typeRune:find("Blackwater", 1, true) and typeRune:find("Blackwater", 1, true) > 1, "Runecloth's Type reads the faction AH -> Blackwater", typeRune)
    P.eq(cellText(P, dp.flist, linen, "listed"), "42 \194\183 " .. plain(P, U.Ago(5400)), "Listed gives the units and how old the Blackwater price is")
    P.eq(cellText(P, dp.flist, rune, "listed"), "40 \194\183 " .. A.L["today"], "a price of today says today")
    P.expect(cellText(P, dp.flist, linen, "trustScore") ~= "" and cellText(P, dp.flist, linen, "trustScore") ~= nil, "the Trust column shows a level")
    P.expect(plain(P, cellText(P, dp.flist, linen, "trustScore")):find(A.Trust.LEVELS[ld.trust.level].label, 1, true)
      and plain(P, cellText(P, dp.flist, linen, "trustScore")):find(tostring(ld.trust.score), 1, true), "the trust shows its level and score")

    P.step("the row's tooltip says which auction house to buy on")
    local tip = P.hover(linen)
    P.expect(tip and tip:find(plain(P, A.L["To buy it, open the %s and scan there: this price is from an earlier scan."]:format("Blackwater")), 1, true),
      "the tooltip tells the player to open Blackwater and scan", tip)
    P.unhover()

    P.step("Show low-trust adds the bait, best profit first, and Hide low-trust takes it away again")
    P.click(dp.riskyButton)
    P.eq(#dp.flips, 3, "every flip is listed")
    P.eq(dp.flipsHidden, 0, "nothing is hidden")
    P.eq(dp.flips[1].itemID, MITHRIL, "the biggest profit is first")
    P.expect(rowOf(P, dp.flist, function(d) return d.itemID == MITHRIL end), "the low-trust row is on screen")
    P.look("Sniper Flips with low-trust rows")
    P.click(dp.riskyButton)
    P.eq(#dp.flips, 3 - low, "hiding low-trust drops them again")

    P.step("clicking a flip buys nothing, and the Flips view is saved with the setting")
    P.click(rowOf(P, dp.flist, function(d) return d.itemID == LINEN end))
    P.eq(P.calls(nil, start + 1), 0, "no purchase or post call came from the Flips list")
    P.click(dp.picksChip)
    P.expect(dp.plist.frame:IsVisible() and not dp.flist.frame:IsVisible(), "the Deals chip leaves Flips")
    P.eq(A.UI.Settings().sniperView, nil, "Deals is the default view again")
  end,
}
