-- Shorter text on Ledger home, Stats, Capital and Results (FAL-507): each line says one thing. Capital's row labels are
-- one word and their qualifier is a tooltip on the row; the click-a-number hint is gone; the Results, Vs market, Fees and
-- empty-state notes are the short wording, and the old long wording is nowhere on the page.
local function walk(f, fn)
  fn(f)
  for _, c in ipairs({ f:GetChildren() }) do walk(c, fn) end
end

-- The row of a key/value list whose label reads `label`.
local function kvRow(P, root, label)
  local hit
  walk(root, function(f)
    if not hit and f.label and f.value and f.label.GetText and P.Ids.plain(f.label:GetText() or "") == label then hit = f end
  end)
  return hit
end

local function tip(P)
  local out = {}
  for _, l in ipairs(GameTooltip._lines or {}) do out[#out + 1] = P.Ids.plain(l.text or "") end
  return out
end

return {
  name = "fal-507-ledger-stats-text",
  title = "A player reads Ledger home, Stats, Capital and Results and every note is short, with Capital's qualifiers in tooltips",
  covers = { "fal-507-ledger-stats-text" },
  features = { "Stats", "How it works" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local view = P.view()

    P.step("Ledger home: the search box says Search items")
    P.open("ledger")
    P.see("Search items")
    P.notSee("Search any item for its price")
    P.notSee("Click a header")
    P.notSee("Click a number")

    P.step("Stats > Overview has no click-a-number hint")
    P.open("stats")
    local page = view.pages.stats
    P.click(page.rows.overview)
    P.notSee("Click a number to open its section.")
    P.notSee("Click a header to sort")

    P.step("Stats > Capital: one-word labels, the qualifier in a tooltip on the row")
    P.click(page.rows.capital)
    local cap = page.sections.capital
    P.see("Stock held")
    for _, old in ipairs({ "Held (bags, bank, mail, auctions)", "Counted (price and cost known)", "Market value (latest price)",
      "Days to turn (gold-weighted)", "Underwater (market under break-even)" }) do
      P.notSee(old)
    end
    for _, d in ipairs({
      { "Held", "Bags, bank, mail, postings" },
      { "Counted", "Price and cost known" },
      { "Value after AH cut", "Held units at the 14-day median, after the AH cut" },
      { "Days to turn", "Days your own sale rate needs to sell it all, weighted by gold" },
      { "Underwater", "Underwater: the value after the AH cut is under break-even, so selling now loses money" },
    }) do
      local row = kvRow(P, cap, d[1])
      if P.expect(row, "the Capital list has a row '" .. d[1] .. "'") then
        P.eq(P.Ids.plain(row.label:GetText()), d[1], "its label is just '" .. d[1] .. "'")
        P.hover(row)
        local ls = tip(P)
        P.expect(GameTooltip:IsShown() and ls[1] == d[2], "pointing at '" .. d[1] .. "' says '" .. d[2] .. "'", table.concat(ls, " | "))
        P.unhover()
      end
    end
    P.look("stats capital")

    P.step("Stats > Results: the empty and aging notes are short")
    P.click(page.rows.results)
    local rs = page.sections.results
    P.notSee("no item to stop posting in the last 30 days and no stock is aging")
    P.notSee("AH time is recorded from your next auction house visit on.")
    local text = P.text()
    P.expect(text:find("Nothing to change", 1, true) or text:find("Stop posting", 1, true), "Results shows its changes or 'Nothing to change'")

    P.step("Stats > Vs market: the regret line and explanation are short")
    P.click(page.rows.market)
    P.notSee("Undercut regret: posting under the market price")
    P.notSee("Sales and expired listings, by your price vs that day's market value.")
    P.notSee("Cancels don't count.")
    P.see("Your price vs that day's market value.")
    P.see("Sales and expiries only.")
    P.see("Below market (<90%)")

    P.step("Stats > Fees: the deposit note is short")
    P.click(page.rows.fees)
    P.notSee("A deposit comes back when the item sells; expired and cancelled listings lose it.")
    P.see("Percent of gross sales.")
    P.see("Deposit lost on expiry or cancel.")

    P.step("Stats > Tags and the empty state")
    P.click(page.rows.tags)
    P.see("Profit: items with a known cost only")
    P.notSee("Profit counts the items of the tag whose cost is known.")
    P.notSee("Right-click an item in By item to tag it, or create them in Settings.")
    P.notSee("Nothing recorded in this range. Try a longer range or clear the filters.")
    P.click(page.rows.blackwater)
    P.notSee("Blackwater premium: no item has prices on both AHs yet.")
    P.see("median of 16 items on both AHs")
    P.notSee("median over")
    P.click(page.rows.items)
    P.see("Search items")
    P.click(page.rows.tts)
    P.notSee("have no recorded post time (imported or unmatched) and are left out of the times.")
  end,
}
