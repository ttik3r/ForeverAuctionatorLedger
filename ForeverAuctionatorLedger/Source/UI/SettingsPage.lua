-- The Settings page: a full page in the ledger view (opened by the cog button, shift-click on the minimap
-- button, /fal options, or a link from another page: UI.OpenSettings). Master-detail like Stats: twelve sections on
-- the left (role "side"; Goblinomics only in Goblinomics mode), the selected section's controls on the right (role
-- "main"). Every control writes straight to AHLEDGER_DB.settings and applies live; the selected section is
-- settings.settingsSection. The Blizzard Options page (UI/Options.lua) is only a small launcher.
--
-- Rows are built once. Each row registers a place(x, y, w) function that anchors its frames and returns its height;
-- a text size, skin, window size or content change only re-runs those (page.layout), it never creates frames. The
-- body is a grid: a setting is a cell (label left, control right) and two cells share a line when the page is wide
-- enough. SE.WHERE says which section (and tab) holds the control of every settings key; the controls tag themselves
-- with Body:key(...) / Body:own(...) and page.keys records them.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local SE = A.Settings
local Q, IS, T, M = A.Query, A.ItemStats, A.Tooltip, A.Market

local DEFAULT_W = 500 -- body width before the first layout
local LEFT_W, LIST_ROW, MIN_LIST_ROW, PAD = 230, 32, 22, 14
local SEARCH_W, SEARCH_MIN = 170, 120 -- the search box in the heading, and its width on a narrow page
local WHITE = "Interface\\Buttons\\WHITE8X8"
local DIM = 0.45 -- alpha of settings that do nothing while their module is off

local function st() return A.DB.Get().settings end

local function logError(where, err)
  if UI.LogOnce then UI.LogOnce("settings-" .. where, "settings page: " .. tostring(err)) end
end

-- ## Popups ----------------------------------------------------------------------

if StaticPopupDialogs then
  -- Restore a backup copy; data = "prev" | "safety". The text is built by the caller (it names the copy).
  StaticPopupDialogs["FAL_RESTORE_BACKUP"] = {
    text = "%s",
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function(_, which)
      if which ~= "prev" and which ~= "safety" then return end
      if A.DB.Restore(which) then
        A.Print(which == "prev" and L["restored from the previous-session copy. Price history and inventory were kept."] or L["restored from the safety copy. Price history and inventory were kept."])
      else
        A.Print(L["that copy holds no records"])
      end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- A smaller price history limit; data = { days, weeks }. The limits apply, and the old data goes, only on Accept.
  StaticPopupDialogs["FAL_PRICE_RETENTION"] = {
    text = "%s",
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function(_, data)
      if type(data) ~= "table" then return end
      st().candleDays, st().candleWeeks = data.days, data.weeks
      A.Prices.PruneAll(A.DB.Get())
      A.Data.Changed()
      if UI.RefreshSettings then UI.RefreshSettings() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Archive older records now; data = months.
  StaticPopupDialogs["FAL_ARCHIVE"] = {
    text = L["Move records older than %s months into the archive? They stay in the totals, lists and charts; \"Restore archived records\" brings them back."],
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function(_, months)
      if type(months) ~= "number" then return end
      st().archiveMonths = months > 0 and months or nil
      if months > 0 then A.Archive.Run(A.DB.Get(), months, time()) end
      A.Data.Changed()
      if UI.RefreshSettings then UI.RefreshSettings() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }

  -- Reset one page (the footer's Reset button); data = { key = section, label = its name }. Only on Accept.
  StaticPopupDialogs["FAL_RESET_SECTION"] = {
    text = L["Reset the %s settings? Other pages keep theirs. Data & backups > Danger can restore them."],
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function(_, data)
      if type(data) ~= "table" or not data.key then return end
      SE.ResetSectionNow(data.key)
      A.Print(L["%s settings are back to their defaults."]:format(data.label or data.key))
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

local function popup(which, text, data)
  if StaticPopup_Show then StaticPopup_Show(which, text, nil, data) end
end

-- ## Rows -----------------------------------------------------------------------
-- A body is a grid of rows. A cell (Body:check, dropdown, number, textField, cycle) is half a line: its label on the
-- left, its control at the right of the cell, a cog column (SLOT) at the cell's right edge and a thin rule under the
-- line. Two cells share a line when the section is at least TWO_COL wide (a lone cell keeps the left column beside pairs, else takes the line), else a cell takes the whole width. Every
-- other row (a sub-heading, a note, buttons, an action, a list, a block) spans the width on a line of its own. The
-- columns belong to the section, not the block: an indented block's cells keep the section's right edges, so every
-- box, control and cog of a page lines up. Body:sub puts a small line under the last cell's label; Body:gear puts
-- less common settings behind a cog on it.

local TWO_COL, COL_GAP = 600, 24 -- two cells a line from this body width; the gap between them
local CTRL_W = 170 -- widest dropdown or text field; a cell keeps more than half its width for the label
local GEAR_X, COG = 18, 16 -- indent of the rows behind a cog; the cog's size
local SLOT = COG + 6 -- the cog column at every cell's right edge, kept free on cells without a cog

local Body = {}
Body.__index = Body

local function newBody(frame, page, section, tab, regs, records)
  return setmetatable({ f = frame, page = page, section = section, tab = tab, rows = {}, regs = regs, records = records,
    refresh = page.refresh, disable = {} }, Body)
end

-- Redraw the control from saved settings when this section is refreshed.
function Body:reg(fn) self.regs[#self.regs + 1] = fn end

-- A row: place(x, y, w) anchors the row's frames at x, y (y 0 or negative, from the body's top) in a column w wide
-- and returns the height it takes (0 for a hidden row). o.half: a cell, o.rule its rule (also drawn under a wide row
-- that has one); o.skip() true leaves a hidden row out without placing it, so the cells around it still pair.
function Body:row(place, o)
  local recs = self.indexing
  if recs then -- the search records of this row learn where it sits (Body:index)
    self.indexing = nil
    local inner = place
    place = function(x, y, w)
      for _, rec in ipairs(recs) do rec.rowY = y end
      return inner(x, y, w)
    end
  end
  o = o or {}
  self.rows[#self.rows + 1] = { place = place, half = o.half, rule = o.rule, skip = o.skip }
  self.lastCell = nil
end

-- Search index (SE.Search): a record for the label of the row about to be added; that row's place stores its
-- offset in rec.rowY (rowOffset turns it into one from the section's top). No frames: only the text is kept.
-- rec.under is the sub-heading the row sits below (records.under, set by Body:head); rec.gear the cog it sits
-- behind (records.gear, set by Body:gear). Returns the record.
function Body:index(text)
  if type(text) ~= "string" or text == "" then return end
  local list = self.records
  local rec = { section = self.section, tab = self.tab, text = text, body = self, under = list.under, gear = list.gear }
  list[#list + 1] = rec
  self.indexing = self.indexing or {}
  self.indexing[#self.indexing + 1] = rec
  return rec
end

-- A search record's offset from the top of its section: its row's offset plus that of every block it sits in.
local function rowOffset(rec)
  local y, b = rec.rowY or 0, rec.body
  while b and b.parent do y, b = y + (b.y0 or 0), b.parent end
  return y
end

local function newRule(self)
  local t = self.f:CreateTexture(nil, "BACKGROUND")
  t:SetHeight(1)
  S.SetColor(t, C.rowline)
  return t
end

local function putRule(self, rule, x, y, w)
  rule:ClearAllPoints()
  rule:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y)
  rule:SetWidth(w)
  rule:Show()
end

-- Place every row again from the top in a body w wide whose left edge is lead px right of its section's (an
-- indented block); returns the body's height. The two columns are cut from the section's width; a cell with no
-- partner on its line keeps the left column when the body has pairs elsewhere (an odd last cell); a body with no pair
-- at all gives each cell its full line, so its controls stand at one right edge.
function Body:relayout(w, lead)
  lead = lead or 0
  self.w, self.lead = w, lead
  local full = w + lead
  local two = full >= TWO_COL
  local cw = two and math.floor((full - COL_GAP) / 2) or full
  local y, line = 0, nil -- line: the cells placed on the current line
  local paired, soloFull = false, false -- paired: a line held two cells; soloFull: a lone cell takes the full line
  local function close()
    if not line then return end
    if #line == 2 then paired = true end
    if soloFull and #line == 1 and line[1].w ~= w then
      local c = line[1]
      c.w = w
      c.h = c.place(0, y, w)
    end
    local h = 0
    for _, c in ipairs(line) do h = math.max(h, c.h) end
    for _, c in ipairs(line) do putRule(self, c.rule, c.x, y - h, c.w) end
    y, line = y - h - 1, nil
  end
  local function run()
    y, line = 0, nil
    for _, r in ipairs(self.rows) do
      if r.half then
        -- the left column starts at this body's edge and ends where the section's does; the right one is the section's
        local x = line and (cw + COL_GAP - lead) or 0
        local cellW = line and cw or (cw - lead)
        local h = r.place(x, y, cellW)
        if h > 0 then
          line = line or {}
          line[#line + 1] = { x = x, w = cellW, h = h, rule = r.rule, place = r.place }
          if not two or #line == 2 then close() end
        else
          r.rule:Hide()
        end
      elseif not (r.skip and r.skip()) then
        close()
        local h = r.place(0, y, w)
        if r.rule then
          if h > 0 then putRule(self, r.rule, 0, y - h, w); h = h + 1 else r.rule:Hide() end
        end
        y = y - h
      end
    end
    close()
    return -y
  end
  local h = run()
  if two and not paired then soloFull = true; h = run() end -- no pair anywhere: every cell takes its line
  return h
end

-- The settings key the next control (or Body:own) stands for.
function Body:key(k) self.pending = k; return self end
function Body:own(k, ctl) self.page.keys[k] = { self.section, self.tab, control = ctl } end
local function claim(self, ctl)
  if self.pending then self:own(self.pending, ctl); self.pending = nil end
end
local function gateControl(self, frame, enabled)
  self.disable[#self.disable + 1] = function(off)
    local on = not off and (not enabled or enabled())
    if frame.SetEnabled then frame:SetEnabled(on) else
      if not on then frame:ClearFocus() end
      frame:EnableMouse(on)
    end
  end
end

-- Wrapped small text across the width, x px in. Returns the font string; its row is as high as the text (none when
-- it is empty).
function Body:note(str, color, x0)
  x0 = x0 or 0
  local fs = S.Text(self.f, S.FONT_SMALL, "LEFT", color or C.muted)
  fs:SetWordWrap(true)
  fs:SetText(str or "")
  self:row(function(x, y, w)
    fs:SetWidth(w - 4 - x0)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2 + x0, y - 2)
    local t = fs:GetText()
    if not fs:IsShown() or not t or t == "" then return 0 end
    return fs:GetStringHeight() + 8
  end)
  return fs
end

-- A small-caps sub-heading with room above it (none for the first row). Its search record is marked head (the Jump
-- to row lists them) and the rows after it record it as the one they sit under.
function Body:head(str)
  local fs = S.Heading(self.f, str:upper(), "sub")
  local rec = self:index(str)
  if rec then rec.head, rec.fs, self.records.under = true, fs, str end
  self:row(function(x, y, w)
    local top = y < 0 and 14 or 2
    fs.rowY = y
    fs:SetWidth(w - 4)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - top)
    return top + math.ceil(fs:GetStringHeight() or 10) + 6
  end)
  return fs
end

function Body:gap(n) self:row(function() return n end) end

-- A cell's parts: lbl (the label; nil for a check, whose button holds it), ctl (the control at the right edge), sub
-- and cog (Body:sub, Body:gear) and the rule under its line. place(x, y, cw) lays it out in a cell cw wide. wide: the
-- cell takes a line of its own (a setting whose label is a sentence).
local function addCell(self, lbl, ctl, place, wide)
  local c = { lbl = lbl, ctl = ctl, rule = newRule(self) }
  self:row(function(x, y, cw) return place(c, x, y, cw) end, { half = not wide, rule = c.rule })
  self.lastCell = c
  return c
end

-- The control column of a cell cw wide: at most max, under half the cell.
local function ctlWidth(cw, max) return math.min(max, math.floor(cw * 0.45)) end

-- the label's room in a cell cw wide whose control is ctlW wide
local function labelWidth(cw, ctlW) return math.max(40, cw - SLOT - ctlW - 12) end

-- The sub line's height under a label, 0 when it is empty.
local function subHeight(c)
  local t = c.sub and c.sub:GetText()
  return (t and t ~= "") and (math.ceil(c.sub:GetStringHeight() or 0) + 2) or 0
end

-- Lay out a label-left, control-right cell: the control (ctlW by ctlH) at the right edge, the label and its sub line
-- in the rest. A short label is centred on the control, a long one starts at its top. Returns the height. The label
-- is anchored before it is measured: a string not placed yet measures as one unwrapped line.
local function placeCell(self, c, x, y, cw, ctlW, ctlH)
  local lw = labelWidth(cw, ctlW)
  c.lbl:SetWidth(lw)
  c.lbl:ClearAllPoints()
  c.lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5)
  if c.sub then
    c.sub:SetWidth(lw)
    c.sub:ClearAllPoints()
    c.sub:SetPoint("TOPLEFT", c.lbl, "BOTTOMLEFT", 0, -2)
  end
  local lh = math.ceil(c.lbl:GetStringHeight() or 0)
  local sh = subHeight(c)
  local lift = math.max(0, math.floor((ctlH - lh - sh) / 2))
  local inner = math.max(ctlH, lh + sh)
  if lift > 0 then c.lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5 - lift) end
  c.ctl:ClearAllPoints()
  c.ctl:SetPoint("TOPRIGHT", self.f, "TOPLEFT", x + cw - SLOT, y - 4)
  return inner + 9
end

-- A small dim line under the last cell's label (a note on what the setting does); across the width when the row
-- before is not a cell. Returns the font string; an empty one takes no room.
function Body:sub(str, color)
  local c = self.lastCell
  if not c then return self:note(str, color) end
  local fs = S.Text(self.f, S.FONT_SMALL, "LEFT", color or C.muted)
  fs:SetWordWrap(true)
  fs:SetText(str or "")
  c.sub = fs
  return fs
end

-- Less common settings of the last cell, behind a cog beside its control: a click shows or hides them for the
-- session; "Expand less common settings" (settings.settingsExpand) shows them all and hides the cogs. fill(body)
-- builds them, indented under the cell's line. Their search records name the cog (rec.gear: a hit opens it).
-- Returns the block.
function Body:gear(fill)
  local c, page, list = self.lastCell, self.page, self.records
  local g = {} -- this cog's key in page.gearOpen
  local function open() return st().settingsExpand == true or page.gearOpen[g] == true end
  local cog = S.IconButton(self.f, UI.COG, COG, function()
    page.gearOpen[g] = not page.gearOpen[g] or nil
    self.refresh()
  end)
  cog:SetFrameLevel(c.ctl:GetFrameLevel() + 2)
  cog:HookScript("OnEnter", function(self_)
    if not GameTooltip then return end
    S.Tip(self_, "ANCHOR_RIGHT"):Title(L["Less common settings"]):Show()
  end)
  cog:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  cog:SetPoint("LEFT", c.box or c.ctl, "RIGHT", 6, 0) -- in the cell's cog column
  c.cog = cog
  local outer = list.gear
  list.gear = g
  local blk = self:block(fill, { indent = GEAR_X, skip = function() return not open() end })
  list.gear = outer
  g.block, g.cog = blk, cog
  page.gears[#page.gears + 1] = g
  self:reg(function()
    blk:setShown(open())
    cog:SetShown(st().settingsExpand ~= true)
    cog:SetOn(page.gearOpen[g] == true)
  end)
  return blk
end

-- A (?) in the last cell's cog column, at the right of its control: hovering it shows `text`, one line on what the
-- setting does. Call it before the cell's cog, or not at all: the cog takes the same column. Returns the button.
function Body:help(text)
  local c = self.lastCell
  if not c or c.help or type(text) ~= "string" or text == "" then return end
  local btn = CreateFrame("Button", nil, self.f)
  btn:SetSize(SLOT, SLOT)
  btn.fs = S.Text(btn, S.FONT_SMALL, "CENTER", C.dim)
  btn.fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
  btn.fs:SetText("(?)")
  btn:SetPoint("LEFT", c.box or c.ctl, "RIGHT", 0, 0) -- in the cell's cog column
  btn:HookScript("OnEnter", function(self_)
    S.BindText(btn.fs, C.gold)
    local tip = S.Tip(self_, "ANCHOR_RIGHT")
    if tip then tip:Help({ intro = text }):Show() end
  end)
  btn:HookScript("OnLeave", function()
    S.BindText(btn.fs, C.dim)
    if GameTooltip then GameTooltip:Hide() end
  end)
  btn.text = text
  c.help = btn
  return btn
end

-- A check cell: the label on the left, the box at the right; a click anywhere on the cell flips it. wide: as in addCell.
function Body:check(label, get, set, enabled, wide, unindexed)
  if not unindexed then self:index(label) end
  local cb = S.Check(self.f, label, function(c)
    c:SetChecked(not c:GetChecked())
    set(c:GetChecked())
    self.refresh()
  end, S.FONT, DEFAULT_W / 2, true)
  claim(self, cb)
  gateControl(self, cb, enabled)
  self:reg(function()
    cb:SetChecked(get() and true or false)
    if enabled then
      local on = enabled() and true or false
      cb:SetEnabled(on)
    end
  end)
  local c = addCell(self, nil, cb, function(c, x, y, cw)
    cb:ClearAllPoints() -- placed before it is measured (see placeCell)
    cb:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y - 1)
    cb:SetWrapWidth(cw - SLOT + 3) -- the box (3 px in from the button's edge) ends where every control does; this
    -- re-measures the wrapped label too: a text size change can leave the height stale
    cb:SetLabel(label)
    local h = cb:GetHeight()
    if c.sub then
      c.sub:SetWidth(labelWidth(cw, ctlWidth(cw, CTRL_W))) -- clear of the control column, as in placeCell
      c.sub:ClearAllPoints()
      c.sub:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - h) -- under the button, not inside its padding
      local sh = subHeight(c)
      if sh > 0 then h = h - 2 + sh end
    end
    return h + 3
  end, wide)
  c.box = cb.box
  return cb
end

-- A cell's label.
local function label(self, str)
  local fs = S.Text(self.f, S.FONT, "LEFT")
  self:index(str)
  fs:SetWordWrap(true)
  fs:SetText(str)
  return fs
end

-- A cell with a skin dropdown (a button that opens the menu) on the right. enabled: fn() -> false dims it, no clicks.
-- wide: as in addCell, with a control up to twice as wide (choices too long for half a line).
function Body:dropdown(text, items, get, set, fmt, enabled, wide)
  local lbl = label(self, text)
  local base = type(items) == "function" and items or function() return items end
  -- A stored value outside the presets (a restore, a profile switch or an import brings one in, as does an older
  -- version) stays shown and choosable: the list is read on every call, with that value added in order.
  local function list()
    local out, have = base(), get()
    if have == nil then return out end
    for _, it in ipairs(out) do if it.value == have then return out end end
    local copy = {}
    for i, it in ipairs(out) do copy[i] = it end
    copy[#copy + 1] = { value = have, text = (fmt or tostring)(have) }
    if type(have) == "number" then
      table.sort(copy, function(x, y) return type(x.value) ~= "number" or type(y.value) ~= "number" or x.value < y.value end)
    end
    return copy
  end
  local dd = S.Dropdown(self.f, { width = CTRL_W, items = list, get = get,
    set = function(v) set(v); self.refresh() end })
  claim(self, dd.frame)
  gateControl(self, dd.frame, enabled)
  self:reg(function()
    dd.Update()
    if enabled then
      local on = enabled() and true or false
      dd.frame:SetEnabled(on); dd.frame:SetAlpha(on and 1 or DIM); lbl:SetAlpha(on and 1 or DIM)
    end
  end)
  addCell(self, lbl, dd.frame, function(c, x, y, cw)
    local w = ctlWidth(cw, wide and CTRL_W * 2 or CTRL_W)
    if wide then w = math.max(w, math.min(CTRL_W * 2, cw - 140)) end -- a long value keeps its room on a narrow page
    dd.frame:SetWidth(w)
    return placeCell(self, c, x, y, cw, w, dd.frame:GetHeight())
  end, wide)
  return dd
end

-- Small field in the skin's input style: numeric (4 digits), or text (24 letters) when text is true.
local function field(parent, w, text)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 22)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  S.SetColor(f.bg, C.field)
  f.edge = S.Border(f, C.fieldEdge)
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 6, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 0)
  e:SetFontObject(S.Fonts.base)
  e:SetAutoFocus(false)
  e:SetNumeric(not text)
  e:SetMaxLetters(text and 24 or 4)
  f.edit = e
  return f
end

function Body:number(text, get, set)
  local lbl = label(self, text)
  local box = field(self.f, 70)
  claim(self, box)
  local eb = box.edit
  local cancel
  gateControl(self, eb)
  eb:SetScript("OnEditFocusLost", function(e)
    local n = tonumber(e:GetText())
    if not cancel and n and n ~= get() then set(n) end
    self.refresh()
  end)
  eb:SetScript("OnEnterPressed", function(e) e:ClearFocus() end)
  eb:SetScript("OnEscapePressed", function(e) cancel = true; e:ClearFocus(); cancel = nil end)
  eb:HookScript("OnEditFocusGained", function() box.edge.SetColor(C.gold) end)
  eb:HookScript("OnEditFocusLost", function() box.edge.SetColor(C.fieldEdge) end)
  self:reg(function() if not eb:HasFocus() then eb:SetText(tostring(get())) end end)
  addCell(self, lbl, box, function(c, x, y, cw) return placeCell(self, c, x, y, cw, 70, box:GetHeight()) end)
  return box
end

-- A cell with a text field on the right; set(text) runs on Enter or when the field loses focus. wide: as in addCell.
function Body:textField(text, get, set, wide)
  local lbl = label(self, text)
  local box = field(self.f, 150, true)
  claim(self, box)
  local eb = box.edit
  gateControl(self, eb)
  eb:SetScript("OnEnterPressed", function(e) e:ClearFocus() end)
  eb:SetScript("OnEditFocusLost", function(e) set(e:GetText()); self.refresh() end)
  eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  eb:HookScript("OnEditFocusGained", function() box.edge.SetColor(C.gold) end)
  eb:HookScript("OnEditFocusLost", function() box.edge.SetColor(C.fieldEdge) end)
  self:reg(function() if not eb:HasFocus() then eb:SetText(get() or "") end end)
  addCell(self, lbl, box, function(c, x, y, cw)
    local w = ctlWidth(cw, 150)
    box:SetWidth(w)
    return placeCell(self, c, x, y, cw, w, box:GetHeight())
  end, wide)
  return box
end

-- Row of equal chips across the width (right of the label when there is one); one is selected.
-- options = { {key=, label=}, ... }. shown (optional): fn() -> false hides the row (no height, no search hit) until a
-- refresh finds it true.
function Body:segments(text, options, get, set, shown)
  local lbl = text and label(self, text)
  if lbl and shown then self.records[#self.records].shown = shown end
  local n, gap = #options, 4
  local btns = {}
  for i, o in ipairs(options) do
    local b = S.Button(self.f, o.label, 80, nil, function() set(o.key); self.refresh() end)
    btns[o.key] = b
    btns[i] = b
  end
  claim(self, btns[1])
  self:reg(function()
    local cur = get()
    for _, o in ipairs(options) do btns[o.key]:SetSelected(o.key == cur) end
  end)
  self:row(function(x, y, w)
    local on = not shown or shown()
    if lbl then lbl:SetShown(on) end
    for _, b in ipairs(btns) do b:SetShown(on) end
    if not on then return 0 end
    local bh = btns[1]:GetHeight()
    local rh = math.max(S.RowH(24), bh)
    local x0, lh = 0, 0
    if lbl then
      x0 = math.min(220, math.floor(w * 0.36))
      lbl:SetWidth(x0 - 10)
      lbl:ClearAllPoints() -- placed before it is measured (see placeCell)
      lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5)
      lh = math.ceil(lbl:GetStringHeight() or 0)
      lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5 - math.max(0, math.floor((rh - lh) / 2)))
    end
    local bw = math.floor((w - x0 - gap * (n - 1)) / n)
    for i, b in ipairs(btns) do
      b:SetWidth(bw)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + x0 + (i - 1) * (bw + gap), y - 4 - math.floor((rh - bh) / 2))
    end
    return math.max(rh, lh) + 9
  end, { rule = lbl and newRule(self) })
  return btns
end

-- Buttons across the row, as wide as their labels (at least def.w), wrapping to the next line when they run
-- out of width. defs = { { label, onClick, w, enabled = fn, selected = fn }, ... }. Returns the buttons.
function Body:buttons(defs)
  local btns = {}
  if not defs.noIndex then for _, d in ipairs(defs) do self:index(d.label) end end
  for i, d in ipairs(defs) do
    local b = S.Button(self.f, d.label, d.w or 120, nil, function(...)
      d.onClick(...)
      self.refresh()
    end)
    S.FitWidth(b, d.w or 120)
    btns[i] = b
    if d.enabled then self:reg(function() b:SetEnabled(d.enabled() and true or false) end) end
    if d.selected then self:reg(function() b:SetSelected(d.selected() and true or false) end) end
  end
  claim(self, btns[1])
  self:row(function(x0, y, w)
    local bh = btns[1]:GetHeight()
    local rh = math.max(S.RowH(24), bh)
    local x, line = 0, 0
    for _, b in ipairs(btns) do
      local bw = b:GetWidth()
      if x > 0 and x + bw > w then x, line = 0, line + 1 end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x0 + x, y - 4 - math.floor((rh - bh) / 2) - line * (rh + 6))
      x = x + bw + 6
    end
    return (line + 1) * (rh + 6) + 6
  end)
  return btns
