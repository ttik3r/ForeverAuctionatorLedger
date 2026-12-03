-- Shared UI helpers: filter state, the global range, dropdown factory (settings page), export box.
local A = AHLedger
local UI = {}
A.UI = UI

UI.state = { char = nil, house = nil, tag = nil }   -- filters shared by every page; range lives in settings

local logged = {}
function UI.LogOnce(key, msg)
  if logged[key] then return end
  logged[key] = true
  A.Print(msg)
end

-- Keyboard capture (a frame with EnableKeyboard takes every key unless it propagates them). SetPropagateKeyboardInput
-- is protected in combat: a blocked call leaves propagation off, and a shown keyboard frame then eats the whole
-- keyboard until combat ends (and the blocked call raises "Interface action failed because of an AddOn"). So a frame
-- never has the keyboard in combat: UI.SetKeyboard turns it on only out of combat, after propagation is on, and off
-- again on PLAYER_REGEN_DISABLED; it comes back on PLAYER_REGEN_ENABLED.
local keyFrames = setmetatable({}, { __mode = "k" }) -- frame -> true while the frame wants the keyboard
local function inCombat() return InCombatLockdown and InCombatLockdown() end

local function applyKeyboard(f)
  if keyFrames[f] and not inCombat() then
    f:SetPropagateKeyboardInput(true)
    f:EnableKeyboard(true)
  else
    f:EnableKeyboard(false)
  end
end

-- Want (or stop wanting) key presses on f; its OnKeyDown decides per key with UI.SetPropagate.
function UI.SetKeyboard(f, on)
  keyFrames[f] = on or nil
  applyKeyboard(f)
end

-- SetPropagateKeyboardInput from a key handler; false (and no call) in combat.
function UI.SetPropagate(f, propagate)
  if inCombat() then return false end
  f:SetPropagateKeyboardInput(propagate)
  return true
end

A.Events.Register("PLAYER_REGEN_DISABLED", function() for f in pairs(keyFrames) do applyKeyboard(f) end end)
A.Events.Register("PLAYER_REGEN_ENABLED", function() for f in pairs(keyFrames) do applyKeyboard(f) end end)

function UI.Settings()
  local db = A.DB.Get()
  db.settings = db.settings or {}
  return db.settings
end

-- The one range every page uses (Market.RANGES). Never picked: 7 days in Goblinomics, 30 days in Ledger mode.
function UI.Range()
  local r = UI.Settings().range
  for _, v in ipairs(A.Market.RANGES) do if v.key == r then return r end end
  return A.Mode.Pro() and "7d" or "30d"
end

function UI.SetRange(key) UI.Settings().range = key end

-- Predicate for the tag filter (nil without one); a tag that no longer exists clears the filter.
function UI.TagMatcher()
  local tag = UI.state.tag
  if not tag then return nil end
  local m = A.Tags.Matcher(A.DB.Get(), tag)
  if not m then UI.state.tag = nil end
  return m
end

-- Context menu at owner (modern MenuUtil). gen(owner, root) adds entries with root:CreateRadio,
-- CreateButton, CreateTitle, CreateDivider.
function UI.OpenMenu(owner, gen)
  if MenuUtil and MenuUtil.CreateContextMenu then MenuUtil.CreateContextMenu(owner, gen) end
end

-- Dropdown with Update(). opts: width, items() -> { {value=, text=}, ... },
-- get() -> current value, set(value).
-- Uses the modern DropdownButton + MenuUtil when present, else UIDropDownMenu.
local counter = 0
function UI.CreateDropdown(parent, opts)
  local dd = {}
  local ok, frame = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  if ok and frame and frame.SetupMenu then
    dd.frame = frame
    frame:SetWidth(opts.width)
    frame:SetupMenu(function(_, root)
      for _, it in ipairs(opts.items()) do
        root:CreateRadio(it.text,
          function() return opts.get() == it.value end,
          function() opts.set(it.value) end)
      end
    end)
    function dd.Update() frame:GenerateMenu() end
    return dd
  end

  counter = counter + 1
  frame = CreateFrame("Frame", "AHLedgerDropDown" .. counter, parent, "UIDropDownMenuTemplate")
  dd.frame = frame
  UIDropDownMenu_SetWidth(frame, opts.width - 30)
  UIDropDownMenu_Initialize(frame, function()
    for _, it in ipairs(opts.items()) do
      local info = UIDropDownMenu_CreateInfo()
      info.text = it.text
      info.checked = opts.get() == it.value
      info.func = function() opts.set(it.value) end
      UIDropDownMenu_AddButton(info)
    end
  end)
  function dd.Update()
    local cur = opts.get()
    for _, it in ipairs(opts.items()) do
      if it.value == cur then UIDropDownMenu_SetText(frame, it.text) end
    end
  end
  return dd
