-- Quiet chat: debug messages reach chat only while settings.debug is on; the migration sets that default once.
return function(A, eq, fresh, NOW)
  local printed = {}
  local realPrint = A.Print
  A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

  fresh()
  local s = A.DB.Get().settings
  eq(s.debug, false, "debug off by default")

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
