-- Every screen a player can reach, as a list the sweep and the tour walk: { id, pro, open = fn(P), close = fn(P) }.
-- open puts the UI in the state from anywhere (through the add-on's own calls: getting there is what the journeys
-- test, the sweep tests what is on it); close undoes what open left open beyond the page (a dialog, a peek).
-- The list is built from the add-on's tables (pages, tools, sections, topics), so a new page shows up by itself.
local States = {}

local function tick(PG, n) for _ = 1, (n or 1) * 4 do PG.tick(0.25) end end

function States.list(A, PG)
  local out = {}
  local function add(id, pro, open, close, roots)
    out[#out + 1] = { id = (pro and "goblinomics/" or "ledger/") .. id, pro = pro, open = open, close = close, roots = roots }
  end
  local function view() return A.UI.GetWindow().view end
  local function page(key) return function() A.UI.OpenPage(key) end end

  for _, pro in ipairs({ false, true }) do
    local saved = A.Mode.Pro()
    A.Mode.Set(pro)
    for _, p in ipairs(A.UI.PAGES) do
      if A.UI.PageShown(p.key) and p.key ~= "goldmaking" then add(p.key, pro, page(p.key)) end
    end
    if pro then
      for _, m in ipairs(A.UI.GOLD_MODES or {}) do
        local mod = A.Modules.ForTool(m[1])
        if mod == nil or A.Modules.On(mod) then
          add("goldmaking/" .. m[1], pro, function() A.UI.OpenPage("goldmaking"); view():SetTrade(m[1]) end)
        end
      end
      if A.Modules.ToolOn("crafts") then
        add("goldmaking/crafts/detail", pro, function()
          A.UI.OpenPage("goldmaking"); view():SetTrade("crafts"); tick(PG)
          local dp = view().pages.goldmaking
          if dp.rows and dp.rows[1] then dp:OpenCraft(dp.rows[1]) end
        end, function() local dp = view().pages.goldmaking; if dp.CloseCraft then dp:CloseCraft() end end)
        add("goldmaking/crafts/targets", pro, function()
          A.UI.OpenPage("goldmaking"); view():SetTrade("crafts"); tick(PG)
          local dp = view().pages.goldmaking
          dp.targetsOpen = true; dp:Refresh()
        end, function() local dp = view().pages.goldmaking; dp.targetsOpen = nil; dp.learnOpen = nil; dp:Refresh() end)
        if A.Modules.On("recipes") then
          add("goldmaking/crafts/learn", pro, function()
            A.UI.OpenPage("goldmaking"); view():SetTrade("crafts"); tick(PG)
            local dp = view().pages.goldmaking
            dp.learnOpen = true; dp:Refresh()
          end, function() local dp = view().pages.goldmaking; dp.targetsOpen = nil; dp.learnOpen = nil; dp:Refresh() end)
        end
      end
    end
    for _, d in ipairs(A.Stats.SECTIONS) do
      add("stats/" .. d.key, pro, function() A.UI.OpenPage("stats"); tick(PG); view().pages.stats:Select(d.key) end)
    end
    for _, g in ipairs({ "none", "item", "char", "day", "type" }) do
      add("activity/group-" .. g, pro, function()
        A.UI.OpenPage("activity"); tick(PG)
        local ap = view().pages.activity
        ap:SetView("ah"); ap:SetGroup(g)
      end, function() view().pages.activity:SetGroup("none") end)
    end
    add("activity/other", pro, function()
      A.UI.OpenPage("activity"); tick(PG); view().pages.activity:SetView("other")
    end, function() view().pages.activity:SetView("ah") end)
    add("market/item", pro, function()
      A.UI.OpenPage("market"); tick(PG)
      local pick = A.Market.DefaultWatchlist(A.DB.Get(), time(), 1)[1]
      if pick then view().pages.market:Select(pick) end
    end)
    add("bags/peek", pro, function()
      A.UI.OpenPage("bags"); tick(PG)
      local pick = A.Market.DefaultWatchlist(A.DB.Get(), time(), 1)[1]
      if pick then A.UI.PeekItem(pick) end
    end, function() local w = A.UI.GetWindow(); if w.peek then w.peek:Close() end end,
      function() local w = A.UI.GetWindow(); return { w.peek and w.peek.frame or w } end)
    for _, s in ipairs(A.Settings.SECTIONS) do
      if not s.pro or pro then
        add("settings/" .. s.key, pro, function()
          if view().page ~= "settings" then A.UI.ToggleSettings(view()) end
          tick(PG); view().pages.settings:Select(s.key)
        end, function() if view().page == "settings" then view():CloseSettings() end end)
      end
    end
    if pro then
      for _, t in ipairs(A.Settings.GOBLIN_TABS or {}) do
        add("settings/goblinomics/" .. t.key, pro, function()
          if view().page ~= "settings" then A.UI.ToggleSettings(view()) end
          tick(PG); view().pages.settings:Open("goblinomics", t.key)
        end, function() if view().page == "settings" then view():CloseSettings() end end)
      end
    end
    for _, t in ipairs(A.Help.Topics()) do
      add("help/" .. t.key, pro, function()
        if view().page ~= "help" then A.UI.ToggleHelp(view()) end
        tick(PG); view().pages.help:Select(t.key)
      end, function() if view().page == "help" then view():CloseSettings() end end)
    end
    if not pro then
      add("dialog/manual-entry", pro, function() A.UI.ShowEntryDialog() end,
        function() if AHLedgerEntryFrame then AHLedgerEntryFrame:Hide() end end,
        function() return { AHLedgerEntryFrame } end)
    end
    add("ah/panel", pro, function()
      PG.setMode("ah"); tick(PG, 2)
    end, function()
      if AuctionHouseFrame then AuctionHouseFrame:Hide() end
      PG.fireEvent("AUCTION_HOUSE_CLOSED"); PG.setMode("standalone")
    end, function() return { A.UI.AHPanelFrame and A.UI.AHPanelFrame() } end)
    add("ah/panel-item", pro, function()
      PG.setMode("ah"); tick(PG, 2); A.UI.AHPanelSelect(2589)
    end, function()
      A.UI.AHPanelSelect(nil)
      if AuctionHouseFrame then AuctionHouseFrame:Hide() end
      PG.fireEvent("AUCTION_HOUSE_CLOSED"); PG.setMode("standalone")
    end, function() return { A.UI.AHPanelFrame and A.UI.AHPanelFrame() } end)
    A.Mode.Set(saved)
  end
  return out
end

-- The state with this id, or nil.
function States.find(list, id)
  for _, s in ipairs(list) do if s.id == id then return s end end
end

return States
