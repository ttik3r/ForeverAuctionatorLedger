-- Dialog for manual entries (Ledger/Manual.lua): UI.ShowEntryDialog() adds a sale, purchase or other
-- entry; UI.ShowEntryDialog(recordId) edits the quantity and amount of a record. Entries are
-- "<item or text>", quantity, amount in gold (12g 5s or 12.5; "other" may be negative).
local A = AHLedger
local UI = A.UI
local S = UI.Skin

local dialog

local KINDS = { { key = "sale", label = "Sale" }, { key = "purchase", label = "Purchase" }, { key = "other", label = "Other" } }

local function build()
  local ok, d = pcall(CreateFrame, "Frame", "AHLedgerEntryFrame", UIParent, "BasicFrameTemplateWithInset")
  if not ok then d = CreateFrame("Frame", "AHLedgerEntryFrame", UIParent) end
  d:SetSize(380, 236)
  d:SetPoint("CENTER")
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:EnableMouse(true)
  d.kind = "sale"

  local function label(text, y)
    local fs = d:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", d, "TOPLEFT", 16, y)
    fs:SetText(text)
    return fs
  end
  d.kindLabel = label("Type", -34)
  d.kindButtons = {}
  local prev
  for _, k in ipairs(KINDS) do
    local b = S.Button(d, k.label, 80, 22, function() d:SetKind(k.key) end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -50) end
    d.kindButtons[k.key] = b
    prev = b
  end
  d.nameLabel = label("Item or text", -82)
  d.name = S.SearchBox(d, "Item name or text")
  d.name:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -98)
  d.name:SetWidth(348)
  d.qtyLabel = label("Quantity", -128)
  d.qty = S.SearchBox(d, "1")
  d.qty:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -144)
  d.qty:SetWidth(100)
  d.goldLabel = label("Amount in gold", -128)
  d.goldLabel:ClearAllPoints()
  d.goldLabel:SetPoint("TOPLEFT", d, "TOPLEFT", 132, -128)
  d.gold = S.SearchBox(d, "12g 5s")
  d.gold:SetPoint("TOPLEFT", d, "TOPLEFT", 132, -144)
  d.gold:SetWidth(232)
  d.status = d:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  d.status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
  d.status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
  d.status:SetJustifyH("LEFT")
  d.ok = S.ActionButton(d, "Save", 90, 22, function() d:Submit() end)
  d.ok:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
  d.cancel = S.Button(d, "Cancel", 90, 22, function() d:Hide() end)
  d.cancel:SetPoint("RIGHT", d.ok, "LEFT", -6, 0)

  function d:SetKind(k)
    self.kind = k
    for key, b in pairs(self.kindButtons) do b:SetSelected(key == k) end
    self.goldLabel:SetText(k == "other" and "Amount in gold (negative = paid out)"
      or (k == "sale" and "Amount received in gold" or "Amount paid in gold"))
  end

  function d:Submit()
    local db = A.DB.Get()
    local err
    if self.editId then
      local e = A.Manual.Editable(db, self.editId)
      if not e then self.status:SetText("record not found"); return end
      local changes = {}
      local q = tonumber(self.qty:GetText())
      if not q then self.status:SetText("quantity must be a whole number"); return end
      changes.qty = q
      if e.field then
        changes.amount = A.Manual.ParseGold(self.gold:GetText(), e.list == "other")
        if not changes.amount then self.status:SetText("not an amount: " .. self.gold:GetText()); return end
      end
      local rec
      rec, err = A.Manual.Edit(db, self.editId, changes)
      if not rec then self.status:SetText(err or "could not save"); return end
    else
      local f
      f, err = A.Manual.FromFields(self.name:GetText(), self.qty:GetText(), self.gold:GetText())
      if not f then self.status:SetText(err or "check the fields"); return end
      local rec
      rec, err = A.Manual.Add(db, self.kind, f)
      if not rec then self.status:SetText(err or "could not add"); return end
    end
    self:Hide()
  end

  table.insert(UISpecialFrames, "AHLedgerEntryFrame")
  return d
end

-- recordId nil: add a manual entry. recordId: edit that record's quantity / amount.
function UI.ShowEntryDialog(recordId)
  if not A.DB.ready then return end
  dialog = dialog or build()
  local d = dialog
  d.status:SetText("")
  d.editId = nil
  local title = recordId and "Edit entry" or "Add entry"
  if d.SetTitle then d:SetTitle(title)
  else
    local t = d.TitleText or (d.TitleContainer and d.TitleContainer.TitleText)
    if t then t:SetText(title) end
  end
  if recordId then
    local e = A.Manual.Editable(A.DB.Get(), recordId)
    if not e then return end
    d.editId = recordId
    d.kindLabel:Hide()
    for _, b in pairs(d.kindButtons) do b:Hide() end
    d.nameLabel:SetText(e.manual and "Manual entry" or "Recorded entry (the original value is kept)")
    d.name:SetText(e.name)
    d.qty:SetText(tostring(e.qty or 0))
    d.gold:SetText(e.amount and A.Manual.GoldText(e.amount) or "")
    d.gold:SetShown(e.field ~= nil)
    d.goldLabel:SetShown(e.field ~= nil)
    d.goldLabel:SetText(e.list == "sales" and "Amount received in gold (before the AH cut)"
      or e.list == "other" and "Amount in gold (negative = paid out)" or "Amount in gold")
  else
    d.kindLabel:Show()
    for _, b in pairs(d.kindButtons) do b:Show() end
    d.nameLabel:SetText("Item or text")
    d.name:SetText("")
    d.qty:SetText("1")
    d.gold:SetText("")
    d.gold:Show()
    d.goldLabel:Show()
    d:SetKind(d.kind)
  end
  d:Show()
end
