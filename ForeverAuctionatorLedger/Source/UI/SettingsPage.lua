-- The Settings page: a full page in the ledger view (opened by the cog button, shift-click on the minimap
-- button, /ahl options). Master-detail like Stats: sections on the left (role "side"), the selected
-- section's controls on the right (role "main") with the two reset buttons below. Every control writes
-- straight to AHLEDGER_DB.settings and applies live; the selected section is settings.settingsSection.
-- The Blizzard Options page (UI/Options.lua) is only a small launcher.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local SE = A.Settings
local Q, IS, T, M = A.Query, A.ItemStats, A.Tooltip, A.Market

local CONTENT_W = 500 -- controls area width
local LABEL_W = 210   -- label column; controls start here
local CONTROL_W = CONTENT_W - LABEL_W
local LEFT_W, LIST_ROW, PAD = 230, 36, 14
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function st() return A.DB.Get().settings end

-- ## Rows -----------------------------------------------------------------------

local Body = {}
Body.__index = Body
local function newBody(frame, page) return setmetatable({ f = frame, y = 0, page = page, reg = page.reg, refresh = page.refresh }, Body) end

-- Wrapped text at the current row. Returns the font string; the row grows by its height.
function Body:text(str, font, x, w, color)
  local fs = S.Text(self.f, font or S.FONT, "LEFT", color)
  fs:SetWordWrap(true)
  fs:SetWidth(w or (CONTENT_W - x))
  fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, self.y)
  fs:SetText(str)
  return fs
end

function Body:note(str, color)
  local fs = self:text(str, S.FONT_SMALL, 2, CONTENT_W - 4, color or C.muted)
  self.y = self.y - (fs:GetStringHeight() + 8)
  return fs
end

-- Row label in the left column, vertically aligned with a control of height h.
function Body:label(str, h)
  local fs = S.Text(self.f, S.FONT, "LEFT")
  fs:SetWordWrap(true)
  fs:SetWidth(LABEL_W - 12)
  fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", 2, self.y - math.max(0, (h or 22) / 2 - 7))
  fs:SetText(str)
  return fs
end

function Body:check(label, get, set, enabled, indent)
  indent = indent or 0
  local cb = S.Check(self.f, label, function(c)
    c:SetChecked(not c:GetChecked())
    set(c:GetChecked())
    self.refresh()
  end, S.FONT, CONTENT_W - indent)
  cb:SetPoint("TOPLEFT", self.f, "TOPLEFT", indent, self.y)
  self.reg(function()
    cb:SetChecked(get() and true or false)
    if enabled then
      local on = enabled() and true or false
      cb:SetEnabled(on); cb:SetAlpha(on and 1 or 0.45)
    end
  end)
  self.y = self.y - math.max(28, cb:GetHeight() + 6)
  return cb
end

-- Label on the left, skin dropdown (a button that opens the menu) in the control column.
function Body:dropdown(label, items, get, set)
  local lbl = self:label(label, 26)
  local list = type(items) == "function" and items or function() return items end
  local dd = S.Dropdown(self.f, { width = CONTROL_W - 20, items = list, get = get,
    set = function(v) set(v); self.refresh() end })
  dd.frame:SetPoint("TOPLEFT", self.f, "TOPLEFT", LABEL_W - 4, self.y)
  self.reg(dd.Update)
  self.y = self.y - math.max(34, lbl:GetStringHeight() + 14)
  return dd
end

-- Small field in the skin's input style: numeric (4 digits), or text (24 letters) when text is true.
local function field(parent, w, text)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 22)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  S.SetColor(f.bg, C.field)
  f.edge = S.Border(f, C.fieldEdge)
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 6, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 0)
  e:SetFontObject(S.Fonts.base)
  e:SetAutoFocus(false)
  e:SetNumeric(not text)
  e:SetMaxLetters(text and 24 or 4)
  f.edit = e
  return f
end

function Body:number(label, get, set)
  local lbl = self:label(label, 22)
  local box = field(self.f, 70)
  box:SetPoint("TOPLEFT", self.f, "TOPLEFT", LABEL_W, self.y)
  local eb = box.edit
  local function commit(e)
    local n = tonumber(e:GetText())
    if n then set(n) end
    self.refresh()
  end
  eb:SetScript("OnEnterPressed", function(e) commit(e); e:ClearFocus() end)
  eb:SetScript("OnEditFocusLost", commit)
  eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  eb:HookScript("OnEditFocusGained", function() box.edge.SetColor(C.gold) end)
  eb:HookScript("OnEditFocusLost", function() box.edge.SetColor(C.fieldEdge) end)
  self.reg(function() if not eb:HasFocus() then eb:SetText(tostring(get())) end end)
  self.y = self.y - math.max(32, lbl:GetStringHeight() + 12)
end

-- Label on the left, text field in the control column; set(text) runs on Enter or when the field loses focus.
function Body:textField(label, get, set)
  local lbl = self:label(label, 22)
  local box = field(self.f, 150, true)
  box:SetPoint("TOPLEFT", self.f, "TOPLEFT", LABEL_W, self.y)
  local eb = box.edit
  local function commit(e) set(e:GetText()); self.refresh() end
  eb:SetScript("OnEnterPressed", function(e) e:ClearFocus() end)
  eb:SetScript("OnEditFocusLost", commit)
  eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  eb:HookScript("OnEditFocusGained", function() box.edge.SetColor(C.gold) end)
  eb:HookScript("OnEditFocusLost", function() box.edge.SetColor(C.fieldEdge) end)
  self.reg(function() if not eb:HasFocus() then eb:SetText(get() or "") end end)
  self.y = self.y - math.max(32, lbl:GetStringHeight() + 12)
end

-- Row of equal chips across the control column; one is selected. options = { {key=, label=}, ... }.
function Body:segments(label, options, get, set)
  local lbl = label and self:label(label, 24)
  local n, gap = #options, 4
  local x0, w = 0, CONTENT_W
  if label then x0, w = LABEL_W, CONTROL_W end
  local bw = math.floor((w - gap * (n - 1)) / n)
  local btns = {}
  for i, o in ipairs(options) do
    local b = S.Button(self.f, o.label, bw, 24, function() set(o.key); self.refresh() end)
    b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x0 + (i - 1) * (bw + gap), self.y)
    btns[o.key] = b
  end
  self.reg(function()
    local cur = get()
    for key, b in pairs(btns) do b:SetSelected(key == cur) end
  end)
  self.y = self.y - math.max(32, lbl and (lbl:GetStringHeight() + 12) or 0)
