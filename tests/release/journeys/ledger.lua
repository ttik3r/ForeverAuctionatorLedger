local function plain(P, text) return (P.Ids.plain(text or "")) end

local function money(P, fs, value, message)
  P.expect(fs:IsVisible(), message .. " is visible")
  P.eq(plain(P, fs:GetText()), plain(P, P.A.UI.Skin.Signed(value)), message)
end

local function net(P, range)
  local A, db, now = P.A, P.db(), time()
  local extra = A.UI.Extra()
  local ah, other = 0, 0
  for _, e in ipairs(A.Query.Activity(db, range, nil, now, extra)) do ah = ah + e.inn - e.out end
  for _, e in ipairs(A.Other.Rows(db, range, nil, now, nil, extra)) do
    if e.kind ~= "transfer" then other = other + e.amount end
  end
  return ah, other
end

local function ledger(P) return P.view().pages.ledger end

local function tipHas(P, f, label)
  local tip = P.hover(f)
  P.expect(tip and tip:find(label, 1, true), "the tooltip says " .. label, tip)
end

local function legendAboveBars(P, chart)
  local legendBottom, highestBar
  for _, canvas in ipairs({ chart.frame:GetChildren() }) do
    for _, region in ipairs({ canvas:GetRegions() }) do
      if region:IsShown() and region:GetObjectType() == "FontString" then
        local text = plain(P, region:GetText())
        if text == "Auction house" or text == "Everything else" then
          legendBottom = math.min(legendBottom or math.huge, region:GetBottom())
        end
      end
    end
  end
  for _, bar in ipairs(chart.bars) do
    if bar.tex:IsShown() then
      local top = bar.tex:GetTop()
      if top then highestBar = math.max(highestBar or top, top) end
    end
  end
  if P.expect(legendBottom and highestBar, "the AH / Other legend and at least one daily bar are drawn") then
    P.expect(legendBottom >= highestBar - 0.5, "the legend's own strip is above the bars",
      ("legend bottom %.1f, highest bar %.1f"):format(legendBottom, highestBar))
  end
end

