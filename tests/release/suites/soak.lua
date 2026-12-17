-- soak [cycles=8]: a long session. Each cycle visits every page in both modes, opens and closes settings, help, an
-- item peek and the Auction House, and lets ten minutes pass. After a warm-up of two cycles, what keeps growing from one
-- cycle to the next is a leak a long play session would feel: frames made, timers left running, event handlers
-- registered, Lua memory after a full collection.
return function(C)
  local States = dofile("tests/release/engine/states.lua")
  local P = C.boot(C.opts)
  local A, PG = C.A, C.PG
  local cycles = tonumber(C.opts.cycles) or 8
  local pick = {}
  for _, s in ipairs(States.list(A, PG)) do
    local tail = s.id:match("^%a+/(.*)$")
    if not tail:find("/") or tail == "bags/peek" or tail == "settings/everyday" or tail == "help/start"
      or tail == "ah/panel" or tail == "market/item" or tail == "activity/other" then
      pick[#pick + 1] = s
    end
  end

  local function handlers()
    local n = 0
    for _, list in pairs(PG.evFrames or {}) do
      if type(list) == "table" then for _ in pairs(list) do n = n + 1 end end
    end
    return n
  end
  local function measure()
    collectgarbage("collect"); collectgarbage("collect")
    return { frames = PG.seq, timers = #PG.timers, handlers = handlers(), kb = collectgarbage("count") }
  end

  local rows = {}
  for cycle = 1, cycles do
    P.step("cycle " .. cycle)
    for _, s in ipairs(pick) do
      if A.Mode.Pro() ~= s.pro then A.Mode.Set(s.pro) end
      P.game("open " .. s.id, s.open, P)
      if s.close then P.game("close " .. s.id, s.close, P) end
    end
    P.wait(600)
    local m = measure()
    rows[cycle] = m
    C.record("STAT", "cycle" .. cycle, string.format("frames=%d timers=%d handlers=%d kb=%.0f", m.frames, m.timers, m.handlers, m.kb))
  end
  if cycles >= 4 then
    local first, last = rows[2], rows[cycles]
    local n = cycles - 2
    local per = {
      frames = (last.frames - first.frames) / n,
      timers = (last.timers - first.timers) / n,
      handlers = (last.handlers - first.handlers) / n,
      kb = (last.kb - first.kb) / n,
    }
    C.record("STAT", "growth_per_cycle", string.format("frames=%.1f timers=%.1f handlers=%.1f kb=%.0f", per.frames, per.timers, per.handlers, per.kb))
    local where = C.unit .. " > after " .. cycles .. " cycles"
    if per.frames > 2 then C.emit("leak", "fail", where, string.format("%.1f new frames every cycle over the same screens", per.frames)) end
    if per.timers > 0.5 then C.emit("leak", "fail", where, string.format("%.1f more timers running after every cycle", per.timers)) end
    if per.handlers > 0.5 then C.emit("leak", "fail", where, string.format("%.1f more event handlers after every cycle", per.handlers)) end
    if per.kb > 256 then C.emit("leak", "warn", where, string.format("Lua memory grows %.0f KB every cycle", per.kb)) end
  end
  C.finish(P)
end
