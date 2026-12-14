-- The Services helper (FAL-284; UI/Helpers.lua hosts it in the Helpers tab and its own window): the tips other players
-- gave for a service tied to a trade, in the range for the picked character (Services.Summary), and the enchants you
-- know with what to charge for them (Services.PriceList), which Post to Trade sends as one message per press.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H = 20
local SIDE_W = 720 -- the least width (at the normal text size) for the two halves side by side

local function money(v) return (v and v > 0) and U.CoinsShort(math.floor(v + 0.5)) or S.Color("-", "dim") end
local function emptyFilters() return { range = true } end

function UI.CreateServicesHelper(parent)
  local Sv = A.Services
  local f = CreateFrame("Frame", nil, parent)
  local obj = { frame = f }
  local gap = 2 * S.Compact("gap")

  -- what counts as a tip and how the price list works: the Helpers tab's (?) shows it
  obj.helpSpec = {
    title = L["Services"],
    intro = L["A tip is the gold a player gave you in a trade tied to a service."],
    sections = {
      { heading = L["What counts as a service"], rows = {
        { term = L["Enchant"], text = L["in the trade window"] },
        { term = L["Portal, summon, Pick Lock"], text = L["cast within a minute of the trade"] },
        { term = L["Conjured food and water"], text = L["handed over in the trade"] },
        L["Trades with your own characters never count."],
      } },
      { heading = L["Price list"], rows = {
        { formula = L["Charge = mats now + your tip"] },
        { term = L["Mats now"], text = L["at today's prices"] },
        { term = L["Your tip"], text = L["leave it empty to use your average tip for that enchant"] },
      } },
    },
    foot = L["Post to Trade sends the ticked enchants: one message per press."],
  }

  -- three tiles in a row, or two and one when a row of three cannot show them whole (a narrow window, large text);
  -- the tiles of a row share its width, so a short last row has no gap
  local tileBox = CreateFrame("Frame", nil, f)
  tileBox:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  tileBox:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  tileBox:SetHeight(S.KpiHeight("dense"))
  local tiles = {}
  for i = 1, 3 do tiles[i] = S.Kpi(tileBox); tiles[i]:SetStyle("dense") end
  local function placeTiles()
    local w = tileBox:GetWidth()
    if not w or w <= 0 then return end
    local need = 0
    for _, t in ipairs(tiles) do need = math.max(need, t:MinWidth()) end
    local per = (3 * need + 2 * gap <= w) and 3 or 2
    local th = S.KpiHeight("dense")
    for i, t in ipairs(tiles) do
      local r, c = math.floor((i - 1) / per), (i - 1) % per
      local n = math.min(per, #tiles - r * per) -- tiles in this row
      local tw = math.floor((w - (n - 1) * gap) / n)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", tileBox, "TOPLEFT", c * (tw + gap), -r * (th + gap))
      t:SetSize(c == n - 1 and w - c * (tw + gap) or tw, th)
    end
    local rows = math.ceil(#tiles / per)
    tileBox:SetHeight(rows * th + (rows - 1) * gap)
  end
  tileBox:SetScript("OnSizeChanged", placeTiles)
  tileBox.Relayout = placeTiles -- tile:Set asks its parent for room for the new text
  obj.tiles = tiles

  -- tips on the left, the enchant price list on the right, or one over the other when too narrow for both
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", tileBox, "BOTTOMLEFT", 0, -gap)
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), CreateFrame("Frame", nil, body)
  local services, feed
  local function placeLists()
    local w, h = body:GetWidth(), body:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local _, size = S.Fonts.base:GetFont()
    size = size or 12
    local scale = size / math.max(1, size - (S.textOffset or 0)) -- the lists' columns grow with the text
    left:ClearAllPoints(); right:ClearAllPoints()
    left:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    -- too narrow for both halves: one over the other, and the Service list gives its room to the feed
    local side = w >= SIDE_W * scale
    if side then
      local lw = math.floor((w - gap) * 0.5)
      left:SetSize(lw, h); right:SetSize(w - lw - gap, h)
    elseif h >= 220 * scale then
      local lh = math.floor((h - gap) * 0.35)
      left:SetSize(w, lh); right:SetSize(w, h - lh - gap)
    else -- too short for a feed as well: the price list alone, the tiles still sum the tips
      right:SetSize(w, h)
    end
    left:SetShown(side or h >= 220 * scale)
    if services then
      services.frame:SetShown(side)
      services.frame:SetHeight(math.floor((h - gap) * 0.4))
      feed.frame:ClearAllPoints()
      if side then feed.frame:SetPoint("TOPLEFT", services.frame, "BOTTOMLEFT", 0, -gap)
      else feed.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0) end
      feed.frame:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
    end
  end
  body:SetScript("OnSizeChanged", placeLists)

  local function sortList(list)
    A.Query.Sort(list.rows or {}, list.sortKey, list.sortAsc)
    list:SetRows(list.rows or {})
  end
  local function opts(id, sortKey, empty, asc)
    local o = { id = id, rowH = ROW_H, sortKey = sortKey, sortAsc = asc or false, emptyText = empty }
    o.onSort = function() sortList(o.list) end
    return o
  end

  local so = opts("helpers.services.kinds", "tips", L["No tips in this range."])
  so.emptyHint = function() return UI.FilterHint(emptyFilters()) end
  so.emptyAction = UI.ShowAllAction(emptyFilters)
  services = UI.CreateList(left, {
    { key = "label", title = L["Service"], weight = 40, firstAsc = true, text = function(d) return d.label end },
    { key = "times", title = L["Times"], width = 46, align = "RIGHT", text = function(d) return tostring(d.times) end },
    { key = "tips", title = L["Tips earned"], width = 66, align = "RIGHT", text = function(d) return money(d.tips) end },
  }, so)
  so.list = services
  services.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  services.frame:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)

  local fo = opts("helpers.services.feed", "t", L["No tips in this range."])
  feed = UI.CreateList(left, {
    { key = "t", title = L["When"], width = 56, drop = 1, text = function(d) return U.Ago(time() - d.t) end },
    { key = "from", title = L["From"], weight = 25, firstAsc = true, text = function(d) return d.from end },
    { key = "what", title = L["For"], weight = 35, firstAsc = true, text = function(d) return d.what end },
    { key = "tip", title = L["Tip"], width = 60, align = "RIGHT", text = function(d) return money(d.tip) end },
  }, fo)
  fo.list = feed

  local post = S.FitWidth(S.Button(right, L["Post to Trade"], 110, "compact", function()
    Sv.PostToTrade(Sv.PostText(obj.priceRows or {}, Sv.Ticked()))
  end), 110)
  post:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  post:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_TOPLEFT")
    if not tip then return end
    tip:Title(L["Post to Trade"])
    local text, why = Sv.PostText(obj.priceRows or {}, Sv.Ticked())
    tip:Line(text or why, nil, true)
    tip:Line(L["One message per press."], "dim", true)
    tip:Show()
  end)
  post:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  obj.postButton = post

  local po = opts("helpers.services.enchants", "name", L["No enchants known yet: open your Enchanting window once."], true)
  local enchants = UI.CreateList(right, {
    { key = "post", title = "", width = 30, minWidth = 30, kind = "button", nosort = true,
      label = function(d) return Sv.Ticked()[d.spellID] and "[x]" or "[ ]" end,
      click = function(d) Sv.SetTicked(d.spellID, not Sv.Ticked()[d.spellID]); sortList(obj.enchants) end },
    { key = "name", title = L["Enchant"], weight = 40, firstAsc = true, text = function(d) return d.name end },
    { key = "mats", title = L["Mats now"], width = 66, align = "RIGHT", drop = 1, text = function(d) return money(d.mats) end },
    { key = "tip", title = L["Your tip"], width = 100, nosort = true, kind = "edit", placeholder = L["gold"],
      value = function(d) return d.tip and U.PlainMoney(d.tip) or "" end,
      commit = function(d, text) Sv.SetTip(d.spellID, A.Cost.ParseMoney(text)); obj:Refresh() end },
    { key = "charge", title = L["Charge"], width = 70, align = "RIGHT", text = function(d) return money(d.charge) end },
  }, po)
  po.list = enchants
  enchants.frame:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  enchants.frame:SetPoint("BOTTOMRIGHT", post, "TOPRIGHT", 0, gap)
  enchants.frame:SetPoint("LEFT", right, "LEFT", 0, 0)
  obj.services, obj.feed, obj.enchants = services, feed, enchants

  function obj:Layout()
    placeTiles()
    placeLists()
  end

  function obj:Refresh()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local s = Sv.Summary(db, UI.Range(), UI.state.char, now)
    self.summary = s
    tiles[1]:Set(L["Tips earned"], money(s.tips), L["%d services"]:format(s.services))
    tiles[2]:Set(L["Average tip"], money(s.avg), L["per service"])
    tiles[3]:Set(L["Best customer"], s.best and s.best.name or S.Color("-", "dim"), s.best and U.CoinsShort(s.best.tips) or "")
    local srows, frows = {}, {}
    for key, b in pairs(s.byService) do
      srows[#srows + 1] = { id = key, label = b.label, times = b.times, tips = b.tips, avg = b.tips / b.times }
    end
    for i, e in ipairs(s.feed) do frows[i] = { id = i, t = e.t, from = e.from, what = e["for"], tip = e.tip } end
    services.rows, feed.rows = srows, frows
    local priceOf = A.Crafting.Chains(db)
    local prows = Sv.PriceList(db, UI.state.char, priceOf, now)
    for _, r in ipairs(prows) do r.id = r.spellID end
    self.priceRows = prows
    enchants.rows = prows
    sortList(services); sortList(feed); sortList(enchants)
  end

  obj:Layout()
  return obj
end

UI.Helpers.Register({ key = "services", label = L["Services"],
  make = function(parent) return UI.CreateServicesHelper(parent) end,
  on = function() return true end })
