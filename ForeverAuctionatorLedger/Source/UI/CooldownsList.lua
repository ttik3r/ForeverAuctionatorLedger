-- Crafts > Transmutes (FAL-442, FAL-615, FAL-624): the profession cooldown crafts (transmutes, Mooncloth), opened over the Crafts
-- list by the bar's "Transmutes" button, in two views (settings.transmutesView, chips on top of the list):
--   All (the default): every cooldown recipe of the recipe data, any profession, once: who knows it (or Not learned),
--     its length, what one craft earns after the AH cut and per day, and for one nobody knows the recipe's price and the
--     days it takes to pay back. Under each recipe, the item it makes and that item's price each.
--   My timers: one row per cooldown of each of your characters (recipes that share one are one row), ready ones first,
--     then the soonest.
-- From Ledger/Cooldowns.lua (CD.Rows). Read-only: a click peeks at an item (UI.PeekItem): an item row's or a timer's
-- product, a recipe row's recipe item (its product when it has none).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M, CD = A.Util, A.Query, A.Market, A.Cooldowns

local EMPTY = L["No profession cooldowns recorded yet.\nOpen each character's profession windows."]

-- parent: the page frame; anchor: the frame the list sits under; a click peeks at the item (UI.PeekItem).
-- Returns { list (the shown view's), lists = { all, timers }, frame, rows (the shown view's), Refresh() -> help spec,
-- SetView(view), View() }. All's rows stand for CD.Rows' recipes (their fields read through) with the recipe item as
-- itemID (without one: the product, with no icon); each puts its item row, r.sub = { childOf = the recipe row, itemID
-- = the product }, right after it (UI.CreateList row.childOf).
function UI.CreateCooldownsList(parent, anchor)
  local obj = { rows = {}, all = {}, timers = {}, lists = {} }
  local function dash() return S.Color("-", "dim") end
  local function every(r) return r.len and ((r.est and "~" or "") .. CD.Left(r.len)) or dash() end
  local function profit(r) return r.profit and S.Signed(r.profit) or dash() end
  local function perDay(r) return r.perDay and ((r.est and "~" or "") .. S.Signed(r.perDay)) or dash() end
  local function payback(r)
    return r.payback and (r.payback == 1 and L["%s day"] or L["%s days"]):format(r.payback) or dash()
  end
  -- All's cells for the item row under a recipe: empty, apart from the item and its price each under Profit.
  local function ofRecipe(text) return function(r) return not r.childOf and text(r) or "" end end
  local function recipeText(r)
    if not r.childOf then return r.recipeItemID and S.ItemName(r.name, r.recipeItemID) or r.name end
    local name, made = S.ItemName(r.itemName, r.itemID, r.link), r.childOf.units
    return made and made > 1 and (name .. " " .. S.Color(L["x%s"]:format(made), "dim")) or name
  end
  local allCols = {
    { key = "name", title = L["Recipe"], weight = 26, firstAsc = true, kind = "item", text = recipeText },
    { key = "who", title = L["Known by"], weight = 14, firstAsc = true, text = ofRecipe(function(r)
      return r.kind == "known" and r.who or S.Color(L["Not learned"], "dim") end),
      short = ofRecipe(function(r) return r.kind == "known" and r.whoShort or S.Color(L["Not learned"], "dim") end) },
    { key = "len", title = L["Every"], width = 60, drop = 2, text = ofRecipe(every) },
    { key = "profit", title = L["Profit"], width = 80, align = "RIGHT", drop = 1, text = function(r)
      if not r.childOf then return profit(r) end
      local v = r.childOf.value
      return v and S.Color(U.CoinsShort(v), "dim") or dash()
    end },
    { key = "perDay", title = L["Per day"], width = 80, align = "RIGHT", text = ofRecipe(perDay) },
    { key = "price", title = L["Price"], width = 76, align = "RIGHT", drop = 3, text = ofRecipe(function(r)
      return r.price and U.CoinsShort(r.price) or dash() end) },
    { key = "payback", title = L["Pays back"], width = 76, align = "RIGHT", text = ofRecipe(payback) },
  }
  local timerCols = {
    { key = "who", title = L["Character"], weight = 14, firstAsc = true, text = function(r) return r.who end },
    { key = "name", title = L["Recipe"], weight = 26, firstAsc = true, text = function(r) return r.name end },
    { key = "readyAt", title = L["Ready"], width = 76, firstAsc = true, text = function(r)
      return r.ready and S.Color(L["Ready"], "green") or CD.Left(r.readyAt - obj.now) end },
    { key = "len", title = L["Every"], width = 60, drop = 1, text = every },
    { key = "perDay", title = L["Per day"], width = 80, align = "RIGHT", text = perDay },
  }
  local function tooltip(r, tip)
    tip = S.TipOn(tip)
    if r.childOf then -- the item row: the item's own tooltip (the list set it from r.link) and its price
      local p = r.childOf
      tip:Line(" ")
      if p.value then tip:Line(L["Market value: %s each"]:format(U.Coins(p.value, true)), nil, true) end
      if (p.units or 1) > 1 then tip:Line(L["One craft makes %d."]:format(p.units), "dim", true) end
      return
    end
    tip:Line(r.name, "white")
    if r.char then tip:Line(r.char) end
    if r.chars and #r.chars > 0 then tip:Line(L["Known by"] .. ": " .. A.RecipeSources.Names(r.chars, nil, 99), nil, true) end
    if r.others and r.others > 0 then tip:Line(L["Recipes sharing this cooldown: %d (the best is shown)"]:format(r.others + 1), nil, true) end
    if r.len then
      tip:Line(L["Cooldown: %s"]:format(CD.Left(r.len)) .. (r.est and (" " .. L["(a guess from the time left when first seen)"]) or ""), nil, true)
    end
    if r.cost and r.net then
      tip:Line(L["Materials %s, the product sells for %s"]:format(U.Coins(r.cost, true), U.Coins(r.net, true)), nil, true)
    end
    if r.kind == "unlearned" then
      tip:Line(r.where .. (r.classic and (" " .. L["(Classic data: not checked in Forever)"]) or ""), nil, true)
      if r.price then tip:Line(L["Recipe costs %s"]:format(U.Coins(r.price, true))) end
      if r.favorGold then tip:Line(L["%d Favor: about %s at the cheapest crate fill"]:format(r.favor, U.Coins(r.favorGold, true)), nil, true) end
      if r.sibling then tip:Line(L["Shares its cooldown with %s, so only the gain over it counts"]:format(r.sibling), nil, true) end
      if r.payback then
        tip:Good(L["Pays for itself after %s days of cooldown profit, then every cooldown is profit"]:format(r.payback), true)
      end
    end
    if not r.profit then tip:Line(r.reason or L["No profit: a price is missing, or it makes no item"], "dim", true) end
  end
  local box = CreateFrame("Frame", nil, parent)
  box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  box:Hide()
  obj.frame = box
  local function peek(r) if r.itemID then UI.PeekItem(r.itemID) end end
  obj.lists.all = UI.CreateList(box, allCols, { id = "sniper.cooldowns.all", rowH = S.Compact("rowH"), sortKey = "perDay",
    sortAsc = false, onSort = function() obj:Sort() end, onClick = peek, onTooltip = tooltip, emptyText = EMPTY })
  obj.lists.timers = UI.CreateList(box, timerCols, { id = "sniper.cooldowns", rowH = S.Compact("rowH"), sortKey = "readyAt",
    sortAsc = true, onSort = function() obj:Sort() end, onClick = peek, onTooltip = tooltip, emptyText = EMPTY })

  function obj:View() return UI.Settings().transmutesView == "timers" and "timers" or "all" end

  local chips = {}
  local function showView()
    local v = obj:View()
    chips.all:SetSelected(v == "all")
    chips.timers:SetSelected(v == "timers")
    local h = chips.all:GetHeight()
    for key, l in pairs(obj.lists) do
      l.frame:ClearAllPoints()
      l.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(h + 6))
      l.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
      l.frame:SetShown(key == v)
    end
    obj.list = obj.lists[v]
    obj.rows = v == "timers" and obj.timers or obj.all
  end
  chips.all = S.FitWidth(S.Button(box, L["All"], 80, "compact", function() obj:SetView("all") end), 80)
  chips.timers = S.FitWidth(S.Button(box, L["My timers"], 80, "compact", function() obj:SetView("timers") end), 80)
  chips.all:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  chips.timers:SetPoint("LEFT", chips.all, "RIGHT", 6, 0)
  obj.chips = chips
  obj.list = obj.lists.all
  box:SetScript("OnShow", showView)

  -- view: "all" or "timers". Refreshes the list and tells the page the new (?) text.
  function obj:SetView(view)
    UI.Settings().transmutesView = view == "timers" and "timers" or nil
    showView()
    if self.onMessage then self.onMessage(self:Refresh()) end
  end

  -- The rows sorted, each followed by its item row: an item row never sorts on its own.
  function obj:Sort()
    local l = self.list
    Q.Sort(self.rows, l.sortKey, l.sortAsc)
    local shown = {}
    for _, r in ipairs(self.rows) do
      shown[#shown + 1] = r
      if r.sub then shown[#shown + 1] = r.sub end
    end
    l:SetRows(shown)
  end

  local function nameOf(id)
    local n = M.NameOf(id)
    if not n then M.RequestName(id); obj.loading = true end
    return n
  end

  -- Recipe item names the list asked the server for arrive in bursts: one refresh REFRESH_DELAY after the first.
  obj.REFRESH_DELAY = 0.5
  local pending = false
  local function onItemData()
    if pending or not obj.loading or not obj.frame:IsVisible() then return end
    pending = true
    local function go()
      pending = false
      if obj.frame:IsVisible() then
        if obj.onMessage then obj.onMessage(obj:Refresh()) end
      end
    end
    if C_Timer and C_Timer.After then C_Timer.After(obj.REFRESH_DELAY, go) else go() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemData)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemData)

  function obj:Refresh()
    local db = A.DB.Get()
    self.loading = false
    self.now = time()
    local buy, sell = A.Crafting.Chains(db)
    local recipes = A.Modules.On("recipes")
    local rows, all = CD.Rows(db, self.now, buy, sell, A.History and A.History.HomePrice, nameOf, recipes,
      recipes and A.RecipeSources.FavorRate(db) or nil)
    local chars, seen = {}, {}
    local function add(c) if not seen[c] then seen[c] = true; chars[#chars + 1] = c end end
    for _, r in ipairs(rows) do if r.char then add(r.char) end end
    for _, r in ipairs(all) do for _, c in ipairs(r.chars or {}) do add(c) end end
    local timers = {}
    for _, r in ipairs(rows) do
      if r.kind == "known" then
        r.who = A.Inventory.ShortName(r.char, chars)
        timers[#timers + 1] = r
      end
    end
    local shownAll = {}
    for _, r in ipairs(all) do
      if r.chars then r.who, r.whoShort = A.RecipeSources.FirstNames(r.chars, chars, 2), A.RecipeSources.FirstNames(r.chars, chars, 1) end
      local w = setmetatable({ itemID = r.recipeItemID or r.itemID, noIcon = not r.recipeItemID or nil }, { __index = r })
      if r.itemID then
        local n = nameOf(r.itemID)
        w.sub = { childOf = w, itemID = r.itemID, itemName = n or L["Item %s"]:format(r.itemID), link = n and UI.ItemLink(r.itemID, n) }
      end
      shownAll[#shownAll + 1] = w
    end
    self.timers, self.all = timers, shownAll
    showView()
    local v = self:View()
    self:Sort()
    local ready = 0
    for _, r in ipairs(timers) do if r.ready then ready = ready + 1 end end
    local spec = {
      title = L["Transmutes"],
      intro = v == "timers" and L["%d timers on your characters, %d ready."]:format(#timers, ready)
        or L["%d cooldown recipes, by profit per day."]:format(#all),
      sections = {
        { heading = L["How it is ranked"], rows = {
          { term = L["Per day"], text = L["what one craft earns over the cooldown's length; ~ is a guess at the length."] },
          { term = L["Pays back"], text = L["days of cooldown profit to earn back a recipe none of your characters has learned."] },
          L["Sale values are net of the %.0f%% AH cut; costs are what you pay."]:format(U.Cut() * 100),
        } },
        { heading = L["Clicks"], rows = {
          { key = "right", text = L["open the item menu"] },
        } },
      },
    }
    return spec
  end

  return obj
end
