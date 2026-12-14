-- Crafts > Cooldowns (FAL-442): every profession cooldown your characters know (transmutes, Mooncloth), when it is ready,
-- what one craft earns after the AH cut and what that is per day of the cooldown, and the cooldown recipes none of your
-- characters has learned with the days their price takes to pay back (Ledger/Cooldowns.lua). Opened over the Crafts list by
-- the bar's "Cooldowns" button. Read-only: a row opens the product in Market.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M, CD = A.Util, A.Query, A.Market, A.Cooldowns

local EMPTY = L["No profession cooldowns recorded yet.\nOpen each character's profession windows."]

-- parent: the page frame; anchor: the frame the list sits under; a click peeks at the item (UI.PeekItem).
-- Returns { list, frame, rows, Refresh() -> help spec, bar line }.
function UI.CreateCooldownsList(parent, anchor)
  local obj = { rows = {} }
  local function dash() return S.Color("-", "dim") end
  local cols = {
    { key = "who", title = L["Character"], weight = 14, firstAsc = true, text = function(r)
      return r.kind == "known" and r.who or S.Color(L["Not learned"], "dim") end },
    { key = "name", title = L["Recipe"], weight = 26, firstAsc = true, text = function(r) return r.name end },
    { key = "readyAt", title = L["Ready"], width = 76, firstAsc = true, text = function(r)
      if r.kind ~= "known" then return dash() end
      return r.ready and S.Color(L["Ready"], "green") or CD.Left(r.readyAt - obj.now) end },
    { key = "len", title = L["Every"], width = 60, drop = 2, text = function(r)
      return r.len and ((r.est and "~" or "") .. CD.Left(r.len)) or dash() end },
    { key = "profit", title = L["Profit"], width = 80, align = "RIGHT", drop = 1, text = function(r)
      return r.profit and S.Signed(r.profit) or dash() end },
    { key = "perDay", title = L["Per day"], width = 80, align = "RIGHT", text = function(r)
      return r.perDay and ((r.est and "~" or "") .. S.Signed(r.perDay)) or dash() end },
    { key = "payback", title = L["Pays back"], width = 76, align = "RIGHT", text = function(r)
      return r.payback and (r.payback == 1 and L["%s day"] or L["%s days"]):format(r.payback) or dash() end },
  }
  local list = UI.CreateList(parent, cols, { id = "sniper.cooldowns", rowH = S.Compact("rowH"), sortKey = "perDay", sortAsc = false,
    onSort = function() obj:Sort() end,
    onClick = function(r) if r.itemID then UI.PeekItem(r.itemID) end end,
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(r.name, "white")
      if r.kind == "known" then tip:Line(r.char) end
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
        if r.favorGold then tip:Line(L["%d Merchant's Favor: about %s at the cheapest crate fill"]:format(r.favor, U.Coins(r.favorGold, true)), nil, true) end
        if r.sibling then tip:Line(L["Shares its cooldown with %s, so only the gain over it counts"]:format(r.sibling), nil, true) end
        if r.payback then
          tip:Good(L["Pays for itself after %s days of cooldown profit, then every cooldown is profit"]:format(r.payback), true)
        end
      end
      if not r.profit then tip:Line(r.reason or L["No profit: a price is missing, or it makes no item"], "dim", true) end
    end,
    emptyText = EMPTY })
  list.frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  list.frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  list.frame:Hide()
  obj.list, obj.frame = list, list.frame

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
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
        local text, short = obj:Refresh()
        if obj.onMessage then obj.onMessage(text, short) end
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
    local rows = CD.Rows(db, self.now, buy, sell, A.History and A.History.HomePrice, nameOf, recipes,
      recipes and A.RecipeSources.FavorRate(db) or nil)
    local chars, seen = {}, {}
    for _, r in ipairs(rows) do
      if r.char and not seen[r.char] then seen[r.char] = true; chars[#chars + 1] = r.char end
    end
    local ready, known = 0, 0
    for _, r in ipairs(rows) do
      if r.kind == "known" then
        known = known + 1
        r.who = A.Inventory.ShortName(r.char, chars)
        if r.ready then ready = ready + 1 end
      end
    end
    self.rows = rows
    self:Sort()
    local spec = {
      title = L["Cooldowns"],
      intro = L["%d profession cooldowns, by profit per day."]:format(known),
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
    return spec, L["%d cooldowns, %d ready."]:format(known, ready)
  end

  return obj
end