return {
  {
    name = "ledger-range-summary",
    title = "A player reads all-gold totals, switches ranges and follows links out of Ledger",
    covers = { "fal-259-lazy-pages", "fal-315-bars-legend", "fal-257-realm-filter" },
    features = { "How it works", "What gets counted" },
    boot = { pro = false },
    run = function(P)
      local view = P.view()
      P.step("first open builds only the Ledger page")
      P.eq(view.page, "ledger", "Ledger is the opening page")
      for _, name in ipairs({ "activity", "market", "bags", "stats", "settings" }) do
        P.expect(rawget(view.pages, name) == nil, name .. " is not built before first use")
      end
      local page = ledger(P)
      P.look("Ledger summary")
      for _, text in ipairs({ "Today", "On the AH", "Net worth", "Profit curve", "Where gold came from", "Recent activity" }) do
        P.see(text)
      end
      local ah, other = net(P, "30d")
      P.expect(ah ~= 0 and other ~= 0, "the history has gold from both the AH and other sources")
      money(P, page.tiles[2].value, ah + other, "30-day tile nets AH and Other together without transfers")
      money(P, page.sourceRows[1].net, ah, "the first source is the AH's net only")
      money(P, page.sourceTotal.net, ah + other, "the source total agrees with the range tile")
      money(P, page.panels[2].total, ah + other, "the curve ends at the same net")
      legendAboveBars(P, page.chart)
      tipHas(P, page.sourceRows[1], "In: sales and refunded deposits.")
      if page.sourceFoot:IsVisible() then tipHas(P, page.sourceFoot, "Not explained") end

      P.step("the range picker updates the summary and the daily bars")
      local todayAH, todayOther = net(P, "today")
      P.choose(view.rangeDrop, "Today")
      P.see("Net · today")
      money(P, page.tiles[1].value, todayAH + todayOther, "Today tile shows today's combined net")
      money(P, page.tiles[2].value, todayAH + todayOther, "the chosen range now agrees with Today")
      money(P, page.sourceTotal.net, todayAH + todayOther, "the source total uses today's range")
      local bucketAH, bucketOther = 0, 0
      for _, bucket in ipairs(page.chart.spec.buckets) do
        bucketAH = bucketAH + (bucket.parts.ah or 0)
        bucketOther = bucketOther + (bucket.parts.rest or 0)
      end
      P.expect(page.chart.spec.step == 3600 and bucketAH == todayAH and bucketOther == todayOther,
        "today's hourly bars separate AH net and other gold")
      P.look("Today summary")
      P.choose(view.rangeDrop, "7 days")
      local weekAH, weekOther = net(P, "7d")
      money(P, page.tiles[2].value, weekAH + weekOther, "the seven-day tile shows seven days' net")
      legendAboveBars(P, page.chart)

      P.step("scope gold to the logged-in ruleset")
      P.game("load a record from the account's other realm", function()
        P.A.OtherGold.Add({ kind = "loot", source = "Hardcore stash", char = "Fieldtester-Hardcore",
          house = "Hardcore-Alliance", amount = 15700000 })
      end)
      money(P, page.tiles[2].value, weekAH + weekOther, "another ruleset's loot does not enter the Ledger totals")
      P.notSee("Hardcore stash", "recent activity is also scoped to this realm")
      P.click(view.filters)
      for _, item in ipairs(P.menu()) do
        P.expect(item.label ~= "Fieldtester-Hardcore", "Filters excludes characters on other rulesets")
      end
      P.pick("All characters")

      P.step("open Gold flow and Activity from the summary")
      P.click(page.sourceRows[1])
      P.eq(view.page, "stats", "clicking a gold source opens Stats")
      P.see("Gold flow")
      P.look("Stats after clicking a source")
      P.open("ledger")
      P.expect(rawget(view.pages, "activity") == nil, "the unvisited Activity page is still not built")
      P.click(page.allActivity)
      P.eq(view.page, "activity", "All activity opens Activity")
      local activity = rawget(view.pages, "activity")
      P.expect(activity and activity.frame:IsVisible(), "the first visit builds and shows Activity")
      P.look("Activity reached from Ledger")
      P.open("ledger")
      P.open("activity")
      P.expect(activity == rawget(view.pages, "activity"), "revisiting Activity uses the existing page")
    end,
  },
  {
    name = "ledger-live-refresh",
    title = "A player sees the final gold from a burst of rewards without constant window or chart redraws",
    covers = { "fal-254-window-refresh", "fal-257-chart-redraw" },
    features = { "What gets counted" },
    boot = { pro = false },
    run = function(P)
      local view, page = P.view(), ledger(P)
      P.step("choose this session and count chart redraws")
      P.choose(view.rangeDrop, "This session")
      local ah, other = net(P, "session")
      local refresh, redraw = page.Refresh, page.chart.Redraw
      local times, redraws = {}, 0
      function page:Refresh(...)
        times[#times + 1] = GetTime()
        return refresh(self, ...)
      end
      function page.chart:Redraw(...)
        redraws = redraws + 1
        return redraw(self, ...)
      end
      P.choose(view.rangeDrop, "This session")
      P.eq(redraws, 0, "a refresh with identical data and size does not redraw the chart")
      P.look("session before the rewards")

      P.step("claim rewards while the Ledger stays open")
      times = {}
      P.game("five quest rewards arrive in successive frames", function()
        for i = 1, 5 do
          P.PG.fireEvent("QUEST_TURNED_IN", 8000 + i, 0, i * 10000)
          P.PG.tick(0.1)
        end
      end)
      P.eq(view.page, "ledger", "the same page remains open")
      P.expect(#times >= 1 and #times <= 2, "five recorded rewards trigger at most two refreshes", tostring(#times))
      for i = 2, #times do
        P.expect(times[i] - times[i - 1] >= 0.499, "data-driven refreshes are spaced at least half a second apart")
      end
      money(P, page.tiles[2].value, ah + other + 150000, "the open page shows the final net, with all five rewards")
      money(P, page.panels[2].total, ah + other + 150000, "the curve reflects the final net too")
      P.expect(redraws > 0, "new gold causes the chart to redraw")
      P.look("Ledger after rewards")

      P.step("drag the Ledger resize grip")
      local oldWidth = P.window():GetWidth()
      redraws = 0
      P.drag(P.window().grip, 180, -90)
      P.expect(P.window():GetWidth() > oldWidth, "the drag widens the window")
      P.eq(redraws, 1, "the chart draws once for a resize gesture, at its final size")
      money(P, page.panels[2].total, ah + other + 150000, "resizing keeps the same total")
      legendAboveBars(P, page.chart)
      P.look("resized Ledger")
      page.Refresh, page.chart.Redraw = refresh, redraw
    end,
  },
  {
    name = "ledger-restricted-gold",
    title = "A player checks that a restricted loot window and a loading-screen balance do not inflate Other gold",
    covers = { "fal-288-other-restricted" },
    features = { "What gets counted", "Activity" },
    boot = { pro = false },
    run = function(P)
      local view, page = P.view(), ledger(P)
      P.choose(view.rangeDrop, "This session")
      local ah, other = net(P, "session")
      local balance = GetMoney()
      local reading, oldGetMoney = balance, GetMoney
      local initial = #P.db().other
      P.game("read the client's purse and coin slot", function()
        GetMoney = function() return reading end
        GetNumLootItems = function() return 1 end
        GetLootSlotType = function() return 2 end
        GetLootSlotInfo = function() return nil, "3 Gold" end
      end)
      P.event("PLAYER_MONEY") -- establish the baseline in this client
      P.step("loot 3g before a loading screen temporarily hides the wallet")
      P.event("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
      P.event("LOOT_OPENED")
      reading = balance + 30000
      P.event("LOOT_SLOT_CLEARED", 1)
      P.event("LOOT_CLOSED")
      reading = 0
      P.event("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
      P.wait(2.25)
      P.eq(#P.db().other, initial + 1, "the temporary zero reading did not book a balance change")
      money(P, page.sourceTotal.net, ah + other + 30000, "only the looted 3g contributes to Where gold came from")
      P.look("Ledger while the balance is hidden")

      P.step("the real balance returns after loading")
      reading = balance + 30000
      P.wait(3.25)
      P.eq(#P.db().other, initial + 1, "reconciliation does not record the same gold a second time")
      money(P, page.sourceTotal.net, ah + other + 30000, "Where gold came from stays at the real gain")
      local first, recent = page.recentBox:GetDataProvider():Find(1), nil
      for _, r in ipairs(page.recentRows) do if r:IsVisible() and r.e == first then recent = r end end
      if P.expect(recent and recent.e.kind == "loot", "the latest Ledger row is the coin loot") then
        P.click(recent)
        P.eq(view.page, "activity", "clicking recent loot opens Activity")
        P.see("SOURCE", "the click opens the Other view")
        P.notSee("Unexplained (restricted)", "no unexplained balance pair is shown")
        P.look("the loot record in Other Activity")
      end
      GetMoney = oldGetMoney
    end,
  },
  {
    name = "ledger-legacy-restricted",
    title = "After upgrading, a player sees only the real gold left by an old loading-screen pair",
    covers = { "fal-288-other-restricted" },
    features = { "What gets counted", "Activity" },
    boot = { pro = false },
    phases = {
      function(P)
        P.step("start from a save with an old false outflow and its reversal")
        local db, A = P.db(), P.A
        P.game("load the older client's recorded ledger", function()
          db.restrictedFixed = nil
          local function record(kind, source, amount, ago)
            A.OtherGold.Add({ kind = kind, source = source, amount = amount, t = time() - ago,
              char = "Loadingtester-Normal", house = "Normal-Alliance" })
          end
          record("other", "Unexplained (restricted)", -1000000, 5)
          record("loot", "Found Coins", 30000, 4)
          record("other", "Unexplained (restricted)", 1010000, 3)
        end)
        P.choose(P.view().filters, "Loadingtester-Normal")
        local total = ledger(P).sourceTotal
        P.eq(total.d.out, 1000000, "the legacy player saw a false 100g outflow")
        money(P, total.net, 40000, "the net already included only the actual 4g")
        P.look("legacy Ledger before updating")
      end,
      function(P)
        P.step("reopen the upgraded Ledger on that character")
        P.choose(P.view().filters, "Loadingtester-Normal")
        local page = ledger(P)
        money(P, page.sourceTotal.net, 40000, "the upgrade keeps 3g of loot and the pair's real 1g change")
        P.eq(page.sourceTotal.d.inn, 40000, "the fake inflow is gone")
        P.eq(page.sourceTotal.d.out, 0, "the fake outflow is gone")
        P.look("Ledger after loading the migrated save")
        P.open("activity")
        P.click(P.view().pages.activity.viewButtons.other)
        P.see("Found Coins")
        P.see("2 events", "only the real loot and the remaining gold change are in the Other feed")
        P.look("the migrated Other records")
      end,
    },
  },
  {
    name = "ledger-recent-tip",
    title = "A player hovers a Recent activity row on the Ledger, reads its tooltip, and clicks it into Activity",
    covers = { "fal-335-recent-tip" },
    features = { "Activity", "How it works" },
    boot = { pro = false },
    run = function(P)
      local view, page = P.view(), ledger(P)
      local function shown()
        local out = {}
        for _, r in ipairs(page.recentRows) do if r:IsVisible() and r.e then out[#out + 1] = r end end
        return out
      end
      local rows = shown()
      P.step("the Recent activity rows have a tooltip")
      P.expect(#rows >= 3, "Recent activity lists rows (" .. #rows .. ")")
      local ahRow, otherRow
      for _, r in ipairs(rows) do
        if r.e.other then otherRow = otherRow or r else ahRow = ahRow or r end
      end
      for _, r in ipairs({ ahRow or false, otherRow or false }) do
        if r then
          local name = plain(P, r.name:GetText())
          P.expect(name ~= "", "the row shows what it is about")
          local tip = P.hover(r)
          if P.expect(tip, "hovering the " .. (r.e.other and "Other" or "AH") .. " row " .. name .. " shows a tooltip") then
            P.expect(tip:find(name, 1, true), "the tooltip names the row (" .. name .. ")", tip)
            P.expect(tip:find("Click open it in Activity", 1, true), "the tooltip says a click opens it in Activity", tip)
          end
          P.unhover()
          P.expect(P.tooltip() == nil, "the tooltip goes when the mouse leaves the row")
        end
      end
      P.expect(ahRow, "Recent activity has an AH row")
      P.expect(otherRow, "Recent activity has an Other row")
      P.look("Recent activity tooltips")

      P.step("the click does what the tooltip says")
      for _, want in ipairs({ "ah", "other" }) do
        local r
        for _, x in ipairs(shown()) do
          if (x.e.other and "other" or "ah") == want then r = x; break end
        end
        if P.expect(r, "a visible " .. want .. " row to click") then
          P.click(r)
          P.eq(view.page, "activity", "the " .. want .. " row opens Activity")
          P.eq(P.view().pages.activity.view, want, "Activity shows the " .. want .. " view the event lives in")
          P.open("ledger")
        end
      end
    end,
  },
}

