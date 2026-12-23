-- Live AH prices to SkillUp Forever's routes (FAL-501). With SkillUp Forever 1.24 loaded (mocked by its public API), a
-- commodity search at the auction house gives it the cheapest unit price at which 5 of other sellers' units are listed
-- (ObservePrices): a bait listing of one or two units and the player's own units never set it, and a reagent with fewer
-- than 5 units listed sends nothing.
local LINEN, WOOL = 2589, 2592

return {
  name = "fal-501-skillup-live-prices",
  title = "A player searches reagents at the AH and SkillUp Forever's routes get the price that covers a real quantity",
  covers = { "fal-501-skillup-live-prices" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local observed, saved = {}, {}
    local listings = {
      [LINEN] = { { unitPrice = 10, quantity = 1, numOwnerItems = 0 }, { unitPrice = 12, quantity = 2, numOwnerItems = 0 },
        { unitPrice = 50, quantity = 20, numOwnerItems = 20 }, { unitPrice = 104, quantity = 40, numOwnerItems = 0 } },
      [WOOL] = { { unitPrice = 300, quantity = 3, numOwnerItems = 0 } },
    }

    P.game("SkillUp Forever 1.24 is loaded; the auctioneer holds bait, the player's own and other sellers' Linen Cloth", function()
      SkillUpForever = { API = {
        version = 1,
        ObservePrices = function(caller, prices) observed[#observed + 1] = { caller = caller, prices = prices }; return true end,
        Subscribe = function() return function() end end,
      } }
      A.SkillUp.Reset()
      local C = C_AuctionHouse
      for _, n in ipairs({ "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo" }) do saved[n] = C[n] end
      C.GetNumCommoditySearchResults = function(id) return #(listings[id] or {}) end
      C.GetCommoditySearchResultInfo = function(id, i) return listings[id] and listings[id][i] end
    end)

    P.step("the player searches Linen Cloth: SkillUp gets 104 each, where 5 of other sellers' units are listed")
    P.ah(true)
    P.event("COMMODITY_SEARCH_RESULTS_UPDATED", LINEN)
    P.eq(#observed, 1, "the search's answer goes to SkillUp once")
    local got = observed[1]
    P.eq(got and got.caller, "ForeverAuctionatorLedger", "under the Ledger's name")
    P.eq(got and got.prices[LINEN], 104, "the bait units at 10 and 12 and the player's own at 50 don't set the price")

    P.step("the player searches Wool Cloth with only 3 units listed: SkillUp gets nothing")
    P.event("COMMODITY_SEARCH_RESULTS_UPDATED", WOOL)
    P.eq(#observed, 1, "too few units for a real price: nothing sent")

    P.step("Use SkillUp Forever off: a search sends nothing")
    P.game("the player turns Use SkillUp Forever off", function() A.UI.Settings().useSkillUp = false end)
    P.event("COMMODITY_SEARCH_RESULTS_UPDATED", LINEN)
    P.eq(#observed, 1, "nothing sent while it is off")

    P.game("SkillUp Forever unloads; the auctioneer is back to normal", function()
      A.UI.Settings().useSkillUp = nil
      SkillUpForever = nil
      A.SkillUp.Reset()
      for n, f in pairs(saved) do C_AuctionHouse[n] = f end
    end)
    P.ah(false)
  end,
}
