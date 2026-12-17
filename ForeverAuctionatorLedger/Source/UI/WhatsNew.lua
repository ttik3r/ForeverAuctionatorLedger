-- The What's new window: after an update (Core/Help.lua's login check) and on /fal new. Short by design: one line
-- per new or changed feature (the entry's subject; hover it for the whole entry) and the fixes counted in one line
-- (hover it for their subjects). Full notes opens Help > What's new with every entry in full. The box turns the
-- window off after updates (settings.whatsNewPopup, also in Settings > Everyday > Help and what's new); the chat line
-- says it instead. It wears the main window's frame in the theme (S.DecorateWindow: the portrait medallion and title
-- plaque, or the flat chrome) with the addon's logo as its corner piece (S.DockLogo), and the theme's content box
-- inside.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local H = A.Help

local W, MIN_H, MAX_H = 560, 240, 480
local INSET, FOOT = 12, 44 -- the list's inset in the content box; the footer's height (rule, box, Full notes)
local BULLET = 4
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
    -- The whole entry as a help tooltip (docs/tooltip-style.md): the subject as its title, the rest as its intro, its
    -- nested items as sections; the fixes line lists the fixes' subjects
    row:SetScript("OnEnter", function(self)
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      local item = self.data.item
      if item then
        tip:Help({ title = item.subject, intro = item.text ~= "" and item.text or nil, sections = item.sections,
          foot = item.foot })
      else
        local rows = {}
        for i, fix in ipairs(self.data.items) do rows[i] = fix.subject end
        tip:Help({ title = L["Fixes"], sections = { { rows = rows } } })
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
  local d
  for _, template in ipairs({ "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
    local ok, f = pcall(CreateFrame, "Frame", "FALWhatsNew", UIParent, template)
    if ok and f then d = f; break end
  end
  if not d then error("no usable frame template") end
  pcall(ButtonFrameTemplate_HideButtonBar, d)
  if d.Inset then d.Inset:Hide() end
  d:SetSize(W, MAX_H)
  d:SetPoint("CENTER")
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:SetToplevel(true)
  d:EnableMouse(true)
  S.SkinRoot(d)
  S.EscapeClosesAlone(d, "FALWhatsNew")
  d.pool, d.rows = { version = {}, group = {}, item = {}, fixes = {} }, {}

  -- The theme's content box, inset like the main window's view, with its own backdrop (a theme's panel may be
  -- see-through and nothing of ours is under the window)
  local body = S.Panel(d, { role = "side" })
  S.Backdrop(body)
  d.body = body
  -- The corner piece: the logo only (the Goblinomics switch is the main window's)
  d.logo = S.GoblinSwitch(d, 22)
  d.logo:EnableMouse(false)

  local scroll = CreateFrame("ScrollFrame", nil, body)
  scroll:EnableMouseWheel(true)
  scroll:SetPoint("TOPLEFT", body, "TOPLEFT", INSET, -INSET)
  scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -INSET - 6, FOOT + 6)
  d.scroll = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(W - 2 * INSET, 400)
  scroll:SetScrollChild(content)
  d.content = content
  local sync = S.ScrollIndicator(body, scroll, content, INSET - 4)
  scroll:SetScript("OnMouseWheel", function(_, delta)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, (scroll:GetVerticalScroll() or 0) - delta * 36)))
    sync()
  end)

  local rule = S.Divider(body, C.accent, 0.35)
  rule:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", INSET, FOOT)
  rule:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -INSET, FOOT)
  d.fullNotes = S.Button(body, L["Full notes"], 110, nil, function()
    d:Hide()
    UI.OpenHelp(H.NEW)
  end)
  S.FitWidth(d.fullNotes, 110)
  d.fullNotes:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -INSET, 10)
  d.off = S.Check(body, L["Don't show after updates"], function(self)
    local off = not self:GetChecked()
    self:SetChecked(off)
    if off then st().whatsNewPopup = false else st().whatsNewPopup = nil end
  end, nil, 200)
  d.off:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", INSET - 3, 8)

  -- The frame, logo and title in the theme, and the content box inset to match (at build and on a skin change)
  local function dress()
    S.DecorateWindow(d)
    S.DockLogo(d, d.logo)
    local title = L["What's new"]
    if d.plaque then d.plaque:SetText(title) end
    if d.flatTitle then
      d.flatTitle:SetText(title)
      d.flatTitle:ClearAllPoints()
      d.flatTitle:SetPoint("LEFT", d.logo, "RIGHT", 6, 0)
    end
    if d.SetTitle then d:SetTitle(title) elseif d.TitleText then d.TitleText:SetText(title) end
    local pad = S.Metric("winPad")
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", d, "TOPLEFT", pad, -(S.Metric("winTop") or 28))
    body:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -pad, S.Metric("winBottom"))
    content:SetWidth(W - 2 * pad - 2 * INSET - 6)
  end
  dress()
  S.OnSkin(dress)

  -- Place the rows from the top (after a show, a text size or a skin change); the window grows with them, up to
  -- MAX_H, past which they scroll. Rows level with the logo, where it reaches into the list, start right of it.
  function d.layout()
    local cw = content:GetWidth()
    d.off:SetWrapWidth(cw - d.fullNotes:GetWidth() - 16)
    local depth, shift = 0, 0
    local lb, lr, top, left = d.logo:GetBottom(), d.logo:GetRight(), scroll:GetTop(), scroll:GetLeft()
    if lb and lr and top and left and lb < top then depth, shift = top - lb + 2, math.max(0, lr - left + 8) end
    local y, prev = 0, nil
    for _, row in ipairs(d.rows) do
      local kind = row.kind
      if kind == "version" and prev then y = y - 14
      elseif kind == "group" then y = y - 6 end
      local x = -y < depth and shift or 0
      local indent = (kind == "item" or kind == "fixes") and 14 or 0
      local w = cw - x - indent - 4
      row.fs:SetWidth(w)
      local h = math.ceil(row.fs:GetStringHeight() or 14)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", content, "TOPLEFT", x, y)
      row:SetSize(indent + w, h)
      if row.dot then -- beside the first line, at its middle
        local _, size = row.fs:GetFont()
        row.dot:ClearAllPoints()
        row.dot:SetPoint("CENTER", row, "TOPLEFT", 5, -math.floor((size or 12) / 2 + 1))
      end
      y = y - h - (kind == "version" and 6 or 4)
      prev = row
    end
    local chrome = (S.Metric("winTop") or 28) + INSET + FOOT + 6 + S.Metric("winBottom") -- the window around the list
    d:SetHeight(math.max(MIN_H, math.min(MAX_H, chrome + (-y + 8))))
    -- No taller than its rows: the scroll range is 0 while they fit, so no scroll bar shows
    content:SetHeight(-y + 8)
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
