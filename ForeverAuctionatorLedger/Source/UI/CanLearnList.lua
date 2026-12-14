-- Crafts > Can learn (AHL-220, FAL-440): recipe items none of your characters knows (Ledger/RecipeSources.lua), with
-- how to get them (a word in the list, the whole line in the row's tooltip), what one craft makes and after how many
-- crafts the recipe has paid for itself. Two scopes: Can learn now (a character has the profession at the skill) and
-- All recipes (any profession, also those no character has, and the trainer's recipes: their skill is an estimate, so
-- they stay out of Can learn now), and a profession filter (settings.learnScope, settings.learnProf). Opened over the Crafts list by the bar's "Can learn" button. Read-only: a click on a row peeks at the
-- recipe item (UI.PeekItem); its right-click menu adds Guide me to its source while Polestar can guide (FAL-500).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M = A.Util, A.Query, A.Market

local EMPTY = L["Nothing to learn yet.\nOpen each character's profession windows."]

-- parent: the page frame; anchor: the frame the list sits under.
-- Returns { list, frame, rows, Refresh() -> help spec, bar line }.
function UI.CreateCanLearnList(parent, anchor)
  local RS = A.RecipeSources
  local obj = { rows = {}, all = {} }
  local function dash() return S.Color("-", "dim") end
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  frame:Hide()
  obj.frame = frame

  local function allScope() return UI.Settings().learnScope == "all" end
  local function canNow(r) return r.status == "can" and not r.trainer end
  local function apply()
    local text, short = obj:Apply()
    if obj.onMessage then obj.onMessage(text, short) end
  end
  local viewBar = CreateFrame("Frame", nil, frame)
  viewBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  viewBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  viewBar:SetHeight(26)
  local nowChip = S.FitWidth(S.Button(viewBar, L["Can learn now"], 120, "compact", function()
    UI.Settings().learnScope = nil; apply()
  end), 120)
  local allChip = S.FitWidth(S.Button(viewBar, L["All recipes"], 110, "compact", function()
    UI.Settings().learnScope = "all"; apply()
  end), 110)
  nowChip:SetPoint("LEFT", viewBar, "LEFT", 0, 0)
  allChip:SetPoint("LEFT", nowChip, "RIGHT", 6, 0)
  -- the professions of the computed rows, with their count in the current scope
  local profBtn = S.FitWidth(S.Button(viewBar, L["All professions"], 120, "compact", function(self)
    UI.OpenMenu(self, function(_, root)
      local n, names = {}, {}
      local all = allScope()
      for _, r in ipairs(obj.all) do
        if all or canNow(r) then
          if not n[r.prof] then n[r.prof] = 0; names[#names + 1] = r.prof end
          n[r.prof] = n[r.prof] + 1
        end
      end
      table.sort(names)
      root:CreateRadio(L["All professions"], function() return UI.Settings().learnProf == nil end,
        function() UI.Settings().learnProf = nil; apply() end)
      for _, p in ipairs(names) do
        root:CreateRadio(p .. " (" .. n[p] .. ")", function() return UI.Settings().learnProf == p end,
          function() UI.Settings().learnProf = p; apply() end)
      end
    end)
  end), 120)
  profBtn:SetPoint("RIGHT", viewBar, "RIGHT", 0, 0)
  obj.nowChip, obj.allChip, obj.profButton = nowChip, allChip, profBtn

  -- The Climb column is All recipes only, and only at the stock text size. col.drop is not enough: it hides a column
  -- only when the fixed columns outgrow the list, and grown text squeezes the Who cell (flexible) long before that;
  -- the tooltip has the climb.
  local function climbShown() return allScope() and (S.textOffset or 0) <= 0 end

  local cols = {
    { key = "itemName", title = L["Recipe"], weight = 1, firstAsc = true, kind = "item" },
    { key = "prof", title = L["Profession"], width = 96, firstAsc = true, drop = 2, text = function(r) return r.prof end },
    { key = "skill", title = L["Skill"], width = 44, align = "RIGHT", drop = 1, text = function(r) return (r.skillEst and "~" or "") .. r.skill end },
    { key = "who", title = L["Who"], width = 100, firstAsc = true, -- fixed: it grows with the longest "Name 262/300" drawn
      text = function(r) return r.status == "can" and r.who or S.Color(r.who, "dim") end },
    { key = "source", title = L["Source"], width = 96, firstAsc = true,
      text = function(r) return r.classic and not r.ah and S.Color(r.source, "dim") or r.source end },
    { key = "profit", title = L["Profit"], width = 80, align = "RIGHT", text = function(r) return r.profit and S.Signed(r.profit) or dash() end },
    { key = "climb", title = L["Climb"], width = 44, align = "RIGHT", shown = climbShown,
      text = function(r) return r.climb and S.Color(U.CoinsCompact(r.climb), "dim") or dash() end },
    { key = "payback", title = L["Pays back"], width = 76, align = "RIGHT",
      text = function(r) return r.payback and (r.payback == 1 and L["%s craft"] or L["%s crafts"]):format(r.payback) or dash() end },
  }
  local list = UI.CreateList(frame, cols, { id = "sniper.canlearn", minFlex = 125, rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false,
    onSort = function() obj:Sort() end,
    onClick = function(r) UI.PeekItem(r.itemID) end,
    menuExtra = function(root, r) UI.AddGuideEntry(root, r.itemID) end,
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      tip:Line(r.where .. (r.classic and (" " .. L["(Classic data: not checked in Forever)"]) or ""), nil, true)
      local standing = RS.StandingText(r.rep, nil)
      if standing then tip:Line(standing, not r.rep.best and "dim" or (r.rep.met and "green" or "red"), true) end
      if r.ah then tip:Line(L["On the AH: %s (Auctionator's last price)"]:format(U.Coins(r.ah, true)), nil, true) end
      if r.favorGold then tip:Line(L["%d Merchant's Favor: about %s at the cheapest crate fill"]:format(r.favor, U.Coins(r.favorGold, true)), nil, true) end
      local need = (r.skillEst and "~" or "") .. r.skill
      if r.status == "can" then
        tip:Line(L["%s %s. Can learn: %s"]:format(r.prof, need, RS.Names(r.chars, nil, 99)), nil, true)
      elseif r.status == "standing" then
        tip:Line(L["%s %s. %s has the skill, short of the standing."]:format(r.prof, need, RS.Names(r.short, nil, 99)), nil, true)
      elseif r.status == "skill" then
        tip:Line(L["%s %s. Your best: %s at %d"]:format(r.prof, need, RS.Names({ r.best.char }, nil, 1), r.best.skill), nil, true)
      else
        tip:Line(L["%s %s. None of your characters has %s."]:format(r.prof, need, r.prof), nil, true)
      end
      if r.climbTo then
        local to = (r.skillEst and "~" or "") .. r.climbTo
        if r.climb then
          tip:Line((r.climbEst and L["Climb from %d to %s: %s (estimate)"] or L["Climb from %d to %s: %s"]):format(r.climbFrom, to, U.Coins(r.climb, true)), nil, true)
        elseif r.climbWhy == "no recipes" then
          tip:Line(L["Climb from %d to %s: not priced, no recipe with skill-up colours and prices"]:format(r.climbFrom, to), "dim", true)
        else
          tip:Line(L["Climb from %d to %s: not priced, no recipe gives skill-ups at %d"]:format(r.climbFrom, to, r.climbStuck), "dim", true)
        end
      end
      if r.skillEst then tip:Line(L["The skill is an estimate: the game data has no trainer skill or price."], "dim", true) end
      if r.price then tip:Line(L["Recipe costs %s"]:format(U.Coins(r.price, true))) end
      if r.price and r.climb then tip:Line(L["Recipe and climb: %s"]:format(U.Coins(r.price + r.climb, true))) end
      if not r.profit then tip:Line(L["No profit: a price is missing, or it makes no item"], "dim", true) end
    end,
    emptyText = EMPTY })
  list.frame:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  list.frame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  obj.list = list

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end

  -- The shown rows' names: asked of the server once per row (only rows in the scope and filter shown, so the 1,600
  -- recipes of All are not all requested when Can learn now is open); a missing one reads "Item <id>" meanwhile.
  local function fillName(r)
    if r.named then return end
    local n = M.NameOf(r.itemID)
    if n then r.itemName, r.named = n, true; return end
    if not r.asked then M.RequestName(r.itemID); r.asked = true end
    r.itemName = L["Item %s"]:format(r.itemID)
    obj.loading = true
  end

  -- Recipe names the list asked the server for arrive in bursts: one pass over the names REFRESH_DELAY after the
  -- first (the rows and their prices are not computed again).
  obj.REFRESH_DELAY = 0.5
  local pending = false
  local function onItemData()
    if pending or not obj.loading or not frame:IsVisible() then return end
    pending = true
    local function go()
      pending = false
      if frame:IsVisible() then apply() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(obj.REFRESH_DELAY, go) else go() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemData)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemData)

  -- The scope and profession filter over the computed rows: the chips, the list and the info text.
  function obj:Apply()
    local s = UI.Settings()
    local all, prof = allScope(), s.learnProf
    local rows, nNow, nAll, paying = {}, 0, 0, 0
    self.loading = false
    if all and not self.climbed then
      -- the climbs cost a planner run per profession: only the scope that shows them, once per refresh of the rows
      local db = A.DB.Get()
      local src = A.LevelUp.Sources(db)
      src.memo = true
      RS.AddClimbs(db, self.all, src)
      self.climbed = true
    end
    for _, r in ipairs(self.all) do
      if not prof or r.prof == prof then
        nAll = nAll + 1
        if canNow(r) then nNow = nNow + 1 end
        if all or canNow(r) then
          fillName(r)
          rows[#rows + 1] = r
          if r.payback then paying = paying + 1 end
        end
      end
    end
    self.rows = rows
    nowChip:SetLabel(L["Can learn now (%d)"]:format(nNow))
    allChip:SetLabel(L["All recipes (%d)"]:format(nAll))
    nowChip:SetSelected(not all)
    allChip:SetSelected(all)
    profBtn:SetLabel(prof or L["All professions"])
    profBtn:SetSelected(prof ~= nil)
    list:Reflow()
    list:SetEmptyText(prof and L["No %s recipes here."]:format(prof) or EMPTY)
    self:Sort()
    local short, spec
    if all then
      short = L["%d recipes you could get, %d pay for themselves."]:format(#rows, paying)
      spec = {
        title = L["All recipes"],
        intro = L["%d recipes none of your characters knows, by profit per craft."]:format(#rows),
        sections = {
          { heading = L["Columns"], rows = {
            { term = L["Who"], text = L["who can learn it now, your best skill and the one it needs, or a new profession."] },
            { term = L["Source"], text = L["AH if the recipe sells there, else vendor, drop, quest or trainer, then the standing needed."] },
            { term = L["Skill ~N"], text = L["a trainer recipe's skill is an estimate."] },
            { term = L["Pays back"], text = L["crafts to earn back the recipe's price."] },
            { term = L["Climb"], text = L["skill climb to the recipe's skill: materials minus craft sales, counted in Pays back."] },
            { term = L["Grey"], text = L["original Classic data, until you see the recipe at a vendor."] },
            L["Sale values are net of the %.0f%% AH cut; costs are what you pay."]:format(U.Cut() * 100),
          } },
          { heading = L["Clicks"], rows = {
            { key = "right", text = L["open the item menu"] },
          } },
        },
      }
    else
      short = L["%d recipes you can learn, %d pay for themselves."]:format(#rows, paying)
      spec = {
        title = L["Can learn now"],
        intro = L["%d recipes your characters can learn now, by profit per craft."]:format(#rows),
        sections = {
          { heading = L["Columns"], rows = {
            { term = L["Pays back"], text = L["crafts to earn back the recipe's price."] },
            { term = L["Grey"], text = L["original Classic data, until you see the recipe at a vendor."] },
            L["Sale values are net of the %.0f%% AH cut; costs are what you pay."]:format(U.Cut() * 100),
          } },
          { heading = L["Clicks"], rows = {
            { key = "right", text = L["open the item menu"] },
          } },
        },
      }
    end
    return spec, short
  end

  function obj:Refresh()
    local db = A.DB.Get()
    local buy, sell = A.Crafting.Chains(db)
    self.all = RS.LearnRows(db, buy, sell, A.History and A.History.HomePrice, nil, RS.FavorRate(db))
    self.climbed = false
    return self:Apply()
  end

  return obj
end