end

-- One action: a button on the left (at least minW wide), a dim line on its right. note = fn() -> text, shown
-- live; enabled = fn() -> bool. Returns the button and the line.
local ACTION_MAX_W = 272 -- the longest label at the largest text size (ruRU "Measure saved data size") fits

function Body:action(text, onClick, o)
  o = o or {}
  self:index(text)
  local b = S.Button(self.f, text, o.w or 200, nil, function(...) onClick(...); self.refresh() end)
  S.FitWidth(b, o.w or 200)
  claim(self, b)
  b.natural = function()
    local fs = b.fs
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    return math.max(o.w or 200, math.ceil(w or 0) + 16)
  end
  self.actions = self.actions or {}
  self.actions[#self.actions + 1] = b
  local fs
  if o.note then
    fs = S.Text(self.f, S.FONT_SMALL, "LEFT", o.color or C.muted)
    fs:SetWordWrap(true)
    self:reg(function() fs:SetText(o.note() or "") end)
  end
  gateControl(self, b, o.enabled) -- inside a gated block (needs) the gate decides; the reg below covers the rest
  if o.enabled then self:reg(function() b:SetEnabled(o.enabled() and true or false) end) end
  self:row(function(x, y, w)
    if not b:IsShown() then return 0 end
    -- one width for every action of the section (the widest label, capped) so the notes line up
    local bw = 0
    for _, a in ipairs(self.actions) do if a:IsShown() then bw = math.max(bw, a.natural()) end end
    b:SetWidth(math.min(bw, ACTION_MAX_W, w))
    local rh = math.max(S.RowH(24), b:GetHeight())
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y - 3 - math.floor((rh - b:GetHeight()) / 2))
    if not fs then return rh + 7 end
    fs:ClearAllPoints()
    fs:SetWidth(math.max(40, w - b:GetWidth() - 14))
    fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + b:GetWidth() + 10, y - 6)
    return math.max(rh + 7, fs:GetStringHeight() + 12)
  end)
  return b, fs
end

-- A highlighted card: a gold border, a title, a line on what it does and one large button (S.ActionButton). Returns the
-- button. Its label is indexed like an action's (Body:action), so a search hit can land on it.
function Body:card(title, text, label, onClick)
  self:index(label)
  local card = CreateFrame("Frame", nil, self.f)
  card.edge = S.Border(card, C.gold)
  local head = S.Text(card, S.FONT, "LEFT", C.gold)
  head:SetWordWrap(false)
  head:SetText(title)
  local fs = S.Text(card, S.FONT_SMALL, "LEFT", C.muted)
  fs:SetWordWrap(true)
  fs:SetText(text)
  local b = S.ActionButton(card, label, 240, 32, function(...) onClick(...); self.refresh() end)
  S.FitWidth(b, 240, 32)
  claim(self, b)
  self:row(function(x, y, w)
    local inner = w - 24
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y - 4)
    card:SetWidth(w)
    head:SetWidth(inner)
    head:ClearAllPoints()
    head:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
    local hh = math.ceil(head:GetStringHeight() or 12)
    fs:SetWidth(inner)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10 - hh - 4)
    local th = math.ceil(fs:GetStringHeight() or 12)
    b.fit() -- the label's natural width each time, so a window widened again gets its full button back
    b:SetWidth(math.min(b:GetWidth(), inner))
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10 - hh - 4 - th - 10)
    local h = 10 + hh + 4 + th + 10 + b:GetHeight() + 12
    card:SetHeight(h)
    return h + 12
  end)
  return b
end

-- A cell whose button cycles through the options: a click goes to the next, a right-click to the previous, both
-- wrap. The button shows the current option and is as wide as the widest label; the label is bright when the
-- option is on, dim when it is off (offKey). options = { {key=, label=}, ... }. wide: as in addCell. help: a line for the
-- (?) beside it (Body:help; the button is btn.help). Returns the button.
function Body:cycle(text, options, get, set, offKey, wide, help)
  local n = #options
  self:index(text)
  local function index()
    local cur = get()
    for i, o in ipairs(options) do if o.key == cur then return i end end
    return 1
  end
  local btn
  btn = S.Button(self.f, options[1].label, 60, nil, function(_, mouse)
    local i = index() + (mouse == "RightButton" and -1 or 1)
    set(options[(i - 1) % n + 1].key)
    self.refresh()
  end)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  gateControl(self, btn)
  local function fit()
    local w = 0
    for _, o in ipairs(options) do
      btn.fs:SetText(o.label)
      w = math.max(w, (btn.fs.GetUnboundedStringWidth and btn.fs:GetUnboundedStringWidth() or btn.fs:GetStringWidth() or 0))
    end
    btn:SetWidth(math.ceil(w) + 24)
    btn:SetText(options[index()].label)
  end
  fit()
  S.OnTextSize(fit)
  local lbl = S.Text(self.f, S.FONT, "LEFT")
  lbl:SetWordWrap(true) -- a long label wraps under itself, the row grows
  lbl:SetText(text)
  btn:SetScript("OnEnter", function(self_)
    local tip = S.Tip(self_, "ANCHOR_RIGHT")
    if not tip then return end
    tip:Title(text)
    local cur = index()
    for i, o in ipairs(options) do
      if i == cur then tip:Line("> " .. o.label, "gold")
      else tip:Line("   " .. o.label) end
    end
    tip:Hint("click", L["next"]):Hint("right", L["previous"]):Show()
  end)
  btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  local function look()
    local on = options[index()].key ~= offKey
    btn:SetText(options[index()].label)
    btn:SetSelected(on)
    local c = on and C.text or C.dim
    lbl:SetTextColor(c[1], c[2], c[3])
  end
  self:reg(look)
  addCell(self, lbl, btn, function(c, x, y, cw)
    local rh = btn:GetHeight()
    return placeCell(self, c, x, y, cw, math.min(btn:GetWidth(), math.floor(cw * 0.5)), rh)
  end, wide)
  btn.help = self:help(help)
  return btn
end

-- A child frame whose rows lay out inside it, as one row of this body (so it can be shown, hidden, dimmed or
-- moved as one). fill(body) builds its rows. blk:setShown(bool) hides it and takes it out of the layout.
-- o.tab: the tab it is (its records name it); o.indent: px in, with a thin bar on its left (a cog's rows);
-- o.skip: as in Body:row.
function Body:block(fill, o)
  o = o or {}
  local g = CreateFrame("Frame", nil, self.f)
  g:SetSize(DEFAULT_W, 1)
  local cb = newBody(g, self.page, self.section, o.tab or self.tab, self.regs, self.records)
  cb.parent = self
  local blk = { frame = g, body = cb }
  function blk:setShown(on) g:SetShown(on) end
  if o.indent then
    local bar = g:CreateTexture(nil, "BACKGROUND")
    bar:SetWidth(2)
    bar:SetPoint("TOPLEFT", g, "TOPLEFT", 6 - o.indent, -2)
    bar:SetPoint("BOTTOMLEFT", g, "BOTTOMLEFT", 6 - o.indent, 4)
    S.SetColor(bar, C.accent, 0.4)
  end
  -- a tab starts under no sub-heading
  local under, ownTab = self.records.under, SE.TABS[self.section] and o.tab and cb.tab ~= self.tab
  if ownTab then self.records.under = nil end
  fill(cb)
  if ownTab then self.records.under = under end
  local ind = o.indent or 0
  self:row(function(x, y, w)
    if not g:IsShown() then return 0 end
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + ind, y)
    g:SetWidth(w - ind)
    cb.y0 = y
    local h = cb:relayout(w - ind, (self.lead or 0) + x + ind)
    g:SetHeight(math.max(1, h))
    return h
  end, { skip = o.skip })
  return blk
