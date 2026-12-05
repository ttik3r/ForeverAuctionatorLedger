-- The Danger block's two resets (Settings > Data & backups): a skinned dialog that lists what the reset clears and
-- what it keeps (A.Settings.ResetLines, the same tables the reset reads), then a toast over the window that offers
-- Restore from the safety copy the reset took (A.Settings.ResetNow, A.DB.Restore).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local SE = A.Settings

local W, PAD, GAP = 600, 16, 16
local COL_W = (W - 2 * PAD - GAP) / 2
local dialog, toast

local function bullets(lines)
  local t = {}
  for i, line in ipairs(lines) do t[i] = "- " .. line end
  return table.concat(t, "\n")
end

local function wrapped(parent, font, color, w)
  local fs = S.Text(parent, font, "LEFT", color)
  fs:SetWordWrap(true)
  fs:SetJustifyV("TOP")
  fs:SetWidth(w)
  return fs
end

-- ## Toast

local function buildToast()
  local win = UI.GetWindow()
  local t = CreateFrame("Frame", "AHLedgerResetToast", win)
  t:SetFrameStrata("DIALOG")
  t:EnableMouse(true)
  t.panel = S.Panel(t, { bg = C.dialog, border = C.gold, tex = true })
  t.panel:SetAllPoints(t)
  t.panel:SetFrameLevel(math.max(0, t:GetFrameLevel() - 1))
  t.text = S.Text(t, S.FONT, "LEFT")
  t.text:SetPoint("LEFT", t, "LEFT", 14, 0)
  t.restore = S.FitWidth(S.ActionButton(t, "Restore", 80, 22, function() t:Restore() end), 80)
  t.ok = S.FitWidth(S.Button(t, "OK", 60, 22, function() t:Hide() end), 60)
  t.ok:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.restore:SetPoint("RIGHT", t.ok, "LEFT", -6, 0)

  function t:Layout()
    local buttons = self.ok:GetWidth() + (self.restore:IsShown() and self.restore:GetWidth() + 6 or 0)
    self:SetSize(math.ceil(self.text:GetStringWidth()) + buttons + 14 + 14 + 10, math.max(40, self.text:GetStringHeight() + 18))
  end

  function t:Say(text, entry)
    self.entry = entry
    self.text:SetText(text)
    self.restore:SetShown(entry ~= nil)
    self:Layout()
    self:Show()
  end

  -- Only the copy this reset took: a later import, erase or reset replaced the slot, so the toast no longer restores.
  function t:Restore()
    local bak = type(AHLEDGER_BAK) == "table" and AHLEDGER_BAK or {}
    if not self.entry or bak.safety ~= self.entry then
      self:Say("The safety copy has changed since. Restore it from Data & backups > Backups.")
    elseif A.DB.Restore("safety") then
      if A.DB.Get().settings.setupDone then UI.CloseSetup() end
      self:Say("Restored from the safety copy.")
    else
      self:Say("That copy holds no records. Nothing was restored.")
    end
  end

  t:ClearAllPoints()
  t:SetPoint("BOTTOM", win, "BOTTOM", 0, 64)
  S.OnTextSize(function() if t:IsShown() then t:Layout() end end)
  t:Hide()
  toast = t
  return t
end

-- copied: the reset took a safety copy (DB.Safety), which the toast's Restore brings back.
function UI.ShowResetToast(everything, copied)
  local t = toast or buildToast()
  local what = everything and "Settings and everything you made reset." or "Settings reset."
  if copied then t:Say(what .. " Safety copy taken.", AHLEDGER_BAK.safety)
  else t:Say(what) end
end

-- ## Dialog

local function build()
  local d = S.Dialog("AHLedgerResetDialog", W, 300, "")
  d.intro = wrapped(d, S.FONT, nil, W - 2 * PAD)
  d.intro:SetPoint("TOPLEFT", d, "TOPLEFT", PAD, -40)
  d.clearHead = S.Label(d, "Cleared", C.gold)
  d.keepHead = S.Label(d, "Kept", C.gold)
  d.clear = wrapped(d, S.FONT, nil, COL_W)
  d.keep = wrapped(d, S.FONT, nil, COL_W)
  d.go = S.FitWidth(S.ActionButton(d, "", 120, 22, function() d:Accept() end), 120)
  d.go:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -PAD, 14)
  d.cancel = S.FitWidth(S.Button(d, CANCEL or "Cancel", 90, 22, function() d:Hide() end), 90)
  d.cancel:SetPoint("RIGHT", d.go, "LEFT", -6, 0)

  function d:Layout()
    local y = 40 + math.ceil(self.intro:GetStringHeight()) + 14
    self.clearHead:ClearAllPoints()
    self.clearHead:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
    self.keepHead:ClearAllPoints()
    self.keepHead:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + COL_W + GAP, -y)
    y = y + math.ceil(self.clearHead:GetStringHeight()) + 6
    self.clear:ClearAllPoints()
    self.clear:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
    self.keep:ClearAllPoints()
    self.keep:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + COL_W + GAP, -y)
    y = y + math.ceil(math.max(self.clear:GetStringHeight(), self.keep:GetStringHeight())) + 18
    self:SetHeight(y + 22 + 14)
  end

  function d:Accept()
    local everything = self.everything
    self:Hide()
    UI.ShowResetToast(everything, SE.ResetNow(everything))
  end

  S.OnTextSize(function() if d:IsShown() then d:Layout() end end)
  dialog = d
  return d
end

-- everything: "Reset everything I made" (the things you made go too); else "Reset settings".
function UI.ShowReset(everything)
  local d = dialog or build()
  d.everything = everything and true or false
  if toast then toast:Hide() end
  local lines = SE.ResetLines(d.everything)
  local copy = A.DB.Counts(A.DB.Get()).total > 0 and "A safety copy is taken first."
    or "There are no records yet, so no safety copy is taken and this cannot be undone."
  d:SetTitle(everything and "Reset everything you made?" or "Reset settings?")
  d.intro:SetText(string.format("%s of the profile %s go back to their defaults. %s",
    everything and "The settings and the things you made" or "The settings", A.Profiles.Active(), copy))
  local clear = bullets(lines.clear)
  if #lines.made > 0 then
    clear = clear .. "\n\n" .. S.Color("Also cleared, because you made them:", "orange") .. "\n" .. bullets(lines.made)
  end
  d.clear:SetText(clear)
  d.keep:SetText(bullets(lines.keep))
  d.go:SetLabel(everything and "Reset everything" or "Reset settings")
  d:Show()
  d:Layout()
end
