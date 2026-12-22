-- FAL-631: Stats > Phases became Before & after. It says what it asks, a dropdown picks the date, Add date... takes the
-- name and date in either order and keeps the text on a mistake, the window line names both sides, the list says whose
-- items it compares, and the Stats list shows the biggest price move. Remove asks first and takes your date away.
-- The playground does not draw Blizzard StaticPopup frames, so Remove's confirmation is pressed through its real Accept.
local RUNECLOTH = 14047

local function popupPress(P, name, click)
  local pending, show = nil, StaticPopup_Show
  StaticPopup_Show = function(which, text, arg, data)
    if which == name then pending = { data = data } end
  end
  click()
  StaticPopup_Show = show
  if not P.expect(pending, name .. " asks to confirm") then return function() end end
  return function() P.press("confirm " .. name, StaticPopupDialogs[name].OnAccept, nil, pending.data) end
end

return {
  name = "fal-631-before-after",
  title = "A player who pinned Runecloth asks Stats whether its price moved after the patch day ten days ago",
  covers = { "fal-631-before-after" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    local L = A.L

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    local now = time()
    local patch = A.Util.DayStart(A.Util.DayStart(now), -10)
    P.step("Runecloth is pinned on Market; its saved price went from 1g to 1g 20s on the patch day, ten days ago")
    P.game("the saved scans and the pin", function()
      local db = P.db()
      local md, c = A.Phases.MarketDay(patch), {}
      for d = md - 7, md + 6 do c[d] = { o = 0, h = 0, l = 0, c = d < md and 10000 or 12000, n = 3, a = 20 } end
      db.candles = db.candles or {}
      db.candles[tostring(RUNECLOTH)] = c
      A.Watch.Add(db.settings, tostring(RUNECLOTH))
      A.Data.Changed()
    end)

    P.step("Stats > Before & after says what it asks")
    P.open("stats")
    local page = P.view().pages.stats
    P.eq(P.Ids.plain(page.rows.phases.head:GetText() or ""), "-", "the Stats list leaves Before & after at - until it is opened")
    P.click(page.rows.phases)
    P.wait(0.2)
    P.see(L["Before & after"], "the section is called Before & after")
    P.notSee("Phases", "nothing says Phases")
    P.see(L["Did prices move after a date? Compares your watched items in the 7 days after a date with the 7 days before."],
      "the page says what it compares")
    local ph = page.sections.phases

    P.step("Add date... with the name only keeps the text and says how to write the date")
    P.click(ph.add)
    P.wait(0.2)
    local dlg = _G.FALAddDateFrame
    if not P.expect(dlg and dlg:IsShown(), "Add date... opens its dialog") then return end
    P.type(dlg.box.edit, "Patch day", { enter = true })
    P.wait(0.1)
    P.expect(dlg:IsShown(), "a mistake leaves the dialog open")
    P.see(L["No date found: write it as 2026-12-05"], "the dialog says how to write the date")
    P.eq(dlg.box:GetText(), "Patch day", "the typed name stays")
    P.look("Add a date with its error")

    P.step("The date typed after the name adds it and compares around it")
    local day = date("%Y-%m-%d", patch)
    P.type(dlg.box.edit, " " .. day, { keep = true, enter = true })
    P.wait(0.3)
    P.expect(not dlg:IsShown(), "a good entry closes the dialog")
    P.see(day .. "  ·  Patch day", "the picker shows the new date")
    local function md(t) return date("%Y-%m-%d", t) end
    P.see(L["Before %s - %s  ·  After %s - %s"]:format(md(A.Util.DayStart(patch, -7)), md(A.Util.DayStart(patch, -1)),
      md(patch), md(A.Util.DayStart(patch, 6))), "the window line names both 7-day sides")
    P.see(L["Your Market watchlist: 1 item."], "the list says it compares your watchlist")
    P.see("+20%", "Runecloth's price moved 20% up")
    P.eq(P.Ids.plain(page.rows.phases.head:GetText() or ""), "+20%", "the Stats list shows the biggest price move")
    P.look("Before & after around the patch day")

    P.step("A game event can be picked too, and is not yours to remove")
    local event
    for _, m in ipairs(A.Phases.All(P.db().settings, now)) do if m.event and m.t <= now then event = m end end
    if P.expect(event, "a game event has started") then
      P.choose(ph.picker.frame, date("%Y-%m-%d", event.t) .. "  ·  " .. event.label)
      P.wait(0.2)
      P.expect(not ph.remove:IsEnabled(), "Remove is off for a game event")
      P.choose(ph.picker.frame, day .. "  ·  Patch day")
      P.wait(0.2)
    end

    P.step("Remove asks first, then takes the patch day away")
    P.expect(ph.remove:IsEnabled(), "Remove is on for your own date")
    popupPress(P, "FAL_REMOVE_MARKER", function() P.click(ph.remove) end)()
    P.wait(0.3)
    P.notSee("Patch day", "the patch day is gone")
  end,
}
