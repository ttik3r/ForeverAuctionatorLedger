-- The state sweep behind the layout checks of tests/ui_smoke.lua and scripts/real_smoke.lua: every page, section, tool
-- and panel a player can open, in both modes, over the skin x window size x text size matrix.
--
--   local Sweep = dofile("tests/layout_sweep.lua")
--   Sweep.run({ PG = PG, A = A, tick = fn(n), fail = fn(where, msg), state = fn(cell, roots, quiet), hover = fn(where) })
--
-- ctx.state is called once per reachable state, after the UI settled: `cell` is { page, skin, size, textSize } (page
-- starts with the mode: "ledger ..." / "goblinomics ..." / "ah ..."), `roots` the frames the state is drawn in (the window,
-- the item peek, the Auction House panel) and `quiet` a state that is only walked for errors and text (extra ranges).
--
-- The matrix is the window at its default size (960x588) and at its minimum (840x498, Window.lua MIN_W x MIN_H), each
-- with Normal text and with the largest text a player can pick (Settings.TEXT_SIZES), in Stone, Classic ("blizzard"),
-- Terminal and EllesmereUI (in its default colours unless EllesmereUI is attached). The text size is set the way the Look
-- card does (Settings.SetTextSize, S.ApplyTextSize, RefreshSettings, Data.Changed), so the Settings layouts are the
-- ones players see.
local Sweep = {}

Sweep.SKINS = { "stone", "blizzard", "terminal", "ellesmere" }
Sweep.SIZES = { { 960, 588, "960x588" }, { 840, 498, "840x498" } }

function Sweep.textSizes(A)
  local normal, largest
  for _, t in ipairs(A.Settings.TEXT_SIZES) do
    if t.offset == 0 then normal = t end
    if not largest or t.offset > largest.offset then largest = t end
  end
  return { { normal, "normal" }, { largest, "largest" } }
end

local function setTextSize(ctx, t)
  local A = ctx.A
  local st = A.UI.Settings()
  A.Settings.SetTextSize(st, t.key)
  A.UI.Skin.ApplyTextSize(A.Settings.TextOffset(st))
  A.UI.RefreshSettings()
  A.Data.Changed()
end

