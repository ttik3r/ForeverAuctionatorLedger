-- Fade while moving (FAL-296): our top-level windows (the main window, the Auction House side panel) drop to
-- settings.fadeMovingPct percent opacity while the character moves and come back when it stops. Off by default
-- (settings.fadeMoving). It reads no keys and acts on nothing but our own frames' alpha.
--
-- The check runs from one OnUpdate on a private frame, only while the setting is on and a watched window shows:
-- Update() sets the script on then and clears it otherwise, so a hidden window costs no OnUpdate work. Each frame
-- remembers the alpha it had when the fade began and gets that one back.
--
-- API
--   Watch(frame)   a window to fade; hooks its OnShow / OnHide to Update.
--   Update()       re-reads the setting and the shown windows: starts or stops the check, restores when off.
--   Enabled(s) / Pct(s)   the settings with defaults (s = db.settings): off; PCT_DEFAULT.
--   Faded()        true while the windows are faded.
local A = AHLedger
local UI = A.UI
local W = {}
UI.WindowFade = W

W.PCT_DEFAULT = 40
W.PCT_MIN, W.PCT_MAX = 10, 100
W.PCT_CHOICES = { 10, 20, 30, 40, 50, 60, 70, 80, 90, 100 }
W.INTERVAL = 0.2 -- seconds between two checks

local watched = {}   -- frames
local saved = {}     -- frame -> alpha before the fade
local faded = false
local driver, since = nil, 0

function W.Enabled(s) return s ~= nil and s.fadeMoving == true end

function W.Pct(s)
  local v = s and s.fadeMovingPct
  if type(v) ~= "number" or v ~= v or v < W.PCT_MIN or v > W.PCT_MAX then return W.PCT_DEFAULT end
  return math.floor(v)
end

function W.Faded() return faded end

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or nil
end

local function moving()
  return type(GetUnitSpeed) == "function" and (GetUnitSpeed("player") or 0) > 0
end

local function setFaded(on)
  if on == faded then return end
  faded = on
  for _, f in ipairs(watched) do
    if on then
      saved[f] = f:GetAlpha()
      f:SetAlpha(W.Pct(settings()) / 100)
    elseif saved[f] then
      f:SetAlpha(saved[f]); saved[f] = nil
    end
  end
end

local function anyShown()
  for _, f in ipairs(watched) do if f:IsShown() then return true end end
  return false
end

-- W.Update is declared below; the tick calls it when the setting went off without the Settings page
-- (a reset, a profile switch, a restore), so the windows come back and the script stops.
local function onUpdate(_, elapsed)
  since = since + (elapsed or 0)
  if since < W.INTERVAL then return end
  since = 0
  if not W.Enabled(settings()) then return W.Update() end
  setFaded(moving())
end

function W.Update()
  local run = W.Enabled(settings()) and anyShown()
  if run then
    if not driver then driver = CreateFrame("Frame") end
    if not driver:GetScript("OnUpdate") then since = W.INTERVAL; driver:SetScript("OnUpdate", onUpdate) end
    if faded then
      for _, f in ipairs(watched) do if f:IsShown() then f:SetAlpha(W.Pct(settings()) / 100) end end
    end
  else
    if driver then driver:SetScript("OnUpdate", nil) end
    setFaded(false)
  end
end

function W.Watch(f)
  for _, w in ipairs(watched) do if w == f then return end end
  watched[#watched + 1] = f
  if faded then saved[f] = f:GetAlpha(); f:SetAlpha(W.Pct(settings()) / 100) end
  f:HookScript("OnShow", W.Update)
  f:HookScript("OnHide", W.Update)
  W.Update()
end
