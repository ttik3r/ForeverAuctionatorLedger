-- Quiet chat: debug messages reach chat only while settings.debug is on; the migration sets that default once.
return function(A, eq, fresh, NOW)
  local printed = {}
  local realPrint = A.Print
  A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

  fresh()
  local s = A.DB.Get().settings
  eq(s.debug, false, "debug off by default")

  -- a fresh save logging in prints nothing
  printed = {}
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#printed, 0, "login on a fresh save prints nothing")

  -- a recorded sale and a recorded purchase are silent with debug off
  printed = {}
  A.Match.RecordSale({ itemName = "Linen Cloth", qty = 1, gross = 100, cut = 5, depositBack = 0, buyer = "X", t = NOW })
  eq(#printed, 0, "recorded sale prints nothing with debug off")
  A.Purchase.Record({ itemName = "Linen Cloth", qty = 1, price = 50, seller = "Y", t = NOW })
  eq(#printed, 0, "recorded purchase prints nothing with debug off")

  -- A.Debug is silent while debug is off, prints while it is on
  printed = {}
  A.Debug("hidden line")
  eq(#printed, 0, "A.Debug silent while debug is off")
  s.debug = true
  A.Debug("shown line")
  eq(printed[1], "shown line", "A.Debug prints while debug is on")
  s.debug = false

  -- U.DebugLog keeps every line for /ahl log, prints it only with debug on
  printed = {}
  A.Util.ResetDebugLog()
  A.Util.DebugLog("quiet-test-key", "a logged line")
  eq(#printed, 0, "DebugLog silent by default")
  eq(A.debugLog[#A.debugLog], "a logged line", "DebugLog still keeps the line")

  -- migration: a save without quietV1 gets debug off once; a later choice survives the next load
  local m = { debug = true }
  A.DB.MigrateSettings(m)
  eq(m.debug, false, "migration turns debug off")
  eq(m.quietV1, true, "migration marked done")
  m.debug = true
  A.DB.MigrateSettings(m)
  eq(m.debug, true, "a later debug choice survives the next load")

  A.Print = realPrint
end
