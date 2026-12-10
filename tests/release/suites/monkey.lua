-- monkey <seed> [steps=400 pro= data= skin=]: a restless player, at random but repeatable from the seed: clicks
-- whatever is on screen, picks menu entries, types awkward text, presses keys, scrolls, drags, resizes, opens and
-- closes the Auction House, changes skins and text size, lets time pass and days roll over, enters combat, types
-- slash commands. Each action is written as an ACT line, so a failing walk can be replayed and shortened.
return function(C)
  local Rng = dofile("tests/release/engine/rng.lua")
  local Actions = dofile("tests/release/engine/actions.lua")
  local seed = tonumber(C.name) or 1
  local rng = Rng.new(seed)
  local opts = {}
  for k, v in pairs(C.opts) do opts[k] = v end
  if not opts.pro then opts.pro = rng:float() < 0.5 and "1" or "0" end
  if not opts.seed then opts.seed = tostring(1 + seed % 7) end
  C.record("BOOT", "pro=" .. opts.pro .. " seed=" .. opts.seed)
  local P = C.boot(opts)
  local steps = tonumber(C.opts.steps) or 400
  for n = 1, steps do
    local d = Actions.pick(P, rng)
    C.record("ACT", n, Actions.encode(d))
    P.step("act " .. n)
    Actions.run(P, d)
  end
  C.finish(P)
end
