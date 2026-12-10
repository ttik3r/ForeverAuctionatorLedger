-- Problems the release test already knows about, each with the ticket that tracks it. A finding that matches an
-- entry is listed under "Known" and does not fail the run; an entry nothing matched in a full run fails it (the bug is
-- fixed: delete the entry). Keep the list short: a real bug gets a ticket and a fix, not a long stay here.
--   { kind = "<finding kind>", match = "<Lua pattern on the message>", where = "<optional pattern on the place>",
--     ticket = "FAL-123", note = "why" }
return {
  { kind = "layout", match = "^truncated .*/row/.*  %d+%$ %d+%$  %[", where = "scroll the unsorted list down to the alt",
    ticket = "FAL-349", note = "a list row scrolled into view keeps the columns sized for the first rows (UI/Lists.lua)" },
}
