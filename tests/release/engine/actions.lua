-- The monkey's actions: Actions.pick(P, rng) chooses what a restless player does next (from what is on screen) and
-- returns a descriptor; Actions.run(P, d) does it. Descriptors name controls by widget path, so a recorded walk replays
-- in a new process (suites/replay.lua) and can be cut down to the few actions that still fail (run.lua --shrink).
local Ids = dofile("tests/release/engine/ids.lua")
local Serialize = dofile("tests/release/engine/serialize.lua")
local Actions = {}

Actions.INPUTS = { "", "0", "1", "-5", "100", "99999999999", "1.5", "abc", "Linen", "Runecloth", "%s %d %%",
  "|cffff0000red|r", "[Linen Cloth]", "\195\188n\195\175c\195\184d\195\169 \230\188\162\229\173\151 \208\191\209\128\208\184",
  string.rep("x", 260), "  spaces  ", "'; --", "\\", "/fal", "2589", "1g 50s", "-0" }
Actions.KEYS = { "Escape", "Enter", "Tab", "Backspace", "Up", "Down", "Escape" }
Actions.SLASH = { "/fal", "/fal stats", "/fal market", "/fal activity", "/fal bags", "/fal settings", "/fal help",
  "/fal pro", "/fal pro on", "/fal pro off", "/fal panel", "/fal minimap", "/fal counts", "/fal prices", "/fal size",
  "/fal new", "/fal other", "/fal log", "/fal cd", "/fal kept", "/fal group list", "/fal profile", "/fal setup",
  "/fal bug", "/fal export", "/fal plan", "/fal sniper", "/fal target 2589", "/fal ignore 2589", "/fal unignore 2589",
  "/fal cost 2589 1000", "/fal craftlist", "/fal levelup", "/fal phase", "/fal dump 3", "/fal nonsense", "/fal import",
  "/fal ledger", "/fal goldmaking", "/fal options" }
Actions.EVENTS = { { "BAG_UPDATE_DELAYED" }, { "PLAYER_MONEY" }, { "GET_ITEM_INFO_RECEIVED", 2589, true },
  { "UI_SCALE_CHANGED" }, { "DISPLAY_SIZE_CHANGED" }, { "ZONE_CHANGED_NEW_AREA" }, { "PLAYER_ENTERING_WORLD", false, true },
  { "AUCTION_HOUSE_SHOW" }, { "AUCTION_HOUSE_CLOSED" } }
Actions.SKINS = { "stone", "blizzard", "classicdark", "terminal", "ellesmere" }
Actions.SIZES = { { 960, 588 }, { 840, 498 }, { 1100, 700 }, { 1280, 760 } }

Actions.WEIGHTS = { click = 46, type = 6, key = 6, wheel = 6, hover = 6, drag = 2, ah = 3, scan = 2, wait = 4,
  slash = 6, combat = 1, event = 3, size = 1, skin = 1, textsize = 1, day = 0.5, right = 5 }

local function exclude(PG) return { PG.menu and not PG.menu:IsShown() and PG.menu or nil, GameTooltip } end

