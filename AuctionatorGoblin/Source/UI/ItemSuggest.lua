-- Name suggestions under an item box, and the button that takes the item of Auctionator's last search (AGB-534).
--
-- UI.ItemSuggest(edit, take)   the dropdown for an item box: while the player types 2 letters or more it lists up to
--                              MAX_ROWS items (icon, name in its quality colour, Auctionator price; A.ItemPick.Suggest).
--                              A click on a row picks it; so do Up/Down to a row and Enter. Escape, a pick, a click away or
--                              an emptied box close it. A pick calls take(itemID, nil), the function the box already gives
--                              UI.ItemBox for a shift-clicked item. The box gets edit.suggest (see below).
-- UI.LastSearchButton(parent, take[, size])   a small button: one click takes the item of Auctionator's last search; its
--                              tooltip names what it would take. btn:Update() re-reads it (enabled only with such an item);
--                              btn:SetLocked(true) turns it off whatever the search was.
--
-- edit.suggest: frame, rows (the visible ones), hits, selected (row Up/Down moved to, or nil), IsOpen(), Refresh(),
-- Close(), Pick(i), Move(step). enterPicked is true while the Enter being handled picked a row, so a box whose Enter
-- also does something (the Sniper's Add) can leave that to the pick.
local A = AGB
local UI = A.UI
local L = A.L
local U = A.Util
local IP = A.ItemPick

UI.SUGGEST_ROWS = 8
local ROW_H, ICON = 20, 16

local function rowText(hit)
  return (IP.QualityColor(hit.quality)) .. hit.name .. "|r"
end

function UI.ItemSuggest(edit, take)
  local sg = { hits = {}, rows = {} }
  local dd = CreateFrame("Frame", nil, edit)
  dd:SetFrameStrata("FULLSCREEN_DIALOG") -- above the Ledger window and the AH panel, whatever they are drawn in
  dd:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", -2, -2)
  dd:SetPoint("TOPRIGHT", edit, "BOTTOMRIGHT", 2, -2)
  dd:EnableMouse(true) -- a click between rows stays in the list
  dd:Hide()
  local bg = dd:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.05, 0.05, 0.05, 0.97)
  for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
      { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local line = dd:CreateTexture(nil, "BORDER")
    line:SetColorTexture(0.55, 0.55, 0.55, 1)
    line:SetPoint(e[1], dd, e[1], 0, 0)
    line:SetPoint(e[2], dd, e[2], 0, 0)
    if e[3] then line:SetHeight(1) else line:SetWidth(1) end
  end
  sg.frame = dd

  local function paint()
    for i, row in ipairs(sg.rows) do
      if row.hl then row.hl:SetShown(i == sg.selected) end
    end
  end

  function sg:IsOpen() return dd:IsShown() end

  function sg:Close()
    sg.selected, sg.arrowed, sg.hits = nil, nil, {}
    dd:Hide()
  end

  function sg:Pick(i)
    local hit = sg.hits[i]
    if not hit then return false end
    sg:Close()
    take(hit.itemID, nil)
    return true
  end

  function sg:Move(step)
    local n = #sg.hits
    if n == 0 then return end
    local i = sg.selected
    if not i then i = step > 0 and 1 or n else i = (i - 1 + step) % n + 1 end
    sg.selected, sg.arrowed = i, i -- the arrowed row is the one Enter takes; hovering only lights a row
    paint()
  end

  local function makeRow(i)
    local row = CreateFrame("Button", nil, dd)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", dd, "TOPLEFT", 2, -2 - (i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", dd, "TOPRIGHT", -2, -2 - (i - 1) * ROW_H)
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(0.25, 0.4, 0.7, 0.55)
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.price = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.price:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.price:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", function() sg.selected = i; paint() end)
    row:SetScript("OnClick", function() sg:Pick(i) end)
    sg.rows[i] = row
    return row
  end

  -- Lists what the box holds now; closes when it is too short, a link or matches nothing.
  function sg:Refresh()
    local text = edit:GetText() or ""
    local hits = (text:find("|H", 1, true) or not edit:HasFocus()) and {} or IP.Suggest(text, UI.SUGGEST_ROWS)
    sg.hits, sg.selected, sg.arrowed = hits, nil, nil
    if #hits == 0 then return sg:Close() end
    -- A full name the box already holds needs no list (it would lie over the boxes under it).
    local typed = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
    for _, hit in ipairs(hits) do
      if hit.name and hit.name:lower() == typed then return sg:Close() end
    end
    for i, hit in ipairs(hits) do
      local row = sg.rows[i] or makeRow(i)
      row.icon:SetTexture(hit.icon)
      row.name:SetText(rowText(hit))
      row.price:SetText(hit.price and U.CoinsShort(hit.price) or "")
      row:Show()
    end
    for i = #hits + 1, #sg.rows do sg.rows[i]:Hide() end
    dd:SetHeight(#hits * ROW_H + 4)
    paint()
    dd:Show()
  end

  edit:HookScript("OnTextChanged", function(_, user)
    if user then sg:Refresh() end
    if (edit:GetText() or "") == "" then sg:Close() end
  end)
  edit:HookScript("OnArrowPressed", function(_, key)
    if not sg:IsOpen() then return end
    if key == "DOWN" then sg:Move(1) elseif key == "UP" then sg:Move(-1) end
  end)
  edit:HookScript("OnEnterPressed", function()
    sg.enterPicked = false
    if sg:IsOpen() and sg.arrowed then sg.enterPicked = sg:Pick(sg.arrowed) end
  end)
  edit:HookScript("OnEscapePressed", function() sg:Close() end)
  -- Focus leaves with the click on a row (the client may drop it before OnClick): the list stays while the mouse is on it.
  local function leave()
    if not dd:IsShown() or edit:HasFocus() or dd:IsMouseOver() then return end
    sg:Close()
  end
  edit:HookScript("OnEditFocusLost", function()
    if C_Timer and C_Timer.After then C_Timer.After(0, leave) else leave() end
  end)
  dd:SetScript("OnLeave", function() if C_Timer and C_Timer.After then C_Timer.After(0, leave) else leave() end end)
  edit:HookScript("OnHide", function() sg:Close() end)

  edit.suggest = sg
  return sg
end

-- ## The last Auctionator search --------------------------------------------------------------------------------
function UI.LastSearchButton(parent, take, size)
  size = size or 22
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  icon:SetSize(size - 6, size - 6)
  icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.15)
  b.icon = icon
  local itemID, term
  local function paint()
    local on = itemID ~= nil and not b.locked
    b:SetEnabled(on)
    icon:SetDesaturated(not on)
    icon:SetAlpha(on and 1 or 0.4)
  end
  -- Re-reads Auctionator's last search; returns its item and the text searched.
  function b:Update()
    itemID, term = IP.LastSearch()
    paint()
    return itemID, term
  end
  -- A locked button (a run is on) takes nothing, whatever the last search was.
  function b:SetLocked(on)
    self.locked = on and true or false
    paint()
  end
  b:SetMotionScriptsWhileDisabled(true)
  b:SetScript("OnClick", function(self)
    local id = self:Update()
    if id and not self.locked then take(id, nil) end
  end)
  b:SetScript("OnEnter", function(self)
    local id, text = self:Update()
    local tip = UI.Skin.Tip(self, "ANCHOR_LEFT")
    if not tip then return end
    tip:Title(L["Last Auctionator search"])
    tip:Gap()
    if id then
      local info = IP.Info(id)
      tip:Data(L["Item"], UI.Skin.QualityColor(id, info.link) .. (info.name or text) .. "|r")
    else
      tip:Line(L["Search an item in Auctionator first."])
    end
    tip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  b:SetScript("OnShow", function(self) self:Update() end)
  return b
end
