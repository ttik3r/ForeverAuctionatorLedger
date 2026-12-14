-- A protected frame is never changed in combat (FAL-97). The client blocks showing, hiding, moving or resizing a protected
-- frame from an add-on in combat and answers with ADDON_ACTION_BLOCKED, which the chat shows as "Interface action failed
-- because of an AddOn". The Disenchant helper's button is a SecureActionButtonTemplate: it is protected, and so is every
-- frame above it (the window holds it). This file models that rule (the playground's frames only block SetAttribute)
-- and drives the two ways the add-on reaches that button with the lockdown on: a login in combat (the add-on starts
-- while the fight is on) and a skin change in combat (Settings, or EllesmereUI changing its looks).
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local say = print
dofile("playground/wow/load.lua")
local PG = PG
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1; say("FAIL: " .. msg) end end

-- Protected: a secure frame, or a frame with a protected descendant (hiding or moving it moves or hides that one).
local function protected(f, depth)
  if rawget(f, "_secure") then return true end
  if (depth or 0) > 12 then return false end
  for _, c in ipairs(rawget(f, "_children") or {}) do
    if protected(c, (depth or 0) + 1) then return true end
  end
  return false
end

local blocked = {} -- one line per blocked call: the method and the add-on lines that made it
local function where()
  local lines = {}
  for l in debug.traceback("", 3):gmatch("\n%s+([^\n]*)") do
    local file, line = l:match("(Source/[%w_/]+%.lua):(%d+)")
    if file then lines[#lines + 1] = file .. ":" .. line end
    if #lines >= 3 then break end
  end
  return table.concat(lines, " < ")
end
local function guard(class, method)
  local orig = rawget(class, method)
  if not orig then return end
  class[method] = function(self, ...)
    if InCombatLockdown() and rawget(self, "_children") and protected(self) then
      blocked[#blocked + 1] = method .. " at " .. where()
    end
    return orig(self, ...)
  end
end
for _, m in ipairs({ "SetPoint", "ClearAllPoints", "SetWidth", "SetHeight", "SetSize", "SetScale", "SetParent", "Show", "Hide", "SetShown" }) do
  guard(PG.classes.Region, m)
end
for _, m in ipairs({ "SetFrameStrata", "SetFrameLevel", "EnableMouse", "SetMovable", "Show", "Hide" }) do
  guard(PG.classes.Frame, m)
end
local function noBlocked(stage)
  check(#blocked == 0, stage .. ": " .. #blocked .. " protected call(s) in combat: " .. table.concat(blocked, "; "))
  blocked = {}
end
local function tick(n) for _ = 1, n * 4 do PG.tick(0.25) end end

-- ## A login in combat: the add-on loads, logs in and enters the world with the lockdown on
PG.inCombat = true
PG.boot({ seed = 1 })
local A = AHLedger
local UI = A.UI
noBlocked("login in combat")
check(UI.DisenchantButton() == nil, "the Disenchant button was built in combat")
tick(1)
noBlocked("login in combat, a second on")
for _, line in ipairs(PG.chat) do
  check(not line:lower():find("could not build"), "login in combat: " .. line)
end

-- the fight ends: the helper is built then, and works as ever
PG.inCombat = false
PG.fireEvent("PLAYER_REGEN_ENABLED")
tick(1)
local btn, win = UI.DisenchantButton(), UI.DisenchantFrame()
check(btn ~= nil and win ~= nil, "the Disenchant helper was not built when the fight ended")
check(btn and btn._secure == true, "the Disenchant button is not a secure button")
noBlocked("fight ends")

-- the model catches a real one: a resize of the secure button in combat
if btn then
  PG.inCombat = true
  btn:SetWidth(btn:GetWidth())
  check(#blocked == 1, "the model did not see a resize of the secure button in combat")
  blocked = {}
  PG.inCombat = false
end

-- ## A skin change in combat: the button's height follows the theme (Skin.lua), which the client blocks in a fight; the
-- look is applied when the fight ends
local S = UI.Skin
S.SetTheme("stone")
local from = btn and btn:GetHeight()
local heights, other = {}, nil
for _, name in ipairs({ "stone", "blizzard", "classicdark", "terminal" }) do
  S.SetTheme(name)
  heights[name] = S.theme.btnH
  if not other and heights[name] ~= heights.stone then other = name end
end
S.SetTheme("stone")
check(other ~= nil, "no theme has another button height than stone: the check below would prove nothing")
if btn and other then
  PG.inCombat = true
  S.SetTheme(other)
  S.ApplyTextSize(2)
  S.ApplyTextSize(0)
  tick(1)
  noBlocked("skin change in combat")
  PG.inCombat = false
  PG.fireEvent("PLAYER_REGEN_ENABLED")
  tick(1)
  noBlocked("fight ends after a skin change")
  check(btn:GetHeight() == S.theme.btnH, "the button's height did not follow the theme once the fight ended: " .. tostring(btn:GetHeight()) .. " want " .. tostring(S.theme.btnH))
  S.SetTheme("stone")
  check(btn:GetHeight() == from, "the button's height did not follow a skin change out of combat")
end

for _, e in ipairs(PG.errors) do check(false, "Lua error: " .. e.msg) end
if failures > 0 then os.exit(1) end
say("secure_combat: ok")
