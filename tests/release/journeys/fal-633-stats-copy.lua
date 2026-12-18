-- FAL-633: each Stats label means one thing. Nets say which net (AH net or Sales net) with the definition on the
-- column header, Market value is before the cut and Capital's after-cut figures say so, Deposits lost % is a share,
-- Fees shows the deposits still on open postings, Overview's Time to sell headlines the median, and By auction length
-- calls postings without an outcome Unresolved.
return {
  name = "fal-633-stats-copy",
  title = "A Goblinomics player reads one meaning per Stats label and finds each net explained on its header",
  covers = { "fal-633-stats-copy" },
  features = { "Stats" },
  boot = { pro = true },
  run = function(P)
    P.wait(3.5)
    P.open("stats")
    local page = P.view().pages.stats

    P.step("By item: the net column is Sales net, and its header says purchases are not taken off")
    P.click(page.rows.items)
    P.see("SALES NET") -- column titles are in small capitals
    local t = P.hover("SALES NET")
    P.expect(t and t:find("Purchases are not taken off.", 1, true), "pointing at Sales net explains it", t)
    P.unhover()
    P.look("By item Sales net tooltip")

    P.step("Characters: the net column is AH net, with purchases in its definition")
    P.click(page.rows.chars)
    t = P.hover("AH NET")
    P.expect(t and t:find("purchases", 1, true), "pointing at AH net says purchases count", t)
    P.unhover()

    P.step("Gold flow: the top block's net is All gold net, and purchases are Purchases")
    P.click(page.rows.money)
    P.see("All gold net")
    P.see("Purchases")
    P.notSee("Purchases spent")

    P.step("Fees: deposits still on open postings close the gap to Gold flow's deposits step")
    P.click(page.rows.fees)
    P.see("still on open postings")
    local F = page.cache.Fees
    P.expect(F and F.depositBack - F.depositPaid == -(F.depositLost + F.depositOpen),
      "deposits lost plus those on open postings equal refunded - paid")

    P.step("Overview: Time to sell is the median, with the average under it")
    P.click(page.rows.overview)
    local o = page.overview
    P.expect(o and o.medianTimeToSell, "the overview has a median time to sell")
    P.see("average ")

    P.step("Capital: the after-cut figures say after the cut")
    P.click(page.rows.capital)
    P.see("Value after AH cut")
    P.see("AFTER CUT")
    P.notSee("Market value")

    P.step("When to post > By auction length: no outcome reads Unresolved")
    P.click(page.rows.timing)
    P.click("By auction length")
    P.see("UNRESOLVED")
    P.see("Unresolved: no outcome recorded, counted as unsold.")
    P.look("By auction length")
  end,
}
