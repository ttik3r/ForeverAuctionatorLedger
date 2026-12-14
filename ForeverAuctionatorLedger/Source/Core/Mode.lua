-- Ledger mode (default) and Goblinomics mode: one account-wide switch, AHLEDGER_DB.settings.goblinomics.
-- This file is the only reader and writer of that setting. Goblinomics only adds pages, tabs, columns and
-- panes (see docs/plan-modes.md); the records and every Ledger-mode view are the same in both modes.
local A = AHLedger
local L = A.L
local Mode = {}
A.Mode = Mode

-- What Goblinomics mode adds: the one explanation every switch and help text shows.
Mode.ABOUT = L["Adds Plan, Sniper, Crafts, Disenchant, Vendor and Crates, and price advice on the Auction House panel."]

local subscribers = {}

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings
end

-- True in Goblinomics mode. A missing setting (fresh save, reset) reads as off.
function Mode.Pro()
  local s = settings()
  return s ~= nil and s.goblinomics == true
end

-- fn(pro) runs after every change, synchronously, in subscription order.
function Mode.Subscribe(fn) subscribers[#subscribers + 1] = fn end

local switchedByAH = false -- the Auction House switched to Goblinomics and nobody has switched since (see the end)

local function notify()
  local pro = Mode.Pro()
  for _, fn in ipairs(subscribers) do
    local ok, err = pcall(fn, pro)
    if not ok and A.UI and A.UI.LogOnce then A.UI.LogOnce("mode-sub", "a mode switch handler failed: " .. tostring(err)) end
  end
end

-- Tell the subscribers the mode may have changed without Mode.Set (a profile switch, Reset everything I made, a
-- restore or an import replaced the settings). All of those are the player's own doing, so the Auction House's switch
-- is forgotten: closing the Auction House no longer switches back.
function Mode.Notify()
  switchedByAH = false
  notify()
end

-- Switch the mode. Writes the setting and notifies. No A.Data.Changed(): no record changed, nothing recomputes.
-- Turning it on also sets settings.goblinHintSeen (Mode.Used), whichever switch did it.
function Mode.Set(on)
  local s = settings()
  if not s then return false end
  switchedByAH = false -- any switch but the Auction House's own is the player's: it stays when the AH closes
  s.goblinomics = on and true or false
  if on then s.goblinHintSeen = true end
  notify()
  return true
end

-- True once the player has used Goblinomics: it is on, it was turned on once (settings.goblinHintSeen, kept by Reset
-- settings), or a Goblinomics-only choice was left behind (a Goldmaking tool, a Goblinomics settings tab). The
-- window's first-run pointer at the logo shows only while this is false.
function Mode.Used()
  local s = settings()
  return s == nil or s.goblinomics == true or s.goblinHintSeen == true or s.goldTab ~= nil or s.settingsGoblinTab ~= nil
end

-- Printed by /fal goldmaking and /fal sniper while Goblinomics is off. Never turns it on.
function Mode.OffHint()
  return L["Goblinomics only: click the goblin to turn it on."]
end

-- settings.ahGoblinomics ("Goblinomics while the Auction House is open", off by default): opening the AH in Ledger
-- mode switches to Goblinomics; closing it switches back, but only if this setting made the switch and the player has
-- not switched since (a manual switch during the visit wins). Nothing is saved: a /reload during a visit forgets it.
local function ahSwitch()
  local s = settings()
  return s ~= nil and s.ahGoblinomics == true
end

A.Events.Register("AUCTION_HOUSE_SHOW", function()
  if not ahSwitch() or Mode.Pro() then return end
  Mode.Set(true)
  switchedByAH = true
end)

A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  if not switchedByAH then return end
  switchedByAH = false
  if Mode.Pro() then Mode.Set(false) end
end)
