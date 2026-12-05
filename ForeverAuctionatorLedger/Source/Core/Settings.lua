-- Settings logic shared by the docked settings panel and the Blizzard Options page: UI scale and
-- text size choices, section state, reset to defaults, key-binding strings and the confirm popups.
-- Pure data and helpers; the UI lives in UI/SettingsPage.lua and UI/Options.lua.
local A = AHLedger
local SE = {}
A.Settings = SE

SE.ACTION = "AHLEDGER_TOGGLE" -- the binding in Bindings.xml

-- Window and Auction House panel scale choices (1 = 100%).
SE.SCALES = { 0.8, 0.9, 1.0, 1.1, 1.2 }

-- Text size: a point offset added to every addon font (UI/Skin.lua S.ApplyTextSize).
SE.TEXT_SIZES = {
  { key = "smaller", label = "Smaller", offset = -2 },
  { key = "small", label = "Small", offset = -1 },
  { key = "normal", label = "Normal", offset = 0 },
  { key = "large", label = "Large", offset = 2 },
}
SE.DEFAULT_TEXT_SIZE = "normal"

-- Sections of the Settings page, in list order: icon file and the one-line description under the title.
SE.SECTIONS = {
  { key = "display", label = "Display", icon = "Interface\\Icons\\INV_Misc_Eye_01",
    desc = "Skin, window scale and text size." },
  { key = "general", label = "General", icon = "Interface\\Icons\\INV_Misc_Gear_01",
    desc = "What opens first, the time range, gold goal and how gold is counted." },
  { key = "profiles", label = "Profiles", icon = "Interface\\Icons\\INV_Misc_GroupLooking",
    desc = "Named sets of settings. Records and prices are shared." },
  { key = "modules", label = "Modules", icon = "Interface\\Icons\\INV_Misc_Rune_01",
    desc = "Turn pages, Goblinomics tools and the add-ons around the game on or off." },
  { key = "alerts", label = "Alerts", icon = "Interface\\Icons\\INV_Misc_Bell_01",
    desc = "Mail expiry days, the summary after collecting mail, price check notices and debug messages in chat." },
  { key = "mail", label = "Mail helper", icon = "Interface\\Icons\\INV_Letter_15",
    desc = "The panel beside Send Mail: which category goes to which alt." },
  { key = "goblinomics", label = "Goblinomics", icon = "Interface\\Icons\\INV_Misc_Coin_02", pro = true,
    desc = "Sniper, Crafts, vendor deal and posting settings." },
  { key = "tooltips", label = "Tooltips", icon = "Interface\\Icons\\INV_Misc_Note_01",
    desc = "The Ledger block on item tooltips: when it shows and which lines it has. Hide the vendor sell price." },
  { key = "recorder", label = "Price recorder", icon = "Interface\\Icons\\INV_Misc_Book_09",
    desc = "Price history kept after each Auctionator scan." },
  { key = "characters", label = "Characters", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
    desc = "Characters left out of totals, lists and tooltips." },
  { key = "tags", label = "Tags", icon = "Interface\\Icons\\INV_Misc_Note_05",
    desc = "Names for sets of items. Filter the pages by tag and see totals per tag on Stats." },
  { key = "data", label = "Data", icon = "Interface\\Icons\\INV_Misc_Bag_08",
    desc = "Import, export and erase your records." },
  { key = "integrations", label = "Integrations", icon = "Interface\\Icons\\INV_Misc_Wrench_01",
    desc = "The addons the Ledger works with: what is loaded, what it uses and the imports." },
}
SE.DEFAULT_SECTION = "display"

-- Sub-tabs of the Goblinomics section, in order; the chosen one is settings.settingsGoblinTab.
SE.GOBLIN_TABS = {
  { key = "sniper", label = "Sniper" },
  { key = "picks", label = "Recommended" },
  { key = "crafts", label = "Crafts" },
  { key = "vendor", label = "Vendor & Selling" },
}
SE.DEFAULT_GOBLIN_TAB = "sniper"

function SE.GoblinTab(key)
  for _, t in ipairs(SE.GOBLIN_TABS) do if t.key == key then return key end end
  return SE.DEFAULT_GOBLIN_TAB
end