end

-- Disable the controls as well as dimming the block. Mouse wheel still scrolls the page.
function Body:gate(blk, off)
  self:reg(function()
    local dim = off()
    blk.frame:SetAlpha(dim and DIM or 1)
    for _, disable in ipairs(blk.body.disable) do disable(dim) end
  end)
end

-- Rows for a module's settings: while the module is off in Modules they dim, take no clicks and an orange line
-- above them says so, with a button that turns it on (quiet: no line, for a page that has the module's switch itself).
function Body:needs(mod, fill, tab, quiet)
  local banner = CreateFrame("Frame", nil, self.f)
  banner:SetSize(DEFAULT_W, 30)
  banner.bg = banner:CreateTexture(nil, "BACKGROUND")
  banner.bg:SetAllPoints()
  S.SetColor(banner.bg, C.orange, 0.14)
  banner.text = S.Text(banner, S.FONT_SMALL, "LEFT", C.orange)
  banner.text:SetWordWrap(true)
  banner.text:SetText(L["%s is off"]:format(A.Modules.Label(mod)))
  banner.turnOn = S.Button(banner, L["Turn on"], 70, nil, function()
    A.Modules.Set(mod, true)
    self.refresh()
  end)
  S.FitWidth(banner.turnOn, 70)
  banner.turnOn:SetPoint("RIGHT", banner, "RIGHT", -4, 0)
  banner.text:SetPoint("LEFT", banner, "LEFT", 8, 0)
  banner:Hide()
  local blk
  self:row(function(x, y, w)
    local shown = not quiet and blk.frame:IsShown() and not A.Modules.On(mod)
    banner:SetShown(shown)
    if not shown then return 0 end
    banner:ClearAllPoints()
    banner:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y)
    banner:SetWidth(w)
    banner.text:SetWidth(w - banner.turnOn:GetWidth() - 24)
    local h = math.max(30, banner.text:GetStringHeight() + 14)
    banner:SetHeight(h)
    return h + 8
  end)
  blk = self:block(fill, { tab = tab })
  self:gate(blk, function() return not A.Modules.On(mod) end)
  blk.banner = banner
  return blk
end