end

-- Scrollable, selectable text box with the CSV .
local exportFrame
function UI.ShowExport(text, caption)
  if not exportFrame then
    local ok, d = pcall(CreateFrame, "Frame", "AHLedgerExportFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok then d = CreateFrame("Frame", "AHLedgerExportFrame", UIParent) end
    d:SetSize(520, 320)
    d:SetPoint("CENTER")
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    d.title = d.TitleText or (d.TitleContainer and d.TitleContainer.TitleText)
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 14, -34)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -34, 14)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(460)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sf:SetScrollChild(eb)
    d.edit = eb
    table.insert(UISpecialFrames, "AHLedgerExportFrame")
    exportFrame = d
  end
  caption = caption or "Export Results (Ctrl+C to copy)"
  if exportFrame.SetTitle then exportFrame:SetTitle(caption)
  elseif exportFrame.title then exportFrame.title:SetText(caption) end
  exportFrame:Show()
  exportFrame.edit:SetText(text)
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end

-- Paste box for a TSM Accounting CSV: kind for rows without a Type column, Preview and Import.
local importFrame
function UI.ShowTSMImport()
  if not importFrame then
    local ok, d = pcall(CreateFrame, "Frame", "AHLedgerImportFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok then d = CreateFrame("Frame", "AHLedgerImportFrame", UIParent) end
    d:SetSize(560, 400)
    d:SetPoint("CENTER")
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    local title = d.TitleText or (d.TitleContainer and d.TitleContainer.TitleText)
    local caption = "Import TSM Accounting CSV"
    if d.SetTitle then d:SetTitle(caption) elseif title then title:SetText(caption) end
    local function button(text, w)
      local okb, b = pcall(CreateFrame, "Button", nil, d, "UIPanelButtonTemplate")
      if not okb then b = CreateFrame("Button", nil, d) end
      b:SetSize(w, 22)
      if b.SetText then b:SetText(text) end
      return b
    end
    local help = d:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -32)
    help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -32)
    help:SetJustifyH("LEFT")
    help:SetText("Paste the CSV text below (Ctrl+V). Rows without a Type column are imported as:")
    d.kind = "sale"
    local sales, buys = button("Sales", 90), button("Purchases", 90)
    sales:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -52)
    buys:SetPoint("LEFT", sales, "RIGHT", 6, 0)
    local current = d:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    current:SetPoint("LEFT", buys, "RIGHT", 10, 0)
    local function setKind(k)
      d.kind = k
      current:SetText(k == "sale" and "Now: sales" or "Now: purchases")
      if sales.SetEnabled then sales:SetEnabled(k ~= "sale"); buys:SetEnabled(k ~= "buy") end
      d:Preview()
    end
    sales:SetScript("OnClick", function() setKind("sale") end)
    buys:SetScript("OnClick", function() setKind("buy") end)
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -82)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(500)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    eb:SetScript("OnTextChanged", function() if d.Preview then d:Preview() end end)
    sf:SetScrollChild(eb)
    d.edit = eb
    local status = d:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
    status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
    status:SetJustifyH("LEFT")
    d.status = status
    local import = button("Import", 100)
    import:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
    local undo = button("Undo last import", 130)
    undo:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 14)
    d.import, d.undo = import, undo
    function d:Preview()
      local text = self.edit:GetText() or ""
      if not text:find("%S") then self.status:SetText(""); self.import:SetEnabled(false); return end
      local plan, why = A.TSMImport.Map(text, self.kind)
      if not plan then self.status:SetText(why or "") ; self.import:SetEnabled(false); return end
      local st = plan.stats
      self.status:SetText("Would add " .. A.TSMImport.Summary(st))
      self.import:SetEnabled(st.sales + st.purchases + st.failures > 0)
    end
    function d:RefreshUndo()
      local last = A.ImportLog.Last(A.DB.Get())
      self.undo:SetEnabled(last ~= nil)
    end
    import:SetScript("OnClick", function()
      local stats, why = A.TSMImport.Run(d.edit:GetText() or "", d.kind, function() d:Preview(); d:RefreshUndo() end)
      if not stats then d.status:SetText(why or "") end
    end)
    undo:SetScript("OnClick", function()
      A.ImportLog.RequestUndo(function() d:Preview(); d:RefreshUndo() end)
    end)
    table.insert(UISpecialFrames, "AHLedgerImportFrame")
    importFrame = d
    setKind("sale")
  end
  importFrame:Show()
  importFrame:RefreshUndo()
  importFrame:Preview()
  importFrame.edit:SetFocus()
