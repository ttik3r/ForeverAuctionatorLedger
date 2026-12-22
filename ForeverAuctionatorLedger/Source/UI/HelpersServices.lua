-- The Services helper (FAL-284, pages FAL-523; UI/Helpers.lua hosts it in the Services tab and its own window): a row
-- of pages, Overview, one per service the picked character can offer (Services.Pages) and Disenchanting (UI/HelpersDisenchant.lua,
-- shown while its module is on). A page shows the tips other
-- players gave for that service in the range (Services.Summary), and its price list with what to charge
-- (Services.PriceList), which Post to Trade sends as one message per press. Overview sums every service, one row each.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H = 20
local SIDE_W = 720 -- the least width (at the normal text size) for the two halves side by side

-- Per page: the price list's first column, whether it has Mats now, and what its empty list says.
local NAME_TITLE = { enchant = L["Enchant"], conjure = L["Item"], portal = L["Portal"], summon = L["Service"],
  lockpick = L["Lockbox"] }
local HAS_MATS = { enchant = true, portal = true }
local NO_PRICES = {
  enchant = L["No enchants known yet: open your Enchanting window once."],
  conjure = L["Learn a conjure spell to price its food and water."],
  portal = L["Learn a portal spell to price it."],
  summon = L["Learn Ritual of Summoning to price it."],
  lockpick = L["Learn Pick Lock to price lockboxes."],
}

local function money(v) return (v and v > 0) and U.CoinsShort(math.floor(v + 0.5)) or S.Color("-", "dim") end
local function emptyFilters() return { range = true } end

