-- The addon's Blizzard Options page (Game Menu > Options > AddOns): a small launcher. The real
-- settings live on the Settings page (UI/SettingsPage.lua).
local A = AHLedger
local UI = A.UI
local SE = A.Settings
local O = {}
A.Options = O

local NAME = "Forever Auctionator Ledger"

-- Strings the key binding screen reads (Bindings.xml).
BINDING_HEADER_AHLEDGER = NAME
BINDING_NAME_AHLEDGER_TOGGLE = "Open or close the ledger window"
BINDING_NAME_AHLEDGER_SNIPE_SCAN = "Goldmaking > Sniper: scan the next item"
BINDING_NAME_AHLEDGER_SNIPE_BUY = "Goldmaking > Sniper: buy next (press again to confirm)"

local function version()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local ok, v = pcall(function() return get and get(A.name, "Version") end)
  return ok and v or nil
end

local function bindingText(key)
  local ok, txt = pcall(GetBindingText, key)
  return (ok and txt and txt ~= "") and txt or key
end

local function redButton(parent, text, w)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not (ok and b) then b = CreateFrame("Button", nil, parent) end
  b:SetSize(w, 26)
  UI.Skin.ButtonText(b, GameFontNormal, text)
  return b
end

-- Fills the canvas `panel`. Safe to call once per panel.
function O.Build(panel)
  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText(NAME)
  local ver = version()
  if ver then
    local v = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    v:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    v:SetText("Version " .. ver)
  end

  local open = redButton(panel, "Open the window", 150)
  open:SetPoint("TOPLEFT", 16, -60)
  open:SetScript("OnClick", function()
    local w = UI.GetWindow()
    if w then w:Show() end
    if HideUIPanel and SettingsPanel then pcall(HideUIPanel, SettingsPanel) end
  end)
  local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisable")
  hint:SetPoint("LEFT", open, "RIGHT", 10, 0)
  hint:SetText("or type /ahl")

  local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  cb:SetSize(26, 26)
  cb:SetPoint("TOPLEFT", 12, -106)
  local cbl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  cbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cbl:SetText("Minimap button")
  cb:SetScript("OnClick", function(self)
    local s = UI.Settings()
    s.minimap = s.minimap or {}
    s.minimap.hide = not self:GetChecked()
    UI.UpdateMinimap()
  end)

  local gcb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  gcb:SetSize(26, 26)
  gcb:SetPoint("TOPLEFT", 12, -132)
  local gcl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  gcl:SetPoint("LEFT", gcb, "RIGHT", 4, 0)
  gcl:SetText("Goblinomics mode (Goldmaking page, Bags tab and price advice, Level up)")
  gcb:SetScript("OnClick", function(self) A.Mode.Set(self:GetChecked() and true or false) end)
  A.Mode.Subscribe(function(pro) gcb:SetChecked(pro) end)

  local kl = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  kl:SetPoint("TOPLEFT", 16, -176)
  kl:SetText("Key binding")
  local key = redButton(panel, "Not Bound", 170)
  key:SetPoint("LEFT", kl, "RIGHT", 16, 0)
  local clear = redButton(panel, "Clear", 70)
  clear:SetPoint("LEFT", key, "RIGHT", 8, 0)
  if clear:GetFontString() then clear:GetFontString():SetTextColor(0.62, 0.62, 0.62) end

  local capturing = false
  local function show()
    local keys = SE.BoundKeys()
    key:SetText(capturing and "Press a key..." or (keys[1] and bindingText(keys[1]) or "Not Bound"))
  end
  local function stop()
    capturing = false
    key:EnableKeyboard(false)
    show()
  end
  key:SetScript("OnClick", function()
    if capturing then return stop() end
    if InCombatLockdown and InCombatLockdown() then A.Print("key bindings cannot change in combat"); return end
    capturing = true
    key:EnableKeyboard(true)
    key:SetPropagateKeyboardInput(false)
    show()
  end)
  key:SetScript("OnKeyDown", function(self, k)
    if not capturing then UI.SetPropagate(self, true); return end
    UI.SetPropagate(self, false)
    if k == "ESCAPE" then return stop() end
    local str = SE.KeyString(k, IsShiftKeyDown(), IsControlKeyDown(), IsAltKeyDown())
    if not str then return end -- a modifier on its own: wait for the key
    local prev = GetBindingAction and GetBindingAction(str)
    local ok, why = SE.Bind(str)
    if not ok then A.Print(why)
    elseif prev and prev ~= "" and prev ~= SE.ACTION then A.Print(str .. " was bound to " .. prev .. ", now it opens the ledger") end
    stop()
  end)
  clear:SetScript("OnClick", function()
    local ok, why = SE.Unbind()
    if not ok then A.Print(why) end
    stop()
  end)
  panel:SetScript("OnHide", function() if capturing then stop() end end)
  A.Events.Register("PLAYER_REGEN_DISABLED", function() if capturing then stop() end end) -- no key capture in combat

  panel:SetScript("OnShow", function()
    cb:SetChecked(not (UI.Settings().minimap and UI.Settings().minimap.hide))
    gcb:SetChecked(A.Mode.Pro())
    show()
  end)
  cb:SetChecked(not (UI.Settings().minimap and UI.Settings().minimap.hide))
  gcb:SetChecked(A.Mode.Pro())
  show()
  O.keyButton, O.clearButton, O.openButton, O.minimapCheck, O.modeCheck = key, clear, open, cb, gcb
end

function O.Register()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  local ok, err = pcall(function()
    local panel = CreateFrame("Frame")
    panel.name = NAME
    -- Built up front: no reliance on the Settings window calling Show() on canvas frames.
    -- A parentless, sizeless frame draws nothing until the Settings window adopts it.
    local okb, e = pcall(O.Build, panel)
    if not okb then UI.LogOnce("options", "options page failed: " .. tostring(e)) end
    local cat = Settings.RegisterCanvasLayoutCategory(panel, NAME)
    Settings.RegisterAddOnCategory(cat)
    O.panel, O.category = panel, cat
    O.categoryID = (cat.GetID and cat:GetID()) or cat.ID
  end)
  if not ok then UI.LogOnce("options-reg", "could not register the settings page: " .. tostring(err)) end
end

-- The Blizzard Options page (/ahl config).
function O.Open()
  if Settings and Settings.OpenToCategory and O.categoryID then
    local ok = pcall(Settings.OpenToCategory, O.categoryID)
    if ok then return end
  end
  A.Print("options page not available")
end

A.OnReady(O.Register)
