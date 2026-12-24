-- The Market page's AH switch (AGB-550): a player flips the list from their faction's AH to Blackwater and reads the
-- Blackwater price in the list and the opened item, with the AH's cut; an item the Blackwater scans never saw says so; the
-- pick is saved and flipping back restores the faction AH's prices.

local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function itemRow(mv, key)
  for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" and r.key == key then return r end end
end

return {
  name = "agb-550-market-blackwater",
  title = "A player switches the Market page to Blackwater and reads its prices, its cut and the items it has no data for",
  covers = { "agb-550-market-blackwater" },
  features = { "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    P.open("market")
    local mv = P.view().pages.market
    local keys = {}
    for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" then keys[#keys + 1] = r.key end end
    if not P.expect(#keys >= 2, "Market lists at least two items") then return end
    local seen, blind = keys[1], keys[2]

    P.step("the player is on the faction AH and sees its price for the first item")
    local factionPrice = itemRow(mv, seen).price
    P.eq(mv.ah, "faction", "the page starts on the faction AH")

    P.game("our scans at the Blackwater AH priced the first item over two days, and never saw the second", function()
      local day = A.Market.DayOf(time())
      P.db().candlesBW = { [seen] = {
        [day - 1] = { o = 91000, h = 93000, l = 90000, c = 92000, n = 3, a = 10 },
        [day] = { o = 92000, h = 99000, l = 91000, c = 97000, n = 3, a = 8 } } }
      P.db().weeksBW = nil
      A.History.Bump()
      A.Data.Changed()
    end)

    P.step("the player clicks Blackwater in the switch above the list")
    P.click({ text = "Blackwater", within = mv.results.frame })
    P.eq(mv.ah, "blackwater", "the page reads Blackwater")
    P.eq(A.UI.Settings().marketAH, "blackwater", "the pick is saved")
    P.eq(itemRow(mv, seen).price, 97000, "the list shows the Blackwater price")
    P.expect(itemRow(mv, seen).price ~= factionPrice, "the Blackwater price is not the faction AH's")
    P.eq(itemRow(mv, blind).noBlackwater, true, "the item without Blackwater data is marked")

    P.step("the player opens the item with Blackwater prices")
    P.click({ text = itemRow(mv, seen).displayName, within = mv.results.frame })
    P.eq(mv.sel, seen, "the item is opened")
    local head = plain(mv.detail.valueFS:GetText())
    P.expect(head:find("Blackwater", 1, true) and head:find("AH cut 15%", 1, true) and head:find("After cut", 1, true),
      "the value line names Blackwater, its 15% cut and the value after it", head)
    P.look("Market item at Blackwater")

    P.step("the player opens the item Blackwater has no data for")
    P.click({ text = itemRow(mv, blind).displayName, within = mv.results.frame })
    P.eq(mv.sel, blind, "the item without data is opened")
    P.eq(plain(mv.detail.priceFS:GetText()), "no Blackwater price", "the header says there is no Blackwater price")
    P.expect(plain(mv.detail.chart.spec and mv.detail.chart.spec.message or ""):find("No Blackwater prices recorded", 1, true),
      "the chart says why it is empty")
    P.look("Market item without Blackwater data")

    P.step("the player clicks the faction AH again")
    P.click({ text = "Faction AH", within = mv.results.frame })
    P.eq(mv.ah, "faction", "the page reads the faction AH")
    P.eq(A.UI.Settings().marketAH, nil, "the saved pick is the faction AH again")
    P.eq(itemRow(mv, seen).price, factionPrice, "the faction AH's price is back")
  end,
}