-- The (?) of each page: what counts as that service, then how its price list works.
local COUNTS = {
  enchant = { term = L["Enchant"], text = L["in the trade window"] },
  cast = { term = L["Portal, summon, Pick Lock"], text = L["cast within a minute of the trade"] },
  conjure = { term = L["Conjured food and water"], text = L["handed over in the trade"] },
}
local ROWS = {
  conjure = L["Each conjured food or water you can make."],
  portal = L["Each portal you know."],
  summon = L["Ritual of Summoning, when you know it."],
  lockpick = L["Each lockbox your Lockpicking skill opens."],
}
local function helpSpec(page)
  local Sv = A.Services
  local spec = { title = page == "overview" and L["Services"] or Sv.PageLabel(page),
    intro = L["A tip is the gold a player gave you in a trade tied to a service."] }
  local counts = { L["Trades with your own characters never count."] }
  if page == "overview" then
    counts = { COUNTS.enchant, COUNTS.cast, COUNTS.conjure, counts[1] }
    spec.sections = { { heading = L["What counts as a service"], rows = counts } }
    spec.foot = L["Click a service to open its page."]
    return spec
  end
  table.insert(counts, 1, COUNTS[page] or COUNTS.cast)
  local prices
  if page == "enchant" then
    prices = {
      { formula = L["Charge = mats now + your tip"] },
      { term = L["Mats now"], text = L["at today's prices"] },
      { term = L["Your tip"], text = L["Average (your average tip for that enchant), Gold (an amount you type), Free (mats only) or Their choice (tips welcome)"] },
    }
  else
    prices = { ROWS[page] }
    if HAS_MATS[page] then
      prices[#prices + 1] = { formula = L["Charge = mats now + your tip"] }
      prices[#prices + 1] = { term = L["Mats now"], text = L["a Rune of Portals at today's price"] }
    else
      prices[#prices + 1] = { formula = L["Charge = your tip"] }
    end
    prices[#prices + 1] = { term = L["Your tip"], text = L["Average (your average tip for that row), Gold (an amount you type), Free (mats only) or Their choice (tips welcome)"] }
  end
  if Sv.CanPost(page) then
    prices[#prices + 1] = { term = L["Trade message"], text = L["the chat icon shows what Post to Trade sends and lets you change its wording"] }
  end
  spec.sections = { { heading = L["What counts as a service"], rows = counts }, { heading = L["Price list"], rows = prices } }
  spec.foot = page == "enchant" and L["Post to Trade sends the ticked enchants: one message per press."]
    or L["Post to Trade sends the ticked rows: one message per press."]
  return spec
end

-- ## The Trade message window (FAL-620)
-- The chat icon of a page that posts opens it: the page's name, the wording around the ticked rows (Services.Template:
-- plain text, {list} where the rows go, saved per page), Reset to default, and a preview of the exact message Post to
-- Trade would send now with its length against the chat limit and a sign when rows are left out. One window for both
-- hosts of the helper (the tab and the pop-out window): it follows the instance that opened it. It sends nothing.
local MSG_ICON = "Interface\\ChatFrame\\UI-ChatIcon-Chat-Up"
local MSG_W, MSG_PAD = 480, 14
local msgDialog

local function wrapped(parent, font, color, w)
  local fs = S.Text(parent, font, "LEFT", color)
  fs:SetWordWrap(true)
  fs:SetJustifyV("TOP")
  fs:SetWidth(w)
  return fs
end

local function buildMessage()
  local Sv = A.Services
  local d = S.Dialog("FALServicesMessage", MSG_W, 260, L["Trade message"])
  local inner = MSG_W - 2 * MSG_PAD
  d.pageName = S.Text(d, S.FONT, "LEFT", S.C.muted)
  d.hint = wrapped(d, S.FONT_SMALL, S.C.dim, inner)
  d.hint:SetText(L["{list} stands for the ticked rows. Wording without it ends with the rows."])
  d.reset = S.FitWidth(S.Button(d, L["Reset to default"], 100, nil, function()
    d.edit.edit:ClearFocus()
    if d.inst then Sv.SetTemplate(d.inst.page, "") end
    d:Refresh()
  end), 100)
  -- the preview follows each keystroke; the box keeps what was typed until it loses focus, then shows the wording in use
  d.edit = S.SearchBox(d, "", function(text)
    if d.syncing or not d.inst then return end
    Sv.SetTemplate(d.inst.page, text)
    d:Refresh(true)
  end, 0)
  d.edit.edit:SetMaxBytes(Sv.MAX_TEMPLATE) -- bytes, as CleanTemplate cuts: a Cyrillic or CJK wording is not cut short
  d.edit.edit:HookScript("OnEnterPressed", function(e) e:ClearFocus() end)
  d.edit.edit:HookScript("OnEditFocusLost", function() d:Refresh() end)
  d.previewHead = S.Label(d, L["Preview"])
  d.preview = wrapped(d, S.FONT, nil, inner)
  d.count = S.Text(d, S.FONT_SMALL, "LEFT", S.C.dim)
  d.cut = wrapped(d, S.FONT_SMALL, nil, inner)

  function d:Layout()
    local function at(fs, y) fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", self, "TOPLEFT", MSG_PAD, -y) end
    -- a wrapped text takes the height of its lines, so nothing of it is cut
    local function lines(fs, min)
      local h = math.max(min or 1, math.ceil(fs:GetStringHeight()))
      fs:SetHeight(h)
      return h
    end
    local y = 40
    at(self.pageName, y); y = y + math.ceil(self.pageName:GetStringHeight()) + 8
    at(self.hint, y); y = y + lines(self.hint) + 6
    self.reset:ClearAllPoints()
    self.reset:SetPoint("TOPRIGHT", self, "TOPRIGHT", -MSG_PAD, -y)
    self.edit:ClearAllPoints()
    self.edit:SetPoint("TOPLEFT", self, "TOPLEFT", MSG_PAD, -y)
    self.edit:SetPoint("RIGHT", self.reset, "LEFT", -6, 0)
    y = y + math.ceil(self.reset:GetHeight()) + 14
    at(self.previewHead, y); y = y + math.ceil(self.previewHead:GetStringHeight()) + 6
    at(self.preview, y)
    local _, size = S.Fonts.base:GetFont()
    y = y + lines(self.preview, 4 * math.ceil((size or 12) * 1.25)) + 8 -- room for four lines
    at(self.count, y); y = y + math.ceil(self.count:GetStringHeight()) + 4
    at(self.cut, y)
    if self.cut:GetText() ~= "" then y = y + lines(self.cut) + 4 else self.cut:SetHeight(1) end
    self:SetHeight(y + MSG_PAD)
  end

  -- Fills the window from its instance's page: the wording, the preview and its count. keepBox: the box is being typed in.
  function d:Refresh(keepBox)
    local inst = self.inst
    if not inst or not self:IsShown() then return end
    local page = inst.page
    if not Sv.CanPost(page) then self:Hide(); return end
    self.pageName:SetText(Sv.PageLabel(page))
    if not keepBox and not self.edit.edit:HasFocus() then
      self.syncing = true
      self.edit:SetText(Sv.Template(page))
      self.syncing = false
    end
    local text, why, info = Sv.PostText(inst.priceRows or {}, Sv.Ticked(), nil, page)
    self.preview:SetText(text or S.Color(why, "dim"))
    self.count:SetText(L["%d / %d bytes"]:format(info.bytes, Sv.MAX_POST))
    self.cut:SetText(info.cut > 0 and S.Color(L["%d of %d rows left out: too long for one message."]:format(info.cut, info.entries), "orange") or "")
    self:Layout()
  end

  S.OnTextSize(function() if d:IsShown() then d:Layout() end end)
  d:HookScript("OnShow", function() d:Refresh() end)
  msgDialog = d
  return d
end

-- Opens the window for inst (a Services helper showing a page that posts).
function UI.OpenServicesMessage(inst)
  local d = msgDialog or buildMessage()
  d.inst = inst
  if d:IsShown() then d:Refresh() else d:Show() end
end

-- The helper's rows or page changed: the window, when it shows that helper, follows.
local function refreshMessage(inst)
  if msgDialog and msgDialog.inst == inst and msgDialog:IsShown() then msgDialog:Refresh() end
end

-- A row's tick or tip changed (in any helper: the tab and the pop-out are two): the open window shows the post as it is
-- now. rows: a tip changed, so the helper the window follows gets its rows again when it is not the one that changed.
local function postChanged(obj, rows)
  local d = msgDialog
  if not (d and d:IsShown() and d.inst) then return end
  if not rows then d:Refresh() elseif d.inst ~= obj then d.inst:Refresh() end
end

local TIP_CHOICES = { { value = "avg", text = L["Average"] }, { value = "gold", text = L["Gold"] },
  { value = "free", text = L["Free"] }, { value = "any", text = L["Their choice"] } }

-- The Charge column's text: the charge, with Free and Their choice said (a free row with no mats says Free; a Their
-- choice row adds a + tip marker to its mats, or stands alone with no mats).
local function chargeText(d)
  if d.mode == "free" and d.charge == 0 then return L["Free"] end
  if d.mode == "any" and d.charge then
    local marker = S.Color(L["+ tip"], "dim")
    return d.charge > 0 and (money(d.charge) .. " " .. marker) or marker
  end
  return money(d.charge)
end

function UI.CreateServicesHelper(parent)
  local Sv = A.Services
  local f = CreateFrame("Frame", nil, parent)
  -- page: the page shown; want: the page picked here (shown when the picked character offers it, else Overview)
  local obj = { frame = f, pageTabs = {}, prices = {}, pages = { "overview" }, page = "overview" }
  local cfg = UI.Settings()
  if cfg.helpersTab then -- the old Helpers tab's switch: Disenchanting is a page of this row now
    if cfg.helpersTab == "disenchanting" then cfg.servicesPage = "disenchanting" end
    cfg.helpersTab = nil
  end
  obj.want = cfg.servicesPage or "overview"
  obj.helpSpec = helpSpec("overview")
  local gap = 2 * S.Compact("gap")

  -- the row of pages; a dropdown of the pages when the row is too narrow for them all
  local pageBar = CreateFrame("Frame", nil, f)
  pageBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  pageBar:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  obj.barInset = 0 -- room the tab keeps at the right of the row for its buttons (SetBarInset)
  pageBar:SetHeight(S.Compact("barH"))
  -- The chat icon (the Trade message window) ends the row on a page that posts. In the pop-out window it sits at the row's
  -- right edge and the pages keep clear of it; on the tab (obj.msgDocked) the tab places it beside its (?) and counts it
  -- in the inset.
  local msg = S.IconButton(f, MSG_ICON, 18, function() UI.OpenServicesMessage(obj) end)
  msg:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -math.max(0, math.floor((S.Compact("barH") - 18) / 2)))
  msg:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then
      tip:Title(L["Trade message: preview and edit"])
      tip:Line(L["See the message Post to Trade sends and change its wording."], nil, true)
      tip:Show()
    end
  end)
  msg:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  msg:Hide()
  obj.msgButton = msg
  local function pageLabel(key)
    return key == "overview" and L["Overview"] or key == "disenchanting" and L["Disenchanting"] or Sv.PageLabel(key)
  end
  local function pageTab(key)
    local b = obj.pageTabs[key]
    if b then return b end
    b = S.FitWidth(S.Button(pageBar, pageLabel(key), 80, "compact", function() obj:SetPage(key) end), 80)
    obj.pageTabs[key] = b
    return b
  end
  local pageDrop = S.Dropdown(pageBar, { width = 80, fit = true,
    items = function()
      local out = {}
      for i, key in ipairs(obj.pages) do out[i] = { value = key, text = pageLabel(key) } end
      return out
    end,
    get = function() return obj.page end,
    set = function(key) obj:SetPage(key) end })
  pageDrop.frame:SetPoint("TOPLEFT", pageBar, "TOPLEFT", 0, 0)
  obj.pageDrop = pageDrop
  local function placePages()
    local w = pageBar:GetWidth()
    if not w or w <= 0 then return end
    local need = 0
    for i, key in ipairs(obj.pages) do need = need + pageTab(key):GetWidth() + (i > 1 and 6 or 0) end
    local row = need <= w
    local x = 0
    for _, key in ipairs(obj.pages) do
      local b = pageTab(key)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", pageBar, "TOPLEFT", x, 0)
      b:SetShown(row)
      x = x + b:GetWidth() + 6
    end
    pageDrop.Update()
    pageDrop.frame:SetShown(not row)
  end
  pageBar:SetScript("OnSizeChanged", placePages)

  -- three tiles in a row, or two and one when a row of three cannot show them whole (a narrow window, large text);
  -- the tiles of a row share its width, so a short last row has no gap. When two rows would leave the lists too little
  -- room (a short window too), Best customer gives its place to them.
  local tileBox = CreateFrame("Frame", nil, f)
  tileBox:SetPoint("TOPLEFT", pageBar, "BOTTOMLEFT", 0, -gap)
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
    local _, size = S.Fonts.base:GetFont()
    size = size or 12
    local scale = size / math.max(1, size - (S.textOffset or 0))
    local room = (f:GetHeight() or 0) - pageBar:GetHeight() - 2 * th - 3 * gap -- for the lists, under two rows
    local count = (per < 3 and room < 160 * scale) and 2 or 3
    for i, t in ipairs(tiles) do
      t:SetShown(i <= count)
      if i <= count then
        local r, c = math.floor((i - 1) / per), (i - 1) % per
        local n = math.min(per, count - r * per) -- tiles in this row
        local tw = math.floor((w - (n - 1) * gap) / n)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", tileBox, "TOPLEFT", c * (tw + gap), -r * (th + gap))
        t:SetSize(c == n - 1 and w - c * (tw + gap) or tw, th)
      end
    end
    local rows = math.ceil(count / per)
    tileBox:SetHeight(rows * th + (rows - 1) * gap)
  end
  tileBox:SetScript("OnSizeChanged", placeTiles)
  tileBox.Relayout = placeTiles -- tile:Set asks its parent for room for the new text
  obj.tiles = tiles

  -- tips on the left, the page's price list on the right, or one over the other when too narrow for both; Overview
  -- has no price list: its tips take the whole width, and when too short for a feed as well, its Service list alone
  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", tileBox, "BOTTOMLEFT", 0, -gap)
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), CreateFrame("Frame", nil, body)
  -- the Disenchanting page: the Disenchanting helper under the row, made the first time the page shows
  local deBox, de
  local function disenchanting()
    if de then return de end
    deBox = CreateFrame("Frame", nil, f)
    deBox:SetPoint("TOPLEFT", pageBar, "BOTTOMLEFT", 0, -gap)
    deBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    de = UI.CreateDisenchantingHelper(deBox)
    obj.disenchanting = de
    de.frame:SetAllPoints(deBox)
    deBox:HookScript("OnSizeChanged", function() de:Layout() end)
    de:Layout()
    return de
  end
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
    local overview = obj.page == "overview"
    -- too narrow for both halves: one over the other, and the Service list gives its room to the feed
    local side = overview or w >= SIDE_W * scale
    if overview then
      left:SetSize(w, h)
    elseif side then
      local lw = math.floor((w - gap) * 0.5)
      left:SetSize(lw, h); right:SetSize(w - lw - gap, h)
    elseif h >= 220 * scale then
      local lh = math.floor((h - gap) * 0.35)
      left:SetSize(w, lh); right:SetSize(w, h - lh - gap)
    else -- too short for a feed as well: the price list alone, the tiles still sum the tips
      right:SetSize(w, h)
    end
    left:SetShown(side or h >= 220 * scale)
    right:SetShown(not overview)
    if services then
      local lone = overview and h < 220 * scale
      services.frame:SetShown(side)
      services.frame:SetHeight(lone and h or math.floor((h - gap) * 0.4))
      feed.frame:SetShown(not lone)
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

  -- on Overview a row is a page: a click opens it
  local so = opts("helpers.services.kinds", "tips", L["No tips in this range."])
  so.emptyHint = function() return UI.FilterHint(emptyFilters()) end
  so.emptyAction = UI.ShowAllAction(emptyFilters)
  so.onClick = function(d, button)
    if obj.page == "overview" and button ~= "RightButton" and Sv.PageLabel(d.id) then obj:SetPage(d.id) end
  end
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

  local function postText() return Sv.PostText(obj.priceRows or {}, Sv.Ticked(), nil, obj.page) end
  local post = S.FitWidth(S.Button(right, L["Post to Trade"], 110, "compact", function()
    Sv.PostToTrade(postText())
  end), 110)
  post:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  post:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_TOPLEFT")
    if not tip then return end
    tip:Title(L["Post to Trade"])
    local text, why = postText()
    tip:Line(text or why, nil, true)
    tip:Line(L["One message per press."], "dim", true)
    tip:Show()
  end)
  post:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  obj.postButton = post

  -- A page's price list, made the first time the page shows. Lockboxes keep the skill order (row.order).
  local function priceList(page)
    if obj.prices[page] then return obj.prices[page] end
    local lock = page == "lockpick"
    local po = opts(page == "enchant" and "helpers.services.enchants" or "helpers.services." .. page,
      lock and "order" or "name", NO_PRICES[page], true)
    local cols = {
      { key = "post", title = "", width = 30, minWidth = 30, kind = "button", nosort = true,
        label = function(d) return Sv.Ticked()[d.key] and "[x]" or "[ ]" end,
        click = function(d) Sv.SetTicked(d.key, not Sv.Ticked()[d.key]); sortList(obj.prices[page]); postChanged(obj) end },
      { key = "name", title = NAME_TITLE[page], weight = 40, firstAsc = true, text = function(d) return d.name end },
    }
    if HAS_MATS[page] then
      cols[#cols + 1] = { key = "mats", title = L["Mats now"], width = 66, align = "RIGHT", drop = 1,
        text = function(d) return money(d.mats) end }
    end
    -- Your tip: a menu of how the row is tipped (Average, Gold, Free, Their choice), and the amount's box beside it while
    -- the row is Gold. Picking Gold on an Average row starts from the average it was using.
    cols[#cols + 1] = { key = "tip", title = L["Your tip"], width = 124, nosort = true, kind = "choice", choices = TIP_CHOICES,
      choice = function(d) return d.mode end,
      pick = function(d, mode)
        if mode == "gold" and d.mode == "avg" and d.tip then Sv.SetTip(d.key, d.tip) end
        Sv.SetTipMode(d.key, mode)
        obj:Refresh()
        postChanged(obj, true)
      end,
      editShown = function(d) return d.mode == "gold" end,
      placeholder = function(d) return Sv.TipExample(d.key) end,
      value = function(d) return d.tip and U.PlainMoney(d.tip) or "" end,
      commit = function(d, text)
        Sv.SetTipMode(d.key, "gold"); Sv.SetTip(d.key, A.Cost.ParseMoney(text)); obj:Refresh(); postChanged(obj, true)
      end }
    cols[#cols + 1] = { key = "charge", title = L["Charge"], width = 70, align = "RIGHT", text = chargeText }
    local list = UI.CreateList(right, cols, po)
    po.list = list
    list.frame:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
    list.frame:SetPoint("BOTTOMRIGHT", post, "TOPRIGHT", 0, gap)
    list.frame:SetPoint("LEFT", right, "LEFT", 0, 0)
    obj.prices[page] = list
    return list
  end
  obj.services, obj.feed = services, feed

  -- The row's pages keep clear of the tab's buttons (barInset) and of the chat icon when it sits in the row itself.
  local function placeBar()
    local w = obj.barInset + ((msg:IsShown() and not obj.msgDocked) and (msg:GetWidth() + 6) or 0)
    pageBar:ClearAllPoints()
    pageBar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    pageBar:SetPoint("RIGHT", f, "RIGHT", -w, 0)
    placePages()
  end
  -- The tab's buttons share this row: keep w pixels at its right free of the tabs.
  function obj:SetBarInset(w)
    if w == self.barInset then return end
    self.barInset = w
    placeBar()
  end

  function obj:Layout()
    placePages()
    placeTiles()
    placeLists()
    if de then de:Layout() end
  end

  -- Picks a page here and keeps it for the next time the helper opens (settings.servicesPage).
  function obj:SetPage(key)
    self.want = key
    UI.Settings().servicesPage = key
    self:Refresh()
    if self.onPage then self.onPage() end
  end

  function obj:Refresh()
    if not A.DB.ready then return end
    local db, now, char = A.DB.Get(), time(), UI.state.char
    self.pages = Sv.Pages(db, char, now)
    if A.Modules.On("disenchant") then self.pages[#self.pages + 1] = "disenchanting" end
    local page = "overview"
    for _, p in ipairs(self.pages) do if p == self.want then page = p end end
    self.page, self.helpSpec, self.action = page, helpSpec(page), nil
    for key, b in pairs(self.pageTabs) do b:Hide(); b:SetSelected(key == page) end
    for _, key in ipairs(self.pages) do pageTab(key):SetSelected(key == page); pageTab(key):Show() end
    msg:SetShown(Sv.CanPost(page))
    placeBar()

    local onDE = page == "disenchanting"
    tileBox:SetShown(not onDE); body:SetShown(not onDE)
    if deBox then deBox:SetShown(onDE) end
    if onDE then
      local d = disenchanting()
      deBox:Show()
      self.helpSpec, self.action = d.helpSpec, d.action
      d:Refresh()
      refreshMessage(self)
      return
    end

    local s = Sv.Summary(db, UI.Range(), char, now, page)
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
    sortList(services); sortList(feed)

    for _, list in pairs(self.prices) do list.frame:Hide() end
    self.priceRows, self.priceList = nil, nil
    if page ~= "overview" then
      local list = priceList(page)
      local prows = Sv.PriceList(db, char, A.Crafting.Chains(db), now, page)
      for i, r in ipairs(prows) do r.id, r.order = r.key, i end
      self.priceRows, self.priceList = prows, list
      list.rows = prows
      list.frame:Show()
      sortList(list)
    end
    self.enchants = self.prices.enchant
    refreshMessage(self)
    placeTiles()
    placeLists()
  end

  obj:Layout()
  return obj
end

UI.Helpers.Register({ key = "services", label = L["Services"],
  make = function(parent) return UI.CreateServicesHelper(parent) end,
  -- the services are given to other players (trade, enchanting their items): none for a Self-Found character (FAL-649)
  on = function() return not A.Util.SelfFound() end })
