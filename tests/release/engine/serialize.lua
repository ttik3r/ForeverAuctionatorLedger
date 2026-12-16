-- SavedVariables as the client writes them: plain tables of strings, numbers and booleans. Serialize.dump writes a
-- value as Lua-table-looking text (keys sorted, so two dumps of the same data are equal) and Serialize.load reads it
-- back with a strict data-only parser (nothing is ever compiled or run), so a run can "/reload": save AHLEDGER_DB in
-- one process and boot the next one on it. Serialize.health lists what the
-- client could not save or would load back changed: functions, frames, cycles, NaN and inf, odd key types.
local Serialize = {}

local function isBadNumber(v) return v ~= v or v == math.huge or v == -math.huge end

local function keyOrder(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta < tb end
  if ta == "number" or ta == "string" then return a < b end
  return tostring(a) < tostring(b)
end

local ESC = { ['"'] = '\\"', ["\\"] = "\\\\" }
-- A quoted string on one line; control bytes and DEL as \ddd, everything else byte for byte. Same output in Lua 5.1 and LuaJIT.
function Serialize.quote(v)
  return '"' .. v:gsub('[%c"\\\127]', function(c) return ESC[c] or string.format("\\%03d", c:byte()) end) .. '"'
end

local function num(v)
  if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return string.format("%d", v) end
  return string.format("%.17g", v)
end

function Serialize.dump(value)
  local out, n = {}, 0
  local function w(s) n = n + 1; out[n] = s end
  local active = {}
  local function emit(v, indent)
    local t = type(v)
    if t == "string" then w(Serialize.quote(v))
    elseif t == "number" then
      if isBadNumber(v) then w("0") else w(num(v)) end
    elseif t == "boolean" then w(tostring(v))
    elseif t == "table" then
      if active[v] then w("nil"); return end
      active[v] = true
      local keys = {}
      for k in pairs(v) do
        local tk = type(k)
        if (tk == "string" or (tk == "number" and not isBadNumber(k)) or tk == "boolean") then keys[#keys + 1] = k end
      end
      table.sort(keys, keyOrder)
      w("{\n")
      local pad = indent .. " "
      for _, k in ipairs(keys) do
        local val = v[k]
        local tv = type(val)
        if tv == "string" or tv == "number" or tv == "boolean" or tv == "table" then
          w(pad); w("["); emit(k, pad); w("] = "); emit(val, pad); w(",\n")
        end
      end
      w(indent); w("}")
      active[v] = nil
    else
      w("nil")
    end
  end
  emit(value, "")
  return table.concat(out)
end

local SIMPLE = { n = "\n", r = "\r", t = "\t", a = "\a", b = "\b", f = "\f", v = "\v", ["\\"] = "\\", ['"'] = '"', ["'"] = "'", ["\n"] = "\n" }

-- Reads the quoted string starting at s[i] (a double quote). Returns the string and the index after it, or nil, why.
function Serialize.unquote(s, i)
  if s:sub(i, i) ~= '"' then return nil, "string expected at " .. i end
  local out, n, p = {}, 0, i + 1
  while true do
    local q = s:find('["\\\n\r]', p)
    if not q then return nil, "unterminated string" end
    if q > p then n = n + 1; out[n] = s:sub(p, q - 1) end
    local c = s:sub(q, q)
    if c == '"' then return table.concat(out), q + 1 end
    if c ~= "\\" then return nil, "raw line break in string at " .. q end
    local e = s:sub(q + 1, q + 1)
    local d = s:match("^%d%d?%d?", q + 1)
    if d then
      local b = tonumber(d)
      if b > 255 then return nil, "bad escape at " .. q end
      n = n + 1; out[n] = string.char(b); p = q + 1 + #d
    elseif SIMPLE[e] then n = n + 1; out[n] = SIMPLE[e]; p = q + 2
    else return nil, "bad escape at " .. q end
  end
end

local MAXDEPTH = 200
local WS = "^[ \t\r\n]*()"

-- Data only: strings, numbers, booleans, nil and nested tables with string, number or boolean keys. Anything else,
-- including trailing text, is an error. Returns the value, or nil and why.
function Serialize.load(src)
  if type(src) ~= "string" then return nil, "not a string" end
  local pos = 1
  local fail
  local value
  local function bad(msg) fail = fail or (msg .. " at " .. pos); return nil end
  local function ws() pos = src:match(WS, pos) end
  function value(depth)
    ws()
    local c = src:sub(pos, pos)
    if c == '"' then
      local v, nxt = Serialize.unquote(src, pos)
      if v == nil then return bad(nxt) end
      pos = nxt; return v
    elseif c == "{" then
      if depth >= MAXDEPTH then return bad("nested too deep") end
      pos = pos + 1
      local t = {}
      while true do
        ws()
        if src:sub(pos, pos) == "}" then pos = pos + 1; return t end
        if src:sub(pos, pos) ~= "[" then return bad("key expected") end
        pos = pos + 1
        local k = value(depth + 1)
        if fail then return nil end
        local tk = type(k)
        if tk ~= "string" and tk ~= "number" and tk ~= "boolean" then return bad("bad key") end
        ws()
        if src:sub(pos, pos) ~= "]" then return bad("] expected") end
        pos = pos + 1; ws()
        if src:sub(pos, pos) ~= "=" then return bad("= expected") end
        pos = pos + 1
        if t[k] ~= nil then return bad("duplicate key") end
        local v = value(depth + 1)
        if fail then return nil end
        t[k] = v
        ws()
        local sep = src:sub(pos, pos)
        if sep == "," then pos = pos + 1
        elseif sep ~= "}" then return bad(", or } expected") end
      end
    elseif src:find("^true", pos) and not src:find("^[%w_]", pos + 4) then pos = pos + 4; return true
    elseif src:find("^false", pos) and not src:find("^[%w_]", pos + 5) then pos = pos + 5; return false
    elseif src:find("^nil", pos) and not src:find("^[%w_]", pos + 3) then pos = pos + 3; return nil
    else
      local tok = src:match("^-?%d+%.?%d*", pos)
      if not tok then return bad("value expected") end
      local e = pos + #tok
      local ex = src:match("^[eE][+-]?%d+", e)
      if ex then tok = tok .. ex; e = e + #ex end
      if src:find("^[%w_.]", e) then return bad("bad number") end
      local v = tonumber(tok)
      if not v or v ~= v then return bad("bad number") end
      pos = e; return v
    end
  end
  local v = value(0)
  if fail then return nil, fail end
  ws()
  if pos <= #src then return nil, "trailing text at " .. pos end
  return v
end

function Serialize.write(path, value)
  local f = assert(io.open(path, "wb"))
  f:write(Serialize.dump(value))
  f:close()
end

function Serialize.read(path)
  local f = io.open(path, "rb")
  if not f then return nil, "cannot read " .. path end
  local s = f:read("*a"); f:close()
  return Serialize.load(s)
end

-- Problems a SavedVariables value has, each { path, what }; at most `limit` (default 20).
function Serialize.health(value, limit)
  limit = limit or 20
  local out, active = {}, {}
  local function add(path, what) if #out < limit then out[#out + 1] = { path, what } end end
  local function walk(v, path, depth)
    if #out >= limit then return end
    local t = type(v)
    if t == "number" then
      if isBadNumber(v) then add(path, "number is " .. tostring(v)) end
    elseif t == "table" then
      if active[v] then add(path, "cycle back to an outer table"); return end
      if depth > 40 then add(path, "nested more than 40 levels"); return end
      if rawget(v, "_cname") or rawget(v, "_ctype") or getmetatable(v) then add(path, "a frame or an object with a metatable"); return end
      active[v] = true
      for k, val in pairs(v) do
        local tk = type(k)
        local seg
        if tk == "string" then seg = path .. "." .. k
        elseif tk == "number" then
          seg = path .. "[" .. tostring(k) .. "]"
          if isBadNumber(k) then add(seg, "key is " .. tostring(k)) end
        elseif tk == "boolean" then seg = path .. "[" .. tostring(k) .. "]"
        else seg = path .. "[" .. tk .. "]"; add(seg, "key of type " .. tk) end
        walk(val, seg, depth + 1)
      end
      active[v] = nil
    elseif t == "function" or t == "userdata" or t == "thread" then
      add(path, "value of type " .. t)
    end
  end
  walk(value, "AHLEDGER_DB", 0)
  return out
end

-- A deep copy (no metatables; cycles kept as cycles).
function Serialize.copy(v, seen)
  if type(v) ~= "table" then return v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local c = {}
  seen[v] = c
  for k, val in pairs(v) do c[Serialize.copy(k, seen)] = Serialize.copy(val, seen) end
  return c
end

-- Puts src's contents into dst in place (tables other code holds stay the same object).
function Serialize.restoreInto(dst, src)
  for k in pairs(dst) do dst[k] = nil end
  for k, v in pairs(Serialize.copy(src)) do dst[k] = v end
end

return Serialize
