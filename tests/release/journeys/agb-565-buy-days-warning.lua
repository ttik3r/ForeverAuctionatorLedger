-- Buy quotes say how many days of sales they cover (AGB-565). A Sniper quote and a Mass buy quote for more than about
-- 3 days of the item's sales (the market's listings falling, 40% of them read as sales) add "That's about N days of
-- sales." It is only a note: the quantity stays as it was and Confirm still buys all of it. At 3 days or under, or for
-- an item with no sales data, there is no note. The Sniper shows it in its (?) next to the quote; Mass buy shows it
-- after the step's own text.
local DREAM, LINEN = 13463, 2589
local NOTE = "That's about %d days of sales."

local function plain(P, s) return P.Ids.plain(s or "") end

-- Seeds the sales of one item in Auctionator's history and in the add-on's own candles: its listings fall by `drop` a
-- day (the market takes 0.4 x drop units a day), or carry no listed counts at all when drop is nil (no sales data).
local function seedSales(P, id, drop)
  local A, D, db = P.A, P.PG.data, P.A.DB.Get()
  local key = tostring(id)
  local old = D.hist[key]
  local h = {}
  for i, e in ipairs(old) do
    h[i] = { rawDay = e.rawDay, minSeen = e.minSeen, maxSeen = e.maxSeen, available = drop and (400 + drop * (#old - i)) or nil }
  end
  D.hist[key] = h
  Auctionator.Database.db[key] = { m = D.cur[key] } -- the mock answers from its history, not from the stored entry
  local today = A.Market.DayOf(time(), A.Market.Day0())
  for day, c in pairs(db.candles[key] or {}) do c.a = drop and (400 + drop * (today - day)) or nil end
  A.History.Bump()
end

-- The note a quote of qty units carries when the item sells perDay a day: the rounded days, when over 3.
local function noteFor(qty, perDay)
  local days = math.floor(qty / perDay + 0.5)
  return days > 3 and NOTE:format(days) or nil
end

-- The Sniper's row for the commodity listing ranked first.
local function dreamRow(P, dp)
  for _, c in ipairs(P.all({ kind = "Button", within = dp.rlist.frame })) do
    local d = c.f.data
    if d and d.itemID == DREAM and d.commodity and d.rank == 1 then return c.f end
  end
end

return {
  name = "agb-565-buy-days-warning",
  title = "A Goblinomics player's Sniper and Mass buy quotes warn when they cover more than about 3 days of sales",
  covers = { "agb-565-buy-days-warning" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A, Sn, MB = P.A, P.A.Sniper, P.A.MassBuy
    local share = A.DealMath.MARKET_SHARE
    local start = P.mark()
    local realPopup = StaticPopup_Show
    StaticPopup_Show = function() end -- a quote that needs no confirmation window never opens one

    P.step("scan the Sniper's My list at the AH and open the Sniper")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
    P.click(panel.scanBtn)
    P.wait(1)
    P.click(panel.open)
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    local row = dreamRow(P, dp)
    if not P.expect(row ~= nil, "the scan ranked a Dreamfoil commodity listing first") then StaticPopup_Show = realPopup; return end
    P.expect(dp.helpButton:IsShown(), "the Sniper has its (?)")

    -- Buy on the first listing, the server's quote at its unit price; returns the pending quote and what the (?) says.
    local function quoteSniper(what)
      row = dreamRow(P, dp)
      if not P.expect(row ~= nil, what .. ": the ranked listing is on the list") then return end
      P.click({ text = A.L["Buy"], within = row })
      local p = Sn.Pending()
      if not P.expect(p and p.kind ~= "item", what .. ": Buy asks the server for a price") then return end
      P.event("COMMODITY_PRICE_UPDATED", row.data.unitPrice, row.data.unitPrice * p.qty)
      P.wait(1)
      p = Sn.Pending()
      if not P.expect(p and p.status == "confirm", what .. ": the quote is waiting for Confirm") then return end
      local tip = P.hover(dp.helpButton) or ""
      P.unhover()
      return p, tip:gsub("%s+", " ")
    end
    local function cancelSniper()
      P.click({ text = A.L["Cancel"], within = dreamRow(P, dp) })
      P.expect(Sn.Pending() == nil, "Cancel ends the quote")
    end
    -- The quote buys the quantity of the listing, the Confirm button names it and is enabled.
    local function quantityIntact(p, what)
      local confirm = { pattern = "^" .. A.L["Confirm %d\195\151 @ %s"]:match("^(.-)%%d") .. p.qty .. "\195\151", within = dp.rlist.frame }
      P.expect(P.has(confirm), what .. ": the Confirm button still offers all " .. p.qty .. " units")
      local btn = P.find(confirm)
      P.expect(btn and btn.f:IsEnabled(), what .. ": Confirm is enabled, nothing is blocked")
    end

    P.step("Dreamfoil sells 40 a day: the quote carries no days note")
    local p, tip = quoteSniper("fast seller")
    if not p then StaticPopup_Show = realPopup; return end
    local qty = p.qty
    P.expect(tip:find("Price quoted: " .. qty .. " units", 1, true), "the (?) says the quote: " .. qty .. " units", tip)
    P.expect(not tip:find("days of sales", 1, true), "a quote far under 3 days of sales shows no note", tip)
    P.eq(p.days, nil, "the quote carries no days")
    quantityIntact(p, "fast seller")
    cancelSniper()

    P.step("Dreamfoil sells 2 a day: the quote says how many days it covers, and nothing else changes")
    P.game("Dreamfoil's listings fall 5 a day: the market takes 2 a day", function() seedSales(P, DREAM, 5) end)
    local perDay = 5 * share
    P.eq(A.DealMath.SalesPerDay(DREAM, time()), perDay, "the market takes 2 Dreamfoil a day")
    p, tip = quoteSniper("slow seller")
    if not p then StaticPopup_Show = realPopup; return end
    P.eq(p.qty, qty, "the quote is for the same " .. qty .. " units")
    local note = noteFor(qty, perDay)
    P.expect(note ~= nil, "the quote is over 3 days of sales")
    P.expect(tip:find(note, 1, true), "the (?) says \"" .. tostring(note) .. "\"", tip)
    P.expect(tip:find("Price quoted: " .. qty .. " units", 1, true), "the note comes with the quote of " .. qty .. " units", tip)
    quantityIntact(p, "slow seller")
    P.look("sniper quote with a days note", { dp.frame })
    cancelSniper()

    P.step("a quote of exactly 3 days has no note, one just over it does")
    P.game("Dreamfoil sells " .. qty / 3 .. " a day: the quote is exactly 3 days", function() seedSales(P, DREAM, qty / 3 / share) end)
    p, tip = quoteSniper("3 days")
    if not p then StaticPopup_Show = realPopup; return end
    P.expect(math.abs(qty / A.DealMath.SalesPerDay(DREAM, time()) - 3) < 1e-9, "the quote is exactly 3 days of sales")
    P.expect(not tip:find("days of sales", 1, true), "exactly 3 days shows no note", tip)
    quantityIntact(p, "3 days")
    cancelSniper()
    P.game("Dreamfoil sells a little slower: the quote is 3.75 days", function() seedSales(P, DREAM, qty / 3.75 / share) end)
    p, tip = quoteSniper("3.75 days")
    if not p then StaticPopup_Show = realPopup; return end
    P.expect(tip:find(NOTE:format(4), 1, true), "3.75 days reads \"about 4\" and warns", tip)
    quantityIntact(p, "3.75 days")
    cancelSniper()

    P.step("an item with no sales data shows no note, however many units")
    P.game("Dreamfoil has no listed counts to read sales from", function() seedSales(P, DREAM, nil) end)
    P.eq(A.DealMath.SalesPerDay(DREAM, time()), nil, "its sales are unknown")
    p, tip = quoteSniper("no data")
    if not p then StaticPopup_Show = realPopup; return end
    P.expect(not tip:find("days of sales", 1, true), "no sales data: no note", tip)
    P.expect(tip:find("Price quoted: " .. qty .. " units", 1, true), "the quote itself is shown", tip)
    quantityIntact(p, "no data")
    cancelSniper()

    P.step("a warned quote still buys all of it: Confirm pays for every unit")
    P.game("Dreamfoil sells 2 a day again", function() seedSales(P, DREAM, 5) end)
    p, tip = quoteSniper("warned buy")
    if not p then StaticPopup_Show = realPopup; return end
    P.expect(tip:find(note, 1, true), "the quote carries its note", tip)
    P.click({ pattern = "^" .. A.L["Confirm %d\195\151 @ %s"]:match("^(.-)%%d"), within = dreamRow(P, dp) })
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 1, "Confirm sends the purchase")
    local sent
    for i, c in ipairs(P.Guard.calls) do
      if i > start and c.name == "ConfirmCommoditiesPurchase" then sent = c.args[2] end
    end
    P.eq(sent, qty, "for all " .. qty .. " units, the quantity the quote had")
    P.event("COMMODITY_PURCHASE_SUCCEEDED")
    P.wait(1)
    StaticPopup_Show = realPopup
    P.ah(false)

    -- ------------------------------------------------------------------------------------------ Mass buy
    local LINEN_QTY = 18
    local function startMass(m, item, qtyText, maxText)
      if m.newBtn:IsVisible() then P.click(m.newBtn) end
      P.type(m.itemBox, item)
      P.type(m.qtyBox, qtyText)
      P.type(m.maxBox, maxText)
      P.click(m.startBtn)
    end
    local function massText(m) return plain(P, m.state:GetText()) end

    P.step("the Mass buy tab: Linen Cloth sells 428 a day, so the next step and its quote carry no days note")
    P.ah(true)
    panel = A.UI.AHPanelFrame()
    local m = panel.mass
    local tab
    for _, t in ipairs(panel.tabs) do if t.key == "massbuy" then tab = t end end
    if not P.expect(tab and tab:IsVisible(), "the AH panel has a Mass buy tab") then return end
    P.click(tab)
    startMass(m, "Linen Cloth", tostring(LINEN_QTY), "40c")
    P.expect(MB.Status().active and MB.Status().itemID == LINEN, "Start begins a run for Linen Cloth", massText(m))
    P.expect(massText(m):find("Next: buy " .. LINEN_QTY, 1, true), "the next step buys " .. LINEN_QTY, massText(m))
    P.expect(not massText(m):find("days of sales", 1, true), "a fast seller: no days note on the next step", massText(m))
    P.press("press Buy next while the server quotes 27c each", function()
      m.buyBtn:GetScript("OnClick")(m.buyBtn)
      P.PG.fireEvent("COMMODITY_PRICE_UPDATED", 27, 27 * LINEN_QTY)
    end)
    P.wait(1)
    P.eq(m.buyBtn:GetText(), "Confirm " .. LINEN_QTY, "the quote waits for Confirm")
    P.expect(not massText(m):find("days of sales", 1, true), "a fast seller: no days note on the quote", massText(m))
    P.click(m.stopBtn)

    P.step("Linen Cloth sells 4 a day: 18 units is about 5 days, on the next step and on the quote")
    P.game("Linen Cloth's listings fall 10 a day: the market takes 4 a day", function() seedSales(P, LINEN, 10) end)
    local linenNote = noteFor(LINEN_QTY, 10 * share)
    P.eq(linenNote, NOTE:format(5), "18 units at 4 a day is 4.5 days: about 5")
    startMass(m, "Linen Cloth", tostring(LINEN_QTY), "40c")
    P.expect(massText(m):find("Next: buy " .. LINEN_QTY .. " at about", 1, true), "the next step still buys all " .. LINEN_QTY, massText(m))
    P.expect(massText(m):find(linenNote, 1, true), "the next step says \"" .. linenNote .. "\"", massText(m))
    P.eq(m.buyBtn:GetText(), "Buy next " .. LINEN_QTY, "Buy next offers the " .. LINEN_QTY .. " ordered")
    P.expect(m.buyBtn:IsEnabled(), "Buy next is enabled")
    P.look("mass buy next step with a days note", { panel })
    P.press("press Buy next while the server quotes 27c each", function()
      m.buyBtn:GetScript("OnClick")(m.buyBtn)
      P.PG.fireEvent("COMMODITY_PRICE_UPDATED", 27, 27 * LINEN_QTY)
    end)
    P.wait(1)
    P.eq(m.buyBtn:GetText(), "Confirm " .. LINEN_QTY, "the quote offers Confirm for all " .. LINEN_QTY)
    P.expect(m.buyBtn:IsEnabled(), "Confirm is enabled")
    P.expect(massText(m):find(linenNote, 1, true), "the quote says \"" .. linenNote .. "\"", massText(m))
    P.eq(MB.Status().quote and MB.Status().quote.qty, LINEN_QTY, "the quote is for the quantity ordered")
    P.look("mass buy quote with a days note", { panel })
    local confirmed = P.calls("ConfirmCommoditiesPurchase", start + 1)
    P.click(m.buyBtn)
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), confirmed + 1, "Confirm buys with the note showing")
    local bought
    for i, c in ipairs(P.Guard.calls) do
      if i > start and c.name == "ConfirmCommoditiesPurchase" then bought = c.args[2] end
    end
    P.eq(bought, LINEN_QTY, "all " .. LINEN_QTY .. " units, as ordered")
    P.wait(1)

    P.step("Linen Cloth sells exactly 6 a day: 18 units is 3 days, and there is no note")
    P.game("Linen Cloth's listings fall 15 a day: the market takes 6 a day", function() seedSales(P, LINEN, 15) end)
    startMass(m, "Linen Cloth", tostring(LINEN_QTY), "40c")
    P.expect(massText(m):find("Next: buy " .. LINEN_QTY, 1, true), "the next step buys " .. LINEN_QTY, massText(m))
    P.expect(not massText(m):find("days of sales", 1, true), "3 days or under: no note on the next step", massText(m))
    P.press("press Buy next while the server quotes 27c each", function()
      m.buyBtn:GetScript("OnClick")(m.buyBtn)
      P.PG.fireEvent("COMMODITY_PRICE_UPDATED", 27, 27 * LINEN_QTY)
    end)
    P.wait(1)
    P.expect(not massText(m):find("days of sales", 1, true), "3 days or under: no note on the quote", massText(m))
    P.eq(m.buyBtn:GetText(), "Confirm " .. LINEN_QTY, "the quote waits for Confirm")
    P.click(m.stopBtn)

    P.step("Dreamfoil has no sales data: no note, however many units")
    P.game("Dreamfoil has no listed counts to read sales from", function() seedSales(P, DREAM, nil) end)
    P.eq(A.DealMath.SalesPerDay(DREAM, time()), nil, "its sales are unknown")
    startMass(m, "Dreamfoil", tostring(LINEN_QTY), "60g")
    P.expect(MB.Status().active and MB.Status().itemID == DREAM, "Start begins a run for Dreamfoil", massText(m))
    P.expect(massText(m):find("Next: buy " .. LINEN_QTY, 1, true), "the next step buys " .. LINEN_QTY, massText(m))
    P.expect(not massText(m):find("days of sales", 1, true), "no sales data: no note on the next step", massText(m))
    local unit = MB.Status().next.unit
    P.press("press Buy next while the server quotes the listed price", function()
      m.buyBtn:GetScript("OnClick")(m.buyBtn)
      P.PG.fireEvent("COMMODITY_PRICE_UPDATED", unit, unit * LINEN_QTY)
    end)
    P.wait(1)
    P.expect(not massText(m):find("days of sales", 1, true), "no sales data: no note on the quote", massText(m))
    P.eq(m.buyBtn:GetText(), "Confirm " .. LINEN_QTY, "the quote waits for Confirm")
    P.expect(m.buyBtn:IsEnabled(), "and it is enabled")
    P.click(m.stopBtn)
  end,
}
