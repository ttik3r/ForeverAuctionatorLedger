-- FAL-646: Before & after knows the raid hotfixes and compares the raid unlock from the first full day after it.
-- The game events list the 11 and 17 Dec hotfixes; the raid unlock (23:00 UTC on 9 Dec) and the "Raids open" date the
-- v5 update put in the save compare from the first full day after the unlock, while a date of your own that day keeps
-- its whole day; a pinned item with too few of your own scans compares on Auctionator's daily prices, its figures
-- marked with a * that a line and its tooltip explain.
local ICECAP = 13467
local UNLOCK = 1796857200 -- 2026-12-09 23:00 UTC, the raid unlock

return {
  name = "fal-646-raid-events",
  title = "A herbalist asks Before & after what the raid hotfixes did to Icecap, which only Auctionator has priced",
  covers = { "fal-646-raid-events" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    local L, U = A.L, A.Util
    local function md(t) return date("%Y-%m-%d", t) end
    local function span(before, after)
      return L["Before %s - %s  ·  After %s - %s"]:format(md(U.DayStart(before, -7)), md(U.DayStart(before, -1)),
        md(after), md(U.DayStart(after, 6)))
    end

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    local hotfix = select(2, A.Phases.ParseDay("2026-12-11"))
    P.step("Icecap is pinned on Market; only Auctionator has its prices: 3g a day before the 11 Dec hotfix, 2g 40s after")
    P.game("Auctionator's price days for Icecap and the pin", function()
      local adb = Auctionator.Database
      local priceHistory = adb.GetPriceHistory
      local hd = A.Market.DayOf(hotfix)
      function adb:GetPriceHistory(key)
        if tostring(key) ~= tostring(ICECAP) then return priceHistory(self, key) end
        local out = {}
        for d = hd + 6, hd - 7, -1 do
          local price, n = d < hd and 30000 or 24000, d < hd and 40 or 60
          out[#out + 1] = { rawDay = d, minSeen = price, maxSeen = price, available = n }
        end
        return out
      end
      A.History.Bump()
      A.Watch.Add(P.db().settings, tostring(ICECAP))
      A.Data.Changed()
    end)

    P.step("Stats > Before & after lists both hotfixes under the game events")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.phases)
    P.wait(0.2)
    local ph = page.sections.phases
    P.choose(ph.picker.frame, "2026-12-17  ·  " .. L["Hotfix: herb nodes give twice the herbs"])
    P.wait(0.2)
    local h17 = select(2, A.Phases.ParseDay("2026-12-17"))
    P.see(span(h17, h17), "the 17 Dec hotfix compares the week from its day")
    P.expect(not ph.remove:IsEnabled(), "a hotfix is not yours to remove")
    P.choose(ph.picker.frame, "2026-12-11  ·  " .. L["Hotfix: flasks and elixirs take fewer herbs"])
    P.wait(0.2)
    P.see(span(hotfix, hotfix), "the 11 Dec hotfix compares the week from its day")

    P.step("Icecap compares on Auctionator's daily prices, marked with a * that a line and the tooltip explain")
    P.see("-20%*", "Icecap's price fell 20%, from Auctionator's prices")
    P.see("+50%*", "Icecap's listed quantity rose 50%, from Auctionator's prices")
    P.see(L["* From Auctionator's daily prices: too few days of your own scans."], "a line says what the * means")
    local row
    for _, e in ipairs(P.PG.frameOrder()) do
      if e.f._pgData and e.f._pgData.itemID == ICECAP and e.f:IsVisible() then row = e.f end
    end
    if P.expect(row, "Icecap has a row") then
      local tip = P.hover(row) or ""
      P.expect(tip:find(L["From Auctionator's daily prices (each day's lowest): your own scans have too few days."], 1, true),
        "Icecap's tooltip says where its prices come from", tip)
      P.unhover()
    end
    P.look("Before & after around the 11 Dec hotfix, on Auctionator's prices")

    -- the first full day after the unlock: the unlock's own day when it falls on a local midnight, else the next day
    local unlockDay = U.DayStart(UNLOCK)
    local first = unlockDay == UNLOCK and unlockDay or U.DayStart(UNLOCK, 1)
    P.step("The raid unlock compares the week before its day with the week from the first full day after it")
    P.choose(ph.picker.frame, md(unlockDay) .. "  ·  " .. L["Raids open (Onyxia, Hyjal, Barrow Deeps)"])
    P.wait(0.2)
    P.see(span(unlockDay, first), "the raid unlock's after side starts on the first full day after it")

    P.step("The Raids open date the v5 update saved stands for the unlock, on its day, from the first full day after it")
    P.game("the save gets the v5 Raids open date", function()
      A.DB.AddLegacyMarker(P.db())
      A.Data.Changed()
    end)
    P.wait(0.3)
    P.choose(ph.picker.frame, md(unlockDay) .. "  ·  " .. L["Raids open (Onyxia, Hyjal, Barrow Deeps)"])
    P.wait(0.2)
    P.expect(ph.remove:IsEnabled(), "the saved Raids open date is yours")
    P.see(span(unlockDay, first), "the saved Raids open date compares like the unlock")

    P.step("A date of your own on the unlock's day keeps its whole day")
    P.click(ph.add)
    P.wait(0.2)
    local dlg = _G.FALAddDateFrame
    if not P.expect(dlg and dlg:IsShown(), "Add date... opens its dialog") then return end
    P.type(dlg.box.edit, md(unlockDay) .. " Raid night", { enter = true })
    P.wait(0.3)
    P.see(md(unlockDay) .. "  ·  Raid night", "the picker shows the new date")
    P.see(span(unlockDay, unlockDay), "your own date compares from its own day")
  end,
}
