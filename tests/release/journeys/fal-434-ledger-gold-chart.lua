-- The Ledger page's chart panel switches between Profit, Gold and Net worth; the title bar net worth (FAL-439) and a Net worth
-- row open it on Net worth (the row for its character).
return {
  name = "fal-434-ledger-gold-chart",
  title = "A player reads their gold and net worth over time on the Ledger page's chart, from the title bar net worth and a Net worth row",
  covers = { "fal-434-ledger-gold-chart", "fal-439-title-worth" },
  features = { "How it works" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local page = view.pages.ledger

    P.step("the title bar net worth opens the Ledger page on Net worth, and Gold is a click away")
    P.open("activity")
    P.click(view.gold)
    P.eq(view.page, "ledger", "the title bar net worth stays on the Ledger page")
    P.eq(page:ChartView(), "worth", "the chart shows Net worth")
    P.click(page.chartButtons.gold)
    P.eq(page:ChartView(), "gold", "the chart shows Gold")
    local title = function() return P.Ids.plain(page.panels[2].title:GetText() or "") end
    P.expect(title():find("GOLD", 1, true) and not title():find("PROFIT", 1, true), "the chart is titled for Gold", title())
    P.look("Ledger chart on Gold")

    P.step("Net worth shows gold plus items; Profit brings the curve back")
    P.click(page.chartButtons.worth)
    P.eq(page:ChartView(), "worth", "the chart shows Net worth")
    P.expect(title():find("NET WORTH", 1, true), "the chart is titled for Net worth", title())
    P.click(page.chartButtons.profit)
    P.eq(page:ChartView(), "profit", "the chart shows Profit")
    P.expect(title():find("PROFIT", 1, true), "the chart is titled for Profit", title())

    P.step("a Net worth row picks its character and shows its Net worth chart")
    local row
    for _, r in ipairs(P.PG.frameOrder()) do
      local d = r.f.d
      if type(d) == "table" and d.char and d.gold and r.f.cells and P.PG.visible(r.f) then row = r.f; break end
    end
    if not P.expect(row, "the Ledger page has a Net worth row") then return end
    local char = row.char
    P.click(row)
    P.eq(A.UI.state.char, char, "the row picks its character in Filters")
    P.eq(view.page, "ledger", "the row stays on the Ledger page")
    P.eq(page:ChartView(), "worth", "the chart shows that character's Net worth")
    P.look("Ledger chart on one character's Net worth")
  end,
}
