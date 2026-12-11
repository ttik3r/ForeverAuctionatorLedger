-- Bags > % chip: a player hides the % change in Stash and Sell action with one click, keeps the gold change, and
-- turns it back on. The holdings and Auctionator prices are fixed.
local LINEN, WOOL = 2589, 2592

local function plain(s)
  return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function rowOf(col, id)
  for _, r in ipairs(col.rows) do
    if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
  end
end

-- The rows and type sub-headers of every column that show a %.
local function pctRows(bc)
  local n = 0
  for _, col in ipairs(bc.cols) do
    for _, r in ipairs(col.rows) do
      if r:IsVisible() and plain(r.pct:GetText()) ~= "" then n = n + 1 end
    end
  end
  return n
end

return {
  name = "fal-409-bags-pct-toggle",
  title = "A player hides the % change on the Bags page with the % chip and brings it back",
  covers = { "fal-409-bags-pct-toggle" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local me = A.Util.Char()

    P.step("open Bags and let the login bag scan finish")
    P.open("bags")
    P.wait(4)
    local bc = P.view().pages.bags.columns

    P.step("the saved holdings and Auctionator prices are known")
    P.game("seed the bags and fixed prices", function()
      local now = time()
      local db, adb, api = P.db(), Auctionator.Database, Auctionator.API.v1
      db.inv = { [me] = { bags = { [LINEN] = 10, [WOOL] = 5 }, bank = {}, mail = {},
        t = { bags = now - 60, bank = now - 120, mail = now - 180 } } }
      local current = { [LINEN] = 10000, [WOOL] = 20000 }
      local today = math.floor((now - Auctionator.Constants.SCAN_DAY_0) / 86400)
      local history = { [tostring(LINEN)] = { { 7, 12500 } }, [tostring(WOOL)] = { { 7, 16000 } } }
      local price, priceHistory = api.GetAuctionPriceByItemID, adb.GetPriceHistory
      api.GetAuctionPriceByItemID = function(caller, id) return current[id] or price(caller, id) end
      function adb:GetPriceHistory(key)
        local days = history[tostring(key)]
        if not days then return priceHistory(self, key) end
        local out = {}
        for _, d in ipairs(days) do
          out[#out + 1] = { rawDay = today - d[1], minSeen = d[2], maxSeen = d[2], available = 1 }
        end
        return out
      end
      A.History.Bump()
      A.Data.Changed()
    end)

    P.step("Stash shows the % change by default")
    P.click(bc.viewButtons.stash)
    local bags = bc.cols[1]
    P.expect(bc.pctButton.selected, "the % chip starts on")
    P.hover(bc.pctButton)
    P.expect(P.tooltip():find("Change in percent", 1, true), "the % chip explains itself", P.tooltip())
    P.unhover()
    local linen = rowOf(bags, LINEN)
    P.expect(linen ~= nil, "Linen is listed")
    P.eq(plain(linen.pct:GetText()), "-20.0%", "Linen 7d change")
    local nameW = linen.name:GetWidth()
    P.expect(plain(bags.head.amount:GetText()):find("%", 1, true), "the Bags header shows its %", plain(bags.head.amount:GetText()))

    P.step("hide the % with the chip")
    P.click(bc.pctButton)
    P.eq(A.UI.Settings().bagsNoPct, true, "the hidden % is saved")
    P.expect(not bc.pctButton.selected, "the chip shows off")
    P.eq(pctRows(bc), 0, "no row or type header shows a %")
    P.expect(not plain(bags.head.amount:GetText()):find("%", 1, true), "the Bags header keeps only the gold", plain(bags.head.amount:GetText()))
    local head = plain(bc.total:GetText())
    P.expect(not head:find("%", 1, true) and head:find("7d", 1, true) and head:find("%-%d"), "the headline keeps the gold change", head)
    P.expect(rowOf(bags, LINEN).name:GetWidth() > nameW, "the Linen name gets the freed width")
    P.look("bags stash without the %")

    P.step("Sell action keeps the % hidden")
    P.click(bc.viewButtons.sell)
    P.eq(pctRows(bc), 0, "no Sell action row shows a %")
    P.expect(not plain(bc.total:GetText()):find("%", 1, true), "the Sell action headline has no %", plain(bc.total:GetText()))

    P.step("the window switch still works with the % hidden")
    P.click(bc.windowButtons[1])
    P.eq(bc:Window(), 1, "24h is picked")
    P.expect(bc.windowButtons[1].selected and not bc.pctButton.selected, "the 24h chip is on, the % chip stays off")
    P.click(bc.windowButtons[7])

    P.step("bring the % back")
    P.click(bc.pctButton)
    P.eq(A.UI.Settings().bagsNoPct, nil, "showing the % is the default and is not saved")
    P.click(bc.viewButtons.stash)
    P.eq(plain(rowOf(bags, LINEN).pct:GetText()), "-20.0%", "Linen shows its % again")
    P.expect(plain(bc.total:GetText()):find("%", 1, true), "the headline shows its % again", plain(bc.total:GetText()))
  end,
}