-- One mode's pages and everything inside them. opts.extraRanges: more Stats ranges, walked without the layout scan.
local function modePass(ctx, cell, pro, opts)
  local A = ctx.A
  A.Mode.Set(pro)
  ctx.tick(1)
  local mode = pro and "goblinomics" or "ledger"
  local win = A.UI.GetWindow()
  local view = win.view
  local function state(page, roots, quiet)
    ctx.tick(1)
    ctx.state({ page = mode .. " " .. page, skin = cell.skin, size = cell.size, textSize = cell.textSize }, roots or { win }, quiet)
  end
  local function openPage(key, page)
    A.UI.OpenPage(key)
    ctx.tick(1)
    if view.page ~= key then ctx.fail(mode .. " " .. page, "page " .. key .. " did not open (on " .. tostring(view.page) .. ")"); return false end
    return true
  end

  for _, p in ipairs(A.UI.PAGES) do
    if A.UI.PageShown(p.key) and p.key ~= "goldmaking" then
      if openPage(p.key, p.key) then
        state(p.key)
        if opts.hover then ctx.hover(mode .. " " .. p.key) end
      end
    end
  end
  if openPage("ledger", "ledger alternate layout") then
    local lp, st = view.pages.ledger, A.UI.Settings()
    local ledger, gob = st.homeLedger, st.homeGob
    lp:SetChart("gold")
    state("ledger gold")
    lp:SetChart("worth")
    state("ledger net worth")
    lp:SetChart("profit")
    local alt = lp:Layout() == "simple" and "detailed" or "simple"
    lp:SetLayout(alt)
    state("ledger " .. alt)
    if opts.hover then ctx.hover(mode .. " ledger " .. alt) end
    lp:SetChart("gold")
    state("ledger " .. alt .. " gold")
    lp:SetChart("worth")
    state("ledger " .. alt .. " net worth")
    lp:SetChart("profit")
    st.homeLedger, st.homeGob = ledger, gob
    A.UI.ChangedNow()
  end
  -- Both filters picked (a character and an auction house): the nav's Filters button reads "Filters (2)"
  do
    local db, realm = A.DB.Get(), A.Util.Ruleset()
    local char = A.Query.Chars(db, realm)[1]
    local ah = char and A.Query.AuctionHouses(db, realm, char)[1]
    if ah and openPage("ledger", "ledger filters") then
      A.UI.state.char, A.UI.state.ah = char, ah
      A.UI.ChangedNow()
      state("ledger filters set")
      A.UI.state.char, A.UI.state.ah = nil, nil
      A.UI.ChangedNow()
    end
  end
  do -- Goblinomics: every Goldmaking tool; Ledger mode: its Ledger-mode tools (Crates)
    for _, m in ipairs(A.UI.GOLD_MODES or {}) do
      local mod = A.Modules.ForTool(m[1])
      if (pro or A.UI.LedgerTool(m[1])) and (mod == nil or A.Modules.On(mod)) then
        view:SetTrade(m[1])
        state("goldmaking " .. m[1])
        if opts.hover then ctx.hover(mode .. " goldmaking " .. m[1]) end
        if m[1] == "plan" and not ctx.PG.realLoaded then
          -- under a gold to invest: the summary's amounts read in silver and copper, and the costlier actions sit
          -- under the Over budget line
          local settings, plan = A.UI.Settings(), view.pages.goldmaking.planView
          local saved = settings.planInvest
          settings.planInvest = 9700
          plan:Refresh()
          state("goldmaking plan low budget")
          -- FAL-443: with filters set the bar carries the hidden count and Reset filters beside the summary (worst case:
          -- the silver and copper amounts), and with every tool off the plan says so
          local kinds, risk = settings.planKindsOff, settings.planRisk
          settings.planKindsOff, settings.planRisk = { craft = true }, "medium"
          plan:Refresh()
          state("goldmaking plan low budget filters set")
          settings.planInvest = saved
          settings.planKindsOff = { buy = true, craft = true, de = true, vendor = true }
          plan:Refresh()
          state("goldmaking plan every tool off")
          settings.planKindsOff, settings.planRisk = kinds, risk
          settings.planInvest = saved
          plan:Refresh()
          -- FAL-471: an action selected, then the same with a long name and a long why: the detail's text scrolls above
          -- its button and never runs into it
          local first
          for _, r in ipairs(plan.rows or {}) do if not r.divider then first = r; break end end
          if first then
            plan.sel = first.key; plan.list:RefreshSelection(); plan:ShowDetail(first)
            state("goldmaking plan detail")
            local long = setmetatable({ itemName = first.itemName .. " of the Long and Winding Name",
              why = (first.why or "") .. " " .. (first.why or "") .. " " .. (first.why or "") }, { __index = first })
            plan:ShowDetail(long)
            state("goldmaking plan detail long")
            plan.sel = nil; plan.list:RefreshSelection(); plan:ShowDetail(nil)
          end
          -- FAL-455: a cooldown craft, a crate fill and a flip among the rows
          do
            local DMq, CDm, RSm, Fm, BW = A.DealMath, A.Cooldowns, A.RecipeSources, A.Favor, A.Blackwater
            local kept = { quality = DMq.Quality, rows = CDm.Rows, rate = RSm.FavorRate, learn = RSm.LearnRows, crates = Fm.Crates,
              flips = BW.Flips, candlesBW = A.DB.Get().candlesBW, minP = settings.planMinProfit, invest = settings.planInvest }
            local steady = { ok = true, days = 14, price = 30000, safe = 30000, sigma = 0, current = 30001, age = 0, volume = 20, listed = 0, demand = 1 / A.DealMath.MARKET_SHARE }
            DMq.Quality = function(key, ...) if tonumber(key) == 9201 or tonumber(key) == 9203 then return steady end return kept.quality(key, ...) end
            local crateID = 248692
            assert(A.CrateData.CRATES[crateID], "crate data changed")
            -- the Plan's Item column is 55 px at 840x498 (about 8 letters): short names stand in
            local keptName = A.Market.NameOf
            A.Market.NameOf = function(id, ...) if id == crateID then return "Ore" elseif id == 9203 then return "Bolt" end return keptName(id, ...) end
            CDm.Rows = function()
              return { { kind = "known", char = "A-Realm", name = "Ore",
                itemID = 9201, ready = true, readyAt = 0, cost = 100, units = 1, profit = 28400, reagents = {} } }
            end
            RSm.FavorRate = function() return { name = "Merchant's Favor", gold = 10 } end
            RSm.LearnRows = function() return { { itemID = 9401, status = "can", favor = 200, ah = 500000, profit = 10000 } } end
            Fm.Crates = function()
              return { { crateID = crateID, itemID = crateID, best = { itemID = 9301, qty = 5, name = "Fill" }, fill = 1000, cratePrice = 500, owned = 2,
                favor = 100, favorSource = "learned" } }
            end
            A.DB.Get().candlesBW = { ["9203"] = { [1] = { c = 10000 } } }
            BW.Flips = function()
              return { count = 1, rows = { { key = "9203", itemID = 9203, dir = "toBW", buyAH = "faction", sellAH = "blackwater", buy = 1000, sell = 30000,
                afterCut = 28500, cut = 0.05, profit = 27500, roi = 27.5, listed = 3, samples = 5, paired = 4, confidence = "high",
                trust = { level = "medium", score = 70, checks = {} } } } }
            end
            settings.planMinProfit, settings.planInvest = 0, nil
            A.Data.Changed(); plan:Refresh()
            state("goldmaking plan feeds")
            -- FAL-478: each of those kinds in the detail panel
            local shown = {}
            for _, r in ipairs(plan.rows or {}) do
              if not r.divider and not shown[r.kind] then
                shown[r.kind] = true
                plan.sel = r.key; plan.list:RefreshSelection(); plan:ShowDetail(r)
                state("goldmaking plan detail " .. r.kind)
              end
            end
            plan.sel = nil; plan.list:RefreshSelection(); plan:ShowDetail(nil)
            DMq.Quality, CDm.Rows, RSm.FavorRate, RSm.LearnRows, Fm.Crates = kept.quality, kept.rows, kept.rate, kept.learn, kept.crates
            BW.Flips, A.DB.Get().candlesBW = kept.flips, kept.candlesBW
            A.Market.NameOf = keptName
            settings.planMinProfit, settings.planInvest = kept.minP, kept.invest
            A.Data.Changed(); plan:Refresh()
          end
        end
        if m[1] == "snipe" then
          -- FAL-421: Recommended with Min profit and Max price at their widest, then My list, where the boxes go
          local settings, page = A.UI.Settings(), view.pages.goldmaking
          local minKept, maxKept, viewKept = settings.sniperMinProfit, settings.sniperMaxPrice, settings.sniperView
          settings.sniperMinProfit, settings.sniperMaxPrice = 999999, 999999
          page:Refresh()
          state("goldmaking snipe filters set")
          settings.sniperView = "list"
          page:Refresh()
          state("goldmaking snipe my list")
          -- FAL-450: Flips with the low-trust rows shown too, for the most rows and the widest trust column
          local riskyKept = settings.sniperShowRisky
          settings.sniperView, settings.sniperShowRisky = "flips", true
          page:Refresh()
          state("goldmaking snipe flips")
          -- FAL-451: the detail pane beside each list (the lists give up columns for it, the add row fits what is left)
          if page.flips and page.flips[1] then
            page:Select("flip", page.flips[1], true)
            state("goldmaking snipe flips detail")
            page:Select()
          end
          settings.sniperView = nil
          local SP = A.SniperPicks
          local computeKept = SP.Compute
          SP.Compute = function()
            return { { itemID = 2589, key = "2589", current = 10000, safe = 130000, value = 150000, volume = 20, pct = 0.07,
              profit = A.Market.AfterCut(130000, nil, A.Sniper.Cut()) - 10000, days = 14, held = 0, score = 120000 } },
              { seen = 1, noPrice = 0, stale = 0, noHistory = 0, volatile = 0, lowVolume = 0, flooded = 0, settled = 0, notCheap = 0,
                lowProfit = 0, held = 0, over = 0, picked = 1 }
          end
          page:Refresh()
          if page.picks and page.picks[1] then
            page:Select("pick", page.picks[1], true)
            state("goldmaking snipe recommended detail")
            page:Select()
          end
          SP.Compute = computeKept
          settings.sniperView = "list"
          page:Refresh()
          local hit = { itemID = 2589, itemName = "Linen Cloth", unitPrice = 6000, qty = 12, value = 10000, cut = 0.05,
            estProfitUnit = 3500, estProfit = 42000, pctOfValue = 0.6, threshold = 7000, auctionID = 1, seenAt = time() - 7200, margin = 0.58,
            ageSec = 7200, rank = 1, trustScore = 55,
            trust = { score = 55, level = "medium", resell = 10000, checks = {
              { check = "history", status = "ok", points = 10, text = "21 days of price history. A longer line, to wrap in the narrowest pane." },
              { check = "margin", status = "warn", points = -5, text = "Possible bait: 40% of the usual 1g, though it sells for you." },
              { check = "flood", status = "bad", points = -15, text = "Far more listed than usual." },
              { check = "seller", status = "unknown", points = 0, text = "No data about your sales of it." } } } }
          page.hits = { hit }
          page.rlist:SetRows(page.hits)
          ctx.tick(1) -- the list hears of its width change when it lays out: let the closed pane's width settle first
          page:Select("hit", hit, true)
          state("goldmaking snipe list detail")
          page:Select()
          settings.sniperShowRisky = riskyKept
          settings.sniperMinProfit, settings.sniperMaxPrice, settings.sniperView = minKept, maxKept, viewKept
          page:Refresh()
        end
        if m[1] == "crafts" and A.Modules.On("recipes") then
          -- FAL-440: Can learn with All recipes, then with the profession of the longest label picked: the Source
          -- column's "AH, <source>" and the profession button in every locale
          local settings, page = A.UI.Settings(), view.pages.goldmaking
          local scopeKept, profKept, openKept = settings.learnScope, settings.learnProf, page.learnOpen
          page.learnOpen, settings.learnScope, settings.learnProf = true, "all", nil
          page:Refresh()
          state("goldmaking crafts all recipes")
          local longest
          for _, r in ipairs(page.learn and page.learn.all or {}) do
            if not longest or #r.prof > #longest then longest = r.prof end
          end
          if longest then
            settings.learnProf = longest
            page:Refresh()
            state("goldmaking crafts all recipes " .. longest)
          end
          page.learnOpen, settings.learnScope, settings.learnProf = openKept, scopeKept, profKept
          page:Refresh()
        end
        if m[1] == "vendor" then
          -- FAL-702: Vendor to AH with no merchant recorded, then one row with a long merchant name and zone
          local settings, page, db, DMq = A.UI.Settings(), view.pages.goldmaking, A.DB.Get(), A.DealMath
          local viewKept, itemsKept, qKept = settings.vendorView, db.merchantItems, DMq.Quality
          settings.vendorView, db.merchantItems = "merchant", {}
          page:Refresh()
          state("goldmaking vendor to AH empty")
          DMq.Quality = function(key, ...)
            if tonumber(key) == 9501 then
              return { ok = true, days = 14, price = 30000, safe = 30000, sigma = 0, current = 30001, age = 3, volume = 20, listed = 0, demand = 50 }
            end
            return qKept(key, ...)
          end
          db.merchantItems = { [A.MerchantItems.Faction()] = { [9501] = { [77601] = { n = "Made-up Merchant With A Long Name",
            z = "Made-up Zone Of Some Length", c = 50000, q = 5, lim = 3, t = time() } } } }
          page:Refresh()
          state("goldmaking vendor to AH rows")
          settings.vendorView, db.merchantItems, DMq.Quality = viewKept, itemsKept, qKept
          page:Refresh()
        end
      end
    end
  end

  -- Stats: every section
  local ranges = { { "30d", false } }
  for _, r in ipairs(opts.extraRanges or {}) do ranges[#ranges + 1] = { r, true } end
  for _, r in ipairs(ranges) do
    A.UI.SetRange(r[1])
    if openPage("stats", "stats " .. r[1]) then
      for _, d in ipairs(A.Stats.SECTIONS) do
        view.pages.stats:Select(d.key)
        state("stats " .. d.key .. (r[2] and (" " .. r[1]) or ""), nil, r[2])
      end
    end
  end
  A.UI.SetRange("30d")
  -- Stats > Characters with one character picked, one without a category breakdown when there is one: the KPI
  -- tiles' sub lines fall back to their short form
  if openPage("stats", "stats chars picked") then
    view.pages.stats:Select("chars")
    local saved, pick = A.UI.state.char, nil
    for _, d in ipairs(A.Wallet.PerChar(A.DB.Get(), nil, time())) do
      if not pick or (pick.parts and not d.parts) then pick = d end
    end
    if pick then
      A.UI.state.char = pick.char; A.UI.ChangedNow()
      state("stats chars picked")
      A.UI.state.char = saved; A.UI.ChangedNow()
    end
  end

  -- The section list's Crafts headline at gold per hour values of every width: silver and copper, and 4-digit gold
  if pro and A.CraftLoop and openPage("stats", "stats crafts per hour") then
    local compute = A.CraftLoop.Compute
    for _, v in ipairs({ 6287, -6287, 99990000 }) do
      A.CraftLoop.Compute = function(...)
        local R = compute(...)
        if R and #R.items > 0 then R.perHour = v end
        return R
      end
      A.UI.ChangedNow()
      view.pages.stats:Select("crafts")
      state("stats crafts " .. v .. "/h")
    end
    A.CraftLoop.Compute = compute
    A.UI.ChangedNow()
  end

  -- The section list's Results headline (the top change's impact) at values of every width, as a stock value and per
  -- week: under 1g (silver and copper), 1g to 100g, and 4-digit gold
  if A.Results and openPage("stats", "stats results impact") then
    local compute = A.Results.Compute
    for _, v in ipairs({ 6287, 123456, 99990000 }) do
      for _, perWeek in ipairs({ false, true }) do
        A.Results.Compute = function(...)
          local R = compute(...)
          local c = R and R.changes and R.changes[1]
          if c then
            local copy = {}
            for k, x in pairs(c) do copy[k] = x end
            copy.impact, copy.perWeek = v, perWeek or nil
            R.changes[1] = copy
          end
          return R
        end
        A.UI.ChangedNow()
        view.pages.stats:Select("results")
        state("stats results " .. v .. (perWeek and "/week" or ""))
      end
    end
    A.Results.Compute = compute
    A.UI.ChangedNow()
  end

  -- Activity: AH records grouped every way, then the Other view
  if openPage("activity", "activity") then
    local ap = view.pages.activity
    for _, g in ipairs({ "none", "item", "char", "day", "type" }) do
      ap:SetGroup(g)
      state("activity group " .. g)
    end
    ap:SetGroup("none")
    local saved = A.UI.Settings().activityView
    for _, v in ipairs({ "other", "ah" }) do
      ap:SetView(v)
      if ap.view ~= v then ctx.fail(mode .. " activity " .. v, "Activity did not switch to " .. v) end
      state("activity " .. v)
    end
    ap:SetView(saved or "ah")
  end

  -- Farming (FAL-285, FAL-71): Gathering with a place open and a subzone picked, each detail tab, then Mobs & Drops
  -- with a mob's Runs, an item picked and Find loot filled, then Materials with a kind picked
  if openPage("farming", "farming") then
    local fp = view.pages.farming
    local savedView, savedRange = A.UI.Settings().farmingView, A.UI.Settings().range
    A.UI.SetRange("all"); A.UI.ChangedNow()
    fp:SetView("gathering")
    state("farming gathering")
    local G = fp:Data().G
    local z = G.places[1]
    if z then
      fp:Toggle(z.zone)
      if z.subs[1] then fp:Select(z.zone, z.subs[1].subzone) end
      for _, tab in ipairs({ "items", "trips", "what" }) do
        fp:SetTab(tab)
        state("farming gathering " .. tab)
      end
      fp:SetTab("items")
      fp:Toggle(z.zone)
    end
    fp:SetView("mobs")
    if fp.view ~= "mobs" then ctx.fail(mode .. " farming mobs", "Farming did not switch to Mobs & Drops") end
    state("farming mobs")
    local list = fp:MobList()
    if list[1] then
      fp:SelectMob(list[1].name)
      fp:SetMobTab("runs")
      state("farming mobs runs")
      fp:SetMobTab("loot")
      local id = next(list[1].drops)
      if id then
        fp:SelectItem(id)
        state("farming mobs item")
        local n = fp.mobHead.title:GetText() or ""
        if n ~= "" then fp:Find(n:sub(1, 3)); state("farming mobs find loot") end
      end
    end
    fp:Find("")
    -- Materials (FAL-441): every kind, then one kind picked
    fp:SetView("materials")
    if fp.view ~= "materials" then ctx.fail(mode .. " farming materials", "Farming did not switch to Materials") end
    state("farming materials")
    fp.materialChips.herb:Click()
    state("farming materials herbs")
    fp.materialChips.all:Click()
    fp:SetView(savedView == "mobs" and "mobs" or savedView == "materials" and "materials" or "gathering")
    A.UI.SetRange(savedRange); A.UI.ChangedNow()
  end

  -- Market: the busiest items
  local picks = {}
  if openPage("market", "market") then
    state("market")
    picks = A.Market.DefaultWatchlist(A.DB.Get(), time(), opts.picks or 2)
    for i, key in ipairs(picks) do
      view.pages.market:Select(key)
      state("market item " .. i)
    end
    -- The longest item name we traded: the detail header gives it two lines
    local mp, long, longN = view.pages.market, nil, 0
    for _, it in ipairs(mp.oursList or {}) do
      local n = it.displayName or it.name or ""
      if #n > longN then long, longN = it, #n end
    end
    if long then
      mp:Select(long.key)
      state("market long name")
    end
    -- A search with no match: the header and its note row, in a group and in All watched
    local savedGroup, savedQuery = mp:Group(), mp.query
    local groups, which = A.Watch.Groups(A.UI.Settings()), { "all" }
    if groups[1] then table.insert(which, 1, groups[1].id) end
    for _, g in ipairs(which) do
      mp.group = g
      mp.query = "zzqx no such item"
      mp:Refresh()
      state("market no matches " .. (g == "all" and "all" or "group"))
    end
    mp.group, mp.query = savedGroup, savedQuery
    mp:Refresh()
    -- The narrow layout's Groups button opens the group list in place of the detail (the wide layout has no button)
    if mp:Layout() == "narrow" then
      mp:SetGroupsOpen(true)
      state("market groups open")
      mp:SetGroupsOpen(false)
    end
    -- Blackwater on the AH switch (FAL-550): the list's note, the detail's value line and the no-data messages
    local db = A.DB.Get()
    local savedBW, savedWeeks = db.candlesBW, db.weeksBW
    local day = A.Market.DayOf(time())
    if picks[1] then
      db.candlesBW = { [picks[1]] = { [day - 1] = { o = 91000, h = 93000, l = 90000, c = 92000, n = 3, a = 10 },
        [day] = { o = 92000, h = 99000, l = 91000, c = 97000, n = 3, a = 8 } } }
      db.weeksBW = nil
      mp:SetAH("blackwater")
      mp:Select(picks[1])
      state("market blackwater item")
      if picks[2] then mp:Select(picks[2]); state("market blackwater item without data") end
      mp:SetAH("faction")
    end
    db.candlesBW, db.weeksBW = savedBW, savedWeeks
    mp:Refresh()
  end

  -- Item peek: a click on a Bags or Activity item opens the Market chart beside the window
  if picks[1] and openPage("bags", "item peek") then
    A.UI.PeekItem(picks[1])
    ctx.tick(1)
    if win.peek and win.peek.frame:IsVisible() and win.peek:Key() == picks[1] then
      -- Behind the drawer is deliberately hidden at the inside docking position.
      state("item peek", { win.peek.frame })
      win.peek:Close()
    else
      ctx.fail(mode .. " item peek", "the peek did not open")
    end
    ctx.tick(1)
  end

  -- Bags Stash view (FAL-385): the columns with the holder tags, % and notes, with the generated data's characters;
  -- with the % chip off (FAL-409) the names take the freed width
  if openPage("bags", "bags stash") then
    local bc = view.pages.bags.columns
    local was = { A.UI.Settings().bagsView, A.UI.Settings().bagsWindow, A.UI.Settings().bagsNoPct, A.UI.Settings().bagsNoNames }
    bc:SetView("stash")
    ctx.tick(1)
    state("bags stash")
    bc:SetWindow(1)
    ctx.tick(1)
    state("bags stash 24h")
    bc:SetPct(false)
    ctx.tick(1)
    state("bags stash no pct")
    bc:SetNames(false)
    ctx.tick(1)
    state("bags stash no pct no names")
    bc:SetView("sell")
    ctx.tick(1)
    state("bags sell no pct")
    A.UI.Settings().bagsView, A.UI.Settings().bagsWindow, A.UI.Settings().bagsNoPct, A.UI.Settings().bagsNoNames = was[1], was[2], was[3], was[4]
    bc:Render()
  end

  -- Craft detail: the first Crafts row opened (Goblinomics: Crafts is no Ledger-mode tab; needs a recipe in the data)
  if pro and A.Modules.ToolOn("crafts") then
    view:SetTrade("crafts")
    ctx.tick(1)
    local dp = view.pages.goldmaking
    local row = dp.rows and dp.rows[1]
    if row then
      dp:OpenCraft(row)
      if not dp.craftDetail.frame:IsVisible() then ctx.fail(mode .. " craft detail", "detail did not open") end
      state("craft detail")
      dp:CloseCraft()
      ctx.tick(1)
    elseif not ctx.PG.realLoaded then
      ctx.fail(mode .. " craft detail", "generated data has no craft row")
    end
    -- Known recipes only off (FAL-447): the Unlearned rows with the Recipe and Pays back columns, and the first one's detail
    if A.Modules.On("recipes") then
      local settings = A.UI.Settings()
      settings.craftUnlearned = true
      dp:Refresh()
      ctx.tick(1)
      state("crafts known off")
      for _, r in ipairs(dp.rows or {}) do
        if r.unlearned then
          dp:OpenCraft(r)
          ctx.tick(1)
          state("craft detail unlearned")
          dp:CloseCraft()
          -- with Polestar able to guide (FAL-500) the head also holds Guide me
          local realPolestar = Polestar
          Polestar = { API = { version = 1 }, Lookup = { BuildGuide = function() end }, RegisterGuide = function() end,
            Engine = { SetGuide = function() end } }
          dp:OpenCraft(r)
          ctx.tick(1)
          state("craft detail unlearned guide me")
          dp:CloseCraft()
          Polestar = realPolestar
          break
        end
      end
      settings.craftUnlearned = nil
      dp:Refresh()
      ctx.tick(1)
    end
    -- Can learn (AHL-220): the recipes your characters can learn, over the Crafts list
    if A.Modules.On("recipes") then
      dp.learnOpen = true
      dp:Refresh()
      ctx.tick(1)
      if not dp.learn.frame:IsVisible() then ctx.fail(mode .. " can learn", "the Can learn list did not open") end
      state("can learn")
      dp.learnOpen = nil
      dp:Refresh()
      ctx.tick(1)
    end
    -- Transmutes (FAL-442, FAL-615): All and My timers, over the Crafts list
    if A.Modules.On("cooldowns") then
      dp.cdOpen = true
      for _, v in ipairs({ "all", "timers" }) do
        dp.cooldowns:SetView(v)
        dp:Refresh()
        ctx.tick(1)
        if not dp.cooldowns.list.frame:IsVisible() then ctx.fail(mode .. " transmutes " .. v, "the Transmutes list did not open") end
        state("transmutes " .. v)
      end
      dp.cooldowns:SetView("all")
      dp.cdOpen = nil
      dp:Refresh()
      ctx.tick(1)
    end
  end

  if not pro then
    A.UI.ShowEntryDialog()
    local dialog = FALEntryFrame
    state("manual entry", { dialog })
    dialog:Hide()
  end

  -- FAL-631: Stats > Before & after's Add a date dialog, showing its error for a date in another format
  A.UI.ShowAddDate()
  local addDate = FALAddDateFrame
  addDate.box:SetText("Raid release 12/05/2026")
  addDate:Submit()
  ctx.tick(1)
  state("add a date", { addDate })
  addDate:Hide()

  -- The bug report, with the longest area and problem labels picked and a typed line
  A.UI.ShowBugReport(A.BugReport.Env())
  local bug = FALBugReport
  bug.pick.area, bug.pick.problem = "recording", "missing"
  bug.area.Update(); bug.problem.Update()
  bug.said:SetText("The sale from the mailbox is missing")
  bug:Refresh()
  ctx.tick(1)
  state("bug report", { bug })
  bug:Hide()

  -- The What's new window, with every release it keeps (the longest list an update can show)
  A.UI.ShowWhatsNew(A.WhatsNew)
  ctx.tick(1)
  state("what's new", { FALWhatsNew })
  FALWhatsNew:Hide()

  -- Settings: every group on every tab (Essentials too; the cards are always open), the card with the Tooltip Editor,
  -- each group scrolled to the end, the Changed view with a change and with none, then the search
  A.UI.ToggleSettings(view)
  ctx.tick(1)
  if view.page ~= "settings" then
    ctx.fail(mode .. " settings", "the cog did not open Settings")
  else
    local sp = view.pages.settings
    for _, s in ipairs(A.Settings.SECTIONS) do
      local tabs = A.Settings.Tabs(s.key)
      if #tabs == 0 then
        sp:Select(s.key)
        state("settings " .. s.key)
      end
      for _, t in ipairs(tabs) do
        sp:Select(s.key, false, t.key)
        state("settings " .. s.key .. " " .. t.key)
        local range = sp.scroll:GetVerticalScrollRange() or 0
        if range > 0 then
          sp.scroll:SetVerticalScroll(range)
          state("settings " .. s.key .. " " .. t.key .. " scrolled to the end")
        end
        if s.key == "market" and sp.tipEditorBtn and sp.tipEditorBtn:IsVisible() then
          -- the Tooltip Editor from the card's button: at its default size and its smallest, in the edit and the
          -- player view, on an item and on the mob sample
          sp.tipEditorBtn:Click()
          ctx.tick(1)
          local TE = A.UI.TooltipEditor
          if not TE.Shown() then
            ctx.fail(mode .. " settings tooltip", "the Tooltip Editor did not open")
          else
            for _, size in ipairs({ { 1000, 620 }, { 840, 498 } }) do
              TE.Frame():SetSize(size[1], size[2])
              for _, pass in ipairs({ { 1, true }, { 5, false } }) do
                TE.Select(pass[1]); TE.SetEdit(pass[2])
                ctx.tick(1)
                state(("tooltip editor %dx%d %s %s"):format(size[1], size[2], TE.Samples()[pass[1]].key, pass[2] and "edit" or "player"), { TE.Frame() })
              end
            end
            TE.SetEdit(true); TE.Select(1)
            TE.Close()
            ctx.tick(1)
          end
        end
      end
    end
    -- the Changed view: one change (in the first key the page owns that has a default to leave), then none
    local SE = A.Settings
    local st = A.UI.Settings()
    local keyOf = "defaultTab"
    local kept = st[keyOf]
    st[keyOf] = (kept == "plan") and "ledger" or "plan"
    sp:Select(SE.DEFAULT_SECTION)
    sp:Refresh()
    sp:ShowChanged(true)
    state("settings changed view, one change")
    sp:ShowChanged(false)
    st[keyOf] = kept
    sp:Refresh()
    sp:ShowChanged(true)
    state("settings changed view, none")
    sp:ShowChanged(false)
    sp:Select(SE.DEFAULT_SECTION)
    -- a search with hits grouped under several places covering the controls, then none
    sp.search:SetText("s")
    state("settings search")
    sp.search:SetText("zzzz")
    state("settings search empty")
    sp:ClearSearch()
    view:CloseSettings()
    ctx.tick(1)
  end

  -- Help: every topic (the ? beside the cog), then back
  A.UI.ToggleHelp(view)
  ctx.tick(1)
  if view.page ~= "help" then
    ctx.fail(mode .. " help", "the ? did not open Help")
  else
    for _, t in ipairs(A.Help.Topics()) do
      view.pages.help:Select(t.key)
      state("help " .. t.key)
    end
    view:CloseSettings()
    ctx.tick(1)
  end
