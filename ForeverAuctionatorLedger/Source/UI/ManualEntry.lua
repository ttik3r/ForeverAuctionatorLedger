-- Dialog for manual entries (Ledger/Manual.lua): UI.ShowEntryDialog() adds a sale, purchase or other
-- entry; UI.ShowEntryDialog(recordId) edits the quantity and amount of a record. Entries are
-- "<item or text>", quantity, amount in gold (12g 5s or 12.5; "other" may be negative).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C

local dialog

local KINDS = { { key = "sale", label = L["Sale"] }, { key = "purchase", label = L["Purchase"] }, { key = "other", label = L["Other"] } }

local function build()
  local d = S.Dialog("AHLedgerEntryFrame", 380, 236, L["Add entry"])
  d.kind = "sale"

  local function label(text, y)
    local fs = S.Text(d, S.FONT_SMALL, "LEFT", C.muted)
    fs:SetPoint("TOPLEFT", d, "TOPLEFT", 16, y)
    fs:SetText(text)
    return fs
  end
  d.kindLabel = label(L["Type"], -34)
  d.kindButtons = {}
  local prev
  for _, k in ipairs(KINDS) do
    local b = S.Button(d, k.label, 80, nil, function() d:SetKind(k.key) end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -50) end
    d.kindButtons[k.key] = b
    prev = b
  end
  d.nameLabel = label(L["Item or text"], -82)
  d.name = S.SearchBox(d, L["Item name or text"])
  d.name:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -98)
  d.name:SetWidth(348)
  d.qtyLabel = label(L["Quantity"], -128)
  d.qty = S.SearchBox(d, "1")
  d.qty:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -144)
  d.qty:SetWidth(100)
  d.goldLabel = label(L["Amount in gold"], -128)
  d.goldLabel:ClearAllPoints()
  d.goldLabel:SetPoint("TOPLEFT", d, "TOPLEFT", 132, -128)
  d.gold = S.SearchBox(d, "12g 5s")
  d.gold:SetPoint("TOPLEFT", d, "TOPLEFT", 132, -144)
  d.gold:SetWidth(232)
  d.status = S.Text(d, S.FONT_SMALL, "LEFT")
  d.status:SetWordWrap(true)
  d.status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
  d.status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
  d.ok = S.ActionButton(d, L["Save"], 90, nil, function() d:Submit() end)
  d.ok:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
  d.cancel = S.Button(d, L["Cancel"], 90, nil, function() d:Hide() end)
  d.cancel:SetPoint("RIGHT", d.ok, "LEFT", -6, 0)

  function d:SetKind(k)
    self.kind = k
    for key, b in pairs(self.kindButtons) do b:SetSelected(key == k) end
    self.goldLabel:SetText(k == "other" and L["Amount in gold (negative = paid out)"]
      or (k == "sale" and L["Amount received in gold"] or L["Amount paid in gold"]))
  end

  function d:Submit()
    local db = A.DB.Get()
    local err
    if self.editId then
      local e = A.Manual.Editable(db, self.editId)
      if not e then self.status:SetText(L["record not found"]); return end
      local changes = {}
      local q = tonumber(self.qty:GetText())
      if not q then self.status:SetText(L["quantity must be a whole number"]); return end
      changes.qty = q
      local name = self.name:GetText()
      if e.manual and name ~= e.name then changes.name = name end
      if e.field then
        changes.amount = A.Manual.ParseGold(self.gold:GetText(), e.list == "other")
        if not changes.amount then self.status:SetText(L["not an amount: %s"]:format(self.gold:GetText())); return end
      end
      local rec
      rec, err = A.Manual.Edit(db, self.editId, changes)
      if not rec then self.status:SetText(err or L["could not save"]); return end
    else
      local f
      f, err = A.Manual.FromFields(self.name:GetText(), self.qty:GetText(), self.gold:GetText())
      if not f then self.status:SetText(err or L["check the fields"]); return end
      local rec
      rec, err = A.Manual.Add(db, self.kind, f)
      if not rec then self.status:SetText(err or L["could not add"]); return end
    end
    self:Hide()
  end

  return d
end

-- recordId nil: add a manual entry. recordId: edit that record's quantity / amount.
function UI.ShowEntryDialog(recordId)
  if not A.DB.ready then return end
  dialog = dialog or build()
  local d = dialog
  d.status:SetText("")
  d.editId = nil
  d:SetTitle(recordId and L["Edit entry"] or L["Add entry"])
  if recordId then
    local e = A.Manual.Editable(A.DB.Get(), recordId)
    if not e then return end
    d.editId = recordId
    d.kindLabel:Hide()
    for _, b in pairs(d.kindButtons) do b:Hide() end
    d.nameLabel:SetText(e.manual and L["Manual entry"] or L["Recorded entry (the original value is kept)"])
    d.name:SetText(e.name)
    d.qty:SetText(tostring(e.qty or 0))
    d.gold:SetText(e.amount and A.Manual.GoldText(e.amount) or "")
    d.gold:SetShown(e.field ~= nil)
    d.goldLabel:SetShown(e.field ~= nil)
    d.goldLabel:SetText(e.list == "sales" and L["Amount received in gold (before the AH cut)"]
      or e.list == "other" and L["Amount in gold (negative = paid out)"] or L["Amount in gold"])
  else
    d.kindLabel:Show()
    for _, b in pairs(d.kindButtons) do b:Show() end
    d.nameLabel:SetText(L["Item or text"])
    d.name:SetText("")
    d.qty:SetText("1")
    d.gold:SetText("")
    d.gold:Show()
    d.goldLabel:Show()
    d:SetKind(d.kind)
  end
  d:Show()
end
