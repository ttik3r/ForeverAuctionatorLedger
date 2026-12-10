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
-- with Normal text and with the largest text a player can pick (Settings.TEXT_SIZES), in Stone, Classic ("blizzard"), Classic dark,
-- Terminal and EllesmereUI (in its default colours unless EllesmereUI is attached). The text size is set the way the Look
-- section does (Settings.SetTextSize, S.ApplyTextSize, RefreshSettings, Data.Changed), so the Settings layouts are the
-- ones players see.
local Sweep = {}

Sweep.SKINS = { "stone", "blizzard", "classicdark", "terminal", "ellesmere" }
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
  if pro then
    for _, m in ipairs(A.UI.GOLD_MODES or {}) do
      local mod = A.Modules.ForTool(m[1])
      if mod == nil or A.Modules.On(mod) then
        view:SetTrade(m[1])
        state("goldmaking " .. m[1])
        if opts.hover then ctx.hover(mode .. " goldmaking " .. m[1]) end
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

  -- Market: the busiest items
  local picks = {}
  if openPage("market", "market") then
    state("market")
    picks = A.Market.DefaultWatchlist(A.DB.Get(), time(), opts.picks or 2)
    for i, key in ipairs(picks) do
      view.pages.market:Select(key)
      state("market item " .. i)
    end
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

  -- Craft detail: the first Crafts row opened (Goblinomics only; needs a recipe in the data)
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
    -- Targets (AHL-177): the keep-N table the bar's Targets (n) button opens over the Crafts list
    dp.targetsOpen = true
    dp:Refresh()
    ctx.tick(1)
    if not dp.targets.frame:IsVisible() then ctx.fail(mode .. " targets", "the Targets table did not open") end
    state("targets")
    dp.targetsOpen = nil
    dp:Refresh()
    ctx.tick(1)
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
  end

  if not pro then
    A.UI.ShowEntryDialog()
    local dialog = AHLedgerEntryFrame
    state("manual entry", { dialog })
    dialog:Hide()
  end

  -- Settings: every section (the cog), then back
  A.UI.ToggleSettings(view)
  ctx.tick(1)
  if view.page ~= "settings" then
    ctx.fail(mode .. " settings", "the cog did not open Settings")
  else
    for _, s in ipairs(A.Settings.SECTIONS) do
      if not s.pro or pro then
        view.pages.settings:Select(s.key)
        state("settings " .. s.key)
      end
    end
    if pro then -- every tab of the Goblinomics section
      local st = A.UI.Settings()
      local savedTab = st.settingsGoblinTab
      for _, t in ipairs(A.Settings.GOBLIN_TABS) do
        view.pages.settings:Open("goblinomics", t.key)
        state("settings goblinomics " .. t.key)
      end
      st.settingsGoblinTab = savedTab
    end
    -- a search with hits covering the controls, then none
    local sp = view.pages.settings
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

-- The Auction House panel beside the real Auction House window, every tab, with an item selected, in both modes
local function ahPass(ctx, cell)
  local A, PG = ctx.A, ctx.PG
  local itemID = 2589 -- Linen Cloth (has generated AH data)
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
      for _, tab in ipairs(f.tabs or {}) do
        if tab:IsVisible() then
          PG.clickFrame(tab)
          if f.section.name:GetText() ~= tab.text then ctx.fail(mode, "AH tab " .. tostring(tab.key) .. " did not open") end
          state("tab " .. tostring(tab.key or tab.text))
        end
      end
      A.UI.AHPanelSelect(itemID)
      state("item")
      A.UI.AHPanelSelect(nil)
      PG.clickFrame(f.tabs[1])
    end
    PG.setMode("standalone")
    ctx.tick(1)
  end
end

-- opts.hover: also hover the first cell's pages (ctx.hover); opts.extraRanges, opts.picks: see modePass
function Sweep.run(ctx, opts)
  opts = opts or {}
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
