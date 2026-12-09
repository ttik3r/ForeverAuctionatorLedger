-- Shared UI helpers: filter state, the global range, context menus, the export and import dialogs (skin dialogs).
local A = AHLedger
local L = A.L
local UI = {}
A.UI = UI

UI.state = { char = nil, ah = nil }   -- filters shared by every page; range lives in settings, the realm is the current one

local logged = {}
function UI.LogOnce(key, msg)
  if logged[key] then return end
  logged[key] = true
  A.Print(msg)
end

-- Keyboard capture (a frame with EnableKeyboard takes every key unless it propagates them). SetPropagateKeyboardInput
-- is protected in combat: a blocked call leaves propagation off, and a shown keyboard frame then eats the whole
-- keyboard until combat ends (and the blocked call raises "Interface action failed because of an AddOn"). So a frame
-- never has the keyboard in combat: UI.SetKeyboard turns it on only out of combat, after propagation is on, and off
-- again on PLAYER_REGEN_DISABLED; it comes back on PLAYER_REGEN_ENABLED.
local keyFrames = setmetatable({}, { __mode = "k" }) -- frame -> true while the frame wants the keyboard
local function inCombat() return InCombatLockdown and InCombatLockdown() end

local function applyKeyboard(f)
  if keyFrames[f] and not inCombat() then
    f:SetPropagateKeyboardInput(true)
    f:EnableKeyboard(true)
  else
    f:EnableKeyboard(false)
  end
end

-- Want (or stop wanting) key presses on f; its OnKeyDown decides per key with UI.SetPropagate.
function UI.SetKeyboard(f, on)
  keyFrames[f] = on or nil
  applyKeyboard(f)
end

-- SetPropagateKeyboardInput from a key handler; false (and no call) in combat.
function UI.SetPropagate(f, propagate)
  if inCombat() then return false end
  f:SetPropagateKeyboardInput(propagate)
  return true
end

A.Events.Register("PLAYER_REGEN_DISABLED", function() for f in pairs(keyFrames) do applyKeyboard(f) end end)
A.Events.Register("PLAYER_REGEN_ENABLED", function() for f in pairs(keyFrames) do applyKeyboard(f) end end)

function UI.Settings()
  local db = A.DB.Get()
  db.settings = db.settings or {}
  return db.settings
end

-- The Ledger Mail panel keeps Blizzard's stock frame under every Ledger skin, like the mailbox beside it.
function UI.MailPanel(title, top)
  local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "ButtonFrameTemplate")
  if ok then
    if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
    if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(f) end
  else
    f = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
  end
  local heading = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
  if f.SetTitle then f:SetTitle(title) elseif heading then heading:SetText(title) end
  if heading then heading:SetFontObject(UI.Skin.Fonts.normal) end
  if f.Inset then
    f.Inset:ClearAllPoints()
    f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -top)
    f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
  end
  return f
end

-- The one range every page uses (Market.RANGES). Never picked: 7 days in Goblinomics, 30 days in Ledger mode.
function UI.Range()
  local r = UI.Settings().range
  for _, v in ipairs(A.Market.RANGES) do if v.key == r then return r end end
  return A.Mode.Pro() and "7d" or "30d"
end

function UI.SetRange(key) UI.Settings().range = key end

-- A pick of range, character or AH changes what every page shows: the Ledger window refreshes for it at once, past
-- the wait it puts on ordinary data changes (UI.DATA_REFRESH).
UI.nowStamp = 0
function UI.ChangedNow() UI.nowStamp = UI.nowStamp + 1; A.Data.Changed() end

UI.RANGE_NAME = { session = L["this session"], today = L["today"], ["1d"] = L["last 24 hours"], ["7d"] = L["7 days"],
  ["30d"] = L["30 days"], ["90d"] = L["90 days"], reset = L["since weekly reset"], all = L["all time"] }

-- The compact chip matches the range dropdown.
function UI.ShortRangeName(range)
  for _, r in ipairs(A.Market.RANGES) do if r.key == range then return r.label end end
end

