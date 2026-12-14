-- The Services helper (FAL-284; UI/Helpers.lua hosts it in the Helpers tab and its own window): the tips other players
-- gave for a service tied to a trade, in the range for the picked character (Services.Summary), and the enchants you
-- know with what to charge for them (Services.PriceList), which Post to Trade sends as one message per press.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H = 20

local function money(v) return (v and v > 0) and U.CoinsShort(math.floor(v + 0.5)) or S.Color("-", "dim") end
local function emptyFilters() return { range = true } end

function UI.CreateServicesHelper(parent)
  local Sv = A.Services
  local f = CreateFrame("Frame", nil, parent)
  local obj = { frame = f }
  local gap = 2 * S.Compact("gap")

  local help = S.FitWidth(S.Button(f, "(?)", 26, "compact", function() end), 26)
  help:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  help:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if not tip then return end
    tip:Title(L["Services"])
    tip:Line(L["A tip is the gold a player gave you in a trade tied to a service: an enchant in the trade window, or a portal, summon or Pick Lock you cast within a minute of the trade, or conjured food and water you handed over. Trades with your own characters never count."], nil, true)
    tip:Line(L["Post to Trade sends one message to the Trade channel per press, with the ticked enchants and their charge."], "dim", true)
    tip:Show()
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  obj.helpButton = help

  local kpiRow, tiles = UI.KpiRow(f, { 1, 1, 1, 1 }, gap)
  for _, t in ipairs(tiles) do t:SetStyle("dense") end
  kpiRow:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  kpiRow:SetPoint("TOPRIGHT", help, "TOPLEFT", -gap, 0)
  obj.tiles = tiles

  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -gap)
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), CreateFrame("Frame", nil, body)
  S.SplitH(body, { left, right }, { 50, 50 }, gap)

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
  local services = UI.CreateList(left, {
    { key = "label", title = L["Service"], weight = 40, firstAsc = true, text = function(d) return d.label end },
    { key = "times", title = L["Times"], width = 46, align = "RIGHT", text = function(d) return tostring(d.times) end },
    { key = "tips", title = L["Tips"], width = 66, align = "RIGHT", text = function(d) return money(d.tips) end },
    { key = "avg", title = L["Average"], width = 66, align = "RIGHT", drop = 1, text = function(d) return money(d.avg) end },
  }, so)
  so.list = services
  services.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  services.frame:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)

  local fo = opts("helpers.services.feed", "t", L["No tips in this range."])
  local feed = UI.CreateList(left, {
    { key = "t", title = L["When"], width = 70, text = function(d) return U.Ago(time() - d.t) end },
    { key = "from", title = L["From"], weight = 30, firstAsc = true, text = function(d) return d.from end },
    { key = "what", title = L["For"], weight = 30, firstAsc = true, text = function(d) return d.what end },
    { key = "tip", title = L["Tip"], width = 66, align = "RIGHT", text = function(d) return money(d.tip) end },
  }, fo)
  fo.list = feed
  feed.frame:SetPoint("TOPLEFT", services.frame, "BOTTOMLEFT", 0, -gap)
  feed.frame:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)

  local post = S.FitWidth(S.Button(right, L["Post to Trade"], 110, "compact", function()
    Sv.PostToTrade(Sv.PostText(obj.priceRows or {}, Sv.Ticked()))
  end), 110)
  post:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  post:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_TOPLEFT")
    if not tip then return end
    tip:Title(L["Post to Trade"])
    local text = Sv.PostText(obj.priceRows or {}, Sv.Ticked())
    tip:Line(text or L["Tick an enchant with a price to post."], nil, true)
    tip:Show()
  end)
  post:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  obj.postButton = post
  local postNote = S.Text(right, S.FONT_SMALL, "LEFT")
  postNote:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 0, 4)
  postNote:SetPoint("RIGHT", post, "LEFT", -gap, 0)
  postNote:SetText(S.Color(L["One message per press."], "dim"))

  local po = opts("helpers.services.enchants", "name", L["No enchants known yet: open your Enchanting window once."], true)
  local enchants = UI.CreateList(right, {
    { key = "post", title = "", width = 30, minWidth = 30, kind = "button", nosort = true,
      label = function(d) return Sv.Ticked()[d.spellID] and "[x]" or "[ ]" end,
      click = function(d) Sv.SetTicked(d.spellID, not Sv.Ticked()[d.spellID]); sortList(obj.enchants) end },
    { key = "name", title = L["Enchant"], weight = 40, firstAsc = true, text = function(d) return d.name end },
    { key = "mats", title = L["Mats now"], width = 66, align = "RIGHT", text = function(d) return money(d.mats) end },
    { key = "tip", title = L["Your tip"], width = 74, nosort = true, kind = "edit", placeholder = L["gold"],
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
    kpiRow:SetHeight(S.KpiHeight("dense"))
    if body.Relayout then body.Relayout() end
    services.frame:SetHeight(math.max(3 * ROW_H, math.floor((left:GetHeight() or 0) * 0.4)))
  end

  function obj:Refresh()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local s = Sv.Summary(db, UI.Range(), UI.state.char, now)
    self.summary = s
    tiles[1]:Set(L["Tips"], money(s.tips), L["%d services"]:format(s.services))
    tiles[2]:Set(L["Average tip"], money(s.avg), L["per service"])
    tiles[3]:Set(L["Best customer"], s.best and s.best.name or S.Color("-", "dim"), s.best and U.CoinsShort(s.best.tips) or "")
    tiles[4]:Set(L["No service"], money(s.noService), L["trade gold with no service"])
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
