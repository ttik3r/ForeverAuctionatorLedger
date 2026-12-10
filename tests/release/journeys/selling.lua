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
}
