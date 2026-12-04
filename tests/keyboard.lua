-- Keyboard capture (UI.SetKeyboard / UI.SetPropagate in UI/Common.lua). Loaded by tests/run.lua.
-- The stub frame behaves like the client: SetPropagateKeyboardInput does nothing in combat, and a keyboard frame
-- that does not propagate takes every key.
return function(A, eq)
  local UI, combat, orig = A.UI, false, InCombatLockdown
  InCombatLockdown = function() return combat end
  local function frame()
    local f = { propagate = false, keyboard = false, calls = 0 }
    function f:SetPropagateKeyboardInput(v) self.calls = self.calls + 1; if not combat then self.propagate = v end end
    function f:EnableKeyboard(v) self.keyboard = v and true or false end
    function f:EatsKeys() return self.keyboard and not self.propagate end
    return f
  end

  -- on out of combat: keys propagate
  local f = frame()
  UI.SetKeyboard(f, true)
  eq(f.keyboard and f.propagate, true, "keyboard on out of combat propagates")

  -- wanted while in combat (frame built or selection made at login in combat): no capture, no blocked call
  local g = frame()
  combat = true
  UI.SetKeyboard(g, true)
  eq(g.keyboard, false, "no keyboard in combat")
  eq(g.calls, 0, "no protected call in combat")
  eq(g:EatsKeys(), false, "frame built in combat eats no key")
  eq(UI.SetPropagate(g, false), false, "SetPropagate refused in combat")
  eq(g.calls, 0, "SetPropagate makes no call in combat")

  -- combat starts with a frame that is on (and may be mid-handled-key with propagation off)
  combat = false
  UI.SetKeyboard(f, true)
  f.propagate = false
  combat = true
  A.Events.Dispatch("PLAYER_REGEN_DISABLED")
  eq(f:EatsKeys(), false, "combat start releases the keyboard")

  -- combat ends: frames that want keys get them back, with propagation on; the others stay off
  combat = false
  A.Events.Dispatch("PLAYER_REGEN_ENABLED")
  eq(f.keyboard and f.propagate, true, "combat end restores keyboard with propagation")
  eq(g.keyboard and g.propagate, true, "frame wanted in combat gets keys after it")
  UI.SetKeyboard(g, false)
  A.Events.Dispatch("PLAYER_REGEN_ENABLED")
  eq(g.keyboard, false, "frame that stopped wanting keys stays off")

  -- out of combat a handler may stop propagation for the key it uses
  eq(UI.SetPropagate(f, false), true, "SetPropagate works out of combat")
  eq(f.propagate, false, "propagation set")
  InCombatLockdown = orig
end
