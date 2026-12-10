-- The /fal bug dialog: the report in a read-only, select-all box, drawn with the addon's Skin. Nothing is sent.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin

local W, H = 780, 440
local dialog

local function build()
  local d = S.Dialog("AHLedgerBugReport", W, H, L["Bug report: select all, copy, paste into a GitHub issue"])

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

  local selectAll = S.Button(d, L["Select all"], 110, 22, function()
    d.edit:SetFocus()
    d.edit:HighlightText()
  end)
  selectAll:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 12, 12)

  local link = S.LinkBox(d, 250, A.LINKS.discord)
  link:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -12, 11)
  d.link = link
  local ask = S.Text(d, S.FONT, "RIGHT", S.C.muted)
  ask:SetPoint("RIGHT", link, "LEFT", -8, 0)
  ask:SetText(L["Questions? Discord:"])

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
