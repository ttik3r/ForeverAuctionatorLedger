-- Sniper > Deals and Show low-trust (FAL-531, reported by ttik3r): the Deals list leaves out the deals whose Trust is Low until the
-- player clicks Show low-trust, the Deals (N) count and the toggle's label follow what is listed, and every row shows its
-- Trust score in a sortable column that reads like the detail pane and the Deals you bought line.
local GOOD, BAIT = 7077, 7078

local function plain(P, s) return P.Ids.plain(s or "") end

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

local function cellText(P, list, row, key)
  for i, col in ipairs(list.columns) do
    if col.key == key then
      local c = row.cells and row.cells[i]
      return c and c.fs and plain(P, c.fs:GetText()) or ""
    end
  end
end

-- Auctionator's prices for one item: the lows of the last days (oldest first), the units listed, the price now.
local function auctionatorPrices(P, id, o)
  local D = P.PG.data
  local key = tostring(id)
  local today, n, h = D.today(), #o.lows, {}
  for i, low in ipairs(o.lows) do
    h[i] = { rawDay = today - (n - i), minSeen = low, maxSeen = math.floor(low * 1.1), available = o.listed[i] }
  end
  D.hist[key] = h
  D.cur[key] = o.now or o.lows[n]
  Auctionator.Database.db[key] = { m = D.cur[key] }
end

return {
  name = "fal-531-deals-low-trust",
  title = "A Sniper player reads Deals: the low-trust deal is hidden until Show low-trust, the count and the label follow, and Trust is a column",
  covers = { "fal-531-sniper-low-trust", "fal-531-deals-trust-column", "fal-531-trust-scoring" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local db = P.db()
    P.game("the player keeps to buying and shows no low-trust deal yet", function()
      for _, m in ipairs({ "disenchant", "vendor", "crafts" }) do A.Modules.Set(m, false) end
      db.settings.sniperShowRisky = nil
    end)
    local start = P.mark()

    P.step("Auctionator has a steady item at a fair dip and one at 44% of its usual price")
    auctionatorPrices(P, GOOD, { lows = { 280000, 281000, 279000, 282000, 280000, 281000, 279000, 280000, 282000, 281000, 279000, 280000, 281000, 190000 },
      listed = { 60, 56, 52, 48, 44, 40, 36, 32, 28, 24, 20, 16, 12, 8 } })
    auctionatorPrices(P, BAIT, { lows = { 200000, 200000, 210000, 200000, 200000, 210000, 200000, 200000, 210000, 200000, 200000, 210000, 200000, 88000 }, listed = { 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40, 40 } })
    P.game("Auctionator finishes a scan", function() for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end end)
    P.wait(65)
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    P.click(dp.picksChip)

    P.step("Deals leaves the low-trust deal out by default, and the count and the toggle say so")
    P.expect(dp.picks and #dp.picks > 0, "Deals lists a deal")
    local all = A.SniperPicks.Compute()
    local lowCount = 0
    for _, r in ipairs(all) do
      local t = A.SniperPicks.Trust(r)
      if t and t.level == "low" then lowCount = lowCount + 1 end
    end
    P.expect(lowCount >= 1, "one of the deals found is rated Low trust")
    P.eq(#dp.picks, #all - lowCount, "Deals lists the deals that are not low-trust")
    P.eq(dp.hiddenDeals, lowCount, "the low-trust deals left out are counted")
    P.expect(not rowOf(P, dp.plist, function(d) return d.trust and d.trust.level == "low" end), "no Low trust row is on screen")
    P.eq(plain(P, dp.picksChip.fs:GetText()), plain(P, A.L["Deals (%d)"]:format(#dp.picks)), "Deals (N) counts the deals shown")
    P.eq(plain(P, dp.riskyButton.fs:GetText()), A.L["Show low-trust"], "the toggle offers Show low-trust")
    P.see(A.L["Trust"]:upper(), "the Deals list has a Trust column")
    local good = rowOf(P, dp.plist, function(d) return d.itemID == GOOD end)
    if P.expect(good, "the steady deal is listed") then
      local t = good.data.trust
      P.expect(t and t.level ~= "low", "its trust is not Low", t and t.level)
      local lv = A.Trust.LEVELS[t.level]
      P.eq(cellText(P, dp.plist, good, "trustScore"), plain(P, lv.label .. " " .. t.score), "the Trust cell reads the level and the score out of 100")
    end
    P.look("Sniper Deals, low-trust hidden")

    P.step("Show low-trust lists the Low deal with its Trust, the count grows and the label flips")
    P.click(dp.riskyButton)
    P.eq(#dp.picks, #all, "every deal is listed")
    P.eq(dp.hiddenDeals, 0, "none is left out")
    P.eq(plain(P, dp.picksChip.fs:GetText()), plain(P, A.L["Deals (%d)"]:format(#all)), "Deals (N) counts them all")
    P.eq(plain(P, dp.riskyButton.fs:GetText()), A.L["Hide low-trust"], "the toggle now offers Hide low-trust")
    local low = rowOf(P, dp.plist, function(d) return d.trust and d.trust.level == "low" end)
    if P.expect(low, "the Low trust deal is on screen") then
      local t = low.data.trust
      local cell = cellText(P, dp.plist, low, "trustScore")
      P.eq(cell, plain(P, A.Trust.LEVELS.low.label .. " " .. t.score), "its Trust cell reads Low and the score")
      P.expect(t.score < 40, "a Low deal scores under 40 out of 100", t.score)
      P.click(low)
      P.expect(plain(P, dp.detail.trustHead:GetText()):find(tostring(t.score), 1, true), "the detail pane shows the same score", plain(P, dp.detail.trustHead:GetText()))
      P.click(dp.detail.close)
    end
    P.look("Sniper Deals with the low-trust deal")

    P.step("the Trust header sorts the deals")
    local hdr
    for i, c in ipairs(dp.plist.columns) do if c.key == "trustScore" then hdr = dp.plist.headers[i] end end
    if P.expect(hdr, "the Trust column has a header") then
      P.click(hdr)
      P.click(hdr)
      local a, b = dp.picks[1], dp.picks[#dp.picks]
      P.expect(dp.plist.sortKey == "trustScore" and a.trustScore ~= b.trustScore, "the list is sorted by the Trust score")
    end

    P.step("a second click on the toggle hides the Low deal again")
    P.click(dp.riskyButton)
    P.eq(#dp.picks, #all - lowCount, "the low-trust deals are left out again")
    P.eq(dp.hiddenDeals, lowCount, "and counted")
    P.eq(plain(P, dp.riskyButton.fs:GetText()), A.L["Show low-trust"], "the label is Show low-trust again")
    P.eq(P.calls(nil, start + 1), 0, "nothing was bought or posted")
  end,
}
