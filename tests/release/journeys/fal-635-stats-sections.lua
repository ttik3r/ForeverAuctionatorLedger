-- FAL-635: the Stats section list reads clearly. New names (Gold flow, Failed postings, Selling speed, When to post,
-- Price vs market, Buyers & sellers), a Trading group for the Goblinomics sections, Durations folded into When to post
-- as By auction length (a saved Durations opens it there), and Buyers & sellers counts Sales and Buys.
return {
  name = "fal-635-stats-sections",
  title = "A Goblinomics player finds each Stats section under its new name and group",
  covers = { "fal-635-stats-sections" },
  features = { "Stats" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    P.wait(3.5)
    P.step("Stats: the list shows the new names under Money, Selling, Items, Trading and More")
    P.open("stats")
    local page = P.view().pages.stats
    for _, name in ipairs({ "Overview", "Records", "Gold flow", "Fees", "Failed postings", "Results", "Postings", "Selling speed",
      "When to post", "Price vs market", "By item", "Categories", "Tags", "Flips", "Capital", "Crafts", "Blackwater",
      "Characters", "Buyers & sellers" }) do
      P.see(name)
    end
    local heads = {}
    for _, h in ipairs(page.headers) do heads[#heads + 1] = h.label:GetText() end
    P.eq(table.concat(heads, ","), "MONEY,SELLING,ITEMS,TRADING,MORE", "the group headers (small capitals)")
    P.notSee("Durations")
    P.look("Stats section list")

    P.step("When to post: the auction lengths are one click away")
    P.click(page.rows.timing)
    P.click("By auction length")
    P.see("Sale rate by posting duration")
    P.look("When to post > By auction length")
    P.click("Sale rate by posting time")
    P.notSee("Sale rate by posting duration")

    P.step("a link saved to the old Durations section opens When to post at the auction lengths")
    P.click(page.rows.overview)
    page:Select("durations")
    P.wait(0.2)
    P.eq(page.section, "timing", "When to post is open")
    P.see("Sale rate by posting duration")

    P.step("a link saved to the old Hour section opens When to post at the posting times, not the last view")
    P.click(page.rows.overview)
    page:Select("hour")
    P.wait(0.2)
    P.eq(page.section, "timing", "When to post is open")
    P.eq(page.sections.timing.mode, "rate", "the sale rate by posting time is shown")
    P.notSee("Sale rate by posting duration")

    P.step("Buyers & sellers counts Sales and Buys")
    P.click(page.rows.buyers)
    P.see("SALES") -- column titles are in small capitals
    P.see("BUYS")
    P.notSee("COUNT")

    P.step("Characters: its header says the net worth is now, its list is by character")
    P.click(page.rows.chars)
    P.see("Net worth now")
    P.see("By character")

    P.step("at the smallest window and the largest text every section name is whole; a headline with no room is in the tooltip")
    P.size(840, 498)
    P.textSize("largest")
    for key, row in pairs(page.rows) do
      local lay = P.PG.textLayout(row.name, row.name:GetWidth())
      P.expect(not lay.cut, "the section name '" .. (row.name:GetText() or key) .. "' is whole", lay.w .. " of " .. row.name:GetWidth())
      local head = P.Ids.plain(row.head:GetText() or "")
      if not row.head:IsShown() and head ~= "" and row:IsVisible() then
        local tip = P.hover(row)
        P.expect(tip and tip:find(head, 1, true), "pointing at " .. key .. " shows its headline " .. head, tip)
        P.unhover()
      end
    end
    P.look("Stats section list, smallest window, largest text")
  end,
}
