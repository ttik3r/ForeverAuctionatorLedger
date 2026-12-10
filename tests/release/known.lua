-- Problems the release test already knows about, each with the ticket that tracks it. A finding that matches an
-- entry is listed under "Known" and does not fail the run; an entry nothing matched in a full run fails it (the bug is
-- fixed: delete the entry). Keep the list short: a real bug gets a ticket and a fix, not a long stay here.
--   { kind = "<finding kind>", match = "<Lua pattern on the message>", where = "<optional pattern on the place>",
--     ticket = "FAL-123", note = "why" }
return {
  { kind = "expectation", match = "only the successfully collected mail contributes to Other gold", where = "mail%-gold%-cap",
    ticket = "FAL-329", note = "Other gold records a mail take the gold cap refused" },
  { kind = "expectation", match = "uncollected gold is not income", where = "mail%-gold%-cap",
    ticket = "FAL-329", note = "Other gold records a mail take the gold cap refused" },
  { kind = "expectation", match = "the command picks sniper", where = "command%-pages",
    ticket = "FAL-330", note = "/fal sniper does not select the Sniper tool" },
  { kind = "expectation", match = "the chart draws once for a resize gesture", where = "ledger%-live%-refresh",
    ticket = "FAL-331", note = "the chart redraws on every frame of a resize drag" },
  { kind = "layout", match = "NO MATCHES IN THIS GROUP", where = "market%-narrow",
    ticket = "FAL-334", note = "Market's no-matches hint is clipped at the minimum window" },
  { kind = "layout", match = "NO MATCHES IN THIS GROUP", where = "sweep:%a+/market",
    ticket = "FAL-334", note = "Market's no-matches hint is clipped at the minimum window (the click sweep sees it too)" },
  { kind = "layout", match = "text%-overlap AHLedgerWindow/FontString6 / AHLedgerWindow/fs", where = "settings/chat",
    ticket = "FAL-336", note = "Settings > Chat: a wrapped checkbox label is measured as one line and the next row overlaps it" },
  { kind = "layout", match = "text%-control AHLedgerWindow/fs / AHLedgerWindow/Button[26] ", where = "settings/chat",
    ticket = "FAL-336", note = "Settings > Chat: a wrapped checkbox label is measured as one line and the next row overlaps it" },
  { kind = "layout", match = "truncated AHLedgerWindow/head  %+.*/\229\176\143", where = "tour:locale%-zh",
    ticket = "FAL-338", note = "Goblinomics Stats header: gold per hour clipped in zhCN and zhTW at minimum size, largest text" },
  { kind = "layout", match = "truncated AHLedgerWindow/Text  Filters %(2%)", where = "activity%-filters%-small",
    ticket = "FAL-337", note = "Activity Filters button truncated at minimum size and largest text" },
  { kind = "layout", match = "covered AHLedgerWindow/value / AHLedgerWindow/bar/fill", where = "goblinomics/stats/fees",
    ticket = "FAL-342", note = "Stats > Fees: the bar fill (200 px fallback width) draws over the value text in ruRU at minimum size, largest text" },
  { kind = "overlap", match = "Button Frame1/Button2 'Targets %(%d+%)' / Button Frame1/Button1 '%(%?%)'", where = "^monkey:%d+",
    ticket = "FAL-346", note = "Sniper bar: SetInfo shows the (?) button after ArrangeBar ran, so Targets stays anchored to the bar edge under it" },
  { kind = "layout", match = "truncated AHLedgerWindow/row/cell[57]/FontString1", where = "scroll the unsorted list down to the alt",
    ticket = "FAL-349", note = "a list row scrolled into view keeps the columns sized for the first rows (UI/Lists.lua)" },
}
