local function openOther(P)
  P.open("activity")
  P.click(P.view().pages.activity.viewButtons.other)
  P.look("Other activity")
end

local function findMail(P, subject)
  for i, mail in ipairs(P.mail.list()) do
    if mail.subject == subject then return mail, i end
  end
end

return {
  {
    name = "mail-gold-only",
    title = "A player collects auction and letter gold without emptying their mailbox",
    covers = { "fal-283-mail-gold-only", "fal-303-mail-gold" },
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A, gross = P.A, 120000
      local id, count = 14047, 4
      local auction = AUCTION_SOLD_MAIL_SUBJECT:format("Runecloth (4)")
      P.step("Post Runecloth at the auction house")
      P.ah(true)
      P.game("the auctioneer quotes a 1s 50c deposit", function()
        C_AuctionHouse.CalculateCommodityDeposit = function() return 150 end
      end)
      P.press("post four Runecloth", C_AuctionHouse.PostCommodity, { itemID = id }, 2, count, gross / count)
      P.event("AUCTION_HOUSE_AUCTION_CREATED", 501)
      P.money(-150)
      P.ah(false)
      P.escape()
      P.step("Fill the mailbox and leave one auction sold")
      P.mail.add { sender = "Lumen", subject = "A letter to keep", body = "See you soon!" }
      P.mail.add { sender = "Orwen", subject = "Supplies and change", money = 4512, items = { { 2589, 2 } } }
      P.mail.add { sender = "Tallow", subject = "Pay on delivery", cod = 3300, items = { { 4306, 3 } } }
      P.mail.add { sender = "Brynn", subject = "Here is your share", money = 9123 }
      P.ahSell(id, count, gross, 150)
      local notice = P.db().soldNotices[1]
      P.expect(notice and notice.itemName == "Runecloth", "the buyer chat notice is recorded before opening the mailbox")
      P.mail.open()
      local saleMail = findMail(P, auction)
      P.expect(saleMail and not saleMail.wasRead, "the auction invoice starts unread")
      P.see("Take gold (3)")
      local gold = A.UI.MailGoldButton()
      P.look("Inbox and Take gold", { MailFrame, gold })
      local tooltip = P.hover(gold) or ""
      P.expect(tooltip:find("Items, letters and C.O.D.", 1, true), "the Take gold tooltip explains what stays in the inbox")

      P.step("Stop the sweep and resume it")
      local cash, bagCount = GetMoney(), C_Item.GetItemCount(2589)
      local mark = P.mark() + 1
      P.click(gold)
      P.see("Stop")
      P.click(gold)
      local stopped = GetMoney()
      P.wait(3)
      P.eq(GetMoney(), stopped, "no more gold is collected after pressing Stop")
      P.expect(P.has({ pattern = "^Take gold %(%d+%)$" }), "some eligible mail is still available after stopping")
      P.click(gold)
      P.wait(3)
      P.see("No gold")
      P.eq(GetMoney() - cash, saleMail and saleMail.money + 4512 + 9123 or 0, "only eligible gold reaches the wallet")
      P.eq(P.calls("TakeInboxItem", mark) + P.calls("AutoLootMailItem", mark) + P.calls("DeleteInboxItem", mark), 0,
        "Take gold never takes items or deletes mail")
      P.eq(C_Item.GetItemCount(2589), bagCount, "the attachment was not picked up")
      local mixed, cod = findMail(P, "Supplies and change"), findMail(P, "Pay on delivery")
      P.expect(mixed and mixed.money == 0 and mixed.items[1][1] == 2589 and mixed.items[1][2] == 2, "the mixed mail keeps its entire stack")
      P.expect(cod and cod.cod == 3300 and cod.items[1][2] == 3, "the C.O.D. mail and its attachments stay in the inbox")
      P.expect(findMail(P, "A letter to keep"), "the letter stays in the inbox")
      P.eq(findMail(P, auction), nil, "the collected auction mail leaves the inbox")
      P.step("Move Take gold and reopen the mailbox")
      local oldX = gold:GetLeft()
      P.drag(gold, 120, -42)
      local newX, newY = gold:GetLeft(), gold:GetTop()
      P.expect(newX > oldX + 40, "dragging moves the Take gold button")
      P.mail.close()
      P.mail.open()
      P.eq(gold:GetLeft(), newX, "Take gold stays at its moved horizontal position")
      P.eq(gold:GetTop(), newY, "Take gold stays at its moved vertical position")

      P.step("Read the sale and letter gold in Activity")
      P.mail.close()
      P.open("activity")
      P.see("Runecloth")
      local saleRow
      for _, hit in ipairs(P.all({ within = P.view().pages.activity.frame })) do
        local data = rawget(hit.f, "data")
        if data and data.kind == "sold" and data.itemName == "Runecloth" then saleRow = hit.f; break end
      end
      if P.expect(saleRow, "the Runecloth sale is a visible row") then
        local tip = P.hover(saleRow) or ""
        P.expect(tip:find("Buyer: Mirelle", 1, true) and tip:find("AH cut", 1, true), "the sale tooltip shows the buyer and cut")
      end
      P.notSee("(estimated)", "Take gold recorded the invoice instead of an estimate")
      P.look("Auction House activity")
      local sale = P.db().sales[1]
      P.eq(#P.db().sales, 1, "the sale was recorded exactly once")
      P.expect(sale and not sale.provisional and not sale.estimated and sale.buyer == "Mirelle" and sale.qty == count
        and sale.cut == 6000 and sale.gross == gross and sale.depositBack == 150, "the real invoice supplies quantity, buyer, gross, cut and returned deposit")
      local posting = sale and P.db().postings[sale.postingId]
      P.expect(posting and posting.auctionID == 501 and posting.state == "sold", "the invoice closes the player's listed auction")
      openOther(P)
      P.see("Orwen: Supplies and change")
      P.see("Brynn: Here is your share")
      P.eq(#P.db().other, 2, "the two non-AH takes appear once, with no duplicate of the sale")
      local bySource = {}
      for _, r in ipairs(P.db().other) do bySource[r.source] = r.amount end
      P.eq(bySource["Orwen: Supplies and change"], 4512, "mixed mail gold recorded in Other")
      P.eq(bySource["Brynn: Here is your share"], 9123, "gift gold recorded in Other")
      P.open("ledger")
      P.see("Where gold came from")
      P.look("Ledger after the mailbox")
    end,
  },
  {
    name = "mail-gold-cap",
    title = "Take gold stops at the current gold cap, not the old cap",
    covers = { "fal-303-mail-gold", "fal-329-gold-cap" },
    features = { "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.step("Collect gold above the old cap")
      P.money(3000000000 - GetMoney()) -- 300,000g
      P.mail.add { sender = "Finch", subject = "Lunch money", money = 500 }
      P.escape()
      P.mail.open()
      local gold = P.A.UI.MailGoldButton()
      P.click(gold)
      P.wait(3)
      P.eq(GetMoney(), 3000000500, "the old limit is not this client's cap")

      P.step("Try to collect a letter that would exceed the cap")
      local maxMoney = 99999999999
      P.money(maxMoney - 99 - GetMoney())
      P.mail.add { sender = "Finch", subject = "Gold to leave for later", money = 200 }
      local cash = GetMoney()
      P.click(gold)
      P.wait(8)
      P.eq(P.A.MailHelper.GoldCap(cash), maxMoney, "Take gold uses the 9,999,999g 99s 99c limit once the wallet is past 214,748g (MailHelper.lua:401-408; without MAX_MONEY the classic 2147483647 applies only to a smaller wallet)")
      P.eq(GetMoney(), cash, "a refused take does not change the wallet")
      P.see("Take gold (1)")
      local letter = findMail(P, "Gold to leave for later")
      P.expect(letter and letter.money == 200, "the uncollected gold stays in the letter")
      local warned
      for _, msg in ipairs(P.PG.chat) do if msg:find("gold cap reached", 1, true) then warned = true end end
      P.expect(warned, "chat explains why Take gold stopped")
      P.look("Inbox after a refused take", { MailFrame, gold })
      P.mail.close()
      openOther(P)
      P.see("Finch: Lunch money")
      P.notSee("Finch: Gold to leave for later", "uncollected gold is not income")
      -- The two wallet jumps that set the scene have no source: the recorder books them as Unattributed (FAL-308). They
      -- are not mail, so the mail lines are the rest.
      local mailLines, jumps = 0, 0
      for _, r in ipairs(P.db().other) do
        if r.source == "Unattributed" then jumps = jumps + 1 else mailLines = mailLines + 1 end
      end
      P.eq(mailLines, 1, "only the successfully collected mail contributes to Other gold")
      P.eq(jumps, 2, "the two unexplained wallet jumps are the only other lines")
    end,
  },
  {
    name = "mail-kept-stacks",
    title = "A player fills an alt's mail and keeps marked stock in their bags",
    covers = { "fal-312-mail-kept" },
    features = { "Selling" },
    boot = { data = "empty", pro = false },
    run = function(P)
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.step("Choose an AH alt and protect two stacks")
      -- Starting profile: the player's settings already route AH stock to this alt.
      P.game("load the player's configured AH alt", function() P.db().settings.mailRoutes = { { alt = "Maribel" } } end)
      P.slash("/fal kept Linen Cloth")
      P.slash("/fal kept Silk Cloth")
      P.eq(P.A.MailHelper.Source(), nil, "there is no third-party bag addon")
      P.expect(P.A.Kept.Is(P.db(), 4306), "Silk Cloth is marked kept")
      local linen, silk = C_Item.GetItemCount(2589), C_Item.GetItemCount(4306)
      P.escape()
      P.mail.open()
      P.click({ text = "Send Mail", within = MailFrame })
      P.notSee("Take gold", "Take gold is confined to the Inbox tab")
      P.see("Ledger Mail")
      local panel = P.A.UI.MailHelperFrame()
      if not P.expect(panel, "the mail helper is visible beside Send Mail") then return end
      P.look("Mail helper beside Send Mail", { panel })
      local tip = P.hover(panel.lines[1]) or ""
      P.expect(not tip:find("Linen Cloth", 1, true) and not tip:find("Silk Cloth", 1, true), "the AH route leaves both protected items off its list")
      P.step("Fill the mail without sending it")
      local mark = P.mark() + 1
      P.click(panel.lines[1])
      P.eq(SendMailNameEditBox:GetText(), "Maribel", "the helper fills the To field")
      P.expect(GetSendMailItem(1) ~= nil, "the helper attached some eligible stock")
      for i = 1, ATTACHMENTS_MAX_SEND do
        local _, id = GetSendMailItem(i)
        P.expect(id ~= 2589 and id ~= 4306, "no protected item was attached to the mail")
      end
      P.eq(C_Item.GetItemCount(2589), linen, "the kept linen stays in the bags")
      P.eq(C_Item.GetItemCount(4306), silk, "the whole silk stack stays in the bags")
      P.eq(P.calls("SendMail", mark), 0, "the helper fills but does not send")
      P.click(panel.cog)
      P.see("Mail helper")
      P.look("Settings reached from the Mail helper")
      local cfg = P.view().pages.settings
      local check = cfg.keys.mailGold.control
      if not P.has(check) then P.wheel(cfg.scroll, -3) end
      P.click(check)
      P.mail.close()
      P.escape()
      P.mail.open()
      P.expect(not P.A.UI.MailGoldButton() or not P.A.UI.MailGoldButton():IsVisible(), "disabling Take gold hides its Inbox button")
      P.mail.close()
    end,
  },
  {
    name = "mail-toast-fit",
    title = "A player collects mail of every kind and the summary toast keeps its closed line to one line, at every text size",
    covers = { "fal-340-toast-fit" },
    features = { "Selling", "What gets counted" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      local MT = A.UI.MailToast
      local AH = "Auction House"
      -- One mailbox visit: six kinds of mail arrive and the player presses Take on each; the toast shows when the
      -- collecting goes quiet. The Take button of the first row is the mail that is left, as the rows close up.
      local function collect()
        P.mail.add { sender = AH, subject = AUCTION_SOLD_MAIL_SUBJECT:format("Linen Cloth (20)"), money = 500000 }
        P.mail.add { sender = "Altcharacter", subject = "gold", money = 10000000 }
        P.mail.add { sender = "Vendor", subject = "ore", cod = 300, items = { { 2589, 20 } } }
        P.mail.add { sender = AH, subject = AUCTION_WON_MAIL_SUBJECT:format("Silk Cloth (5)"), items = { { 4306, 5 } } }
        P.mail.add { sender = AH, subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Peacebloom"), items = { { 14047, 2 } } }
        P.mail.add { sender = AH, subject = AUCTION_REMOVED_MAIL_SUBJECT:format("Earthroot"), items = { { 14047, 3 } } }
        P.mail.open()
        for _ = 1, 6 do P.mail.clickTake(1) end
        P.eq(#P.mail.list(), 0, "every mail was taken")
        P.wait(A.MailSummary.IDLE + 1)
        P.mail.close()
      end
      -- The text is drawn in runs, and the renderer spaces them its own way: compare without spaces.
      local function squash(t) return (P.Ids.plain(t or ""):gsub("%s+", "")) end
      local function drawn(t, why)
        P.expect(squash(P.text()):find(squash(t), 1, true), why .. ": \"" .. squash(t) .. "\" is not drawn")
      end
      local function closedLine(where)
        local f = MT.Frame()
        if not P.expect(f and f:IsShown(), where .. ": the summary toast shows after the collecting") then return end
        P.expect(not f.open, where .. ": it starts closed")
        local counts = f.counts
        P.expect(counts:IsShown(), where .. ": the closed line is shown")
        local lay = PG.textLayout(counts, counts:GetWidth())
        P.expect(#lay.lines == 1 and not lay.cut, where .. ": the closed line is one line (" .. #lay.lines .. " lines, cut " .. tostring(lay.cut) .. ")",
          counts:GetText())
        local _, size = counts:GetFont()
        P.expect(counts:GetStringHeight() < 2 * size, where .. ": the closed line is one font high, not wrapped (" ..
          counts:GetStringHeight() .. " for a " .. size .. " font)")
        P.expect(f:GetHeight() <= 40, where .. ": the closed strip is one line tall (" .. f:GetHeight() .. ")")
        local l, b, w, h = counts:GetRect()
        local L, B, W, H = f:GetRect()
        P.expect(l >= L - 0.5 and l + w <= L + W + 0.5 and b >= B - 0.5 and b + h <= B + H + 0.5,
          where .. ": the closed line stays inside the toast")
        local shown = P.Ids.plain(counts:GetText())
        drawn(shown, where .. ": the closed line is drawn whole")
        P.expect(squash(shown):find(squash(A.L["sold"]), 1, true), where .. ": the closed line counts the sale", shown)
        local folded = false
        for n = 1, 6 do if shown:find(P.Ids.plain(A.L["+%s more"]:format(n)), 1, true) then folded = true end end
        P.expect(folded, where .. ": the counts that do not fit are folded into \"+N more\"", shown)
        P.look(where .. " toast", { f })
        return f
      end
      local function card(f, where)
        P.click(f)
        P.expect(f.open, where .. ": a click opens the card")
        local rows = MT.Rows(A.MailSummary.Summary())
        P.eq(#rows, 6, where .. ": the card has a row for each of the six kinds")
        for _, r in ipairs(rows) do
          drawn(r[1], where .. ": the card lists the row, which the closed line folded away")
        end
        P.look(where .. " card", { f })
        P.rightClick(f)
        P.expect(not f:IsShown(), where .. ": a right-click closes it")
        P.wait(1)
      end

      P.step("the default text size")
      collect()
      local f = closedLine("default text")
      if f then card(f, "default text") end

      P.step("the largest text size")
      P.textSize("largest")
      collect()
      f = closedLine("largest text")
      if f then card(f, "largest text") end

      P.step("back to the default size on the same toast")
      P.textSize("normal")
      collect()
      f = closedLine("default text again")
      if f then card(f, "default text again") end
    end,
  },
  {
    name = "mail-toast-dock",
    title = "A player collects mail and the summary toast sits under Take gold, moves where they drag it, and floats again when the mailbox closes",
    covers = { "fal-641-mail-toast-dock" },
    features = { "Selling", "What gets counted" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A = P.A
      local MT = A.UI.MailToast
      local function near(a, b, why) return P.expect(a and b and math.abs(a - b) < 1.5, why, tostring(a) .. " vs " .. tostring(b)) end
      P.step("collect a sale with the mailbox open")
      P.mail.add { sender = "Auction House", subject = AUCTION_SOLD_MAIL_SUBJECT:format("Linen Cloth (20)"), money = 500000 }
      P.mail.open()
      P.mail.clickTake(1)
      P.wait(A.MailSummary.IDLE + 1)
      local f, gold = MT.Frame(), A.UI.MailGoldButton()
      if not P.expect(f and f:IsShown() and gold and gold:IsShown(), "the toast shows beside Take gold") then return end
      near(f:GetTop(), gold:GetBottom() - 3, "the toast's top sits just under Take gold")
      near(f:GetLeft(), gold:GetLeft(), "the toast's left lines up with Take gold")
      P.look("Toast docked under Take gold", { MailFrame, gold, f })

      P.step("drag it: the offset is saved at the mailbox only")
      local l0, t0 = f:GetLeft(), f:GetTop()
      P.drag(f, 60, -40)
      local settings = P.db().settings
      P.expect(type(settings.mailToastDock) == "table", "the offset from the dock is saved")
      P.expect(settings.mailToastPos == nil, "the floating spot is untouched")
      -- the drag starts once the cursor passes the click threshold, so the toast trails the cursor by that first step
      local l1, t1 = f:GetLeft(), f:GetTop()
      P.expect(l1 - l0 > 30 and l1 - l0 <= 60 and t0 - t1 > 20 and t0 - t1 <= 40, "the toast followed the drag right and down",
        (l1 - l0) .. "," .. (t0 - t1))
      near(settings.mailToastDock.x, l1 - l0, "the saved offset is how far it moved (x)")
      near(settings.mailToastDock.y, t1 - t0, "the saved offset is how far it moved (y)")

      P.step("close the mailbox: the toast stays, at its floating spot")
      P.mail.close()
      P.expect(f:IsShown(), "the toast outlives the mailbox")
      near(f:GetTop(), UIParent:GetTop() - 140, "it is back at its floating spot")

      P.step("open the mailbox again: the toast moves to the dock, with the saved offset")
      P.mail.open()
      near(f:GetLeft(), gold:GetLeft() + settings.mailToastDock.x, "it moved to the dock with its offset (left)")
      near(f:GetTop(), gold:GetBottom() - 3 + settings.mailToastDock.y, "it moved to the dock with its offset (top)")
      P.mail.close()

      P.step("reset puts both spots back")
      MT.ResetPosition()
      P.expect(settings.mailToastDock == nil and settings.mailToastPos == nil, "reset clears both spots")
    end,
  },
  {
    name = "mail-gold-open",
    title = "With no gold in the mail, Take gold is greyed out and does nothing, and the Ledger Mail lines sit centred at every text size",
    covers = { "fal-351-gold-open" },
    features = { "Selling", "What gets counted" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      local function greyed(b)
        local desaturated = false
        for _, r in ipairs({ b:GetRegions() }) do
          if r:GetObjectType() == "Texture" and r:IsDesaturated() then desaturated = true end
        end
        return desaturated and b:GetFontString():GetFontObject() == A.UI.Skin.Fonts.disable
      end
      local function coloured(b)
        local desaturated = false
        for _, r in ipairs({ b:GetRegions() }) do
          if r:GetObjectType() == "Texture" and r:IsDesaturated() then desaturated = true end
        end
        return not desaturated and b:GetFontString():GetFontObject() == A.UI.Skin.Fonts.normal
      end
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")

      P.step("Open a mailbox that holds a letter, a parcel and a C.O.D. package, but no gold")
      P.mail.add { sender = "Lumen", subject = "A letter to keep", body = "See you soon!" }
      P.mail.add { sender = "Orwen", subject = "Cloth for you", items = { { 2589, 2 } } }
      P.mail.add { sender = "Tallow", subject = "Pay on delivery", cod = 3300, items = { { 4306, 3 } } }
      P.escape()
      P.mail.open()
      local gold = A.UI.MailGoldButton()
      if not P.expect(gold and gold:IsVisible(), "the Take gold button is beside the Inbox tab") then return end
      P.see("Take gold")
      P.notSee("Take gold (", "there is no gold to count")
      P.expect(greyed(gold), "the button is drawn greyed out: disabled label and no colour in its art")
      P.look("Inbox with no gold in the mail", { MailFrame, gold })
      local tip = P.hover(gold) or ""
      P.expect(tip:find("No gold in your mail", 1, true), "hovering the greyed-out button still explains that there is no gold", tip)

      P.step("Press the greyed-out button")
      local cash, mark, chats = GetMoney(), P.mark() + 1, #PG.chat
      P.click(gold)
      P.wait(2)
      P.eq(P.calls("TakeInboxItem", mark) + P.calls("TakeInboxMoney", mark) + P.calls("AutoLootMailItem", mark)
        + P.calls("DeleteInboxItem", mark), 0, "pressing it takes and deletes nothing")
      P.eq(GetMoney(), cash, "the wallet does not change")
      P.eq(#P.mail.list(), 3, "all three mails stay in the inbox")
      P.eq(#PG.chat, chats, "pressing it prints nothing in chat")
      P.see("Take gold", "the label is unchanged after the press")
      P.expect(not A.MailHelper.GoldRunning(), "no sweep started")
      local x, y = gold:GetLeft(), gold:GetTop()
      P.drag(gold, 60, -30)
      P.expect(gold:GetLeft() > x + 20 and gold:GetTop() < y, "the greyed-out button can still be dragged")
      P.expect(greyed(gold), "and stays greyed out where it was dropped")

      P.step("Gold arrives in the mail, and goes again once taken")
      P.mail.add { sender = "Brynn", subject = "Here is your share", money = 5000 }
      P.wait(1)
      P.see("Take gold (1)")
      P.expect(coloured(gold), "with gold to take the button is drawn in its usual colours")
      P.look("Inbox with gold in the mail", { MailFrame, gold })
      P.click(gold)
      P.wait(3)
      P.eq(GetMoney() - cash, 5000, "Take gold took just the gold")
      P.see("Take gold")
      P.expect(greyed(gold), "with the gold gone the button is greyed out again")
      P.eq(#P.mail.list(), 3, "the letter, the parcel and the C.O.D. package stay")

      P.step("Open Send Mail and read the Ledger Mail panel")
      -- The player's AH alt is set, and their language words the line longer than the panel's usual 180 allows.
      P.game("load the player's AH alt and a translation with longer labels", function()
        P.db().settings.mailRoutes = { { alt = "Maribel" } }
        rawset(P.A.L, "Send %d %s", "Preparar %d objetos para %s ya")
      end)
      P.click({ text = "Send Mail", within = MailFrame })
      P.see("Ledger Mail")
      local panel = A.UI.MailHelperFrame()
      if not P.expect(panel and panel:IsVisible(), "the Ledger Mail panel is beside Send Mail") then return end
      local function centred(where)
        local widest = 0
        P.expect(#panel.lines > 0, where .. ": the panel has lines")
        for i, line in ipairs(panel.lines) do
          -- the row is the line and its paper plane (FAL-362), with equal margins from the panel's edges
          local left, right = line:GetLeft() - panel:GetLeft(), panel:GetRight() - line.to:GetRight()
          P.expect(math.abs(left - right) <= 1, string.format("%s: row %d is off-centre (%.1f from the left edge, %.1f from the right)",
            where, i, left, right))
          local fs = line:GetFontString()
          P.expect(not PG.textLayout(fs, fs:GetWidth()).cut, where .. ": line " .. i .. " shows its label whole", line:GetText())
          widest = math.max(widest, fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth())
        end
        P.expect(panel:GetWidth() >= widest + 24, string.format("%s: the panel (%.0f wide) holds the widest label (%.0f)",
          where, panel:GetWidth(), widest))
        P.look(where, { panel })
      end
      centred("Ledger Mail at the default text size")
      local narrow = panel:GetWidth()
      P.expect(narrow > 180, string.format("a long route label widens the panel past its usual 180 (%.0f)", narrow))
      P.step("Raise the text to the largest size")
      P.textSize("largest")
      P.wait(0.5)
      P.expect(panel:IsVisible(), "the open panel refits itself as the text grows")
      centred("Ledger Mail at the largest text size")
      P.expect(panel:GetWidth() >= narrow, "a bigger text never narrows the panel")
      P.step("Back at the Inbox the greyed-out button still fits its label")
      P.click({ text = "Inbox", within = MailFrame })
      P.see("Take gold")
      local fs = gold:GetFontString()
      P.expect(not PG.textLayout(fs, fs:GetWidth()).cut, "the Take gold label is whole at the largest text size")
      P.look("Inbox at the largest text size", { MailFrame, gold })
      P.textSize("normal")
      P.mail.close()
    end,
  },
  {
    name = "mail-to-alt",
    title = "Ledger Mail's paper plane and the arrow beside To: put an alt in To: in one click and attach nothing",
    covers = { "fal-362-mail-to-button" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      -- nothing goes into the mail: no attachment, no item moved, no mail sent
      local function nothingAttached(mark, why)
        for i = 1, ATTACHMENTS_MAX_SEND do
          if GetSendMailItem(i) then P.emit("expectation", "fail", why, "attachment slot " .. i .. " holds an item") end
        end
        P.eq(P.calls("ClickSendMailItemButton", mark) + P.calls("UseContainerItem", mark) + P.calls("PickupContainerItem", mark)
          + P.calls("SendMail", mark), 0, why .. ": nothing is attached and nothing is sent")
      end

      P.step("the player has an AH alt and opens Send Mail")
      -- the alts the ledger has seen on this realm: Brynna, Cassiel, Dunmar and Elowen; Brynna takes the AH stock
      P.game("load the player's AH alt", function() P.db().settings.mailRoutes = { { alt = "Brynna" } } end)
      P.escape()
      P.mail.open()
      P.click({ text = "Send Mail", within = MailFrame })
      local panel = A.UI.MailHelperFrame()
      if not P.expect(panel and panel:IsVisible(), "the Ledger Mail panel is beside Send Mail") then return end
      local plane, noAlt = panel.lines[1].to, panel.lines[2].to
      if not P.expect(plane and noAlt, "each Ledger Mail row has a paper plane") then return end
      P.type(SendMailNameEditBox, "Someone")
      P.look("Ledger Mail with its paper planes", { SendMailFrame, panel })

      P.step("the paper plane on the AH row")
      P.expect(plane:IsEnabled(), "the plane of the row with an alt can be pressed")
      P.expect(not noAlt:IsEnabled(), "the plane of the row without an alt is greyed out")
      local tip = P.hover(plane) or ""
      P.expect(tip:find("To: Brynna", 1, true), "the plane names the alt it fills in", tip)
      P.expect(tip:find("Fill To:", 1, true), "the plane says it fills only To:", tip)
      P.unhover()
      local mark = P.mark() + 1
      P.click(plane)
      P.eq(SendMailNameEditBox:GetText(), "Brynna", "one click puts the alt in To:")
      nothingAttached(mark, "the paper plane")

      P.step("the greyed-out plane does nothing")
      P.type(SendMailNameEditBox, "Someone")
      mark = P.mark() + 1
      P.click(noAlt)
      P.eq(SendMailNameEditBox:GetText(), "Someone", "To: keeps what the player typed")
      nothingAttached(mark, "the greyed-out plane")

      P.step("the arrow beside To: lists the alts in their class colours")
      P.game("Cassiel, a mage, has logged in once", function()
        P.db().classes["Cassiel-" .. A.Util.Realm()] = "MAGE"
        rawset(_G, "RAID_CLASS_COLORS", RAID_CLASS_COLORS or { MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" } })
      end)
      local arrow = A.UI.MailToMenuButton()
      if not P.expect(arrow and arrow:IsVisible(), "an arrow sits beside the To: box") then return end
      local bl, _, bw = SendMailNameEditBox:GetRect()
      P.expect(arrow:GetLeft() >= bl + bw and arrow:GetLeft() - (bl + bw) <= 4, "the arrow is just right of the To: box")
      tip = P.hover(arrow) or ""
      P.expect(tip:find("Pick an alt for To:", 1, true), "the arrow says what it does", tip)
      P.unhover()
      P.click(arrow)
      local names = {}
      for _, e in ipairs(P.menu()) do names[#names + 1] = e.label end
      local listed = table.concat(names, ",")
      P.expect(listed:find("Brynna,Cassiel,Dunmar,Elowen", 1, true), "the menu lists this realm's alts by name", listed)
      P.expect(not listed:find("Aldric", 1, true), "the menu leaves out the character playing", listed)
      local raw
      for _, e in ipairs(P.menu()) do if e.label == "Cassiel" then raw = P.menuRow(e.i).txt:GetText() end end
      local c = RAID_CLASS_COLORS.MAGE
      P.expect(raw and raw:find("|c" .. (c.colorStr or ""), 1, true), "Cassiel shows in the mage colour", raw)
      P.look("To: alt menu", { SendMailFrame, PG.menu })
      mark = P.mark() + 1
      P.pick("Cassiel")
      P.eq(SendMailNameEditBox:GetText(), "Cassiel", "picking an alt puts it in To:")
      nothingAttached(mark, "the alt menu")

      P.step("with Postal, the arrow moves right of Postal's contact button")
      local bb
      P.game("Postal shows its contact button beside To:", function()
        bb = CreateFrame("Button", "Postal_BlackBookButton", SendMailFrame)
        bb:SetSize(25, 25); bb:SetPoint("LEFT", SendMailNameEditBox, "RIGHT", -2, 2)
        P.mail.close(); P.mail.open()
      end)
      P.click({ text = "Send Mail", within = MailFrame })
      local bbl, _, bbw = bb:GetRect()
      P.expect(arrow:GetLeft() >= bbl + bbw and arrow:GetLeft() - (bbl + bbw) <= 4, "the arrow sits just right of Postal's button, not over it")
      P.look("To: arrow beside Postal", { SendMailFrame })
      P.game("Postal is gone", function() bb:Hide(); rawset(_G, "Postal_BlackBookButton", nil) end)
      P.mail.close()
    end,
  },
}
