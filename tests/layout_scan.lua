-- Geometry assertions against the playground renderer. Findings describe widget paths, not player data.
local Scan = {}
local TOL = 1 -- one pixel of rounding is harmless

local function under(f, root)
  while f do
    if f == root then return true end
    f = f._parent
  end
  return false
end

local function inRoots(f, roots)
  for _, root in ipairs(roots) do if under(f, root) then return true end end
  return false
end

local function bounds(l, t, r, b, clip)
  if clip then
    l, t = math.max(l, clip[1]), math.max(t, clip[2])
    r, b = math.min(r, clip[1] + clip[3]), math.min(b, clip[2] + clip[4])
  end
  if r > l and b > t then return { l = l, t = t, r = r, b = b } end
end

local function overlaps(a, b)
  return math.min(a.r, b.r) - math.max(a.l, b.l) > TOL
    and math.min(a.b, b.b) - math.max(a.t, b.t) > TOL
end

local function plain(s)
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    :gsub("|T.-|t", "$"):gsub("[%c]+", " "))
end

-- A widget's identity is its path of named ancestors (the field it is stored under, or its frame name) ending in
-- the widget itself, which carries its type and its place among its siblings when it has no name. Anonymous
-- wrapper frames are left out, so a path reads like the code that built it and survives layout reshuffles.
local function fieldName(parent, f)
  local best
  for k, v in pairs(parent) do
    if v == f and type(k) == "string" and k:sub(1, 1) ~= "_" and (not best or k < best) then best = k end
  end
  return best
end
local function ownName(f, parent)
  if f._name then return f._name end
  if parent.cells then
    for i, cell in ipairs(parent.cells) do if cell.frame == f then return "cell" .. i end end
  end
  if f.cells and f.data then return "row" end
  return fieldName(parent, f)
