-- Tooltips get one look (FAL-690): sums of money show coin icons beside their label, a gain in green with "+", a loss in
-- red with "-", and the groups sit apart. Empty Plan and Deals lists say it lightly: the day's quip, the reason under it
-- in smaller text, and the Plan's summary and list no longer repeat one message.
local function same(a, b) return a and b and math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]) < 0.01 end

-- The first tooltip row whose value starts with `sign` ("+" or "-"), as the playground tooltip holds it.
local function signed(sign)
  for _, l in ipairs(GameTooltip._lines or {}) do
    if l.right and l.right:sub(1, 1) == sign then return l end
  end
end

return {
  name = "fal-690-tooltip-polish",
  title = "A player hovers a day of the profit chart and reads coins in colour, then finds the Plan and Deals empty and gets a quip with the reason",
  covers = { "fal-690-tooltip-polish" },
  features = { "How it works", "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local S, TIP = A.UI.Skin, A.UI.Skin.TIP
    local view = P.view()
    local page = view.pages.ledger
    local char = A.Util.Char()

    P.step("an AH sale pays and a repair costs 50s")
    P.ahSell(4306, 20, 40200, 0)
    P.mail.open()
    P.game("record the repair", function()
      A.OtherGold.Add({ kind = "repair", source = "Repair", amount = -5000, t = time() - 50, char = char })
    end)
    P.wait(3)
    P.open("ledger")
    P.choose(view.filters, char)
    P.click(page.chartButtons.profit)
    local col
    for _, e in ipairs(P.PG.frameOrder()) do
      local f = e.f
      if f.i and f:IsVisible() and f:GetParent() and P.Ids.under(f, page.chart.frame) and (not col or f.i > col.i) then col = f end
    end
    if P.expect(col, "the profit chart has today's bar to hover") then
      P.step("hover today's bar")
      local tip = P.hover(col) or ""
      local gain, loss = signed("+"), signed("-")
      P.expect(gain and gain.right:find("|T", 1, true), "the sale's gain reads with coin icons", tip)
      P.expect(gain and same({ gain.rr, gain.rg, gain.rb }, TIP.green), "a gain is green, with a +", tip)
      P.expect(loss and same({ loss.rr, loss.rg, loss.rb }, TIP.red), "the repair's loss is red, with a -", tip)
      P.expect(tip:find(A.L["Net"], 1, true) and tip:find(A.L["Running total"], 1, true), "the day's net and running total follow", tip)
      P.expect(not tip:find("0g ", 1, true), "no sum is spelled out as text (\"0g 1s 7c\")", tip)
      P.look("profit chart tooltip with coins")
      P.unhover()
    end

    P.step("a Min profit nothing reaches empties the Plan")
    P.open("plan")
    P.wait(3) -- Disenchant and Vendor walk Auctionator's prices over a few frames
    local pv = view.pages.goldmaking.planView
    P.type(pv.minBox.edit, "9999g", { enter = true })
    P.eq(#pv.result.steps, 0, "nothing reaches 9999g")
    local quip = S.Quip()
    P.see(A.L["Nothing to do right now"], "the summary says there is nothing to do")
    P.eq(pv.list.empty.line:GetText(), quip, "the list shows the day's quip")
    P.expect(pv.list.empty.reason:GetText():find("Lower Min profit to see smaller deals", 1, true),
      "under it, in smaller text, how to see the smaller deals", pv.list.empty.reason:GetText())
    local _, times = P.text():gsub(A.L["Nothing to do right now"], "")
    P.eq(times, 1, "the summary's message shows once, not again in the list")
    P.look("plan, nothing to do")
    P.type(pv.minBox.edit, "", { enter = true })

    P.step("Deals with no deal names what it looked at under the quip")
    P.open("snipe")
    P.wait(3)
    local dp = view.pages.goldmaking
    if #dp.picks == 0 then
      local e = dp.plist.empty
      P.eq(e.line:GetText(), quip, "the empty Deals list shows the day's quip")
      P.expect(e.reason:GetText():find("^Looked at %d+ items, none a deal: "), "the reason counts what it looked at", e.reason:GetText())
      P.look("deals, none today")
    end
  end,
}
