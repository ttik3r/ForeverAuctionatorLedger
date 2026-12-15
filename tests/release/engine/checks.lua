-- The invariants the engine checks after every step a simulated player takes. Each problem goes to emit(kind,
-- severity, where, message); severity "fail" fails the run, "warn" is listed in the report.
--
--   lua-error      a Lua error the client would show (PG.errors), with the add-on frames of its traceback
--   addon-error    a chat line of the add-on's that says error, could not or failed
--   bad-text       drawn text or a tooltip with nil, NaN, inf, table:, function:, an unfilled %s or a broken escape
--   off-window     a control of the main window drawn outside it
--   overlap        two labelled controls drawn over each other
--   layout         a tests/layout_scan.lua finding at a checkpoint (P.look)
--   saved-data     AHLEDGER_DB holds something the client cannot save (Serialize.health)
--   missing-api    the add-on called a widget method the mock does not have (warn: a mock gap or a typo)
local Ids = dofile("tests/release/engine/ids.lua")
local Serialize = dofile("tests/release/engine/serialize.lua")

local Checks = {}
Checks.__index = Checks

Checks.BAD_TEXT = {
  { "%f[%w]nil%f[%W]", "nil" }, { "%f[%a][Nn]a[Nn]%f[%A]", "NaN" }, { "%f[%a]%-?inf%f[%A]", "inf" },
  { "table: ", "table:" }, { "function: ", "function:" }, { "%%[sdfi]", "an unfilled %s/%d/%f" },
  { "%%%.%d[fg]", "an unfilled %.Nf" }, { "|c%x", "a broken colour escape" }, { "|H", "a broken link escape" },
  { "|T", "a broken texture escape" },
}
Checks.ERROR_WORDS = { "error", "could not", "failed", "attempt to" }

function Checks.new(PG, emit)
  local c = setmetatable({ PG = PG, emit = emit, errorsSeen = 0, chatSeen = 0, warnSeen = 0, textSeen = {} }, Checks)
  return c
end