-- A scrolling list of at most o.rows rows (no cap on the entries): o.rowH (a compact theme scales it, but never under
-- o.minH: the tallest control of a row plus 2 px), o.make(row) builds the widgets of a row once, o.fill(row, item)
-- shows an item in it; the rows are as wide as the body. list:Set(items) refills it. The row frames are kept and reused.
function Body:list(o)
  local view = CreateFrame("ScrollFrame", nil, self.f)
  view:EnableMouseWheel(true)
  local content = CreateFrame("Frame", nil, view)
  content:SetSize(DEFAULT_W - 10, 1)
  view:SetScrollChild(content)
  local thumb = view:CreateTexture(nil, "OVERLAY")
  thumb:SetWidth(3)
  S.SetColor(thumb, C.gold, 0.6)
  local list = { frame = view, rows = {}, items = {}, page = self.page, w = DEFAULT_W }
  local page = self.page
  local function sync()
    local range = view:GetVerticalScrollRange() or 0
    local h = view:GetHeight() or 0
    if range <= 0 or h <= 0 then thumb:Hide(); return end
    local ch = content:GetHeight() or h
    local th = math.max(16, h * h / math.max(ch, h))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, -((view:GetVerticalScroll() or 0) / range) * (h - th))
    thumb:Show()
  end
  view:SetScript("OnMouseWheel", function(sf, d)
    local range = sf:GetVerticalScrollRange() or 0
    if range <= 0 then return page.wheel(d) end -- nothing to scroll here: the page scrolls
    sf:SetVerticalScroll(math.max(0, math.min(range, (sf:GetVerticalScroll() or 0) - d * list.rh)))
    sync()
  end)
  function list:Layout(w)
    w = w or self.w
    self.w = w
    local rh = math.max(S.RowH(o.rowH), o.minH or 0)
    self.rh = rh
    content:SetWidth(w - 10)
    for i, row in ipairs(self.rows) do
      row:SetSize(w - 10, rh)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * rh)
    end
    content:SetHeight(math.max(1, #self.items * rh))
    local shown = math.min(#self.items, o.rows)
    view:SetSize(w, math.max(1, shown * rh))
    local range = view:GetVerticalScrollRange() or 0
    if (view:GetVerticalScroll() or 0) > range then view:SetVerticalScroll(range) end
    sync()
    return shown * rh
  end
  function list:Set(items)
    self.items = items
    for i, item in ipairs(items) do
      local row = self.rows[i]
      if not row then
        row = CreateFrame("Frame", nil, content)
        row:SetWidth(self.w - 10)
        o.make(row)
        self.rows[i] = row
      end
      row:Show()
      o.fill(row, item, i)
    end
    for i = #items + 1, #self.rows do self.rows[i]:Hide() end
  end
  self:row(function(x, y, w)
    view:ClearAllPoints()
    view:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y - 2)
    local h = list:Layout(w)
    return h > 0 and h + 10 or 0
  end)
  return list
end

-- ## Sections -------------------------------------------------------------------

local function choices(list, text)
  local out = {}
  for _, v in ipairs(list) do out[#out + 1] = { value = v, text = text(v) } end
  return out
end

-- Turn Goblinomics mode on or off from Settings. The page stays on Settings: when the switch moved the window to
-- another page (the view's mode handler), Settings is opened again.
local function setMode(page, on)
  local was = page.frame:IsVisible()
  A.Mode.Set(on)
  if was and not page.frame:IsVisible() and page.ctx and page.ctx.Go then page.ctx.Go("settings") end
end

local function openKeyBindings()
  if Settings and Settings.OpenToCategory and Settings.KEYBINDINGS_CATEGORY_ID then
    if pcall(Settings.OpenToCategory, Settings.KEYBINDINGS_CATEGORY_ID) then return end
  end
  if KeyBindingFrame_LoadUI then pcall(KeyBindingFrame_LoadUI) end
  if KeyBindingFrame and ShowUIPanel and pcall(ShowUIPanel, KeyBindingFrame) then return end
  A.Print(L["open Game Menu > Options > Key Bindings, then AddOns > Forever Auctionator Ledger"])
end

local function bindingText(key)
  local ok, txt = pcall(GetBindingText, key)
  return (ok and txt and txt ~= "") and txt or key
end

-- Price history limits: the dropdown choices for the days, with a value typed in an older version kept choosable.
local DAY_CHOICES = { 30, 90, 180, 365, 730 }

local function dayText(d) return L["%sd"]:format(d) end

-- Apply a price history limit, or ask first when it would roll daily candles into weeks or drop weekly ones.
local function setRetention(days, weeks)
  local P = A.Prices
  days = math.max(7, math.min(3650, days))
  weeks = math.max(4, math.min(520, weeks))
  local oldDays, oldWeeks = P.CandleDays(), P.CandleWeeks()
  if days == oldDays and weeks == oldWeeks then return end
  if days < oldDays or weeks < oldWeeks then
    local pv = P.Preview(A.DB.Get(), days, weeks)
    popup("FAL_PRICE_RETENTION", string.format(
      L["Keep %d days of daily prices and %d weeks of weekly prices? This rolls %d daily candles (%d items) into weekly history and deletes %d weekly entries. Price history is not in backups. This cannot be undone."],
      days, weeks, pv.rolled, pv.items, pv.dropped), { days = days, weeks = weeks })
    return
  end
  st().candleDays, st().candleWeeks = days, weeks
end

-- The tabs of a section with SE.TABS: tab(key, fill) builds one as a block (a tab with a module is gated by it,
-- Body:needs); only the page's current tab (page:TabOf) shows. page.tabBlocks[section][key] is the block.
local function tabbed(b, page, section)
  local blocks = {}
  page.tabBlocks[section] = blocks
  b:reg(function()
    local cur = page:TabOf(section)
    for key, blk in pairs(blocks) do blk:setShown(key == cur) end
  end)
  return function(key, fill)
    local t = SE.TabDef(section, key)
    blocks[key] = t.module and b:needs(t.module, fill, key) or b:block(fill, { tab = key })
    return blocks[key]
  end
end

local function buildSections(add, page)
  -- General ---------------------------------------------------------------------
  add("general", function(b)
    local tab = tabbed(b, page, "general")
    tab("general", function(o)
      o:head(L["Mode"])
      o:key("goblinomics"):check(L["Goblinomics"], function() return A.Mode.Pro() end, function(v) setMode(page, v) end, nil, true)
      o:sub(A.Mode.ABOUT)
      o:gear(function(g)
        g:key("ahGoblinomics"):check(L["Goblinomics while the AH is open"], function() return st().ahGoblinomics == true end,
          function(v) st().ahGoblinomics = v and true or nil end, nil, true)
        g:sub(L["On while the AH is open, off when it closes.\nSwitching by hand keeps your choice."])
      end)
      o:head(L["Window"])
      local function pages()
        local list = {}
        for _, t in ipairs(UI.PAGES) do
          if t.modes.ledger and A.Modules.PageOn(t.key) then list[#list + 1] = { value = t.name, text = t.label } end
        end
        return list
      end
      local dd = o:key("defaultTab"):dropdown(L["Opens on (Ledger)"], pages, function()
        local v = st().defaultTab
        for _, t in ipairs(UI.PAGES) do
          if t.modes.ledger and A.Modules.PageOn(t.key) and t.name == UI.PageKey(v or "") then return v end
        end
        return "ledger"
      end, function(v) st().defaultTab = v end, nil, function() return not A.Mode.Pro() end)
      dd.frame.isOpensOn = true
      o:sub(L["Goblinomics always opens on the Ledger page."])
      local ranges = {}
      for _, r in ipairs(M.RANGES) do ranges[#ranges + 1] = { value = r.key, text = r.full or r.label } end
      o:key("range"):dropdown(L["Time range"], ranges, UI.Range, function(v) UI.SetRange(v); UI.ChangedNow() end)
      o:head(L["Gold counting"])
      o:key("includeTransfers"):check(L["Include transfers between my characters in gold totals"],
        function() return st().includeTransfers == true end, function(v) st().includeTransfers = v and true or nil; A.Data.Changed() end)
      o:key("flipsSameChar"):check(L["Flips: match a sale only to purchases by the same character"],
        function() return st().flipsSameChar == true end, function(v) st().flipsSameChar = v and true or nil; A.Data.Changed() end)
      o:head(L["Settings page"])
      page.expandCheck = o:key("settingsExpand"):check(L["Expand less common settings"],
        function() return st().settingsExpand == true end, function(v) st().settingsExpand = v and true or nil end)
      o:sub(L["Shows every setting behind a cog without a click."])
      o:head(L["Help"])
      o:key("whatsNewPopup"):check(L["Show what's new after an update"],
        function() return st().whatsNewPopup ~= false end, function(v) if v then st().whatsNewPopup = nil else st().whatsNewPopup = false end end)
      o:sub(L["A short list of what changed, once after each update. Off: one chat line says so instead (/fal new opens it)."])
      o:action(L["Help and what's new"], function() UI.OpenHelp() end, { w = 200,
        note = function() return L["Questions and answers, and what changed (also /fal help)."] end })
    end)
    -- One row per profile (A.Profiles.List: the active one first). Use switches live; the active row has no Use or Delete.
    tab("profiles", function(o)
      o:note(L["Each profile has its own settings.\nRecords, prices and My list are shared."])
      o:buttons({
        { label = L["New blank profile..."], w = 160, onClick = function() StaticPopup_Show("FAL_NEW_PROFILE", nil, nil, "blank") end },
        { label = L["New copy of this profile..."], w = 200, onClick = function() StaticPopup_Show("FAL_NEW_PROFILE", nil, nil, "copy") end },
        { label = L["Run setup again"], w = 130, onClick = function() UI.OpenSetup() end },
      })
      page.profileList = o:list({ rowH = 28, minH = 24, rows = 6,
        make = function(row)
          row.name = S.Text(row, S.FONT, "LEFT")
          row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
          row.name:SetWidth(240)
          row.name:SetWordWrap(false)
          row.del = S.Button(row, L["Delete"], 70, nil, function() StaticPopup_Show("FAL_DELETE_PROFILE", row.profile, nil, row.profile) end)
          row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
          row.ren = S.Button(row, L["Rename"], 70, nil, function() StaticPopup_Show("FAL_RENAME_PROFILE", row.profile, nil, row.profile) end)
          row.ren:SetPoint("RIGHT", row.del, "LEFT", -4, 0)
          row.use = S.Button(row, L["Use"], 60, nil, function() UI.SwitchProfile(row.profile) end)
          row.use:SetPoint("RIGHT", row.ren, "LEFT", -4, 0)
        end,
        fill = function(row, name, i)
          row.profile = name
          local active = name == A.Profiles.Active()
          row.name:SetText(active and (name .. "  " .. S.Color(L["(active)"], "gold")) or name)
          row.use:SetShown(not active)
          row.del:SetShown(not active)
        end })
      o:reg(function() page.profileList:Set(A.Profiles.List()) end)
    end)
  end)

  -- Look ------------------------------------------------------------------------
  add("look", function(b)
    -- the EllesmereUI skin is offered while EllesmereUI is loaded; a saved one shows (and draws) as the default without it
    local function skins()
      local out = {}
      for _, k in ipairs(A.DB.SKIN_KEYS) do
        if k ~= "ellesmere" or A.Ellesmere.Loaded() then out[#out + 1] = { value = k, text = UI.Themes[k].label } end
      end
      return out
    end
    b:key("skin"):dropdown(L["Skin"], skins, function() return A.Ellesmere.SkinName(st().skin or A.DB.DEFAULT_SKIN) end, function(v)
      st().skin = v
      if S.theme.name ~= v then S.SetTheme(v) end
    end)
    b:key("font"):segments(L["Font"], SE.FONTS, function() return SE.Font(st()) end, function(key)
      SE.SetFont(st(), key)
      S.ApplyTextSize(SE.TextOffset(st()))
      UI.RefreshSettings()
      A.Data.Changed()
    end, A.Ellesmere.Loaded)
    local scales = {}
    for _, c in ipairs(SE.SCALES) do scales[#scales + 1] = { value = c, text = string.format("%d%%", math.floor(c * 100 + 0.5)) } end
    b:key("scale"):dropdown(L["Scale"], scales, function() return SE.Scale(st()) end, function(v)
      SE.SetScale(st(), v)
      UI.ApplyScale()
    end)
    local sizes = {}
    for _, t in ipairs(SE.TEXT_SIZES) do sizes[#sizes + 1] = { key = t.key, label = t.label } end
    b:key("textSize"):segments(L["Text size"], sizes, function() return SE.TextSize(st()).key end, function(key)
      SE.SetTextSize(st(), key)
      S.ApplyTextSize(SE.TextOffset(st()))
      UI.RefreshSettings()
      A.Data.Changed()
    end)
    b:gap(6)
    b:action(L["Reset window"], function() UI.ResetWindow() end,
      { w = 140, note = function() return L["Puts the window back at its default place and size."] end })
  end)

  -- Ledger page (FAL-402): the Ledger page's layout per mode (DeskData.Layout), each a pick of two with a line on what
  -- it shows; Same layout in both modes makes it one pick.
  add("home", function(b)
    local DD = A.DeskData
    page.homeSame = b:key("homeSame"):check(L["Same layout in both modes"], function() return st().homeSame == true end,
      function(v) DD.SetSame(st(), v, A.Mode.Pro()) end, nil, true)
    local options = { { key = "simple", label = L["Simple"] }, { key = "detailed", label = L["Detailed"] } }
    page.homePicks = {}
    for _, m in ipairs({ { false, L["Ledger"], "homeLedger" }, { true, L["Goblinomics"], "homeGob" } }) do
      local pro = m[1]
      page.homePicks[m[3]] = b:key(m[3]):segments(m[2], options, function() return DD.Layout(st(), pro) end,
        function(v) DD.SetLayout(st(), pro, v) end)
    end
    b:note(L["Simple"] .. ": " .. L["Three tiles, net worth, the profit chart and where gold came from."])
    b:note(L["Detailed"] .. ": " .. L["Five tiles, wealth with held stock, sources by colour and linked hover."])
  end)

  -- Modules (both modes) --------------------------------------------------------------
  -- One switch per module (A.Modules.LIST) in three groups, each with a dim note under it: what the module is and what
  -- relies on it. A module that is on and uses one that is off adds what it loses (A.Modules.Lost), in orange; the
  -- module that is off lists what the modules on lose to it (A.Modules.Effects). A module with settings of its own
  -- links to them. Every switch is live: nothing needs a /reload.
  add("modules", function(b)
    local Mod = A.Modules
    b:own("modules")
    local NOTE_X = 22 -- the note lines up with the switch's label
    page.moduleRows = {}
    for _, g in ipairs(Mod.GROUPS) do
      b:head(g.label)
      if g.key == "tools" then
        local hint = b:note(L["Goblinomics is off."])
        local on = b:action(L["Turn Goblinomics on"], function() setMode(page, true) end, { w = 200 })
        local shown = function() return not A.Mode.Pro() end
        b:reg(function() hint:SetShown(shown()); on:SetShown(shown()) end)
        page.moduleRows.modeHint, page.moduleRows.modeButton = hint, on
      end
      for _, m in ipairs(Mod.LIST) do
        if m.group == g.key then
          b:index(m.label)
          local cb = S.Check(b.f, m.label, function()
            Mod.Set(m.key, not Mod.On(m.key))
            b.refresh()
          end, S.FONT, DEFAULT_W - 110)
          local link
          if m.settings then
            local section, tab = m.settings[1], m.settings[2]
            link = S.Button(b.f, L["Settings >"], 90, nil, function() UI.OpenSettings(section, tab) end)
            S.FitWidth(link, 90)
          end
          local note = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
          note:SetWordWrap(true)
          page.moduleRows[m.key] = { check = cb, link = link, note = note }
          b:reg(function()
            cb:SetChecked(Mod.On(m.key))
            local extra = Mod.Lost(m.key) or Mod.Effects(m.key)
            note:SetText(extra and (m.note .. "\n" .. S.Color(extra, "orange")) or m.note)
            if link then
              local target = SE.SectionKey(m.settings[1]) == m.settings[1]
              link:SetShown(target) -- a Goblinomics-only section is not there in Ledger mode
            end
          end)
          b:row(function(x, y, w)
            cb:SetWrapWidth(w - (link and (link:GetWidth() + 10) or 0))
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", b.f, "TOPLEFT", x, y)
            if link then
              link:ClearAllPoints()
              link:SetPoint("TOPRIGHT", b.f, "TOPLEFT", x + w, y - 2)
            end
            note:SetWidth(w - NOTE_X - 4)
            note:ClearAllPoints()
            note:SetPoint("TOPLEFT", b.f, "TOPLEFT", x + NOTE_X, y - cb:GetHeight())
            return cb:GetHeight() + note:GetStringHeight() + 10
          end)
        end
      end
    end
  end)

  -- Tooltips --------------------------------------------------------------------
  -- The switch at the top is the Modules page's "Item tooltip lines" (A.Modules, one source of truth): off dims the rest.
  add("tooltips", function(b)
    local Mod = A.Modules
    b:own("tooltip")
    page.tipMaster = b:check(Mod.Label("tooltip"), function() return Mod.On("tooltip") end,
      function(v) Mod.Set("tooltip", v and true or false) end, nil, true, true) -- the Modules page's search hit stands for it
    b:help(L["Off: no Ledger lines on any item tooltip. The same switch as on the Modules page."])
    -- the lines, their order, the presets and the switches around the block live in the Tooltip Editor (UI/TooltipEditor.lua):
    -- their names are indexed on the card's button (rec.via: the text a hit lands on), so a search for one lands there.
    -- The card opens the editor, as do the sidebar entry under Tooltips and /fal tooltips.
    local function via(rec) if rec then rec.via = L["Open Tooltip Editor"] end end
    for _, line in ipairs(T.LINES) do via(b:index(line.label)) end
    for _, text in ipairs({ L["Presets"], L["Last sold and last bought under Auctionator's prices"], L["Show the \"Hold <key> for more\" hint"],
      L["Game sell price line"], L["Sell verdict goes"], L["Disenchant priced at"], L["Mob and node tooltips"] }) do via(b:index(text)) end
    page.tipEditorBtn = b:card(L["Tooltip Editor"], L["Each line On, with Shift, with Alt or Off, its place in the tooltip, and presets, on a live preview."],
      L["Open Tooltip Editor"], function() UI.TooltipEditor.Open() end)
    b:needs("tooltip", function(o)
      local function tipSet(fn) return function(v) fn(T.Config(), v); IS.Invalidate() end end
      o:check(L["Ledger rows in the item tooltips of Ledger's own lists"], function() return T.Config().listRows end,
        tipSet(function(cfg, v) cfg.listRows = v end))
      o:help(L["Off: hovering an item in a Ledger list shows only that list's own tip."])
      o:head(L["Numbers"])
      local periods = {}
      for _, p in ipairs(IS.PERIODS) do
        local text = p.label
        for _, r in ipairs(M.RANGES) do if r.key == p.key then text = r.full or r.label; break end end
        periods[#periods + 1] = { value = p.key, text = text }
      end
      o:dropdown(L["Period"], periods, function() return T.Config().period end, tipSet(function(cfg, v) cfg.period = v end))
      o:help(L["The time span the lines are read over: market value, volatility, volume and your sales. Each Trend line keeps its own span: 1d, 7d or 30d."])
      -- no cog behind Period: a cell's cog and its (?) share one column, and every row here has a (?)
      o:number(L["Trend threshold (%)"], function() return T.Config().trendThreshold end,
        tipSet(function(cfg, v) cfg.trendThreshold = v end))
      o:help(L["The change in percent from which the trend reads rising or falling."])
      o:number(L["Low supply below (avg listed)"], function() return T.Config().lowSupply end,
        tipSet(function(cfg, v) cfg.lowSupply = v end))
      o:help(L["Fewer units than this on the AH, on average, count as low supply."])
    end, nil, true)
  end)

  -- Sell verdict ----------------------------------------------------------------
  -- How the AH / vendor / disenchant word on item tooltips and My Bags rows is worked out (Verdict.Settings reads these).
  add("verdict", function(b)
    local function change() A.Data.Changed() end
    -- a switch that is on unless false: off stores false, on stores nothing
    local function onCheck(key, label, help)
      b:key(key):check(label, function() return st()[key] ~= false end,
        function(v) if v then st()[key] = nil else st()[key] = false end; change() end)
      b:sub(help)
    end
    b:key("verdictMargin"):textField(L["AH must beat vendor by"],
      function() return ("%g%%"):format(st().verdictMargin or A.Verdict.DEFAULT_MARGIN) end,
      function(text)
        local v
        if text:match("^%s*$") then v = A.Verdict.DEFAULT_MARGIN
        else v = tonumber(text:match("^%s*(%d[%d%.]*)%s*%%?%s*$") or text:match("^%s*(%.%d+)%s*%%?%s*$")) end
        if not v then return end -- not a percent: the field shows the saved value again
        v = math.min(v, 1000)
        if v == A.Verdict.DEFAULT_MARGIN then v = nil end
        if v ~= st().verdictMargin then st().verdictMargin = v; change() end
      end)
    b:sub(L["The AH has to pay this much more than the vendor, after its cut and deposit, or the verdict says vendor. 0% turns the margin off: the AH wins whenever it pays even a copper more."])
    onCheck("verdictDEMargin", L["Disenchant needs the same margin"],
      L["Disenchanting also has to beat the vendor by that percent. Off: it wins whenever it pays more."])
    onCheck("verdictPriceNow", L["Price the AH at today's listings"],
      L["Sells at the usual price, but lower when Auctionator's price today is under it, by no more than that price usually swings. Off: always the usual price."])
    onCheck("verdictRelist", L["Count relisting for items that rarely sell"],
      L["When your sales or AH scans show an item sells rarely, the lost deposit counts every repost until it sells (never more than the item is worth). Off: one posting's deposit."])
    onCheck("verdictJunk", L["Grey items and white gear you never sold say vendor"],
      L["Grey items and white weapons and armor you never sold on the AH go to the vendor, whatever the AH pays. Off: they get a verdict like any other item."])
    b:head(L["Tooltips"])
    onCheck("trendSmooth", L["Trend rows ignore one-day misprices"],
      L["Compares the typical price of the first three days with the last three, and skips days priced under the vendor's, so one 1c listing does not read as +900%."])
    b:head(L["My Bags"])
    onCheck("verdictStackChance", L["My Bags: not every unit of a stack sells"],
      L["A stack's AH value counts only the units expected to sell in time. The rest are worth the vendor price when a vendor buys them. Off: every unit counts as sold."])
    b:key("bagsWaitMark"):check(L["Mark vendor items worth waiting for"],
      function() return st().bagsWaitMark == true end, function(v) st().bagsWaitMark = v and true or nil; change() end)
    b:sub(L["Adds (wait) to a My Bags row whose best way today is the vendor but whose usual AH price (the mean of its last 60 days) would pay more after the AH cut and deposit."])
  end)

  -- Chat & alerts ---------------------------------------------------------------
  add("chat", function(b)
    local ME = A.MailExpiry
    local PC = A.PriceCheck
    local tab = tabbed(b, page, "chat")
    tab("alerts", function(a)
      a:head(L["Mail"])
      a:needs("mailexpiry", function(o)
        local mailDays = {}
        for _, n in ipairs(ME.DAYS_CHOICES) do mailDays[#mailDays + 1] = { value = n, text = n == 1 and L["1d"] or L["%sd"]:format(n) } end
        o:key("mailExpiryDays"):dropdown(L["Mail warning: expiring within"], mailDays, function() return ME.Days(st()) end,
          function(v) st().mailExpiryDays = v end)
      end)
      a:key("mailSummary"):check(L["Summary after collecting mail"],
        function() return A.MailSummary.Enabled(st()) end, function(v) st().mailSummary = v and true or false end, nil, true)
      a:gear(function(g)
        g:key("mailToastPos"):action(L["Reset the summary's position"], function() UI.MailToast.ResetPosition() end, { w = 200 })
      end)
      a:head(L["Auction cards"])
      local AL = A.Alerts
      a:key("alertSold"):check(L["Card when a posting sells"],
        function() return AL.Enabled(st(), "sold") end, function(v) st().alertSold = v and true or false end, nil, true)
      a:key("alertWon"):check(L["Card when you win an auction"],
        function() return AL.Enabled(st(), "won") end, function(v) st().alertWon = v and true or false end, nil, true)
      a:key("alertUndercut"):check(L["Card when a scan at the AH finds you undercut"],
        function() return AL.Enabled(st(), "undercut") end, function(v) st().alertUndercut = v and true or false end, nil, true)
      a:key("alertSound"):check(L["Sound with each card"],
        function() return AL.SoundOn(st()) end, function(v) st().alertSound = v and true or false end, nil, true)
      a:gear(function(g)
        g:key("alertPos"):action(L["Reset the cards' position"], function() UI.AlertCard.ResetPosition() end, { w = 200 })
      end)
      a:head(L["Undercut"])
      a:needs("ahpanel", function(o)
        o:key("cancelSkipsLeave"):check(L["Cancel undercut skips ones better left up"],
          function() return A.UndercutScan.SkipsLeave() end, function(v) st().cancelSkipsLeave = v and true or nil; UI.RefreshAHPanel() end)
        o:note(L["The Undercut tab weighs each cancel: the deposit it loses and the new one against what a repost earns.\nOff: Cancel undercut still takes the biggest undercut first."])
      end)
      a:head(L["Drops"])
      a:key("alertDrop"):check(L["Card when you loot a valuable drop"],
        function() return AL.Enabled(st(), "drop") end, function(v) st().alertDrop = v and true or false end, nil, true)
      a:key("alertDropMin"):dropdown(L["Valuable from"], choices(AL.DROP_MINS, A.Util.CoinsShort),
        function() return AL.DropMin(st()) end, function(v) st().alertDropMin = v end, A.Util.CoinsShort,
        function() return AL.Enabled(st(), "drop") end)
      a:help(L["A drop worth this much or more gets a card: its count at today's AH value after the cut, else its vendor price."])
      a:head(L["Deals"])
      a:needs("sniper", function(o)
        o:key("dealChime"):check(L["Chime on a new deal at the AH"],
          function() return A.Chime.Enabled(st()) end, function(v) st().dealChime = v and true or false end, nil, true)
        o:gear(function(g)
          g:key("flashOnDeal"):check(L["Flash the taskbar icon with the chime"],
            function() return A.Chime.FlashOn(st()) end, function(v) st().flashOnDeal = v and true or nil end, nil, true)
        end)
      end)
      a:head(L["Windows"])
      local WF = UI.WindowFade
      a:key("fadeMoving"):check(L["Fade Ledger windows while your character moves"],
        function() return WF.Enabled(st()) end, function(v) st().fadeMoving = v and true or nil; WF.Update() end)
      a:gear(function(g)
        g:key("fadeMovingPct"):dropdown(L["Opacity while moving"], choices(WF.PCT_CHOICES, function(n) return n .. "%" end),
          function() return WF.Pct(st()) end, function(v) st().fadeMovingPct = v; WF.Update() end)
      end)
      a:head(L["Bags"])
      local BB = A.BagBadges
      a:needs("bags", function(o)
        o:key("bagBadges"):check(L["Sell badges on bag items (/fal badges on | off)"],
          function() return BB.Enabled(st()) end, function(v) st().bagBadges = v and true or nil; BB.Apply() end)
        o:sub(L["AH: post it on the AH (BW at the Blackwater AH), DE: disenchant, V: vendor, K: keep. The way the Bags page sells it."])
        o:gear(function(g)
          g:key("bagBadgeCorner"):dropdown(L["Badge corner"], choices(BB.CORNERS, function(c) return BB.CORNER_LABEL[c] end),
            function() return BB.Corner(st()) end, function(v) st().bagBadgeCorner = v; BB.Apply() end)
          g:help(L["Baganator puts the badge in this corner the first time it sees it; after that, its own corner settings decide."])
        end)
      end)
      a:head(L["Price checks"])
      a:key("priceCheck"):check(L["Answer !pc price checks in chat (/fal pc on | off)"],
        function() return PC.Enabled(st()) end, function(v) st().priceCheck = v and true or nil end)
      a:gear(function(g)
        g:own("priceCheckChannels")
        for _, ch in ipairs({ { "whisper", L["Whispers"] }, { "party", L["Party"] }, { "raid", L["Raid"] }, { "guild", L["Guild"] } }) do
          g:check(ch[2], function() return PC.ChannelOn(st(), ch[1]) end,
            function(v) PC.SetChannel(st(), ch[1], v) end, function() return PC.Enabled(st()) end)
        end
      end)
      a:head(L["Debug"])
      a:key("debug"):check(L["Debug messages in chat (/fal log lists them either way)"],
        function() return st().debug == true end, function(v) st().debug = v and true or false end, nil, true)
    end)
    tab("mail", function(o)
      local MH = A.MailHelper
      o:note(L["At the mailbox, a panel beside Send Mail fills a mail to each category's alt. You press Send.\nAn item is in a category when your bag addon's category name holds the word (Bagnon: a rule)."])
      local function alts()
        local list = { { value = "", text = L["None"] } }
        for _, name in ipairs(MH.Alts(A.DB.Get())) do list[#list + 1] = { value = name, text = MH.ClassName(name) } end
        return list
      end
      for i, rt in ipairs(MH.ROUTES) do
        if i == 1 then o:key("mailRoutes") end
        o:textField(rt.label .. " category word", function() return MH.Word(i) end,
          function(v) MH.SetWord(i, v); UI.RefreshMailHelper() end)
        o:dropdown(rt.label .. " items go to", alts, function() return MH.Alt(i) or "" end,
          function(v) MH.SetAlt(i, v); UI.RefreshMailHelper() end)
      end
      o:key("mailNoFallback"):check(L["With no bag addon, use the sell verdict (AH alt or enchanter)"],
        function() return MH.Fallback() end, function(v) MH.SetFallback(v); UI.RefreshMailHelper() end, nil, true)
      local foundNote = o:sub("")
      o:reg(function()
        local src = MH.Source()
        foundNote:SetText(src and L["Found: %s."]:format(MH.SOURCE_LABEL[src]) or L["No bag addon found (BetterBags, Baganator or Bagnon)."])
      end)
      o:key("mailGold"):check(L["Take gold button beside the Inbox"],
        function() return MH.GoldOn() end, function(v) MH.SetGoldOn(v); UI.UpdateMailHelper() end, nil, true)
      o:gear(function(g)
        g:action(L["Reset Take gold position"], function() UI.ResetMailGoldPosition() end,
          { w = 200, note = function() return L["Back beside the mail frame"] end })
      end)
      o:action(L["Reset panel position"], function() UI.ResetMailHelperPosition() end,
        { w = 200, note = function() return L["Back beside the mail frame"] end })
    end)
    tab("de", function(o)
      local DHP = A.DEHelper
      o:key("deEpics"):check(L["Include epics (purple items)"],
        function() return DHP.Epics() end, function(v) DHP.SetEpics(v); UI.RefreshDisenchant() end)
      o:key("deSoulUnusable"):check(L["Include soulbound items this character cannot use"],
        function() return DHP.SoulUnusable() end, function(v) DHP.SetSoulUnusable(v); UI.RefreshDisenchant() end)
      o:key("deSkipSold"):check(L["Leave out items worth more sold than disenchanted"],
        function() return DHP.SkipSold() end, function(v) DHP.SetSkipSold(v); UI.RefreshDisenchant() end)
      o:key("deAfterMail"):check(L["Open the Disenchant helper when you close the mailbox"],
        function() return DHP.AfterMail() end, function(v) DHP.SetAfterMail(v) end)
      o:note(L["Never offered: equipped gear, equipment sets, kept, ignored and account-bound items.\nOne press, one Disenchant, out of combat."])
    end)
  end)

  -- Goblinomics (listed only in Goblinomics mode): the minimum deal profit above six tabs
  add("goblinomics", function(b)
    b:key("dealMinProfit"):textField(L["Min profit"],
      function() local v = A.Market.MinDealProfit(st()); return v > 0 and A.Util.PlainMoney(v) or "" end,
      function(text)
        local v = text:match("^%s*$") and 0 or A.Cost.ParseMoney(text)
        if not v then return end -- not an amount: the field shows the saved value again
        v = v >= 1 and v < 1e12 and v or nil -- Market.MinDealProfit reads 1e12 and over as off: store it as off
        if v ~= st().dealMinProfit then st().dealMinProfit = v; A.Data.Changed() end
      end, true)
    b:sub(L["Deals that make less are hidden and left out of Plan.\nSniper counts the whole stack, crafts one craft, other deals one item.\nType 50s, 2g or 1g 50s; empty shows every deal."])
    b:gap(6)
    local tab = tabbed(b, page, "goblinomics")
    page.goblinBlocks = page.tabBlocks.goblinomics

    tab("sniper", function(g)
      local snipePcts = {}
      for _, v in ipairs(UI.SNIPER_PCT_CHOICES) do snipePcts[#snipePcts + 1] = { value = v, text = string.format("%.0f%%", v * 100) } end
      g:key("sniperDefaultPct"):dropdown(L["Default buy price (% of market value)"], snipePcts, function() return A.Sniper.DefaultPct() end,
        function(v) st().sniperDefaultPct = v; A.Data.Changed() end, function(v) return string.format("%.0f%%", v * 100) end)
      local budgets = { { value = 0, text = L["Gold on hand"] } }
      for _, gold in ipairs({ 100, 500, 1000, 5000, 10000, 50000 }) do budgets[#budgets + 1] = { value = gold * 10000, text = gold .. "g" } end
      g:key("sniperBudget"):dropdown(L["Sniper budget"], budgets, function() return st().sniperBudget or 0 end,
        function(v) st().sniperBudget = v > 0 and v or nil; A.Data.Changed() end, A.Util.CoinsShort)
      local ages = { { value = 0, text = L["Never"] } }
      for _, d in ipairs({ 1, 2, 3, 7, 14 }) do ages[#ages + 1] = { value = d, text = (d == 1 and L["%s day"] or L["%sd"]):format(d) } end
      g:key("sniperMaxAgeDays"):dropdown(L["My list: max price age"], ages, function() return A.Sniper.MaxAgeDays() end,
        function(v) st().sniperMaxAgeDays = v; A.Data.Changed() end)
      g:key("sniperShowRisky"):check(L["Show low-trust listings"],
        function() return A.Trust.ShowRisky(st()) end, function(v) st().sniperShowRisky = v or nil; A.Data.Changed() end)
      g:key("sniperWheel"):check(L["Mouse wheel over the results buys (up) or skips (down)"],
        function() return st().sniperWheel == true end,
        function(v) st().sniperWheel = v and true or false; A.Data.Changed() end)
      -- Buy guards (Ledger/Sniper.lua): a money field stores copper, empty = off (cap) or none (reserve)
      local function moneyField(body, key, text, default)
        body:key(key):textField(text,
          function() local v = st()[key]; if type(v) ~= "number" then v = default end; return v and v >= 1 and A.Util.PlainMoney(v) or "" end,
          function(txt)
            local v = txt:match("^%s*$") and 0 or A.Cost.ParseMoney(txt)
            if not v then return end -- not an amount: the field shows the saved value again
            v = v >= 1 and v < 1e12 and v or nil
            if v ~= st()[key] then st()[key] = v; A.Data.Changed() end
          end)
      end
      g:head(L["Buy safety"])
      g:key("sniperAfford"):check(L["Check available gold before buying"],
        function() return A.Sniper.AffordOn() end, function(v) st().sniperAfford = v and true or false; A.Data.Changed() end)
      g:gear(function(m)
        moneyField(m, "sniperReserve", L["Reserve (never spend below this)"])
        moneyField(m, "sniperSpendCap", L["Most to spend on one purchase"])
        m:note(L["Type 50s, 2g or 1g 50s. Blank: none.\nA reserve applies even with the gold check off."])
      end)
      g:key("sniperBagCheck"):check(L["Don't start a buy if its stacks won't fit in your bags"],
        function() return A.Sniper.BagCheckOn() end, function(v) st().sniperBagCheck = v and true or false; A.Data.Changed() end)
      local asks = {
        { value = "always", text = L["Always"] },
        { value = "above", text = L["Above an amount"] },
        { value = "rise", text = L["Only when the price went up"] },
      }
      g:key("sniperAsk"):dropdown(L["Ask before paying"], asks, function() return A.Sniper.AskMode() end,
        function(v) st().sniperAsk = v; A.Data.Changed() end, nil, nil, true)
      g:gear(function(m)
        moneyField(m, "sniperAskAbove", L["Ask above (when asking above an amount)"], A.Sniper.DEFAULT_ASK_ABOVE)
      end)
      g:note(L["Nothing is paid until you press Buy in the confirmation window.\nA price over Buy at always asks."])
    end)

    tab("picks", function(g)
      local Picks = A.SniperPicks
      g:key("sniperMinVolume"):dropdown(L["Min listed per day"], choices(Picks.VOLUME_CHOICES, tostring),
        function() return Picks.MinVolume(st()) end, function(v) st().sniperMinVolume = v; A.Data.Changed() end)
      local T = A.Targets
      g:dropdown(L["Default target (items with no target)"], choices(T.CAP_CHOICES, function(v) return v == 0 and L["Off"] or tostring(v) end),
        function() return T.Cap(A.DB.Get()) end, function(v) T.SetCap(A.DB.Get(), v) end)
      g:key("sniperScanTop"):dropdown(L["Deals searched per scan"], choices(Picks.SCAN_CHOICES, tostring),
        function() return Picks.ScanTop(st()) end, function(v) st().sniperScanTop = v; A.Data.Changed() end)
    end)

    tab("crafts", function(g)
      local batches = {}
      for _, n in ipairs(A.Crafting.BATCHES) do batches[#batches + 1] = { value = n, text = tostring(n) } end
      g:key("craftBatch"):dropdown(L["Crafts per Auctionator List"], batches, function() return A.Crafting.Batch(st()) end,
        function(v) st().craftBatch = v; A.Data.Changed() end)
      g:key("craftMinProfit"):dropdown(L["Min profit"], choices(A.Crafting.MIN_PROFITS, function(v) return v == 0 and L["Any"] or A.Util.CoinsShort(v) end),
        function() return A.Crafting.MinProfit(st()) end, function(v) st().craftMinProfit = v > 0 and v or nil; A.Data.Changed() end, A.Util.CoinsShort)
    end)

    tab("vendor", function(g)
      local margins = {}
      for _, v in ipairs(A.VendorDeals.MARGIN_CHOICES) do margins[#margins + 1] = { value = v, text = string.format("%.0f%%", v * 100) } end
      g:key("vendorMargin"):dropdown(L["Use-then-vendor margin"], margins, function() return A.VendorDeals.Margin() end,
        function(v) st().vendorMargin = v; A.Data.Changed() end, function(v) return string.format("%.0f%%", v * 100) end)
      g:key("vendorGear"):check(L["List gear to use then vendor"], function() return A.VendorDeals.GearOn() end,
        function(v) st().vendorGear = v and true or false; A.Data.Changed() end)
    end)
  end)

  -- Characters & tags: one tab per list -------------------------------------------
  add("people", function(outer)
    local tab = tabbed(outer, page, "people")
    tab("chars", function(b)
      b:note(L["Ticked characters are ignored in totals, lists and tooltips. Their records stay saved."])
      b:own("ignoredChars")
      local chars = b:list({ rowH = 24, minH = 22, rows = 8,
        make = function(row)
          row.cb = S.Check(row, "", function(self2)
            local on = not self2:GetChecked()
            self2:SetChecked(on)
            Q.SetIgnored(st(), self2.char, on)
            A.Data.Changed()
          end)
          row.cb:SetPoint("LEFT", row, "LEFT", 0, 0)
        end,
        fill = function(row, ch)
          row.cb:SetLabel(ch)
          row.cb.char = ch
          row.cb:SetChecked(Q.IsIgnored(ch))
        end })
      local charsNote = b:note("")
      page.charList = chars
      b:reg(function()
        local all = Q.Chars(A.DB.Get())
        chars:Set(all)
        charsNote:SetText(#all == 0 and L["No characters recorded yet."] or "")
      end)
    end)

    tab("tags", function(b)
      b:note(L["Tag items from Stats > By item (right-click a row).\nEach tag gets its own totals on Stats."])
      b:action(L["New tag..."], function() StaticPopup_Show("FAL_NEW_TAG") end, { w = 140 })
      local tags = b:list({ rowH = 28, minH = 24, rows = 6,
        make = function(row)
          row.name = S.Text(row, S.FONT, "LEFT")
          row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
          row.name:SetWidth(200)
          row.count = S.Text(row, S.FONT_SMALL, "LEFT", C.muted)
          row.count:SetPoint("LEFT", row, "LEFT", 210, 0)
          row.count:SetWidth(80)
          row.del = S.Button(row, L["Delete"], 70, nil, function() StaticPopup_Show("FAL_DELETE_TAG", row.tag, nil, row.tag) end)
          row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
          row.ren = S.Button(row, L["Rename"], 70, nil, function() StaticPopup_Show("FAL_RENAME_TAG", row.tag, nil, row.tag) end)
          row.ren:SetPoint("RIGHT", row.del, "LEFT", -4, 0)
        end,
        fill = function(row, tag)
          row.tag = tag
          row.name:SetText(tag)
          local n = A.Tags.Count(A.DB.Get(), tag)
          row.count:SetText((n == 1 and L["%s item"] or L["%s items"]):format(n))
        end })
      local tagsNote = b:note("")
      page.tagList = tags
      b:reg(function()
        local all = A.Tags.List(A.DB.Get())
        tags:Set(all)
        tagsNote:SetText(#all == 0 and L["No tags yet."] or "")
      end)
    end)

    tab("groups", function(b)
      b:note(L["Groups sort your watched items on the Market page.\nDeleting a group moves its items to Ungrouped."])
      b:own("watchGroups")
      b:action(L["New group..."], function() StaticPopup_Show("FAL_NEW_GROUP") end, { w = 140 })
      local groups = b:list({ rowH = 28, minH = 24, rows = 6,
        make = function(row)
          row.name = S.Text(row, S.FONT, "LEFT")
          row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
          row.name:SetWidth(200)
          row.count = S.Text(row, S.FONT_SMALL, "LEFT", C.muted)
          row.count:SetPoint("LEFT", row, "LEFT", 210, 0)
          row.count:SetWidth(80)
          row.del = S.Button(row, L["Delete"], 70, nil, function()
            StaticPopup_Show("FAL_DELETE_GROUP", A.Watch.GroupName(row.group), nil, { id = row.group.id })
          end)
          row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
          row.ren = S.Button(row, L["Rename"], 70, nil, function()
            StaticPopup_Show("FAL_RENAME_GROUP", row.group.name, nil, { id = row.group.id })
          end)
          row.ren:SetPoint("RIGHT", row.del, "LEFT", -4, 0)
        end,
        fill = function(row, g)
          row.group = g
          row.name:SetText(A.Watch.GroupName(g))
          local n = #(g.items or {})
          row.count:SetText((n == 1 and L["%s item"] or L["%s items"]):format(n))
          local fixed = g.id == "ungrouped" -- Ungrouped keeps its name and cannot be deleted
          row.ren:SetShown(not fixed)
          row.del:SetShown(not fixed)
        end })
      page.groupList = groups
      b:reg(function() groups:Set(A.Watch.Groups(st())) end)
    end)

    -- Kept (Ledger/Kept.lua) and ignored (Ledger/IgnoredItems.lua) items: one row per item with when it was marked and
    -- Remove; Clear all asks first (a popup, Core/Settings.lua).
    local function markList(key, blurb, field, marks, clearLabel, popup, none)
      local list
      tab(key, function(b)
        b:note(blurb)
        list = b:list({ rowH = 26, minH = 24, rows = 8,
          make = function(row)
            row.icon = S.Icon(row, 18)
            row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
            row.name = S.Text(row, S.FONT, "LEFT")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetWidth(240)
            row.when = S.Text(row, S.FONT_SMALL, "LEFT", C.muted)
            row.when:SetPoint("LEFT", row, "LEFT", 290, 0)
            row.when:SetWidth(110)
            row.del = S.Button(row, L["Remove"], 70, nil, function() marks.Set(A.DB.Get(), row.id, false) end)
            row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
          end,
          fill = function(row, id)
            row.id = id
            row.icon:Set(id)
            local name = A.Market.NameOf(id)
            if not name then A.Market.RequestName(id) end
            row.name:SetText(S.ItemName(name or L["item %s"]:format(id), id))
            local t = A.DB.Get()[field][id]
            row.when:SetText(type(t) == "number" and L["marked %s"]:format(A.Util.Ago(time() - t)) or "")
          end })
        local empty = b:note("")
        b:reg(function()
          local all = marks.List(A.DB.Get())
          list:Set(all)
          empty:SetText(#all == 0 and none or "")
        end)
        b:action(clearLabel, function()
          local n = #list.items
          if n > 0 and StaticPopup_Show then StaticPopup_Show(popup, tostring(n)) end
        end, { w = 140, enabled = function() return #list.items > 0 end })
      end)
      return list
    end
    page.keptList = markList("kept",
      L["Never suggested for sale.\nRight-click an item, or /fal kept <item>."],
      "kept", A.Kept, L["Clear all kept items..."], "FAL_CLEAR_KEPT", L["No kept items."])
    page.ignoredList = markList("ignored",
      L["Hidden from tool lists and advice.\nRight-click a row, or /fal ignore <item>."],
      "ignoredItems", A.IgnoredItems, L["Clear all ignored items..."], "FAL_CLEAR_IGNORED", L["No ignored items."])
  end)

  -- Data & backups: the counts above five tabs -------------------------------------
  add("data", function(outer)
    local b = outer
    -- The counts, the backup info and the price status walk big tables: each is recomputed only when its own
    -- stamp moves (the data version, the backups' times, the price recorder's passes), not on every refresh.
    local memo = {}
    local function cached(name, stamp, build)
      local m = memo[name]
      if not m or m.stamp ~= stamp then m = { stamp = stamp, v = build() }; memo[name] = m end
      return m.v
    end
    local counts = b:note("")
    b:reg(function()
      local db = A.DB.Get()
      counts:SetText(cached("counts", tostring(db) .. ":" .. A.Data.version .. ":" .. (db.nextId or 0), function()
        local np = 0
        for _ in pairs(db.postings) do np = np + 1 end
        local text = string.format(L["%d postings, %d sales, %d purchases, %d failures"], np, #db.sales,
          #db.purchases, #db.failures)
        local ar = A.Archive.Counts(db)
        if ar.sales + ar.purchases + ar.failures + ar.postings > 0 then
          text = text .. "\n" .. string.format(L["Archived: %d postings, %d sales, %d purchases, %d failures"], ar.postings,
            ar.sales, ar.purchases, ar.failures)
        end
        return text
      end))
    end)
    local tab = tabbed(outer, page, "data")
    tab("export", function(b)
      b:action(L["Export string..."], function()
        UI.ShowExport(A.Export.Build(A.DB.Get(), time()), L["Export string (Ctrl+C to copy)"])
      end, { note = function() return L["Records and settings as one text (/fal export)."] end })
      local function csvTarget()
        local view = UI.ActiveView()
        if view then return view:ExportPage() end
      end
      b:action(L["Export CSV..."], function()
        local view = UI.ActiveView()
        if view then view:Export() end
      end, { enabled = function() return csvTarget() ~= nil end,
        note = function()
          local _, label = csvTarget()
          return label and L["Exports the %s table."]:format(label) or L["Needs a page with a table"]
        end })
    end)

    tab("import", function(b)
      b:action(L["Import string..."], function() UI.ShowDataImport() end,
        { note = function() return L["Merges or replaces, after a safety copy (/fal import string)."] end })
      local ap = b:action(L["Import Auctionator history"], function() A.AuctionatorPosts.Run() end, {
        enabled = function() return A.AuctionatorPosts.Available() and not A.AuctionatorPosts.running end,
        note = function() return L["Auctionator's past postings, for price history and post hints."] end })
      ap:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        local ok, why = A.AuctionatorPosts.Available()
        local tip = S.Tip(self, "ANCHOR_RIGHT"):Title(L["Import posting history"], "gold")
          :Line(L["Adds Auctionator's past postings to yours.\nTheir outcome is unknown, so sale rates and expiries skip them."], "white", true)
        if not ok then tip:Line(why, "red", true) end
        tip:Show()
      end)
      ap:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      b:action(L["Import Journalator history"], function() A.JImport.Run() end, {
        enabled = function() return A.JImport.Available() and not A.JImport.running end,
        note = function()
          return A.JImport.Available() and S.Color(L["Journalator found."], "green") .. " " .. L["Imports its auction history."]
            or L["Journalator not found. Imports its auction history when it is installed."]
        end })
      b:action(L["Import TSM CSV..."], function() UI.ShowTSMImport() end,
        { note = function() return L["Paste a CSV export; TradeSkillMaster itself is not needed."] end })
      local undo = b:action(L["Undo last import"], function() A.ImportLog.RequestUndo() end, {
        enabled = function() return A.ImportLog.Last(A.DB.Get()) ~= nil end,
        note = function()
          local last = A.ImportLog.Last(A.DB.Get())
          return last and L["Last import: %s. Undo removes the records it added."]:format(A.ImportLog.Describe(last))
            or L["No import to undo. Records imported by older versions cannot be undone."]
        end })
      page.undoButton = undo
    end)

    tab("backups", function(b)
      local copies
      local function backupInfo()
        local bak = type(AHLEDGER_BAK) == "table" and AHLEDGER_BAK or {}
        local stamp = A.Data.version .. ":" .. tostring(bak.prev and bak.prev.t) .. ":" .. tostring(bak.safety and bak.safety.t)
        return cached("backups", stamp, A.DB.BackupInfo)
      end
      b:reg(function() copies = backupInfo() end)
      local function copyDetails(e)
        return string.format(L["%s, %s, %d records"], date("%Y-%m-%d %H:%M", e.t or 0), e.reason or L["no reason noted"],
          e.counts and e.counts.total or 0)
      end
      local function restore(which, name)
        return function()
          local e = backupInfo()[which]
          if not e then return end
          local keep = which == "safety" and L["The records and settings now in the Ledger are not kept."]
            or L["The records and settings now in the Ledger go to the safety copy first."]
          popup("FAL_RESTORE_BACKUP", string.format(L["Restore the %s (%s)? It replaces all records and settings. Price history and inventory are kept. %s"], name, copyDetails(e), keep), which)
        end
      end
      page.restoreButtons = {}
      page.restoreButtons.safety = b:action(L["Restore safety copy..."], restore("safety", L["safety copy"]), {
        enabled = function() return copies.safety ~= nil end,
        note = function() return copies.safety and L["Safety copy: %s"]:format(copyDetails(copies.safety)) or L["No safety copy yet."] end })
      page.restoreButtons.prev = b:action(L["Restore previous session..."], restore("prev", L["previous-session copy"]), {
        enabled = function() return copies.prev ~= nil end,
        note = function() return copies.prev and L["Previous session: %s"]:format(copyDetails(copies.prev)) or L["No previous session copy yet."] end })
      b:note(L["A safety copy is taken before a restore, a replacing import, /fal reset or an erase.\nSettings resets keep their own copy (Danger tab)."])

      b:head(L["Archive"])
      local arch = {}
      for _, m in ipairs(A.Archive.CHOICES) do
        arch[#arch + 1] = { value = m, text = m == 0 and L["Never"] or L["%s months"]:format(m) }
      end
      b:key("archiveMonths"):dropdown(L["Archive records older than"], arch, function() return A.Archive.Setting(st()) end,
        function(v)
          if v == 0 then st().archiveMonths = nil; return end
          popup("FAL_ARCHIVE", tostring(v), v)
        end)
      b:note(L["Archived records still count in totals, lists and charts."])
      b:action(L["Restore archived records"], function() A.Archive.Restore(A.DB.Get()) end, { w = 200 })
    end)

    tab("prices", function(b)
      b:key("recordPrices"):check(L["Record prices after each Auctionator scan"],
        function() return st().recordPrices ~= false end, function(v) st().recordPrices = v end)
      b:gear(function(g)
        g:key("recordAllPrices"):check(L["Record every Auctionator item"],
          function() return st().recordAllPrices == true end, function(v) st().recordAllPrices = v end,
          function() return st().recordPrices ~= false end)
        g:sub(A.DB.RecordAllWarning(), C.orange)
      end)
      b:key("candleDays"):dropdown(L["Days to keep price candles"], function()
        local list, have = {}, A.Prices.CandleDays()
        local listed = false
        for _, d in ipairs(DAY_CHOICES) do list[#list + 1] = { value = d, text = dayText(d) }; if d == have then listed = true end end
        if not listed then -- a value typed in an older version stays choosable
          list[#list + 1] = { value = have, text = dayText(have) }
          table.sort(list, function(a, c) return a.value < c.value end)
        end
        return list
      end, function() return A.Prices.CandleDays() end, function(v) setRetention(v, A.Prices.CandleWeeks()) end)
      b:gear(function(g)
        g:key("candleWeeks"):number(L["Weeks to keep weekly history"], function() return A.Prices.CandleWeeks() end,
          function(v) setRetention(A.Prices.CandleDays(), v) end)
      end)
      local status = b:note("")
      b:reg(function()
        local ps = A.Prices.state
        local p = cached("prices", table.concat({ tostring(A.DB.Get()), ps.passes, tostring(ps.lastT), tostring(ps.running),
          A.Prices.CandleDays(), A.Prices.CandleWeeks() }, ":"), A.Prices.Status)
        local s = string.format(L["Price history: %d items, %d daily candles."], p.items, p.candles)
        if p.lastT then
          s = s .. " " .. L["Last updated %s."]:format(A.Util.Ago(time() - p.lastT))
        else
          s = s .. " " .. L["No update yet this session (it runs after an Auctionator scan)."]
        end
        if not A.Prices.registered then s = s .. " " .. L["Auctionator hook not registered."] end
        status:SetText(s)
      end)

      b:head(L["Size"])
      local sizes = b:note(L["Saved data size: press Measure."])
      b:action(L["Measure saved data size"], function()
        sizes:SetText(L["Estimated SavedVariables size (a sample of each part, not exact):"] .. "\n" ..
          table.concat(A.Export.SizeLines(A.Export.Size(A.DB.Get(), AHLEDGER_BAK)), "\n"))
      end, { w = 200 })
    end)

    tab("danger", function(b)
      b:action(L["Reset settings..."], function() UI.ShowReset(false) end,
        { w = 200, note = function() return L["Back to defaults. Keeps what you made, like watch groups."] end })
      b:action(L["Reset everything I made..."], function() UI.ShowReset(true) end,
        { w = 200, note = function() return L["Back to defaults and clears what you made; setup runs again.\nRecords and price history are kept."] end })
      local undo, undoNote = b:action(L["Restore settings from before the reset"], function()
        local _, msg = UI.RestoreReset()
        if msg then A.Print(msg) end
      end, { w = 200, note = function()
        local u = A.Settings.UndoInfo()
        return u and L["Puts back the settings of profile %s as they were %s ago. Records are not touched."]:format(u.profile, A.Util.Ago(time() - u.t)) or ""
      end })
      b:reg(function() local on = A.Settings.UndoInfo() ~= nil; undo:SetShown(on); undoNote:SetShown(on) end)
      b:action(L["Erase all records..."], function() StaticPopup_Show("FAL_ERASE_ALL") end,
        { w = 200, note = function() return L["A safety copy is kept (see the Backups tab)."] end })
    end)
  end)

  -- Integrations ----------------------------------------------------------------
  -- Every addon the Ledger works with while you play. The one-time imports are in Data & backups.
  add("integrations", function(b)
    -- Addon heading: name on the left, its state on the right (Loaded and its version, Disabled or Not installed) with a
    -- button left of it for each place its settings live (links: { text, section, tab, module the place needs }; one whose
    -- module is off is hidden), a muted line on what we use it for.
    local function addon(title, name, uses, links, loadedExtra)
      local head = S.Heading(b.f, "", "section", { rule = false })
      head:SetText(title)
      b:index(title)
      local state = S.Text(b.f, S.FONT, "RIGHT")
      b:reg(function()
        local s, version = SE.AddonStatus(name, loadedExtra)
        local text, color = L["Not installed"], C.muted
        if s == "loaded" then text, color = L["Loaded"] .. (version and (" " .. version) or ""), C.green
        elseif s == "installed" then text, color = L["Disabled"], C.orange end
        state:SetText(text)
        state:SetTextColor(color[1], color[2], color[3])
      end)
      local btns = {}
      for i, l in ipairs(links or {}) do
        btns[i] = { button = UI.SettingsLink(b.f, l[1], l[2], l[3]), module = l[4] }
      end
      if #btns > 0 then
        b:reg(function() -- right to left from the state, skipping a link whose module is off
          local after = state
          for _, k in ipairs(btns) do
            local on = not k.module or A.Modules.On(k.module)
            k.button:SetShown(on)
            if on then
              k.button:ClearAllPoints()
              k.button:SetPoint("RIGHT", after, "LEFT", after == state and -12 or -6, 0)
              after = k.button
            end
          end
        end)
      end
      b:row(function(x, y, w)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", b.f, "TOPLEFT", x + 2, y)
        state:ClearAllPoints()
        state:SetPoint("TOPRIGHT", b.f, "TOPLEFT", x + w - 2, y - 1)
        return 22
      end)
      b:note(uses)
      local out = { head, state }
      for i, k in ipairs(btns) do out[2 + i] = k.button end
      return out
    end
    -- Use <addon>: on unless the key is false; off, its adapter reads nothing (Integration/SkillUp.lua, Polestar.lua).
    local function use(key, label, changed)
      b:key(key):check(label, function() return st()[key] ~= false end, function(v)
        if v then st()[key] = nil else st()[key] = false end
        if changed then changed() end
        local SA = A.SellAdvisor
        if SA and SA.Request then SA.Request() end
        A.Data.Changed()
      end)
      b:sub(L["Off: the Ledger reads nothing from it, as if it were not installed."])
    end

    local badges = { L["Bag badges"], "chat", "alerts", "bags" }
    local mail = { L["Mail helper"], "chat", "mail", "mailhelper" }
    page.addons = {}
    page.addons.auctionator = addon("Auctionator", "Auctionator", L["Required. Prices, price history and Auctionator Lists."], nil,
      function() return A.History and A.History.Available() end)
    b:gap(6)
    page.addons.skillup = addon("SkillUp Forever", "SkillUpForever",
      L["Optional. Trainer skill levels and fees, skill-up colours, what your alts know and the reagents of your tracked routes."])
    use("useSkillUp", L["Use SkillUp Forever"], function() A.SkillUp.Reset() end)
    b:gap(6)
    page.addons.polestar = addon("Polestar", "Polestar",
      L["Optional. Keeps items your quests and guide still need off the sell lists; Guide me sets its arrow to a recipe's source or a map point."])
    use("usePolestar", L["Use Polestar"])
    -- key, title, folder name, what we use it for, where its settings live
    for _, a in ipairs({
      { "baganator", "Baganator", "Baganator", L["Optional. Sell badges on its item buttons, and its categories for the mail helper."], { badges, mail } },
      { "betterbags", "BetterBags", "BetterBags", L["Optional. Sell badges on its item buttons, and its categories for the mail helper."], { badges, mail } },
      { "bagnon", "Bagnon", "Bagnon", L["Optional. Its rules for the mail helper."], { mail } },
      { "ellesmere", "EllesmereUI", "EllesmereUI", L["Optional. The Ledger's windows take its font, accent colour and panel tone."], { { L["Look"], "look" } } },
    }) do
      b:gap(6)
      page.addons[a[1]] = addon(a[2], a[3], a[4], a[5])
    end

    b:gap(10)
    b:action(L["Find one-time imports"], function() UI.OpenSettings("data", "import") end, { w = 180,
      note = function() return L["Journalator and TradeSkillMaster imports are in Data & backups."] end })
  end)

  -- Key bindings ----------------------------------------------------------------
  add("keys", function(b)
    b:head(L["Window"])
    page.keyRows = {}
    local rows = {}
    local function showAll() for _, r in ipairs(rows) do r.show() end end
    -- one binding: the label on the left, the key button and Clear at the right (click, press a key, Escape cancels)
    local function keyRow(text, action)
      local keyBtn = S.Button(b.f, L["Not Bound"], 170, nil)
      local clear = S.Button(b.f, L["Clear"], 70, nil)
      local lbl = label(b, text)
      local cap
      local function show()
        local keys = SE.BoundKeys(action)
        keyBtn:SetText(cap and cap.active and L["Press a key..."] or (keys[1] and bindingText(keys[1]) or L["Not Bound"]))
      end
      cap = SE.Capture(keyBtn, showAll, action, text)
      keyBtn:SetScript("OnClick", function() cap:Toggle() end)
      keyBtn:SetScript("OnKeyDown", function(self, k) cap:Key(self, k) end)
      clear:SetScript("OnClick", function() cap:Clear() end)
      rows[#rows + 1] = { show = show }
      page.keyRows[action] = { button = keyBtn, clear = clear, capture = cap }
      b:reg(show)
      -- the cell's control is Clear at the right edge; the key button sits left of it
      addCell(b, lbl, clear, function(c, x, y, cw)
        local rh = keyBtn:GetHeight()
        local h = placeCell(b, c, x, y, cw, 170 + 6 + clear:GetWidth(), rh)
        keyBtn:ClearAllPoints()
        keyBtn:SetPoint("RIGHT", clear, "LEFT", -6, 0)
        return h
      end, true)
    end
    keyRow(L["Toggle window"], SE.ACTION)
    b:sub(L["Click the button, then press the key. Escape cancels."])
    b:head(L["Sniper"])
    keyRow(L["Scan the next item"], "FAL_SNIPE_SCAN")
    keyRow(L["Buy next (press again to confirm)"], "FAL_SNIPE_BUY")
    keyRow(L["Mass buy next (press again to confirm)"], "FAL_MASS_BUY")
    b:head(L["Disenchant"])
    keyRow(L["Disenchant next"], "CLICK FALDEButton:LeftButton")
    b:head(L["Services"])
    for _, h in ipairs(UI.Helpers.LIST) do -- each helper's window (Bindings.xml: FAL_HELPER_<KEY>)
      keyRow(L["Open or close %s"]:format(h.label), "FAL_HELPER_" .. h.key:upper())
    end
    b:action(L["Open Key Bindings"], openKeyBindings, { w = 160,
      note = function() return L["The game's own list shows these keys too, under AddOns."] end })
  end)

  -- About -----------------------------------------------------------------------
  add("about", function(b)
    b:head(L["Version"])
    local version = A.Version()
    page.aboutVersion = b:note(version and ("Forever Auctionator Ledger " .. version) or "Forever Auctionator Ledger", C.text)
    b:head(L["Help and feedback"])
    page.aboutBug = b:action(L["Report a bug"], function() UI.ShowBugReport(A.BugReport.Env()) end, { w = 200,
      note = function() return L["Pick where the bug is, then copy one line for Discord or a GitHub link with the form filled in. Names, realms and gold amounts are left out."] end })
    page.aboutHelp = b:action(L["Help and what's new"], function() UI.OpenHelp() end, { w = 200,
      note = function() return L["Questions and answers, and what changed (also /fal help)."] end })
    b:head(L["Links"])
    page.aboutLinks = {}
    for _, d in ipairs({ { "discord", L["Discord"] }, { "issues", L["GitHub issues"] } }) do
      local text = label(b, d[2])
      local box = S.LinkBox(b.f, DEFAULT_W - 4, A.LINKS[d[1]])
      page.aboutLinks[d[1]] = box
      b:row(function(x, y, w)
        text:SetWidth(w - 4)
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", b.f, "TOPLEFT", x + 2, y)
        box:SetWidth(w - 4)
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", b.f, "TOPLEFT", x + 2, y - 20)
        return 20 + box:GetHeight() + 8
      end)
    end
    b:note(L["Click a link, press Ctrl+C to copy it, then paste it into your browser."])
  end)
end

-- ## Page -----------------------------------------------------------------------

UI.settingsPages = {}

-- Fields of the page that the section builders set (and the search index): reading one before its section is built
-- builds every section.
local LAZY_FIELDS = { profileList = true, moduleRows = true, tipMaster = true, tipEditorBtn = true, expandCheck = true,
  goblinBlocks = true, charList = true, tagList = true, groupList = true, keptList = true, ignoredList = true, undoButton = true, restoreButtons = true,
  addons = true, keyRows = true,
  aboutVersion = true, aboutBug = true, aboutHelp = true, aboutLinks = true }

function UI.CreateSettingsPage(parent, ctx)
  -- tabBlocks[section][tab]: the blocks of a tabbed section; tabSel[section]: its tab this session (Goblinomics keeps
  -- its own in settings.settingsGoblinTab); gears: every cog (Body:gear); gearOpen[cog]: opened by a click
  local page = { rows = {}, secs = {}, regs = {}, keys = {}, ctx = ctx, tabBlocks = {}, tabSel = {}, gears = {}, gearOpen = {} }
  -- Sections are built the first time one is shown (page.secs[key], Select), not with the page: the search index and
  -- the controls other code reaches into (LAZY_FIELDS) are what a section leaves on the page, so reading one of those
  -- builds the rest first. The index keeps the sections' order whatever order they were built in.
  local builders, lists, idx = {}, {}, {}
  local building, buildingList
  local ensure, ensureAll
  setmetatable(page, { __index = function(_, k)
    if building then return nil end -- a builder reads what it set itself
    if k == "index" then ensureAll(); return idx end
    if LAZY_FIELDS[k] then ensureAll() end
    return rawget(page, k)
  end })
  page.refresh = function()
    for _, fn in ipairs(page.regs[page.section] or {}) do
      local ok, err = pcall(fn)
      if not ok then logError("refresh", err) end
    end
    if page.layout then page.layout() end
  end
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f
  UI.settingsPages[#UI.settingsPages + 1] = page
  A.Mode.Subscribe(function() if f:IsVisible() then page:Refresh() end end) -- the list and General follow the mode; a hidden page catches up when shown
  A.Modules.Subscribe(function() if f:IsVisible() then page.refresh(); page:PaintRows() end end)

  -- left: section list
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  -- The sidebar entry that opens the Tooltip Editor straight away, listed under Tooltips: not a section (it has no page,
  -- so it is in neither SE.SECTIONS, the search nor page.rows); Settings stays where it was.
  local EDITOR_ENTRY = { key = "tipeditor", label = L["Tooltip Editor"], icon = "Interface\\Icons\\INV_Misc_Note_02", group = "alerts",
    after = "tooltips", open = function() UI.TooltipEditor.Open() end }
  local function makeRow(d)
    local row = CreateFrame("Button", nil, left)
    row:SetHeight(LIST_ROW)
    row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, 0)
    row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, 0)
    row.key = d.key
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    S.SelectFill(row.sel, true)
    row.sel:Hide()
    row.selBar = row:CreateTexture(nil, "ARTWORK")
    row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.selBar:SetWidth(2)
    S.SetColor(row.selBar, C.gold)
    row.selBar:Hide()
    row:SetHighlightTexture(WHITE, "ADD")
    local hl = row:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    row.icon = S.Icon(row, 24)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon:SetPath(d.icon)
    row.name = S.Text(row, S.FONT_NORMAL, "LEFT", C.text)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetText(d.label)
    if d.module then
      -- a section that is a module: its on/off switch at the row's right (the same switch as on Modules)
      local power = S.Check(row, "", function()
        A.Modules.Set(d.module, not A.Modules.On(d.module))
        page.refresh()
        page:PaintRows()
      end)
      power:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      power:SetScript("OnEnter", function(self_)
        local tip = S.Tip(self_, "ANCHOR_RIGHT")
        if not tip then return end
        local on = A.Modules.On(d.module)
        tip:Title(A.Modules.Label(d.module))
        tip:Line(on and L["On"] or L["Off"], "white")
        tip:Hint("click", on and L["turn it off"] or L["turn it on"]):Show()
      end)
      power:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      row.power, power.module = power, d.module
      row.name:SetPoint("RIGHT", power, "LEFT", -4, 0)
    else
      row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    end
    if d.open then
      row:SetScript("OnClick", d.open)
    else
      row:SetScript("OnClick", function() page:ClearSearch(); page:Select(d.key) end)
    end
    local sep = row:CreateTexture(nil, "BACKGROUND")
    sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
    sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
    S.SetColor(sep, C.rowline)
    return row
  end
  for _, d in ipairs(SE.SECTIONS) do page.rows[d.key] = makeRow(d) end
  page.editorRow = makeRow(EDITOR_ENTRY)

  -- The sidebar headings (SE.SECTION_GROUPS), each with a rule above it but the first; About has a rule alone.
  local groupHeads = {}
  for _, g in ipairs(SE.SECTION_GROUPS) do
    local fs = S.Text(left, S.FONT_SMALL, "LEFT", C.accent)
    fs:SetWidth(LEFT_W - 20)
    fs:SetText(g.label)
    groupHeads[g.key] = { text = fs, rule = S.Divider(left, C.accent, 0.35) }
  end
  local endRule = S.Divider(left, C.accent, 0.35)
  page.groupHeads = groupHeads

  -- The list shows the sections of the current mode, packed from the top under their headings. The rows give up
  -- height (down to MIN_LIST_ROW) when the headings would push the list out of the panel: the smallest window with
  -- the largest text.
  local function layoutList()
    local list = SE.VisibleSections()
    local items, prev, fixed = {}, false, 0
    for _, d in ipairs(list) do
      if d.group ~= prev then
        local gh = d.group and groupHeads[d.group]
        local h = gh and (math.ceil(gh.text:GetStringHeight() or 0) + (#items > 0 and 14 or 8)) or 8
        items[#items + 1] = { head = gh, h = h, first = #items == 0 }
        fixed, prev = fixed + h, d.group
      end
      items[#items + 1] = { d = d }
      if d.key == EDITOR_ENTRY.after then items[#items + 1] = { d = EDITOR_ENTRY, row = page.editorRow } end
    end
    local rowH, avail = LIST_ROW, (left:GetHeight() or 0) - 8
    if avail > 0 then rowH = math.max(MIN_LIST_ROW, math.min(LIST_ROW, math.floor((avail - fixed) / (#list + 1)))) end
    local y, shown = -4, {}
    for _, it in ipairs(items) do
      if it.d then
        local row = it.row or page.rows[it.d.key]
        shown[row] = true
        row:SetHeight(rowH)
        row.icon:SetSize(math.min(24, rowH - 2), math.min(24, rowH - 2))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, y)
        row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, y)
        y = y - rowH
      else
        local rule = it.head and it.head.rule or endRule
        if not it.first then
          rule:ClearAllPoints()
          rule:SetPoint("TOPLEFT", left, "TOPLEFT", 9, y - 3)
          rule:SetPoint("TOPRIGHT", left, "TOPRIGHT", -9, y - 3)
          shown[rule] = true
        end
        if it.head then
          it.head.text:ClearAllPoints()
          it.head.text:SetPoint("TOPLEFT", left, "TOPLEFT", 11, y - (it.first and 2 or 8))
          shown[it.head.text] = true
        end
        y = y - it.h
      end
    end
    for _, row in pairs(page.rows) do row:SetShown(shown[row] == true) end
    page.editorRow:SetShown(shown[page.editorRow] == true)
    for _, gh in pairs(groupHeads) do gh.text:SetShown(shown[gh.text] == true); gh.rule:SetShown(shown[gh.rule] == true) end
    endRule:SetShown(shown[endRule] == true)
  end
  layoutList()
  left:HookScript("OnSizeChanged", layoutList)
  S.OnRelayout(layoutList)

  -- right: heading, the tabs and Jump to row, the scrolling controls and the footer
  local right = S.Panel(f, { role = "main" })
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local title = S.Text(right, S.FONT_TITLE, "LEFT", C.head)
  title:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -12)
  -- Search (SE.Search over page.index): while the box holds text, a list of hits takes the place of the controls.
  local search = S.SearchBox(right, L["Search settings"], function(text) page:ShowSearch(text) end)
  search:SetWidth(SEARCH_W)
  search:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, -8)
  search.edit:SetScript("OnEscapePressed", function(e) search:SetText(""); e:ClearFocus() end)
  page.search = search
  title:SetPoint("RIGHT", search, "LEFT", -8, 0)
  local desc = S.Text(right, S.FONT_SMALL, "LEFT", C.muted)
  desc:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -34)
  desc:SetPoint("RIGHT", right, "RIGHT", -PAD, 0)
  local rule = S.Divider(right, C.accent, 0.55)
  rule:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -54)
  rule:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, -54)
  local scroll = CreateFrame("ScrollFrame", nil, right)
  scroll:EnableMouseWheel(true)
  scroll:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -62)
  scroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD - 6, 8)
  page.scroll = scroll

  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(DEFAULT_W, 400)
  scroll:SetScrollChild(content)
  page.content = content
  local sync = S.ScrollIndicator(right, scroll, content, PAD + 3)

  buildSections(function(key, builder) builders[key] = builder end, page)

  -- Builds one section, hidden; Select shows it and lays it out.
  ensure = function(key)
    if rawget(page.secs, key) or not builders[key] or building == key then return end
    local outer = building
    building = key
    local sec = { key = key }
    sec.body = CreateFrame("Frame", nil, content)
    sec.body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -4)
    sec.body:SetWidth(DEFAULT_W)
    sec.body:Hide()
    page.regs[key] = {}
    local list = {} -- this section's search records
    lists[key] = list
    sec.b = newBody(sec.body, page, key, nil, page.regs[key], list)
    for _, d in ipairs(SE.SECTIONS) do
      if d.key == key then list[#list + 1] = { section = key, text = d.label .. " " .. d.desc, kind = "section" } end
    end
    for _, t in ipairs(SE.TABS[key] or {}) do
      list[#list + 1] = { section = key, tab = t.key, text = t.label, kind = "section" }
    end
    local ok, err = pcall(builders[key], sec.b)
    if not ok then logError("section " .. key, err) end
    building = outer
    rawset(page.secs, key, sec)
    for i = #idx, 1, -1 do idx[i] = nil end -- every section's records, in the list order (SE.SECTIONS)
    for _, d in ipairs(SE.SECTIONS) do
      for _, rec in ipairs(lists[d.key] or {}) do idx[#idx + 1] = rec end
    end
  end
  ensureAll = function() for _, d in ipairs(SE.SECTIONS) do ensure(d.key) end end
  setmetatable(page.secs, { __index = function(_, key) ensure(key); return rawget(page.secs, key) end })

  -- Scroll so a search record's row (or sub-heading) is at the top of the scroll area.
  local function scrollToRec(rec)
    local range = scroll:GetVerticalScrollRange() or 0
    scroll:SetVerticalScroll(math.max(0, math.min(range, -rowOffset(rec) - 4)))
    sync()
  end

  -- The hit list (SE.SearchPlaces): a bar per place (the section or Goblinomics tab, its sidebar heading, the count;
  -- a click opens it) with its matching rows under it (the match in gold, the sub-heading in grey; a click lands on
  -- the row), as many as fit, and a line for the rest. Bars and rows are pooled, built on first use.
  local hits = CreateFrame("Frame", nil, right)
  hits:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -62)
  hits:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD - 6, 8)
  hits:Hide()
  hits.rows, hits.bars = {}, {}
  hits.more = S.Text(hits, S.FONT_SMALL, "LEFT", C.muted)
  hits.more:SetWordWrap(true)
  page.hits = hits
  local HIT_INDENT, COUNT_W = 18, 36
  local function hitButton(pool, i, bar)
    local b = pool[i]
    if b then return b end
    b = CreateFrame("Button", nil, hits)
    if bar then
      b.bg = b:CreateTexture(nil, "BACKGROUND")
      b.bg:SetAllPoints()
      S.SetColor(b.bg, C.accent, 0.12)
      b.count = S.Text(b, S.FONT_SMALL, "RIGHT", C.muted)
      b.count:SetWidth(COUNT_W - 6)
      b.count:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    end
    b:SetHighlightTexture(WHITE, "ADD")
    local hl = b:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    b.text = S.Text(b, S.FONT, "LEFT")
    b.text:SetWordWrap(true)
    b.text:SetPoint("LEFT", b, "LEFT", bar and 6 or HIT_INDENT, 0)
    b:SetScript("OnClick", function(r) page:OpenHit(r.rec) end)
    pool[i] = b
    return b
  end
  -- text drawn as it is: a '|' in it doubled, so it starts no escape code
  local function literal(text) return (text:gsub("|", "||")) end
  -- text with the runs that match the query in gold
  local function marked(text, words)
    local out, at = {}, 1
    for _, r in ipairs(SE.SearchMarks(text, words)) do
      out[#out + 1] = literal(text:sub(at, r[1] - 1))
      out[#out + 1] = S.Color(literal(text:sub(r[1], r[2])), "gold")
      at = r[2] + 1
    end
    out[#out + 1] = literal(text:sub(at))
    return table.concat(out)
  end
  function page.layoutHits()
    local list, n = page.hitList or {}, page.hitCount or 0
    local room, w = hits:GetHeight() or 0, hits:GetWidth() or DEFAULT_W
    local footH = math.ceil(S.RowH(20, S.Fonts.small))
    local words = SE.SearchWords(search:GetText())
    local entries = {}
    for _, p in ipairs(SE.SearchPlaces(list, page.hitCounts)) do
      entries[#entries + 1] = { place = p }
      for _, rec in ipairs(p.rows) do entries[#entries + 1] = { rec = rec } end
    end
    local y, shown, nb, nr, cut = 0, 0, 0, 0, false
    local lastBar, yBar -- the last bar shown, while no row is shown under it
    for i, e in ipairs(entries) do
      local b, gap
      if e.place then
        local p = e.place
        nb = nb + 1
        b, gap = hitButton(hits.bars, nb, true), i > 1 and 6 or 0
        b.place, b.rec = p, p.sec or { section = p.section, tab = p.tab, kind = "section" }
        b.text:SetWidth(w - 12 - COUNT_W)
        b.text:SetText(S.Color(p.place, "gold") .. (p.group and ("  " .. S.Color(p.group, "muted")) or ""))
        b.count:SetText(tostring(p.count))
      else
        local rec = e.rec
        nr = nr + 1
        b, gap = hitButton(hits.rows, nr), 0
        b.rec = rec
        b.text:SetWidth(w - HIT_INDENT - 6)
        b.text:SetText(marked(rec.text, words) .. ((rec.under and not rec.head) and ("  " .. S.Color(literal(rec.under), "muted")) or ""))
      end
      local h = math.max(S.RowH(26), math.ceil(b.text:GetStringHeight() or 0) + 10)
      cut = cut or -y + gap + h + ((i < #entries or n > #list) and footH or 0) > room
      b:SetShown(not cut)
      if not cut then
        if e.place then lastBar, yBar = b, y else lastBar = nil end
        y = y - gap
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", hits, "TOPLEFT", 0, y)
        b:SetPoint("TOPRIGHT", hits, "TOPRIGHT", 0, y)
        b:SetHeight(h)
        y = y - h
        if not e.place or e.place.sec then shown = shown + 1 end
      end
    end
    -- a bar whose rows were all cut says nothing on its own unless the place itself matched
    if lastBar and cut and not lastBar.place.sec then lastBar:Hide(); y = yBar end
    for i = nb + 1, #hits.bars do hits.bars[i]:Hide() end
    for i = nr + 1, #hits.rows do hits.rows[i]:Hide() end
    hits.more:ClearAllPoints()
    hits.more:SetPoint("TOPLEFT", hits, "TOPLEFT", 6, y - 6)
    hits.more:SetWidth(w - 12)
    if n == 0 then hits.more:SetText(L["No setting matches."])
    elseif shown < n then hits.more:SetText(L["Showing %d of %d. Type more to narrow it."]:format(shown, n))
    else hits.more:SetText("") end
  end

  -- Tabs: a section with SE.TABS gets a row of them pinned under the heading (a More menu holds the ones that do not
  -- fit); a click shows that tab. Built on the section's first visit.
  local tabBars = {}
  page.tabBars = tabBars
  local function tabBar(section)
    local defs = SE.TABS[section]
    if not defs then return nil end
    if tabBars[section] then return tabBars[section] end
    local fr = CreateFrame("Frame", nil, right)
    fr:SetHeight(1)
    fr:Hide()
    local bar = { frame = fr, items = {}, buttons = {} }
    bar.flow = S.Flow(fr, { maxLines = 1 })
    for _, t in ipairs(defs) do
      local key = t.key
      local b = S.Button(fr, t.label, 60, nil, function() page:SetTab(section, key) end)
      S.FitWidth(b, 60, 20)
      bar.buttons[key] = b
      bar.items[#bar.items + 1] = { b = b, label = t.label, selected = function() return page:TabOf(section) == key end,
        pick = function() page:SetTab(section, key) end }
    end
    bar.flow:Set(bar.items)
    bar.rule = S.Divider(fr, C.accent, 0.3)
    bar.rule:SetPoint("BOTTOMLEFT", fr, "BOTTOMLEFT", 0, 0)
    bar.rule:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT", 0, 0)
    tabBars[section] = bar
    return bar
  end

  -- Jump to: a long page (three or more sub-headings shown, taller than the scroll area) gets a row of its
  -- sub-headings pinned above the scrolling controls; a chip scrolls to its sub-heading. The chips are pooled.
  local jump = CreateFrame("Frame", nil, right)
  jump:SetHeight(1)
  jump:Hide()
  jump.label = S.Text(jump, S.FONT_SMALL, "LEFT", C.muted)
  jump.label:SetText(L["Jump to"])
  jump.rule = S.Divider(jump, C.accent, 0.3)
  jump.rule:SetPoint("BOTTOMLEFT", jump, "BOTTOMLEFT", 0, 0)
  jump.rule:SetPoint("BOTTOMRIGHT", jump, "BOTTOMRIGHT", 0, 0)
  jump.chips = {}
  page.jump = jump
  local function chip(i)
    local b = jump.chips[i]
    if b then return b end
    b = S.Button(jump, "", 40, nil, function(c) scrollToRec(c.rec) end)
    S.FitWidth(b, 40, 14)
    jump.chips[i] = b
    return b
  end
  local function shownIn(fs, body)
    local p = fs
    while p and p ~= body do
      if not p:IsShown() then return false end
      p = p:GetParent()
    end
    return p == body
  end

  -- Footer: Reset this page (asks first; SE.SectionResetKeys only), Reload UI and Done (back to the page before).
  local footer = CreateFrame("Frame", nil, right)
  footer:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", PAD, 6)
  footer:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD, 6)
  footer:SetHeight(34)
  footer.rule = S.Divider(footer, C.accent, 0.3)
  footer.rule:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
  footer.rule:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
  page.footer = footer
  local function sectionLabel(key)
    for _, d in ipairs(SE.SECTIONS) do if d.key == key then return d.label end end
    return key
  end
  page.resetBtn = S.FitWidth(S.Button(footer, "", 120, nil, function()
    local key = page.section
    if key then popup("FAL_RESET_SECTION", sectionLabel(key), { key = key, label = sectionLabel(key) }) end
  end), 120)
  page.reloadBtn = S.FitWidth(S.Button(footer, L["Reload UI"], 90, nil, function() if ReloadUI then ReloadUI() end end), 90)
  page.doneBtn = S.FitWidth(S.ActionButton(footer, L["Done"], 80, nil, function()
    if ctx and ctx.CloseSettings then ctx.CloseSettings() end
  end), 80)
  local resetCount = {} -- section -> #SE.SectionResetKeys; SE.WHERE and the kept keys are fixed at load
  local function layoutFooter()
    local rh = page.doneBtn:GetHeight()
    local key = page.section
    if key and not resetCount[key] then resetCount[key] = #SE.SectionResetKeys(key) end
    local canReset = key and resetCount[key] > 0
    page.resetBtn:SetShown(canReset and true or false)
    if canReset then
      local text = L["Reset %s"]:format(sectionLabel(key))
      if page.resetBtn:GetText() ~= text then page.resetBtn:SetLabel(text) end
    end
    local x = 0
    for _, b in ipairs({ page.resetBtn, page.reloadBtn }) do
      if b:IsShown() then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", footer, "TOPLEFT", x, -6)
        x = x + b:GetWidth() + 6
      end
    end
    page.doneBtn:ClearAllPoints()
    local w = footer:GetWidth() or 0
    if w > 0 and x + page.doneBtn:GetWidth() > w then -- a narrow page (the preview docked inside): Done takes a second row
      page.doneBtn:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, -(6 + rh + 4))
      footer:SetHeight(2 * rh + 12)
      return 2 * rh + 12
    end
    page.doneBtn:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, -6)
    footer:SetHeight(rh + 8)
    return rh + 8
  end

  -- The pinned rows above the scroll area (the selected section's tabs, hidden while searching; the Jump to row for
  -- the controls h tall) and the footer below it; the scroll area and the hit list take the room between.
  local TOP_Y = 62 -- below the heading's rule
  local function layoutPinned(h)
    local searching = hits:IsShown()
    local key = page.section
    local bar = key and not searching and tabBar(key)
    for _, tb in pairs(tabBars) do if tb ~= bar then tb.frame:Hide() end end
    local top = TOP_Y
    if bar then
      local cur = page:TabOf(key)
      for k, b in pairs(bar.buttons) do b:SetSelected(k == cur) end
      bar.frame:ClearAllPoints()
      bar.frame:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -top)
      bar.frame:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD - 6, -top)
      bar.frame:Show()
      local bh = bar.flow:Fit(math.floor(bar.frame:GetWidth() or 0))
      bar.frame:SetHeight(bh + 6)
      top = top + bh + 12
    end
    local sec = rawget(page.secs, key or "")
    local heads = {}
    if sec and not searching then
      for _, rec in ipairs(lists[key] or {}) do
        if rec.head and shownIn(rec.fs, sec.body) then heads[#heads + 1] = rec end
      end
    end
    local fh = layoutFooter()
    local on = #heads >= 3 and h > (right:GetHeight() or 0) - top - fh - 18
    if on then
      local rh = S.RowH(22)
      jump:ClearAllPoints()
      jump:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -(top - 2))
      jump:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD - 6, -(top - 2))
      local W = jump:GetWidth() or DEFAULT_W
      local x0 = math.ceil(jump.label:GetStringWidth() or 0) + 8
      local x, line = x0, 0
      for i, rec in ipairs(heads) do
        local b = chip(i)
        b.rec = rec
        if b:GetText() ~= rec.text then b:SetLabel(rec.text) end
        b:SetHeight(rh)
        local bw = b:GetWidth()
        if x > x0 and x + bw > W then x, line = x0, line + 1 end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", jump, "TOPLEFT", x, -line * (rh + 4))
        b:Show()
        x = x + bw + 4
      end
      jump.label:ClearAllPoints()
      jump.label:SetPoint("LEFT", jump, "TOPLEFT", 0, -rh / 2)
      local jh = (line + 1) * (rh + 4) + 2
      jump:SetHeight(jh)
      top = top - 2 + jh + 4
    end
    for i = (on and #heads or 0) + 1, #jump.chips do jump.chips[i]:Hide() end
    jump:SetShown(on)
    for _, fr in ipairs({ scroll, hits }) do
      fr:ClearAllPoints()
      fr:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -top)
      fr:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD - 6, 6 + fh + 4)
    end
  end

  -- The search box gives up width (down to SEARCH_MIN) when the title would not fit beside it: a narrow page, as with
  -- the tooltip preview docked over its right part.
  local function fitSearch()
    local tw = title.GetUnboundedStringWidth and title:GetUnboundedStringWidth() or title:GetStringWidth()
    local room = math.floor((right:GetWidth() or 0) - 2 * PAD - 8 - math.ceil(tw or 0))
    search:SetWidth(math.max(SEARCH_MIN, math.min(SEARCH_W, room)))
  end
  -- Place the rows of the selected section again (after a refresh, a text size or a skin change).
  function page.layout()
    local sec = page.secs[page.section]
    if not sec then return end
    fitSearch()
    local w = math.floor(scroll:GetWidth() or 0)
    if w <= 0 then w = DEFAULT_W end
    content:SetWidth(w)
    sec.body:SetWidth(w)
    local h = sec.b:relayout(w)
    sec.body:SetHeight(math.max(1, h + 4))
    layoutPinned(h)
    content:SetHeight(math.max(h + 12, scroll:GetHeight() or 0))
    local range = scroll:GetVerticalScrollRange() or 0
    if (scroll:GetVerticalScroll() or 0) > range then scroll:SetVerticalScroll(range) end
    sync()
    if hits:IsShown() then page.layoutHits() end
  end
  S.OnRelayout(function() if f:IsVisible() then page.layout() end end)
  right:HookScript("OnSizeChanged", function() if f:IsVisible() then page.layout() end end)
  function page:ShowSearch(text)
    local on = tostring(text or ""):find("%S") ~= nil
    local was = hits:IsShown()
    hits:SetShown(on)
    scroll:SetShown(not on)
    if not on then
      self.hitList, self.hitCount, self.hitCounts = nil, nil, nil
      if was then self.layout() end -- the tabs and the Jump to row come back
      return
    end
    self.hitList, self.hitCount, self.hitCounts = SE.Search(self.index, text) -- builds every section: the index covers them all
    if was then self.layoutHits() else self.layout() end -- the tabs and the Jump to row give the hits their room
  end

  function page:ClearSearch()
    if search:GetText() ~= "" then search:SetText("") end
    search.edit:ClearFocus()
    self:ShowSearch("")
  end

  -- A hit opens its section and tab, opens the cog it sits behind, and scrolls to its row.
  function page:OpenHit(rec)
    self:ClearSearch()
    if rec.gear then self.gearOpen[rec.gear] = true end
    self:Open(rec.section, rec.tab)
    if rec.kind ~= "section" and rec.rowY then scrollToRec(rec) end
  end

  function page.wheel(d)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, (scroll:GetVerticalScroll() or 0) - d * 36)))
    sync()
  end
  scroll:SetScript("OnMouseWheel", function(_, d) page.wheel(d) end)

  -- The sidebar's label colours (the selected one is gold, or dark on a solid gold fill) and the module switches (a
  -- section whose module is off is dim); re-run on a skin change.
  function page:PaintRows()
    for k, row in pairs(self.rows) do
      local c = k == self.section and S.SideSelFg() or C.text
      row.name:SetTextColor(c[1], c[2], c[3])
      if row.power then
        local on = A.Modules.On(row.power.module)
        row.power:SetChecked(on)
        row.name:SetAlpha(on and 1 or DIM)
        row.icon:SetAlpha(on and 1 or DIM)
      end
    end
  end

  -- The tab of a tabbed section shown now (nil: the section has none), and a click on a tab.
  function page:TabOf(section)
    if section == "goblinomics" then return SE.GoblinTab(st().settingsGoblinTab) end
    return SE.Tab(section, self.tabSel[section])
  end
  function page:SetTab(section, key)
    if section == "goblinomics" then st().settingsGoblinTab = key else self.tabSel[section] = key end
    if self.section == section then
      scroll:SetVerticalScroll(0)
      self.refresh()
    end
  end
  S.OnSkin(function() page:PaintRows() end)

  function page:Select(key, keepScroll)
    key = SE.SectionKey(key)
    self.section = key
    st().settingsSection = key
    layoutList()
    for k, row in pairs(self.rows) do
      local on = k == key
      row.sel:SetShown(on)
      row.selBar:SetShown(on)
    end
    self:PaintRows()
    for _, d in ipairs(SE.SECTIONS) do
      if d.key == key then title:SetText(d.label); desc:SetText(d.desc) end
    end
    local _ = self.secs[key] -- builds the section on its first visit
    for k, sec in pairs(self.secs) do sec.body:SetShown(k == key) end
    if not keepScroll then scroll:SetVerticalScroll(0) end
    self.refresh()
  end

  function page:Refresh()
    if not A.DB.ready then return end
    self:Select(st().settingsSection, self.section == st().settingsSection)
    if hits:IsShown() then self:ShowSearch(search:GetText()) end -- the mode decides which sections a search covers
  end

  -- Open a section (and a tab) from a link.
  function page:Open(section, tab)
    section, tab = SE.Target(section, tab)
    if tab then
      if section == "goblinomics" then st().settingsGoblinTab = tab else self.tabSel[section] = tab end
    end
    self:Select(section)
  end

  return page
end

-- ## Public API -----------------------------------------------------------------

-- The view whose frame is on screen (the window), if any.
function UI.ActiveView()
  for _, v in ipairs(UI.views or {}) do
    if v.frame:IsVisible() then return v end
  end
end

-- The window's view, opening the window when nothing is on screen. Second value: the window was just opened.
local function settingsView(view)
  if view then return view, false end
  view = UI.ActiveView()
  if view then return view, false end
  local w = UI.GetWindow()
  if not w then return nil end
  w:Show()
  return w.view, true
end
UI.WindowView = settingsView -- for the Help page (UI/HelpPage.lua)

-- Show the Settings page (opens the window when nothing is on screen); a second call on the page leaves it.
function UI.ToggleSettings(view)
  local fresh
  view, fresh = settingsView(view)
  if not view then return end
  if not fresh and view.page == "settings" then view:CloseSettings() else view:SetPage("settings") end
end

-- Show the Settings page at a section (Goblinomics: and a tab). Never closes it; opens the window if needed.
-- Links on other pages call this.
function UI.OpenSettings(section, tab, view)
  view = settingsView(view)
  if not view then return end
  view:SetPage("settings")
  local page = view.pages and view.pages.settings
  if section and page and page.Open then page:Open(section, tab) end
end

-- A small button that opens Settings at a section; the one way a "Settings > X" hint on another page links.
function UI.SettingsLink(parent, text, section, tab)
  local b = S.Button(parent, text, 90, nil, function() UI.OpenSettings(section, tab) end)
  S.FitWidth(b, 90)
  return b
end

-- Redraw every Settings page from the settings (text size, goal and mode follow): rows are placed again, no
-- frame is created.
function UI.RefreshSettings()
  for _, page in ipairs(UI.settingsPages) do page:Refresh() end
end

-- Switch profile from the Settings page. Turning Goblinomics on sends the view to the Ledger page; the view comes back
-- to Settings unless the new profile opened setup.
function UI.SwitchProfile(name)
  local v = UI.ActiveView()
  local onSettings = v and v.page == "settings"
  local ok, why = A.Profiles.Switch(name)
  if not ok then A.Print(why); return end
  local setupOpened = UI.OpenSetup and A.Profiles.NeedsSetup()
  if onSettings and v.page ~= "settings" and not setupOpened then v:SetPage("settings") end
  return true
end

-- Re-apply every setting that has a live effect (after a reset, a restore and a profile switch). The window takes the
-- settings' size and position first, so the scale then keeps that centre.
function UI.ApplyAll()
  local s = UI.Settings()
  S.ApplyTextSize(SE.TextOffset(s))
  UI.ApplyWindow()
  UI.ApplyScale()
  UI.WindowFade.Update() -- the reset, restore, profile or import may have turned the fade on or off, or moved its percent
  local skin = UI.Themes.Get(A.Ellesmere.SkinName(s.skin or A.DB.DEFAULT_SKIN)).name
  if S.theme.name ~= skin then S.SetTheme(skin) end
  UI.RefreshSettings()
  A.Mode.Notify() -- the reset cleared goblinomics: every switch and page follows
  A.Modules.Notify() -- the reset cleared the modules: the minimap button, the nav and the Auction House panel follow
  for _, v in ipairs(UI.views or {}) do v:Refresh() end
end
