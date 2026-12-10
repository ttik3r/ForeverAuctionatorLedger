-- Problems the release test already knows about, each with the ticket that tracks it. A finding that matches an
-- entry is listed under "Known" and does not fail the run; an entry nothing matched in a full run fails it (the bug is
-- fixed: delete the entry). Keep the list short: a real bug gets a ticket and a fix, not a long stay here.
--   { kind = "<finding kind>", match = "<Lua pattern on the message>", where = "<optional pattern on the place>",
--     ticket = "FAL-123", note = "why" }
return {
  { kind = "layout", match = "NO MATCHES IN THIS GROUP", where = "market%-narrow",
    ticket = "FAL-334", note = "Market's no-matches hint is clipped at the minimum window" },
  { kind = "layout", match = "NO MATCHES IN THIS GROUP", where = "sweep:%a+/market",
    ticket = "FAL-334", note = "Market's no-matches hint is clipped at the minimum window (the click sweep sees it too)" },
  { kind = "layout", match = "^truncated .*/row/.*  %d+%$ %d+%$  %[", where = "scroll the unsorted list down to the alt",
    ticket = "FAL-349", note = "a list row scrolled into view keeps the columns sized for the first rows (UI/Lists.lua)" },
  { kind = "expectation", match = "Escape on the bug report leaves the Ledger window open", where = "help%-and%-links",
    ticket = "FAL-354", note = "Escape on the bug report closes the Ledger window too: UI.ShowBugReport focuses nothing, both are UISpecialFrames" },
  { kind = "expectation", match = "^Market's item detail names Padded Gloves of Fortitude", where = "goblinomics%-deal%-shift%-click",
    ticket = "FAL-355", note = "Market's detail header cuts a long item name at the default window" },
  { kind = "layout", match = "^truncated .*  Padded Gloves of Fortitude  %[", where = "goblinomics%-deal%-shift%-click",
    ticket = "FAL-355", note = "Market's detail header cuts a long item name at the default window (MarketDetail.lua:70)" },
  { kind = "layout", match = "^truncated .*  next login  %[", where = "stats%-char%-pick",
    ticket = "FAL-356", note = "Stats > Characters: the next login sub label is cut on a picked character at minimum size, largest text" },
}
