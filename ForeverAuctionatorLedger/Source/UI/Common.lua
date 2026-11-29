-- Shared UI helpers: filter state, the global range, dropdown factory (settings page), export box.
local A = AHLedger
local UI = {}
A.UI = UI

UI.state = { char = nil, house = nil }   -- filters shared by every page; range lives in settings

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

-- The one range every page uses: "7d" | "30d" | "90d" | "all" (Market.RANGES).
function UI.Range()
  local r = UI.Settings().range
  for _, v in ipairs(A.Market.RANGES) do if v.key == r then return r end end
  return "30d"
end

function UI.SetRange(key) UI.Settings().range = key end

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
