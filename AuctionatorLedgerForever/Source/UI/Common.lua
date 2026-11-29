-- Shared UI helpers: shared filter state, dropdown factory, error logging.
local A = AHLedger
local UI = {}
A.UI = UI

UI.state = { char = nil, house = nil, search = "" }   -- shared by every view; range lives in settings

local logged = {}
function UI.LogOnce(key, msg)
  if logged[key] then return end
  logged[key] = true
  A.Print(msg)
end

function UI.Settings()
  local db = A.DB.Get()
  db.settings = db.settings or {}
  return db.settings
end

function UI.Range()
  return UI.Settings().range or "30d"
end

function UI.SetRange(key) UI.Settings().range = key end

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

-- Row of bottom tabs in Blizzard PanelTab style (as Journalator does).
-- defs: { {key=, label=}, ... }. anchor(firstTab) positions the first tab.
-- Returns { buttons = {key -> button}, Select(key) }.
function UI.CreateTabs(parent, defs, anchor, onSelect)
  local owner = CreateFrame("Frame", nil, parent)
  local tabs = { buttons = {}, list = {} }
  owner.Tabs = tabs.list
  local prev
  for i, d in ipairs(defs) do
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "PanelTabButtonTemplate")
    if not ok then b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate"); b:SetSize(100, 24) end
    b:SetID(i)
    b:SetText(d.label)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", -15, 0) else anchor(b) end
    b:SetScript("OnClick", function()
      if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      onSelect(d.key)
    end)
    tabs.buttons[d.key] = b
    tabs.list[i] = b
    prev = b
  end
  pcall(PanelTemplates_SetNumTabs, owner, #defs)
  for _, b in ipairs(tabs.list) do pcall(PanelTemplates_TabResize, b, 20, nil, 60) end
  function tabs.Select(key)
    for i, d in ipairs(defs) do
      if d.key == key then pcall(PanelTemplates_SetTab, owner, i) end
    end
  end
  function tabs.SetShown(shown)
    for _, b in ipairs(tabs.list) do b:SetShown(shown) end
  end
  return tabs
end

-- Scrollable, selectable text box with the CSV (as Journalator's export does).
local exportFrame
function UI.ShowExport(text)
  if not exportFrame then
    local ok, d = pcall(CreateFrame, "Frame", "AHLedgerExportFrame", UIParent, "BasicFrameTemplateWithInset")
    if not ok then d = CreateFrame("Frame", "AHLedgerExportFrame", UIParent) end
    d:SetSize(520, 320)
    d:SetPoint("CENTER")
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:EnableMouse(true)
    local title = d.TitleText or (d.TitleContainer and d.TitleContainer.TitleText)
    if d.SetTitle then d:SetTitle("Export Results (Ctrl+C to copy)")
    elseif title then title:SetText("Export Results (Ctrl+C to copy)") end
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
  exportFrame:Show()
  exportFrame.edit:SetText(text)
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end
