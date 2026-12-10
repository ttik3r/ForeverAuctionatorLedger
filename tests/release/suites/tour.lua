-- tour <label> [data= seed= skin= size= text=]: every reachable screen once, with the full checks (layout scan, a
-- hover over each kind of control for its tooltip), then the slash commands and a scan. Run on other data (other
-- seeds, a fresh install, your saves) and in every client locale.
local SLASH = { "/fal", "/fal stats", "/fal market", "/fal activity", "/fal bags", "/fal settings", "/fal help",
  "/fal new", "/fal counts", "/fal prices", "/fal kept", "/fal group list", "/fal profile", "/fal other", "/fal log",
  "/fal cd", "/fal size", "/fal xyz", "/fal" }

return function(C)
  local States = dofile("tests/release/engine/states.lua")
  local Ids = dofile("tests/release/engine/ids.lua")
  local P = C.boot(C.opts)
  local A, PG = C.A, C.PG
  local states = States.list(A, PG)
  C.record("STAT", "states", #states)
  for _, s in ipairs(states) do
    P.step(s.id)
    if A.Mode.Pro() ~= s.pro then P.game("mode " .. (s.pro and "Goblinomics" or "Ledger"), A.Mode.Set, s.pro) end
    P.game("open " .. s.id, s.open, P)
    local roots = s.roots and s.roots() or P.roots()
    local r = {}
    for _, f in pairs(roots) do if f then r[#r + 1] = f end end
    P.look(s.id, r)
    -- one hover per kind of control: tooltips are checked for bad text and errors
    local seen, n = {}, 0
    for _, c in ipairs(Ids.controls(PG, r, { AuctionHouseFrame })) do
      local shape = Ids.shape(c.id)
      if not seen[shape] and n < 40 and c.f._scripts and c.f._scripts.OnEnter then
        seen[shape] = true; n = n + 1
        P.hover(c.f)
      end
    end
    P.unhover()
    if s.close then P.game("close " .. s.id, s.close, P) end
  end
  P.step("slash commands")
  A.Mode.Set(false)
  for _, line in ipairs(SLASH) do P.slash(line) end
  P.mode(true)
  for _, line in ipairs({ "/fal plan", "/fal sniper", "/fal goldmaking", "/fal pro off" }) do P.slash(line) end
  P.step("scan")
  P.scan()
  P.wait(2)
  P.look("after a scan")
  C.finish(P)
end
