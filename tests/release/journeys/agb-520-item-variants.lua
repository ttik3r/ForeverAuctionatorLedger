-- AGB-520: the playground's auction house keeps an item's level and random suffix the way the client does. A key made with
-- (id, ilvl, suffix) round-trips, an item search returns only the listings of that level and suffix, and the Undercut scan
-- judges each variant of one gear item against its own listings, with the mock's own data (nothing is stubbed but the
-- player's auctions).

local function plain(P, s) return P.Ids.plain(s or "") end

return {
  name = "agb-520-item-variants",
  title = "A player's auctions of one gear item at different item levels and suffixes are each judged against their own listings",
  covers = { "agb-474-undercut-scan" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local U = A.Util
    local L = A.L
    local TUNIC = 15127
    local VARIANTS = { { 14, 7 }, { 14, 3 }, { 18, 7 } } -- item level, suffix

    P.ah(true)
    local C = C_AuctionHouse
    P.step("the client's keys carry the item level and suffix, and a search returns that variant's listings only")
    local cheapest, seenIDs = {}, {}
    for v, var in ipairs(VARIANTS) do
      local key = C.MakeItemKey(TUNIC, var[1], var[2])
      P.eq(key.itemID .. ":" .. key.itemLevel .. ":" .. key.itemSuffix, TUNIC .. ":" .. var[1] .. ":" .. var[2], "the key keeps the level and suffix")
      local n = C.GetNumItemSearchResults(key)
      P.expect(n > 0, "variant " .. v .. " has listings")
      for i = 1, n do
        local r = C.GetItemSearchResultInfo(key, i)
        P.eq(r.itemKey.itemLevel .. ":" .. r.itemKey.itemSuffix, var[1] .. ":" .. var[2], "a listing's key is its own variant's")
        P.expect(not seenIDs[r.auctionID], "no auction is listed under two variants")
        seenIDs[r.auctionID] = true
        if not cheapest[v] or r.buyoutAmount < cheapest[v] then cheapest[v] = r.buyoutAmount end
      end
    end
    P.expect(cheapest[1] ~= cheapest[2] and cheapest[2] ~= cheapest[3] and cheapest[1] ~= cheapest[3], "the variants are priced apart")
    P.eq(C.GetNumItemSearchResults(C.MakeItemKey(TUNIC, 25, 3)), 0, "a level and suffix nobody listed has no listings")

    -- The player's three auctions: each priced against its own variant's cheapest: 30 above, 20 below, 10 above.
    local mine = { cheapest[1] + 30, cheapest[2] - 20, cheapest[3] + 10 }
    local live = {}
    for v, var in ipairs(VARIANTS) do
      live[v] = { auctionID = 77800 + v, itemKey = C.MakeItemKey(TUNIC, var[1], var[2]), quantity = 1, buyoutAmount = mine[v],
        status = 0, timeLeftSeconds = 3600 * 20 }
    end
    local searched, saved = {}, {}
    P.game("the player has three auctions of the tunic up", function()
      for _, n in ipairs({ "GetOwnedAuctions", "CanCancelAuction", "SendSearchQuery" }) do saved[n] = C[n] end
      C.GetOwnedAuctions = function() local t = {} for i, a in ipairs(live) do t[i] = a end return t end
      C.CanCancelAuction = function() return true end
      local send = saved.SendSearchQuery
      C.SendSearchQuery = function(key, ...)
        searched[#searched + 1] = key.itemLevel .. ":" .. key.itemSuffix
        return send(key, ...)
      end
    end)

    P.step("open the Undercut tab and scan: one search per variant")
    P.event("OWNED_AUCTIONS_UPDATED")
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "undercut" then P.click(tab) end end
    local function kinds()
      local out = {}
      for _, r in ipairs(panel.rows) do
        if r:IsShown() and r.e then out[#out + 1] = plain(P, r.kind:GetText()) end
      end
      table.sort(out)
      return out
    end
    for _ = 1, 3 do
      P.click(panel.undercutScanBtn)
      P.wait(2)
    end
    P.eq(#searched, 3, "three variants, three searches")
    table.sort(searched)
    P.eq(table.concat(searched, " "), "14:3 14:7 18:7", "each search names its level and suffix")
    P.eq(panel.undercutScanBtn:GetText(), L["Rescan"], "the finished scan offers Rescan")

    P.step("each auction reads its own variant's verdict")
    local function coins(c) return plain(P, U.CoinsShort(c)) end
    local want = { -- the first and third are undercut by their own variant's cheapest (30 and 10 above it), the second is lowest
      L["Undercut by %s"]:format(coins(30)) .. " · " .. L["%d ahead"]:format(1),
      L["Lowest"],
      L["Undercut by %s"]:format(coins(10)) .. " · " .. L["%d ahead"]:format(1),
    }
    table.sort(want)
    local got = kinds()
    P.eq(#got, 3, "the tab lists the three auctions")
    for i = 1, 3 do P.eq(got[i], want[i], "verdict " .. i .. " is judged against its own variant's listings") end
    P.look("Undercut tab with three variants of one item", { panel })

    P.game("the real auctioneer is back", function() for n, f in pairs(saved) do C[n] = f end end)
  end,
}
