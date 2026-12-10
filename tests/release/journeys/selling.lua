-- Selling journeys: what the Auction House does to the ledger when the player posts, cancels and buys.
local function posting(P, auctionID)
  for _, p in pairs(P.db().postings) do if p.auctionID == auctionID then return p end end
end

-- The rows of an Activity or Sniper list whose data satisfies pred.
local function rowsOf(P, within, pred)
  local out = {}
  for _, hit in ipairs(P.all({ kind = "Button", within = within })) do
    local d = rawget(hit.f, "data")
    if d and pred(d) then out[#out + 1] = hit.f end
  end
  return out
end

local function activity(P, name)
  P.open("activity")
  P.click(P.view().pages.activity.viewButtons.ah)
  P.look(name or "Auction House activity")
end

-- Stats > Fees: what the page says Cancel fees are, as one line ("3 18" for 3s 18c), or nil.
local function cancelFeesShown(P)
  P.open("stats")
  P.click({ text = "Fees", kind = "Button" })
  P.look("Stats fees")
  local previous
  for line in P.text():gmatch("[^\n]+") do
    if previous == "Cancel fees" then return (line:gsub("%s+", " ")) end
    previous = line
  end
end

-- The Activity rows (Auction House view) that show a fee on a cancelled auction, and the bought rows of one item.
local function feeRows(P)
  return rowsOf(P, P.view().pages.activity.frame, function(d) return d.kind == "cancelled" and (d.out or 0) > 0 end)
end

-- The player reads every Auction House letter and takes what is attached, then leaves the mailbox.
local function collectMail(P)
  P.escape()
  P.mail.open()
  P.wait(0.2)
  local seen = {}
  for _, letter in ipairs(P.mail.list()) do
    seen[letter.subject] = (seen[letter.subject] or 0) + 1
    P.click({ text = letter.subject, within = InboxFrame, n = seen[letter.subject] })
  end
  P.wait(0.2)
  for i = #P.mail.list(), 1, -1 do
    local m = P.mail.list()[i]
    if m.money > 0 or #m.items > 0 then P.mail.clickTake(i); P.wait(0.2) end
  end
  P.mail.close()
end

return {
  {
    name = "cancel-fee-after-buy",
    title = "Buying right after a cancel is not another cancel fee, and an older save is cleaned at login",
    covers = { "fal-305-cancel-fee" },
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = true },
    phases = {
      function(P)
        local A = P.A
        local Sn = A.Sniper
        local db = P.db()
        P.step("Finish first login with the usual settings")
        P.wait(3.5)
        P.click("Skip setup")
        P.escape()

        -- Scan Linen Cloth from My list and buy one listed stack with the Sniper's own Buy and Confirm. Returns what
        -- the purchase cost and its quantity.
        local function buyLinen(last)
          P.ah(true)
          local panel = A.UI.AHPanelFrame()
          for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
          P.click(panel.scanBtn)
          P.wait(1)
          P.click(panel.open)
          P.open("snipe")
          local dp = P.view().pages.goldmaking
          local list = rowsOf(P, dp.rlist.frame, function(h) return h.commodity and h.itemID == 2589 end)
          if not P.expect(#list > 0, "the scan found a Linen Cloth listing to buy") then return end
          P.click({ text = "Buy", within = list[last and #list or 1] })
          P.wait(1)
          local quote = Sn.Pending()
          if not P.expect(quote and quote.status == "confirm", "Buy quotes the listing and offers Confirm") then return end
          local wallet, total = GetMoney(), quote.totalPrice
          P.click({ pattern = "^Confirm ", within = dp.rlist.frame })
          P.money(-total) -- the server takes the price before it announces the purchase
          P.wait(1)
          P.eq(GetMoney(), wallet - total, "the purchase price left the wallet once")
          return total, quote.qty
        end
        local function postAndCancel(id, price, opts)
          P.ah(true)
          local auctionID = P.ahPost(id, 1, price, { deposit = 150 })
          P.wait(1)
          P.ahCancel(auctionID, opts)
          return auctionID, posting(P, auctionID)
        end

        P.step("Put Linen Cloth on the Sniper's My list")
        P.ah(true)
        local panel = A.UI.AHPanelFrame()
        for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
        P.click(panel.open)
        P.open("snipe")
        P.click({ pattern = "^My list" })
        P.type(P.view().pages.goldmaking.itemBox.edit, "Linen Cloth", { enter = true })
        P.eq(#Sn.List(), 1, "Linen Cloth is on My list")

        P.step("Cancel Runecloth, then buy Linen Cloth seconds later")
        local runeID, pRune = postAndCancel(14047, 30000)
        P.expect(pRune and pRune.deposit == 150, "the Runecloth post is recorded with its deposit")
        local total1, qty1 = buyLinen()
        if not total1 then return end
        P.expect(pRune and not pRune.cancelFee, "the purchase price is not the cancelled post's fee")
        P.ah(false)
        P.ahBought(2589, qty1, total1)
        collectMail(P)
        P.eq(#db.purchases, 1, "the buyer invoice is one purchase")
        P.expect(db.purchases[1] and db.purchases[1].price == total1 and db.purchases[1].seller == "Rowan",
          "the purchase keeps its own price and seller")
        P.expect(db.failures[1] and pRune and db.failures[1].postingId == pRune.id and not db.failures[1].fee,
          "the cancelled Runecloth carries no fee")
        P.expect(runeID, "the Runecloth auction was listed")

        P.step("Pay a real cancel fee once the purchase is well past")
        P.wait(11)
        local mageID, pMage = postAndCancel(4338, 20000, { fee = 318 })
        P.expect(pMage and pMage.cancelFee == 318, "a real cancel fee is still captured on the posting")
        P.ah(false)
        collectMail(P)
        P.expect(db.failures[2] and pMage and db.failures[2].postingId == pMage.id and db.failures[2].fee == 318,
          "the fee follows the cancelled Mageweave to its failure record")
        P.expect(mageID, "the Mageweave auction was listed")

        P.step("Cancel Silk Cloth, then buy another stack over two price tiers")
        P.wait(11)
        local silkID, pSilk = postAndCancel(4306, 20000)
        local total2, qty2 = buyLinen(true)
        if not total2 then return end
        P.expect(pSilk and not pSilk.cancelFee, "the second purchase is not Silk Cloth's fee either")
        P.ah(false)
        local tierB = math.floor(total2 * 4 / qty2)
        P.ahBought(2589, qty2 - 4, total2 - tierB)
        P.ahBought(2589, 4, tierB)
        collectMail(P)
        P.eq(#db.purchases, 3, "both tiers supply their own buyer invoice")
        P.expect(db.failures[3] and pSilk and db.failures[3].postingId == pSilk.id and not db.failures[3].fee,
          "the cancelled Silk Cloth carries no fee")
        P.expect(silkID, "the Silk Cloth auction was listed")

        P.step("Cancel a potion whose return letter is still in transit")
        P.wait(11)
        local potionID, pPotion = postAndCancel(13446, 30000, { mail = false })
        P.eq(#db.failures, 3, "the potion's cancel has no letter yet, so no record")
        P.expect(pPotion ~= nil, "the potion post is recorded")
        P.ah(false)
        P.expect(potionID, "the potion auction was listed")

        P.step("See the purchases and fees on screen")
        activity(P)
        for _, name in ipairs({ "Linen Cloth", "Runecloth", "Mageweave Cloth", "Silk Cloth" }) do P.see(name) end
        local bought = rowsOf(P, P.view().pages.activity.frame, function(d) return d.kind == "bought" and d.itemName == "Linen Cloth" end)
        P.eq(#bought, 3, "each of the three invoices is one purchase row")
        P.eq(#feeRows(P), 1, "only the real fee shows on a cancelled row")
        P.eq(cancelFeesShown(P), "3 18", "Stats counts the real fee and no purchase price as a cancel fee")

        P.game("load the records the old recorder wrote for the same session", function()
          db.failures[1].fee, pRune.cancelFee = total1, total1
          db.failures[3].fee, pSilk.cancelFee = total2, total2
          pPotion.cancelFee = total1 -- no cancel letter, so no failure to correlate yet
          db.applied.cancelFeeBuyRuns = nil
        end)
        -- The release runner logs out and starts another process on this saved ledger.
      end,
      function(P)
        P.step("Log in on the older ledger")
        local db = P.db()
        local byItem = {}
        for _, p in pairs(db.postings) do byItem[p.itemID] = p end
        local pRune, pMage, pSilk, pPotion = byItem[14047], byItem[4338], byItem[4306], byItem[13446]
        if not P.expect(pRune and pMage and pSilk and pPotion, "the earlier session's postings loaded") then return end
        P.eq(pRune.cancelFee, nil, "a fee equal to one purchase left its posting")
        P.eq(pSilk.cancelFee, nil, "a fee equal to the two tier invoices left its posting")
        P.eq(pMage.cancelFee, 318, "the real fee stays")
        P.eq(pPotion.cancelFee, db.purchases[1].price, "a cancel whose letter was not read is not cleaned")
        P.eq(#db.failures, 3, "all three cancelled auctions remain recorded")
        P.eq(#db.purchases, 3, "all three invoices survived")
        local fees = 0
        for _, f in ipairs(db.failures) do fees = fees + (f.fee or 0) end
        P.eq(fees, 318, "only the real fee is left on the cancelled records")
        activity(P)
        P.eq(#feeRows(P), 1, "Activity shows one cancel fee")
        P.eq(#rowsOf(P, P.view().pages.activity.frame, function(d) return d.kind == "bought" and d.itemName == "Linen Cloth" end), 3,
          "Activity still shows the three purchases")
        P.eq(cancelFeesShown(P), "3 18", "Stats counts only the real fee")
        P.open("ledger")
        P.look("Ledger after the cleanup")
      end,
    },
  },
  {
    name = "ah-post-and-sale",
    title = "A player posts a stack at the Auction House and collects the sale from the mailbox",
    covers = {},
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local db = P.db()
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.escape()

      P.step("Post four Runecloth from the bags")
      P.ah(true)
      local wallet = GetMoney()
      local auctionID = P.ahPost(14047, 4, 30000, { deposit = 150 })
      P.wait(1)
      local p = auctionID and posting(P, auctionID)
      if not P.expect(p, "the post is recorded against its auction") then return end
      P.expect(p.qty == 4 and p.unit == 30000 and p.deposit == 150 and p.state == "open", "the post keeps its quantity, price and deposit")
      P.eq(GetMoney(), wallet - 150, "the deposit left the wallet")
      P.see("1  on the AH")
      P.look("Ledger panel after posting", { P.A.UI.AHPanelFrame() })
      P.ah(false)

      P.step("A buyer wins the stack and the sale arrives by mail")
      P.ahSell(14047, 4, 120000, 150)
      P.expect(db.soldNotices[1] and db.soldNotices[1].itemName == "Runecloth", "the buyer's chat notice is recorded at once")
      P.eq(#db.sales, 0, "nothing is booked before the letter is read")
      P.escape()
      P.mail.open()
      P.see("Auction successful: Runecloth (4)")
      local mark = P.mark()
      collectMail(P)
      P.eq(P.calls("AutoLootMailItem", mark + 1), 1, "taking the letter is one press")
      P.eq(GetMoney(), wallet - 150 + 120000 - 6000 + 150, "the sale pays its price less the AH cut, with the deposit back")
      P.eq(#db.sales, 1, "the sale is recorded once")
      local sale = db.sales[1]
      P.expect(sale and not sale.provisional and sale.buyer == "Mirelle" and sale.qty == 4 and sale.gross == 120000 and sale.cut == 6000
        and sale.depositBack == 150, "the invoice supplies the buyer, quantity, price, cut and returned deposit")
      P.eq(p.state, "sold", "the auction is closed as sold")

      P.step("Read the sale in Activity")
      activity(P)
      P.see("Runecloth")
      local sold = rowsOf(P, P.view().pages.activity.frame, function(d) return d.kind == "sold" and d.itemName == "Runecloth" end)
      if P.expect(#sold == 1, "the sale is one visible row") then
        local tip = P.hover(sold[1]) or ""
        P.expect(tip:find("Buyer: Mirelle", 1, true) and tip:find("AH cut", 1, true), "the sale tooltip shows the buyer and cut")
        P.unhover()
      end
      P.eq(#db.other, 0, "the sale's gold is not counted again as other gold")
      P.open("ledger")
      P.see("WHERE GOLD CAME FROM")
      P.look("Ledger after the sale")
    end,
  },
  {
    name = "late-sale-dated-at-auction-end",
    title = "A sale read from the mailbox days later is dated when the auction ended",
    covers = { "fal-306-sale-time" },
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local db = P.db()
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.escape()

      P.step("Post a stack at the Auction House, then log off for days")
      P.ah(true)
      local auctionID = P.ahPost(14047, 4, 30000, { deposit = 150 })
      P.wait(1)
      local p = auctionID and posting(P, auctionID)
      if not P.expect(p, "the post is recorded against its auction") then return end
      P.ah(false)
      local ends = P.A.Match.EndOf(p)
      if not P.expect(ends, "the post knows when its auction runs out") then return end
      P.wait(3 * 86400 + 5 * 3600)
      local readAt = time()
      P.expect(readAt > ends + 2 * 86400, "the letter is read more than two days after the auction ended")

      P.step("The sale letter is read from the mailbox")
      P.mail.add { sender = "Auction House", subject = "Auction successful: Runecloth (4)", money = 120000 - 6000 + 150,
        invoice = { "seller", "Runecloth", "Mirelle", 120000, 120000, 150, 6000, 0, 0, 0, 4 } }
      P.escape()
      P.mail.open()
      collectMail(P)
      P.eq(#db.sales, 1, "the sale is recorded once")
      local sale = db.sales[1]
      P.eq(sale and sale.t, ends, "the sale is dated when its auction ended")
      P.expect(sale and sale.mailT and sale.mailT >= readAt and sale.mailT - readAt < 60, "the time the letter was read is kept")
      P.expect(p.endT and p.endT <= ends, "the auction closes no later than its end")

      P.step("Activity shows the sale at its auction's end")
      activity(P)
      local sold = rowsOf(P, P.view().pages.activity.frame, function(d) return d.kind == "sold" and d.itemName == "Runecloth" end)
      if P.expect(#sold == 1, "the sale is one visible row") then
        local want = P.A.Util.Ago(readAt - ends)
        local feed, shown = P.view().pages.activity.feed
        for i, col in ipairs(feed.columns) do
          if col.key == "t" then shown = sold[1].cells[i].fs:GetText() end
        end
        shown = shown and shown:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        P.eq(shown, want, "the When column shows how long ago the auction ended")
        P.expect(shown ~= P.A.L["now"], "the sale is not dated at the moment the mail was opened")
      end
    end,
  },
  {
    name = "sales-find-their-auction",
    title = "A sale or expiry closes the auction with its price and quantity, an imported post included, and Activity shows it",
    covers = { "fal-304-unlinked-sales" },
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A = P.A
      local db = P.db()
      local plain = P.Ids.plain
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.escape()

      P.step("Post two stacks of Runecloth at different prices, the dearer one second")
      P.ah(true)
      local cheapID = P.ahPost(14047, 4, 30000, { deposit = 150 })
      local dearID = P.ahPost(14047, 4, 45000, { deposit = 200 })
      P.ah(false)
      local cheap, dear = cheapID and posting(P, cheapID), dearID and posting(P, dearID)
      if not P.expect(cheap and dear, "both posts are recorded against their auctions") then return end
      P.expect(cheap.unit == 30000 and dear.unit == 45000, "each post keeps its own price")

      P.step("A buyer wins the dearer stack and the mail is collected")
      P.ahSell(14047, 4, 180000, 200)
      collectMail(P)
      local sale = db.sales[1]
      if not P.expect(sale and #db.sales == 1 and sale.gross == 180000, "the invoice is one sale at 180000") then return end
      P.eq(sale.postingId, dear.id, "the sale is tied to the post with its price, not the oldest one")
      P.eq(dear.state, "sold", "the dearer post closes as sold")
      P.eq(cheap.state, "open", "the cheaper post is still on the auction house")
      P.eq(cheap.remaining, 4, "and still has all its units")

      P.step("A post Journalator imported with no outcome is closed by its sale")
      local imported
      P.game("an earlier Journalator import left a Mageweave post with no recorded outcome", function()
        local id = A.DB.NextId()
        imported = { id = id, t = time() - 3600, state = "imported", src = "journalator", char = dear.char, house = dear.house,
          itemName = "Mageweave Cloth", itemID = 4338, qty = 3, remaining = 0, unit = 7000, deposit = 90 }
        db.postings[id] = imported
      end)
      P.ahSell(4338, 3, 21000, 90)
      collectMail(P)
      local mage = db.sales[2]
      if not P.expect(mage and mage.itemName == "Mageweave Cloth" and mage.qty == 3, "the Mageweave invoice is the second sale") then return end
      P.eq(mage.postingId, imported.id, "a sale of the same quantity and price takes the imported post")
      P.eq(imported.state, "sold", "the imported post closes as sold")
      P.eq(mage.itemID, 4338, "the sale takes the post's item")

      P.step("Post Linen Cloth twice: a big stack, then a small one, with deposits that are not in proportion")
      P.ah(true)
      local bigID = P.ahPost(2589, 20, 100, { deposit = 600 })
      local smallID = P.ahPost(2589, 5, 100, { deposit = 300 })
      P.ah(false)
      local big, small = bigID and posting(P, bigID), smallID and posting(P, smallID)
      if not P.expect(big and small and big.qty == 20 and small.qty == 5, "both Linen Cloth posts are recorded") then return end

      P.step("A day later the small stack expires and its letter is read")
      P.wait(26 * 3600) -- the 24-hour posts have run out
      P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Linen Cloth (5)"), items = { { 2589, 5 } } }
      collectMail(P)
      local expiry = db.failures[1]
      if not P.expect(expiry and expiry.kind == "expired" and expiry.qty == 5, "the expiry letter is recorded") then return end
      P.eq(expiry.postingId, small.id, "the expiry of 5 goes to the post of 5, not the older one of 20")
      P.eq(small.state, "expired", "the small post closes as expired")
      P.eq(expiry.depositLost, 300, "the deposit the small post lost is counted")
      P.eq(big.state, "open", "the big post is still on the auction house")
      P.eq(big.remaining, 20, "with all its units")

      P.step("An expiry of an item with no post still names its item from the returned goods")
      P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Silk Cloth (2)"), items = { { 4306, 2 } } }
      collectMail(P)
      local silk = db.failures[2]
      if not P.expect(silk and silk.itemName == "Silk Cloth", "the Silk Cloth expiry is recorded") then return end
      P.eq(silk.postingId, nil, "no post of ours is behind it")
      P.eq(silk.itemID, 4306, "the returned item gives its id")
      P.expect(silk.link and silk.link:find("item:4306", 1, true), "and its link", tostring(silk.link))

      P.step("Activity shows the sale, the expiry and what was lost")
      activity(P)
      local pg = P.view().pages.activity
      local rows = rowsOf(P, pg.frame, function(d) return d.kind == "sold" and d.itemName == "Runecloth" end)
      if P.expect(#rows == 1, "the Runecloth sale is one row") then
        P.eq(rows[1].data.unit, 45000, "it shows the unit price of the stack that sold")
        local tip = P.hover(rows[1]) or ""
        P.expect(tip:find("Buyer: Mirelle", 1, true), "its tooltip names the buyer", tip)
        P.unhover()
      end
      rows = rowsOf(P, pg.frame, function(d) return d.kind == "expired" and d.itemName == "Linen Cloth" end)
      if P.expect(#rows == 1, "the Linen Cloth expiry is one row") then
        local tip = P.hover(rows[1]) or ""
        local lost = plain(A.Util.Coins(300, true))
        P.expect(tip:find("Deposit lost " .. lost, 1, true), "its tooltip says the deposit lost was " .. lost, tip)
        P.unhover()
      end
      P.expect(#rowsOf(P, pg.frame, function(d) return d.kind == "expired" and d.itemName == "Silk Cloth" end) == 1,
        "the Silk Cloth expiry is one row")
      P.look("Activity with the linked sales and expiries")
    end,
  },
  {
    name = "sales-relink-at-login",
    title = "An older ledger's sales and expiries that lost their auction find it again at the next login",
    covers = { "fal-304-unlinked-sales" },
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    phases = {
      function(P)
        local A = P.A
        local db = P.db()
        P.step("Finish first login with the usual settings")
        P.wait(3.5)
        P.click("Skip setup")
        P.escape()

        P.step("Post Runecloth, Linen Cloth and a potion, and cancel the potion")
        P.ah(true)
        local runeID = P.ahPost(14047, 4, 30000, { deposit = 150 })
        local linenID = P.ahPost(2589, 5, 100, { deposit = 300 })
        local potionID = P.ahPost(13446, 1, 30000, { deposit = 100 })
        if not (runeID and linenID and potionID) then return end
        P.ahCancel(potionID)
        local imported
        P.game("an earlier Journalator import left a Mageweave post with no recorded outcome", function()
          local id = A.DB.NextId()
          imported = { id = id, t = time() - 3600, state = "imported", src = "journalator", char = posting(P, runeID).char,
            house = posting(P, runeID).house, itemName = "Mageweave Cloth", itemID = 4338, qty = 3, remaining = 0,
            unit = 7000, deposit = 90 }
          db.postings[id] = imported
        end)
        P.ah(false)

        P.step("The Runecloth and Mageweave sell and the letters are collected")
        P.ahSell(14047, 4, 120000, 150)
        P.ahSell(4338, 3, 21000, 90)
        collectMail(P)

        P.step("A day later the Linen Cloth and a Silk Cloth stack come back unsold")
        P.wait(26 * 3600)
        P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Linen Cloth (5)"), items = { { 2589, 5 } } }
        P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Silk Cloth (2)"), items = { { 4306, 2 } } }
        collectMail(P)
        P.eq(#db.sales, 2, "both sales are recorded")
        P.eq(#db.failures, 3, "the cancel and both expiries are recorded")

        P.game("load the records an older build wrote: no link to the auction, one Journalator copy, a month old", function()
          for _, r in ipairs(db.sales) do r.postingId, r.itemID, r.link = nil, nil, nil end
          local silk
          for _, f in ipairs(db.failures) do
            f.postingId, f.itemID, f.link, f.depositLost, f.fee = nil, nil, nil, nil, nil
            if f.itemName == "Silk Cloth" then silk = f end
          end
          for _, p in pairs(db.postings) do
            if p.state ~= "imported" then p.state, p.remaining, p.soldQty, p.endT = "open", p.qty, nil, nil
            else p.state = "imported" end
          end
          if silk then
            -- Journalator logged the same expiry from its own copy of the letter
            db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = silk.t + 12240, itemName = "Silk Cloth", qty = 2, kind = "expired",
              char = silk.char, src = "journalator", imp = 1 }
          end
          local shift = 33 * 86400 -- long enough ago for an open post to be written off as lost
          for _, list in ipairs({ db.sales, db.failures, db.purchases }) do
            for _, r in ipairs(list) do if r.t then r.t = r.t - shift end end
          end
          for _, p in pairs(db.postings) do p.t = p.t and p.t - shift end
          db.applied.relink, db.twinsFixed = nil, nil
        end)
      end,
      function(P)
        local A = P.A
        local db = P.db()
        local plain = P.Ids.plain
        P.step("Log in on the older ledger")
        local byItem = {}
        for _, p in pairs(db.postings) do byItem[p.itemID] = p end
        local rune, linen, potion, mage = byItem[14047], byItem[2589], byItem[13446], byItem[4338]
        if not P.expect(rune and linen and potion and mage, "the earlier session's posts loaded") then return end
        local sale = {}
        for _, s in ipairs(db.sales) do sale[s.itemName] = s end
        local failure, silks = {}, 0
        for _, f in ipairs(db.failures) do
          failure[f.itemName] = failure[f.itemName] or f
          if f.itemName == "Silk Cloth" then silks = silks + 1 end
        end
        P.eq(sale["Runecloth"].postingId, rune.id, "the Runecloth sale found its post")
        P.eq(rune.state, "sold", "the post closed as sold, not written off as lost")
        P.eq(rune.soldQty, 4, "with its units counted as sold")
        P.eq(sale["Mageweave Cloth"].postingId, mage.id, "the Mageweave sale found the imported post")
        P.eq(mage.state, "sold", "which closed as sold")
        P.eq(failure["Linen Cloth"].postingId, linen.id, "the Linen Cloth expiry found its post")
        P.eq(linen.state, "expired", "which closed as expired")
        P.eq(failure["Linen Cloth"].depositLost, 300, "and the expiry counts the deposit it lost")
        P.eq(failure["Linen Cloth"].itemID, 2589, "and the item")
        local cancel = failure[C_Item.GetItemNameByID(13446)]
        P.eq(cancel and cancel.kind, "cancelled", "the cancel is recorded as a cancel")
        P.eq(cancel and cancel.postingId, potion.id, "the cancel found its post")
        P.eq(potion.state, "cancelled", "which closed as cancelled")
        P.eq(cancel and cancel.depositLost, 100, "and the cancel counts its deposit")
        P.eq(silks, 1, "the Journalator copy of the Silk Cloth expiry is dropped, the addon's own stays")
        P.expect(failure["Silk Cloth"] and failure["Silk Cloth"].src == nil, "the one that is left is the addon's own")
        for _, f in ipairs(db.failures) do P.expect(not f.lost, "no post was written off as lost: " .. tostring(f.itemName)) end

        P.step("Read it in Activity")
        P.open("activity")
        P.choose(P.view().rangeDrop, "All time")
        P.click(P.view().pages.activity.viewButtons.ah)
        local pg = P.view().pages.activity
        local function rows(kind, name)
          return rowsOf(P, pg.frame, function(d) return d.kind == kind and d.itemName == name end)
        end
        P.eq(#rows("sold", "Runecloth"), 1, "the Runecloth sale is one row")
        P.eq(#rows("sold", "Mageweave Cloth"), 1, "the Mageweave sale is one row")
        P.eq(#rows("expired", "Runecloth"), 0, "no expiry row says the Runecloth post was lost")
        P.eq(#rows("expired", "Silk Cloth"), 1, "one Silk Cloth expiry, not two")
        P.eq(#rows("cancelled", C_Item.GetItemNameByID(13446)), 1, "the cancel is one row")
        local linenRows = rows("expired", "Linen Cloth")
        if P.expect(#linenRows == 1, "the Linen Cloth expiry is one row") then
          local tip = P.hover(linenRows[1]) or ""
          local lost = plain(A.Util.Coins(300, true))
          P.expect(tip:find("Deposit lost " .. lost, 1, true), "its tooltip says the deposit lost was " .. lost, tip)
          P.unhover()
        end
        P.look("Activity after the relink")
        P.open("stats")
        P.look("Stats after the relink")
      end,
    },
  },
}