-- Keep the range even when the full heading doesn't fit. Steps: 1 full ("NET · 30 days"), 2 short chip ("NET · 30d"),
-- 3 short title too. Returns the step used; minStep starts there (headings shown side by side shorten together).
function UI.FitRangeHeader(fs, room, title, range, shortTitle, minStep)
  local width = fs.GetUnboundedStringWidth or fs.GetStringWidth
  minStep = minStep or 1
  if minStep <= 1 then
    fs:SetText(title .. " · " .. UI.RANGE_NAME[range])
    if width(fs) <= room then return 1 end
  end
  local chip = " · " .. UI.ShortRangeName(range)
  fs:SetText(title .. chip)
  if not shortTitle or (minStep <= 2 and width(fs) <= room) then return 2 end
  fs:SetText(shortTitle .. chip)
  return 3
end

-- The Query filter every page uses: the current realm (Forever's ruleset) and the auction house picked in Filters
-- (UI.state.ah: "Alliance" or "Horde" = that faction's AH, "blackwater" = the neutral one, nil = all).
function UI.Extra()
  local ah = UI.state.ah
  return { realm = A.Util.Ruleset(), ah = ah and (ah == "blackwater" and "blackwater" or "faction") or nil,
    faction = ah ~= "blackwater" and ah or nil }
end

-- Context menu at owner (modern MenuUtil). gen(owner, root) adds entries with root:CreateRadio,
-- CreateButton, CreateTitle, CreateDivider.
function UI.OpenMenu(owner, gen)
  if MenuUtil and MenuUtil.CreateContextMenu then MenuUtil.CreateContextMenu(owner, gen) end
end

-- The mark entries of an item's right-click menu (root: the MenuUtil root of UI.OpenMenu): Keep (the sell advice never
-- suggests selling it, Ledger/Kept.lua) and Ignore (it is in no list, Ledger/IgnoredItems.lua), each turning into its
-- opposite while it is set. Nothing is added for a row without an item ID.
function UI.AddMarkEntries(root, itemID)
  if type(itemID) ~= "number" then return end
  local db = A.DB.Get()
  root:CreateButton(A.Kept.Is(db, itemID) and L["Stop keeping this item"] or L["Keep this item"], function()
    A.Kept.Toggle(A.DB.Get(), itemID)
  end)
  local ignored = A.IgnoredItems.Is(db, itemID)
  root:CreateButton(ignored and L["Stop ignoring this item"] or L["Ignore this item"], function()
    A.IgnoredItems.Mark(A.DB.Get(), itemID, not ignored)
  end)
end

-- Scrollable, selectable text box with the CSV .
local exportFrame
function UI.ShowExport(text, caption)
  if not exportFrame then
    local d = UI.Skin.Dialog("AHLedgerExportFrame", 520, 320)
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 14, -34)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -34, 14)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetMaxLetters(0) -- no cap: a long CSV export shows whole, like the import box
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(460)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sf:SetScrollChild(eb)
    d.edit = eb
    exportFrame = d
  end
  exportFrame:SetTitle(caption or L["Export Results (Ctrl+C to copy)"])
  exportFrame:Show()
  exportFrame.edit:SetText(text)
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end