end
local function identify(f, roots, memo)
  if memo[f] then return memo[f] end
  local parent = f._parent
  local name = parent and ownName(f, parent)
  if not name and parent then
    local siblings = f._regions and parent._children or parent._regions
    local kind, n = f._cname or f._ctype, 0
    for _, other in ipairs(siblings) do
      if (other._cname or other._ctype) == kind then n = n + 1 end
      if f == other then break end
    end
    name = kind .. n
  end
  local path = {}
  local up = parent
  while up do
    local pp = up._parent
    local seg = pp and ownName(up, pp) or up._name
    if seg and seg ~= "UIParent" then table.insert(path, 1, seg) end
    for _, root in ipairs(roots) do if up == root and not seg then table.insert(path, 1, "surface") end end
    up = pp
  end
  local id = table.concat(path, "/") .. (#path > 0 and "/" or "") .. (name or f._name or "screen")
  memo[f] = id
  return id
end

local function effectiveAlpha(f)
  local a = 1
  while f do
    a = a * (f._alpha or 1)
    f = f._parent
  end
  return a
end

-- List item cells and other name fields deliberately abbreviate text that is readable in the row's tooltip.
-- Don't exempt other labels on those rows (notably money), or names with no way to see the rest.
local function tooltipName(fs, names)
  local text = plain(fs._text):match("^%s*(.-)%s*$")
  local noQty = text:gsub("%s*\195\151%s*[%d,]+$", ""):gsub(" x[%d,]+$", "") -- a list's "× 3", Bags' "x3"
  local base = noQty:gsub(" %(ilvl %d+%)$", ""):gsub(" %(variant %d+%)$", "") -- Market.DisplayName's gear suffix
  local unsuffixed = base:match("^(.-) of .+$") -- random-suffix gear: the item's name, then "of the Owl"
  if not (names[text] or names[noQty] or names[base] or (unsuffixed and names[unsuffixed])) then return false end
  local f = fs._parent
  for _ = 1, 3 do
    if not f then break end
    if f:GetScript("OnEnter") then return true end
    f = f._parent
  end
  return false
end

local function namesFromData(PG)
  local names, seen = {}, {}
  for _, it in pairs(PG.data.byId or {}) do names[it.name] = true end
  for _, it in pairs(PG.itemNames or {}) do names[it.name] = true end -- the items a real save names
  local function walk(data)
    if type(data) ~= "table" or seen[data] then return end
    seen[data] = true
    for k, v in pairs(data) do
      if type(k) == "string" and k:find("%u") then names[k] = true; names[k:match("^[^-]+") or k] = true end
      if type(v) == "string" and v:find("%u") then
        names[plain(v)] = true
        names[plain(v):match("^[^-]+") or plain(v)] = true -- a character shown without its realm
      else walk(v) end
    end
  end
  walk(AHLEDGER_DB)
  -- cached recipes name their product (Crafting.Rows shows rec.n when no item info has it)
  local A = rawget(_G, "FAL")
  if A and A.Crafting and A.Crafting.AllRecipes and AHLEDGER_DB then
    for _, rec in pairs(A.Crafting.AllRecipes(AHLEDGER_DB)) do if type(rec.n) == "string" then names[rec.n] = true end end
  end
  -- the mobs of the Classic drop data: Farming's Dropped by rows name them whole in their tooltip
  local DS = A and A.DropSources
  local drops = DS and DS.Data and DS.Data()
  for _, m in ipairs(type(drops) == "table" and drops.mobs or {}) do names[m:match("^[^|]*")] = true end
  return names
end
-- The names a row may abbreviate because its tooltip names them: the items of the data and the saves, the characters
-- and other names in AHLEDGER_DB, cached recipes' products, the Classic drop data's mobs. The release engine reads the
-- same (tests/release/engine/checks.lua).
Scan.names = namesFromData

local function controlItems(PG, roots)
  local out = {}
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    local kind = f._cname
    if (kind == "EditBox" or ((kind == "Button" or kind == "CheckButton") and f._fs and f._fs._text ~= ""))
      and inRoots(f, roots) and effectiveAlpha(f) > 0.05 then
      local l, b, w, h = f:GetRect()
      if l then
        local clip = e.clip
        local rect = bounds(l, PG.SH - b - h, l + w, PG.SH - b,
          clip and { clip[1], PG.SH - clip[2] - clip[4], clip[3], clip[4] })
        if rect then rect.f = f; out[#out + 1] = rect end
      end
    end
  end
  return out
end

function Scan.findings(PG, roots, names, private)
  local text, solids, lines, checked, ids, out = {}, {}, {}, {}, {}, {}
  local lineNo, lineCount = {}, {}
  local function fits(o, y)
    local rows = lineNo[o]
    if not rows then rows = { n = 0 }; lineNo[o] = rows end
    if not rows[y] then rows.n = rows.n + 1; rows[y] = rows.n end
    local n = rows[y]
    if n == 1 then return true end
    local count = lineCount[o]
    if not count then
      local _, _, width = o:GetRect()
      count = #PG.textLayout(o, width).lines
      lineCount[o] = count
    end
    return n <= count
  end
  local function add(kind, first, second, note)
    local a, b = identify(first, roots, ids), second and identify(second, roots, ids) or ""
    if (kind == "text-overlap" or kind == "control-overlap") and a > b then a, b = b, a; first, second = second, first end
    local label
    if not private then
      local function caption(f)
        local s = f and (f._text or f._fs and f._fs._text)
        return s and plain(s):sub(1, 70) or ""
      end
      label = caption(first) .. (second and (" / " .. caption(second)) or "") .. (note or "")
    else
      label = note -- sizes only: no drawn text
    end
    out[#out + 1] = { kind, a, b, label = label }
  end
  for i, p in ipairs(PG.drawList(true)) do
    local o = p.o
    if o and (p.a or 1) > 0.05 and inRoots(o, roots) then
      local fsY = o._ctype == "FontString" and (p.k == "t" and p.y or p.y + p.h / 2)
      if fsY and not fits(o, fsY) then
        -- a wrapped line that only exists because of the width estimate
      elseif fsY then
        local y = fsY
        -- Font size estimates the ink height, not the line advance (which includes leading).
        local h = p.k == "t" and p.sz or p.h
        local w = p.k == "t" and PG.measure((p.s:gsub("%s+$", "")), p.sz) or p.w
        local r = bounds(p.x, y - h / 2, p.x + w, y + h / 2, p.clip)
        if r then
          local byLine = lines[o]
          if not byLine then byLine = {}; lines[o] = byLine end
          local line = byLine[y]
          if line then
            line.r, line.l = math.max(line.r, r.r), math.min(line.l, r.l)
            line.b, line.t = math.max(line.b, r.b), math.min(line.t, r.t)
          else
            r.o, r.idx = o, i; text[#text + 1] = r; byLine[y] = r
          end
          if not checked[o] then
            checked[o] = true
            local _, _, width, height = o:GetRect()
            -- Scroll clips are already applied to the ink; only the FontString's own bounds can truncate it.
            local box = width
            local lay = PG.textLayout(o, box)
            local cut = lay.cut or lay.w > box + TOL or lay.h > height + TOL
            -- A read-only copy box (Skin.LinkBox) holds a long line on purpose and scrolls it in the client.
            local owner = o._parent
            local scrolls = owner and owner._ctype == "EditBox" and owner._fs == o and rawget(owner, "readOnly")
            if cut and not scrolls and not tooltipName(o, names or {}) then
              add("truncated", o, nil, string.format("  [needs %.0f, box %.0f, %d lines of height %.0f in %.0f]", PG.textLayout(o).w, width, #lay.lines, lay.h, height))
            end
          end
        end
      elseif not p.add and not p.rot and p.a >= 0.9 and (
        p.k == "r" or p.k == "g" and p.a2 >= 0.9 or p.k == "x" and p.s == "slate"
      ) then
        local r = bounds(p.x, p.y, p.x + p.w, p.y + p.h, p.clip)
        if r then r.o, r.idx = o, i; solids[#solids + 1] = r end
      end
    end
  end

  table.sort(text, function(a, b) return a.l < b.l end)
  for i, a in ipairs(text) do
    for j = i + 1, #text do
      local b = text[j]
      if b.l >= a.r - TOL then break end
      if a.o ~= b.o and overlaps(a, b) then add("text-overlap", a.o, b.o) end
    end
    for _, s in ipairs(solids) do
      if s.idx > a.idx and s.o._parent ~= a.o._parent and overlaps(a, s) then add("covered", a.o, s.o) end
    end
  end

  local ctrls = controlItems(PG, roots)
  for i, c in ipairs(ctrls) do
    for _, a in ipairs(text) do
      if c.f.placeholder ~= a.o and not under(a.o, c.f) and overlaps(a, c) then add("text-control", a.o, c.f) end
    end
    for j = i + 1, #ctrls do
      local d = ctrls[j]
      if not under(c.f, d.f) and not under(d.f, c.f) and overlaps(c, d) then add("control-overlap", c.f, d.f) end
    end
  end
  return out
end

local function key(page, kind, a, b)
  return table.concat({ page, kind, a, b }, "\0")
end

function Scan.collector(known, private)
  local c = { entries = {}, byKey = {}, scans = 0 }
  local names
  function c:scan(PG, roots, cell)
    self.scans = self.scans + 1
    names = names or namesFromData(PG)
    local marker = cell.skin .. "/" .. cell.size .. "/" .. cell.textSize
    for _, f in ipairs(Scan.findings(PG, roots, names, private)) do
      local id = key(cell.page, f[1], f[2], f[3])
      local e = self.byKey[id]
      if not e then
        e = { cell.page, f[1], f[2], f[3], cells = {}, label = f.label }
        self.byKey[id] = e; self.entries[#self.entries + 1] = e
      end
      e.cells[marker] = true
    end
  end

  local expected = {}
  for page, entries in pairs(known or {}) do
    for _, e in ipairs(entries) do
      local id = key(page, e[1], e[2], e[3])
      assert(e[5] == "AHL-169" and not expected[id], "invalid or duplicate layout allowlist entry: " .. page)
      expected[id] = { page, e[1], e[2], e[3], cells = {} }
      for marker in e[4]:gmatch("%S+") do expected[id].cells[marker] = true end
    end
  end

  local function diff(from, to, prefix, report)
    for id, e in pairs(from) do
      local other = to[id]
      for cell in pairs(e.cells) do
        if not (other and other.cells[cell]) then
          report(e[1], string.format("%s %s at %s: %s%s", prefix, e[2], cell, e[3], e[4] ~= "" and " / " .. e[4] or ""))
        end
      end
    end
  end

  function c:compare(report)
    diff(self.byKey, expected, "new layout finding:", report)
    diff(expected, self.byKey, "stale layout allowlist entry:", report)
  end

  -- Findings grouped by page and kind. The structural keys are listed too when there is no allowlist to read them from.
  function c:summarize(say, listKeys)
    local pages, order, kinds = {}, {}, {}
    for _, e in ipairs(self.entries) do
      if not pages[e[1]] then pages[e[1]] = {}; order[#order + 1] = e[1] end
      local page = pages[e[1]]
      page[#page + 1] = e
      kinds[e[2]] = (kinds[e[2]] or 0) + 1
    end
    table.sort(order)
    local byKind = {}
    for kind, n in pairs(kinds) do byKind[#byKind + 1] = kind .. " " .. n end
    table.sort(byKind)
    say(string.format("layout: %d findings across %d states (%s)", #self.entries, self.scans, table.concat(byKind, ", ")))
    for _, page in ipairs(order) do
      local count = {}
      for _, e in ipairs(pages[page]) do count[e[2]] = (count[e[2]] or 0) + 1 end
      local parts = {}
      for kind, n in pairs(count) do parts[#parts + 1] = kind .. " " .. n end
      table.sort(parts)
      say(string.format("  %s: %d (%s)", page, #pages[page], table.concat(parts, ", ")))
      if listKeys then
        for _, e in ipairs(pages[page]) do
          local cells = {}
          for cell in pairs(e.cells) do cells[#cells + 1] = cell end
          table.sort(cells)
          say(string.format("    %s %s%s%s  @ %s", e[2], e[3], e[4] ~= "" and (" / " .. e[4]) or "", e.label or "", table.concat(cells, " ")))
        end
      end
    end
  end

  -- Writes the findings as the allowlist file (tests/layout_known.lua); AHL-169 deletes entries as it fixes them.
  function c:write(path)
    local out = {
      "-- Layout findings of the generated-data sweep that are allowed (AHL-169 emptied this list: fix a finding, do not list it).",
      "-- A row is { kind, widget path, second widget path, cells, ticket }, grouped by page. Paths are the named",
      "-- ancestors down to the widget, so they hold no item or character names. A cell is skin/window size/text size.",
      "-- A finding that is not listed fails the run, and so does a listed cell that no longer shows it.",
      "-- Regenerate with: lua5.1 scripts/real_smoke.lua --layout-only --update-known",
      "return {",
    }
    table.sort(self.entries, function(x, y) return key(x[1], x[2], x[3], x[4]) < key(y[1], y[2], y[3], y[4]) end)
    local page
    for _, e in ipairs(self.entries) do
      if page ~= e[1] then
        if page then out[#out + 1] = "  }," end
        page = e[1]
        out[#out + 1] = string.format("  [%q] = {", page)
      end
      local cells = {}
      for cell in pairs(e.cells) do cells[#cells + 1] = cell end
      table.sort(cells)
      out[#out + 1] = string.format("    { %q, %q, %q, %q, \"AHL-169\" },", e[2], e[3], e[4], table.concat(cells, " "))
    end
    if page then out[#out + 1] = "  }," end
    out[#out + 1] = "}"
    local f = assert(io.open(path, "w"))
    f:write(table.concat(out, "\n"), "\n")
    f:close()
  end

  return c
end

return Scan
