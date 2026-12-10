-- journey <name> [phase=N]: one phase of a journey (the orchestrator runs each phase in a new process, on the data
-- the one before saved: a /reload between them).
return function(C)
  local Journeys = dofile("tests/release/engine/journeys.lua")
  local j = Journeys.get(C.name)
  if not j then
    C.emit("engine", "fail", C.unit, "no journey named " .. tostring(C.name))
    C.record("END")
    return
  end
  local phase = tonumber(C.opts.phase) or 1
  local spec = {}
  for k, v in pairs(j.boot) do spec[k] = v end
  for k, v in pairs(C.opts) do spec[k] = v end
  if type(spec.pro) == "boolean" then spec.pro = spec.pro and "1" or "0" end
  if phase > 1 then spec.data = nil end -- the next phase boots on the saved data (db=)
  local P = C.boot(spec)
  P.phase = phase
  P.step(#j.phases > 1 and ("phase " .. phase) or "run")
  local ok, err = xpcall(function() j.phases[phase](P) end, debug.traceback)
  if not ok then
    P.emit("journey-error", "fail", nil, "the journey stopped: " .. tostring(err):match("^[^\n]*"), err)
  end
  C.finish(P)
end