end

-- Mode round trip: Ledger -> Goblinomics -> Ledger on a page, the page drawn after each switch
local function roundTrip(ctx, cell)
  local A = ctx.A
  local win = A.UI.GetWindow()
  A.Mode.Set(false); ctx.tick(1)
  A.UI.OpenPage("activity"); ctx.tick(1)
  for _, step in ipairs({ { true, "goblinomics" }, { false, "ledger" } }) do
    ctx.PG.clickFrame(win.view.gob)
    ctx.PG.mouseMove(2, 2)
    ctx.tick(1)
    if A.Mode.Pro() ~= step[1] then ctx.fail("round trip " .. step[2], "the mode switch did not change modes") end
    ctx.state({ page = "round trip " .. step[2], skin = cell.skin, size = cell.size, textSize = cell.textSize }, { win })
  end
end

-- The Auction House panel beside the real Auction House window, every tab and the header at its widest, in both modes
local function ahPass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  for _, pro in ipairs({ false, true }) do
    A.Mode.Set(pro)
    ctx.tick(1)
    PG.setMode("ah")
    ctx.tick(2)
    local mode = "ah " .. (pro and "goblinomics" or "ledger")
    local f = A.UI.AHPanelFrame and A.UI.AHPanelFrame()
    if not (f and f:IsVisible()) then
      ctx.fail(mode, "AH panel did not open")
    else
      local function state(page)
        PG.mouseMove(2, 2) -- no tooltip of the last click
        ctx.tick(1)
        ctx.state({ page = mode .. " " .. page, skin = cell.skin, size = cell.size, textSize = cell.textSize }, { f })
      end
      state("panel")
      local tabs = { unpack(f.tabs or {}) }
      tabs[#tabs + 1] = f.shopTab -- the shopping list ribbon (FAL-411)
      for _, tab in ipairs(tabs) do
        if tab:IsVisible() then
          PG.clickFrame(tab)
          if f.section.name:GetText() ~= tab.text then ctx.fail(mode, "AH tab " .. tostring(tab.key) .. " did not open") end
          state("tab " .. tostring(tab.key or tab.text))
        end
      end
      -- the header at its widest in play: a loss of millions of gold, hundreds of sales, hundreds listed and ending within 2h
      local Q = A.Query
      local realTotals, realOpen = Q.Totals, Q.OpenListings
      Q.Totals = function() return { net = -99999999999, soldCount = 999 } end
      Q.OpenListings = function() return { count = 999, soon = 999 } end
      A.UI.RefreshAHPanel()
      state("header at its widest")
      Q.Totals, Q.OpenListings = realTotals, realOpen
      A.UI.RefreshAHPanel()
      -- the Undercut tab with a row of each kind at its widest (FAL-564): millions of deposit, the advice both ways, one left up
      local PH, US = A.PanelHints, A.UndercutScan
      local realUnder, realSkipped = PH.Undercuts, US.Skipped
      PH.Undercuts = function()
        local rows = {}
        for i, advice in ipairs({ { action = "repost", gain = 5, cost = 3 }, { action = "leave", gain = 3, cost = 5 }, false, { action = "repost", gain = 5, cost = 3 } }) do
          rows[i] = { itemID = 2589, qty = i == 4 and 200 or 1, left = 40 * 3600, unit = 99999999, status = "undercut", under = 99999999,
            ahead = 9999, auctionID = i, depositLost = 99999999, depositSource = "estimated", cheapest = 5, advice = advice or nil, checked = time() }
        end
        return rows
      end
      US.Skipped = function(id) return id == 4 end
      for _, tab in ipairs(f.tabs) do
        if tab.key == "undercut" and tab:IsVisible() then
          PG.clickFrame(tab)
          A.UI.RefreshAHPanel()
          state("undercut rows at their widest")
        end
      end
      PH.Undercuts, US.Skipped = realUnder, realSkipped
      A.UI.RefreshAHPanel()
      if pro and f.mass then -- the Mass buy tab with an order, then a run: running, paused, stopped (FAL-534)
        local mb = f.mass
        for _, tab in ipairs(f.tabs) do if tab.key == "massbuy" then PG.clickFrame(tab) end end
        mb.itemBox:SetText("Linen Cloth"); mb.qtyBox:SetText("30"); mb.maxBox:SetText("40c")
        state("mass buy order")
        PG.clickFrame(mb.startBtn)
        ctx.tick(1)
        if not A.MassBuy.Status().active then ctx.fail(mode, "Mass buy did not start a run: " .. tostring(mb.state:GetText())) end
        state("mass buy run")
        PG.clickFrame(mb.pauseBtn)
        state("mass buy paused")
        PG.clickFrame(mb.stopBtn)
        state("mass buy stopped")
        PG.clickFrame(mb.newBtn)
        mb.itemBox:SetText(""); mb.qtyBox:SetText(""); mb.maxBox:SetText("")
      end
      PG.clickFrame(f.tabs[1])
    end
    PG.setMode("standalone")
    ctx.tick(1)
  end
end

-- The Disenchant helper window (FAL-291), with a full list (more items than rows), a long name and every "left out" count
-- in the note. Its size does not depend on the window's; it runs in every cell.
local function dePass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  local SA, UIx, db, C = A.SellAdvisor, A.UI, A.DB.Get(), C_Container
  local saved = { n = C.GetContainerNumSlots, info = C.GetContainerItemInfo, link = C.GetContainerItemLink,
    result = SA.state.result, request = SA.Request, canDE = db.canDE, ignored = db.ignoredItems }
  local NAMES = { [1] = "Spellweave Gloves of the Archmage" }
  local function link(id, color) return "|cff" .. (color or "0070dd") .. "|Hitem:" .. id .. "::::::::|h[" .. (NAMES[id] or ("Sweep Item " .. id)) .. "]|h|r" end
  local slots, items = {}, {}
  local function add(id, net, o)
    o = o or {}
    slots[#slots + 1] = { id = id, color = o.color, bound = o.bound }
    local e = { itemID = id, link = link(id, o.color), count = 1, held = o.held,
      verdict = { best = o.best or "de", net = net, options = { de = { eligible = true, net = net } } } }
    items[#items + 1] = e
  end
  for i = 1, 12 do add(i, 100000 - i * 1000) end
  add(21, 5000, { color = "a335ee" })          -- an epic
  add(22, 5000, { bound = true })              -- soulbound
  add(23, 5000, { best = "ah" })               -- worth more sold
  add(24, 5000, { held = true })               -- held back
  add(25, 5000)                                -- ignored
  db.canDE = { [A.Util.Char()] = true }
  db.ignoredItems = { [25] = true }
  C.GetContainerNumSlots = function(b) return b == 0 and #slots or 0 end
  C.GetContainerItemInfo = function(b, n)
    local s = b == 0 and slots[n]
    return s and { itemID = s.id, stackCount = 1, hyperlink = link(s.id, s.color), isBound = s.bound, isLocked = false } or nil
  end
  C.GetContainerItemLink = function(b, n) local s = b == 0 and slots[n]; return s and link(s.id, s.color) or nil end
  SA.state.result = { groups = { { action = "de", label = "Disenchant", count = 12, total = 1, items = {} } }, items = items,
    total = 1, unpriced = 0, skipped = {}, t = 0 }
  SA.Request = function() end -- the real pass would replace the fixture above
  UIx.OpenDisenchant()
  ctx.tick(1)
  local f = UIx.DisenchantFrame()
  if not (f and f:IsVisible()) then
    ctx.fail("de helper", "the Disenchant helper did not open")
  else
    PG.mouseMove(2, 2)
    ctx.state({ page = "de helper", skin = cell.skin, size = cell.size, textSize = cell.textSize }, { f })
  end
  UIx.CloseDisenchant()
  C.GetContainerNumSlots, C.GetContainerItemInfo, C.GetContainerItemLink = saved.n, saved.info, saved.link
  SA.state.result, SA.Request, db.canDE, db.ignoredItems = saved.result, saved.request, saved.canDE, saved.ignored
  ctx.tick(1)
end

-- The sold, won and undercut cards (FAL-485): a stack of three with a long name and a wrapped detail, hung from the default
-- spot, from the bottom right corner and from the top left one. Their size does not depend on the window's; it runs in every cell.
local function alertPass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  local AC, st = A.UI.AlertCard, A.UI.Settings()
  local saved = st.alertPos
  local cards = {
    { kind = "sold", name = "Stranglekelp", count = 7, detail = A.Util.Coins(275) .. " · mail in ~1h" },
    { kind = "won", name = "Cenarion Hold Dragonscale Leggings of the Whale", count = 2, detail = "In your mailbox" },
    { kind = "undercut", name = "Spellweave Gloves of the Archmage",
      detail = "Your auction was undercut by a long explanation that has to wrap onto a second line of the card" },
  }
  for _, spot in ipairs({ { "default" }, { "bottom right", { point = "BOTTOM", x = 100000, y = 0 } },
    { "top left", { point = "TOP", x = -100000, y = 0 } } }) do
    st.alertPos = spot[2]
    PG.mouseMove(2, 2)
    for _, c in ipairs(cards) do AC.Show(c) end
    ctx.tick(1)
    local roots = {}
    for i, f in ipairs(AC.Shown()) do roots[i] = f end
    ctx.state({ page = "alert cards " .. spot[1], skin = cell.skin, size = cell.size, textSize = cell.textSize }, roots)
    for i = #AC.Shown(), 1, -1 do AC.Close(AC.Shown()[i]) end
  end
  st.alertPos = saved
  ctx.tick(1)
end

local SHOPPING_NAMES = { "Spellweave Gloves of the Archmage", "Linen Cloth", "Elixir of the Mongoose", "Thorium Bar", "Runecloth",
  "Cenarion Hold Dragonscale Leggings of the Whale", "Wool Cloth", "Mageweave Cloth", "Silk Cloth", "Arcane Crystal", "Black Lotus", "Gromsblood" }

-- The Ledger Shopping list window (FAL-321, FAL-373): empty, then with more items than rows (names of every length), each with a
-- quantity box, a unit price and a total (the widest prices and quantities, one with no price), and the footer's list total and
-- Search on AH with the Auction House closed and open. Its size does not depend on the window's; it runs in every cell.
local function shoppingPass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  local Sh, UIx, db = A.Shopping, A.UI, A.DB.Get()
  local saved, savedName, savedPrice = db.shopping, A.Market.NameOf, A.History.HomePriceOf
  local LONG = SHOPPING_NAMES
  A.Market.NameOf = function(id) return LONG[id - 900] end
  A.History.HomePriceOf = function(id)
    local i = id - 900
    if i % 4 == 0 then return nil end -- no price: a dash
    if i % 3 == 0 then return 99999990000 end -- the widest unit price (with a small quantity: the totals stay within what a player can hold)
    return i % 2 == 0 and 12345 or 1234567
  end
  db.shopping = {}
  local ahWas = AuctionHouseFrame and AuctionHouseFrame:IsShown()
  for state = 1, 2 do
    if state == 2 then
      for i = 1, #LONG do Sh.Add(db, 900 + i); Sh.SetQty(db, 900 + i, (i % 3 == 0 or i % 2 ~= 0) and i or 9999) end
    end
    for _, ah in ipairs({ false, true }) do
      if PG.ensureAH then PG.ensureAH() end
      if AuctionHouseFrame then if ah then AuctionHouseFrame:Show() else AuctionHouseFrame:Hide() end end
      UIx.OpenShopping()
      ctx.tick(1)
      local f = UIx.ShoppingFrame()
      if not (f and f:IsVisible()) then
        ctx.fail("shopping list", "the Ledger Shopping List window did not open")
      else
        PG.mouseMove(2, 2)
        ctx.state({ page = (state == 1 and "shopping list (empty)" or "shopping list") .. (ah and " (AH open)" or ""), skin = cell.skin, size = cell.size, textSize = cell.textSize }, { f })
      end
      UIx.CloseShopping()
    end
  end
  if AuctionHouseFrame then AuctionHouseFrame:SetShown(ahWas and true or false) end
  db.shopping, A.Market.NameOf, A.History.HomePriceOf = saved, savedName, savedPrice
  ctx.tick(1)
end

-- The Disenchanting helper's own window (FAL-490), at its default and its smallest size, with long item names and the
-- widest amounts. Its size does not depend on the main window's; it runs in every cell.
local function helpersPass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  local UIx, db, now = A.UI, A.DB.Get(), time()
  local saved, savedName, savedRange = db.destroys, A.Market.NameOf, UIx.Settings().range
  A.Market.NameOf = function(id) return SHOPPING_NAMES[id - 900] end
  db.destroys = {}
  for i = 1, #SHOPPING_NAMES do
    db.destroys[i] = { t = now - i * 3600, method = "de", srcItemID = 900 + i, srcQty = 1, char = A.Util.Char(),
      v = i % 2 == 0 and 99999990000 or 1234567, results = { { 900 + ((i % 4) + 1), i % 3 == 0 and 9999 or 2 } } }
  end
  UIx.SetRange("all")
  if not UIx.OpenHelperWindow("disenchanting") then
    ctx.fail("helper disenchanting", "the Disenchanting helper window did not open")
  else
    local f = UIx.HelperWindow("disenchanting")
    for _, s in ipairs({ { 620, 420, "default" }, { 480, 320, "smallest" } }) do
      f:SetSize(s[1], s[2])
      ctx.tick(1)
      PG.mouseMove(2, 2)
      ctx.state({ page = "helper disenchanting (" .. s[3] .. ")", skin = cell.skin, size = cell.size, textSize = cell.textSize }, { f })
    end
    UIx.CloseHelperWindow("disenchanting")
  end
  db.destroys, A.Market.NameOf = saved, savedName
  UIx.SetRange(savedRange)
  A.Data.Changed()
  ctx.tick(1)
end

-- The Services helper's own window (FAL-284, pages FAL-523), Overview at its default size and every page at its
-- smallest, with long names and the widest amounts in every list. Not size dependent; runs in every cell.
local function servicesPass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  local UIx, db, now, me = A.UI, A.DB.Get(), time(), A.Util.Char()
  local O = A.Other
  local saved = { other = db.other, known = db.knownRecipes, enchants = db.enchants, tips = db.settings.serviceTips,
    range = UIx.Settings().range, spells = db.serviceSpells, classes = db.classes, lock = db.lockpicking,
    page = UIx.Settings().servicesPage, mode = db.settings.serviceTipMode, template = db.settings.servicePostTemplate,
    post = db.settings.servicePost }
  db.other, db.enchants, db.knownRecipes = {}, {}, { [me] = {} }
  db.settings.serviceTips = {}
  -- every service on record, and every service spell known: each page has rows in both halves
  local spells = { [O.SUMMON_ID] = true, [O.LOCKPICK_ID] = true }
  for id in pairs(O.CONJURE_SPELLS) do spells[id] = true end
  for id in pairs(O.PORTAL_IDS) do spells[id] = true end
  db.serviceSpells, db.classes, db.lockpicking = { [me] = spells }, { [me] = "MAGE" }, { [me] = 300 }
  local kinds = { "enchant", "conjure", "portal", "summon", "lockpick" }
  local portal = next(O.PORTAL_IDS)
  for i = 1, #SHOPPING_NAMES do
    local k = (i - 1) % #kinds + 1
    local kind = kinds[k]
    local spell = 990000 + i
    db.other[i] = { id = 9200 + i, t = now - (#SHOPPING_NAMES - i + 1) * 600, char = me, kind = "trade",
      amount = k % 2 == 1 and 99999990000 or 1234567, service = kind, -- one amount per service: its average is that
      source = SHOPPING_NAMES[i]:gsub("%A", ""):sub(1, 12) .. "-Forever", -- a player: 12 letters at most
      spell = kind == "enchant" and spell or kind == "portal" and portal or nil,
      conjured = kind == "conjure" and { [8079] = 20, [8076] = 20 } or nil,
      item = kind == "lockpick" and O.LOCKBOXES[#O.LOCKBOXES][1] or nil }
    db.enchants[spell] = { n = "Enchant " .. SHOPPING_NAMES[i], r = { { 900 + i, 20 } }, kb = { [me] = true } }
    db.settings.serviceTips[spell] = 99999990000
  end
  -- FAL-620: the rows of every price list cycle through the four tip modes (the menu with its box, Free, Their choice and its
  -- marker), all ticked, each page with the longest wording: the Trade message window has the most to show
  local Sv = A.Services
  db.settings.serviceTipMode, db.settings.servicePostTemplate, db.settings.servicePost = {}, {}, {}
  local modes = { "free", "any", "gold", "avg" }
  for _, p in ipairs(Sv.PAGES) do
    db.settings.servicePostTemplate[p] = "WWWW {list} ZZZZ" -- wording as wide as the box shows: the mock flags an edit box's text that scrolls
    for n, row in ipairs(Sv.PriceList(db, me, function() return 1234567 end, now, p)) do
      Sv.SetTipMode(row.key, modes[n % 4 + 1])
      Sv.SetTicked(row.key, true)
    end
  end
  UIx.SetRange("all")
  if not UIx.OpenHelperWindow("services") then
    ctx.fail("helper services", "the Services helper window did not open")
  else
    local f = UIx.HelperWindow("services")
    local states = { { 620, 420, "overview" } }
    for _, p in ipairs(A.Services.PAGES) do states[#states + 1] = { 480, 320, p } end
    states[#states + 1] = { 480, 320, "disenchanting" }
    for _, s in ipairs(states) do
      f:SetSize(s[1], s[2])
      f.inst:SetPage(s[3])
      ctx.tick(1)
      PG.mouseMove(2, 2)
      ctx.state({ page = "helper services (" .. s[3] .. ", " .. s[1] .. "x" .. s[2] .. ")", skin = cell.skin, size = cell.size,
        textSize = cell.textSize }, { f })
      if Sv.CanPost(s[3]) then
        UIx.OpenServicesMessage(f.inst)
        ctx.tick(1)
        ctx.state({ page = "helper services message (" .. s[3] .. ")", skin = cell.skin, size = cell.size, textSize = cell.textSize },
          { _G.FALServicesMessage })
        _G.FALServicesMessage:Hide()
      end
    end
    UIx.CloseHelperWindow("services")
  end
  db.other, db.knownRecipes, db.enchants, db.settings.serviceTips = saved.other, saved.known, saved.enchants, saved.tips
  db.settings.serviceTipMode, db.settings.servicePostTemplate, db.settings.servicePost = saved.mode, saved.template, saved.post
  db.serviceSpells, db.classes, db.lockpicking = saved.spells, saved.classes, saved.lock
  UIx.Settings().servicesPage = saved.page
  UIx.SetRange(saved.range)
  A.Data.Changed()
  ctx.tick(1)
end

-- opts.hover: also hover the first cell's pages (ctx.hover); opts.extraRanges, opts.picks: see modePass
function Sweep.run(ctx, opts)
  opts = opts or {}
  -- the Ledger Shopping list names are ones a row may abbreviate (read once, at the first scan)
  ctx.PG.itemNames = ctx.PG.itemNames or {}
  for i, n in ipairs(SHOPPING_NAMES) do ctx.PG.itemNames[900 + i] = { name = n } end
  -- the Services pass's enchants are named after them (a long name shows whole on hover, like an item's)
  for i, n in ipairs(SHOPPING_NAMES) do ctx.PG.itemNames[990000 + i] = { name = "Enchant " .. n } end
  local A = ctx.A
  local Sk = A.UI.Skin
  local texts = Sweep.textSizes(A)
  local first = true
  for _, skin in ipairs(Sweep.SKINS) do
    Sk.SetTheme(skin); ctx.tick(1)
    for _, size in ipairs(Sweep.SIZES) do
      for _, t in ipairs(texts) do
        local win = A.UI.GetWindow()
        win:SetSize(size[1], size[2])
        setTextSize(ctx, t[1])
        ctx.tick(1)
        local cell = { skin = skin, size = size[3], textSize = t[2] }
        for _, pro in ipairs({ false, true }) do
          modePass(ctx, cell, pro, { hover = opts.hover and first, extraRanges = first and opts.extraRanges or nil, picks = opts.picks })
        end
        first = false
        roundTrip(ctx, cell)
        -- the AH panel does not depend on the window's size
        if size == Sweep.SIZES[1] then ahPass(ctx, cell) end
        dePass(ctx, cell) -- not size dependent; run in every cell all the same
        alertPass(ctx, cell)
        shoppingPass(ctx, cell)
        helpersPass(ctx, cell)
        servicesPass(ctx, cell)
      end
    end
  end
  -- back to where a player starts
  local win = A.UI.GetWindow()
  setTextSize(ctx, texts[1][1])
  win:SetSize(Sweep.SIZES[1][1], Sweep.SIZES[1][2])
  Sk.SetTheme("stone")
  ctx.tick(1)
end

return Sweep