local function addonFrames(tb)
  local at = {}
  for line in (tb or ""):gmatch("[^\n]+") do
    local f = line:match("(ForeverAuctionatorLedger/[%w_/]+%.lua:%d+)") or line:match("(tests/release/[%w_/]+%.lua:%d+)")
    if f then at[#at + 1] = f; if #at == 4 then break end end
  end
  return table.concat(at, " < ")
end

function Checks:errors(where)
  local list = self.PG.errors
  for i = self.errorsSeen + 1, #list do
    local e = list[i]
    local at = addonFrames(e.tb)
    self.emit("lua-error", "fail", where, tostring(e.msg) .. (at ~= "" and ("  [" .. at .. "]") or ""), e.tb)
  end
  self.errorsSeen = #list
  -- the same message again is counted on the first one only (PG.reportError): nothing more to do
end

function Checks:chat(where)
  local list = self.PG.chat
  for i = self.chatSeen + 1, #list do
    local line = Ids.plain(list[i])
    local l = line:lower()
    if not l:find("^>") and not l:find("%[playground%]") then
      -- a /fal help line ("/fal bug: informar de un error") describes a command; it reports nothing
      if not l:find("^ahledger:%s+/fal[^:]*: ") then
        for _, w in ipairs(Checks.ERROR_WORDS) do
          if l:find(w, 1, true) then self.emit("addon-error", "fail", where, line); break end
        end
      end
      self:scanText(where, line, "chat")
    end
  end
  self.chatSeen = #list
end

function Checks:warnings(where)
  local order = self.PG.warnOrder
  for i = self.warnSeen + 1, #order do self.emit("missing-api", "warn", where, order[i]) end
  self.warnSeen = #order
end

-- Looks for bad text in one string; `what` names where it was drawn. What the player typed (self.typed, set by the
-- driver) is taken out first: an edit box or a "no match for ..." line showing "%s" the player typed is no bug.
function Checks:scanText(where, s, what)
  local plain = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    :gsub("|A.-|a", ""):gsub("||", "")
  for typed in pairs(self.typed or {}) do
    local i = 1
    while true do
      local a, b = plain:find(typed, i, true)
      if not a then break end
      plain = plain:sub(1, a - 1) .. plain:sub(b + 1)
      i = a
    end
  end
  for _, bad in ipairs(Checks.BAD_TEXT) do
    if plain:find(bad[1]) then
      local key = what .. "\0" .. bad[2] .. "\0" .. plain
      if not self.textSeen[key] then
        self.textSeen[key] = true
        self.emit("bad-text", "fail", where, what .. " shows " .. bad[2] .. ": \"" .. plain:sub(1, 120) .. "\"")
      end
    end
  end
end

function Checks:text(where)
  for _, p in ipairs(self.PG.drawList()) do
    if p.k == "t" and p.s then self:scanText(where, p.s, "drawn text") end
  end
  self:tooltip(where)
end

function Checks.tooltipText()
  if not (GameTooltip and GameTooltip:IsShown()) then return nil end
  local t = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    t[#t + 1] = (ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or "")
  end
  return table.concat(t, "\n")
end

function Checks:tooltip(where)
  local s = Checks.tooltipText()
  if s then self:scanText(where, s, "tooltip") end
end

-- Controls of the main window outside it, and labelled controls over each other.
function Checks:geometry(where, win)
  if not (win and win:IsVisible()) then return end
  local PG = self.PG
  local wl, wb, ww, wh = win:GetRect()
  if not wl then return end
  local list = {}
  for _, c in ipairs(Ids.controls(PG, { win }, nil, nil, true)) do
    local f = c.f
    if f._cname ~= "Frame" then
      list[#list + 1] = { f = f, l = c.l, b = c.b, r = c.r, t = c.t, text = Ids.text(f), surface = Ids.surface(f, win) }
    end
  end
  for _, c in ipairs(list) do
    if c.l < wl - 16 or c.r > wl + ww + 16 or c.b < wb - 16 or c.t > wb + wh + 16 then
      self.emit("off-window", "fail", where, "control drawn outside the window: " .. Ids.label(c.f))
    end
  end
  local labelled = {}
  for _, c in ipairs(list) do
    if c.f._cname == "EditBox" or c.text ~= "" then labelled[#labelled + 1] = c end
  end
  for i = 1, #labelled do
    local a = labelled[i]
    for j = i + 1, #labelled do
      local b = labelled[j]
      local ox, oy = math.min(a.r, b.r) - math.max(a.l, b.l), math.min(a.t, b.t) - math.max(a.b, b.b)
      -- A popover or menu over the page covers its controls on purpose; only controls of one surface overlap.
      local layered = Ids.overlays(a.surface, b.surface) or Ids.overlays(b.surface, a.surface)
        or Ids.overlaysByStrata(a.f, b.f) or Ids.overlaysByStrata(b.f, a.f)
      if ox > 3 and oy > 3 and not layered and not Ids.under(a.f, b.f) and not Ids.under(b.f, a.f) then
        self.emit("overlap", "fail", where, string.format("controls overlap (%dx%d px): %s / %s", math.floor(ox),
          math.floor(oy), Ids.label(a.f), Ids.label(b.f)))
      end
    end
  end
end

local Scan
function Checks:layout(where, roots)
  Scan = Scan or dofile("tests/layout_scan.lua")
  -- the names a row may abbreviate (its tooltip has them), as real_smoke's sweep reads them: the items, and the
  -- characters and other names of AHLEDGER_DB (a long character name in the Ledger's Net worth rows)
  self.names = self.names or Scan.names(self.PG)
  for _, f in ipairs(Scan.findings(self.PG, roots, self.names, false)) do
    self.emit("layout", "fail", where, f[1] .. " " .. f[2] .. (f[3] ~= "" and (" / " .. f[3]) or "") .. (f.label and ("  " .. f.label) or ""))
  end
end

function Checks:savedData(where)
  if type(AHLEDGER_DB) ~= "table" then
    self.emit("saved-data", "fail", where, "AHLEDGER_DB is " .. type(AHLEDGER_DB))
    return
  end
  for _, p in ipairs(Serialize.health(AHLEDGER_DB)) do
    self.emit("saved-data", "fail", where, p[1] .. ": " .. p[2])
  end
end

-- The checks every step runs (cheap ones); P.look adds the layout scan.
function Checks:step(where, win)
  self:errors(where)
  self:chat(where)
  self:warnings(where)
  self:text(where)
  self:geometry(where, win)
end

return Checks