-- Paste box for a TSM Accounting CSV: kind for rows without a Type column, Preview and Import.
local importFrame
function UI.ShowTSMImport()
  if not importFrame then
    local S = UI.Skin
    local d = S.Dialog("AHLedgerImportFrame", 560, 400, L["Import TSM Accounting CSV"])
    local function button(text, w) return S.Button(d, text, w, 22) end
    local help = S.Text(d, S.FONT_SMALL, "LEFT")
    help:SetWordWrap(true)
    help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -32)
    help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -32)
    help:SetText(L["Paste the CSV text below (Ctrl+V). Rows without a Type column are imported as:"])
    d.kind = "sale"
    local sales, buys = button(L["Sales"], 90), button(L["Purchases"], 90)
    sales:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -52)
    buys:SetPoint("LEFT", sales, "RIGHT", 6, 0)
    local current = S.Text(d, S.FONT_SMALL, "LEFT", S.C.gold)
    current:SetPoint("LEFT", buys, "RIGHT", 10, 0)
    local function setKind(k)
      d.kind = k
      current:SetText(k == "sale" and L["Now: sales"] or L["Now: purchases"])
      if sales.SetEnabled then sales:SetEnabled(k ~= "sale"); buys:SetEnabled(k ~= "buy") end
      d:Preview()
    end
    sales:SetScript("OnClick", function() setKind("sale") end)
    buys:SetScript("OnClick", function() setKind("buy") end)
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -82)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(500)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    eb:SetScript("OnTextChanged", function() if d.Preview then d:Preview() end end)
    sf:SetScrollChild(eb)
    d.edit = eb
    local status = S.Text(d, S.FONT, "LEFT")
    status:SetWordWrap(true)
    status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
    status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
    d.status = status
    local import = button(L["Import"], 100)
    import:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
    local undo = button(L["Undo last import"], 130)
    undo:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 14)
    d.import, d.undo = import, undo
    function d:Preview()
      local text = self.edit:GetText() or ""
      if not text:find("%S") then self.status:SetText(""); self.import:SetEnabled(false); return end
      local plan, why = A.TSMImport.Map(text, self.kind)
      if not plan then self.status:SetText(why or "") ; self.import:SetEnabled(false); return end
      local st = plan.stats
      self.status:SetText(L["Would add %s"]:format(A.TSMImport.Summary(st)))
      self.import:SetEnabled(st.sales + st.purchases + st.failures > 0)
    end
    function d:RefreshUndo()
      local last = A.ImportLog.Last(A.DB.Get())
      self.undo:SetEnabled(last ~= nil)
    end
    import:SetScript("OnClick", function()
      local stats, why = A.TSMImport.Run(d.edit:GetText() or "", d.kind, function() d:Preview(); d:RefreshUndo() end)
      if not stats then d.status:SetText(why or "") end
    end)
    undo:SetScript("OnClick", function()
      A.ImportLog.RequestUndo(function() d:Preview(); d:RefreshUndo() end)
    end)
    importFrame = d
    setKind("sale")
  end
  importFrame:Show()
  importFrame:RefreshUndo()
  importFrame:Preview()
  importFrame.edit:SetFocus()
end

-- Paste box for an export string: Merge adds what is missing, Replace swaps everything (asks twice).
local dataFrame
function UI.ShowDataImport()
  if not dataFrame then
    local S = UI.Skin
    local d = S.Dialog("AHLedgerDataImportFrame", 520, 340, L["Import export string"])
    local function button(text, w) return S.Button(d, text, w, 22) end
    local help = S.Text(d, S.FONT_SMALL, "LEFT")
    help:SetWordWrap(true)
    help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -32)
    help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -32)
    help:SetText(L["Paste an export string below (Ctrl+V). A safety copy is kept first (/fal restore safety)."])
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -56)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(460)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sf:SetScrollChild(eb)
    d.edit = eb
    local status = S.Text(d, S.FONT, "LEFT")
    status:SetWordWrap(true)
    status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
    status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
    d.status = status
    local merge, replace = button(L["Merge"], 110), button(L["Replace all records"], 150)
    replace:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
    merge:SetPoint("RIGHT", replace, "LEFT", -6, 0)
    d.merge, d.replace = merge, replace
    function d:Check()
      self.confirm = nil
      if self.replace.SetText then self.replace:SetText(L["Replace all records"]) end
      local text = self.edit:GetText() or ""
      if not text:find("%S") then self.status:SetText(""); self.merge:SetEnabled(false); self.replace:SetEnabled(false); return end
      local p, why = A.Export.Parse(text)
      if not p then self.status:SetText(S.Color(why, "red")); self.merge:SetEnabled(false); self.replace:SetEnabled(false); return end
      self.status:SetText(string.format(L["Valid string: %d records, made %s"], (p.counts or {}).total or 0, date("%Y-%m-%d %H:%M", p.t or 0)))
      self.merge:SetEnabled(true); self.replace:SetEnabled(true)
    end
    eb:SetScript("OnTextChanged", function() d:Check() end)
    local function run(mode)
      local res, why = A.Export.Import(d.edit:GetText() or "", mode)
      if not res then d.status:SetText(S.Color(tostring(why), "red")); return end
      local msg = A.Export.Describe(res)
      A.Print(L["import: %s"]:format(msg))
      d.edit:SetText("")
      d.status:SetText(msg)
    end
    merge:SetScript("OnClick", function() run("merge") end)
    replace:SetScript("OnClick", function()
      if not d.confirm then
        d.confirm = true
        if replace.SetText then replace:SetText(L["Click again to replace"]) end
        return
      end
      run("replace")
    end)
    dataFrame = d
  end
  dataFrame:Show()
  dataFrame:Check()
  dataFrame.edit:SetFocus()
end
