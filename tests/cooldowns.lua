-- Profession cooldowns (AHL-68): the pure record in Ledger/Cooldowns.lua, the login notice, and the
-- recipe read that feeds it. Loaded by tests/run.lua as dofile("tests/cooldowns.lua")(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local CD = A.Cooldowns

  -- Time left reads as the Details row does
  eq(CD.Left(0), "ready", "zero seconds reads as ready")
  eq(CD.Left(45), "45s", "under a minute shows seconds")
  eq(CD.Left(600), "10m", "under an hour shows minutes")
  eq(CD.Left(3600 * 3 + 720), "3h 12m", "hours with minutes")
  eq(CD.Left(86400 * 2 + 3600 * 5), "2d 5h", "days with hours")

  -- Record, List order, ready flag, Forget
  local d = {}
  CD.Record(d, "Ann-Realm", 4001, "Linen Cloth", 3600 * 3 + 720, NOW)
  CD.Record(d, "Bob-Realm", 4002, "Transmute: Earth", 60, NOW)
  CD.Record(d, "Ann-Realm", 4003, "Ready Item", 0, NOW)
  eq(d.cooldowns["Ann-Realm"][4003], nil, "zero remaining is not stored")
  local rows = CD.List(d, NOW)
  eq(#rows, 2, "two cooldowns listed across characters")
  eq(rows[1].char, "Bob-Realm", "soonest cooldown lists first")
  eq(rows[1].ready, false, "a cooldown with time left is not ready")
  local later = CD.List(d, NOW + 61)
  eq(later[1].ready, true, "the soonest cooldown is ready after its time")
  eq(later[2].ready, false, "the other character's cooldown is still running")
  local lines = CD.Lines(d, NOW)
  eq(lines[1], "Transmute: Earth - Bob-Realm - 1m", "row text: name - char - time left")
  eq(lines[2], "Linen Cloth - Ann-Realm - 3h 12m", "second row text")

  CD.Forget(d, "Bob-Realm", 4002)
  eq(#CD.List(d, NOW), 1, "Forget removes one cooldown")
  eq(d.cooldowns["Bob-Realm"], nil, "an emptied character is dropped")
  CD.Record(d, "Ann-Realm", 4001, "Linen Cloth", 0, NOW)
  eq(d.cooldowns["Ann-Realm"], nil, "recording zero clears the last cooldown")

  -- Login notice: one line for what is ready, once per load, respects the setting
  CD.shown = false
  local ld = { settings = {}, cooldowns = { ["Ann-Realm"] = { [5001] = { name = "Ready Recipe", readyAt = NOW - 5 } } } }
  eq(CD.Login(ld, NOW), "Profession cooldown ready: Ready Recipe (Ann-Realm).", "login names what is ready")
  eq(CD.Login(ld, NOW), nil, "the notice shows once per load")

  CD.shown = false
  ld.settings.cooldownNotice = false
  eq(CD.Login(ld, NOW), nil, "the setting off suppresses the notice")

  CD.shown = false
  ld.settings.cooldownNotice = nil
  ld.cooldowns["Ann-Realm"][5001].readyAt = NOW + 100
  eq(CD.Login(ld, NOW), nil, "nothing ready means no notice")
  CD.shown = false

  -- Recipe read: the client's remaining seconds are returned, not just a boolean
  local saved = C_TradeSkillUI
  C_TradeSkillUI = { GetRecipeCooldown = function() return 90, false, nil, 0 end }
  local on, left = A.Recipes.Cooldown(4001)
  eq(on, true, "a recipe with seconds left is on cooldown")
  eq(left, 90, "the seconds left are returned")
  C_TradeSkillUI = { GetRecipeCooldown = function() return nil, false, nil, 0 end }
  on, left = A.Recipes.Cooldown(4001)
  eq(left, 0, "no reported cooldown gives zero seconds")
  C_TradeSkillUI = saved
end
