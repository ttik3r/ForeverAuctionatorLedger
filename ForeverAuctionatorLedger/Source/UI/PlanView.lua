-- The Plan page of Goblinomics (AHL-105, AHL-194): "I have this much gold, what do I do with it?" Mounted by the
-- Goldmaking page as its `plan` tool. Reads Ledger/Plan.lua (A.Plan.Refresh): buys, crafts, gear to disenchant and
-- vendor deals ranked by expected net per trade and filled within the amount you type in Invest
-- (settings.planInvest, copper; empty = all your gold on hand) for the horizon Quick (each item's own window, 2 to 7 days)
-- or Week (7 days for all) (settings.planHorizon). Nothing is bought, crafted or posted from here: a row click only selects it, the detail
-- panel's button opens the tool (opts.go).
--   * Top row: Invest box, Min profit box (settings.planMinProfit, copper; empty = the default, 1g, scaled under Plan.BANKROLL
--     (Plan.Limits): the placeholder shows it; 0 = no floor:
--     actions whose expected net is less are left out) and, at the right end, the gold on hand and the (?) with the
--     page's explanation (view:SetHelp; the page has no info line of its own: the two rows are the whole header, FAL-486). The boxes read 2g, 50s,
--     1g 50s or 12.5. Invest and Min profit are the gold filters; one item takes at most a quarter of the amount
--     (Plan.MAX_SHARE), so no separate cap per action.
--   * Filter row (FAL-443; Plan.Filters): the time (Quick | Week), a chip per tool with the number of its actions
--     (settings.planKindsOff; click, Shift, Ctrl and Alt-click as on the Activity chips) and the lowest confidence
--     an action needs (settings.planRisk). They only filter what the plan computed: nothing is priced again, and the
--     gold a hidden action would have taken goes to the next. The row wraps to more lines when it is too narrow.
--   * Summary bar: what goes in (of the amount, when some of it has no use), what comes back within the horizon, the
--     expected gain and the number of actions; on the right what the filters hid and what was left out (under
--     Plan.MIN_RETURN, under Min profit, prices too thin or unsteady to trust: Plan's noData), the limits scaled to an
--     amount under Plan.BANKROLL (trade cost, minimum cost, default Min profit), and Reset filters
--     while a tool is off or a confidence floor is set.
--   * Unused banner: shown when gold stays unused or there is no live Sniper scan: the unused gold with the reasons
--     counted (over what is left, over a quarter of the amount on one item, no bag space, under Min profit, under
--     the return, prices too thin or unsteady), the way to a live scan and the Open Sniper button.
--   * Table: funded rows numbered 1..N, then an "Over budget" divider and the rest dimmed. No sorting: the order is
--     the plan's own. Return is the expected return (Plan's ret); Sells is the expected share of the units sold
--     within the horizon. Profit is the expected net (what Return and the summary use); the detail adds what it
--     makes if everything sells.
--   * Detail panel (fixed width, on the right): why the selected row is there and what it costs and brings.
-- At a narrow width the detail panel shrinks towards DETAIL_MIN and the table drops Confidence, Return and Sells
-- (in that order) before the Item column gives way. A cooldown action's name ("Mooncloth on Elowen") does not fit one
-- line there: while one is in the table its rows are two lines tall and the Item column wraps a long name.
local A = FAL
local UI = A.UI
local S = UI.Skin
local C = S.C
local P = A.Plan
local U = A.Util

local DETAIL_MAX, DETAIL_MIN = 270, 200 -- the detail panel: 30% of the page between these, so the table keeps the rest
local PAD = 8
local KINDS = P.KINDS
local CONF = { high = "green", medium = "orange", low = "red" }

local function fh(key) return math.ceil(select(2, S.Fonts[key]:GetFont()) or 12) end

local function pct(v) return string.format("%d%%", math.floor((v or 0) * 100 + 0.5)) end

-- parent: the Goldmaking page frame; the caller anchors view.frame. opts: { crafts() ->
-- Crafting rows, buys(hours) -> Sniper buy list rows, picks() -> Sniper Recommended rows, searched() -> the items the
-- Sniper scan searched, de() -> Disenchant deal rows, vendor() -> Vendor deal rows,
-- scanned() -> true when the Sniper has a scan, go(action) opens the action's tool, openSniper() }.
function UI.CreatePlanView(parent, ctx, opts)
  local view = { sel = nil }
  local f = CreateFrame("Frame", nil, parent)
  view.frame = f
  f:Hide()

  -- ## Top row: Invest, Min profit, the gold on hand
  -- A box saves settings[key] (copper; empty = none, and 0 too except for Min profit, where 0 means no floor):
  -- UI.MoneyBox reads it on Enter or when the box loses focus; a typo keeps the saved amount.
  local function save(key)
    return function(v)
      UI.Settings()[key] = v and (v > 0 or key == "planMinProfit") and v or nil
      view:Refresh()
    end
  end
  local investLabel = S.Label(f, A.L["Invest"])
  local box = UI.MoneyBox(f, "0g", save("planInvest"))
  local minLabel = S.Label(f, A.L["Min profit"])
  local minBox = UI.MoneyBox(f, U.PlainMoney(P.DEFAULT_MIN_PROFIT), save("planMinProfit"))
  local quick = S.Button(f, A.L["Quick"], 110, nil, function() view:SetHorizon("quick") end)
  local week = S.Button(f, A.L["Week (7d)"], 110, nil, function() view:SetHorizon("week") end)
  S.FitWidth(quick, 110)
  quick:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if tip then tip:Title(A.L["Quick"]):Line(A.L["Sells each item within 2 to 7 days, by how fast it sells."], "white", true):Hint("click", A.L["plan for the quick horizon"]):Show() end
  end)
  quick:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  S.FitWidth(week, 110)
  local hint = S.Text(f, S.FONT_SMALL, "RIGHT", C.muted)
  hint:SetWordWrap(false)
  local help = S.FitWidth(S.Button(f, "(?)", 26, "compact", function() end), 26)
  help:HookScript("OnEnter", function(self)
    if not view.helpSpec then return end
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Help(view.helpSpec(view.result)):Show() end
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  view.box, view.minBox, view.quick, view.week, view.hint, view.help = box, minBox, quick, week, hint, help
  -- spec(result) -> the (?)'s help spec for the last refresh's result (nil before the first): built on hover, so it
  -- names the limits of the amount in the box now (FAL-687)
  function view:SetHelp(spec) self.helpSpec = spec end

  -- ## Filter row: Quick | Week (time), a chip per tool, the lowest confidence
  local filterLabel = S.Label(f, A.L["Filters"])
  local toolKeys, chips, toolItems, flowItems = {}, {}, {}, { { b = quick }, { b = week } }
  for k in pairs(KINDS) do toolKeys[#toolKeys + 1] = k end
  table.sort(toolKeys, function(a, b) return KINDS[a].order < KINDS[b].order end)
  for _, k in ipairs(toolKeys) do
    local d = KINDS[k]
    local b = S.FitWidth(S.Button(f, d.chip, 56, nil, function() view:ToggleTool(k) end), 56)
    b:SetAccent(d.color)
    S.ChipTip(b, d.label)
    chips[k] = b
    toolItems[k] = { b = b }
    flowItems[#flowItems + 1] = toolItems[k]
  end
  -- a rule sets the tools apart from the time: it goes with the first chip shown (Refresh)
  local toolRule = S.Divider(f, C.border, 0.9)
  toolRule:SetSize(1, 14)
  local RISKS = { { value = "any", text = A.L["Any confidence"] }, { value = "medium", text = A.L["Medium+ confidence"] },
    { value = "high", text = A.L["High confidence"] } }
  local riskMenu = S.Dropdown(f, { width = 120, fit = true, items = function() return RISKS end,
    get = function() return P.Filters(UI.Settings()).risk or "any" end,
    set = function(v) UI.Settings().planRisk = v ~= "any" and v or nil; view:Refresh() end })
  flowItems[#flowItems + 1] = { b = riskMenu.frame, lead = 8, rule = S.Divider(riskMenu.frame, C.border, 0.9) }
  flowItems[#flowItems].rule:SetSize(1, 14)
  local flow = S.Flow(f, { gap = 4, rowGap = 4, wrap = true })
  flow:Set(flowItems)
  view.chips, view.riskMenu, view.toolRule = chips, riskMenu, toolRule

  -- ## Summary bar
  local bar = S.Panel(f, { role = "side" })
  local sumText = S.Text(bar, S.FONT, "LEFT", C.text)
  sumText:SetWordWrap(false)
  local sumNote = S.Text(bar, S.FONT_SMALL, "RIGHT", C.dim)
  sumNote:SetWordWrap(false)
  view.bar, view.summary, view.note = bar, sumText, sumNote
  local modulesLink = UI.SettingsLink(bar, A.L["Settings > %s"]:format(A.Settings.Place("market", "sniper")), "market", "sniper")
  modulesLink:SetPoint("RIGHT", bar, "RIGHT", -(PAD + 4), 0)
  modulesLink:Hide()
  view.modulesLink = modulesLink
  local resetBtn = S.FitWidth(S.Button(bar, A.L["Reset filters"], 40, nil, function() view:ResetFilters() end), 40)
  resetBtn:Hide()
  view.reset = resetBtn

  -- ## Table
  local banner = S.Panel(f, { role = "side" })
  local bannerText = S.Text(banner, S.FONT, "LEFT", C.gold)
  bannerText:SetWordWrap(false)
  local bannerBtn = S.FitWidth(S.Button(banner, A.L["Open Sniper"], 96, nil, function() if opts.openSniper then opts.openSniper() end end), 96)
  view.banner, view.bannerButton = banner, bannerBtn
  banner:Hide()

  local function money(c) return U.CoinsShort(c) end
  local unit = U.CoinsUnit -- the list's narrow cells; the detail below has the exact amounts
  local function dim(a, text, name) return S.Color(text, (a.blocked or a.divider) and "dim" or name or "text") end
  local cols = {
    { key = "step", title = "#", width = 30, align = "RIGHT", nosort = true,
      text = function(a) return a.divider and "" or a.step and tostring(a.step) or S.Color("-", "dim") end },
    { key = "kind", title = A.L["Action"], width = 112, nosort = true,
      text = function(a) return a.divider and "" or S.Color(a.label or KINDS[a.kind].label, a.blocked and "dim" or KINDS[a.kind].color) end },
    { key = "itemName", title = A.L["Item"], weight = 1, kind = "item", nosort = true,
      text = function(a)
        if a.divider then return S.Color(a.text, "muted") end
        return a.blocked and S.Color(a.itemName, "dim") or S.ItemName(a.itemName, a.itemID, a.link)
      end },
    { key = "qty", title = A.L["Qty"], width = 44, align = "RIGHT", nosort = true,
      text = function(a) return a.divider and "" or S.Color(A.L["x%s"]:format(a.qty), a.blocked and "dim" or "muted") end },
    { key = "gold", title = A.L["Cost"], width = 84, align = "RIGHT", nosort = true,
      text = function(a)
        if a.divider then return "" end
        return a.gold > 0 and dim(a, unit(a.gold), "text") or S.Color(A.L["on hand"], a.blocked and "dim" or "muted")
      end },
    { key = "profit", title = A.L["Profit"], width = 84, align = "RIGHT", nosort = true,
      text = function(a) return a.divider and "" or (a.blocked and S.Color("+" .. unit(math.floor(a.net + 0.5)), "dim") or S.Signed(math.floor(a.net + 0.5), unit)) end },
    { key = "ret", drop = 2, title = A.L["Return"], width = 56, align = "RIGHT", nosort = true,
      text = function(a) return a.divider and "" or dim(a, a.ret and pct(a.ret) or "-") end },
    { key = "chance", drop = 3, title = A.L["Sells"], width = 50, align = "RIGHT", nosort = true,
      text = function(a) return a.divider and "" or dim(a, pct(a.chance)) end },
    { key = "confidence", drop = 1, title = A.L["Confidence"], width = 78, nosort = true,
      text = function(a) return a.divider and "" or S.Color(U.ConfText(a.confidence), a.blocked and "dim" or CONF[a.confidence]) end },
  }
  local list = UI.CreateList(f, cols, { id = "sniper.plan", rowH = S.Compact("rowH"), minFlex = 150, tallMinFlex = 170, dropAnySize = true,
    isSelected = function(a) return view.sel ~= nil and a.key == view.sel end,
    onClick = function(a)
      if a.divider then return end
      view.sel = view.sel ~= a.key and a.key or nil -- a second click clears it; the detail's button opens the tool
      view.list:RefreshSelection()
      view:ShowDetail(view.sel and a or nil)
    end,
    onTooltip = function(a, tip)
      if a.divider then return end
      tip = S.TipOn(tip)
      tip:Gap()
      tip:Line(a.why, "white", true)
      if a.slots ~= 0 then
        tip:Foot((a.slots == 1 and A.L["Needs %d free bag slot."] or A.L["Needs %d free bag slots."]):format(a.slots))
      end
      tip:Hint("click", A.L["show the details"])
    end,
    emptyText = "" })
  view.list = list

  -- ## Detail panel
  -- Sections in a scroll body above the button (FAL-478): the item and what the action is, what to do (one sentence, then
  -- why the plan took it), the prices, how far to trust it, and the profit. Every line is its own font string: a label
  -- and a value, or one wrapped text, so the client never cuts a text to its first line. FitDetail measures each one.
  local det = S.Panel(f, { role = "side" })
  -- The text scrolls in its own frame above the button, so a long title, a long why or the many lines of the sections
  -- never run into the button, however small the window or large the text.
  local dScroll = CreateFrame("ScrollFrame", nil, det)
  dScroll:EnableMouseWheel(true)
  local dBody = CreateFrame("Frame", nil, dScroll)
  dBody:SetSize(1, 1)
  dScroll:SetScrollChild(dBody)
  dScroll:SetScript("OnMouseWheel", function(_, d)
    dScroll:SetVerticalScroll(math.max(0, math.min(dScroll:GetVerticalScrollRange() or 0, (dScroll:GetVerticalScroll() or 0) - d * 3 * fh("small"))))
  end)
  S.ScrollIndicator(det, dScroll, dBody, 4)
  local ICON = 24
  local dIcon = S.Icon(dBody, ICON)
  local dTitle = S.Text(dBody, S.FONT_NORMAL, "LEFT", C.head)
  dTitle:SetWordWrap(true)
  local dSub = S.Text(dBody, S.FONT_SMALL, "LEFT", C.muted)
  dSub:SetWordWrap(true)
  local dListed = S.Text(dBody, S.FONT_SMALL, "RIGHT", C.muted)
  dListed:SetWordWrap(false)
  local dWhat = S.Text(dBody, S.FONT_SMALL, "LEFT", C.text)
  dWhat:SetWordWrap(true)
  local dWhy = S.Text(dBody, S.FONT_SMALL, "LEFT", C.muted)
  dWhy:SetWordWrap(true)
  local goBtn = S.Button(det, A.L["Open tool"], 96, nil, function() if view.action and opts.go then opts.go(view.action) end end)
  view.detail, view.title, view.why, view.go, view.detailScroll, view.body = det, dTitle, dWhy, goBtn, dScroll, dBody

  -- The lines of the sections come from pools, taken in order for each action: a heading, a wrapped text, or a row (a
  -- label, a grey line under it and a value at the right).
  local pools, used, items = { head = {}, text = {}, row = {} }, { head = 0, text = 0, row = 0 }, {}
  local function take(kind)
    used[kind] = used[kind] + 1
    local p = pools[kind][used[kind]]
    if not p then
      if kind == "head" then
        p = { fs = S.Label(dBody, "", C.label) }
        p.fs:SetWordWrap(true)
      elseif kind == "text" then
        p = { fs = S.Text(dBody, S.FONT_SMALL, "LEFT", C.text) }
        p.fs:SetWordWrap(true)
      else
        p = { label = S.Text(dBody, S.FONT_SMALL, "LEFT", C.muted), sub = S.Text(dBody, S.FONT_SMALL, "LEFT", C.dim),
          value = S.Text(dBody, S.FONT_SMALL, "RIGHT", C.num) }
        p.label:SetWordWrap(true)
        p.sub:SetWordWrap(true)
        p.value:SetWordWrap(false)
      end
      pools[kind][used[kind]] = p
    end
    return p
  end
  local function head(text) local p = take("head"); p.fs:SetText(text:upper()); items[#items + 1] = { k = "head", fs = p.fs } end
  local function para(text) local p = take("text"); p.fs:SetText(text); items[#items + 1] = { k = "text", fs = p.fs } end
  local function row(label, sub, value)
    local p = take("row")
    p.label:SetText(label); p.sub:SetText(sub or ""); p.value:SetText(value)
    items[#items + 1] = { k = "row", p = p }
  end

  function view:ShowDetail(a)
    self.action = a
    for _, r in ipairs({ dScroll, goBtn }) do r:SetShown(a ~= nil) end
    goBtn:SetEnabled(a ~= nil and a.target ~= nil)
    if not a then return end
    local k = KINDS[a.kind]
    goBtn:SetLabel(A.L["Open in %s"]:format(k.tool))
    local m = A.PlanDetail.Build(a, { horizon = view.horizon, ah = view.result and view.result.inputs and view.result.inputs.ah })
    for _, pool in pairs(pools) do
      for _, p in ipairs(pool) do
        for _, fs in pairs(p) do fs:Hide() end
      end
    end
    used.head, used.text, used.row, items = 0, 0, 0, {}
    -- the item and what the action is
    dIcon:Set(a.itemID or a.link, a.itemName)
    dTitle:SetText(S.ItemName(a.itemName, a.itemID, a.link))
    dSub:SetText(S.Color(a.label or k.label, k.color) .. S.Color(" · " .. A.L["x%s"]:format(a.qty), "muted")
      .. (a.blocked and S.Color(" · " .. P.BLOCKED[a.blocked] .. (a.blocked == "gold" and ", " .. A.L["needs %s"]:format(money(a.gold)) or ""), "orange") or ""))
    dListed:SetText(m.listed and A.L["%d listed"]:format(m.listed) or "")
    -- what to do, and why the plan has it
    head(A.L["What to do"])
    dWhat:SetText(m.what or "")
    dWhy:SetText(a.why or "")
    items[#items + 1] = { k = "text", fs = dWhat }
    items[#items + 1] = { k = "text", fs = dWhy }
    if m.over then para(S.Color(m.over, "orange")) end
    -- prices
    if #m.prices > 0 then
      head(A.L["Prices"])
      for _, r in ipairs(m.prices) do
        local t = money(r.copper)
        row(r.label, r.sub, r.neg and S.Color("-" .. t, "red") or t)
      end
    end
    -- confidence: the score with the reasons behind it, then how soon it sells
    head(A.L["Confidence"])
    local c = m.conf
    if c.score then
      row(A.L["Score"], nil, S.Color(A.L["%s (%d/100)"]:format(c.label, c.score), c.color))
      if c.rated then para(S.Color(A.L["The plan rates it %s: the market behind it is thin or unsteady."]:format(U.ConfText(c.level)), "muted")) end
    else
      row(A.L["Level"], nil, S.Color(U.ConfText(c.level), CONF[c.level]))
    end
    for _, check in ipairs(c.checks) do para(UI.TrustCheckText(check)) end
    row(A.L["Sell chance in %s"]:format(m.horizonLabel), m.speed and A.PlanDetail.SpeedText(m.speed) or nil, pct(m.chance))
    -- the bottom line
    head(A.L["Profit"])
    row(m.qty > 1 and A.L["Expected profit each"] or A.L["Expected profit"], nil,
      S.Signed(math.floor(m.each + 0.5)) .. (m.ret and S.Color(" " .. pct(m.ret), "muted") or ""))
    if m.qty > 1 then row(A.L["Expected profit"], nil, S.Signed(math.floor(m.net + 0.5))) end
    row(A.L["If everything sells"], nil, S.Signed(math.floor(m.profit + 0.5)))
    dScroll:SetVerticalScroll(0)
    view:FitDetail()
  end

  -- Sizes and places every line of the scroll body from what it measures: the width is the panel's less the padding and
  -- the scroll indicator's strip, each wrapped text takes the height of its lines, a row's label gives way to its
  -- value, and the body is as tall as the lot.
  function view:FitDetail()
    if not view.action then return end
    local w = math.max(1, (view.detailW or DETAIL_MIN) - 2 * PAD - 6)
    dBody:SetWidth(w)
    local function h(fs) return math.max(fh("small"), math.ceil(fs:GetStringHeight() or 0)) end
    -- puts fs at (x, y) from the body's top left (right: from its top right), width wide and as tall as its text
    local function put(fs, x, y, width, right)
      fs:ClearAllPoints()
      fs:SetPoint(right and "TOPRIGHT" or "TOPLEFT", dBody, right and "TOPRIGHT" or "TOPLEFT", right and -x or x, -y)
      fs:SetHeight(0) -- a height left from the last text or width would be measured back; the text sets its own
      fs:SetWidth(width)
      local hh = h(fs)
      fs:SetHeight(hh)
      fs:Show()
      return hh
    end
    dIcon:ClearAllPoints()
    dIcon:SetPoint("TOPLEFT", dBody, "TOPLEFT", 0, 0)
    dIcon:Show()
    dTitle:ClearAllPoints()
    dTitle:SetPoint("TOPLEFT", dBody, "TOPLEFT", ICON + 6, 0)
    dTitle:SetHeight(0)
    dTitle:SetWidth(w - ICON - 6)
    local th = math.max(fh("normal"), math.ceil(dTitle:GetStringHeight() or 0))
    dTitle:SetHeight(th)
    dTitle:Show()
    local y = math.max(ICON, th) + 3
    local listed = (dListed:GetText() or "") ~= ""
    local lw = listed and math.ceil(dListed:GetUnboundedStringWidth() or 0) + 2 or 0
    local lh = listed and put(dListed, 0, y, lw, true) or 0
    dListed:SetShown(listed)
    y = y + math.max(put(dSub, 0, y, w - (listed and lw + 6 or 0)), lh) + 8
    local prev
    for _, it in ipairs(items) do
      if it.k == "head" then
        if prev then y = y + 8 end
        y = y + put(it.fs, 0, y, w) + 3
      elseif it.k == "text" then
        local has = (it.fs:GetText() or "") ~= ""
        it.fs:SetShown(has)
        if has then y = y + put(it.fs, 0, y, w) + 4 end
      else
        local p = it.p
        local vw = math.ceil(p.value:GetUnboundedStringWidth() or 0) + 2
        local lbw = math.max(40, w - vw - 8)
        local hv = put(p.value, 0, y, vw, true)
        local hl = put(p.label, 0, y, lbw)
        local hasSub = (p.sub:GetText() or "") ~= ""
        p.sub:SetShown(hasSub)
        local hs = hasSub and put(p.sub, 0, y + hl, lbw) or 0
        y = y + math.max(hv, hl + hs) + 3
      end
      prev = it.k
    end
    dBody:SetHeight(math.max(1, y))
  end

  -- ## Layout (the detail panel takes 30% of the width, 200 to 270 px)
  -- The gold on hand left of the (?), right of the Min profit box (an empty Invest box plans with all of it), dropped when there is no room.
  local function fitHint()
    local gold = view.gold
    hint:SetText(gold and A.L["%s on hand"]:format(money(gold)) or A.L["Gold on hand unknown"])
    if hint:GetUnboundedStringWidth() > (hint:GetWidth() or 0) then hint:SetText("") end
  end

  -- The summary note (view.noteFull) beside the summary, which stays whole: a bar too narrow for both drops the note to
  -- view.noteShort (what the filters hid, else the Min profit count), then to nothing (amounts in silver and copper, a
  -- large text size). Reset filters, when shown, keeps the right edge and shortens to Reset when the summary needs the room.
  local function fitNote()
    local room = (bar:GetWidth() or 0) - 2 * (PAD + 4) - 12 - sumText:GetUnboundedStringWidth()
    if resetBtn:IsShown() then
      resetBtn:SetLabel(A.L["Reset filters"])
      if resetBtn:GetWidth() + 8 > room then resetBtn:SetLabel(A.L["Reset"]) end
      room = room - resetBtn:GetWidth() - 8
    end
    for _, t in ipairs({ view.noteFull or "", view.noteShort or "", "" }) do
      sumNote:SetText(t)
      if sumNote:GetUnboundedStringWidth() <= room then return end
    end
  end

  -- The banner text (view.bannerFull) in the room left of the button; a text too long drops to view.bannerShort.
  local function fitBanner()
    local room = (banner:GetWidth() or 0) - bannerBtn:GetWidth() - PAD * 2 - 10
    for _, t in ipairs({ view.bannerFull or "", view.bannerShort or "", "" }) do
      bannerText:SetText(t)
      if bannerText:GetUnboundedStringWidth() <= room then return end
    end
  end

  local function layout()
    local gap, bh = S.Compact("gap"), S.theme.btnH
    local nf, sf = fh("normal"), fh("small")
    UI.FitMoneyBox(box, 110)
    UI.FitMoneyBox(minBox, 70)
    local y1 = -math.floor(bh / 2)
    investLabel:ClearAllPoints()
    investLabel:SetPoint("LEFT", f, "TOPLEFT", 2, y1)
    box:ClearAllPoints()
    box:SetPoint("LEFT", investLabel, "RIGHT", 8, 0)
    minLabel:ClearAllPoints()
    minLabel:SetPoint("LEFT", box, "RIGHT", 12, 0)
    minBox:ClearAllPoints()
    minBox:SetPoint("LEFT", minLabel, "RIGHT", 8, 0)
    hint:ClearAllPoints()
    hint:SetPoint("LEFT", minBox, "RIGHT", 12, 0)
    help:ClearAllPoints()
    help:SetPoint("RIGHT", f, "TOPRIGHT", 0, y1)
    hint:SetPoint("RIGHT", help, "LEFT", -8, 0)
    -- the filter row under it: the label, then the flow, which wraps to more lines when it must
    local labelW = math.ceil(filterLabel:GetUnboundedStringWidth()) + 8
    local fw = f:GetWidth() or 0
    local flowH = flow:Fit(fw > 0 and math.max(1, fw - labelW - 2) or 0, { x = labelW + 2, y = bh + gap })
    filterLabel:ClearAllPoints()
    filterLabel:SetPoint("LEFT", f, "TOPLEFT", 2, -(bh + gap + math.floor(math.min(flowH, bh) / 2)))
    local topH = bh + gap + flowH
    local barH = math.max(bh + 8, nf + 14)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(topH + gap))
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -(topH + gap))
    bar:SetHeight(barH)
    sumText:ClearAllPoints()
    sumText:SetPoint("LEFT", bar, "LEFT", PAD + 4, 0)
    resetBtn:ClearAllPoints()
    resetBtn:SetPoint("RIGHT", bar, "RIGHT", -(PAD + 4), 0)
    sumNote:ClearAllPoints()
    if resetBtn:IsShown() then sumNote:SetPoint("RIGHT", resetBtn, "LEFT", -8, 0)
    else sumNote:SetPoint("RIGHT", bar, "RIGHT", -(PAD + 4), 0) end
    sumText:SetPoint("RIGHT", sumNote, "LEFT", -12, 0)
    local top = topH + gap + barH + gap
    det:ClearAllPoints()
    det:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -top)
    det:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    local DETAIL_W = math.floor(math.max(DETAIL_MIN, math.min(DETAIL_MAX, (f:GetWidth() or 0) * 0.3)))
    det:SetWidth(DETAIL_W)
    view.detailW = DETAIL_W
    goBtn:ClearAllPoints()
    goBtn:SetPoint("BOTTOMLEFT", det, "BOTTOMLEFT", PAD, PAD)
    goBtn:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -PAD, PAD)
    dScroll:ClearAllPoints()
    dScroll:SetPoint("TOPLEFT", det, "TOPLEFT", PAD, -PAD)
    dScroll:SetPoint("BOTTOMRIGHT", goBtn, "TOPRIGHT", -6, 6)
    view:FitDetail()
    banner:ClearAllPoints()
    banner:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    banner:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(DETAIL_W + gap), -top)
    banner:SetHeight(bh + 8)
    bannerText:ClearAllPoints()
    bannerText:SetPoint("LEFT", banner, "LEFT", PAD + 2, 0)
    bannerBtn:ClearAllPoints()
    bannerBtn:SetPoint("RIGHT", banner, "RIGHT", -PAD, 0)
    bannerText:SetPoint("RIGHT", bannerBtn, "LEFT", -8, 0)
    list.frame:ClearAllPoints()
    if banner:IsShown() then list.frame:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -gap)
    else list.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top) end
    list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(DETAIL_W + gap), 0)
    view.sf = sf
    fitHint()
    fitNote()
    fitBanner()
  end
  view.layout = layout

  -- ## Settings
  function view:SetHorizon(h)
    UI.Settings().planHorizon = h == "week" and "week" or nil
    self:Refresh()
  end

  -- A tool chip: click toggles it; Shift shows every tool, Ctrl only this one, Alt flips the others (S.ChipClick). Only
  -- the tools of the modules that are on have a chip; the others keep what they were.
  function view:ToggleTool(k)
    local off, on, keys = P.Filters(UI.Settings()).off, {}, {}
    for _, key in ipairs(toolKeys) do
      if P.KindOn(key) then keys[#keys + 1] = key; on[key] = not off[key] end
    end
    S.ChipClick(keys, on, chips, k)
    local now
    for _, key in ipairs(toolKeys) do
      local keep = on[key]
      if keep == nil then keep = not off[key] end
      if not keep then now = now or {}; now[key] = true end
    end
    UI.Settings().planKindsOff = now
    self:Refresh()
  end

  -- Reset filters: every tool on, any confidence. The time (Quick | Week) is a setting of the plan, not a hide: it stays.
  function view:ResetFilters()
    local s = UI.Settings()
    s.planKindsOff, s.planRisk = nil, nil
    self:Refresh()
  end

  -- ## Refresh
  -- Every action in display order: funded rows, the divider, the rest. Sets a.key (selection follows the action).
  local function build(res)
    local rows = {}
    for _, a in ipairs(res.steps) do rows[#rows + 1] = a end
    if #res.rest > 0 then
      local why = P.Blocked(res)
      rows[#rows + 1] = { divider = true, noIcon = true, span = "itemName", text = why == "gold"
        and A.L["Over budget · %d more, needs %s or more"]:format(#res.rest, money(res.cheapest or 0))
        or why == "share" and A.L["Over a quarter of the amount on one item · %d more"]:format(#res.rest)
        or A.L["No bag space · %d more"]:format(#res.rest) }
      for _, a in ipairs(res.rest) do rows[#rows + 1] = a end
    end
    for _, a in ipairs(res.actions) do
      a.itemName = a.itemName or (a.itemID and (A.Market.NameOf(a.itemID) or A.L["Item %s"]:format(a.itemID))) or A.L["Item"]
      local t = a.target or {}
      a.key = table.concat({ a.kind, t.kind or "", tostring(t.itemID or a.itemID or a.itemName), tostring(t.auctionID or t.recipeID or t.key or "") }, "|")
    end
    return rows
  end

  function view:Refresh()
    local s, M = UI.Settings(), A.Modules
    local db, now = A.DB.Get(), time()
    local okG, gold = pcall(GetMoney)
    gold = okG and type(gold) == "number" and gold or nil
    self.gold = gold
    local horizon = P.Horizon(s)
    self.horizon = horizon
    local res = P.Refresh(db, now, { char = U.Char(), range = UI.Range(), settings = s, gold = gold,
      crafts = opts.crafts, buys = opts.buys, picks = opts.picks, searched = opts.searched, de = opts.de, vendor = opts.vendor,
      key = table.concat({ tostring(UI.state.char), tostring(UI.state.ah) }, "|") })
    self.result = res
    local rows = build(res)
    self.rows = rows
    local any = false
    for _, k in ipairs(toolKeys) do any = any or P.KindOn(k) end
    local noScan = M.On("sniper") and opts.scanned and not opts.scanned()
    local idle = res.amount and res.left.gold and res.left.gold > 0 and res.left.gold or nil
    local lim = res.limits
    local minP = P.MinProfit(s, res.amount)
    local why = res.left.why or {}
    local reasons = {}
    for _, t in ipairs({
      { why.gold, A.L["%d over what is left"] }, { why.share, A.L["%d over a quarter of the amount on one item"] },
      { why.slots, A.L["%d with no bag space"] }, { res.hidden, A.L["%d hidden by filters"] },
      { minP and res.small, A.L["%d under Min profit %s"], minP and money(minP) },
      { res.cheap, A.L["%d costing under %s"], money(lim.minCost) },
      { res.dropped, A.L["%d under %s return"], pct(P.MIN_RETURN) },
      { res.noData, A.L["%d with prices too thin or unsteady"] } }) do
      if (t[1] or 0) > 0 then reasons[#reasons + 1] = t[2]:format(t[1], t[3]) end
    end
    local unused = idle and A.L["%s unused: "]:format(money(idle))
      .. (#reasons > 0 and table.concat(reasons, " · ") or A.L["no other deal found"]) or nil
    local scanHint = A.L["Scan the AH in Sniper for live listings"]
    view.bannerFull = unused and (noScan and (unused .. " · " .. scanHint) or unused) or A.L["Scan the AH in Sniper to find buys"]
    view.bannerShort = unused or scanHint
    banner:SetShown(any and (idle or noScan) and true or false)
    local rawMin = tonumber(s.planMinProfit)
    minBox.shown = rawMin and rawMin >= 0 and U.PlainMoney(rawMin) or ""
    minBox.edit.placeholder:SetText(U.PlainMoney(lim.minProfit))
    local invest, default = P.Invest(s), P.Budget(gold)
    box.shown = invest and U.PlainMoney(invest) or ""
    box.edit.placeholder:SetText(default and U.PlainMoney(default) or "0g")
    local filters = P.Filters(s)
    local firstTool, allOff = nil, true
    for _, k in ipairs(toolKeys) do
      local shown = P.KindOn(k) and true or false
      chips[k]:SetShown(shown)
      chips[k]:SetLabel(string.format("%s %d", KINDS[k].chip, res.kinds[k] or 0))
      chips[k]:SetSelected(not filters.off[k])
      toolItems[k].lead, toolItems[k].rule = nil, nil
      if shown then
        firstTool = firstTool or k
        if not filters.off[k] then allOff = false end
      end
    end
    if firstTool then toolItems[firstTool].lead, toolItems[firstTool].rule = 8, toolRule else toolRule:Hide() end
    allOff = allOff and firstTool ~= nil
    riskMenu.Update()
    riskMenu.frame:SetSelected(filters.risk ~= nil)
    resetBtn:SetShown(any and P.FiltersOn(filters) and true or false)
    layout()
    fitBanner()
    -- top row
    quick:SetSelected(horizon == "quick")
    week:SetSelected(horizon == "week")
    if not box.edit:HasFocus() then box:SetText(box.shown) end
    if not minBox.edit:HasFocus() then minBox:SetText(minBox.shown) end
    -- summary and table
    local amount, T = res.amount and res.amount + res.freed, res.totals -- the gold vendor sales free counts in (FAL-688)
    local msg, listMsg, listReason
    if not any then
      msg = A.L["Plan uses Sniper, Crafts, Disenchant, Vendor, Cooldowns, Crates and Bags. Turn one on to start."]
      listMsg = msg
    elseif amount and amount <= 0 then
      msg, listMsg = A.L["Type how much gold to invest."], A.L["Type how much gold to invest."]
    elseif #res.steps == 0 and #res.rest > 0 then
      local why = P.Blocked(res)
      msg = why == "gold" and A.L["Nothing fits %s. The cheapest action costs %s."]:format(money(amount or 0), money(res.cheapest or 0))
        or why == "share" and A.L["Nothing fits %s: every action would put more than a quarter of it on one item."]:format(money(amount or 0))
        or A.L["Nothing fits: no bag space left."]
    elseif #res.steps == 0 and #res.rest == 0 and allOff and res.hidden == 0 then
      msg = A.L["Every tool is turned off in the filters. Turn one on, or reset the filters, to see the plan."]
      listMsg = msg
    elseif #res.steps == 0 and #res.rest == 0 and res.hidden > 0 then
      msg = A.L["Every action is hidden by the filters (%d). Reset the filters to see the plan."]:format(res.hidden)
      listMsg = msg
    elseif #res.steps == 0 and A.DEDeals.Pending() then
      msg = A.L["Looking through Auctionator's prices for deals..."]
      listMsg = msg
    elseif #res.steps == 0 then
      -- nothing pays: a quip in the list, under it what was left out, or where new buys come from, when the banner does
      -- not show it already, and how to see smaller deals
      msg, listMsg = A.L["Nothing to do right now"], S.Quip()
      local lines = {}
      if not banner:IsShown() then
        lines[1] = #reasons > 0 and table.concat(reasons, " \194\183 ") or A.L["Scan the AH in Sniper to find buys"]
      end
      if res.small > 0 then lines[#lines + 1] = A.L["Lower Min profit to see smaller deals (now %s)."]:format(money(minP)) end
      listReason = #lines > 0 and table.concat(lines, "\n") or nil
    end
    modulesLink:SetShown(not any)
    if msg then
      sumText:SetText(S.Color(msg, "muted"))
      view.noteFull, view.noteShort = nil, nil
      if listMsg then rows = {}; self.rows = rows end
    else
      local back = T.gold + T.net
      local label = P.WindowRange(res.steps, P.Hours(horizon))
      sumText:SetText(A.L["%s%s in, %s back within %s · %s%s · %s"]:format(money(T.gold), idle and (" " .. A.L["of %s"]:format(money(amount))) or "",
        money(math.floor(back + 0.5)), label, S.Signed(math.floor(T.net + 0.5)), T.gold > 0 and (" (" .. pct(T.net / T.gold) .. ")") or "",
        (#res.steps == 1 and A.L["%s action"] or A.L["%s actions"]):format(#res.steps))
        .. (res.freed > 0 and S.Color(" · " .. A.L["%s freed"]:format(money(res.freed)), "muted") or ""))
      local why = res.dropped > 0 and A.L["%d under %s return"]:format(res.dropped, pct(P.MIN_RETURN))
        or A.L["Expected: each profit weighted by its sell chance"]
      local hid = res.hidden > 0 and A.L["%d hidden by filters"]:format(res.hidden) or nil
      local small = res.small > 0 and A.L["%d under Min profit %s"]:format(res.small, money(minP)) or nil
      local noData = res.noData > 0 and A.L["%d with prices too thin or unsteady"]:format(res.noData) or nil
      local scaled = amount and amount < P.BANKROLL and A.L["Scaled to %s: trade cost %s, min cost %s, default Min profit %s"]:format(
        money(amount or 0), money(lim.trade), money(lim.minCost), money(lim.minProfit)) or nil
      local parts = {}
      for _, t in ipairs({ hid or false, small or false, noData or false, scaled or false, why }) do if t then parts[#parts + 1] = t end end
      view.noteFull, view.noteShort = table.concat(parts, " · "), hid or small or noData or scaled
    end
    fitNote()
    list:SetEmptyText(listMsg or "", listReason)
    -- a cooldown's name ("<recipe> on <character>") is long: with one in the table the rows are two lines tall and the
    -- Item column wraps its names instead of cutting them (FAL-517)
    local tall = false
    for _, a in ipairs(rows) do if a.kind == "cooldown" then tall = true; break end end
    list:SetTall(tall)
    list:SetRows(rows)
    -- the selection follows the action (kind + target); it goes when the action left the plan
    local sel
    for _, a in ipairs(rows) do if a.key and a.key == self.sel then sel = a; break end end
    self.sel = sel and sel.key or nil
    list:RefreshSelection()
    self:ShowDetail(sel)
  end

  -- a finished Recommended walk brings new picks: the plan shows them when the page is open
  if A.SniperPicks and A.SniperPicks.Subscribe then
    A.SniperPicks.Subscribe(function() if f:IsVisible() then view:Refresh() end end)
  end

  -- a closed window does no work: the page refreshes (and lays out) the plan when it opens
  f:SetScript("OnSizeChanged", function() if f:IsVisible() then layout() end end)
  S.OnRelayout(function() if f:IsVisible() then view:Refresh() end end)
  return view
end
