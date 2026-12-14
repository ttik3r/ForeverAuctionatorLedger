-- Gold waiting in the mailbox counts toward net worth (FAL-435): opening the mailbox records the gold in it (sales,
-- refunds, money from alts; C.O.D. is not gold), and taking it moves it to cash without a double count. It shows as the
-- MAIL column of the Net worth panel, in the Net worth chart's tooltip and export, and in the net worth beside the cog.
local SILK, LINEN = 4306, 2589

local function plain(P, s) return (P.Ids.plain(s or "")) end

-- This character's Net worth parts as the Ledger page reads them.
local function worth(P, me)
  local A = P.A
  for _, d in ipairs(A.Wallet.PerChar(P.db(), me, time(), A.UI.Extra().realm)) do
    if d.char == me then return d end
  end
end

return {
  name = "fal-435-mailbox-gold",
  title = "A player opens the mailbox, sees its gold in their net worth (panel, title bar, chart, export), and takes it without a double count",
  covers = { "fal-435-mailbox-gold" },
  features = { "How it works", "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A, L = P.A, P.A.L
    local view = P.view()
    local page = view.pages.ledger
    local me = A.Util.Char()
    local sale, refund, alt = 38190, 15000, 50000 -- a sale after its 5% cut, a refund, gold from an alt
    local mail = sale + refund + alt

    P.step("a character's net worth has no mailbox gold yet")
    P.size(1180, 700)
    P.open("ledger")
    P.choose(view.filters, me)
    local base = worth(P, me)
    if not P.expect(base, "the Net worth panel has a row for " .. me) then return end
    P.eq(base.mail or 0, 0, "no gold in the mailbox is counted")
    P.expect(not P.hover(view.gold):find("Gold in the mailbox", 1, true), "the title bar tooltip has no mailbox line")
    P.unhover()

    P.step("letters with gold, a refund, an alt's gold and a C.O.D. arrive; opening the mailbox counts the gold")
    P.ahSell(SILK, 20, 40200, 0)
    P.mail.add { sender = "Auction House", subject = "Outbid on Linen Cloth", money = refund }
    P.mail.add { sender = "Brynn", subject = "Here is your share", money = alt }
    P.mail.add { sender = "Tallow", subject = "Pay on delivery", cod = 30000, items = { { LINEN, 5 } } }
    P.mail.open()
    P.wait(3)
    local day = A.Wallet.DayOf(time())
    P.eq(P.db().inv[me].mailGold[day], mail, "the day's reading is the gold of every header, C.O.D. left out")
    local d = worth(P, me)
    P.eq(d.mail, mail, "net worth counts the mailbox gold")
    P.eq(d.value, d.gold + d.items + d.mail, "the net worth is cash, items and mailbox gold")

    P.step("the title bar number and its tooltip include the mailbox")
    local w = view.gold.worth
    P.eq(w and w.mail, mail, "the title bar's net worth counts the mailbox gold")
    P.eq(w and w.value, w and w.gold + w.items + w.mail, "it is cash, items and mailbox gold")
    P.eq(plain(P, view.gold.text:GetText()), plain(P, A.Util.CoinsShort(w.value)), "the number beside the cog is that total")
    local tip = P.hover(view.gold)
    P.expect(tip and tip:find("Gold in the mailbox", 1, true), "hovering it names the mailbox gold", tip)
    P.expect(tip and tip:find(plain(P, A.Util.Coins(mail, true)), 1, true), "with the amount", tip)
    P.unhover()

    P.step("the Net worth panel has a MAIL column with the gold")
    P.open("ledger")
    P.see("MAIL", "the Net worth panel's MAIL column")
    P.look("Net worth panel with the MAIL column")

    P.step("the Net worth chart's tooltip and its CSV export carry the mail")
    P.click(page.chartButtons.worth)
    local last
    local function walk(f)
      if f.point and f:IsVisible() and (not last or f.point.t > last.point.t) then last = f end
      for _, c in ipairs({ f:GetChildren() }) do walk(c) end
    end
    walk(page.goldChart.frame)
    if P.expect(last, "the chart has a point for today") then
      local ctip = P.hover(last)
      P.expect(ctip and ctip:find("Mailbox: " .. plain(P, A.Util.Coins(mail, true)), 1, true), "today's point lists the mailbox", ctip)
      P.unhover()
    end
    P.open("settings")
    local sp = view.pages.settings
    P.click(sp.rows.data)
    P.settingsTab("export")
    local target = { text = L["Export CSV..."], within = sp.scroll }
    while not P.has(target) do
      local before = sp.scroll:GetVerticalScroll()
      P.wheel(sp.scroll, -4)
      if sp.scroll:GetVerticalScroll() == before then break end
    end
    P.click(target)
    local box = AHLedgerExportFrame
    local lines = {}
    for line in ((box and box.edit:GetText()) or ""):gmatch("[^\n]+") do lines[#lines + 1] = line end
    P.eq(lines[1], "Date,Gold,Items,Mail,Net worth", "the export has a Mail column")
    local final = lines[#lines] or ""
    P.expect(final:find("," .. mail .. ",", 1, true), "today's row holds the mailbox gold in it", final)
    local g, it, ml, v = final:match("^[^,]+,(%d+),(%d+),(%d+),(%d+)$")
    P.expect(g, "today's row has date, gold, items, mail and net worth", final)
    if g then P.eq(tonumber(v), tonumber(g) + tonumber(it) + tonumber(ml), "and the net worth adds it to cash and items") end
    P.escape()

    P.step("taking the gold moves it to cash; the net worth does not count it twice")
    P.open("ledger")
    local cash = GetMoney()
    for i = #P.mail.list(), 1, -1 do
      local m = P.mail.list()[i]
      if m.money > 0 then P.mail.clickTake(i); P.wait(0.5) end
    end
    P.wait(2)
    P.eq(GetMoney() - cash, mail, "the wallet got the gold")
    P.eq(P.db().inv[me].mailGold[day], 0, "the reading follows the inbox down to nothing")
    local after = worth(P, me)
    P.eq(after.mail or 0, 0, "no mailbox gold is counted any more")
    P.eq(after.gold + after.mail, d.gold + d.mail, "cash plus mail is what it was before taking: nothing counted twice")
    P.eq(after.gold - d.gold, mail, "the gold is in cash now")
    P.expect(not P.hover(view.gold):find("Gold in the mailbox", 1, true), "the title bar tooltip drops the mailbox line")
    P.unhover()
    P.look("Ledger after taking the gold")
  end,
}
