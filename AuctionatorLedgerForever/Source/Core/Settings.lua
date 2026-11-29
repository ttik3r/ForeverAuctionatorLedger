-- Settings logic shared by the docked settings panel and the Blizzard Options page: UI scale and
-- text size choices, section state, reset to defaults, key-binding strings and the confirm popups.
-- Pure data and helpers; the UI lives in UI/SettingsPanel.lua and UI/Options.lua.
local A = AHLedger
local SE = {}
A.Settings = SE

SE.ACTION = "AHLEDGER_TOGGLE" -- the binding in Bindings.xml

-- Window and AH tab scale choices (1 = 100%).
SE.SCALES = { 0.8, 0.9, 1.0, 1.1, 1.2 }

-- Text size: a point offset added to every addon font (UI/Skin.lua S.ApplyTextSize).
SE.TEXT_SIZES = {
  { key = "smaller", label = "Smaller", offset = -2 },
  { key = "small", label = "Small", offset = -1 },
  { key = "normal", label = "Normal", offset = 0 },
  { key = "large", label = "Large", offset = 2 },
}
SE.DEFAULT_TEXT_SIZE = "normal"

-- Collapsible sections of the settings panel, in order. Display starts open.
SE.SECTIONS = {
  { key = "display", label = "Display" },
  { key = "general", label = "General" },
  { key = "tooltips", label = "Tooltips" },
  { key = "recorder", label = "Price recorder" },
  { key = "characters", label = "Characters" },
  { key = "data", label = "Data" },
}
local DEFAULT_OPEN = { display = true }

-- Panel state that survives "Reset to defaults".
local KEEP = { settingsOpen = true, settingsSections = true }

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

function SE.SectionOpen(s, key)
  local v = s.settingsSections and s.settingsSections[key]
  if v == nil then return DEFAULT_OPEN[key] and true or false end
  return v and true or false
end

function SE.SetSectionOpen(s, key, open)
  s.settingsSections = s.settingsSections or {}
  s.settingsSections[key] = open and true or false
end

-- Back to defaults, in place (other code holds the table): every setting except the panel state is
-- cleared, then the migration refills what must always exist. Records and price candles live
-- outside settings and are untouched; watchlist pins and ignored characters are settings and reset.
function SE.Reset(s)
  local drop = {}
  for k in pairs(s) do if not KEEP[k] then drop[#drop + 1] = k end end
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
  StaticPopupDialogs["AHLEDGER_RELOAD_SKIN"] = {
    text = "Reload the UI now to apply the new skin?",
    button1 = "Reload",
    button2 = "Later",
    OnAccept = function()
      if C_UI and C_UI.Reload then C_UI.Reload() elseif ReloadUI then ReloadUI() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  StaticPopupDialogs["AHLEDGER_ERASE_ALL"] = {
    text = "Erase ALL Auctionator Ledger Forever records (postings, sales, purchases, failures)? Settings and price history are kept. This cannot be undone.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function() A.DB.EraseRecords(); A.Print("all records erased") end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  StaticPopupDialogs["AHLEDGER_RESET_DEFAULTS"] = {
    text = "Reset all Auctionator Ledger Forever settings to their defaults? Records and price history are kept. Watchlist pins and ignored characters are reset too.",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function()
      SE.Reset(A.DB.Get().settings)
      if A.UI and A.UI.ApplyAll then A.UI.ApplyAll() end
      A.Data.Changed()
      A.Print("settings reset to defaults")
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end
