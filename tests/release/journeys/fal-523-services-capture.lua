-- What a trade keeps of a service (FAL-523): a mage hands over conjured Cinnamon Rolls (Forever's top food rank) and
-- the tip counts as a service; a portal cast after a trade names its spell. The Services helper lists both.

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

return {
  name = "fal-523-services-capture",
  title = "A mage trades conjured Cinnamon Rolls and opens a portal for tips: both count as services",
  covers = { "fal-523-services-capture", "fal-523-services-rows" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local mine, theirMoney, partner = {}, 0, nil -- [slot] = { itemID, count } on the player's side; the partner's gold and name

    local function trade(who, partnerGold, castAfter)
      partner, theirMoney = who, partnerGold
      A.Events.Dispatch("TRADE_SHOW"); A.Events.Dispatch("TRADE_UPDATE"); A.Events.Dispatch("TRADE_ACCEPT_UPDATE")
      A.Events.Dispatch("TRADE_CLOSED"); A.Events.Dispatch("UI_INFO_MESSAGE", 1, "Trade complete.")
      if castAfter then A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", castAfter) end
      theirMoney, mine = 0, {}
    end

    P.game("the trade window: the player's slots, the partner's gold and name", function()
      GetPlayerTradeMoney = function() return 0 end
      GetTargetTradeMoney = function() return theirMoney end
      GetTradePlayerItemLink = function(i) local s = mine[i]; return s and ("|Hitem:" .. s[1] .. "::::|h[x]|h") or nil end
      GetTradeTargetItemLink = function() return nil end
      GetTradePlayerItemInfo = function(i) local s = i ~= 7 and mine[i]; if s then return "Item", "tex", s[2], 1, 1, nil end end
      GetTradeTargetItemInfo = function() return nil end
      TradeFrameRecipientNameText = { GetText = function() return partner end }
    end)
    P.game("Amy gets 20 conjured Cinnamon Rolls for 50s", function()
      mine = { { 22895, 20 } }
      trade("Amy", 5000)
    end)
    P.game("Bob tips 1g and the mage opens Portal: Ironforge", function() trade("Bob", 10000, 11416) end)

    P.step("the trades keep what the service was")
    local recs = P.db().other
    local amy, bob
    for _, r in ipairs(recs) do
      if r.source == "Amy" then amy = r elseif r.source == "Bob" then bob = r end
    end
    P.eq(amy and amy.service, "conjure", "the Cinnamon Rolls trade is a conjure service")
    P.eq(amy and amy.conjured and amy.conjured[22895], 20, "...with the 20 Cinnamon Rolls")
    P.eq(bob and bob.service, "portal", "the portal after Bob's trade tags it")
    P.eq(bob and bob.spell, 11416, "...and names Portal: Ironforge")

    P.step("Services in the Helpers switch lists both")
    A.Data.Changed()
    P.open("helpers")
    local hp = view.pages.helpers
    P.click(hp.switch.services)
    local sv = hp.instances.services
    if not P.expect(sv and sv.frame:IsVisible(), "the switch shows the Services helper") then return end
    P.choose(view.rangeDrop, "7 days")
    P.expect(rowOf(P, sv.services, function(d) return d.id == "conjure" and d.times == 1 end),
      "Overview's Service list has Water and food")
    P.expect(rowOf(P, sv.services, function(d) return d.id == "portal" and d.times == 1 end),
      "Overview's Service list has Portals")
    P.click(sv.pageTabs.conjure)
    P.expect(rowOf(P, sv.services, function(d) return d.id == "conjure:22895" and d.times == 1 end),
      "Water and food lists the Cinnamon Rolls")
    P.click(sv.pageTabs.portal)
    P.expect(rowOf(P, sv.services, function(d) return d.id == "portal:11416" and d.times == 1 end),
      "Portals lists Portal: Ironforge")
    P.look("Services helper with conjured food and a portal")
  end,
}
