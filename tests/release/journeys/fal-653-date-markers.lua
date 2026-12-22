-- FAL-653: Before & after counts the player's own days. The computer is in Berlin in summer time (UTC+2) while the
-- Market's days start at a UTC midnight, so a count in Market days would be a day off: 4 days so far instead of 3, and
-- starts in 2 days instead of 3.
return {
  name = "fal-653-date-markers",
  title = "A player in Berlin in summer adds a date two days ago and one in three days and reads Before & after's counts",
  covers = { "fal-653-date-markers" },
  features = { "Stats" },
  boot = { data = "empty", pro = true, tz = "Europe/Berlin", clock = { year = 2027, month = 7, day = 15, hour = 11, min = 50 } },
  run = function(P)
    local A = P.A
    local L = A.L
    local U = A.Util

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    P.eq(date("%z", time()), "+0200", "the computer's clock is Berlin summer time")

    P.step("Stats > Before & after")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.phases)
    P.wait(0.2)
    local ph = page.sections.phases
    local today = U.DayStart(time())
    local function md(t) return date("%Y-%m-%d", t) end

    local function add(entry)
      P.click(ph.add)
      P.wait(0.2)
      local dlg = _G.FALAddDateFrame
      if not P.expect(dlg and dlg:IsShown(), "Add date... opens its dialog") then return false end
      P.type(dlg.box.edit, entry, { enter = true })
      P.wait(0.3)
      return P.expect(not dlg:IsShown(), "the date is added")
    end

    P.step("A date two days ago: its third day has begun")
    local past = U.DayStart(today, -2)
    if not add(md(past) .. " Patch day") then return end
    P.see(md(past) .. "  ·  Patch day", "the picker shows the new date")
    P.see(L["Before %s - %s  ·  After %s - %s"]:format(md(U.DayStart(past, -7)), md(U.DayStart(past, -1)), md(past),
      md(U.DayStart(past, 6))), "the after side starts on the date")
    P.see(L["%d of %d days so far"]:format(3, A.Phases.DAYS), "3 of 7 days so far, not 4")
    P.look("Before & after two days into a date, in Berlin summer time")

    P.step("A date in three days: it starts in 3 days")
    local soon = U.DayStart(today, 3)
    if not add(md(soon) .. " Next patch") then return end
    P.see(md(soon) .. "  ·  Next patch", "the picker shows the future date")
    P.see(L["Starts in %d days: nothing to compare yet."]:format(3), "starts in 3 days, not 2")
  end,
}
