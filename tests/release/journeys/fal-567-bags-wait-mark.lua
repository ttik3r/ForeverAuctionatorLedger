-- FAL-567: "(wait)" on a My Bags row. A row whose best way today is the vendor gets it when the usual AH price (the mean of
-- the last 60 days' lows) would pay more than the vendor by the sell verdict's margin, after the AH cut and the deposit.
-- The row's tooltip shows the usual AH net next to the vendor price. Settings > Selling > Sell verdict turns it on; it is
-- off by default.
local SWORD_LIKE, NEAR, AHBEST = 15760, 15503, 15690 -- one unit each in the playground bags; the vendor pays 34000, 3500 and 6500 copper
local MARK = "(wait)"
local SWITCH = "Mark vendor items worth waiting for"

-- Auctionator's daily lows by days ago, and the price today. Each falls into one of the three stories the journey tells.
local LOW = {
  -- the AH sank two weeks ago: today's price is far under the vendor, the older days were high (and days 60-70 higher still)
  [SWORD_LIKE] = function(d) if d < 14 then return 20000 elseif d < 60 then return 120000 end return 500000 end,
  -- usually 6333: net of the cut and the deposit it beats the vendor by about 16%, under the 25% margin
  [NEAR] = function(d) return d < 14 and 2500 or 7500 end,
  -- the AH pays well today and always has: its best way is the AH, never the vendor
  [AHBEST] = function() return 20000 end,
}
local TODAY = { [SWORD_LIKE] = 20000, [NEAR] = 2500, [AHBEST] = 20000 }

local function plain(P, s) return P.Ids.plain(s or "") end

-- The row of an item in the Bags page's columns, the column wheeled down as a player does until it is on screen.
local function bagRow(P, id)
  local function find()
    for _, col in ipairs(P.view().pages.bags.columns.cols) do
      for _, r in ipairs(col.rows) do
        if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r, col end
      end
    end
  end
  local r, col = find()
  if r then return r end
  for _, c in ipairs(P.view().pages.bags.columns.cols) do
    for _ = 1, 60 do
      P.wheel(c.frame, -1)
      r, col = find()
      if r then return r end
    end
    for _ = 1, 60 do P.wheel(c.frame, 1) end
  end
end

local function marked(P, id)
  local r = bagRow(P, id)
  return r and plain(P, r.name:GetText()):find(MARK, 1, true) ~= nil, r
end

-- The Bags page afresh, as a player reopens it after a change.
local function bags(P)
  P.open("ledger")
  P.open("bags")
  P.wait(3)
end

-- The check labelled `label` on the open Settings card, scrolled into view and clicked.
local function toggle(P, label)
  local c = P.find({ text = label })
  if P.expect(c, "Settings shows \"" .. label .. "\"") and P.settingsReach(c.f) then P.click(c.f); return c.f end
end

return {
  name = "fal-567-bags-wait-mark",
  title = "A player turns on the wait mark in Settings > Selling > Sell verdict and My Bags marks the vendor rows the AH would beat",
  covers = { "fal-567-bags-wait-mark" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A, U = P.A, P.A.Util

    P.step("Auctionator remembers 70 days of daily lows for three items the player carries")
    P.open("bags")
    P.wait(4)
    local today
    P.game("seed Auctionator's price history", function()
      local adb, api = Auctionator.Database, Auctionator.API.v1
      today = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
      local price, priceHistory = api.GetAuctionPriceByItemID, adb.GetPriceHistory
      api.GetAuctionPriceByItemID = function(caller, id) return TODAY[id] or price(caller, id) end
      function adb:GetPriceHistory(key)
        local f = LOW[tonumber(key)]
        if not f then return priceHistory(self, key) end
        local out = {}
        for d = 0, 70 do out[#out + 1] = { rawDay = today - d, minSeen = f(d), maxSeen = f(d), available = 5 } end
        return out
      end
      A.History.Bump()
      A.Data.Changed()
    end)
    local usual = 0
    for d = 0, 59 do usual = usual + LOW[SWORD_LIKE](d) end
    usual = math.floor(usual / 60)
    P.eq(A.Market.UsualPrice(tostring(SWORD_LIKE), time(), P.db(), nil), usual, "the usual price is the mean of the last 60 days' lows, not the older, dearer days")

    P.step("Off by default: no row of My Bags carries the mark, and the Sell verdict card has the switch off")
    bags(P)
    P.eq(P.db().settings.bagsWaitMark, nil, "the setting is not saved")
    for _, id in ipairs({ SWORD_LIKE, NEAR, AHBEST }) do
      local _, r = marked(P, id)
      P.expect(r, "the row of item " .. id .. " is listed")
      P.expect(not marked(P, id), "item " .. id .. " carries no mark while the setting is off")
    end
    local row = bagRow(P, SWORD_LIKE)
    P.eq(row and row.e.it.verdict.best, "vendor", "today's price is under the vendor, so the best way for the first item is the vendor")
    P.eq(bagRow(P, NEAR).e.it.verdict.best, "vendor", "and for the second")
    P.eq(bagRow(P, AHBEST).e.it.verdict.best, "ah", "the third sells at the AH")
    P.open("settings")
    P.settingsCard("selling", "verdict")
    local box = toggle(P, SWITCH)
    -- the click above turned it on: this is the real control
    P.eq(P.db().settings.bagsWaitMark, true, "clicking the switch saves the setting on")
    P.expect(box and box:GetChecked(), "the switch shows on")

    P.step("On: the vendor row whose usual AH price beats the vendor by the margin is marked")
    bags(P)
    local on, r1 = marked(P, SWORD_LIKE)
    P.expect(on, "the vendor row the AH would beat by the margin shows " .. MARK, r1 and plain(P, r1.name:GetText()))
    P.look("My Bags with the wait mark")

    P.step("Hover the marked row: the usual AH net next to the vendor price")
    local v = r1 and r1.e.it.verdict
    local net = math.floor(usual * (1 - U.Cut(U.AH())) - v.deposit * (1 - v.chance) + 0.5)
    P.expect(v and v.wait, "the row's verdict carries the wait figures")
    P.eq(v.wait.vendor, 34000, "the vendor price is what the vendor pays")
    local tip = P.hover(r1) or ""
    local want = "Worth waiting for: usual AH " .. plain(P, U.CoinsShort(net)) .. " after the cut and deposit, vendor " .. plain(P, U.CoinsShort(34000))
    P.expect(tip:find(want, 1, true), "the tooltip reads " .. want, tip)
    P.unhover()

    P.step("The same Bags page leaves the others unmarked")
    P.expect(not marked(P, NEAR), "a usual AH net that beats the vendor, but not by the 25% margin: no mark")
    P.expect(not marked(P, AHBEST), "a row whose best way is the AH: no mark")
    local tipNear = P.hover(bagRow(P, NEAR)) or ""
    P.expect(not tipNear:find("Worth waiting for", 1, true), "and its tooltip has no waiting line", tipNear)
    P.unhover()

    P.step("The mark follows the sell verdict's margin: lowered to 10% the near item earns it")
    P.open("settings")
    P.settingsCard("selling", "verdict")
    local field = P.view().pages.settings.keys.verdictMargin.control.edit
    P.settingsReach(field)
    P.type(field, "10", { enter = true })
    P.eq(P.db().settings.verdictMargin, 10, "the margin is 10%")
    bags(P)
    P.expect(marked(P, NEAR), "a 16% gain clears a 10% margin: marked")
    P.expect(marked(P, SWORD_LIKE), "the first item stays marked")
    P.expect(not marked(P, AHBEST), "the AH row still has none")
    local tipNear2 = P.hover(bagRow(P, NEAR)) or ""
    P.expect(tipNear2:find("Worth waiting for", 1, true), "its tooltip shows the waiting line now", tipNear2)
    P.unhover()
    P.open("settings")
    P.settingsCard("selling", "verdict")
    P.type(P.view().pages.settings.keys.verdictMargin.control.edit, "", { enter = true })
    P.eq(P.db().settings.verdictMargin, nil, "an empty margin is the 25% default again")
    bags(P)
    P.expect(not marked(P, NEAR), "back at 25% the near item has no mark")
    P.expect(marked(P, SWORD_LIKE), "the first item keeps it")

    P.step("Without enough usual-price days the row is not marked")
    P.game("Auctionator keeps only 5 days of the first item", function()
      local adb = Auctionator.Database
      local was = adb.GetPriceHistory
      function adb:GetPriceHistory(key)
        local out = was(self, key)
        if tonumber(key) ~= SWORD_LIKE then return out end
        local few = {}
        for i = 1, 5 do few[i] = out[i] end
        return few
      end
      A.History.Bump()
      A.Data.Changed()
    end)
    bags(P)
    P.expect(not marked(P, SWORD_LIKE), "five days of lows are too few for a usual price: no mark")
    P.eq(bagRow(P, SWORD_LIKE) and bagRow(P, SWORD_LIKE).e.it.verdict.best, "vendor", "the best way is still the vendor")

    P.step("Turn it off again in Settings")
    P.open("settings")
    P.settingsCard("selling", "verdict")
    toggle(P, SWITCH)
    P.eq(P.db().settings.bagsWaitMark, nil, "off is the default and is not saved")
    bags(P)
    for _, id in ipairs({ SWORD_LIKE, NEAR, AHBEST }) do P.expect(not marked(P, id), "item " .. id .. " carries no mark with the switch off") end
    P.notSee(MARK, "no (wait) anywhere on the page")
  end,
}
