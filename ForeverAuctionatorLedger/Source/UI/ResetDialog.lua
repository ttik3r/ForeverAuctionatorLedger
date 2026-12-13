-- The Danger block's two resets (Settings > Data & backups): a skinned dialog that lists what the reset clears and
-- what it keeps (A.Settings.ResetLines, the same tables the reset reads), then a toast over the window, shown once,
-- that offers Restore for the settings the reset kept (A.Settings.ResetNow, UI.RestoreReset). The Danger block's own
-- "Restore settings from before the reset" button is the lasting way back.
local A = AHLedger
local L = A.L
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

-- ## Restore

-- Put the settings from before the last reset back; setup closes when its flag came back. Returns ok and what to say.
function UI.RestoreReset()
  local ok, why = SE.UndoReset()
  if ok and A.DB.Get().settings.setupDone then UI.CloseSetup() end
  if UI.RefreshSettings then UI.RefreshSettings() end
  return ok, ok and L["Settings restored from before the reset."] or why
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
  t.restore = S.FitWidth(S.ActionButton(t, L["Restore"], 80, nil, function() t:Restore() end), 80)
  t.ok = S.FitWidth(S.Button(t, L["OK"], 60, nil, function() t:Hide() end), 60)
  t.ok:SetPoint("RIGHT", t, "RIGHT", -10, 0)
  t.restore:SetPoint("RIGHT", t.ok, "LEFT", -6, 0)

  function t:Layout()
    local buttons = self.ok:GetWidth() + (self.restore:IsShown() and self.restore:GetWidth() + 6 or 0)
    self:SetSize(math.ceil(self.text:GetStringWidth()) + buttons + 14 + 14 + 10, math.max(40, self.text:GetStringHeight() + 18))
  end

  function t:Say(text, canRestore)
    self.text:SetText(text)
    self.restore:SetShown(canRestore and true or false)
    self:Layout()
    self:Show()
  end

  function t:Restore()
    local _, msg = UI.RestoreReset()
    self:Say(msg)
  end

  t:ClearAllPoints()
  t:SetPoint("BOTTOM", win, "BOTTOM", 0, 64)
  win:HookScript("OnHide", function() t:Hide() end) -- shown once: closing the window ends it
  S.OnTextSize(function() if t:IsShown() then t:Layout() end end)
  t:Hide()
  toast = t
  return t
end

-- Shown once, after the reset; Settings > Data & backups > Danger keeps the way back.
function UI.ShowResetToast(everything)
  local t = toast or buildToast()
  t:Say((everything and L["Settings and everything you made reset."] or L["Settings reset."]) .. L[" Your earlier settings are kept."], true)
end

-- ## Dialog

local function build()
  local d = S.Dialog("AHLedgerResetDialog", W, 300, "")
  d.intro = wrapped(d, S.FONT, nil, W - 2 * PAD)
  d.intro:SetPoint("TOPLEFT", d, "TOPLEFT", PAD, -40)
  d.clearHead = S.Label(d, L["Cleared"], C.gold)
  d.keepHead = S.Label(d, L["Kept"], C.gold)
  d.clear = wrapped(d, S.FONT, nil, COL_W)
  d.keep = wrapped(d, S.FONT, nil, COL_W)
  d.go = S.FitWidth(S.ActionButton(d, "", 120, nil, function() d:Accept() end), 120)
  d.go:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -PAD, 14)
  d.cancel = S.FitWidth(S.Button(d, CANCEL or L["Cancel"], 90, nil, function() d:Hide() end), 90)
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
    SE.ResetNow(everything)
    UI.ShowResetToast(everything)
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
  d:SetTitle(everything and L["Reset everything you made?"] or L["Reset settings?"])
  d.intro:SetText(string.format(L["%s of the profile %s go back to their defaults. Your current settings are kept so you can restore them; records are not touched."],
    everything and L["The settings and the things you made"] or L["The settings"], A.Profiles.Active()))
  local clear = bullets(lines.clear)
  if #lines.made > 0 then
    clear = clear .. "\n\n" .. S.Color(L["Also cleared, because you made them:"], "orange") .. "\n" .. bullets(lines.made)
  end
  d.clear:SetText(clear)
  d.keep:SetText(bullets(lines.keep))
  d.go:SetLabel(everything and L["Reset everything"] or L["Reset settings"])
  d:Show()
  d:Layout()
end
