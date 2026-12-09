-- Crafts > Can learn (AHL-220): recipe items one of your characters does not know yet and has the skill for
-- (Ledger/RecipeSources.lua), with how to learn them (a word in the list, the whole line in the row's tooltip), what
-- one craft makes and after how many crafts the recipe has paid for itself. Opened over the Crafts list by the bar's
-- "Can learn" button. Read-only: a row opens the recipe item in Market.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q, M = A.Util, A.Query, A.Market

local EMPTY = L["Nothing to learn: open each character's profession windows so the Ledger knows their skills and recipes"]

-- parent: the page frame; anchor: the frame the list sits under; onMarket(itemID): open the item in Market.
-- Returns { list, frame, rows, Refresh() -> info text, short }.
function UI.CreateCanLearnList(parent, anchor, onMarket)
  local RS = A.RecipeSources
  local obj = { rows = {} }
  local function dash() return S.Color("-", "dim") end
  local cols = {
    { key = "itemName", title = L["Recipe"], weight = 30, firstAsc = true, kind = "item" },
    { key = "prof", title = L["Profession"], width = 96, firstAsc = true, drop = 2, text = function(r) return r.prof end },
    { key = "skill", title = L["Skill"], width = 44, align = "RIGHT", drop = 1, text = function(r) return tostring(r.skill) end },
    { key = "who", title = L["Can learn"], weight = 16, firstAsc = true, text = function(r) return r.who end },
    { key = "source", title = L["Source"], width = 96, firstAsc = true,
      text = function(r) return r.classic and S.Color(r.source, "dim") or r.source end },
    { key = "profit", title = L["Profit"], width = 80, align = "RIGHT", text = function(r) return r.profit and S.Signed(r.profit) or dash() end },
    { key = "payback", title = L["Pays back"], width = 76, align = "RIGHT",
      text = function(r) return r.payback and (r.payback == 1 and L["%s craft"] or L["%s crafts"]):format(r.payback) or dash() end },
  }
  local list = UI.CreateList(parent, cols, { id = "sniper.canlearn", rowH = S.Compact("rowH"), sortKey = "profit", sortAsc = false,
    onSort = function() obj:Sort() end,
    onItemOpen = function(r) if onMarket then onMarket(r.itemID) end end,
    onClick = function(r) if onMarket then onMarket(r.itemID) end end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(r.where .. (r.classic and (" " .. L["(Classic data: not checked in Forever)"]) or ""), 0.8, 0.8, 0.8, true)
      tip:AddLine(L["%s %d. Can learn: %s"]:format(r.prof, r.skill, RS.Names(r.chars, nil, 99)), 0.8, 0.8, 0.8, true)
      if r.price then tip:AddLine(L["Recipe costs %s"]:format(U.Coins(r.price, true)), 0.8, 0.8, 0.8) end
      if not r.profit then tip:AddLine(L["No profit: a price is missing, or it makes no item"], 0.6, 0.6, 0.6, true) end
      tip:AddLine(L["Click: open it in Market"], 0.5, 0.8, 1)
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

  -- Recipe names the list asked the server for arrive in bursts: one refresh REFRESH_DELAY after the first.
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
    local buy, sell = A.Crafting.Chains(db)
    local rows = RS.CanLearnRows(db, buy, sell, A.History and A.History.HomePrice, nameOf)
    local paying = 0
    for _, r in ipairs(rows) do
      if not r.itemName then r.itemName = L["Item %s"]:format(r.itemID) end
      if r.payback then paying = paying + 1 end
    end
    self.rows = rows
    self:Sort()
    local text = L["%d recipes your characters can learn now, by profit per craft (materials at the current price, the product after the %.0f%% cut). Pays back: crafts until the recipe's price (the AH or its vendor) is made back. Classic data is grey: the source is original Classic's until you see the recipe at a vendor."]:format(
      #rows, U.Cut() * 100)
    return text, L["%d recipes you can learn, %d pay for themselves."]:format(#rows, paying)
  end

  return obj
end
