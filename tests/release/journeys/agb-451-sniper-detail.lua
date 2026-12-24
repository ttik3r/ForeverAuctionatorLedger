-- The Sniper's detail pane (AGB-451): a click on a scan listing, a Recommended deal or a Flips row opens a pane with the
-- lowest listing, the normal value, the value after the cut, the profit and margin, the price age and every trust
-- check coloured by its status. The scan and Recommended tables also get Margin and Age columns. Nothing in the pane
-- buys: it is a read of why the row is there.
local LINEN, DIP = 2589, 7077

local function plain(P, s) return P.Ids.plain(s or "") end

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

-- The pane's drawn text, from its own fonts: the fact labels and values, the trust head and its checks.
local function paneText(P, detail)
  local t = {}
  for i = 1, detail.nFacts or 0 do
    t[#t + 1] = plain(P, detail.facts[i].label:GetText()) .. "\t" .. plain(P, detail.facts[i].value:GetText())
  end
  t[#t + 1] = plain(P, detail.trustHead:GetText())
  for i = 1, detail.nChecks or 0 do t[#t + 1] = plain(P, detail.checks[i]:GetText()) end
  t[#t + 1] = plain(P, detail.note:GetText())
  return table.concat(t, "\n")
end

local function fact(P, detail, key)
  for i, f in ipairs(detail.model and detail.model.facts or {}) do
    if f.key == key then return plain(P, detail.facts[i].label:GetText()), plain(P, detail.facts[i].value:GetText()) end
  end
end

-- Every trust check is listed in the colour of its status, with its points and its reason.
local function checksListed(P, A, detail, what)
  local t = detail.model and detail.model.trust
  if not P.expect(t and #t.checks > 0, what .. ": the pane has a trust with checks") then return end
  P.eq(detail.nChecks, #t.checks, what .. ": every check is listed")
  local colours = { ok = "green", warn = "orange", bad = "red", unknown = "dim" }
  for i, c in ipairs(t.checks) do
    local raw = detail.checks[i]:GetText() or ""
    P.expect(raw:find(c.text, 1, true), what .. ": the reason of check " .. i .. " is shown", raw)
    P.expect(raw:sub(1, 2) == "|c" and raw:find(A.UI.Skin.Hex(A.UI.Skin.C[colours[c.status]]), 1, true) == 3,
      what .. ": check " .. i .. " (" .. tostring(c.status) .. ") is in " .. colours[c.status], raw)
  end
end

-- Auctionator's prices for one real dip Sniper recommends (usual 28g, 15g today, steady, about four units a day leave).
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
  name = "agb-451-sniper-detail",
  title = "A Sniper player clicks a scan result, a Recommended deal and a Flips row and reads why each is a deal",
  covers = { "agb-451-sniper-detail", "agb-612-market-graph" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A, Sn = P.A, P.A.Sniper
    local U = A.Util
    local db = P.db()
    local day = A.Market.DayOf(time())
    P.game("the player keeps to buying: Disenchant, Vendor and Crafts are off", function()
      for _, m in ipairs({ "disenchant", "vendor", "crafts" }) do A.Modules.Set(m, false) end
    end)
    local start = P.mark()

    P.step("scan one My list item at the AH and open the Sniper")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
    P.click(panel.scanBtn)
    P.wait(1)
    P.click(panel.open)
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    local hit = rowOf(P, dp.rlist, function(d) return d.rank == 1 and d.commodity end)
    if not P.expect(hit, "the scan ranked a listing first") then return end
    local h = hit.data

    P.step("the scan table has Margin and Age columns")
    P.see(A.L["Margin"]:upper(), "the scan table has a Margin column")
    P.see(A.L["Age"]:upper(), "the scan table has an Age column")
    local cols = {}
    for i, col in ipairs(dp.rlist.columns) do cols[col.key] = i end
    P.eq(plain(P, hit.cells[cols.margin].fs:GetText()), string.format("%+.0f%%", h.estProfitUnit / h.unitPrice * 100),
      "the margin is the profit a unit over the price")
    P.expect(h.seenAt and plain(P, hit.cells[cols.ageSec].fs:GetText()) ~= "-", "the age says how long ago the price was seen", plain(P, hit.cells[cols.ageSec].fs:GetText()))

    P.step("a click on the scan row opens the pane with its numbers and every trust check")
    P.expect(not dp.detail.frame:IsVisible(), "the pane is closed before a row is clicked")
    local wide = dp.rlist.frame:GetWidth()
    P.click(hit)
    P.expect(dp.detail.frame:IsVisible() and dp.sel and dp.sel.kind == "hit" and dp.sel.itemID == h.itemID, "the pane opens for the clicked listing")
    P.expect(dp.rlist.frame:GetWidth() < wide and dp.rlist.frame:GetRight() <= dp.detail.frame:GetLeft() + 1, "the pane narrows the results instead of covering them")
    P.eq(plain(P, dp.detail.title:GetText()), plain(P, h.itemName), "the item's name heads the pane")
    local label, text = fact(P, dp.detail, "lowest")
    P.eq(label, A.L["Lowest listing"], "the first line is the lowest listing")
    P.eq(text, plain(P, U.CoinsShort(h.unitPrice)), "the lowest listing is the unit price")
    label, text = fact(P, dp.detail, "value")
    P.expect(label and label:find("recent median", 1, true), "the normal value says it is a recent median", label)
    P.eq(text, plain(P, U.CoinsShort(h.value)), "the normal value is the row's value")
    label, text = fact(P, dp.detail, "cut")
    P.expect(label and label:find("%d+%% AH cut"), "the value after the AH cut names the cut", label)
    P.eq(text, plain(P, U.CoinsShort(A.Market.AfterCut(h.value, nil, h.cut or Sn.Cut()))), "the value after the cut")
    label, text = fact(P, dp.detail, "profit")
    P.expect(text and text:find(plain(P, U.CoinsShort(h.estProfitUnit)), 1, true) and text:find(string.format("%+.0f%%", h.estProfitUnit / h.unitPrice * 100), 1, true),
      "the profit shows the amount a unit and the margin", text)
    label, text = fact(P, dp.detail, "age")
    P.expect(text and text:find("^" .. A.L["Scanned %s"]:match("^(%S+)")), "the price age says when it was scanned", text)
    P.expect(plain(P, dp.detail.trustHead:GetText()):find(A.Trust.LEVELS[h.trust.level].label, 1, true)
      and plain(P, dp.detail.trustHead:GetText()):find(tostring(h.trust.score), 1, true), "the trust score and level head the checks", plain(P, dp.detail.trustHead:GetText()))
    checksListed(P, A, dp.detail, "scan listing")
    P.look("Sniper scan with its detail pane", { P.window() })

    P.step("the pane's Market graph opens the item's peek, and reading the pane buys nothing")
    P.click(dp.detail.item)
    local peek = P.window().peek
    P.expect(peek and peek.frame:IsVisible(), "Market graph opens the item's peek")
    P.click({ text = A.L["Close"], within = peek.frame })
    P.expect(not peek.frame:IsVisible() and dp.detail.frame:IsVisible(), "the pane is still there after the peek closes")
    P.eq(P.calls(nil, start + 1), 0, "reading the pane made no purchase or post call")

    P.step("the x and a second click on the row close the pane, and the results get their width back")
    P.click(dp.detail.close)
    P.expect(not dp.detail.frame:IsVisible() and dp.sel == nil, "the x closes the pane")
    P.expect(dp.rlist.frame:GetWidth() >= wide - 1, "the results are as wide as before")
    hit = rowOf(P, dp.rlist, function(d) return d.auctionID == h.auctionID end)
    P.click(hit)
    P.expect(dp.detail.frame:IsVisible(), "a click opens the pane again")
    P.click(rowOf(P, dp.rlist, function(d) return d.auctionID == h.auctionID end))
    P.expect(not dp.detail.frame:IsVisible(), "a click on the selected row closes it")
    P.ah(false)

    P.step("a Recommended deal: Margin and Age columns, and a pane with the safe price and a trust read for that row")
    auctionatorPrices(P, DIP, { lows = { 280000, 281000, 279000, 282000, 280000, 281000, 279000, 280000, 282000, 281000, 279000, 280000, 281000, 150000 },
      listed = { 60, 56, 52, 48, 44, 40, 36, 32, 28, 24, 20, 16, 12, 8 } })
    P.game("Auctionator finishes a scan", function() for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end end)
    P.wait(65)
    P.click(dp.picksChip)
    local pickRow = rowOf(P, dp.plist, function(d) return d.itemID == DIP end)
    if P.expect(pickRow, "the deal is recommended") then
      local pick = pickRow.data
      P.see(A.L["Margin"]:upper(), "the Recommended table has a Margin column")
      P.see(A.L["Age"]:upper(), "the Recommended table has an Age column")
      P.click(pickRow)
      P.expect(dp.detail.frame:IsVisible() and dp.sel and dp.sel.kind == "pick" and dp.sel.itemID == DIP, "a click on the deal opens its pane")
      local lbl, txt = fact(P, dp.detail, "lowest")
      P.eq(lbl, A.L["Lowest listing"], "the Recommended pane starts with the lowest listing")
      P.eq(txt, plain(P, U.CoinsShort(pick.current)), "it is the price now")
      lbl, txt = fact(P, dp.detail, "cut")
      P.expect(lbl and lbl:find("AH cut", 1, true), "the safe price is shown net of the AH cut", lbl)
      P.eq(txt, plain(P, U.CoinsShort(A.Market.AfterCut(pick.safe, nil, Sn.Cut()))), "the safe price after the cut")
      lbl, txt = fact(P, dp.detail, "profit")
      P.expect(txt and txt:find(string.format("%+.0f%%", pick.profit / pick.current * 100), 1, true), "the profit carries the margin", txt)
      P.expect(dp.detail.model.trust and #dp.detail.model.trust.checks > 0, "the deal gets a trust read for the selected row")
      checksListed(P, A, dp.detail, "recommended deal")
      P.look("Sniper Recommended with its detail pane", { P.window() })
      P.click(dp.listChip)
      P.expect(not dp.detail.frame:IsVisible(), "leaving the view closes the pane")
    end

    P.step("a Flips row: both auction houses, the units listed there and a note on where to buy")
    P.game("Linen is cheap on Blackwater and resells at home", function()
      local k = tostring(LINEN)
      db.candles[k], db.candlesBW[k] = {}, {}
      for d = 0, 3 do
        db.candles[k][day - d] = { o = 10000, h = 10000, l = 10000, c = 10000, n = 3, a = 40 }
        db.candlesBW[k][day - d] = { o = 6000, h = 6000, l = 6000, c = 6000, n = 3, a = 12 }
      end
      db.settings.sniperShowRisky = true
      A.Data.Changed()
    end)
    P.click(dp.flipsChip)
    local flip = rowOf(P, dp.flist, function(d) return d.itemID == LINEN end)
    if P.expect(flip, "Linen Cloth is a flip") then
      local f = flip.data
      P.click(flip)
      P.expect(dp.detail.frame:IsVisible() and dp.sel and dp.sel.kind == "flip" and dp.sel.itemID == LINEN, "a click on the flip opens its pane")
      local lbl, txt = fact(P, dp.detail, "lowest")
      P.eq(lbl, A.L["Buy at %s"]:format("Blackwater"), "the buy side is Blackwater")
      P.eq(txt, plain(P, U.CoinsShort(6000)), "at its price")
      lbl, txt = fact(P, dp.detail, "value")
      P.expect(lbl and lbl:find("faction AH", 1, true), "the sell side is the faction AH", lbl)
      lbl, txt = fact(P, dp.detail, "cut")
      P.eq(txt, plain(P, U.CoinsShort(math.floor(f.afterCut + 0.5))), "net of the cut")
      lbl, txt = fact(P, dp.detail, "age")
      P.eq(txt, A.L["%d listed, %s"]:format(12, A.L["today"]), "the units listed and the age of the buy price")
      P.expect(paneText(P, dp.detail):find(A.L["To buy it, open the %s and scan there: this price is from an earlier scan."]:format("Blackwater"), 1, true),
        "the pane says to open Blackwater and scan there")
      checksListed(P, A, dp.detail, "flip")
      P.look("Sniper Flips with its detail pane", { P.window() })
    end
    P.eq(P.calls(nil, start + 1), 0, "no pane or list row bought or posted anything")
  end,
}
