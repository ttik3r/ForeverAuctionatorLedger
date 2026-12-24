-- Namespace and a tiny event dispatcher shared by all modules.
AGB = AGB or {}
local A = AGB

-- The folder name, passed by the client as the first file vararg.
A.name = (...) or "AuctionatorGoblin"

-- Where a player asks, reports and chats; the Settings About section and the /agb bug dialog show them to copy.
A.LINKS = {
  discord = "discord.gg/ah7rYrht85",
  issues = "github.com/ttik3r/AuctionatorGoblin/issues",
}

-- The Version field of an addon's .toc (this addon by default), or nil when the client has no metadata API or the
-- field is empty. Either API may be missing on a client, so each is tried, guarded.
function A.Version(name)
  name = name or A.name
  for _, fn in ipairs({ C_AddOns and C_AddOns.GetAddOnMetadata or false, GetAddOnMetadata or false }) do
    if type(fn) == "function" then
      local ok, v = pcall(fn, name, "Version")
      if ok and type(v) == "string" and v ~= "" then return v end
    end
  end
end

A.Events = {}

local handlers = {}
local frame

-- Errors the dispatch and installer pcalls and the recorder loops caught (newest last, capped at 20):
-- {t, event, msg}, read by /agb bug. A.LogError(where, err) adds one.
A.ErrorLog = {}
local function recordError(event, err)
  local log = A.ErrorLog
  log[#log + 1] = { t = time and time() or 0, event = event, msg = tostring(err) }
  if #log > 20 then table.remove(log, 1) end
end
A.LogError = recordError
local function run(list, event, ...)
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, event, ...)
    if not ok then
      recordError(event, err)
      A.Debug("error (" .. event .. "): " .. tostring(err))
    end
  end
end
local function dispatch(_, event, ...) run(handlers[event], event, ...) end

-- Register fn(event, ...) for a game event. Unknown events are ignored (pcall).
function A.Events.Register(event, fn)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], fn)
  if frame then pcall(frame.RegisterEvent, frame, event) end
end

-- Take fn off an event; the last one off unregisters the event. A new list, so a dispatch running it goes on.
function A.Events.Unregister(event, fn)
  local list, kept = handlers[event], {}
  if not list then return end
  for _, f in ipairs(list) do if f ~= fn then kept[#kept + 1] = f end end
  handlers[event] = kept[1] and kept or nil
  if not kept[1] and frame then pcall(frame.UnregisterEvent, frame, event) end
end

if CreateFrame then
  frame = CreateFrame("Frame")
  frame:SetScript("OnEvent", dispatch)
end

-- Register fn(event, unit, ...) for a unit event of one unit only: a frame of that unit's own registers it with
-- RegisterUnitEvent, so the client never calls us for the other units' events (every cast around you in a raid).
local unitHandlers = {} -- [unit][event] = { fn }
local unitFrames = {}
function A.Events.RegisterUnit(event, unit, fn)
  local byEvent = unitHandlers[unit]
  if not byEvent then
    byEvent = {}
    unitHandlers[unit] = byEvent
    if CreateFrame then
      unitFrames[unit] = CreateFrame("Frame")
      unitFrames[unit]:SetScript("OnEvent", function(_, ev, ...) run(byEvent[ev], ev, ...) end)
    end
  end
  byEvent[event] = byEvent[event] or {}
  table.insert(byEvent[event], fn)
  local uf = unitFrames[unit]
  if uf then pcall(uf.RegisterUnitEvent, uf, event, unit) end
end

-- Test hook: feed an event without a frame (a unit event reaches the RegisterUnit handlers of its unit).
A.Events.Dispatch = function(event, ...)
  dispatch(nil, event, ...)
  local byEvent = unitHandlers[(...)]
  if byEvent then run(byEvent[event], event, ...) end
end

function A.Print(...)
  print("|cff66ccffAGB:|r", ...)
end

-- Chat output only while settings.debug is on (Settings > Your data > Debug messages, or /agb debug on).
function A.Debug(...)
  if A.DB and A.DB.ready and A.DB.Get().settings.debug then A.Print(...) end
end

-- Modules add Install functions here; run once the DB is ready.
A.installers = {}
function A.OnReady(fn) table.insert(A.installers, fn) end

A.Events.Register("ADDON_LOADED", function(_, addon)
  if addon ~= A.name then return end
  A.Rename.Saves() -- the saves written under the old names move first (Core/Rename.lua)
  A.DB.Init()
  for _, fn in ipairs(A.installers) do
    local ok, err = pcall(fn)
    if not ok then
      recordError("install", err)
      print("|cffff5555AGB install error:|r " .. tostring(err))
    end
  end
end)
