-- The What's new window: after an update (Core/Help.lua's login check) and on /fal new. Short by design: one line
-- per new or changed feature (the entry's subject; hover it for the whole entry) and the fixes counted in one line
-- (hover it for their subjects). Full notes opens Help > What's new with every entry in full. The box turns the
-- window off after updates (settings.whatsNewPopup, also in Settings > Everyday > Help and what's new); the chat line says it instead.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local H = A.Help

local W, MIN_H, MAX_H, PAD, TOP, FOOT = 560, 240, 460, 16, 40, 44
local BULLET, LOGO = 4, 56
local dialog

local function st() return A.DB.Get().settings end

-- One pooled row per kind: a version heading, a group heading, an entry or the fixes line (the last two hover).
local function makeRow(d, kind)
  local row
  if kind == "item" or kind == "fixes" then
    row = CreateFrame("Button", nil, d.content)
    row.fs = S.Text(row, S.FONT, "LEFT", kind == "item" and C.text or C.muted)
    row.fs:SetPoint("TOPLEFT", row, "TOPLEFT", 14, 0)
    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetSize(BULLET, BULLET)
    S.SetColor(row.dot, C.accent)
    row:SetScript("OnEnter", function(self)
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      if self.data.kind == "item" then
        tip:Title(self.data.item.subject)
        if self.data.item.text ~= "" then tip:Line(self.data.item.text, nil, true) end
      else
        tip:Title(L["Fixes"])
        for _, item in ipairs(self.data.items) do tip:Line("- " .. item.subject, nil, true) end
      end
      tip:Show()
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  else
    row = CreateFrame("Frame", nil, d.content)
    row.fs = kind == "version" and S.Text(row, S.FONT_TITLE, "LEFT", C.head) or S.Text(row, S.FONT, "LEFT", C.accent)
    row.fs:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  end
  row.fs:SetWordWrap(true)
  row.kind = kind
  return row
end

local function build()
  local d = S.Dialog("FALWhatsNew", W, MAX_H, L["What's new"])
  d.pool, d.rows = { version = {}, group = {}, item = {}, fixes = {} }, {}

  local scroll = CreateFrame("ScrollFrame", nil, d)
  scroll:EnableMouseWheel(true)
  scroll:SetPoint("TOPLEFT", d, "TOPLEFT", PAD, -TOP)
  scroll:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -PAD - 6, FOOT + 6)
  d.scroll = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(W - 2 * PAD - 6, 400)
  scroll:SetScrollChild(content)
  d.content = content
  -- The addon's logo at the top right of the list (it scrolls with the first release; the rows beside it wrap short)
  d.logo = content:CreateTexture(nil, "ARTWORK")
  d.logo:SetTexture(UI.GOBLIN)
  d.logo:SetSize(LOGO, LOGO)
  d.logo:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, 0)
  local sync = S.ScrollIndicator(d, scroll, content, PAD - 4)
  scroll:SetScript("OnMouseWheel", function(_, delta)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, (scroll:GetVerticalScroll() or 0) - delta * 36)))
    sync()
  end)

  local rule = S.Divider(d, C.accent, 0.35)
  rule:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", PAD, FOOT)
  rule:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -PAD, FOOT)

  d.fullNotes = S.Button(d, L["Full notes"], 110, nil, function()
    d:Hide()
    UI.OpenHelp(H.NEW)
  end)
  S.FitWidth(d.fullNotes, 110)
  d.fullNotes:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -PAD, 10)
  d.off = S.Check(d, L["Don't show after updates"], function(self)
    local off = not self:GetChecked()
    self:SetChecked(off)
    if off then st().whatsNewPopup = false else st().whatsNewPopup = nil end
  end, nil, 200)
  d.off:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", PAD - 3, 8)

  -- Place the rows from the top (after a show, a text size or a skin change); the window grows with them, up to
  -- MAX_H, past which they scroll.
  function d.layout()
    local cw = content:GetWidth()
    d.off:SetWrapWidth(W - 2 * PAD - d.fullNotes:GetWidth() - 16)
    local y, prev = 0, nil
    for _, row in ipairs(d.rows) do
      local kind = row.kind
      if kind == "version" and prev then y = y - 14
      elseif kind == "group" then y = y - 6 end
      local indent = (kind == "item" or kind == "fixes") and 14 or 0
      local w = cw - indent - 4
      if -y < LOGO + 6 then w = w - LOGO - 10 end -- beside the logo
      row.fs:SetWidth(w)
      local h = math.ceil(row.fs:GetStringHeight() or 14)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
      row:SetSize(indent + w, h)
      if row.dot then -- beside the first line, at its middle
        local _, size = row.fs:GetFont()
        row.dot:ClearAllPoints()
        row.dot:SetPoint("CENTER", row, "TOPLEFT", 5, -math.floor((size or 12) / 2 + 1))
      end
      y = y - h - (kind == "version" and 6 or 4)
      prev = row
    end
    d:SetHeight(math.max(MIN_H, math.min(MAX_H, TOP + (-y + 8) + FOOT + 6)))
    -- No taller than its rows (the logo at least): the scroll range is 0 while they fit, so no scroll bar shows
    content:SetHeight(math.max(-y + 8, LOGO + 4))
    local range = scroll:GetVerticalScrollRange() or 0
    if (scroll:GetVerticalScroll() or 0) > range then scroll:SetVerticalScroll(range) end
    sync()
  end
  S.OnRelayout(function() if d:IsShown() then d.layout() end end)

  dialog = d
  return d
end

-- Shows the releases (newest first; default: the newest one) in the window. False when there is nothing to show.
function UI.ShowWhatsNew(releases)
  if not releases then releases = { A.WhatsNew and A.WhatsNew[1] } end
  local rows = H.NewsRows(releases)
  if #rows == 0 then return false end
  local d = dialog or build()
  local used = { version = 0, group = 0, item = 0, fixes = 0 }
  d.rows = {}
  for _, data in ipairs(rows) do
    local kind = data.kind
    used[kind] = used[kind] + 1
    local row = d.pool[kind][used[kind]]
    if not row then
      row = makeRow(d, kind)
      d.pool[kind][used[kind]] = row
    end
    row.data = data
    row.fs:SetText(kind == "item" and data.item.subject or data.text)
    row:Show()
    d.rows[#d.rows + 1] = row
  end
  for kind, list in pairs(d.pool) do
    for i = used[kind] + 1, #list do list[i]:Hide() end
  end
  d.off:SetChecked(st().whatsNewPopup == false)
  d.scroll:SetVerticalScroll(0)
  d:Show()
  d.layout()
  -- Measured again on the next frame: the game can report a new line's height short before its font loads.
  if C_Timer and C_Timer.After then C_Timer.After(0, function() if d:IsShown() then d.layout() end end) end
  return true
end
