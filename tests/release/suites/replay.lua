-- replay <file> [boot options]: does the actions in a file (one ACT descriptor per line, as a monkey wrote them) in a
-- new client. run.lua uses it to shorten a failing walk; it is also how to watch one again.
return function(C)
  local Actions = dofile("tests/release/engine/actions.lua")
  local f = io.open(C.name or "", "r")
  if not f then
    C.emit("engine", "fail", C.unit, "cannot read " .. tostring(C.name))
    return C.finish(nil)
  end
  local list = {}
  for line in f:lines() do
    local d = Actions.decode(line)
    if d then list[#list + 1] = d end
  end
  f:close()
  local P = C.boot(C.opts)
  local skipped = 0
  for n, d in ipairs(list) do
    P.step("act " .. n)
    if not Actions.run(P, d) then skipped = skipped + 1 end
  end
  C.record("STAT", "skipped", skipped)
  C.finish(P)
end
