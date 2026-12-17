-- Crafts > Can learn (AHL-220, FAL-440): recipe items none of your characters knows (Ledger/RecipeSources.lua), with
-- how to get them (a word in the list, the whole line in the row's tooltip), what one craft makes and after how many
-- crafts the recipe has paid for itself. Two scopes: Can learn now (a character has the profession at the skill) and
-- All recipes (any profession, also those no character has, and the trainer's recipes: those whose skill is an estimate
-- stay out of Can learn now), a profession filter (settings.learnScope, settings.learnProf), and the filter bar under them
-- (FAL-611). Opened over the Crafts list by the bar's "Can learn" button. Read-only: a click on a row peeks at the
-- recipe item (UI.PeekItem); its right-click menu adds Guide me to its source while Polestar can guide (FAL-500).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M = A.Util, A.Query, A.Market

local EMPTY = L["Nothing to learn yet.\nOpen each character's profession windows."]

-- parent: the page frame; anchor: the frame the list sits under.
-- Returns { list, frame, rows (the recipes of the scope and filter: what the chips and the intro count), Refresh() -> help spec,
-- bar line }. The list's own rows put each recipe's item row, r.sub, right after the recipe: { childOf = the recipe row,
-- itemID = the item one craft makes } (UI.CreateList row.childOf); a recipe that makes none has no r.sub.
function UI.CreateCanLearnList(parent, anchor)
  local RS = A.RecipeSources
  local obj = { rows = {}, all = {} }
  local function dash() return S.Color("-", "dim") end
  -- A recipe row's cells for the item row under it: empty, apart from the item column and the item's value under Profit.
  local function ofRecipe(text) return function(r) return not r.childOf and text(r) or "" end end
  local function itemText(r)
    local name = S.ItemName(r.itemName, r.itemID, r.link)
    local made = r.childOf and r.childOf.productQty
    return made and made > 1 and (name .. " " .. S.Color(L["x%s"]:format(made), "dim")) or name
  end
  -- The item's link, for its hover and for linking it: the client's, else built from its name.
  local function linkOf(id, name)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if fn then
      local ok, _, link = pcall(fn, id)
      if ok and type(link) == "string" and link ~= "" then return link end
    end
    return ("%s|Hitem:%d::::::::|h[%s]|h|r"):format(S.QualityColor(id), id, name)
  end
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  frame:Hide()
  obj.frame = frame

  local function allScope() return UI.Settings().learnScope == "all" end
  local function canNow(r) return r.status == "can" and not r.skillEst end
  local function apply()
    if obj.onMessage then obj.onMessage(obj:Apply()) end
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
      local s = UI.Settings()
      for _, r in ipairs(obj.all) do
        if (all or canNow(r)) and obj.Passes(r, s) then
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

  -- The filter bar (FAL-611): Skill at least / at most, Max craft cost (one craft's materials, r.cost), Max recipe price,
  -- Min profit (per craft; 0 = any profit), Pays back at most (crafts), Source, and Clear filters. Saved in settings
  -- (FILTERS). A set filter hides a recipe with no known amount for it. The groups wrap onto more lines in a narrow window.
  local FILTERS = { "learnSkillMin", "learnSkillMax", "learnMaxCost", "learnMaxPrice", "learnMinProfit", "learnPayback", "learnSource" }
  function obj.Passes(r, s)
    if s.learnSkillMin and r.skill < s.learnSkillMin then return false end
    if s.learnSkillMax and r.skill > s.learnSkillMax then return false end
    if s.learnMaxCost and not (r.cost and r.cost <= s.learnMaxCost) then return false end
    if s.learnMaxPrice and not (r.price and r.price <= s.learnMaxPrice) then return false end
    if s.learnMinProfit and not (r.profit and r.profit >= s.learnMinProfit) then return false end
    -- a payback counts the climb only when the climb is priced (RS.AddClimbs): a recipe whose climb is not is no match
    if s.learnPayback and not (r.payback and not r.climbWhy and r.payback <= s.learnPayback) then return false end
    local src = s.learnSource
    if src and not (src == "ah" and r.ah or r.srcKind == src) then return false end
    return true
  end
  local function filtersOn(s)
    for _, k in ipairs(FILTERS) do if s[k] ~= nil then return true end end
    return false
  end
  local filterBar = CreateFrame("Frame", nil, frame)
  filterBar:SetPoint("TOPLEFT", viewBar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  filterBar:SetPoint("TOPRIGHT", viewBar, "BOTTOMRIGHT", 0, -S.Compact("gap"))
  filterBar:SetHeight(26)
  local groups = {}
  local function group(label)
    local g = CreateFrame("Frame", nil, filterBar)
    g.label = label and S.Label(g, label)
    g.parts = {}
    groups[#groups + 1] = g
    return g
  end
  local function hint(box, title, text)
    box.edit:HookScript("OnEnter", function(self)
      local tip = S.Tip(self, "ANCHOR_BOTTOM")
      if not tip then return end
      tip:Title(title, "gold"):Line(text or L["A recipe with no known amount is hidden while this is set."], "white", true):Show()
    end)
    box.edit:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  -- a whole number: empty or 0 = no filter
  local function numberBox(g, key, placeholder)
    local b = S.SearchBox(g, placeholder, function(t)
      local v = tonumber(t)
      v = v and v > 0 and v or nil
      if UI.Settings()[key] == v then return end
      UI.Settings()[key] = v; apply()
    end, 0.4)
    b.edit:SetNumeric(true)
    b.edit:SetMaxLetters(4)
    b.key = key
    g.parts[#g.parts + 1] = b
    return b
  end
  -- an amount (UI.MoneyBox): empty = no filter; 0 counts for Min profit alone (any profit)
  local function moneyBox(g, key)
    local b = UI.MoneyBox(g, L["empty = %s"]:format(L["no limit"]), function(v)
      UI.Settings()[key] = v and (v > 0 or key == "learnMinProfit") and math.min(v, 1e12) or nil
      apply()
    end, true)
    b.key, b.money = key, true
    g.parts[#g.parts + 1] = b
    return b
  end
  local skillG = group(L["Skill"])
  local boxes = { skillMin = numberBox(skillG, "learnSkillMin", L["At least"]), skillMax = numberBox(skillG, "learnSkillMax", L["At most"]) }
  local costG = group(L["Max craft cost"])
  boxes.maxCost = moneyBox(costG, "learnMaxCost")
  local priceG = group(L["Max recipe price"])
  boxes.maxPrice = moneyBox(priceG, "learnMaxPrice")
  local profitG = group(L["Min profit"])
  boxes.minProfit = moneyBox(profitG, "learnMinProfit")
  local paybackG = group(L["Pays back"])
  boxes.payback = numberBox(paybackG, "learnPayback", L["At most"])
  hint(boxes.maxCost, L["Max craft cost"]); hint(boxes.maxPrice, L["Max recipe price"])
  hint(boxes.minProfit, L["Min profit"])
  hint(boxes.payback, L["Pays back"], L["A recipe with no known payback, or whose climb can't be priced, is hidden while this is set."])
  local srcG = group(nil)
  local srcDD = S.Dropdown(srcG, {
    width = 100, fit = true,
    items = function()
      return { { value = false, text = L["Any source"] }, { value = "ah", text = L["AH"] }, { value = "vendor", text = L["Vendor"] },
        { value = "drop", text = L["Drop"] }, { value = "quest", text = L["Quest"] }, { value = "trainer", text = L["Trainer"] } }
    end,
    get = function() return UI.Settings().learnSource or false end,
    set = function(v) UI.Settings().learnSource = v or nil; apply() end,
  })
  srcG.parts[1] = srcDD.frame
  local clearG = group(nil)
  local clearBtn = S.FitWidth(S.Button(clearG, L["Clear filters"], 80, "compact", function()
    local s = UI.Settings()
    for _, b in pairs(boxes) do b.edit:ClearFocus() end -- first: a money box saves what it holds when it loses focus
    for _, k in ipairs(FILTERS) do s[k] = nil end
    apply()
  end), 80)
  clearG.parts[1] = clearBtn
  obj.filterBoxes, obj.sourceButton, obj.clearButton, obj.filterBar = boxes, srcDD.frame, clearBtn, filterBar
  local flow = S.Flow(filterBar, { gap = 14, rowGap = 4, wrap = true })
  local flowItems = {}
  for _, g in ipairs(groups) do flowItems[#flowItems + 1] = { b = g } end
  flow:Set(flowItems)
  local measure = S.Text(filterBar, S.FONT)
  measure:Hide()
  -- Each group's label then its controls in a line; the groups flow over the bar's width, the bar takes their height.
  local function layoutFilters()
    for _, g in ipairs(groups) do
      local x, h = 0, 1
      if g.label then
        g.label:ClearAllPoints()
        g.label:SetPoint("LEFT", g, "LEFT", 0, 0)
        x = math.ceil(g.label:GetUnboundedStringWidth()) + 6
      end
      for _, p in ipairs(g.parts) do
        if p.money then UI.FitMoneyBox(p, 70)
        elseif p.edit then -- a number box: room for its placeholder or 4 digits
          local w = 0
          for _, t in ipairs({ "9999", p.edit.placeholder:GetText() or "" }) do
            measure:SetText(t)
            w = math.max(w, measure:GetUnboundedStringWidth())
          end
          local l, r = p.edit:GetTextInsets()
          p:SetWidth(math.max(40, math.ceil(w) + 16 + (l or 0) + (r or 0) + 2))
        end
        p:ClearAllPoints()
        p:SetPoint("LEFT", g, "LEFT", x, 0)
        x = x + p:GetWidth() + 4
        h = math.max(h, p:GetHeight())
      end
      g:SetSize(math.max(1, x - 4), h)
    end
    filterBar:SetHeight(math.max(1, flow:Fit(filterBar:GetWidth())))
  end
  obj.LayoutFilters = layoutFilters
  frame:HookScript("OnSizeChanged", layoutFilters)
  S.OnTextSize(function()
    layoutFilters()
    if C_Timer and C_Timer.After then C_Timer.After(0, layoutFilters) end -- the font may measure short until it is ready
  end)
  -- The saved filters into the boxes; a box being typed in keeps its text.
  local function fillBoxes(s)
    for _, b in pairs(boxes) do
      local v = s[b.key]
      local text = v and (b.money and U.PlainMoney(v) or tostring(v)) or ""
      if b.money then b.shown = text end
      if not b.edit:HasFocus() and b:GetText() ~= text then b:SetText(text) end
    end
  end

  -- The Climb column is All recipes only, and only at the stock text size. col.drop is not enough: it hides a column
  -- only when the fixed columns outgrow the list, and grown text squeezes the Who cell (flexible) long before that;
  -- the tooltip has the climb.
  local function climbShown() return allScope() and (S.textOffset or 0) <= 0 end

  local cols = {
    { key = "itemName", title = L["Recipe"], weight = 1, firstAsc = true, kind = "item", text = itemText },
    { key = "prof", title = L["Profession"], width = 96, firstAsc = true, drop = 2, text = ofRecipe(function(r) return r.prof end) },
    { key = "skill", title = L["Skill"], width = 44, align = "RIGHT", drop = 1, text = ofRecipe(function(r) return (r.skillEst and "~" or "") .. r.skill end) },
    { key = "who", title = L["Who"], width = 100, firstAsc = true, -- fixed: it grows with the longest "Name 262/300" drawn
      text = ofRecipe(function(r) return r.status == "can" and r.who or S.Color(r.who, "dim") end) },
    { key = "source", title = L["Source"], width = 96, firstAsc = true,
      text = ofRecipe(function(r) return r.classic and not r.ah and S.Color(r.source, "dim") or r.source end) },
    -- the item row has the item's market value per unit here, in the dim colour and with no sign: a profit is per craft
    { key = "profit", title = L["Profit"], width = 80, align = "RIGHT", text = function(r)
      if r.childOf then
        local v = r.childOf.productValue
        return v and S.Color(U.CoinsShort(v), "dim") or dash()
      end
      return r.profit and S.Signed(r.profit) or dash()
    end },
    { key = "climb", title = L["Climb"], width = 44, align = "RIGHT", shown = climbShown,
      text = ofRecipe(function(r) return r.climb and S.Color(U.CoinsCompact(r.climb), "dim") or dash() end) },
    { key = "payback", title = L["Pays back"], width = 76, align = "RIGHT",
      text = ofRecipe(function(r) return r.payback and (r.payback == 1 and L["%s craft"] or L["%s crafts"]):format(r.payback) or dash() end) },
  }
  local list = UI.CreateList(frame, cols, { id = "sniper.canlearn", minFlex = 150, rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false,
    onSort = function() obj:Sort() end,
    onClick = function(r) UI.PeekItem(r.itemID) end,
    menuExtra = function(root, r) if not r.childOf then UI.AddGuideEntry(root, r.itemID) end end,
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      if r.childOf then -- the item row: the item's own tooltip (the list set it from r.link) and what one craft is worth
        local p = r.childOf
        if p.productValue then tip:Line(L["Market value: %s each"]:format(U.Coins(p.productValue, true)), nil, true) end
        if (p.productQty or 1) > 1 then tip:Line(L["One craft makes %d."]:format(p.productQty), "dim", true) end
        return
      end
      tip:Line(r.where .. (r.classic and (" " .. L["(Classic data: not checked in Forever)"]) or ""), nil, true)
      local standing = RS.StandingText(r.rep, nil)
      if standing then tip:Line(standing, not r.rep.best and "dim" or (r.rep.met and "green" or "red"), true) end
      if r.ah then tip:Line(L["On the AH: %s (Auctionator's last price)"]:format(U.Coins(r.ah, true)), nil, true) end
      if r.favorGold then tip:Line(L["%d Favor: about %s at the cheapest crate fill"]:format(r.favor, U.Coins(r.favorGold, true)), nil, true) end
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
          if r.climbFee then tip:Line(L["The climb includes trainer fees: %s"]:format(U.Coins(r.climbFee, true)), "dim", true) end
        elseif r.climbWhy == "no recipes" then
          tip:Line(L["Climb from %d to %s: not priced, no recipe with skill-up colours and prices"]:format(r.climbFrom, to), "dim", true)
        else
          tip:Line(L["Climb from %d to %s: not priced, no recipe gives skill-ups at %d"]:format(r.climbFrom, to, r.climbStuck), "dim", true)
        end
      end
      if r.skillEst then tip:Line(L["The skill is an estimate: the game data has no trainer skill or price."], "dim", true) end
      if r.cost then tip:Line(L["Craft cost: %s"]:format(U.Coins(r.cost, true))) end
      if r.price then tip:Line(L["Recipe costs %s"]:format(U.Coins(r.price, true))) end
      if r.price and r.climb then tip:Line(L["Recipe and climb: %s"]:format(U.Coins(r.price + r.climb, true))) end
      if not r.profit then tip:Line(L["No profit: a price is missing, or it makes no item"], "dim", true) end
    end,
    emptyText = EMPTY })
  list.frame:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -S.Compact("gap"))
  list.frame:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  obj.list = list

  -- The recipes sorted, each followed by its item row: an item row never sorts on its own.
  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    local shown = {}
    for _, r in ipairs(self.rows) do
      shown[#shown + 1] = r
      if r.sub then shown[#shown + 1] = r.sub end
    end
    list:SetRows(shown)
  end

  -- The shown rows' names: asked of the server once per row (only rows in the scope and filter shown, so the 1,600
  -- recipes of All are not all requested when Can learn now is open); a missing one reads "Item <id>" meanwhile. An item
  -- row (r.childOf) has its link once it has the name.
  local function fillName(r)
    if r.named then return end
    local n = M.NameOf(r.itemID)
    if n then
      r.itemName, r.named = n, true
      if r.childOf then r.link = linkOf(r.itemID, n) end
      return
    end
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
    local rows, nNow, nAll = {}, 0, 0
    self.loading = false
    if (all or s.learnPayback) and not self.climbed then
      -- the climbs cost a planner run per profession: only the scope that shows them (or a Pays back filter, which counts
      -- them in the All recipes chip), once per refresh of the rows
      local db = A.DB.Get()
      local src = A.LevelUp.Sources(db)
      src.memo = true
      RS.AddClimbs(db, self.all, src)
      self.climbed = true
    end
    for _, r in ipairs(self.all) do
      if (not prof or r.prof == prof) and obj.Passes(r, s) then
        nAll = nAll + 1
        if canNow(r) then nNow = nNow + 1 end
        if all or canNow(r) then
          fillName(r)
          if r.product then
            r.sub = r.sub or { childOf = r, itemID = r.product }
            fillName(r.sub)
          end
          rows[#rows + 1] = r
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
    local on = filtersOn(s)
    fillBoxes(s)
    srcDD.Update()
    srcDD.frame:SetSelected(s.learnSource ~= nil)
    clearBtn:SetEnabled(on)
    layoutFilters()
    list:Reflow()
    list:SetEmptyText(on and L["Nothing matches the filters"] or prof and L["No %s recipes here."]:format(prof) or EMPTY)
    self:Sort()
    local spec
    if all then
      spec = {
        title = L["All recipes"],
        intro = L["%d recipes none of your characters knows, by profit per craft."]:format(#rows),
        sections = {
          { heading = L["Columns"], rows = {
            { term = L["Who"], text = L["who can learn it now, your best skill and the one it needs, or a new profession."] },
            { term = L["Source"], text = L["AH if the recipe sells there, else vendor, drop, quest or trainer, then the standing needed."] },
            { term = L["Skill ~N"], text = L["a trainer recipe's skill is an estimate."] },
            { term = L["Pays back"], text = L["crafts to earn back the recipe's price."] },
            { term = L["Item under a recipe"], text = L["what one craft makes, with its market value per unit under Profit."] },
            { term = L["Climb"], text = L["skill climb to the recipe's skill: materials minus craft sales, counted in Pays back."] },
            { term = L["Grey"], text = L["original Classic data, until you see the recipe at a vendor."] },
            L["Sale values are net of the %.0f%% AH cut; costs are what you pay."]:format(U.Cut() * 100),
          } },
          { heading = L["Filters"], rows = { L["The bar under the chips filters both lists and is kept between sessions. A recipe whose amount for a set filter is unknown is hidden."] } },
          { heading = L["Clicks"], rows = {
            { key = "right", text = L["open the item menu"] },
          } },
        },
      }
    else
      spec = {
        title = L["Can learn now"],
        intro = L["%d recipes your characters can learn now, by profit per craft."]:format(#rows),
        sections = {
          { heading = L["Columns"], rows = {
            { term = L["Pays back"], text = L["crafts to earn back the recipe's price."] },
            { term = L["Item under a recipe"], text = L["what one craft makes, with its market value per unit under Profit."] },
            { term = L["Grey"], text = L["original Classic data, until you see the recipe at a vendor."] },
            L["Sale values are net of the %.0f%% AH cut; costs are what you pay."]:format(U.Cut() * 100),
          } },
          { heading = L["Filters"], rows = { L["The bar under the chips filters both lists and is kept between sessions. A recipe whose amount for a set filter is unknown is hidden."] } },
          { heading = L["Clicks"], rows = {
            { key = "right", text = L["open the item menu"] },
          } },
        },
      }
    end
    return spec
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
