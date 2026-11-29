-- The addon's settings page: one Blizzard Settings category with headed sections
-- (General, Tooltip, Price recorder, Characters, Data) on a scrolling canvas.
-- Built lazily the first time the page is shown. Every control writes straight
-- to AHLEDGER_DB.settings and refreshes what it affects (no reload needed,
-- except where a label says so).
local A = AHLedger
local UI = A.UI
local Q, IS, T, M = A.Query, A.ItemStats, A.Tooltip, A.Market
local O = {}
A.Options = O

local NAME = "Auctionator Ledger Forever"
local refreshers = {}

local function refreshAll()
  for _, f in ipairs(refreshers) do pcall(f) end
end

local function S() return A.DB.Get().settings end

StaticPopupDialogs["AHLEDGER_RELOAD_SKIN"] = {
  text = "Reload the UI now to apply the new skin?",
  button1 = "Reload",
  button2 = "Later",
  OnAccept = function()
    if C_UI and C_UI.Reload then C_UI.Reload() elseif ReloadUI then ReloadUI() end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["AHLEDGER_ERASE_ALL"] = {
  text = "Erase ALL Auctionator Ledger Forever records (postings, sales, purchases, failures)? Settings and price history are kept. This cannot be undone.",
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  OnAccept = function() A.DB.EraseRecords(); A.Print("all records erased") end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- Example item for the preview: the most traded one, else nil (sample data).
local function previewItem()
  local db, now = A.DB.Get(), time()
  local key = M.DefaultWatchlist(db, now, 1)[1]
  local it = key and (M.OurItems(db, now))[key]
  if not it then return nil end
  return { itemID = it.itemID, name = it.name }, it.link or it.itemID
end

local function build(panel)
  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 8, -8)
  scroll:SetPoint("BOTTOMRIGHT", -28, 8)
  local c = CreateFrame("Frame", nil, scroll)
  c:SetSize(600, 1400)
  scroll:SetScrollChild(c)
  local y = -4
  local CTRL_X = 270

  local function text(str, font, x, yy)
    local fs = c:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", x, yy)
    fs:SetJustifyH("LEFT")
    fs:SetText(str)
    return fs
  end

  local function header(str)
    y = y - 16
    text(str, "GameFontNormalLarge", 8, y)
    local line = c:CreateTexture(nil, "ARTWORK")
    local g = UI.Skin.C.gold
    line:SetColorTexture(g[1], g[2], g[3], 0.4)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 8, y - 24)
    line:SetPoint("TOPRIGHT", -8, y - 24)
    y = y - 34
  end

  local function note(str, color)
    local fs = text(str, "GameFontHighlightSmall", 16, y)
    fs:SetWidth(560)
    fs:SetWordWrap(true)
    if color then fs:SetTextColor(unpack(color)) end
    y = y - (fs:GetStringHeight() + 8)
    return fs
  end

  local function check(label, get, set, x)
    x = x or 12
    local cb = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", x, y)
    text(label, "GameFontHighlight", x + 28, y - 6)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); refreshAll() end)
    refreshers[#refreshers + 1] = function() cb:SetChecked(get() and true or false) end
    y = y - 28
    return cb
  end

  local function dropdown(label, items, get, set)
    text(label, "GameFontHighlight", 16, y - 4)
    local dd = UI.CreateDropdown(c, { width = 170, items = function() return items end, get = get,
      set = function(v) set(v); refreshAll() end })
    dd.frame:SetPoint("TOPLEFT", CTRL_X - 18, y)
    refreshers[#refreshers + 1] = dd.Update
    y = y - 30
  end

  local function number(label, get, set)
    text(label, "GameFontHighlight", 16, y - 4)
    local eb = CreateFrame("EditBox", nil, c, "InputBoxTemplate")
    eb:SetSize(50, 20)
    eb:SetPoint("TOPLEFT", CTRL_X, y - 1)
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(4)
    local function commit(self)
      local n = tonumber(self:GetText())
      if n then set(n) end
      refreshAll()
    end
    eb:SetScript("OnEnterPressed", function(self) commit(self); self:ClearFocus() end)
    eb:SetScript("OnEditFocusLost", commit)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    refreshers[#refreshers + 1] = function()
      if not eb:HasFocus() then eb:SetText(tostring(get())) end
    end
    y = y - 28
  end

  local function button(label, width, onClick, x)
    local b = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(label)
    b:SetPoint("TOPLEFT", x or 16, y)
    b:SetScript("OnClick", onClick)
    return b
  end

  -- ## General ---------------------------------------------------------------
  header("General")
  local skins = {}
  for _, k in ipairs(A.DB.SKIN_KEYS) do skins[#skins + 1] = { value = k, text = UI.Themes[k].label } end
  dropdown("Skin", skins, function() return S().skin or A.DB.DEFAULT_SKIN end, function(v)
    S().skin = v
    if UI.Skin.locked and UI.Skin.theme.name ~= v then StaticPopup_Show("AHLEDGER_RELOAD_SKIN") end
  end)
  check("Show the minimap button",
    function() return not (S().minimap and S().minimap.hide) end,
    function(v) S().minimap = S().minimap or {}; S().minimap.hide = not v; UI.UpdateMinimap() end)
  local pages = {}
  for _, t in ipairs(UI.PAGES) do pages[#pages + 1] = { value = t.key, text = t.label } end
  dropdown("Page the window opens on", pages,
    function() return S().defaultTab or "desk" end,
    function(v) S().defaultTab = v end)
  local ranges = {}
  for _, r in ipairs(M.RANGES) do ranges[#ranges + 1] = { value = r.key, text = r.label } end
  dropdown("Time range (all pages)", ranges, UI.Range, function(v) UI.SetRange(v); A.Data.Changed() end)
  local margins = {}
  for _, m in ipairs(A.Deals.MARGINS) do margins[#margins + 1] = { value = m, text = string.format("%.0f%%", m * 100) } end
  dropdown("Flip margin on the Deals page", margins, function() return A.Deals.Margin(S()) end,
    function(v) S().flipMargin = v; A.Data.Changed() end)
  check("Show the Ledger tab in the Auction House (applies after /reload)",
    function() return S().showTab ~= false end, function(v) S().showTab = v end)

  -- ## Tooltip ---------------------------------------------------------------
  header("Item tooltips")
  local preview
  local function tipSet(fn) return function(v) fn(T.Config(), v); IS.Invalidate(); if preview then preview() end end end
  check("Show Ledger lines on item tooltips", function() return T.Config().enabled end,
    tipSet(function(cfg, v) cfg.enabled = v end))
  local periods = {}
  for _, p in ipairs(IS.PERIODS) do periods[#periods + 1] = { value = p.key, text = p.label } end
  dropdown("Show the Ledger block", {
    { value = "shift", text = "Only while holding Shift" },
    { value = "always", text = "Always" },
  }, function() return T.Config().show end, tipSet(function(cfg, v) cfg.show = v end))
  dropdown("Period for trend and stats", periods, function() return T.Config().period end,
    tipSet(function(cfg, v) cfg.period = v end))
  number("Trend threshold (%)", function() return T.Config().trendThreshold end,
    tipSet(function(cfg, v) cfg.trendThreshold = v end))
  number("Low supply below (avg listed)", function() return T.Config().lowSupply end,
    tipSet(function(cfg, v) cfg.lowSupply = v end))
  check("Show \"Hold Shift for more\" hint", function() return T.Config().hint end,
    tipSet(function(cfg, v) cfg.hint = v end))
  y = y - 6
  text("Lines", "GameFontNormal", 16, y)
  y = y - 22
  for _, line in ipairs(T.LINES) do
    text(line.label, "GameFontHighlight", 16, y - 5)
    local btns = {}
    for i, mode in ipairs(T.MODES) do
      local b = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
      b:SetSize(60, 22)
      b:SetText(T.MODE_LABEL[mode])
      b:SetPoint("TOPLEFT", CTRL_X + (i - 1) * 64, y)
      b:SetScript("OnClick", function()
        T.Config().lines[line.key] = mode
        if preview then preview() end
        refreshAll()
      end)
      btns[mode] = b
    end
    refreshers[#refreshers + 1] = function()
      local cur = T.Config().lines[line.key]
      for mode, b in pairs(btns) do
        if mode == cur then b:LockHighlight() else b:UnlockHighlight() end
      end
    end
    y = y - 26
  end
  y = y - 8
  local shiftPreview = false
  check("Preview with Shift held", function() return shiftPreview end, function(v)
    shiftPreview = v
    if preview then preview() end
  end)
  local anchor = CreateFrame("Frame", nil, c)
  anchor:SetSize(10, 10)
  anchor:SetPoint("TOPLEFT", 24, y)
  local tip = CreateFrame("GameTooltip", "AHLedgerPreviewTooltip", c, "GameTooltipTemplate")
  tip:SetFrameStrata("HIGH")
  function preview()
    local cfg, now = T.Config(), time()
    tip:SetOwner(c, "ANCHOR_NONE")
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    local item, link = previewItem()
    local S1, Mk
    if item then
      S1, Mk = T.Gather(item, A.History and A.History.DBKeyForItem(link), cfg, now)
      tip:SetText(item.name or "Example item", 1, 1, 1)
    end
    local added = item and T.AddBlock(tip, S1, Mk, cfg, shiftPreview, now)
    if not added then
      if not item then tip:SetText("Example item", 1, 1, 1) end
      S1, Mk = T.Sample(now)
      tip:AddLine("(example data)", 0.55, 0.55, 0.55)
      T.AddBlock(tip, S1, Mk, cfg, shiftPreview, now)
    end
    tip:Show()
  end
  refreshers[#refreshers + 1] = preview
  panel:HookScript("OnHide", function() tip:Hide() end)
  y = y - 200

  -- ## Price recorder --------------------------------------------------------
  header("Price recorder")
  check("Record price samples after each Auctionator scan",
    function() return S().recordPrices ~= false end, function(v) S().recordPrices = v end)
  check("Record every Auctionator item (grows saved data a lot)",
    function() return S().recordAllPrices == true end, function(v) S().recordAllPrices = v end)
  note("Recording every item can add tens of thousands of entries to your saved variables and slow login.",
    { 1, 0.6, 0.1 })
  number("Days to keep price candles", function() return A.Prices.CandleDays() end, function(v)
    v = math.max(7, math.min(3650, v))
    S().candleDays = v
    local db = A.DB.Get()
    A.Prices.Prune(db.candles or {}, M.DayOf(time()), v)
  end)
  local status = text("", "GameFontHighlightSmall", 16, y)
  status:SetWidth(560)
  refreshers[#refreshers + 1] = function()
    local st = A.Prices.Status()
    local s = string.format("%d items tracked, %d candles stored (%d items), %d passes.%s", st.tracked or 0,
      st.candles, st.items, st.passes or 0, A.Prices.registered and "" or " Auctionator hook not registered.")
    if st.lastT then
      s = s .. string.format(" Last pass %s, took %.2fs.", date("%Y-%m-%d %H:%M:%S", st.lastT), st.lastDuration or 0)
    else s = s .. " No pass yet this session (runs after an Auctionator scan)." end
    status:SetText(s)
  end
  y = y - 36

  -- ## Characters ------------------------------------------------------------
  header("Characters")
  note("Ticked characters are ignored in totals, lists and tooltips. Their records stay saved.")
  local MAXCHARS = 16
  local charBoxes = {}
  local top = y
  for i = 1, MAXCHARS do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    local cb = CreateFrame("CheckButton", nil, c, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", 12 + col * 290, top - row * 26)
    cb.label = text("", "GameFontHighlight", 40 + col * 290, top - row * 26 - 6)
    cb:SetScript("OnClick", function(self)
      Q.SetIgnored(S(), self.char, self:GetChecked())
      A.Data.Changed()
    end)
    cb:Hide()
    charBoxes[i] = cb
  end
  local more = text("", "GameFontHighlightSmall", 16, top - 8 * 26)
  refreshers[#refreshers + 1] = function()
    local chars = Q.Chars(A.DB.Get())
    for i, cb in ipairs(charBoxes) do
      local ch = chars[i]
      cb:SetShown(ch ~= nil)
      cb.label:SetText(ch or "")
      cb.char = ch
      if ch then cb:SetChecked(Q.IsIgnored(ch)) end
    end
    more:SetText(#chars > MAXCHARS and string.format("%d more characters not listed.", #chars - MAXCHARS)
      or (#chars == 0 and "No characters recorded yet." or ""))
  end
  y = top - 8 * 26 - 20

  -- ## Data ------------------------------------------------------------------
  header("Data")
  local counts = text("", "GameFontHighlight", 16, y)
  refreshers[#refreshers + 1] = function()
    local db, np = A.DB.Get(), 0
    for _ in pairs(db.postings) do np = np + 1 end
    counts:SetText(string.format("%d postings, %d sales, %d purchases, %d failures", np, #db.sales,
      #db.purchases, #db.failures))
  end
  y = y - 26
  local imp = button("Import Journalator history", 200, function() A.JImport.Run() end)
  refreshers[#refreshers + 1] = function()
    imp:SetEnabled((A.JImport.Available()) and not A.JImport.running)
  end
  y = y - 30
  note("Export CSV: open the Ledger window (/ahl) and press Export Results on any list.")
  button("Erase all records", 200, function() StaticPopup_Show("AHLEDGER_ERASE_ALL") end)
  y = y - 30

  c:SetHeight(-y + 16)
  A.Data.Subscribe(function() if panel:IsVisible() then refreshAll() end end)
end

function O.Register()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  local ok, err = pcall(function()
    local panel = CreateFrame("Frame")
    panel.name = NAME
    local built = false
    panel:SetScript("OnShow", function()
      if not built then
        built = true
        local okb, e = pcall(build, panel)
        if not okb then UI.LogOnce("options", "options page failed: " .. tostring(e)) end
      end
      refreshAll()
    end)
    local cat = Settings.RegisterCanvasLayoutCategory(panel, NAME)
    Settings.RegisterAddOnCategory(cat)
    O.category = cat
    O.categoryID = (cat.GetID and cat:GetID()) or cat.ID
  end)
  if not ok then UI.LogOnce("options-reg", "could not register the settings page: " .. tostring(err)) end
end

function O.Open()
  if Settings and Settings.OpenToCategory and O.categoryID then
    local ok = pcall(Settings.OpenToCategory, O.categoryID)
    if ok then return end
  end
  A.Print("settings page not available")
end

A.OnReady(O.Register)