-- Sections shown in the list now: the Goblinomics one only while that mode is on.
function SE.VisibleSections()
  local pro = A.Mode and A.Mode.Pro()
  local list = {}
  for _, d in ipairs(SE.SECTIONS) do
    if pro or not d.pro then list[#list + 1] = d end
  end
  return list
end

-- Install state of an addon by folder name, guarded for clients with either addon API.
-- Returns "loaded" | "installed" | "missing", and the Version field when loaded.
function SE.AddonStatus(name, loadedExtra)
  local loaded = false
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, v = pcall(C_AddOns.IsAddOnLoaded, name)
    loaded = ok and v and true or false
  end
  if not loaded and IsAddOnLoaded then
    local ok, v = pcall(IsAddOnLoaded, name)
    loaded = ok and v and true or false
  end
  if not loaded and loadedExtra then
    local ok, v = pcall(loadedExtra)
    loaded = ok and v and true or false
  end
  if loaded then
    local version
    for _, fn in ipairs({ C_AddOns and C_AddOns.GetAddOnMetadata, GetAddOnMetadata }) do
      if not version then
        local ok, v = pcall(fn, name, "Version")
        if ok and type(v) == "string" and v ~= "" then version = v end
      end
    end
    return "loaded", version
  end
  for _, fn in ipairs({ C_AddOns and C_AddOns.GetAddOnInfo, GetAddOnInfo }) do
    local ok, n, _, _, _, reason = pcall(fn, name)
    if ok and n and reason ~= "MISSING" then return "installed" end
  end
  return "missing"
end

-- Valid, shown section key for a stored value. A mode-only section that is hidden falls back to General.
function SE.SectionKey(key)
  for _, d in ipairs(SE.VisibleSections()) do if d.key == key then return key end end
  for _, d in ipairs(SE.SECTIONS) do if d.key == key then return "general" end end
  return SE.DEFAULT_SECTION
end

-- Page state that survives "Reset to defaults" and a profile switch, and the first-run pointer's flag (Mode.Used).
SE.KEEP = { settingsSection = true, settingsGoblinTab = true, goblinHintSeen = true }

-- Settings that govern data every profile shares: how long price candles stay daily and weekly, and when records
-- are archived. Login prunes the shared tables with the active values, so a profile switch carries them over
-- unchanged (a smaller value in one profile would delete history for all). Reset to defaults still clears them.
SE.SHARED = { candleDays = true, candleWeeks = true, archiveMonths = true }

-- Keys a profile does not own: the page memory and the shared data settings.
function SE.AccountWide(k) return SE.KEEP[k] or SE.SHARED[k] or false end

function SE.Scale(s)
  local v = tonumber(s and s.scale)
  if not v then return 1 end
  local best = 1
  for _, c in ipairs(SE.SCALES) do
    if math.abs(c - v) < math.abs(best - v) then best = c end
  end
  return best
end

function SE.SetScale(s, v)
  s.scale = (v and v ~= 1) and v or nil
end

function SE.TextSize(s)
  local key = s and s.textSize
  for _, t in ipairs(SE.TEXT_SIZES) do if t.key == key then return t end end
  for _, t in ipairs(SE.TEXT_SIZES) do if t.key == SE.DEFAULT_TEXT_SIZE then return t end end
end

function SE.TextOffset(s) return SE.TextSize(s).offset end

function SE.SetTextSize(s, key)
  s.textSize = (key and key ~= SE.DEFAULT_TEXT_SIZE) and key or nil
end

-- Back to defaults, in place (other code holds the table): every setting except the panel state is
-- cleared, then the migration refills what must always exist. Records and price candles live
-- outside settings and are untouched; watchlist pins and ignored characters are settings and reset.
function SE.Reset(s)
  local drop = {}
  for k in pairs(s) do if not SE.KEEP[k] then drop[#drop + 1] = k end end
  for _, k in ipairs(drop) do s[k] = nil end
  A.DB.MigrateSettings(s)
  return s
end

-- ## Key bindings

local MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
  LMETA = true, RMETA = true, SHIFT = true, CTRL = true, ALT = true }

-- Binding string for a key press, in the client's order (ALT-CTRL-SHIFT-KEY). nil for a bare
-- modifier (keep waiting for the real key).
function SE.KeyString(key, shift, ctrl, alt)
  if not key or key == "" then return nil end
  key = key:upper()
  if MODIFIERS[key] then return nil end
  return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. key
end

-- Keys currently bound to the toggle action (array of binding strings).
function SE.BoundKeys()
  local out = {}
  if not GetBindingKey then return out end
  local keys = { GetBindingKey(SE.ACTION) }
  for _, k in ipairs(keys) do out[#out + 1] = k end
  return out
end

-- Bind key to the action, replacing the keys it had. Returns ok, message.
function SE.Bind(key)
  if InCombatLockdown and InCombatLockdown() then return false, "key bindings cannot change in combat" end
  if not (SetBinding and SaveBindings and GetCurrentBindingSet) then return false, "key bindings not available" end
  for _, k in ipairs(SE.BoundKeys()) do SetBinding(k) end
  local ok = SetBinding(key, SE.ACTION)
  SaveBindings(GetCurrentBindingSet())
  if ok == false then return false, "could not bind " .. key end
  return true
end

-- Unbind every key of the action. Returns ok, message.
function SE.Unbind()
  if InCombatLockdown and InCombatLockdown() then return false, "key bindings cannot change in combat" end
  if not (SetBinding and SaveBindings and GetCurrentBindingSet) then return false, "key bindings not available" end
  for _, k in ipairs(SE.BoundKeys()) do SetBinding(k) end
  SaveBindings(GetCurrentBindingSet())
  return true
end

-- ## Popups

if StaticPopupDialogs then
  StaticPopupDialogs["AHLEDGER_ERASE_ALL"] = {
    text = "Erase ALL Forever Auctionator Ledger records (postings, sales, purchases, failures)? Settings and price history are kept. This cannot be undone.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function() A.DB.EraseRecords(); A.Print("all records erased") end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Manual cost basis of one item; data = { itemID, name }. Empty text clears the override.
  StaticPopupDialogs["AHLEDGER_SET_COST"] = {
    text = "Cost per unit of %s (for example 12g 5s, or 12.5 for gold). Leave empty to use your purchases.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      if type(data) ~= "table" then return end
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local text = box and box:GetText() or ""
      local value = A.Cost.ParseMoney(text)
      if text:match("%S") and not value then A.Print("not an amount: " .. text); return end
      A.Cost.SetOverride(A.DB.Get(), data, value)
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Gold goal line of the Ledger page (Since last login panel). Empty text or "clear" removes it.
  StaticPopupDialogs["AHLEDGER_SET_GOAL"] = {
    text = "Gold goal (for example 500000 for 500,000 gold, or 12g 5s). Leave empty to clear it.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self)
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local text = box and box:GetText() or ""
      local v = text:match("%S") and A.DeskData.ParseGoal(text) or false
      if v == nil then A.Print("not an amount: " .. text); return end
      A.DeskData.SetGoal(A.DB.Get().settings, v or nil)
      A.Data.Changed()
      if A.UI and A.UI.RebuildSettings then A.UI.RebuildSettings() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- New tag; data = { itemID, name } of an item to put in it (optional).
  StaticPopupDialogs["AHLEDGER_NEW_TAG"] = {
    text = "Name of the new tag (for example Herbs or Flips):",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local name, why = A.Tags.Create(A.DB.Get(), box and box:GetText() or "")
      if not name then A.Print(why); return end
      if type(data) == "table" then A.Tags.Set(A.DB.Get(), name, data, true) end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Rename a tag; data = the old name.
  StaticPopupDialogs["AHLEDGER_RENAME_TAG"] = {
    text = "New name for the tag %s:",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
      local new, why = A.Tags.Rename(A.DB.Get(), data, box and box:GetText() or "")
      if not new then A.Print(why); return end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Delete a tag (the items stay); data = the tag name.
  StaticPopupDialogs["AHLEDGER_DELETE_TAG"] = {
    text = "Delete the tag %s? The items and their records stay.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data)
      A.Tags.Delete(A.DB.Get(), data)
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  StaticPopupDialogs["AHLEDGER_RESET_DEFAULTS"] = {
    text = "Reset the settings of the profile %s to their defaults? Records and price history are kept. Watchlist pins and ignored characters are reset too.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function()
      SE.Reset(A.DB.Get().settings)
      if A.UI and A.UI.ApplyAll then A.UI.ApplyAll() end
      A.Data.Changed()
      A.Print("settings reset to defaults")
      A.Profiles.CheckSetup()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Profiles (Core/Profiles.lua). New: data = "blank" | "copy"; the new profile becomes the active one.
  local function boxText(self)
    local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
    return box and box:GetText() or ""
  end
  StaticPopupDialogs["AHLEDGER_NEW_PROFILE"] = {
    text = "Name of the new profile:",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local ok, res = A.Profiles.Create(boxText(self), data == "copy" and "copy" or "blank")
      if not ok then A.Print(res); return end
      if A.UI and A.UI.SwitchProfile then A.UI.SwitchProfile(res) else A.Profiles.Switch(res) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- data = the old name.
  StaticPopupDialogs["AHLEDGER_RENAME_PROFILE"] = {
    text = "New name for the profile %s:",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    OnAccept = function(self, data)
      local ok, why = A.Profiles.Rename(data, boxText(self))
      if not ok then A.Print(why); return end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- data = the profile name.
  StaticPopupDialogs["AHLEDGER_DELETE_PROFILE"] = {
    text = "Delete the profile %s? Its settings are lost. Records and prices stay.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data)
      local ok, why = A.Profiles.Delete(data)
      if not ok then A.Print(why); return end
      A.Data.Changed()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end