end

-- Paste box for an export string: Merge adds what is missing, Replace swaps everything (asks twice).
local dataFrame
function UI.ShowDataImport()
  if not dataFrame then
    local ok, d = pcall(CreateFrame, "Frame", "AHLedgerDataImportFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok then d = CreateFrame("Frame", "AHLedgerDataImportFrame", UIParent) end
    d:SetSize(520, 340)
    d:SetPoint("CENTER")
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    local title = d.TitleText or (d.TitleContainer and d.TitleContainer.TitleText)
    local caption = "Import export string"
    if d.SetTitle then d:SetTitle(caption) elseif title then title:SetText(caption) end
    local function button(text, w)
      local okb, b = pcall(CreateFrame, "Button", nil, d, "UIPanelButtonTemplate")
      if not okb then b = CreateFrame("Button", nil, d) end
      b:SetSize(w, 22)
      if b.SetText then b:SetText(text) end
      return b
    end
    local help = d:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -32)
    help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -32)
    help:SetJustifyH("LEFT")
    help:SetText("Paste an export string below (Ctrl+V). A safety copy is kept first (/ahl restore safety).")
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -56)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(460)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sf:SetScrollChild(eb)
    d.edit = eb
    local status = d:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
    status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
    status:SetJustifyH("LEFT")
    d.status = status
    local merge, replace = button("Merge", 110), button("Replace all records", 150)
    replace:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
    merge:SetPoint("RIGHT", replace, "LEFT", -6, 0)
    d.merge, d.replace = merge, replace
    function d:Check()
      self.confirm = nil
      if self.replace.SetText then self.replace:SetText("Replace all records") end
      local text = self.edit:GetText() or ""
      if not text:find("%S") then self.status:SetText(""); self.merge:SetEnabled(false); self.replace:SetEnabled(false); return end
      local p, why = A.Export.Parse(text)
      if not p then self.status:SetText("|cffff6060" .. why .. "|r"); self.merge:SetEnabled(false); self.replace:SetEnabled(false); return end
      self.status:SetText(string.format("Valid string: %d records, made %s", (p.counts or {}).total or 0, date("%Y-%m-%d %H:%M", p.t or 0)))
      self.merge:SetEnabled(true); self.replace:SetEnabled(true)
    end
    eb:SetScript("OnTextChanged", function() d:Check() end)
    local function run(mode)
      local res, why = A.Export.Import(d.edit:GetText() or "", mode)
      if not res then d.status:SetText("|cffff6060" .. tostring(why) .. "|r"); return end
      local msg = A.Export.Describe(res)
      A.Print("import: " .. msg)
      d.edit:SetText("")
      d.status:SetText(msg)
    end
    merge:SetScript("OnClick", function() run("merge") end)
    replace:SetScript("OnClick", function()
      if not d.confirm then
        d.confirm = true
        if replace.SetText then replace:SetText("Click again to replace") end
        return
      end
      run("replace")
    end)
    table.insert(UISpecialFrames, "AHLedgerDataImportFrame")
    dataFrame = d
  end
  dataFrame:Show()
  dataFrame:Check()
  dataFrame.edit:SetFocus()
end
