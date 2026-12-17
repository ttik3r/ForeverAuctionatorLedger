-- FAL-564: each undercut auction in the AH panel's Undercut tab shows the deposit a cancel loses and says Cancel & repost
-- or Leave it up. Leave it up skips that row until the next scan. Settings > Selling > At the Auction House > AH panel >
-- "Cancel undercut skips ones better left up" (off by default) makes the Cancel undercut button pass over the ones better
-- left up. Every cancel is still one press.

local function plain(P, s) return P.Ids.plain(s or "") end
-- the words of an advice line before its first number
local function lead(text) return text:match("^(.-)%%s") end

return {
  name = "fal-564-cancel-undercut-deposit",
  title = "A player reads the deposit and advice on undercut auctions, leaves one up, and has Cancel undercut skip the ones better left up",
  covers = { "fal-564-cancel-undercut-deposit" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local U = A.Util
    local L = A.L
    local BOLT, LEATHER, POTION = 4305, 4234, 6149
    local ME = U.Char()
    local function coins(c) return plain(P, U.CoinsShort(c)) end

    -- The player's three undercut auctions (commodity stacks). Bolt of Silk Cloth sells fast and only a stack of five is
    -- ahead, so a repost gains nothing over leaving it up; the leather and the potions have many cheaper units ahead.
    local live = {
      { auctionID = 91001, itemKey = { itemID = BOLT, itemLevel = 0, itemSuffix = 0 }, quantity = 5, buyoutAmount = 15000, status = 0, timeLeftSeconds = 3600 * 20 },
      { auctionID = 91002, itemKey = { itemID = LEATHER, itemLevel = 0, itemSuffix = 0 }, quantity = 20, buyoutAmount = 100000, status = 0, timeLeftSeconds = 3600 * 20 },
      { auctionID = 91003, itemKey = { itemID = POTION, itemLevel = 0, itemSuffix = 0 }, quantity = 4, buyoutAmount = 12000, status = 0, timeLeftSeconds = 3600 * 20 },
    }
    local others = { -- the other sellers' listings, cheapest first; the player's own stack is not ahead
      [BOLT] = { { unitPrice = 2000, quantity = 5, numOwnerItems = 0 }, { unitPrice = 3000, quantity = 5, numOwnerItems = 5 } },
      [LEATHER] = { { unitPrice = 4800, quantity = 20, numOwnerItems = 0 }, { unitPrice = 4850, quantity = 20, numOwnerItems = 0 },
        { unitPrice = 4900, quantity = 20, numOwnerItems = 0 }, { unitPrice = 5000, quantity = 20, numOwnerItems = 20 } },
      [POTION] = { { unitPrice = 2900, quantity = 1, numOwnerItems = 0 }, { unitPrice = 2950, quantity = 1, numOwnerItems = 0 },
        { unitPrice = 2980, quantity = 1, numOwnerItems = 0 }, { unitPrice = 3000, quantity = 4, numOwnerItems = 4 } },
    }
    local deposits = { [91001] = 300, [91002] = 400, [91003] = 100 } -- what each posting paid, recorded with the post

    local searched, cancelled, saved = {}, {}, {}
    P.game("the auctioneer holds the three auctions and the other sellers' listings; the player has sold these items before", function()
      local C = C_AuctionHouse
      for _, n in ipairs({ "GetOwnedAuctions", "SendSearchQuery", "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo",
        "CancelAuction", "CanCancelAuction" }) do saved[n] = C[n] end
      C.GetOwnedAuctions = function() local t = {} for i, a in ipairs(live) do t[i] = a end return t end
      C.CanCancelAuction = function(id) for _, a in ipairs(live) do if a.auctionID == id then return true end end return false end
      C.SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end
      C.GetNumCommoditySearchResults = function(id) return #others[id] end
      C.GetCommoditySearchResultInfo = function(id, i) return others[id][i] end
      local cancel = saved.CancelAuction
      C.CancelAuction = function(id) cancelled[#cancelled + 1] = id; return cancel(id) end

      local db, now = A.DB.Get(), time()
      local function post(rec)
        rec.id = A.DB.NextId(); rec.char = ME; rec.house = "R-A"; rec.ah = "faction"
        db.postings[rec.id] = rec
        return rec
      end
      for _, item in ipairs({ { BOLT, 5, 3000 }, { LEATHER, 20, 5000 }, { POTION, 4, 3000 } }) do
        for d = 1, 3 do -- three postings of each, sold out within hours: the sell chance of the item
          local t = now - d * 86400
          local p = post({ t = t, itemID = item[1], qty = item[2], remaining = 0, unit = item[3], duration = 3, state = "sold", deposit = 100 })
          db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t + 3 * 3600, itemID = item[1], qty = item[2], gross = item[2] * item[3],
            cut = 0, depositBack = 100, postingId = p.id, char = ME, house = "R-A", ah = "faction", buyer = "Zed" }
        end
      end
      for _, a in ipairs(live) do
        post({ t = now - 3600, itemID = a.itemKey.itemID, qty = a.quantity, remaining = a.quantity, unit = a.buyoutAmount / a.quantity,
          duration = 3, state = "open", auctionID = a.auctionID, deposit = deposits[a.auctionID] })
      end
      A.Data.Changed()
    end)

    P.step("open the Undercut tab and scan: every undercut auction shows the deposit a cancel loses and its advice")
    local start = P.mark()
    P.ah(true)
    P.event("OWNED_AUCTIONS_UPDATED")
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "undercut" then P.click(tab) end end
    P.eq(panel.section.name:GetText(), "Undercut", "the panel opens the Undercut tab")
    local function answerScan()
      for press = 1, 3 do
        P.click(panel.undercutScanBtn)
        P.event("COMMODITY_SEARCH_RESULTS_UPDATED", searched[#searched])
      end
    end
    answerScan()
    P.eq(#searched, 3, "three items, three searches")
    P.eq(plain(P, panel.section.desc:GetText()), L["Checked %d of %d · %s ago"]:format(3, 3, "1m"), "the scan checked all three auctions")

    -- the rows in order of undercut: the bolts (by 10), the leather (by 2), the potions (by 1)
    local bolt, leather, potion = panel.rows[1], panel.rows[2], panel.rows[3]
    local function detail(r) return plain(P, r.detail:GetText()) end
    local function itemOf(r) return plain(P, r.name:GetText()) end
    P.eq(itemOf(bolt), A.Market.NameOf(BOLT), "the first row is the bolts, undercut by the most")
    P.eq(itemOf(leather), A.Market.NameOf(LEATHER), "the second row is the leather")
    P.eq(itemOf(potion), A.Market.NameOf(POTION), "the third row is the potions")
    P.eq(plain(P, bolt.kind:GetText()), L["Undercut by %s"]:format(coins(1000)) .. " · " .. L["%d ahead"]:format(5), "the bolts read undercut by 10 with 5 ahead")
    P.eq(detail(bolt), L["Deposit lost %s"]:format(coins(300)) .. " · " .. L["Leave it up"], "the bolts: the 3 deposit a cancel loses, then Leave it up")
    P.eq(detail(leather), L["Deposit lost %s"]:format(coins(400)) .. " · " .. L["Cancel & repost"], "the leather: its deposit, then Cancel & repost")
    P.eq(detail(potion), L["Deposit lost %s"]:format(coins(100)) .. " · " .. L["Cancel & repost"], "the potions: its deposit, then Cancel & repost")
    for i, r in ipairs({ bolt, leather, potion }) do P.expect(r.skip:IsShown(), "row " .. i .. " has its Leave it up button") end
    P.look("Undercut tab with the deposit and advice lines", { panel })

    P.step("a row's tooltip says what a cancel loses and why the advice is what it is")
    local tip = P.hover(bolt)
    P.expect(tip and tip:find(L["A cancel loses the %s deposit."]:format(coins(300)), 1, true), "the bolts' tooltip names the deposit a cancel loses", tip)
    P.expect(tip and tip:find(lead(L["Leave it up: reposting at %s is expected to earn %s more, not over %s of deposits."]), 1, true),
      "the bolts' tooltip says to leave it up, as a repost does not earn back both deposits", tip)
    P.expect(tip and tip:find(coins(2000 - A.DealMath.UNDERCUT), 1, true), "and prices the repost at one copper under the cheapest", tip)
    tip = P.hover(leather)
    P.expect(tip and tip:find(L["A cancel loses the %s deposit."]:format(coins(400)), 1, true), "the leather's tooltip names its deposit", tip)
    P.expect(tip and tip:find(lead(L["Cancel & repost at %s: expected %s more than leaving it up, over %s of deposits."]), 1, true),
      "the leather's tooltip says a repost earns more than leaving it up, over both deposits", tip)
    P.expect(tip and tip:find(coins(4800 - A.DealMath.UNDERCUT), 1, true), "and prices the repost at one copper under the cheapest", tip)
    P.unhover()

    P.step("off by default: Cancel undercut takes the biggest undercut first, the one better left up")
    P.eq(A.DB.Get().settings.cancelSkipsLeave, nil, "the setting is not stored: off by default")
    P.expect(not A.UndercutScan.SkipsLeave(), "Cancel undercut does not skip anything by default")
    P.expect(panel.cancelBtn:IsEnabled(), "Cancel undercut is ready")
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(L["Cancel %s, undercut by %s. Deposit lost: %s."]:format(A.Market.NameOf(BOLT), coins(1000), coins(300)), 1, true),
      "the button names the bolts, the biggest undercut, and the deposit it loses", tip)
    P.expect(tip and tip:find(lead(L["Leave it up: reposting at %s is expected to earn %s more, not over %s of deposits."]), 1, true),
      "and repeats the advice to leave it up", tip)
    P.unhover()

    P.step("Leave it up on a row skips it until the next scan")
    tip = P.hover(bolt.skip)
    P.expect(tip and tip:find(L["Leave it up"], 1, true) and tip:find(L["Cancel undercut passes over this auction until the next scan."], 1, true),
      "the button says Cancel undercut passes over the auction until the next scan", tip)
    P.unhover()
    P.click(bolt.skip)
    P.eq(detail(bolt), L["Deposit lost %s"]:format(coins(300)) .. " · " .. L["Left up"], "the bolts now read Left up")
    P.expect(A.UndercutScan.Skipped(91001), "the auction is marked left up")
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(A.Market.NameOf(LEATHER), 1, true) and not tip:find(A.Market.NameOf(BOLT), 1, true),
      "Cancel undercut now names the leather, passing over the bolts", tip)
    P.unhover()
    tip = P.hover(bolt.skip)
    P.expect(tip and tip:find(L["Put it back"], 1, true), "the same button now says Put it back", tip)
    P.unhover()
    P.click(bolt.skip)
    P.expect(not A.UndercutScan.Skipped(91001), "a second press puts the auction back")
    P.eq(detail(bolt), L["Deposit lost %s"]:format(coins(300)) .. " · " .. L["Leave it up"], "the bolts read Leave it up again")
    P.click(bolt.skip)
    P.expect(A.UndercutScan.Skipped(91001), "left up once more")
    P.click(panel.undercutScanBtn) -- Rescan: a new scan starts
    P.expect(not A.UndercutScan.Skipped(91001), "the next scan starts and the auction is no longer left up")
    P.event("COMMODITY_SEARCH_RESULTS_UPDATED", searched[#searched])
    for _ = 1, 2 do P.click(panel.undercutScanBtn); P.event("COMMODITY_SEARCH_RESULTS_UPDATED", searched[#searched]) end
    P.eq(detail(bolt), L["Deposit lost %s"]:format(coins(300)) .. " · " .. L["Leave it up"], "after the scan the bolts read the advice again, not Left up")
    P.eq(#cancelled, 0, "Leave it up cancels nothing")
    P.eq(P.calls(nil, start + 1), 0, "scanning and leaving auctions up spends and cancels nothing")

    P.step("Settings > Selling > AH panel: the check box is off; turning it on makes Cancel undercut skip the ones better left up")
    P.open("settings")
    P.settingsCard("selling", "ahpanel")
    local label = L["Cancel undercut skips ones better left up"]
    local found = P.find({ text = label })
    local box = found and found.f
    if not P.expect(box, "the AH panel card has the '" .. label .. "' check box") then return end
    P.eq(box:GetChecked() and true or false, false, "the check box is off by default")
    P.click(box)
    P.eq(box:GetChecked() and true or false, true, "a click turns it on")
    P.eq(A.DB.Get().settings.cancelSkipsLeave, true, "the setting is saved")
    P.expect(A.UndercutScan.SkipsLeave(), "Cancel undercut now skips the ones better left up")
    P.slash("/fal") -- close the Ledger window: the AH panel is back in reach
    P.expect(not P.window():IsShown(), "the Ledger window is closed")

    P.step("with it on, Cancel undercut passes over the bolts and cancels one auction per press")
    P.expect(panel:IsVisible() and panel.section.name:GetText() == "Undercut", "the AH panel is still on the Undercut tab")
    P.eq(itemOf(bolt), A.Market.NameOf(BOLT), "the bolts are still the first row")
    P.eq(detail(bolt), L["Deposit lost %s"]:format(coins(300)) .. " · " .. L["Leave it up"], "and still read Leave it up: the row stays, the button passes over it")
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(L["Cancel %s, undercut by %s. Deposit lost: %s."]:format(A.Market.NameOf(LEATHER), coins(200), coins(400)), 1, true),
      "the button names the leather, the biggest undercut worth cancelling, with its deposit", tip)
    P.expect(tip and tip:find(lead(L["Cancel & repost at %s: expected %s more than leaving it up, over %s of deposits."]), 1, true),
      "and says Cancel & repost", tip)
    P.unhover()
    P.eq(#cancelled, 0, "hovering cancels nothing")
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 1, "one press cancels one auction")
    P.eq(cancelled[1], 91002, "the leather, passing over the bolts undercut by more")
    P.expect(panel.cancelBtn:IsEnabled(), "the potions are still to cancel")
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 2, "the next press cancels one more")
    P.eq(cancelled[2], 91003, "the potions")
    P.expect(not panel.cancelBtn:IsEnabled(), "only the bolts are left, and the button is off")
    P.unhover()
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(L["Only auctions left up remain"], 1, true), "the button says only auctions left up remain", tip)
    P.unhover()
    P.eq(P.calls("CancelAuction", start + 1), 2, "two CancelAuction calls for two presses; the bolts were never cancelled")
    P.look("Undercut tab with only the bolts left up", { panel })

    P.step("with it off again, the next press cancels the bolts: one auction per press")
    P.open("settings")
    P.settingsCard("selling", "ahpanel")
    found = P.find({ text = label })
    box = found and found.f
    if not P.expect(box, "the check box is still on the AH panel card") then return end
    P.eq(box:GetChecked() and true or false, true, "the check box is still on")
    P.click(box)
    P.eq(A.DB.Get().settings.cancelSkipsLeave, nil, "a second click turns it off")
    P.slash("/fal")
    P.expect(panel.cancelBtn:IsEnabled(), "Cancel undercut is ready for the bolts")
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 3, "one more auction cancelled")
    P.eq(cancelled[3], 91001, "the bolts, now that nothing is skipped")
    P.eq(P.calls("CancelAuction", start + 1), 3, "three presses, three cancels")

    P.game("the real auctioneer is back", function() for n, f in pairs(saved) do C_AuctionHouse[n] = f end end)
  end,
}
