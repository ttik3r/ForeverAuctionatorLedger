-- Items Auctionator has never priced (AGB-475): Market's detail header says "vendor <price>" instead of "no price", the
-- Bags page's Bank and Mail columns show what a vendor pays instead of a dash, and the net worth counts the item at it,
-- with no AH cut. An item Auctionator has priced before (a history, even with no price today) is not valued that way.
local BRANCH, TUNIC = 15118, 15127 -- vendor-only items in the playground world: 330 and 450 copper at a vendor, no Auctionator price

local function plain(s)
  return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function rowOf(col, id)
  for _, r in ipairs(col.rows) do
    if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
  end
end

-- The player's own row in the Simple Ledger page's Net worth panel (row data d: char, items, value).
local function worthRow(P)
  P.open("ledger")
  P.click(P.view().pages.ledger.layoutButtons.simple)
  local me = P.A.Util.Char()
  for _, c in ipairs(P.all({ kind = "Button" })) do
    local d = c.f.d
    if d and d.char == me and d.items then return c.f end
  end
end

return {
  name = "agb-475-vendor-fallback",
  title = "A player holds items only a vendor buys: Market, Bags' Bank and Mail columns and the net worth use the vendor price",
  covers = { "agb-475-vendor-fallback" },
  features = { "What gets counted", "Selling" },
  boot = { pro = false },
  run = function(P)
    local A, U = P.A, P.A.Util
    local me = U.Char()
    local vendorOf = A.History.VendorPrice
    local branchPrice, tunicPrice = vendorOf(BRANCH), vendorOf(TUNIC)
    if not P.expect(branchPrice and tunicPrice, "both items have a vendor price in the playground", tostring(branchPrice) .. " " .. tostring(tunicPrice)) then return end
    P.expect(not A.Market.CurrentPrice(tostring(BRANCH)) and not A.Market.CurrentPrice(tostring(TUNIC)), "Auctionator has no price for either")

    P.game("Auctionator once priced the tunic, but has no price for it today", function()
      local adb = Auctionator.Database
      local priceHistory = adb.GetPriceHistory
      local day = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
      function adb:GetPriceHistory(key)
        if tostring(key) ~= tostring(TUNIC) then return priceHistory(self, key) end
        return { { rawDay = day - 5, minSeen = 900, maxSeen = 900, available = 3 } }
      end
      A.History.Bump()
      A.Data.Changed()
    end)
    P.eq(A.History.VendorPrice(TUNIC), tunicPrice, "the vendor still pays the same")

    P.step("Market: an item only a vendor buys reads vendor <price>, not no price")
    local s = P.db().settings
    local gid = A.Watch.Create(s, "Odds")
    A.Watch.Add(s, BRANCH, gid)
    A.Watch.Add(s, TUNIC, gid)
    P.open("market")
    local mv = P.view().pages.market
    P.click({ text = "Odds", within = mv.groupList })
    local function pickRow(id)
      for _, c in ipairs(P.all({ kind = "Button", within = mv.results.frame })) do
        if c.f.data and c.f.data.itemID == id then P.click(c.f); return true end
      end
    end
    P.expect(pickRow(BRANCH), "the branch has a row in the group")
    local function norm(t) return (t:gsub("%s+", " ")) end
    P.expect(norm(P.text()):find(norm(("vendor %s"):format(plain(U.CoinsShort(branchPrice)))), 1, true), "the detail header says what a vendor pays")
    P.notSee("no price", "and not that it has no price")
    P.look("Market detail with a vendor price")
    P.expect(pickRow(TUNIC), "the tunic has a row in the group")
    P.expect(not norm(P.text()):find(norm(("vendor %s"):format(plain(U.CoinsShort(tunicPrice)))), 1, true), "an item Auctionator once priced is not shown at its vendor price")

    P.step("Bags > Stash: Bank and Mail columns show what a vendor pays instead of a dash")
    P.game("the bank and the mail hold some of each", function()
      local now = time()
      local inv = P.db().inv[me] or { t = {} }
      P.db().inv[me] = inv
      inv.bank, inv.mail = { [BRANCH] = 3 }, { [BRANCH] = 2, [TUNIC] = 1 }
      inv.t = inv.t or {}
      inv.t.bank, inv.t.mail = now - 60, now - 60
      A.Data.Changed()
    end)
    P.open("bags")
    P.wait(4)
    local bc = P.view().pages.bags.columns
    P.click(bc.viewButtons.stash)
    P.eq(bc:Char(), me, "Stash opens on the character being played")
    P.see("Bank")
    P.see("Mail")
    local bank, mail = bc.cols[2], bc.cols[3]
    local function amount(col, id, why)
      local r = rowOf(col, id)
      if not P.expect(r, why .. ": the row is listed") then return nil end
      return plain(r.amount:GetText())
    end
    P.eq(amount(bank, BRANCH, "Bank branch"), plain(U.CoinsShort(3 * branchPrice)), "3 in the bank are worth three vendor prices")
    P.eq(amount(mail, BRANCH, "Mail branch"), plain(U.CoinsShort(2 * branchPrice)), "2 in the mail are worth two vendor prices")
    P.eq(amount(mail, TUNIC, "Mail tunic"), "-", "the tunic Auctionator once priced stays a dash")
    P.look("bags stash with vendor prices")

    P.step("net worth counts the item at its vendor price, with no AH cut")
    P.wait(1000) -- the add-on values what you hold at most every ten minutes
    P.bagAdd(2589, 1) -- a priced item: the first valuation of the visit
    P.wait(1)
    local row = worthRow(P)
    if not P.expect(row, "the Ledger page has the player's own Net worth row") then return end
    local base = row.d.items
    P.wait(610)
    P.bagAdd(BRANCH, 4)
    P.wait(1)
    row = worthRow(P)
    local withBranch = row and row.d.items or 0
    P.eq(withBranch - base, 4 * branchPrice, "four branches add four vendor prices, uncut")
    P.wait(610)
    P.bagAdd(TUNIC, 2)
    P.wait(1)
    row = worthRow(P)
    local tunicAdd = (row and row.d.items or 0) - withBranch
    P.eq(tunicAdd, 2 * A.Market.HeldValue(tostring(TUNIC), time(), P.db()), "tunics Auctionator has a history for count at their median after the cut")
    P.expect(tunicAdd ~= 2 * tunicPrice, "and not at their vendor price")
    P.look("net worth with vendor-priced items")

    P.step("Stats > Capital: Stock counts the item at its vendor price too, with no AH cut")
    P.slash("/agb pro on")
    P.open("stats")
    local st = P.view().pages.stats
    P.click(st.rows.capital)
    local function counted() -- "29 of 56 items": the items with a price and a cost, of those held
      local n, of = P.text():match("(%d+) of (%d+) items")
      return tonumber(n), tonumber(of)
    end
    local before, held = counted()
    local valueBefore = A.Capital.Cached(P.db(), nil, time()).value
    P.game("the player gave the branch a cost of 100c", function() A.Cost.SetOverride(P.db(), { itemID = BRANCH }, 100) end)
    P.open("ledger")
    P.open("stats")
    P.click(st.rows.capital)
    local after, heldAfter = counted()
    P.eq(heldAfter, held, "Stock holds the same items")
    P.eq(after, before + 1, "the branch is counted once it has a price and a cost")
    local capital = A.Capital.Cached(P.db(), nil, time())
    local branch
    for _, r in ipairs(capital.rows) do if r.itemID == BRANCH then branch = r end end
    if P.expect(branch and branch.held >= 9, "Stock holds the branches of the bank, the mail and the bags", branch and tostring(branch.held)) then
      P.eq(capital.value - valueBefore, branch.held * branchPrice, "the branches add their vendor prices, uncut")
    end

    P.step("Ledger > Detailed > Wealth: the Stock line and the Held stock count the branches at their vendor price too")
    local function wealth()
      P.open("ledger")
      P.click(P.view().pages.ledger.layoutButtons.detailed)
      local text = P.text()
      local function gold(s) return tonumber(((s or ""):gsub(",", ""))) end
      return gold(text:match("Stock ([%d,]+)")), gold(text:match("([%d,]+)%s+now,"))
    end
    local stock0, held0 = wealth()
    if not P.expect(stock0 and held0, "Wealth shows the Stock line and the Held stock", tostring(stock0) .. " " .. tostring(held0)) then return end
    P.bagAdd(BRANCH, 10000) -- 3,300,000 copper: 330 gold at the vendor price
    P.wait(1)
    local stock1, held1 = wealth()
    P.expect(held1 and math.abs(held1 - held0 - 330) <= 1, "the Held stock grows by the branches' 330 gold of vendor price", tostring(held0) .. " -> " .. tostring(held1))
    P.expect(stock1 and math.abs(stock1 - stock0 - 330) <= 1, "and the Stock line by the same", tostring(stock0) .. " -> " .. tostring(stock1))
    P.look("Wealth with vendor-priced stock")
  end,
}
