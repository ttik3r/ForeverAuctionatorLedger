-- The Disenchanting helper (FAL-490; UI/Helpers.lua hosts it in the Helpers tab and its own window): what you
-- disenchanted in the range for the picked character, from Destroy.History. Four tiles (Disenchanted, Materials got,
-- Worth now, Average), then the items disenchanted and the materials they gave, side by side. Values are at the
-- faction AH after the cut: Materials got at the prices when you got them, Worth now at today's.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H = 20
local SIDE_W = 560 -- the least width (at the normal text size) for the two lists side by side
local EMPTY = L["No disenchants in this range."]

local function money(v) return (v and v > 0) and U.CoinsShort(math.floor(v + 0.5)) or S.Color("-", "dim") end
local function nameOf(id) return A.Market.NameOf(id) or L["Item %s"]:format(id) end
local function linkOf(id)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local ok, _, link = false, nil, nil
  if get then ok, _, link = pcall(get, id) end
  return ok and type(link) == "string" and link or ("item:" .. id)
end
local function emptyFilters() return { range = true, noAH = true } end

function UI.CreateDisenchantingHelper(parent)
  local f = CreateFrame("Frame", nil, parent)
  local obj = { frame = f }
  local gap = 2 * S.Compact("gap")

  -- (?): what the numbers are
  local help = S.FitWidth(S.Button(f, "(?)", 26, "compact", function() end), 26)
  help:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  help:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if not tip then return end
    tip:Title(L["Disenchanting"])
    tip:Line(L["What you disenchanted in the range, for the character picked in Filters. Values are at your faction's Auction House after the cut: Materials got at the prices when you got them, Worth now at today's."], nil, true)
    tip:Line(L["Disenchants are kept for a year."], "dim", true)
    tip:Show()
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  obj.helpButton = help

  -- four tiles in a row, or two rows of two when a row of four cannot show them whole (a narrow window, large text)
  local tileBox = CreateFrame("Frame", nil, f)
  tileBox:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  tileBox:SetPoint("RIGHT", help, "LEFT", -gap, 0)
  tileBox:SetHeight(S.KpiHeight("dense"))
  local tiles = {}
  for i = 1, 4 do tiles[i] = S.Kpi(tileBox); tiles[i]:SetStyle("dense") end
  local function placeTiles()
    local w = tileBox:GetWidth()
    if not w or w <= 0 then return end
    local need = 0
    for _, t in ipairs(tiles) do need = math.max(need, t:MinWidth()) end
    local per = (4 * need + 3 * gap <= w) and 4 or 2
    local th, tw = S.KpiHeight("dense"), math.floor((w - (per - 1) * gap) / per)
    for i, t in ipairs(tiles) do
      local r, c = math.floor((i - 1) / per), (i - 1) % per
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", tileBox, "TOPLEFT", c * (tw + gap), -r * (th + gap))
      t:SetSize(c == per - 1 and w - c * (tw + gap) or tw, th)
    end
    local rows = 4 / per
    tileBox:SetHeight(rows * th + (rows - 1) * gap)
  end
  tileBox:SetScript("OnSizeChanged", placeTiles)
  tileBox.Relayout = placeTiles -- tile:Set asks its parent for room for the new text
  obj.tiles = tiles
  local function tileTip(t, fill)
    t:EnableMouse(true)
    t:SetScript("OnEnter", function(self)
      local tip = S.Tip(self, "ANCHOR_BOTTOM")
      if tip then fill(tip); tip:Show() end
    end)
    t:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  tileTip(tiles[2], function(tip)
    tip:Title(L["Materials got"])
    tip:Line(L["What the materials were worth when you got them, after the cut."], nil, true)
    local n = obj.hist and obj.hist.oldPriced or 0
    if n > 0 then tip:Warn(L["%d disenchants from before this was recorded are valued at today's prices."]:format(n), true) end
  end)
  tileTip(tiles[3], function(tip)
    tip:Title(L["Worth now"])
    tip:Line(L["What the same materials are worth today, after the cut: green above what they were worth then, red below."], nil, true)
  end)

  -- the two lists side by side, or one over the other when the helper is too narrow for both
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", tileBox, "BOTTOMLEFT", 0, -gap)
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), CreateFrame("Frame", nil, body)
  local function placeLists()
    local w, h = body:GetWidth(), body:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local _, size = S.Fonts.base:GetFont()
    size = size or 12
    local scale = size / math.max(1, size - (S.textOffset or 0)) -- the lists' columns grow with the text
    left:ClearAllPoints(); right:ClearAllPoints()
    left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    if w >= SIDE_W * scale then
      local lw = math.floor((w - gap) * 0.55)
      left:SetSize(lw, h)
      right:SetSize(w - lw - gap, h)
    else
      local lh = math.floor((h - gap) * 0.55)
      left:SetSize(w, lh)
      right:SetSize(w, h - lh - gap)
    end
  end
  body:SetScript("OnSizeChanged", placeLists)

  local function listOpts(id, sortKey, onSort)
    return { id = id, rowH = ROW_H, sortKey = sortKey, sortAsc = false, onSort = onSort, onClick = UI.PeekRow,
      emptyText = EMPTY, emptyHint = function() return UI.FilterHint(emptyFilters()) end,
      emptyAction = UI.ShowAllAction(emptyFilters) }
  end
  local items, mats
  items = UI.CreateList(left, {
    { key = "itemName", title = L["Item disenchanted"], weight = 40, kind = "item", firstAsc = true },
    { key = "times", title = L["Times"], width = 46, align = "RIGHT", text = function(d) return tostring(d.times) end },
    { key = "got", title = L["Got"], width = 66, align = "RIGHT", text = function(d) return money(d.got) end },
    { key = "each", title = L["Each"], width = 60, align = "RIGHT", drop = 1, text = function(d) return money(d.each) end },
  }, listOpts("helpers.de.items", "got", function() obj:Sort(items) end))
  items.frame:SetAllPoints(left)
  mats = UI.CreateList(right, {
    { key = "itemName", title = L["Material"], weight = 40, kind = "item", firstAsc = true },
    { key = "qty", title = L["Got"], width = 46, align = "RIGHT", text = function(d) return tostring(d.qty) end },
    { key = "now", title = L["Worth now"], width = 70, align = "RIGHT", text = function(d) return money(d.now) end },
  }, listOpts("helpers.de.mats", "now", function() obj:Sort(mats) end))
  mats.frame:SetAllPoints(right)
  obj.items, obj.mats = items, mats

  function obj:Sort(list)
    A.Query.Sort(list.rows or {}, list.sortKey, list.sortAsc)
    list:SetRows(list.rows or {})
  end

  function obj:Layout()
    placeTiles()
    placeLists()
  end
  S.OnTextSize(function() obj:Layout() end) -- the tiles' height and the lists' room follow the text size

  function obj:Refresh()
    if not A.DB.ready then return end
    local now = time()
    local H = A.Destroy.History(A.DB.Get(), A.Market.StartT(UI.Range(), now), UI.state.char, now)
    self.hist = H
    -- a sub line that does not fit its tile is left out (Set's last argument): the tooltips of Materials got and Worth now say what theirs do
    tiles[1]:Set(L["Disenchanted"], tostring(H.n), L["items"], nil, "")
    tiles[2]:Set(L["Materials got"], money(H.got), L["when you got them"], nil, "")
    local tone = (H.n > 0 and H.now > H.got and "green") or (H.n > 0 and H.now < H.got and "red") or nil
    tiles[3]:Set(L["Worth now"], tone and S.Color(money(H.now), tone) or money(H.now), L["at today's prices"], tone, "")
    tiles[4]:Set(L["Average"], money(H.n > 0 and H.got / H.n or nil), L["per item"], nil, "")
    local irows, mrows = {}, {}
    for id, it in pairs(H.items) do
      irows[#irows + 1] = { id = id, itemID = id, itemName = nameOf(id), link = linkOf(id), times = it.times, got = it.got,
        each = it.got / it.times }
    end
    for id, m in pairs(H.mats) do
      mrows[#mrows + 1] = { id = id, itemID = id, itemName = nameOf(id), link = linkOf(id), qty = m.qty, now = m.now }
    end
    items.rows, mats.rows = irows, mrows
    self:Sort(items)
    self:Sort(mats)
  end

  obj:Layout()
  return obj
end
