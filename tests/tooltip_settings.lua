-- Tests for AGB-511: Settings > Tooltips groups the lines by topic, gives each a help line, and shows Always as "On".
-- Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local T = A.Tooltip

  -- ## Every line sits in exactly one group, the groups follow T.GROUPS in order, and each line has a one-line help
  local groupAt = {}
  for i, g in ipairs(T.GROUPS or {}) do
    eq(type(g.key) == "string" and type(g.label) == "string" and g.label ~= "", true, "group " .. i .. " has a key and a label")
    eq(groupAt[g.key], nil, "group " .. tostring(g.key) .. " is listed once")
    groupAt[g.key] = i
  end
  eq(#(T.GROUPS or {}) > 1, true, "the lines are grouped")
  local seen, last, used = {}, 0, {}
  for _, l in ipairs(T.LINES) do
    eq(seen[l.key], nil, l.key .. ": listed once")
    seen[l.key] = true
    local at = groupAt[l.group]
    eq(at ~= nil, true, l.key .. ": a group that exists (" .. tostring(l.group) .. ")")
    if at then
      eq(at >= last, true, l.key .. ": its group (" .. l.group .. ") does not come back after a later one")
      last, used[l.group] = at, true
    end
    eq(type(l.help) == "string" and l.help ~= "", true, l.key .. ": has a help line")
    if type(l.help) == "string" then
      eq(l.help:find("\n", 1, true), nil, l.key .. ": the help is one line")
      eq(l.help ~= l.label, true, l.key .. ": the help says more than the label")
      eq(#l.help <= 120, true, l.key .. ": the help is short (" .. #l.help .. " characters)")
    end
  end
  for _, g in ipairs(T.GROUPS or {}) do eq(used[g.key], true, "group " .. g.key .. " has a line") end
  eq(#T.LINES, 38, "the 38 lines the page lists (a new line takes a group and a help line in T.LINES)")
  for _, key in ipairs({ "sellThrough", "otherAH", "droppedBy", "disenchant" }) do eq(seen[key], true, key .. " is one of the lines") end

  -- ## Always is labelled On; the saved value stays "always"
  eq(T.MODE_LABEL.always, "On", "the label of the always mode")
  eq(T.MODE_LABEL.off, "Off", "Off stays Off")
  eq(T.MODES[1], "always", "the saved mode is still always")
  eq(T.Defaults().lines.verdict, "always", "the default is stored as always")
  do
    local s = { tooltip = { lines = { verdict = "always", sold = "shift" } } }
    local c = T.Config(s)
    eq(c.lines.verdict .. c.lines.sold, "alwaysshift", "Config keeps the stored modes")
    eq(s.tooltipParts, nil, "no second settings table for the parts")
  end
end
