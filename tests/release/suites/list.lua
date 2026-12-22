-- list: the journeys (ITEM journey <name> <phases> <covers> <features> <file> <title> <tz>) and the reachable states
-- (ITEM state <id>), for the orchestrator to plan the run.
return function(C)
  local Journeys = dofile("tests/release/engine/journeys.lua")
  local list, errors = Journeys.all()
  for _, e in ipairs(errors) do C.emit("journey-file", "fail", e[1], e[2]) end
  for _, j in ipairs(list) do
    C.record("ITEM", "journey", j.name, #j.phases, table.concat(j.covers, ","), table.concat(j.features, "|"), j.file,
      j.title or "", j.boot.tz or "")
  end
  local P = C.boot({})
  local States = dofile("tests/release/engine/states.lua")
  for _, s in ipairs(States.list(C.A, C.PG)) do C.record("ITEM", "state", s.id) end
  C.finish(P)
end
