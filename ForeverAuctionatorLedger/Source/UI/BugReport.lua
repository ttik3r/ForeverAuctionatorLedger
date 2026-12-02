-- The /ahl bug dialog: the report in a read-only, select-all box, drawn with the addon's Skin. Nothing is sent.
local A = AHLedger
local UI = A.UI
local S = UI.Skin

local W, H = 780, 440
local dialog

local function build()
  local d = CreateFrame("Frame", "AHLedgerBugReport", UIParent)
  d:SetSize(W, H)
  d:SetPoint("CENTER")
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:EnableMouse(true)
  S.SkinRoot(d)

  local panel = S.Panel(d, { title = "Bug report: select all, copy, paste into a GitHub issue" })
  panel:SetAllPoints(d)

  local close = S.Button(d, "Close", 80, 22, function() d:Hide() end)
  close:SetPoint("TOPRIGHT", d, "TOPRIGHT", -10, -8)

  local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", d, "TOPLEFT", 12, -38)
  sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -32, 44)

  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetFontObject(ChatFontNormal or GameFontHighlight)
  eb:SetWidth(W - 60)
  eb:SetAutoFocus(false)
  eb:SetScript("OnEscapePressed", function() d:Hide() end)
  -- Read-only: a user edit is undone so the text stays exactly the report; copying still works.
  eb:SetScript("OnTextChanged", function(self, user)
    if user and d.text and self:GetText() ~= d.text then
      self:SetText(d.text)
      self:HighlightText()
    end
  end)
  sf:SetScrollChild(eb)
  d.edit = eb

  local selectAll = S.Button(d, "Select all", 110, 22, function()
    d.edit:SetFocus()
    d.edit:HighlightText()
  end)
  selectAll:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 12, 12)

  table.insert(UISpecialFrames, "AHLedgerBugReport")
  dialog = d
  return d
end

-- Opens the dialog with text (the report from A.BugReport.Build), selected so Ctrl+C copies it.
function UI.ShowBugReport(text)
  local d = dialog or build()
  d.text = text
  local lines = 1
  for _ in text:gmatch("\n") do lines = lines + 1 end
  d.edit:SetText(text)
  d.edit:SetHeight(lines * 16 + 20)
  d:Show()
  d.edit:SetFocus()
  d.edit:HighlightText()
end