function Actions.pick(P, rng)
  local PG = P.PG
  if P.menuOpen() and rng:float() < 0.75 then
    local m = P.menu()
    if #m > 0 then
      local i = rng:int(#m)
      return { k = "pick", i = i, label = m[i].label }
    end
  end
  local kind = rng:weighted(Actions.WEIGHTS)
  local controls = Ids.controls(PG, nil, exclude(PG))
  local function control(filter)
    local list = {}
    for _, c in ipairs(controls) do if not filter or filter(c.f) then list[#list + 1] = c end end
    return rng:pick(list)
  end
  if kind == "click" or kind == "right" then
    local c = control(function(f) return f._cname ~= "EditBox" end)
    if not c then return { k = "slash", s = "/fal" } end
    local d = { k = "click", id = c.id, text = Ids.text(c.f), button = kind == "right" and "RightButton" or nil }
    local m = rng:float()
    if m < 0.06 then d.shift = true elseif m < 0.09 then d.ctrl = true elseif m < 0.11 then d.alt = true end
    return d
  elseif kind == "type" then
    local c = control(function(f) return f._cname == "EditBox" end)
    if not c then return { k = "key", name = "Escape" } end
    return { k = "type", id = c.id, s = rng:pick(Actions.INPUTS), enter = rng:float() < 0.6 }
  elseif kind == "key" then return { k = "key", name = rng:pick(Actions.KEYS) }
  elseif kind == "wheel" or kind == "hover" then
    local c = control()
    if not c then return { k = "wait", s = 1 } end
    return { k = kind, id = c.id, d = rng:pick({ 1, -1, 3, -3, -10 }) }
  elseif kind == "drag" then
    local c = control()
    if not c then return { k = "wait", s = 1 } end
    return { k = "drag", id = c.id, dx = rng:int(-120, 120), dy = rng:int(-80, 80) }
  elseif kind == "ah" then return { k = "ah", open = not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) }
  elseif kind == "scan" then return { k = "scan" }
  elseif kind == "wait" then return { k = "wait", s = rng:pick({ 0.5, 2, 10, 65, 600 }) }
  elseif kind == "slash" then return { k = "slash", s = rng:pick(Actions.SLASH) }
  elseif kind == "combat" then return { k = "combat", on = not PG.inCombat }
  elseif kind == "event" then return { k = "event", i = rng:int(#Actions.EVENTS) }
  elseif kind == "size" then local s = rng:pick(Actions.SIZES); return { k = "size", w = s[1], h = s[2] }
  elseif kind == "skin" then return { k = "skin", name = rng:pick(Actions.SKINS) }
  elseif kind == "textsize" then
    local t = rng:pick(P.A.Settings.TEXT_SIZES)
    return { k = "textsize", key = t.key }
  elseif kind == "day" then return { k = "day" }
  end
  return { k = "wait", s = 1 }
end

-- The control a descriptor names now: by path, else by its text.
local function resolve(P, d)
  for _, c in ipairs(Ids.controls(P.PG, nil, exclude(P.PG))) do if c.id == d.id then return c.f end end
  if d.text and d.text ~= "" then
    local c = P.find({ text = d.text })
    if c then return c.f end
  end
end

-- Does the action; false when its control is gone (a replay of a shortened walk).
function Actions.run(P, d)
  local k = d.k
  if k == "pick" then
    local m = P.menu()
    local e = m[d.i]
    if not e then return false end
    P.click(e.row)
  elseif k == "click" then
    local f = resolve(P, d)
    if not f then return false end
    P.click(f, { button = d.button, shift = d.shift, ctrl = d.ctrl, alt = d.alt })
  elseif k == "type" then
    local f = resolve(P, d)
    if not f then return false end
    P.type(f, d.s, { enter = d.enter })
  elseif k == "key" then P.key(d.name)
  elseif k == "wheel" then
    local f = resolve(P, d); if not f then return false end
    P.wheel(f, d.d)
  elseif k == "hover" then
    local f = resolve(P, d); if not f then return false end
    P.hover(f)
  elseif k == "drag" then
    local f = resolve(P, d); if not f then return false end
    P.drag(f, d.dx, d.dy)
  elseif k == "ah" then P.ah(d.open)
  elseif k == "scan" then P.scan()
  elseif k == "wait" then P.wait(d.s)
  elseif k == "slash" then P.slash(d.s)
  elseif k == "combat" then P.combat(d.on)
  elseif k == "event" then local e = Actions.EVENTS[d.i]; P.event(unpack(e))
  elseif k == "size" then P.size(d.w, d.h)
  elseif k == "skin" then P.skin(d.name)
  elseif k == "textsize" then P.textSize(d.key)
  elseif k == "day" then P.nextDay()
  end
  return true
end

-- One line per descriptor: key=value pairs, values %q-quoted.
function Actions.encode(d)
  local keys = {}
  for k in pairs(d) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    local v = d[k]
    local s = type(v) == "string" and Serialize.quote(v) or tostring(v)
    parts[#parts + 1] = k .. "=" .. s
  end
  return table.concat(parts, " ")
end
function Actions.decode(line)
  local d, i = {}, 1
  while i <= #line do
    local k, j = line:match("^%s*(%a+)=()", i)
    if not k then break end
    if line:sub(j, j) == '"' then
      local str, nxt = Serialize.unquote(line, j)
      if not str then return nil end
      d[k] = str
      i = nxt
    else
      local v, e = line:match("^(%S+)()", j)
      if v == "true" then d[k] = true elseif v == "false" then d[k] = false else d[k] = tonumber(v) or v end
      i = e
    end
  end
  return d.k and d or nil
end

-- The action as a journey line (for a shortened walk to paste into tests/release/journeys/).
function Actions.code(d)
  local k = d.k
  local function q(s) return string.format("%q", s) end
  local target = d.text and d.text ~= "" and q(d.text) or ("{ path = " .. q(d.id or "") .. " }")
  if k == "pick" then return "P.pick(" .. q(d.label or "") .. ")"
  elseif k == "click" then
    local o = {}
    if d.button then o[#o + 1] = "button = \"RightButton\"" end
    if d.shift then o[#o + 1] = "shift = true" end
    if d.ctrl then o[#o + 1] = "ctrl = true" end
    if d.alt then o[#o + 1] = "alt = true" end
    return "P.click(" .. target .. (#o > 0 and (", { " .. table.concat(o, ", ") .. " }") or "") .. ")"
  elseif k == "type" then return "P.type(" .. target .. ", " .. q(d.s) .. (d.enter and ", { enter = true }" or "") .. ")"
  elseif k == "key" then return "P.key(" .. q(d.name) .. ")"
  elseif k == "wheel" then return "P.wheel(" .. target .. ", " .. d.d .. ")"
  elseif k == "hover" then return "P.hover(" .. target .. ")"
  elseif k == "drag" then return "P.drag(" .. target .. ", " .. d.dx .. ", " .. d.dy .. ")"
  elseif k == "ah" then return "P.ah(" .. tostring(d.open) .. ")"
  elseif k == "scan" then return "P.scan()"
  elseif k == "wait" then return "P.wait(" .. d.s .. ")"
  elseif k == "slash" then return "P.slash(" .. q(d.s) .. ")"
  elseif k == "combat" then return "P.combat(" .. tostring(d.on) .. ")"
  elseif k == "event" then
    local e = Actions.EVENTS[d.i] or {}
    local a = {}
    for i, v in ipairs(e) do a[i] = type(v) == "string" and q(v) or tostring(v) end
    return "P.event(" .. table.concat(a, ", ") .. ")"
  elseif k == "size" then return "P.size(" .. d.w .. ", " .. d.h .. ")"
  elseif k == "skin" then return "P.skin(" .. q(d.name) .. ")"
  elseif k == "textsize" then return "P.textSize(" .. q(d.key) .. ")"
  elseif k == "day" then return "P.nextDay()"
  end
  return "-- " .. Actions.encode(d)
end

return Actions
