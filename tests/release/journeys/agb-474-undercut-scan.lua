-- The AH panel's Undercut tab (AGB-474): Undercut scan searches the auction house, one search per press for each item,
-- item level and suffix the player has up, skips the player's own listings and marks each row "Undercut by X . n ahead",
-- "Lowest" or "Not checked"; the header says how many it checked and how long ago. Cancel undercut cancels the auction
-- undercut by the most, one per press, and never one with a bid.

local function plain(P, s) return P.Ids.plain(s or "") end

return {
  name = "agb-474-undercut-scan",
  title = "A player scans their auctions for undercuts one press at a time and cancels the worst undercut, one per press",
  covers = { "agb-474-undercut-scan", "agb-518-undercut-redraw" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local U = A.Util
    local L = A.L
    local SWORD, RING, LINEN = 15210, 15811, 2589

    -- What the auctioneer holds: the player's own auctions and everyone's listings of each variant.
    local function own(id, itemID, ilvl, suffix, qty, buyout, bidder)
      return { auctionID = id, itemKey = { itemID = itemID, itemLevel = ilvl, itemSuffix = suffix }, quantity = qty,
        buyoutAmount = buyout, status = 0, timeLeftSeconds = 3600 * 20, bidder = bidder }
    end
    local live = {
      own(77701, SWORD, 21, 7, 1, 60000),                   -- undercut by 27500: a stack of two at 65000 is 32500 each
      own(77702, RING, 40, 9, 1, 20000),                    -- the lowest
      own(77703, SWORD, 21, 7, 1, 70000),                   -- undercut by 37500 (same variant as 77701: one search)
      own(77704, RING, 40, 11, 1, 90000, "Player-1-0001"),  -- undercut by 80000, but someone bid: never cancelled
      own(77705, LINEN, 0, 0, 20, 2000),                    -- a commodity at 100 each: the lowest (an equal price is not ahead)
    }
    local function listing(itemID, ilvl, suffix, buyout, qty, mine)
      return { itemKey = { itemID = itemID, itemLevel = ilvl, itemSuffix = suffix }, buyoutAmount = buyout, quantity = qty or 1,
        auctionID = 8000 + buyout % 1000, owners = { mine and "player" or "Seller" }, containsOwnerItem = mine or false }
    end
    local listings = {
      ["15210:21:7"] = { listing(SWORD, 21, 3, 9500), listing(SWORD, 25, 7, 9000), listing(SWORD, 21, 7, 54000),
        listing(SWORD, 21, 7, 65000, 2), listing(SWORD, 21, 7, 50000, 1, true) }, -- other suffix, other level and the player's own: no count
      ["15811:40:9"] = { listing(RING, 40, 9, 25000), listing(RING, 40, 9, 40000) },
      ["15811:40:11"] = { listing(RING, 40, 11, 10000) },
    }
    local commodity = { -- the player's own units are not ahead; the other seller's equal price is not ahead either
      { unitPrice = 90, quantity = 5, numOwnerItems = 5 }, { unitPrice = 100, quantity = 50, numOwnerItems = 0 } }

    local searched, cancelled, saved = {}, {}, {}
    local function keyOf(k) return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) end
    P.game("the auctioneer holds the player's auctions and the other sellers' listings", function()
      local C = C_AuctionHouse
      for _, n in ipairs({ "GetOwnedAuctions", "SendSearchQuery", "GetNumItemSearchResults", "GetItemSearchResultInfo",
        "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo", "CancelAuction", "CanCancelAuction" }) do saved[n] = C[n] end
      C.GetOwnedAuctions = function() local t = {} for i, a in ipairs(live) do t[i] = a end return t end
      C.CanCancelAuction = function(id) for _, a in ipairs(live) do if a.auctionID == id then return true end end return false end
      C.SendSearchQuery = function(key) searched[#searched + 1] = { id = key.itemID, key = keyOf(key), itemKey = key } end
      C.GetNumItemSearchResults = function(key) return #(listings[keyOf(key)] or {}) end
      C.GetItemSearchResultInfo = function(key, i) return listings[keyOf(key)][i] end
      C.GetNumCommoditySearchResults = function() return #commodity end
      C.GetCommoditySearchResultInfo = function(_, i) return commodity[i] end
      local cancel = saved.CancelAuction
      C.CancelAuction = function(id) cancelled[#cancelled + 1] = id; return cancel(id) end
    end)

    P.step("open the Undercut tab at the AH: every auction reads Not checked")
    local start = P.mark()
    P.ah(true)
    P.event("OWNED_AUCTIONS_UPDATED")
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "undercut" then P.click(tab) end end
    P.eq(panel.section.name:GetText(), "Undercut", "the panel opens the Undercut tab")
    local function rows()
      local out = {}
      for _, r in ipairs(panel.rows) do
        if r:IsShown() and r.e then
          out[#out + 1] = { auction = r.e, name = plain(P, r.name:GetText()), kind = plain(P, r.kind:GetText()), amount = plain(P, r.amount:GetText()) }
        end
      end
      return out
    end
    local function countKind(prefix)
      local n = 0
      for _, r in ipairs(rows()) do if r.kind:find(prefix, 1, true) == 1 then n = n + 1 end end
      return n
    end
    P.eq(#rows(), 5, "the tab lists the five auctions")
    P.eq(countKind(L["Not checked"]), 5, "none is checked before a scan")
    P.eq(plain(P, panel.section.desc:GetText()), L["Not checked yet"], "the header says nothing is checked yet")
    P.expect(panel.undercutScanBtn:IsShown() and panel.undercutScanBtn:IsEnabled(), "Undercut scan is ready")
    P.eq(panel.undercutScanBtn:GetText(), L["Undercut scan"], "the button is labelled Undercut scan")
    local tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(L["Scan first"], 1, true), "Cancel undercut says to scan first", tip)
    P.unhover()
    P.expect(not panel.cancelBtn:IsEnabled(), "Cancel undercut is off before a scan")
    P.look("Undercut tab before a scan", { panel })

    P.step("nothing is searched until the player presses: one search per press, one per variant")
    P.wait(120)
    P.eq(#searched, 0, "opening the tab and waiting sends no search")
    local function answer(s)
      if s.key:find("^2589:") then
        P.event("COMMODITY_SEARCH_RESULTS_UPDATED", s.id)
      else
        P.event("ITEM_SEARCH_RESULTS_UPDATED", s.itemKey)
      end
    end
    local seen = {}
    for press = 1, 4 do
      P.click(panel.undercutScanBtn)
      P.eq(#searched, press, "press " .. press .. " sends exactly one search")
      seen[searched[press].key] = true
      P.eq(panel.undercutScanBtn:GetText(), L["Waiting..."], "press " .. press .. ": the button waits for the answer")
      P.click(panel.undercutScanBtn)
      P.eq(#searched, press, "a second press while it waits sends no second search")
      answer(searched[press])
      if press == 2 then
        P.eq(#rows() - countKind(L["Not checked"]), (seen["15210:21:7"] and 2 or 0) + (seen["15811:40:9"] and 1 or 0)
          + (seen["15811:40:11"] and 1 or 0) + (seen["2589:0:0"] and 1 or 0), "after two answers only the searched variants are judged")
        P.expect(countKind(L["Not checked"]) >= 1, "the others still read Not checked")
        P.expect(plain(P, panel.undercutScanBtn:GetText()):find("Scan 2/4", 1, true), "the button counts the scan: 2/4", panel.undercutScanBtn:GetText())
      end
    end
    P.eq(#searched, 4, "four variants, four searches: the two copies of one variant share a search")
    for _, key in ipairs({ "15210:21:7", "15811:40:9", "15811:40:11", "2589:0:0" }) do P.expect(seen[key], "the variant " .. key .. " was searched") end
    P.eq(panel.undercutScanBtn:GetText(), L["Rescan"], "the finished scan offers Rescan")

    P.step("each row reads Undercut by X . n ahead, Lowest, from the other sellers only")
    local shown = rows()
    P.eq(#shown, 5, "still five rows")
    local function coins(c) return plain(P, U.CoinsShort(c)) end
    local want = {
      { id = 77704, text = L["Undercut by %s"]:format(coins(80000)), ahead = 1 },
      { id = 77703, text = L["Undercut by %s"]:format(coins(37500)), ahead = 3 },
      { id = 77701, text = L["Undercut by %s"]:format(coins(27500)), ahead = 3 },
    }
    for i, w in ipairs(want) do
      local r = shown[i]
      P.eq(r.kind, w.text .. " · " .. L["%d ahead"]:format(w.ahead), "row " .. i .. " reads undercut and how many are ahead")
    end
    P.eq(countKind(L["Lowest"]), 2, "the ring at the lowest price and the linen at an equal price read Lowest")
    P.eq(countKind(L["Not checked"]), 0, "every auction is checked")
    P.eq(shown[1].amount, coins(90000), "the amount is the unit price")
    local hdr = plain(P, panel.section.desc:GetText())
    P.eq(hdr, L["Checked %d of %d · %s ago"]:format(5, 5, "1m"), "the header says how many were checked and how long ago")
    P.look("Undercut tab after the scan", { panel })
    local noteTip = P.hover(panel.rows[1])
    P.expect(noteTip and noteTip:find(L["Checked %s ago: %d cheaper from other sellers, cheapest %s"]:format("1m", 1, coins(10000)), 1, true),
      "a row's tooltip says what the scan saw", noteTip)
    P.unhover()
    P.eq(P.calls(nil, start + 1), 0, "scanning spends nothing and cancels nothing")

    P.step("Cancel undercut cancels the worst undercut without a bid, one auction per press")
    -- AGB-564 (#527, #531): the button also says the deposit the cancel loses, the posting's recorded deposit, else an
    -- estimate
    local sword
    for _, r in ipairs(panel.undercutRows or {}) do if r.itemID == SWORD then sword = r end end
    P.expect(sword and (sword.depositLost or 0) > 0, "the sword's row knows the deposit a cancel loses")
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and sword and sword.depositLost and tip:find(L["Cancel %s, undercut by %s. Deposit lost: %s."]:format(A.Market.NameOf(SWORD),
      coins(37500), coins(sword.depositLost)), 1, true),
      "the button names the auction it would cancel: the sword undercut by the most (the ring with a bid is passed over)", tip)
    P.unhover()
    P.eq(#cancelled, 0, "hovering cancels nothing")
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 1, "one press cancels one auction")
    P.eq(cancelled[1], 77703, "the one undercut by 37500")
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 2, "the next press cancels one more")
    P.eq(cancelled[2], 77701, "the next undercut, not the one just sent")
    P.expect(not panel.cancelBtn:IsEnabled(), "with only an auction with a bid left, the button is off")
    P.unhover()
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(L["Nothing undercut"], 1, true), "it says nothing is undercut", tip)
    P.unhover()
    P.expect(not P.has({ text = "Cancelling" }), "no Cancelling tab was opened")
    for _, id in ipairs(cancelled) do
      for i = #live, 1, -1 do if live[i].auctionID == id then table.remove(live, i) end end
    end
    for _, id in ipairs(cancelled) do P.event("AUCTION_CANCELED", id) end
    P.event("OWNED_AUCTIONS_UPDATED")
    P.wait(0.5)
    P.eq(#rows(), 3, "the cancelled auctions leave the tab, without picking it again")
    for _, id in ipairs(cancelled) do P.expect(id ~= 77704, "the ring with a bid was never cancelled") end
    P.eq(P.calls("CancelAuction", start + 1), 2, "exactly two CancelAuction calls in all, one per press")
    P.eq(P.calls(nil, start + 1), 2, "nothing else was spent or sent")
    P.look("Undercut tab after cancelling", { panel })

    P.game("the real auctioneer is back", function() for n, f in pairs(saved) do C_AuctionHouse[n] = f end end)
  end,
}