end

-- One button per row that cycles through the options: a click goes to the next, a right-click to the previous,
-- both wrap. The button shows the current option and is as wide as the widest label, so the column lines up;
-- the row label sits on the left (bright when the option is on, dim when it is off: offKey) and the button
-- in a right-aligned column, with a thin rule under the row.
-- options = { {key=, label=}, ... }. Returns the button.
function Body:cycle(label, options, get, set, offKey)
  local rh = S.RowH(24)
  local n = #options
  local function index()
    local cur = get()
    for i, o in ipairs(options) do if o.key == cur then return i end end
    return 1
  end
  local btn
  btn = S.Button(self.f, options[1].label, 60, rh, function(_, mouse)
    local i = index() + (mouse == "RightButton" and -1 or 1)
    set(options[(i - 1) % n + 1].key)
    self.refresh()
  end)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local function fit()
    local w = 0
    for _, o in ipairs(options) do
      btn.fs:SetText(o.label)
      w = math.max(w, (btn.fs.GetUnboundedStringWidth and btn.fs:GetUnboundedStringWidth() or btn.fs:GetStringWidth() or 0))
    end
    btn:SetWidth(math.ceil(w) + 24)
    btn:SetText(options[index()].label)
  end
  fit()
  S.OnTextSize(fit)
  btn:SetPoint("TOPRIGHT", self.f, "TOPRIGHT", 0, self.y)
  local lbl = S.Text(self.f, S.FONT, "LEFT")
  lbl:SetWordWrap(false)
  lbl:SetPoint("LEFT", self.f, "LEFT", 0, 0)
  lbl:SetPoint("RIGHT", btn, "LEFT", -10, 0)
  lbl:SetPoint("TOP", btn, "TOP", 0, 0)
  lbl:SetPoint("BOTTOM", btn, "BOTTOM", 0, 0)
  local rule = S.Divider(self.f, C.dim, 0.35)
  rule:SetPoint("TOPLEFT", self.f, "TOPLEFT", 0, self.y - rh - 4)
  rule:SetPoint("TOPRIGHT", self.f, "TOPRIGHT", 0, self.y - rh - 4)
  lbl:SetText(label)
  btn:SetScript("OnEnter", function(self_)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self_, "ANCHOR_RIGHT")
    GameTooltip:SetText(label)
    local cur = index()
    for i, o in ipairs(options) do
      if i == cur then GameTooltip:AddLine("> " .. o.label, C.gold[1], C.gold[2], C.gold[3])
      else GameTooltip:AddLine("   " .. o.label, 0.8, 0.8, 0.8) end
    end
    GameTooltip:AddLine("Click: next. Right-click: previous.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  local function look()
    local on = options[index()].key ~= offKey
    btn:SetText(options[index()].label)
    btn:SetSelected(on)
    local c = on and C.text or C.dim
    lbl:SetTextColor(c[1], c[2], c[3])
  end
  self.reg(look)
  S.OnSkin(look)
  self.y = self.y - rh - 9
  return btn
end

function Body:button(label, onClick)
  local b = S.Button(self.f, label, CONTROL_W + 40, 24, onClick)
  b:SetPoint("TOPLEFT", self.f, "TOPLEFT", 0, self.y)
  self.y = self.y - 34
  return b
end

function Body:gap(n) self.y = self.y - n end

-- A child frame at the current row that the rows after it build into (the returned body), so the block can
-- be shown, hidden or moved as one. The parent's row position does not advance: add the block's height to
-- the parent's y once it is built.
function Body:group()
  local g = CreateFrame("Frame", nil, self.f)
  g:SetSize(CONTENT_W, 1)
  g:SetPoint("TOPLEFT", self.f, "TOPLEFT", 0, self.y)
  return setmetatable({ f = g, y = 0, page = self.page, reg = self.reg, refresh = self.refresh }, Body), g
end

-- ## Sections -------------------------------------------------------------------

local function buildSections(add)
  -- Display ---------------------------------------------------------------------
  add("display", function(b)
    local skins = {}
    for _, k in ipairs(A.DB.SKIN_KEYS) do skins[#skins + 1] = { value = k, text = UI.Themes[k].label } end
    b:dropdown("Skin", skins, function() return st().skin or A.DB.DEFAULT_SKIN end, function(v)
      st().skin = v
      if S.theme.name ~= v then S.SetTheme(v) end
    end)
    local scales = {}
    for _, c in ipairs(SE.SCALES) do scales[#scales + 1] = { value = c, text = string.format("%d%%", math.floor(c * 100 + 0.5)) } end
    b:dropdown("Scale", scales, function() return SE.Scale(st()) end, function(v)
      SE.SetScale(st(), v)
      UI.ApplyScale()
    end)
    local sizes = {}
    for _, t in ipairs(SE.TEXT_SIZES) do sizes[#sizes + 1] = { key = t.key, label = t.label } end
    b:segments("Text size", sizes, function() return SE.TextSize(st()).key end, function(key)
      SE.SetTextSize(st(), key)
      S.ApplyTextSize(SE.TextOffset(st()))
      UI.RebuildSettings()
      A.Data.Changed()
    end)
  end)

  -- General (both modes) -------------------------------------------------------------
  -- "Opens on" belongs to Ledger mode (Goblinomics always opens on the Ledger page): it is a group of its own that is
  -- hidden in Goblinomics mode, and the rows below move up under it, so no gap is left.
  add("general", function(b, sec)
    local top, topFrame = b:group()
    -- the ledger pages: Goblinomics always opens on the Ledger page, so this is the page Ledger mode opens on
    local function pages()
      local list = {}
      for _, t in ipairs(UI.PAGES) do
        if not t.pro and A.Modules.PageOn(t.key) then list[#list + 1] = { value = t.name, text = t.label } end
      end
      return list
    end
    local opens = top:dropdown("Opens on (Ledger mode)", pages, function()
      local v = st().defaultTab
      for _, t in ipairs(UI.PAGES) do
        if not t.pro and A.Modules.PageOn(t.key) and t.name == UI.PageKey(v or "") then return v end
      end
      return "ledger"
    end, function(v) st().defaultTab = v end)
    opens.frame.isOpensOn = true
    local topH = -top.y
    b.y = b.y - topH
    local rest, restFrame = b:group()
    local ranges = {}
    for _, r in ipairs(M.RANGES) do ranges[#ranges + 1] = { value = r.key, text = r.full or r.label } end
    rest:dropdown("Time range", ranges, UI.Range, function(v) UI.SetRange(v); A.Data.Changed() end)
    local goalNote = rest:text("", S.FONT_SMALL, 2, CONTENT_W - 4, C.muted)
    rest.reg(function()
      local g = st().goldGoal
      goalNote:SetText("Gold goal on the Ledger page: " .. (g and A.Util.Money(g) or "not set") .. ". Also /ahl goal <gold|clear>.")
    end)
    rest.y = rest.y - 30
    rest:button("Set gold goal...", function() StaticPopup_Show("AHLEDGER_SET_GOAL") end)
    rest:check("Include transfers between my characters in gold totals",
      function() return st().includeTransfers == true end, function(v) st().includeTransfers = v and true or nil; A.Data.Changed() end)
    rest:check("Flips: match a sale only to purchases by the same character",
      function() return st().flipsSameChar == true end, function(v) st().flipsSameChar = v and true or nil; A.Data.Changed() end)
    local restH = -rest.y
    b.y = b.y - restH
    b.reg(function()
      local ledger = not A.Mode.Pro()
      topFrame:SetShown(ledger)
      restFrame:ClearAllPoints()
      restFrame:SetPoint("TOPLEFT", b.f, "TOPLEFT", 0, ledger and -topH or 0)
      sec.setHeight(restH + (ledger and topH or 0) + 4)
    end)
  end)

  -- Profiles ----------------------------------------------------------------------
  -- One row per profile (A.Profiles.List: the active one first). Use switches live; the active row has no Use or Delete.
  add("profiles", function(b, sec)
    local P = A.Profiles
    b:note("Each profile has its own settings: mode, modules, skin, watch groups and the rest. Records, prices and the snipe list are shared.")
    b:button("New blank profile...", function() StaticPopup_Show("AHLEDGER_NEW_PROFILE", nil, nil, "blank") end)
    b:button("New copy of this profile...", function() StaticPopup_Show("AHLEDGER_NEW_PROFILE", nil, nil, "copy") end)
    local MAX, ROW_H = 12, 28
    local top = b.y
    local rows = {}
    for i = 1, MAX do
      local r = CreateFrame("Frame", nil, b.f)
      r:SetSize(CONTENT_W, ROW_H)
      r:SetPoint("TOPLEFT", b.f, "TOPLEFT", 0, top - (i - 1) * ROW_H)
      r.name = S.Text(r, S.FONT, "LEFT")
      r.name:SetPoint("LEFT", r, "LEFT", 2, 0)
      r.name:SetWidth(250)
      r.name:SetWordWrap(false)
      r.del = S.Button(r, "Delete", 70, 22, function() StaticPopup_Show("AHLEDGER_DELETE_PROFILE", r.profile, nil, r.profile) end)
      r.del:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      r.ren = S.Button(r, "Rename", 70, 22, function() StaticPopup_Show("AHLEDGER_RENAME_PROFILE", r.profile, nil, r.profile) end)
      r.ren:SetPoint("RIGHT", r.del, "LEFT", -4, 0)
      r.use = S.Button(r, "Use", 60, 22, function() UI.SwitchProfile(r.profile) end)
      r.use:SetPoint("RIGHT", r.ren, "LEFT", -4, 0)
      r:Hide()
      rows[i] = r
    end
    local more = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
    more:SetWidth(CONTENT_W - 4)
    b.reg(function()
      local list = P.List()
      local shown = math.min(#list, MAX)
      for i, r in ipairs(rows) do
        local name = list[i]
        r:SetShown(name ~= nil)
        r.profile = name
        if name then
          local active = i == 1
          r.name:SetText(active and (name .. "  " .. S.Color("(active)", "gold")) or name)
          r.use:SetShown(not active)
          r.del:SetShown(not active)
        end
      end
      more:ClearAllPoints()
      more:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, top - shown * ROW_H - 2)
      more:SetText(#list > MAX and string.format("%d more profiles not listed. /ahl profile lists them all.", #list - MAX) or "")
      sec.setHeight(-top + shown * ROW_H + 22)
    end)
    b.y = top - ROW_H - 22
  end)

  -- Modules (both modes) --------------------------------------------------------------
  -- One switch per module (A.Modules.LIST) in three groups, each with a dim note under it: what the module is and what
  -- relies on it. A module that is on and uses one that is off adds what it loses (A.Modules.Lost), in orange; the
  -- module that is off lists what the modules on lose to it (A.Modules.Effects). Every switch is live: nothing needs
  -- a /reload. The rows are stacked again after every change because the notes change height.
  add("modules", function(b, sec)
    local Mod = A.Modules
    local NOTE_X = 22 -- the note lines up with the switch's label
    local rows = {}
    for _, g in ipairs(Mod.GROUPS) do
      local head = S.Text(b.f, S.FONT_NORMAL, "LEFT", C.accent)
      head:SetText(g.label)
      local row = { head = head }
      if g.key == "tools" then
        row.hint = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
        row.hint:SetWordWrap(true)
        row.hint:SetWidth(CONTENT_W - 4)
        row.hint:SetText("Goblinomics mode is off. These tools show in its trading row once it is on.")
      end
      rows[#rows + 1] = row
      for _, m in ipairs(Mod.LIST) do
        if m.group == g.key then
          local cb = S.Check(b.f, m.label, function(c)
            Mod.Set(m.key, not Mod.On(m.key))
            b.refresh()
          end, S.FONT, CONTENT_W)
          local note = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
          note:SetWordWrap(true)
          note:SetWidth(CONTENT_W - NOTE_X - 4)
          rows[#rows + 1] = { m = m, cb = cb, note = note }
        end
      end
    end
    b.reg(function()
      local y, pro = 0, A.Mode.Pro()
      for _, r in ipairs(rows) do
        if r.head then
          if y < 0 then y = y - 8 end
          r.head:ClearAllPoints()
          r.head:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, y)
          y = y - 24
          if r.hint then
            r.hint:SetShown(not pro)
            if not pro then
              r.hint:ClearAllPoints()
              r.hint:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, y)
              y = y - (r.hint:GetStringHeight() + 6)
            end
          end
        else
          local on = Mod.On(r.m.key)
          r.cb:SetChecked(on)
          r.cb:ClearAllPoints()
          r.cb:SetPoint("TOPLEFT", b.f, "TOPLEFT", 0, y)
          y = y - r.cb:GetHeight()
          local extra = Mod.Lost(r.m.key) or Mod.Effects(r.m.key)
          r.note:SetText(extra and (r.m.note .. "\n" .. S.Color(extra, "orange")) or r.m.note)
          r.note:ClearAllPoints()
          r.note:SetPoint("TOPLEFT", b.f, "TOPLEFT", NOTE_X, y)
          y = y - (r.note:GetStringHeight() + 10)
        end
      end
      sec.setHeight(-y + 4)
    end)
  end)

  -- Alerts (both modes) ---------------------------------------------------------------
  add("alerts", function(b)
    local ME = A.MailExpiry
    local mailDays = {}
    for _, n in ipairs(ME.DAYS_CHOICES) do mailDays[#mailDays + 1] = { value = n, text = n == 1 and "1 day" or (n .. " days") } end
    b:dropdown("Mail warning: expiring within", mailDays, function() return ME.Days(st()) end,
      function(v) st().mailExpiryDays = v end)
    b:check("Summary after collecting mail (what sold, came back or was won, and the gold it brought)",
      function() return A.MailSummary.Enabled(st()) end, function(v) st().mailSummary = v and true or false end)
    b:button("Reset the summary's position", function() UI.MailToast.ResetPosition() end)
    b:gap(4)
    b:check("Answer !pc price checks in chat (whispers, party and raid; /ahl pc on | off)",
      function() return A.PriceCheck.Enabled(st()) end, function(v) st().priceCheck = v and true or nil end)
    b:check("Debug messages in chat (off keeps chat quiet; /ahl log lists the debug log either way)",
      function() return st().debug == true end, function(v) st().debug = v and true or false end)
  end)

  -- Mail helper (both modes) ------------------------------------------------------------
  add("mail", function(b)
    local MH = A.MailHelper
    b:note("At the mailbox, a panel beside the Send Mail tab fills a mail with the bag items of a category for its alt; "
      .. "you press Send. An item goes with a category when your bag addon files it under a category (Bagnon: a rule) "
      .. "whose name holds the word. Turn the panel off in Settings > Modules.")
    local function alts()
      local list = { { value = "", text = "None" } }
      for _, name in ipairs(MH.Alts(A.DB.Get())) do list[#list + 1] = { value = name, text = name } end
      return list
    end
    for i, rt in ipairs(MH.ROUTES) do
      b:textField(rt.label .. " category word", function() return MH.Word(i) end,
        function(v) MH.SetWord(i, v); UI.RefreshMailHelper() end)
      b:dropdown(rt.label .. " items go to", alts, function() return MH.Alt(i) or "" end,
        function(v) MH.SetAlt(i, v); UI.RefreshMailHelper() end)
    end
    b:check("With no bag addon, the sell verdict picks: items best posted go to the AH alt, items best disenchanted to the enchanter",
      function() return MH.Fallback() end, function(v) MH.SetFallback(v); UI.RefreshMailHelper() end)
    local function found()
      local src = MH.Source()
      return src and ("Found: " .. MH.SOURCE_LABEL[src] .. ".") or "No bag addon found (BetterBags, Baganator or Bagnon)."
    end
    local foundNote = b:note(found())
    b.reg(function() foundNote:SetText(found()) end)
    b:button("Put the panel back beside the mail frame", function() UI.ResetMailHelperPosition() end)
  end)

  -- Goblinomics (listed only in Goblinomics mode): three sub-tabs, one group of rows each ---------
  add("goblinomics", function(b, sec)
    local tabs = {}
    for _, t in ipairs(SE.GOBLIN_TABS) do tabs[#tabs + 1] = { key = t.key, label = t.label } end
    b:segments(nil, tabs, function() return SE.GoblinTab(st().settingsGoblinTab) end,
      function(key) st().settingsGoblinTab = key end)
    local groups, heights = {}, {}
    local function tab(key, fill)
      local g, frame = b:group()
      fill(g)
      groups[key], heights[key] = frame, -g.y
    end

    tab("sniper", function(g)
      local snipePcts = {}
      for _, v in ipairs(UI.SNIPER_PCT_CHOICES) do snipePcts[#snipePcts + 1] = { value = v, text = string.format("%.0f%%", v * 100) } end
      g:dropdown("Default buy price (% of market value)", snipePcts, function() return A.Sniper.DefaultPct() end,
        function(v) st().sniperDefaultPct = v; A.Data.Changed() end)
      local budgets = { { value = 0, text = "Gold on hand" } }
      for _, gold in ipairs({ 100, 500, 1000, 5000, 10000, 50000 }) do budgets[#budgets + 1] = { value = gold * 10000, text = gold .. "g" } end
      g:dropdown("Buy list budget", budgets, function() return st().sniperBudget or 0 end,
        function(v) st().sniperBudget = v > 0 and v or nil; A.Data.Changed() end)
      local ages = { { value = 0, text = "Never" } }
      for _, d in ipairs({ 1, 2, 3, 7, 14 }) do ages[#ages + 1] = { value = d, text = d .. (d == 1 and " day" or " days") } end
      g:dropdown("My list: max Auctionator price age", ages, function() return A.Sniper.MaxAgeDays() end,
        function(v) st().sniperMaxAgeDays = v; A.Data.Changed() end)
      g:check("Show low-trust (risky) listings",
        function() return A.Trust.ShowRisky(st()) end, function(v) st().sniperShowRisky = v or nil; A.Data.Changed() end)
      g:check("Mouse wheel over the results buys (up) or skips (down)",
        function() return st().sniperWheel ~= false end,
        function(v) st().sniperWheel = v and true or false; A.Data.Changed() end)
      local reserves, have = { { value = 0, text = "Nothing" } }, A.Plan.Reserve(st())
      local picks = { 10, 50, 100, 250, 500, 1000, 2500, 5000, 10000 }
      for _, gold in ipairs(picks) do reserves[#reserves + 1] = { value = gold * 10000, text = gold .. "g" } end
      local listed = false
      for _, r in ipairs(reserves) do if r.value == have then listed = true end end
      if not listed then -- a reserve typed in an older version stays choosable
        reserves[#reserves + 1] = { value = have, text = A.Util.CoinsShort(have) }
        table.sort(reserves, function(a, b) return a.value < b.value end)
      end
      g:dropdown("Gold to keep back (Plan starts at your gold less this)", reserves, function() return A.Plan.Reserve(st()) end,
        function(v) st().planReserve = v > 0 and v or nil; A.Data.Changed() end)
    end)

    tab("picks", function(g)
      local Picks = A.SniperPicks
      local function choices(list, text)
        local out = {}
        for _, v in ipairs(list) do out[#out + 1] = { value = v, text = text(v) } end
        return out
      end
      g:dropdown("Min listed per day", choices(Picks.VOLUME_CHOICES, tostring),
        function() return Picks.MinVolume(st()) end, function(v) st().sniperMinVolume = v; A.Data.Changed() end)
      g:dropdown("Min profit per unit (after the AH cut)", choices(Picks.PROFIT_CHOICES, A.Util.CoinsShort),
        function() return Picks.MinProfit(st()) end, function(v) st().sniperMinProfit = v; A.Data.Changed() end)
      g:dropdown("Don't buy above (units held, all characters)", choices(Picks.CAP_CHOICES, function(v) return v == 0 and "Off" or tostring(v) end),
        function() return Picks.StockCap(st()) end, function(v) st().sniperStockCap = v; A.Data.Changed() end)
      g:dropdown("Recommendations searched per scan", choices(Picks.SCAN_CHOICES, tostring),
        function() return Picks.ScanTop(st()) end, function(v) st().sniperScanTop = v; A.Data.Changed() end)
    end)

    tab("crafts", function(g)
      local batches = {}
      for _, n in ipairs(A.Crafting.BATCHES) do batches[#batches + 1] = { value = n, text = tostring(n) } end
      g:dropdown("Crafts per shopping list", batches, function() return A.Crafting.Batch(st()) end,
        function(v) st().craftBatch = v; A.Data.Changed() end)
    end)

    tab("vendor", function(g)
      local margins = {}
      for _, v in ipairs(A.VendorDeals.MARGIN_CHOICES) do margins[#margins + 1] = { value = v, text = string.format("%.0f%%", v * 100) } end
      g:dropdown("Use-then-vendor margin", margins, function() return A.VendorDeals.Margin() end,
        function(v) st().vendorMargin = v; A.Data.Changed() end)
      g:check("List gear to use then vendor", function() return A.VendorDeals.GearOn() end,
        function(v) st().vendorGear = v and true or false; A.Data.Changed() end)
      g:check("Post hint: price points from your own outcomes (sell chance and expected net per posting)",
        function() return st().priceAdvice ~= false end, function(v) st().priceAdvice = v and true or false; UI.RefreshAHPanel() end)
    end)

    local tabsH, tallest = -b.y, 0
    for _, h in pairs(heights) do tallest = math.max(tallest, h) end
    b.y = b.y - tallest
    b.reg(function()
      local cur = SE.GoblinTab(st().settingsGoblinTab)
      for key, frame in pairs(groups) do frame:SetShown(key == cur) end
      sec.setHeight(tabsH + heights[cur] + 4)
    end)
  end)

  -- Integrations ----------------------------------------------------------------
  add("integrations", function(b)
    -- Addon heading: name on the left, install state on the right, a muted line on what we use it for.
    local function addon(title, name, uses, loadedExtra)
      local state, version = SE.AddonStatus(name, loadedExtra)
      local label, color = "Not installed", C.muted
      if state == "loaded" then label, color = "Loaded" .. (version and (" " .. version) or ""), C.green
      elseif state == "installed" then label, color = "Installed, not loaded", C.orange end
      local head = S.Text(b.f, S.FONT_NORMAL, "LEFT", C.accent)
      head:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, b.y)
      head:SetText(title)
      local st2 = S.Text(b.f, S.FONT, "RIGHT", color)
      st2:SetPoint("TOPRIGHT", b.f, "TOPLEFT", CONTENT_W - 2, b.y - 1)
      st2:SetText(label)
      b.y = b.y - 22
      b:note(uses)
      return state
    end

    addon("Auctionator", "Auctionator", "Required. Prices, price history and shopping lists.",
      function() return A.History and A.History.Available() end)
    local ap = b:button("Import posting history", function() A.AuctionatorPosts.Run() end)
    local function apState()
      local ok = A.AuctionatorPosts.Available()
      ap:SetEnabled(ok and not A.AuctionatorPosts.running)
    end
    b.reg(apState)
    ap:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      local ok, why = A.AuctionatorPosts.Available()
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Import posting history")
      GameTooltip:AddLine("Adds the posts Auctionator remembers (item, quantity, unit price, time) as past postings. "
        .. "They have no known outcome, so they stay out of sale rates, expiries and active listings; they feed price history and post hints.", 1, 1, 1, true)
      if not ok then GameTooltip:AddLine(why, 1, 0.4, 0.4, true) end
      GameTooltip:Show()
    end)
    ap:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:gap(10)

    local MC = A.Mastercraft
    addon("Mastercraft", MC.NAME, "Optional. Known recipes and material costs for Crafts.",
      MC.Installed)
    b:check("Use Mastercraft data",
      function() return MC.Enabled() end,
      function(v)
        if v then st().useMastercraft = nil else st().useMastercraft = false end
        A.Data.Changed()
      end)
    b:gap(10)

    addon("Journalator", "Journalator", "Optional. Imports its auction history into the Ledger.",
      function() return A.JImport.Available() end)
    local imp = b:button("Import Journalator history", function() A.JImport.Run() end)
    b.reg(function() imp:SetEnabled((A.JImport.Available()) and not A.JImport.running) end)
    b:gap(10)

    addon("TSM", "TradeSkillMaster", "Optional. Imports a TSM Accounting CSV export; the addon itself is not needed.")
    b:button("Import TSM Accounting CSV...", function() A.UI.ShowTSMImport() end)
    local undo = b:button("Undo last import", function() A.ImportLog.RequestUndo() end)
    b.reg(function() undo:SetEnabled(A.ImportLog.Last(A.DB.Get()) ~= nil) end)
    b:note("Undo removes the records the last import added (Journalator, TSM or Auctionator). Records imported by older versions cannot be undone.")
  end)

  -- Tooltips --------------------------------------------------------------------
  add("tooltips", function(b)
    local function tipSet(fn) return function(v) fn(T.Config(), v); IS.Invalidate() end end
    b:note("The Ledger lines show while Item tooltip lines is on in Settings > Modules.")
    b:check("Last sold and last bought under Auctionator's prices", function() return T.Config().lastTrades end,
      tipSet(function(cfg, v) cfg.lastTrades = v end))
    b:dropdown("Show the Ledger block", {
      { value = "shift", text = "Only while holding Shift" },
      { value = "always", text = "Always" },
    }, function() return T.Config().show end, tipSet(function(cfg, v) cfg.show = v end))
    local periods = {}
    for _, p in ipairs(IS.PERIODS) do periods[#periods + 1] = { value = p.key, text = p.label } end
    b:dropdown("Period", periods, function() return T.Config().period end, tipSet(function(cfg, v) cfg.period = v end))
    b:number("Trend threshold (%)", function() return T.Config().trendThreshold end,
      tipSet(function(cfg, v) cfg.trendThreshold = v end))
    b:number("Low supply below (avg listed)", function() return T.Config().lowSupply end,
      tipSet(function(cfg, v) cfg.lowSupply = v end))
    b:check("Show \"Hold Shift for more\" hint", function() return T.Config().hint end,
      tipSet(function(cfg, v) cfg.hint = v end))
    b:dropdown("Sell verdict", T.VERDICT_AT, function() return T.Config().verdictAt end,
      tipSet(function(cfg, v) cfg.verdictAt = v end))
    b:check("Hide the vendor sell price line", function() return T.Config().hideSellPrice end,
      function(v) T.Config().hideSellPrice = v end)
    b:gap(4)
    local lbl = S.Text(b.f, S.FONT_NORMAL, "LEFT", C.accent)
    lbl:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, b.y)
    lbl:SetText("Lines")
    b.y = b.y - 24
    local modes = {}
    for _, mode in ipairs(T.MODES) do modes[#modes + 1] = { key = mode, label = T.MODE_LABEL[mode] } end
    b.page.tipLines = {} -- the line buttons by key
    for _, line in ipairs(T.LINES) do
      b.page.tipLines[line.key] = b:cycle(line.label, modes, function() return T.Config().lines[line.key] end, function(mode)
        T.Config().lines[line.key] = mode
        IS.Invalidate()
      end, "off")
    end
  end)

  -- Price recorder --------------------------------------------------------------
  add("recorder", function(b)
    b:check("Record prices after each Auctionator scan",
      function() return st().recordPrices ~= false end, function(v) st().recordPrices = v end)
    b:check("Record every Auctionator item",
      function() return st().recordAllPrices == true end, function(v) st().recordAllPrices = v end)
    b:note("Recording every item can add tens of thousands of entries to your saved variables and slow login.",
      C.orange)
    b:number("Days to keep price candles", function() return A.Prices.CandleDays() end, function(v)
      v = math.max(7, math.min(3650, v))
      st().candleDays = v
      A.Prices.PruneAll(A.DB.Get())
    end)
    b:number("Weeks to keep weekly history", function() return A.Prices.CandleWeeks() end, function(v)
      st().candleWeeks = math.max(4, math.min(520, v))
      A.Prices.PruneAll(A.DB.Get())
    end)
    b:note("The days and weeks kept are the same in every profile: price history is shared.")
    local status = b:text("", S.FONT_SMALL, 2, CONTENT_W - 4, C.muted)
    b.reg(function()
      local p = A.Prices.Status()
      local s = string.format("%d items tracked, %d candles stored (%d items), %d passes.%s", p.tracked or 0,
        p.candles, p.items, p.passes or 0, A.Prices.registered and "" or " Auctionator hook not registered.")
      if p.lastT then
        s = s .. string.format(" Last pass %s, took %.2fs.", date("%Y-%m-%d %H:%M:%S", p.lastT), p.lastDuration or 0)
      else s = s .. " No pass yet this session (runs after an Auctionator scan)." end
      status:SetText(s)
    end)
    b.y = b.y - 56
  end)

  -- Characters ------------------------------------------------------------------
  add("characters", function(b, sec)
    b:note("Ticked characters are ignored in totals, lists and tooltips. Their records stay saved.")
    local MAX = 16
    local top = b.y
    local boxes = {}
    for i = 1, MAX do
      local cb = S.Check(b.f, "", function(self2)
        local on = not self2:GetChecked()
        self2:SetChecked(on)
        Q.SetIgnored(st(), self2.char, on)
        A.Data.Changed()
      end, S.FONT, CONTENT_W - 2)
      cb:SetPoint("TOPLEFT", b.f, "TOPLEFT", 0, top - (i - 1) * 24)
      cb:Hide()
      boxes[i] = cb
    end
    local more = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
    more:SetWidth(CONTENT_W - 4)
    b.reg(function()
      local chars = Q.Chars(A.DB.Get())
      local shown = math.min(#chars, MAX)
      for i, cb in ipairs(boxes) do
        local ch = chars[i]
        cb:SetShown(ch ~= nil)
        cb:SetLabel(ch or "")
        cb.char = ch
        if ch then cb:SetChecked(Q.IsIgnored(ch)) end
      end
      more:ClearAllPoints()
      more:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, top - shown * 24 - 2)
      more:SetText(#chars > MAX and string.format("%d more characters not listed.", #chars - MAX)
        or (#chars == 0 and "No characters recorded yet." or ""))
      sec.setHeight(-top + shown * 24 + 22)
    end)
    b.y = top - 24 - 22
  end)

  -- Tags ------------------------------------------------------------------------
  add("tags", function(b, sec)
    b:note("Tag items from Stats > By item (right-click a row). Tags filter every page through Filters and get their own totals on Stats. They never post or cancel anything.")
    b:button("New tag...", function() StaticPopup_Show("AHLEDGER_NEW_TAG") end)
    local MAX, ROW_H = 12, 28
    local top = b.y
    local rows = {}
    for i = 1, MAX do
      local r = CreateFrame("Frame", nil, b.f)
      r:SetSize(CONTENT_W, ROW_H)
      r:SetPoint("TOPLEFT", b.f, "TOPLEFT", 0, top - (i - 1) * ROW_H)
      r.name = S.Text(r, S.FONT, "LEFT")
      r.name:SetPoint("LEFT", r, "LEFT", 2, 0)
      r.name:SetWidth(210)
      r.count = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
      r.count:SetPoint("LEFT", r, "LEFT", 220, 0)
      r.count:SetWidth(80)
      r.del = S.Button(r, "Delete", 70, 22, function() StaticPopup_Show("AHLEDGER_DELETE_TAG", r.tag, nil, r.tag) end)
      r.del:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      r.ren = S.Button(r, "Rename", 70, 22, function() StaticPopup_Show("AHLEDGER_RENAME_TAG", r.tag, nil, r.tag) end)
      r.ren:SetPoint("RIGHT", r.del, "LEFT", -4, 0)
      r:Hide()
      rows[i] = r
    end
    local more = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
    more:SetWidth(CONTENT_W - 4)
    b.reg(function()
      local db = A.DB.Get()
      local tags = A.Tags.List(db)
      local shown = math.min(#tags, MAX)
      for i, r in ipairs(rows) do
        local tag = tags[i]
        r:SetShown(tag ~= nil)
        r.tag = tag
        if tag then
          r.name:SetText(tag)
          local n = A.Tags.Count(db, tag)
          r.count:SetText(n .. (n == 1 and " item" or " items"))
        end
      end
      more:ClearAllPoints()
      more:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, top - shown * ROW_H - 2)
      more:SetText(#tags > MAX and string.format("%d more tags not listed.", #tags - MAX)
        or (#tags == 0 and "No tags yet." or ""))
      sec.setHeight(-top + shown * ROW_H + 22)
    end)
    b.y = top - ROW_H - 22
  end)

  -- Data ------------------------------------------------------------------------
  add("data", function(b)
    local counts = b:text("", S.FONT_SMALL, 2, CONTENT_W - 4, C.muted)
    b.reg(function()
      local db, np = A.DB.Get(), 0
      for _ in pairs(db.postings) do np = np + 1 end
      local text = string.format("%d postings, %d sales, %d purchases, %d failures", np, #db.sales,
        #db.purchases, #db.failures)
      local ar = A.Archive.Counts(db)
      if ar.sales + ar.purchases + ar.failures + ar.postings > 0 then
        text = text .. string.format("\nArchived: %d postings, %d sales, %d purchases, %d failures", ar.postings,
          ar.sales, ar.purchases, ar.failures)
      end
      counts:SetText(text)
    end)
    b.y = b.y - 34
    b:note("Journalator and TSM imports, and undoing the last import: Integrations.")
    local choices = {}
    for _, m in ipairs(A.Archive.CHOICES) do
      choices[#choices + 1] = { value = m, text = m == 0 and "Never" or (m .. " months") }
    end
    b:dropdown("Archive records older than", choices, function() return A.Archive.Setting(A.DB.Get().settings) end,
      function(v)
        A.DB.Get().settings.archiveMonths = v > 0 and v or nil
        if v > 0 then A.Archive.Run(A.DB.Get(), v, time()) end
      end)
    b:note("Archived records stay in the totals, lists and charts; they only leave the lists the recorder works on. The same in every profile.")
    b:button("Restore archived records", function() A.Archive.Restore(A.DB.Get()) end)
    b:note("Export CSV: use the CSV button in the window's top bar.")
    b:note("Export string: records and settings as one copyable text (also /ahl export). Import merges or replaces, after a safety copy (/ahl import string).")
    b:button("Export string...", function()
      local str = A.Export.Build(A.DB.Get(), time())
      UI.ShowExport(str, "Export string (Ctrl+C to copy)")
    end)
    b:button("Import string...", function() UI.ShowDataImport() end)
    local sizes = b:text("Saved data size: press Measure.", S.FONT_SMALL, 2, CONTENT_W - 4, C.muted)
    b.y = b.y - 100
    b:button("Measure saved data size", function()
      sizes:SetText("Estimated SavedVariables size (a sample of each part, not exact):\n" ..
        table.concat(A.Export.SizeLines(A.Export.Size(A.DB.Get(), AHLEDGER_BAK)), "\n"))
    end)
    b:button("Erase all records", function() StaticPopup_Show("AHLEDGER_ERASE_ALL") end)
  end)
end


-- ## Page -----------------------------------------------------------------------

local function scrollIndicator(host, scroll, content) -- thin skin scroll indicator, as on the Stats page
  if not host.indicator then
    local tr = host:CreateTexture(nil, "ARTWORK")
    tr:SetPoint("TOPRIGHT", host, "TOPRIGHT", -3, -62)
    tr:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -3, 52)
    tr:SetWidth(3)
    S.SetColor(tr, C.text, 0.07)
    local th = host:CreateTexture(nil, "OVERLAY")
    th:SetWidth(3)
    S.SetColor(th, C.gold, 0.6)
    host.indicator = { track = tr, thumb = th }
  end
  local track, thumb = host.indicator.track, host.indicator.thumb
  local shown
  local function sync()
    local range = scroll:GetVerticalScrollRange() or 0
    local h = scroll:GetHeight() or 0
    local off = scroll:GetVerticalScroll() or 0
    shown = { off, range, content:GetHeight() }
    if range <= 0 or h <= 0 then thumb:Hide(); track:Hide(); return end
    track:Show(); thumb:Show()
    local ch = content:GetHeight() or h
    local th = math.max(24, h * h / math.max(ch, h))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", host, "TOPRIGHT", -3, -62 - (off / range) * (h - th))
  end
  host:SetScript("OnUpdate", function()
    local off, range, ch = scroll:GetVerticalScroll() or 0, scroll:GetVerticalScrollRange() or 0, content:GetHeight()
    if not shown or shown[1] ~= off or shown[2] ~= range or shown[3] ~= ch then sync() end
  end)
  return sync
end

UI.settingsPages = {}

function UI.CreateSettingsPage(parent, ctx)
  local page = { rows = {}, secs = {}, refreshers = {} }
  page.reg = function(fn) page.refreshers[#page.refreshers + 1] = fn end
  page.refresh = function() for _, fn in ipairs(page.refreshers) do pcall(fn) end end
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f
  UI.settingsPages[#UI.settingsPages + 1] = page
  A.Mode.Subscribe(function() if f:IsVisible() then page:Refresh() end end) -- the list and General follow the mode; a hidden page catches up when shown
  A.Modules.Subscribe(function() if f:IsVisible() then page.refresh() end end)

  -- left: section list
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  for _, d in ipairs(SE.SECTIONS) do
    local row = CreateFrame("Button", nil, left)
    row:SetHeight(LIST_ROW)
    row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, 0)
    row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, 0)
    row.key = d.key
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    S.SelectFill(row.sel)
    row.sel:Hide()
    row.selBar = row:CreateTexture(nil, "ARTWORK")
    row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.selBar:SetWidth(2)
    S.SetColor(row.selBar, C.gold)
    row.selBar:Hide()
    row:SetHighlightTexture(WHITE, "ADD")
    local hl = row:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    row.icon = S.Icon(row, 26)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon:SetPath(d.icon)
    row.name = S.Text(row, S.FONT_NORMAL, "LEFT", C.text)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.name:SetText(d.label)
    row:SetScript("OnClick", function() page:Select(d.key) end)
    local sep = row:CreateTexture(nil, "BACKGROUND")
    sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
    sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
    S.SetColor(sep, C.rowline)
    page.rows[d.key] = row
  end

  -- The list shows the sections of the current mode, packed from the top.
  local function layoutList()
    local shown = {}
    for i, d in ipairs(SE.VisibleSections()) do
      local row = page.rows[d.key]
      shown[d.key] = true
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, -(4 + (i - 1) * LIST_ROW))
      row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, -(4 + (i - 1) * LIST_ROW))
      row:Show()
    end
    for k, row in pairs(page.rows) do if not shown[k] then row:Hide() end end
  end
  layoutList()

  -- right: heading, scrolling controls, reset buttons
  local right = S.Panel(f, { role = "main" })
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local title = S.Text(right, S.FONT_TITLE, "LEFT", C.head)
  title:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -12)
  local desc = S.Text(right, S.FONT_SMALL, "LEFT", C.muted)
  desc:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -34)
  desc:SetPoint("RIGHT", right, "RIGHT", -PAD, 0)
  local rule = S.Divider(right, C.accent, 0.55)
  rule:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -54)
  rule:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, -54)
  local scroll = CreateFrame("ScrollFrame", nil, right)
  scroll:EnableMouseWheel(true)
  scroll:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -62)
  scroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD - 6, 52)
  local brule = S.Divider(right, C.accent, 0.35)
  brule:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", PAD, 46)
  brule:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD, 46)
  local defaults = S.ActionButton(right, "Reset to defaults", 160, 24, function() StaticPopup_Show("AHLEDGER_RESET_DEFAULTS", A.Profiles.Active()) end)
  defaults:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD, 12)
  local reset = S.ActionButton(right, "Reset window", 140, 24, function() UI.ResetWindow() end)
  reset:SetPoint("RIGHT", defaults, "LEFT", -8, 0)
  page.resetWindow, page.resetDefaults, page.scroll = reset, defaults, scroll

  local content, sync
  local function sizeContent()
    local sec = page.secs[page.section]
    local h = sec and sec.height or 0
    content:SetHeight(math.max(h + 8, scroll:GetHeight() or 0))
  end

  local function build()
    if content then content:Hide() end
    for _, sec in pairs(page.secs) do sec.body:Hide() end
    page.refreshers, page.secs = {}, {}
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 400)
    scroll:SetScrollChild(content)
    page.content = content
    buildSections(function(key, builder)
      local sec = { key = key }
      sec.body = CreateFrame("Frame", nil, content)
      sec.body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -4)
      sec.body:SetWidth(CONTENT_W)
      sec.body:Hide()
      sec.setHeight = function(v) sec.height = v; if page.section == key then sizeContent() end end
      local b = newBody(sec.body, page)
      builder(b, sec)
      sec.height = -b.y + 4
      sec.body:SetHeight(sec.height)
      page.secs[key] = sec
    end)
    sync = scrollIndicator(right, scroll, content)
  end
  scroll:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange() or 0, (self:GetVerticalScroll() or 0) - d * 36)))
    if sync then sync() end
  end)

  function page:Select(key, keepScroll)
    key = SE.SectionKey(key)
    self.section = key
    st().settingsSection = key
    layoutList()
    for k, row in pairs(self.rows) do
      local on = k == key
      row.sel:SetShown(on)
      row.selBar:SetShown(on)
      local c = on and C.gold or C.text
      row.name:SetTextColor(c[1], c[2], c[3])
    end
    for _, d in ipairs(SE.SECTIONS) do
      if d.key == key then title:SetText(d.label); desc:SetText(d.desc) end
    end
    for k, sec in pairs(self.secs) do sec.body:SetShown(k == key) end
    sizeContent()
    if not keepScroll then scroll:SetVerticalScroll(0) end
    sync()
    self.refresh()
  end

  function page:Refresh()
    if not A.DB.ready then return end
    if not self.section then self:Select(st().settingsSection) else self:Select(self.section, true) end
  end

  -- After a text size change: row heights depend on the font.
  function page:Rebuild()
    local keep = scroll:GetVerticalScroll() or 0
    build()
    self:Select(self.section, true)
    scroll:SetVerticalScroll(math.min(keep, scroll:GetVerticalScrollRange() or 0))
    sync()
  end

  build()
  return page
end

-- ## Public API -----------------------------------------------------------------

-- The view whose frame is on screen (the window), if any.
function UI.ActiveView()
  for _, v in ipairs(UI.views or {}) do
    if v.frame:IsVisible() then return v end
  end
end

-- Switch profile from the Settings page. Turning Goblinomics on sends the view to the Ledger page; the view comes back
-- to Settings > Profiles unless the new profile opened setup.
function UI.SwitchProfile(name)
  local v = UI.ActiveView()
  local onSettings = v and v.page == "settings"
  local ok, why = A.Profiles.Switch(name)
  if not ok then A.Print(why); return end
  local setupOpened = UI.OpenSetup and A.Profiles.NeedsSetup()
  if onSettings and v.page ~= "settings" and not setupOpened then v:SetPage("settings") end
  return true
end

-- Show the Settings page (opens the window when nothing is on screen); a second call on the page leaves it.
function UI.ToggleSettings(view)
  local fresh = false
  if not view then
    view = UI.ActiveView()
    if not view then
      local w = UI.GetWindow()
      if not w then return end
      w:Show()
      view = w.view
      fresh = true
    end
  end
  if not view then return end
  if not fresh and view.page == "settings" then view:CloseSettings() else view:SetPage("settings") end
end

function UI.RebuildSettings()
  for _, page in ipairs(UI.settingsPages) do page:Rebuild() end
end

-- Open the Settings page on one section (the Mail helper's cog). Opens the window when nothing is on screen.
function UI.OpenSettings(key)
  UI.Settings().settingsSection = key
  local view = UI.ActiveView()
  if not view then
    local w = UI.GetWindow()
    if not w then return end
    w:Show()
    view = w.view
  end
  if not view then return end
  if view.page ~= "settings" then view:SetPage("settings") end
  for _, page in ipairs(UI.settingsPages or {}) do page:Select(key) end
end

-- Re-apply every setting that has a live effect (after Reset to defaults and a profile switch). The window takes the
-- settings' size and position first, so the scale then keeps that centre.
function UI.ApplyAll()
  local s = UI.Settings()
  S.ApplyTextSize(SE.TextOffset(s))
  UI.ApplyWindow()
  UI.ApplyScale()
  local skin = UI.Themes.Get(s.skin or A.DB.DEFAULT_SKIN).name
  if S.theme.name ~= skin then S.SetTheme(skin) end
  UI.RebuildSettings()
  A.Mode.Notify() -- the reset cleared goblinomics: every switch and page follows
  A.Modules.Notify() -- the reset cleared the modules: the minimap button, the nav and the Auction House panel follow
  for _, v in ipairs(UI.views or {}) do v:Refresh() end
end
