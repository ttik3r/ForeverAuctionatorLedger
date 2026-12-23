-- The Settings page: a full page in the ledger view (opened by the cog button, shift-click on the minimap
-- button, /fal options, or a link from another page: UI.OpenSettings). Master-detail like Stats: eight sections on
-- the left (role "side"), the selected section's feature cards on the right (role "main"). A card (SE.CARDS) is one
-- feature: a header with its title, a line on what it does now and its on/off switch, and its settings under it,
-- shown while the card is open (a click on the header). Every control writes straight to AHLEDGER_DB.settings and
-- applies live; the selected section is settings.settingsSection. The Blizzard Options page (UI/Options.lua) is only
-- a small launcher.
--
-- Rows are built once. Each row registers a place(x, y, w) function that anchors its frames and returns its height;
-- a text size, skin, window size or content change only re-runs those (page.layout), it never creates frames. A
-- card's body is a grid: a setting is a cell (label left, control right) and two cells share a line when the page is
-- wide enough. SE.WHERE says which section and card hold the control of every settings key; the controls tag
-- themselves with Body:key(...) / Body:own(...) and page.keys records them.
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
    text = L["Reset the %s settings? Other sections keep theirs. Settings > Your data > Danger can restore them."],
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
-- A body is a grid of rows. A cell (Body:check, dropdown, number, textField, cycle) is half a line: a gutter for its
-- reset arrow, its label, its control at the right of the cell and a thin rule under the line. Two cells share a line
-- when the section is at least TWO_COL wide (a lone cell keeps the left column beside pairs, else takes the line), else
-- a cell takes the whole width. Every other row (a sub-heading, a note, buttons, an action, a list, a block, a card)
-- spans the width on a line of its own. The columns belong to the section, less a card's padding: a block's cells keep
-- its card's right edges, so every box and control of a card lines up. A cell's help (Body:help) is its tooltip; a
-- setting off its default shows a reset arrow in the gutter, and a right-click on its label resets it too.

local TWO_COL, COL_GAP = 600, 24 -- two cells a line from this body width; the gap between them
local CTRL_W = 170 -- dropdown or text field width; a dropdown grows past it to fit its widest choice, up to 60% of the cell
local SLOT = 6 -- kept free at every cell's right edge
local GUTTER = 15 -- the reset arrow sits this far left of its row's label, in the card's padding
local CARD_PAD, CARD_GAP = 16, 10 -- a section card's inner padding (room for the arrows) and the gap under it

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
-- rec.under is the sub-heading the row sits below (records.under, set by Body:head); rec.pro: it sits in a
-- Goblinomics-only card or block (records.pro). Returns the record.
function Body:index(text)
  if type(text) ~= "string" or text == "" then return end
  local list = self.records
  local rec = { section = self.section, tab = self.tab, text = text, body = self, under = list.under, pro = list.pro }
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
function Body:own(k, ctl, get)
  self.page.keys[k] = { self.section, self.tab, control = ctl, get = get, ptab = self.ptab, pro = self.records.pro }
end
-- The control just built claims the pending key (get: what it shows, for the Changed count and its reset arrow; cell:
-- a cell built next takes the key for its arrow). A copy on the Essentials tab (Body.replay) claims none: the key
-- stays its home row's.
local function claim(self, ctl, get, cell)
  if self.pending then
    if not self.replay then self:own(self.pending, ctl, get) end
    if cell then self.claimed = self.pending end
    self.pending = nil
  end
end
-- A control's build call, kept when its pending key is one of the group's Essentials: that tab builds it again
-- (call.pro: it sits in a Goblinomics-only card or block).
local function remember(self, method, ...)
  local k = self.pending
  if k and not self.replay and self.page.essential[k] then
    local call = { ... }
    call.method, call.n, call.pro = method, select("#", ...), self.records.pro
    self.page.calls[k] = call
  end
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

-- A small-caps sub-heading with room above it (none for the first row). The rows after it record it as the one they
-- sit under (a search hit names it).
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

-- A cell's tooltip: its label as the title, its help (Body:help) and, while it is off its default, how to reset it.
-- Nothing to say, no tooltip.
local function cellTip(self, c, owner)
  local changed = c.key and self.page.isChanged(c.key)
  if not c.help and not changed then return end
  local tip = S.Tip(owner, "ANCHOR_RIGHT")
  if not tip then return end
  local fs = c.lbl or c.ctl.fs
  tip:Help({ title = fs and fs:GetText(), intro = c.help, foot = changed and L["Right-click to reset."] or nil }):Show()
end
local function hideTip() if GameTooltip then GameTooltip:Hide() end end
local function resetCell(self, c)
  if c.key and self.page.isChanged(c.key) then self.page.resetKeys({ c.key }) end
end

-- A row's reset arrow in the gutter (for the key it claimed, unless Reset settings keeps it) and its hover area over
-- the label (the tooltip; a right-click resets). A row without a label (a check) hovers its control instead.
local function addExtras(self, c)
  c.key, c.link = self.claimed, self.link
  self.claimed, self.link = nil, nil
  if c.key and not SE.ResetKeeps(c.key, false) then
    c.reset = S.IconButton(self.f, UI.RESET, 14, function() resetCell(self, c) end)
    c.reset:SetFrameLevel(self.f:GetFrameLevel() + 4)
    c.reset:HookScript("OnEnter", function(b)
      local tip = S.Tip(b, "ANCHOR_RIGHT")
      if tip then tip:Title(L["Back to its default"]):Show() end
    end)
    c.reset:HookScript("OnLeave", hideTip)
    c.reset:Hide()
  end
  if c.lbl then
    c.hit = CreateFrame("Frame", nil, self.f)
    c.hit:EnableMouse(true)
    c.hit:SetScript("OnEnter", function(h) cellTip(self, c, h) end)
    c.hit:SetScript("OnLeave", hideTip)
    c.hit:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then resetCell(self, c) end end)
  else
    c.ctl:HookScript("OnEnter", function(b) cellTip(self, c, b) end)
    c.ctl:HookScript("OnLeave", hideTip)
    c.ctl:HookScript("OnMouseUp", function(_, btn) if btn == "RightButton" then resetCell(self, c) end end)
  end
  if c.link then c.link:SetFrameLevel(self.f:GetFrameLevel() + 5) end -- above the hover area
end

-- Place the arrow and the hover area of a row whose label starts at x, y and that took h (0: hidden).
local function placeExtras(self, c, x, y, h)
  x = x - GUTTER
  if c.reset then
    c.reset:ClearAllPoints()
    c.reset:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y - 4 - (c.lift or 0)) -- level with the label's first line
    c.reset:SetShown(h > 0 and self.page.isChanged(c.key))
  end
  if c.hit then
    c.hit:SetShown(h > 0)
    c.hit:ClearAllPoints()
    c.hit:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y)
    c.hit:SetSize(GUTTER + (c.lw or 40), math.max(1, h))
  end
  if c.link then c.link:SetShown(h > 0) end
end

-- A cell's parts: lbl (the label; nil for a check, whose button holds it), ctl (the control at the right edge), sub
-- (a line under the label), link (an Essentials copy's way to its home tab), help (its tooltip text), key (the
-- settings key it claimed), reset (the arrow in the gutter), hit (the label's hover and right-click area) and the rule
-- under its line. place(c, x, y, cw) lays it out in a cell cw wide right of the gutter. wide: the cell takes a line of
-- its own (a setting whose label is a sentence).
local function addCell(self, lbl, ctl, place, wide)
  local c = { lbl = lbl, ctl = ctl, rule = newRule(self) }
  addExtras(self, c)
  self:row(function(x, y, cw)
    local h = place(c, x, y, cw)
    placeExtras(self, c, x, y, h)
    return h
  end, { half = not wide, rule = c.rule })
  self.lastCell = c
  return c
end

-- The control column of a cell cw wide: at most max, under half the cell.
local function ctlWidth(cw, max) return math.min(max, math.floor(cw * 0.45)) end

-- the label's room in a cell cw wide whose control is ctlW wide
local function labelWidth(cw, ctlW) return math.max(40, cw - SLOT - ctlW - 12) end

-- The height of what sits under a label (its sub line, its link to the home tab), 0 when nothing does.
local function subText(c)
  local t = c.sub and c.sub:GetText()
  return t and t ~= ""
end
local function subHeight(c)
  local h = subText(c) and (math.ceil(c.sub:GetStringHeight() or 0) + 2) or 0
  if c.link then h = h + math.ceil(c.link:GetHeight() or 0) + 2 end
  return h
end

-- An Essentials copy's link under the sub line, else under the label (anchor: what the label is).
local function placeLink(c, anchor)
  if not c.link then return end
  c.link:ClearAllPoints()
  c.link:SetPoint("TOPLEFT", subText(c) and c.sub or anchor, "BOTTOMLEFT", 0, -2)
end

-- Lay out a label-left, control-right cell: the control (ctlW by ctlH) at the right edge, the label and its sub line
-- in the rest. A short label is centred on the control, a long one starts at its top. Returns the height. The label
-- is anchored before it is measured: a string not placed yet measures as one unwrapped line.
local function placeCell(self, c, x, y, cw, ctlW, ctlH)
  local lw = labelWidth(cw, ctlW)
  c.lw = lw
  c.lbl:SetWidth(lw)
  c.lbl:ClearAllPoints()
  c.lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5)
  if c.sub then
    c.sub:SetWidth(lw)
    c.sub:ClearAllPoints()
    c.sub:SetPoint("TOPLEFT", c.lbl, "BOTTOMLEFT", 0, -2)
  end
  placeLink(c, c.lbl)
  local lh = math.ceil(c.lbl:GetStringHeight() or 0)
  local sh = subHeight(c)
  local lift = math.max(0, math.floor((ctlH - lh - sh) / 2))
  local inner = math.max(ctlH, lh + sh)
  c.lift = lift
  if lift > 0 then c.lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5 - lift) end
  c.ctl:ClearAllPoints()
  c.ctl:SetPoint("TOPRIGHT", self.f, "TOPLEFT", x + cw - SLOT, y - 4)
  return inner + 9
end

-- A line under the last cell's label that the page writes and rewrites (what it found, from "") or a warning in
-- colour: a small line, across the width when the row before is not a cell. Returns the font string; an empty one
-- takes no room. A fixed line on what a setting does goes to its tooltip instead (Body:help) and returns nothing.
function Body:sub(str, color)
  local c = self.lastCell
  if not c then return self:note(str, color) end
  if str and str ~= "" and not color then return self:help(str) end
  local fs = S.Text(self.f, S.FONT_SMALL, "LEFT", color or C.muted)
  fs:SetWordWrap(true)
  fs:SetText(str or "")
  c.sub = fs
  return fs
end

-- The last cell's help: one or two sentences on what the setting does, shown in its tooltip (hover its label).
function Body:help(text)
  local c = self.lastCell
  if not c or type(text) ~= "string" or text == "" then return end
  c.help = c.help and (c.help .. "\n" .. text) or text
end

-- A check cell: the label on the left, the switch at the right; a click anywhere on the cell flips it. wide: as in
-- addCell.
function Body:check(label, get, set, enabled, wide, unindexed)
  remember(self, "check", label, get, set, enabled, wide, unindexed)
  if not unindexed then self:index(label) end
  local cb = S.Check(self.f, label, function(c)
    c:SetChecked(not c:GetChecked())
    set(c:GetChecked())
    self.refresh()
  end, S.FONT, DEFAULT_W / 2, true, true)
  claim(self, cb, get, true)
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
    if c.sub or c.link then
      local lw = labelWidth(cw, ctlWidth(cw, CTRL_W)) -- clear of the control column, as in placeCell
      if c.sub then
        c.sub:SetWidth(lw)
        c.sub:ClearAllPoints()
        c.sub:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - h) -- under the button, not inside its padding
      end
      if c.link then
        c.link:ClearAllPoints()
        if subText(c) then placeLink(c) else c.link:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - h) end
      end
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
  remember(self, "dropdown", text, items, get, set, fmt, enabled, wide)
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
  claim(self, dd.frame, get, true)
  gateControl(self, dd.frame, enabled)
  self:reg(function()
    dd.Update()
    if enabled then
      local on = enabled() and true or false
      dd.frame:SetEnabled(on); dd.frame:SetAlpha(on and 1 or DIM); lbl:SetAlpha(on and 1 or DIM)
    end
  end)
  -- the room the widest choice needs, chevron included, so no choice truncates in a longer locale or a bigger text size
  local function need()
    local fs, widest, keep = dd.frame.fs, 0, dd.frame.fs:GetText()
    for _, it in ipairs(list()) do
      if it.text then
        fs:SetText(it.text)
        widest = math.max(widest, (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0)
      end
    end
    fs:SetText(keep)
    return math.ceil(widest) + 2 * dd.frame.padSide + 2
  end
  addCell(self, lbl, dd.frame, function(c, x, y, cw)
    local cap = wide and CTRL_W * 2 or CTRL_W
    local w = ctlWidth(cw, cap)
    if wide then w = math.max(w, math.min(CTRL_W * 2, cw - 140)) end -- a long value keeps its room on a narrow page
    w = math.max(w, math.min(need(), math.floor(cw * 0.6))) -- a long choice, or a narrow cell in a card: grow up to 60% to fit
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
  remember(self, "number", text, get, set)
  local lbl = label(self, text)
  local box = field(self.f, 70)
  claim(self, box, get, true)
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
  remember(self, "textField", text, get, set, wide)
  local lbl = label(self, text)
  local box = field(self.f, 150, true)
  claim(self, box, get, true)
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
  remember(self, "segments", text, options, get, set, shown)
  local lbl = text and label(self, text)
  if lbl and shown then self.records[#self.records].shown = shown end
  local n, gap = #options, 4
  local btns = {}
  for i, o in ipairs(options) do
    local b = S.Button(self.f, o.label, 80, nil, function() set(o.key); self.refresh() end)
    btns[o.key] = b
    btns[i] = b
  end
  claim(self, btns[1], get, true)
  local c = { lbl = lbl, ctl = btns[1] }
  addExtras(self, c)
  self:reg(function()
    local cur = get()
    for _, o in ipairs(options) do btns[o.key]:SetSelected(o.key == cur) end
  end)
  self:row(function(x, y, w)
    local on = not shown or shown()
    if lbl then lbl:SetShown(on) end
    for _, b in ipairs(btns) do b:SetShown(on) end
    if not on then placeExtras(self, c, x, y, 0); return 0 end
    local bh = btns[1]:GetHeight()
    local rh = math.max(S.RowH(24), bh)
    local lx, lh = 0, 0
    if lbl then
      lx = math.min(220, math.floor(w * 0.36))
      c.lw = lx - 10
      lbl:SetWidth(lx - 10)
      lbl:ClearAllPoints() -- placed before it is measured (see placeCell)
      lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5)
      lh = math.ceil(lbl:GetStringHeight() or 0)
      local ln = c.link and (math.ceil(c.link:GetHeight() or 0) + 2) or 0
      c.lift = math.max(0, math.floor((rh - lh - ln) / 2))
      lbl:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + 2, y - 5 - c.lift)
      placeLink(c, lbl)
      lh = lh + ln
    end
    local bw = math.floor((w - lx - gap * (n - 1)) / n)
    for i, b in ipairs(btns) do
      b:SetWidth(bw)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x + lx + (i - 1) * (bw + gap), y - 4 - math.floor((rh - bh) / 2))
    end
    local h = math.max(rh, lh) + 9
    placeExtras(self, c, x, y, h)
    return h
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
-- option is on, dim when it is off (offKey). options = { {key=, label=}, ... }. wide: as in addCell. help: its tooltip
-- line (Body:help). Returns the button.
function Body:cycle(text, options, get, set, offKey, wide, help)
  remember(self, "cycle", text, options, get, set, offKey, wide, help)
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
  claim(self, btn, get, true)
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
  self:help(help)
  return btn
end

-- A child frame whose rows lay out inside it, as one row of this body (so it can be shown, hidden, dimmed or
-- moved as one). fill(body) builds its rows. blk:setShown(bool) hides it and takes it out of the layout.
-- o.skip: as in Body:row.
function Body:block(fill, o)
  o = o or {}
  local g = CreateFrame("Frame", nil, self.f)
  g:SetSize(DEFAULT_W, 1)
  local cb = newBody(g, self.page, self.section, self.tab, self.regs, self.records)
  cb.parent, cb.ptab, cb.replay = self, self.ptab, self.replay
  local blk = { frame = g, body = cb }
  function blk:setShown(on) g:SetShown(on) end
  self.kids = self.kids or {}
  self.kids[#self.kids + 1] = cb
  fill(cb)
  self:row(function(x, y, w)
    if not g:IsShown() then return 0 end
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y)
    g:SetWidth(w)
    cb.y0 = y
    local h = cb:relayout(w, (self.lead or 0) + x)
    g:SetHeight(math.max(1, h))
    return h
  end, { skip = o.skip })
  return blk
end

-- Disable the controls as well as dimming the block, those of the blocks inside it too. Mouse wheel still scrolls
-- the page.
local function disableAll(body, off)
  for _, disable in ipairs(body.disable) do disable(off) end
  for _, kid in ipairs(body.kids or {}) do disableAll(kid, off) end
end

function Body:gate(blk, off)
  self:reg(function()
    local dim = off()
    blk.frame:SetAlpha(dim and DIM or 1)
    disableAll(blk.body, dim)
  end)
end

-- Rows only Goblinomics mode has: hidden in Ledger mode, and so are their search records (rec.pro).
function Body:pro(fill)
  local list = self.records
  local was = list.pro
  list.pro = true
  local blk = self:block(fill)
  list.pro = was
  self:reg(function() blk:setShown(A.Mode.Pro()) end)
  return blk
end

-- The first line of a module's note: what it is, for its card's header.
local function noteHead(note) return (note or ""):match("^[^\n]*") end

-- A small muted text button (gold while hovered): a card's Reset, an Essentials row's way to its home tab, the
-- Changed view's Open. Returns the button; b.fs is its text, b:SetLabel(text) changes it and its width.
local function linkButton(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b.fs = S.Text(b, S.FONT_SMALL, "LEFT", C.muted)
  b.fs:SetPoint("LEFT", b, "LEFT", 0, 0)
  b.fs:SetWordWrap(false)
  function b:SetLabel(t)
    b.fs:SetText(t)
    local w = b.fs.GetUnboundedStringWidth and b.fs:GetUnboundedStringWidth() or b.fs:GetStringWidth()
    b:SetSize(math.ceil(w or 0) + 2, math.max(12, math.ceil(b.fs:GetStringHeight() or 0) + 2))
  end
  b:SetLabel(text)
  S.OnTextSize(function() b:SetLabel(b.fs:GetText() or "") end)
  b:SetScript("OnEnter", function() S.BindText(b.fs, C.gold) end)
  b:SetScript("OnLeave", function() S.BindText(b.fs, C.muted) end)
  b:SetScript("OnClick", onClick)
  return b
end

-- A section card (SE.CARDS key of this section): a framed box whose header holds the title, a muted line on what it
-- does now, a Reset link while one of its settings is off its default, and its switch at the right (its module,
-- A.Modules, or the settings key def.sw stands for), then its settings, always shown. A module's card starts with the
-- rest of its note and, in orange, what it or the modules on lose while one is off; while the module is off o.fill's
-- rows dim and take no clicks, o.top's (above them) and o.free's (under them) do not. A Goblinomics-only card is hidden
-- in Ledger mode. o.summary() -> the header's line (default: the module note's first line, "Off" while the switch is
-- off, else "On"); o.get() / o.set(on): the def.sw switch; o.words: more text its search record holds. The title is
-- indexed as a "section" record of the card. page.cards[key] is { frame, name, summary, switch, reset, body, def, rec }.
function Body:feature(key, o)
  o = o or {}
  local page, section = self.page, self.section
  local def = SE.CardDef(section, key)
  local mod = def.module
  local m = mod and A.Modules.Def(mod)
  local list = self.records
  local wasPro, wasUnder = list.pro, list.under
  list.pro, list.under = def.pro or wasPro, nil
  local title = SE.CardLabel(def)
  local rec = { section = section, tab = key, text = o.words and (title .. " " .. o.words) or title, kind = "section",
    body = self, pro = list.pro }
  list[#list + 1] = rec

  local card = CreateFrame("Frame", nil, self.f)
  card:SetSize(DEFAULT_W, 40)
  card.bg = card:CreateTexture(nil, "BACKGROUND")
  card.bg:SetAllPoints()
  S.SetColor(card.bg, C.hi, 0.04)
  card.edge = S.Border(card, C.rowline)
  local name = S.Text(card, S.FONT_NORMAL, "LEFT", C.gold)
  name:SetWordWrap(true)
  name:SetText(title)
  local sum = S.Text(card, S.FONT_SMALL, "LEFT", C.muted)
  sum:SetWordWrap(true)
  local rule = card:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  S.SetColor(rule, C.rowline)
  local function on()
    if mod then return A.Modules.On(mod) end
    if def.sw then return o.get() and true or false end
    return true
  end
  local sw
  if mod or def.sw then
    sw = S.Check(card, "", function()
      if mod and A.Modules.Blocked(mod) then self.refresh(); return end -- off for this character: the account's switch stays
      local v = not on()
      if mod then A.Modules.Set(mod, v) else o.set(v) end
      self.refresh()
    end, nil, nil, nil, true)
    sw:SetScript("OnEnter", function(self_)
      local tip = S.Tip(self_, "ANCHOR_RIGHT")
      if not tip then return end
      local now = on()
      tip:Title(title)
      tip:Line(now and L["On"] or L["Off"], "white")
      tip:Hint("click", now and L["turn it off"] or L["turn it on"]):Show()
    end)
    sw:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    if def.sw then self.page.keys[def.sw] = { section, key, control = sw, get = o.get, ptab = self.ptab } end
  end
  local reset = linkButton(card, L["Reset"], function() page.resetCard(section, key) end)
  reset:SetFrameLevel(card:GetFrameLevel() + 2)
  reset:HookScript("OnEnter", function(b)
    local tip = S.Tip(b, "ANCHOR_RIGHT")
    if tip then tip:Title(title):Line(L["Back to its default"], "white"):Show() end
  end)
  reset:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  local inner = CreateFrame("Frame", nil, card)
  inner:SetSize(DEFAULT_W, 1)
  local cb = newBody(inner, page, section, key, self.regs, list)
  cb.parent, cb.ptab = self, self.ptab
  if m then
    local note = cb:note("")
    cb:reg(function()
      local rest = (m.note or ""):match("^[^\n]*\n(.*)$") or ""
      local extra = A.Modules.Lost(mod) or A.Modules.Effects(mod)
      local blocked = A.Modules.Blocked(mod)
      if blocked then extra = extra and (blocked .. "\n" .. extra) or blocked end
      if extra then rest = (rest ~= "" and (rest .. "\n") or "") .. S.Color(extra, "orange") end
      note:SetText(rest)
    end)
  end
  if o.top then cb:block(o.top) end
  if o.fill then
    local blk = cb:block(o.fill)
    if mod then cb:gate(blk, function() return not A.Modules.On(mod) end) end
  end
  if o.free then cb:block(o.free) end
  list.pro, list.under = wasPro, wasUnder

  local function summary()
    if o.summary then return o.summary() end
    if not on() then return L["Off"] end
    if m then return noteHead(m.note) end
    return def.sw and L["On"] or ""
  end
  self:reg(function()
    sum:SetText(summary() or "")
    if sw then sw:SetChecked(on()) end
    name:SetAlpha(on() and 1 or DIM)
  end)
  local function shown() return SE.CardShown(def) end
  self:row(function(x, y, w)
    if not shown() then card:Hide(); return 0 end
    card:Show()
    rec.rowY = y
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y)
    card:SetWidth(w)
    local changed = page.cardChanged(section, key) > 0
    reset:SetShown(changed)
    local swW = sw and (sw:GetWidth() + 8) or 0
    local rW = changed and (reset:GetWidth() + 10) or 0
    local textW = math.max(40, w - 2 * CARD_PAD - swW - rW)
    name:SetWidth(textW)
    name:ClearAllPoints()
    name:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -8)
    local nh = math.ceil(name:GetStringHeight() or 12)
    sum:SetWidth(textW)
    sum:ClearAllPoints()
    sum:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    local t = sum:GetText()
    local sh = (t and t ~= "") and (math.ceil(sum:GetStringHeight() or 0) + 2) or 0
    local headH = math.max(S.RowH(30), 8 + nh + sh + 8)
    if sw then
      sw:ClearAllPoints()
      sw:SetPoint("RIGHT", card, "TOPRIGHT", -CARD_PAD + 3, -headH / 2)
    end
    reset:ClearAllPoints()
    reset:SetPoint("RIGHT", card, "TOPRIGHT", -CARD_PAD - swW, -headH / 2)
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -headH)
    rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -CARD_PAD, -headH)
    inner:ClearAllPoints()
    inner:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -(headH + 6))
    inner:SetWidth(w - 2 * CARD_PAD)
    cb.y0 = y - headH - 6
    local bh = cb:relayout(w - 2 * CARD_PAD, (self.lead or 0) + x + CARD_PAD)
    inner:SetHeight(math.max(1, bh))
    rule:SetShown(bh > 0)
    local h = headH + (bh > 0 and (6 + bh + CARD_PAD) or 0)
    card:SetHeight(h)
    return h + CARD_GAP
  end)
  page.cards[key] = { frame = card, name = name, summary = sum, switch = sw, reset = reset, body = cb, def = def,
    rec = rec }
  return page.cards[key]
end

-- A framed box in a section card's look with only a title (no switch, no summary): fill(body) builds its rows. The
-- Essentials tab is one. Returns the box's body.
function Body:box(title, fill)
  local card = CreateFrame("Frame", nil, self.f)
  card:SetSize(DEFAULT_W, 40)
  card.bg = card:CreateTexture(nil, "BACKGROUND")
  card.bg:SetAllPoints()
  S.SetColor(card.bg, C.hi, 0.04)
  card.edge = S.Border(card, C.rowline)
  local name = S.Text(card, S.FONT_NORMAL, "LEFT", C.gold)
  name:SetWordWrap(true)
  name:SetText(title)
  local rule = card:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  S.SetColor(rule, C.rowline)
  local inner = CreateFrame("Frame", nil, card)
  inner:SetSize(DEFAULT_W, 1)
  local cb = newBody(inner, self.page, self.section, self.tab, self.regs, self.records)
  cb.parent, cb.ptab, cb.replay = self, self.ptab, self.replay
  fill(cb)
  self:row(function(x, y, w)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, y)
    card:SetWidth(w)
    name:SetWidth(w - 2 * CARD_PAD)
    name:ClearAllPoints()
    name:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -8)
    local headH = math.max(S.RowH(30), 8 + math.ceil(name:GetStringHeight() or 12) + 8)
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -headH)
    rule:SetPoint("TOPRIGHT", card, "TOPRIGHT", -CARD_PAD, -headH)
    inner:ClearAllPoints()
    inner:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -(headH + 6))
    inner:SetWidth(w - 2 * CARD_PAD)
    cb.y0 = y - headH - 6
    local bh = cb:relayout(w - 2 * CARD_PAD, (self.lead or 0) + x + CARD_PAD)
    inner:SetHeight(math.max(1, bh))
    local h = headH + 6 + bh + CARD_PAD
    card:SetHeight(h)
    return h + CARD_GAP
  end)
  return cb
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

-- A money field: copper, blank stores none (or the default shows); an amount out of range is stored as none.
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

-- Values for a card's header line, joined.
local function joined(list) return table.concat(list, ", ") end

-- Each section is its cards, in SE.CARDS order (Body:feature).
local function buildSections(add, page)
  -- The counts, the backup info and the price status walk big tables: each is recomputed only when its own stamp
  -- moves (the data version, the backups' times, the price recorder's passes), not on every refresh.
  local memo = {}
  local function cached(name, stamp, build)
    local m = memo[name]
    if not m or m.stamp ~= stamp then m = { stamp = stamp, v = build() }; memo[name] = m end
    return m.v
  end

  -- General ----------------------------------------------------------------------
  add("everyday", function(b)
    b:feature("mode", { get = function() return A.Mode.Pro() end, set = function(v) setMode(page, v) end,
      summary = function() return A.Mode.Pro() and L["On"] or A.Mode.ABOUT end,
      top = function(o)
        o:note(A.Mode.ABOUT)
        o:key("ahGoblinomics"):check(L["Goblinomics while the AH is open"], function() return st().ahGoblinomics == true end,
          function(v) st().ahGoblinomics = v and true or nil end, nil, true)
        o:sub(L["On while the AH is open, off when it closes.\nSwitching by hand keeps your choice."])
      end })

    local function pages()
      local list = {}
      for _, t in ipairs(UI.PAGES) do
        if t.modes.ledger and A.Modules.PageOn(t.key) then list[#list + 1] = { value = t.name, text = t.label } end
      end
      return list
    end
    local function opensOn()
      local v = st().defaultTab
      for _, t in ipairs(UI.PAGES) do
        if t.modes.ledger and A.Modules.PageOn(t.key) and t.name == UI.PageKey(v or "") then return v end
      end
      return "ledger"
    end
    local ranges = {}
    for _, r in ipairs(M.RANGES) do ranges[#ranges + 1] = { value = r.key, text = r.full or r.label } end
    b:feature("window", {
      summary = function()
        local name, where = UI.PageKey(A.Mode.Pro() and "ledger" or opensOn()), nil
        for _, t in ipairs(UI.PAGES) do if t.name == name then where = t.label end end
        local range = UI.Range()
        for _, r in ipairs(ranges) do if r.value == range then range = r.text end end
        return L["Opens on %s, %s"]:format(where or name, range)
      end,
      top = function(o)
        local dd = o:key("defaultTab"):dropdown(L["Opens on (Ledger)"], pages, opensOn,
          function(v) st().defaultTab = v end, nil, function() return not A.Mode.Pro() end)
        dd.frame.isOpensOn = true
        o:sub(L["Goblinomics always opens on the Ledger page."])
        o:key("range"):dropdown(L["Time range"], ranges, UI.Range, function(v) UI.SetRange(v); UI.ChangedNow() end)
        -- Ledger page (FAL-402): its layout per mode (DeskData.Layout), each a pick of two with a line on what it
        -- shows; Same layout in both modes makes it one pick.
        o:head(L["Ledger page"])
        local DD = A.DeskData
        page.homeSame = o:key("homeSame"):check(L["Same layout in both modes"], function() return st().homeSame == true end,
          function(v) DD.SetSame(st(), v, A.Mode.Pro()) end, nil, true)
        local options = { { key = "simple", label = L["Simple"] }, { key = "detailed", label = L["Detailed"] } }
        page.homePicks = {}
        for _, m in ipairs({ { false, L["Ledger"], "homeLedger" }, { true, L["Goblinomics"], "homeGob" } }) do
          local pro = m[1]
          page.homePicks[m[3]] = o:key(m[3]):segments(m[2], options, function() return DD.Layout(st(), pro) end,
            function(v) DD.SetLayout(st(), pro, v) end)
        end
        o:note(L["Simple"] .. ": " .. L["Three tiles, net worth, the profit chart and where gold came from."])
        o:note(L["Detailed"] .. ": " .. L["Five tiles, wealth with held stock, sources by colour and linked hover."])
        o:head(L["Windows"])
        local WF = UI.WindowFade
        o:key("fadeMoving"):check(L["Fade Ledger windows while your character moves"],
          function() return WF.Enabled(st()) end, function(v) st().fadeMoving = v and true or nil; WF.Update() end)
        o:key("fadeMovingPct"):dropdown(L["Opacity while moving"], choices(WF.PCT_CHOICES, function(n) return n .. "%" end),
          function() return WF.Pct(st()) end, function(v) st().fadeMovingPct = v; WF.Update() end, nil,
          function() return WF.Enabled(st()) end)
        o:gap(6)
        o:action(L["Reset window"], function() UI.ResetWindow() end,
          { w = 140, note = function() return L["Puts the window back at its default place and size."] end })
      end })

    -- the EllesmereUI skin is offered while EllesmereUI is loaded; a saved one shows (and draws) as the default without it
    local function skins()
      local out = {}
      for _, k in ipairs(A.DB.SKIN_KEYS) do
        if k ~= "ellesmere" or A.Ellesmere.Loaded() then out[#out + 1] = { value = k, text = UI.Themes[k].label } end
      end
      return out
    end
    local function skinKey() return A.Ellesmere.SkinName(st().skin or A.DB.DEFAULT_SKIN) end
    local function pct(c) return string.format("%d%%", math.floor(c * 100 + 0.5)) end
    b:feature("look", {
      summary = function()
        local th = UI.Themes[skinKey()]
        return joined({ th and th.label or skinKey(), pct(SE.Scale(st())), SE.TextSize(st()).label })
      end,
      top = function(o)
        o:key("skin"):dropdown(L["Skin"], skins, skinKey, function(v)
          st().skin = v
          if S.theme.name ~= v then S.SetTheme(v) end
        end)
        o:key("font"):segments(L["Font"], SE.FONTS, function() return SE.Font(st()) end, function(key)
          SE.SetFont(st(), key)
          S.ApplyTextSize(SE.TextOffset(st()))
          UI.RefreshSettings()
          A.Data.Changed()
        end, A.Ellesmere.Loaded)
        local scales = {}
        for _, c in ipairs(SE.SCALES) do scales[#scales + 1] = { value = c, text = pct(c) } end
        o:key("scale"):dropdown(L["Scale"], scales, function() return SE.Scale(st()) end, function(v)
          SE.SetScale(st(), v)
          UI.ApplyScale()
        end)
        local sizes = {}
        for _, t in ipairs(SE.TEXT_SIZES) do sizes[#sizes + 1] = { key = t.key, label = t.label } end
        o:key("textSize"):segments(L["Text size"], sizes, function() return SE.TextSize(st()).key end, function(key)
          SE.SetTextSize(st(), key)
          S.ApplyTextSize(SE.TextOffset(st()))
          UI.RefreshSettings()
          A.Data.Changed()
        end)
      end })

    b:feature("minimap")

    local actions = {} -- every key row's binding action, for the header's count
    b:feature("keys", {
      summary = function()
        local n = 0
        for _, action in ipairs(actions) do if SE.BoundKeys(action)[1] then n = n + 1 end end
        return L["%d of %d keys bound"]:format(n, #actions)
      end,
      top = function(o)
        o:head(L["Window"])
        page.keyRows = {}
        local rows = {}
        local function showAll() for _, r in ipairs(rows) do r.show() end end
        -- one binding: the label on the left, the key button and Clear at the right (click, press a key, Escape cancels)
        local function keyRow(text, action)
          local keyBtn = S.Button(o.f, L["Not Bound"], 170, nil)
          local clear = S.Button(o.f, L["Clear"], 70, nil)
          local lbl = label(o, text)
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
          actions[#actions + 1] = action
          page.keyRows[action] = { button = keyBtn, clear = clear, capture = cap }
          o:reg(show)
          -- the cell's control is Clear at the right edge; the key button sits left of it
          addCell(o, lbl, clear, function(c, x, y, cw)
            local rh = keyBtn:GetHeight()
            local h = placeCell(o, c, x, y, cw, 170 + 6 + clear:GetWidth(), rh)
            keyBtn:ClearAllPoints()
            keyBtn:SetPoint("RIGHT", clear, "LEFT", -6, 0)
            return h
          end, true)
        end
        keyRow(L["Toggle window"], SE.ACTION)
        o:sub(L["Click the button, then press the key. Escape cancels."])
        o:head(L["Sniper"])
        keyRow(L["Scan the next item"], "FAL_SNIPE_SCAN")
        keyRow(L["Buy next (press again to confirm)"], "FAL_SNIPE_BUY")
        keyRow(L["Mass buy next (press again to confirm)"], "FAL_MASS_BUY")
        o:head(L["Disenchant"])
        keyRow(L["Disenchant next"], "CLICK FALDEButton:LeftButton")
        o:head(L["Services"])
        for _, h in ipairs(UI.Helpers.LIST) do -- each helper's window (Bindings.xml: FAL_HELPER_<KEY>)
          keyRow(L["Open or close %s"]:format(h.label), "FAL_HELPER_" .. h.key:upper())
        end
        o:action(L["Open Key Bindings"], openKeyBindings, { w = 160,
          note = function() return L["The game's own list shows these keys too, under AddOns."] end })
      end })

    b:feature("help", {
      summary = function() return L["Questions and answers, and what changed (also /fal help)."] end,
      top = function(o)
        o:key("whatsNewPopup"):check(L["Show what's new after an update"],
          function() return st().whatsNewPopup ~= false end, function(v) if v then st().whatsNewPopup = nil else st().whatsNewPopup = false end end)
        o:sub(L["A short list of what changed, once after each update. Off: one chat line says so instead (/fal new opens it)."])
        o:action(L["Help and what's new"], function() UI.OpenHelp() end, { w = 200,
          note = function() return L["Questions and answers, and what changed (also /fal help)."] end })
      end })
  end)

  -- Selling ----------------------------------------------------------------------
  add("selling", function(b)
    local AL = A.Alerts
    b:feature("cards", {
      summary = function()
        local n = 0
        for _, kind in ipairs({ "sold", "won", "undercut" }) do if AL.Enabled(st(), kind) then n = n + 1 end end
        return L["%d of %d on"]:format(n, 3)
      end,
      top = function(o)
        o:key("alertSold"):check(L["Card when a posting sells"],
          function() return AL.Enabled(st(), "sold") end, function(v) st().alertSold = v and true or false end, nil, true)
        o:key("alertWon"):check(L["Card when you win an auction"],
          function() return AL.Enabled(st(), "won") end, function(v) st().alertWon = v and true or false end, nil, true)
        o:key("alertUndercut"):check(L["Card when a scan at the AH finds you undercut"],
          function() return AL.Enabled(st(), "undercut") end, function(v) st().alertUndercut = v and true or false end, nil, true)
        o:key("alertSound"):check(L["Sound with each card"],
          function() return AL.SoundOn(st()) end, function(v) st().alertSound = v and true or false end, nil, true)
        o:key("alertPos"):action(L["Reset the cards' position"], function() UI.AlertCard.ResetPosition() end, { w = 200 })
      end })

    b:feature("ahpanel", { fill = function(o)
      o:key("cancelSkipsLeave"):check(L["Cancel undercut skips ones better left up"],
        function() return A.UndercutScan.SkipsLeave() end, function(v) st().cancelSkipsLeave = v and true or nil; UI.RefreshAHPanel() end)
      o:note(L["The Undercut tab weighs each cancel: the deposit it loses and the new one against what a repost earns.\nOff: Cancel undercut still takes the biggest undercut first."])
    end })

    -- Sell verdict (FAL-603): how the AH / vendor / disenchant word on item tooltips and My Bags rows is worked out
    -- (Verdict.Settings reads these keys).
    local function margin() return ("%g%%"):format(st().verdictMargin or A.Verdict.DEFAULT_MARGIN) end
    b:feature("verdict", {
      summary = function() return L["AH must beat vendor by"] .. " " .. margin() end,
      top = function(o)
        -- a switch that is on unless false: off stores false, on stores nothing
        local function onCheck(key, label, help)
          o:key(key):check(label, function() return st()[key] ~= false end,
            function(v) if v then st()[key] = nil else st()[key] = false end; A.Data.Changed() end)
          o:sub(help)
        end
        o:key("verdictMargin"):textField(L["AH must beat vendor by"], margin,
          function(text)
            local v
            if text:match("^%s*$") then v = A.Verdict.DEFAULT_MARGIN
            else v = tonumber(text:match("^%s*(%d[%d%.]*)%s*%%?%s*$") or text:match("^%s*(%.%d+)%s*%%?%s*$")) end
            if not v then return end -- not a percent: the field shows the saved value again
            v = math.min(v, 1000)
            if v == A.Verdict.DEFAULT_MARGIN then v = nil end
            if v ~= st().verdictMargin then st().verdictMargin = v; A.Data.Changed() end
          end)
        o:sub(L["The AH has to pay this much more than the vendor, after its cut and deposit, or the verdict says vendor. 0% turns the margin off: the AH wins whenever it pays even a copper more."])
        onCheck("verdictDEMargin", L["Disenchant needs the same margin"],
          L["Disenchanting also has to beat the vendor by that percent. Off: it wins whenever it pays more."])
        onCheck("verdictPriceNow", L["Price the AH at today's listings"],
          L["Sells at the usual price, but lower when Auctionator's price today is under it, by no more than that price usually swings. Off: always the usual price."])
        onCheck("verdictRelist", L["Count relisting for items that rarely sell"],
          L["When your sales or AH scans show an item sells rarely, the lost deposit counts every repost until it sells (never more than the item is worth). Off: one posting's deposit."])
        onCheck("verdictJunk", L["Grey items and white gear you never sold say vendor"],
          L["Grey items and white weapons and armor you never sold on the AH go to the vendor, whatever the AH pays. Off: they get a verdict like any other item."])
        onCheck("trendSmooth", L["Trend rows ignore one-day misprices"],
          L["Compares the typical price of the first three days with the last three, and skips days priced under the vendor's, so one 1c listing does not read as +900%."])
        onCheck("verdictStackChance", L["My Bags: not every unit of a stack sells"],
          L["A stack's AH value counts only the units expected to sell in time. The rest are worth the vendor price when a vendor buys them. Off: every unit counts as sold."])
        o:key("bagsWaitMark"):check(L["Mark vendor items worth waiting for"],
          function() return st().bagsWaitMark == true end, function(v) st().bagsWaitMark = v and true or nil; A.Data.Changed() end)
        o:sub(L["Adds (wait) to a My Bags row whose best way today is the vendor but whose usual AH price (the mean of its last 60 days) would pay more after the AH cut and deposit."])
      end })

    b:feature("sellguard", { fill = function(o)
      o:key("sellGuardPaid"):check(L["Also cover posts under what I paid"],
        function() return st().sellGuardPaid == true end, function(v) st().sellGuardPaid = v and true or nil; A.Data.Changed() end)
      o:note(L["Post also locks when the post pays less than you paid, after the AH cut and deposit: your own cost, else the purchases you still hold, else all your purchases or crafts. No cost known: no lock."])
    end })
    b:feature("scanspeed")

    -- The switch shows in both modes (Vendor drives the Bags Vendor column, tooltips and the verdict); the vendor deals
    -- list it tunes is Goblinomics only.
    b:feature("vendor", { fill = function(o)
      o:pro(function(g)
        local margins = {}
        for _, v in ipairs(A.VendorDeals.MARGIN_CHOICES) do margins[#margins + 1] = { value = v, text = string.format("%.0f%%", v * 100) } end
        g:key("vendorMargin"):dropdown(L["Use-then-vendor margin"], margins, function() return A.VendorDeals.Margin() end,
          function(v) st().vendorMargin = v; A.Data.Changed() end, function(v) return string.format("%.0f%%", v * 100) end)
        g:key("vendorGear"):check(L["List gear to use then vendor"], function() return A.VendorDeals.GearOn() end,
          function(v) st().vendorGear = v and true or false; A.Data.Changed() end)
      end)
    end })

    b:feature("disenchant", { fill = function(o)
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
    end })
  end)

  -- Mail -------------------------------------------------------------------------
  add("mail", function(b)
    local ME = A.MailExpiry
    local function dayLabel(n) return n == 1 and L["1d"] or L["%sd"]:format(n) end
    b:feature("mailexpiry", {
      summary = function()
        if not A.Modules.On("mailexpiry") then return L["Off"] end
        return L["Mail warning: expiring within"] .. " " .. dayLabel(ME.Days(st()))
      end,
      fill = function(o)
        local mailDays = {}
        for _, n in ipairs(ME.DAYS_CHOICES) do mailDays[#mailDays + 1] = { value = n, text = dayLabel(n) } end
        o:key("mailExpiryDays"):dropdown(L["Mail warning: expiring within"], mailDays, function() return ME.Days(st()) end,
          function(v) st().mailExpiryDays = v end)
      end })

    b:feature("summary", {
      get = function() return A.MailSummary.Enabled(st()) end, set = function(v) st().mailSummary = v and true or false end,
      top = function(o)
        o:key("mailToastPos"):action(L["Reset the summary's position"], function() UI.MailToast.ResetPosition() end, { w = 200 })
      end })

    b:feature("awayreport")

    b:feature("mailhelper", { fill = function(o)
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
      o:action(L["Reset Take gold position"], function() UI.ResetMailGoldPosition() end,
        { w = 200, note = function() return L["Back beside the mail frame"] end })
      o:action(L["Reset panel position"], function() UI.ResetMailHelperPosition() end,
        { w = 200, note = function() return L["Back beside the mail frame"] end })
    end })
  end)

  -- Bags and loot ----------------------------------------------------------------
  add("bags", function(b)
    local BB = A.BagBadges
    b:feature("bags", { fill = function(o)
      o:key("bagBadges"):check(L["Sell badges on bag items (/fal badges on | off)"],
        function() return BB.Enabled(st()) end, function(v) st().bagBadges = v and true or nil; BB.Apply() end)
      o:sub(L["AH: post it on the AH (BW at the Blackwater AH), DE: disenchant, V: vendor, K: keep. The way the Bags page sells it."])
      o:key("bagBadgeCorner"):dropdown(L["Badge corner"], choices(BB.CORNERS, function(c) return BB.CORNER_LABEL[c] end),
        function() return BB.Corner(st()) end, function(v) st().bagBadgeCorner = v; BB.Apply() end, nil,
        function() return BB.Enabled(st()) end)
      o:help(L["Baganator puts the badge in this corner the first time it sees it; after that, its own corner settings decide."])
    end })

    -- the drop cards come from your loot, with or without the Farming page
    local AL = A.Alerts
    b:feature("farming", { free = function(o)
      o:key("alertDrop"):check(L["Card when you loot a valuable drop"],
        function() return AL.Enabled(st(), "drop") end, function(v) st().alertDrop = v and true or false end, nil, true)
      o:key("alertDropMin"):dropdown(L["Valuable from"], choices(AL.DROP_MINS, A.Util.CoinsShort),
        function() return AL.DropMin(st()) end, function(v) st().alertDropMin = v end, A.Util.CoinsShort,
        function() return AL.Enabled(st(), "drop") end)
      o:help(L["A drop worth this much or more gets a card: its count at today's AH value after the cut, else its vendor price."])
      -- mob worth on nameplates (UI/Nameplates.lua): each change redraws the plates shown, as does a reset
      local NP = A.Nameplates
      local function plateOn() return NP.Enabled(st()) end
      local function set(key) return function(v) st()[key] = v; NP.Apply() end end
      for _, key in ipairs({ "plateWorth", "plateWorthMin", "plateWorthAt", "plateWorthSize", "plateWorthX", "plateWorthY" }) do
        page.onReset[key] = NP.Apply
      end
      o:key("plateWorth"):check(L["Mob worth on nameplates"], plateOn,
        function(v) st().plateWorth = v and true or nil; NP.Apply() end, nil, true)
      o:help(L["On the nameplate of a mob you looted: what a kill gave you on average, its drops at today's Auctionator price and its coin. Grey under %d kills."]:format(A.Farming.FEW_KILLS))
      local function worthText(v) return v == 0 and L["Any"] or A.Util.CoinsShort(v) end
      o:key("plateWorthMin"):dropdown(L["Nameplate worth from"], choices(NP.MIN_WORTHS, worthText),
        function() return NP.MinWorth(st()) end, set("plateWorthMin"), worthText, plateOn)
      o:key("plateWorthAt"):dropdown(L["Place on the nameplate"], choices(NP.PLACES, function(p) return NP.PLACE_LABEL[p] end),
        function() return NP.Place(st()) end, set("plateWorthAt"), function(p) return NP.PLACE_LABEL[p] or tostring(p) end, plateOn)
      o:key("plateWorthSize"):dropdown(L["Nameplate text size"], choices(NP.SIZES, tostring),
        function() return NP.Size(st()) end, set("plateWorthSize"), tostring, plateOn)
      local function nudgeText(v) return (type(v) == "number" and v > 0) and ("+" .. v) or tostring(v) end
      o:key("plateWorthX"):dropdown(L["Nudge right"], choices(NP.NUDGES, nudgeText),
        function() return (NP.Nudge(st())) end, set("plateWorthX"), nudgeText, plateOn)
      o:key("plateWorthY"):dropdown(L["Nudge up"], choices(NP.NUDGES, nudgeText),
        function() return select(2, NP.Nudge(st())) end, set("plateWorthY"), nudgeText, plateOn)
      o:help(L["Pixels; a negative number goes the other way. With Plater or ElvUI nameplates the text is placed by the game's own plate, which they hide: nudge it to line up with theirs."])
    end })

    b:feature("shopping")
  end)

  -- Tooltips ---------------------------------------------------------------------
  add("tooltips", function(b)
    -- The switch is the module "Item tooltip lines" (A.Modules): off dims the settings under the editor.
    b:feature("tooltip", {
      top = function(o)
        o:own("tooltip", nil, function() return T.Config() end) -- the saved table holds every default once a tooltip shows
        -- the lines, their order, the presets and the switches around the block live in the Tooltip Editor
        -- (UI/TooltipEditor.lua): their names are indexed on the editor card's button (rec.via: the text a hit lands
        -- on), so a search for one lands there. The card opens the editor, as does /fal tooltips.
        local function via(rec) if rec then rec.via = L["Open Tooltip Editor"] end end
        for _, line in ipairs(T.LINES) do via(o:index(line.label)) end
        for _, text in ipairs({ L["Presets"], L["Last sold and last bought under Auctionator's prices"], L["Show the \"Hold <key> for more\" hint"],
          L["Game sell price line"], L["Sell verdict goes"], L["Disenchant priced at"], L["Mob and node tooltips"] }) do via(o:index(text)) end
        page.tipEditorBtn = o:card(L["Tooltip Editor"], L["Each line On, with Shift, with Alt or Off, its place in the tooltip, and presets, on a live preview."],
          L["Open Tooltip Editor"], function() UI.TooltipEditor.Open() end)
      end,
      fill = function(o)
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
        o:number(L["Trend threshold (%)"], function() return T.Config().trendThreshold end,
          tipSet(function(cfg, v) cfg.trendThreshold = v end))
        o:help(L["The change in percent from which the trend reads rising or falling."])
        o:number(L["Low supply below (avg listed)"], function() return T.Config().lowSupply end,
          tipSet(function(cfg, v) cfg.lowSupply = v end))
        o:help(L["Fewer units than this on the AH, on average, count as low supply."])
      end })
  end)

  -- Prices and deals -------------------------------------------------------------
  add("market", function(b)
    b:feature("market")

    local function recording() return st().recordPrices ~= false end
    b:feature("history", {
      get = recording, set = function(v) st().recordPrices = v end,
      words = L["Record prices after each Auctionator scan"],
      summary = function()
        if not recording() then return L["Off"] end
        return L["Days to keep price candles"] .. ": " .. dayText(A.Prices.CandleDays())
      end,
      top = function(o)
        o:note(L["Record prices after each Auctionator scan"])
        o:key("recordAllPrices"):check(L["Record every Auctionator item"],
          function() return st().recordAllPrices == true end, function(v) st().recordAllPrices = v end, recording)
        o:sub(A.DB.RecordAllWarning(), C.orange)
        o:key("candleDays"):dropdown(L["Days to keep price candles"], function()
          local list, have = {}, A.Prices.CandleDays()
          local listed = false
          for _, d in ipairs(DAY_CHOICES) do list[#list + 1] = { value = d, text = dayText(d) }; if d == have then listed = true end end
          if not listed then -- a value typed in an older version stays choosable
            list[#list + 1] = { value = have, text = dayText(have) }
            table.sort(list, function(a, c) return a.value < c.value end)
          end
          return list
        end, function() return A.Prices.CandleDays() end, function(v) setRetention(v, A.Prices.CandleWeeks()) end)
        o:key("candleWeeks"):number(L["Weeks to keep weekly history"], function() return A.Prices.CandleWeeks() end,
          function(v) setRetention(A.Prices.CandleDays(), v) end)
        local status = o:note("")
        o:reg(function()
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
        o:head(L["Size"])
        local sizes = o:note(L["Saved data size: press Measure."])
        o:action(L["Measure saved data size"], function()
          sizes:SetText(L["Estimated SavedVariables size (a sample of each part, not exact):"] .. "\n" ..
            table.concat(A.Export.SizeLines(A.Export.Size(A.DB.Get(), AHLEDGER_BAK)), "\n"))
        end, { w = 200 })
      end })

    -- The minimum deal profit is not gated by the Sniper: it also hides disenchant, vendor and craft deals.
    b:feature("sniper", {
      fill = function(o)
        o:key("dealChime"):check(L["Chime on a new deal at the AH"],
          function() return A.Chime.Enabled(st()) end, function(v) st().dealChime = v and true or false end, nil, true)
        o:key("flashOnDeal"):check(L["Flash the taskbar icon with the chime"],
          function() return A.Chime.FlashOn(st()) end, function(v) st().flashOnDeal = v and true or nil end,
          function() return A.Chime.Enabled(st()) end, true)
        o:pro(function(g)
          g:head(L["Sniper"])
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
          g:head(L["Deals"])
          local Picks = A.SniperPicks
          g:key("sniperMinVolume"):dropdown(L["Min listed per day"], choices(Picks.VOLUME_CHOICES, tostring),
            function() return Picks.MinVolume(st()) end, function(v) st().sniperMinVolume = v; A.Data.Changed() end)
          g:key("sniperScanTop"):dropdown(L["Deals searched per scan"], choices(Picks.SCAN_CHOICES, tostring),
            function() return Picks.ScanTop(st()) end, function(v) st().sniperScanTop = v; A.Data.Changed() end)
        end)
      end,
      free = function(o)
        o:pro(function(g)
          g:key("dealMinProfit"):textField(L["Min profit"],
            function() local v = A.Market.MinDealProfit(st()); return v > 0 and A.Util.PlainMoney(v) or "" end,
            function(text)
              local v = text:match("^%s*$") and 0 or A.Cost.ParseMoney(text)
              if not v then return end -- not an amount: the field shows the saved value again
              v = v >= 1 and v < 1e12 and v or nil -- Market.MinDealProfit reads 1e12 and over as off: store it as off
              if v ~= st().dealMinProfit then st().dealMinProfit = v; A.Data.Changed() end
            end, true)
          g:sub(L["Deals that make less are hidden and left out of Plan.\nSniper counts the whole stack, crafts one craft, other deals one item.\nType 50s, 2g or 1g 50s; empty shows every deal."])
        end)
      end })

    local asks = {
      { value = "always", text = L["Always"] },
      { value = "above", text = L["Above an amount"] },
      { value = "rise", text = L["Only when the price went up"] },
    }
    b:feature("safety", {
      summary = function()
        local mode = A.Sniper.AskMode()
        for _, a in ipairs(asks) do if a.value == mode then return L["Ask before paying"] .. ": " .. a.text end end
        return ""
      end,
      top = function(o)
        o:key("sniperAfford"):check(L["Check available gold before buying"],
          function() return A.Sniper.AffordOn() end, function(v) st().sniperAfford = v and true or false; A.Data.Changed() end)
        moneyField(o, "sniperReserve", L["Reserve (never spend below this)"])
        moneyField(o, "sniperSpendCap", L["Most to spend on one purchase"])
        o:note(L["Type 50s, 2g or 1g 50s. Blank: none.\nA reserve applies even with the gold check off."])
        o:key("sniperBagCheck"):check(L["Don't start a buy if its stacks won't fit in your bags"],
          function() return A.Sniper.BagCheckOn() end, function(v) st().sniperBagCheck = v and true or false; A.Data.Changed() end)
        o:key("sniperAsk"):dropdown(L["Ask before paying"], asks, function() return A.Sniper.AskMode() end,
          function(v) st().sniperAsk = v; A.Data.Changed() end, nil, nil, true)
        moneyField(o, "sniperAskAbove", L["Ask above (when asking above an amount)"], A.Sniper.DEFAULT_ASK_ABOVE)
        o:note(L["Nothing is paid until you press Buy in the confirmation window.\nA price over Buy at always asks."])
      end })

    local PC = A.PriceCheck
    local channels = { { "whisper", L["Whispers"] }, { "party", L["Party"] }, { "raid", L["Raid"] }, { "guild", L["Guild"] } }
    b:feature("pc", {
      get = function() return PC.Enabled(st()) end, set = function(v) st().priceCheck = v and true or nil end,
      words = L["Answer !pc price checks in chat (/fal pc on | off)"],
      summary = function()
        if not PC.Enabled(st()) then return L["Off"] end
        local on = {}
        for _, ch in ipairs(channels) do if PC.ChannelOn(st(), ch[1]) then on[#on + 1] = ch[2] end end
        return joined(on)
      end,
      top = function(o)
        o:note(L["Answer !pc price checks in chat (/fal pc on | off)"])
        o:own("priceCheckChannels")
        for _, ch in ipairs(channels) do
          o:check(ch[2], function() return PC.ChannelOn(st(), ch[1]) end,
            function(v) PC.SetChannel(st(), ch[1], v) end, function() return PC.Enabled(st()) end)
        end
      end })
  end)

  -- Crafting ---------------------------------------------------------------------
  add("crafting", function(b)
    b:feature("crafts", { fill = function(o)
      o:pro(function(g)
        local batches = {}
        for _, n in ipairs(A.Crafting.BATCHES) do batches[#batches + 1] = { value = n, text = tostring(n) } end
        g:key("craftBatch"):dropdown(L["Crafts per Auctionator List"], batches, function() return A.Crafting.Batch(st()) end,
          function(v) st().craftBatch = v; A.Data.Changed() end)
        g:key("craftMinProfit"):dropdown(L["Min profit"], choices(A.Crafting.MIN_PROFITS, function(v) return v == 0 and L["Any"] or A.Util.CoinsShort(v) end),
          function() return A.Crafting.MinProfit(st()) end, function(v) st().craftMinProfit = v > 0 and v or nil; A.Data.Changed() end, A.Util.CoinsShort)
      end)
    end })
    b:feature("recipes")
    b:feature("cooldowns")
    b:feature("crates")
    b:feature("helpers")
  end)

  -- Your data --------------------------------------------------------------------
  add("yours", function(b)
    -- the characters on this side of the Hardcore line (Util.OtherRuleset): the others never show here
    local function shownChars()
      local out = {}
      for _, ch in ipairs(Q.Chars(A.DB.Get())) do if not A.Util.OtherRuleset(ch) then out[#out + 1] = ch end end
      return out
    end
    b:feature("chars", {
      summary = function()
        local all, n = shownChars(), 0
        for _, ch in ipairs(all) do if Q.MarkedIgnored(ch) then n = n + 1 end end
        return L["%d characters, %d ignored"]:format(#all, n)
      end,
      top = function(o)
        o:note(L["Ticked characters are ignored in totals, lists and tooltips. Their records stay saved."])
        o:own("ignoredChars")
        local chars = o:list({ rowH = 24, minH = 22, rows = 8,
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
            row.cb:SetChecked(Q.MarkedIgnored(ch))
          end })
        local charsNote = o:note("")
        page.charList = chars
        o:reg(function()
          local all = shownChars()
          chars:Set(all)
          charsNote:SetText(#all == 0 and L["No characters recorded yet."] or "")
        end)
      end })

    b:feature("gold", { top = function(o)
      o:key("includeTransfers"):check(L["Include transfers between my characters in gold totals"],
        function() return st().includeTransfers == true end, function(v) st().includeTransfers = v and true or nil; A.Data.Changed() end)
      o:key("flipsSameChar"):check(L["Flips: match a sale only to purchases by the same character"],
        function() return st().flipsSameChar == true end, function(v) st().flipsSameChar = v and true or nil; A.Data.Changed() end)
    end })

    b:feature("lists", {
      summary = function()
        local db = A.DB.Get()
        return L["%d tags, %d kept, %d ignored"]:format(#A.Tags.List(db), #A.Kept.List(db), #A.IgnoredItems.List(db))
      end,
      top = function(o)
        o:head(L["Tags"])
        o:note(L["Tag items from Stats > By item (right-click a row).\nEach tag gets its own totals on Stats."])
        o:action(L["New tag..."], function() StaticPopup_Show("FAL_NEW_TAG") end, { w = 140 })
        local tags = o:list({ rowH = 28, minH = 24, rows = 6,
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
        local tagsNote = o:note("")
        page.tagList = tags
        o:reg(function()
          local all = A.Tags.List(A.DB.Get())
          tags:Set(all)
          tagsNote:SetText(#all == 0 and L["No tags yet."] or "")
        end)

        o:head(L["Watchlist groups"])
        o:note(L["Groups sort your watched items on the Market page.\nDeleting a group moves its items to Ungrouped."])
        o:own("watchGroups")
        o:action(L["New group..."], function() StaticPopup_Show("FAL_NEW_GROUP") end, { w = 140 })
        local groups = o:list({ rowH = 28, minH = 24, rows = 6,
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
        o:reg(function() groups:Set(A.Watch.Groups(st())) end)

        -- Kept (Ledger/Kept.lua) and ignored (Ledger/IgnoredItems.lua) items: one row per item with when it was marked
        -- and Remove; Clear all asks first (a popup, Core/Settings.lua).
        local function markList(title, blurb, field, marks, clearLabel, popupName, none)
          o:head(title)
          o:note(blurb)
          local list
          list = o:list({ rowH = 26, minH = 24, rows = 8,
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
          local empty = o:note("")
          o:reg(function()
            local all = marks.List(A.DB.Get())
            list:Set(all)
            empty:SetText(#all == 0 and none or "")
          end)
          o:action(clearLabel, function()
            local n = #list.items
            if n > 0 and StaticPopup_Show then StaticPopup_Show(popupName, tostring(n)) end
          end, { w = 140, enabled = function() return #list.items > 0 end })
          return list
        end
        page.keptList = markList(L["Kept items"],
          L["Never suggested for sale.\nRight-click an item, or /fal kept <item>."],
          "kept", A.Kept, L["Clear all kept items..."], "FAL_CLEAR_KEPT", L["No kept items."])
        page.ignoredList = markList(L["Ignored items"],
          L["Hidden from tool lists and advice.\nRight-click a row, or /fal ignore <item>."],
          "ignoredItems", A.IgnoredItems, L["Clear all ignored items..."], "FAL_CLEAR_IGNORED", L["No ignored items."])
      end })

    b:feature("stats")

    -- One row per profile (A.Profiles.List: the active one first). Use switches live; the active row has no Use or Delete.
    b:feature("profiles", {
      summary = function() return A.Profiles.Active() .. " " .. L["(active)"] end,
      top = function(o)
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
          fill = function(row, name)
            row.profile = name
            local active = name == A.Profiles.Active()
            row.name:SetText(active and (name .. "  " .. S.Color(L["(active)"], "gold")) or name)
            row.use:SetShown(not active)
            row.del:SetShown(not active)
          end })
        o:reg(function() page.profileList:Set(A.Profiles.List()) end)
      end })

    b:feature("backup", { top = function(o)
      local counts = o:note("")
      o:reg(function()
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

      o:head(L["Export"])
      o:action(L["Export string..."], function()
        UI.ShowExport(A.Export.Build(A.DB.Get(), time()), L["Export string (Ctrl+C to copy)"])
      end, { note = function() return L["Records and settings as one text (/fal export)."] end })
      local function csvTarget()
        local view = UI.ActiveView()
        if view then return view:ExportPage() end
      end
      o:action(L["Export CSV..."], function()
        local view = UI.ActiveView()
        if view then view:Export() end
      end, { enabled = function() return csvTarget() ~= nil end,
        note = function()
          local _, what = csvTarget()
          return what and L["Exports the %s table."]:format(what) or L["Needs a page with a table"]
        end })

      o:head(L["Import"])
      o:action(L["Import string..."], function() UI.ShowDataImport() end,
        { note = function() return L["Merges or replaces, after a safety copy (/fal import string)."] end })
      local ap = o:action(L["Import Auctionator history"], function() A.AuctionatorPosts.Run() end, {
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
      o:action(L["Import Journalator history"], function() A.JImport.Run() end, {
        enabled = function() return A.JImport.Available() and not A.JImport.running end,
        note = function()
          return A.JImport.Available() and S.Color(L["Journalator found."], "green") .. " " .. L["Imports its auction history."]
            or L["Journalator not found. Imports its auction history when it is installed."]
        end })
      o:action(L["Import Forever Profiteer history"], function() A.ProfiteerImport.Run() end, {
        enabled = function() return A.ProfiteerImport.Available() and not A.ProfiteerImport.running end,
        note = function()
          return A.ProfiteerImport.Available()
            and S.Color(L["Forever Profiteer found."], "green") .. " " .. L["Imports its auction history and other gold."]
            or L["Forever Profiteer not found. Imports its ledger when it is installed and enabled."]
        end })
      o:action(L["Import TSM CSV..."], function() UI.ShowTSMImport() end,
        { note = function() return L["Paste a CSV export; TradeSkillMaster itself is not needed."] end })
      page.undoButton = o:action(L["Undo last import"], function() A.ImportLog.RequestUndo() end, {
        enabled = function() return A.ImportLog.Last(A.DB.Get()) ~= nil end,
        note = function()
          local last = A.ImportLog.Last(A.DB.Get())
          return last and L["Last import: %s. Undo removes the records it added."]:format(A.ImportLog.Describe(last))
            or L["No import to undo. Records imported by older versions cannot be undone."]
        end })

      o:head(L["Backups"])
      local copies
      local function backupInfo()
        local bak = type(AHLEDGER_BAK) == "table" and AHLEDGER_BAK or {}
        local stamp = A.Data.version .. ":" .. tostring(bak.prev and bak.prev.t) .. ":" .. tostring(bak.safety and bak.safety.t)
        return cached("backups", stamp, A.DB.BackupInfo)
      end
      o:reg(function() copies = backupInfo() end)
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
      page.restoreButtons.safety = o:action(L["Restore safety copy..."], restore("safety", L["safety copy"]), {
        enabled = function() return copies.safety ~= nil end,
        note = function() return copies.safety and L["Safety copy: %s"]:format(copyDetails(copies.safety)) or L["No safety copy yet."] end })
      page.restoreButtons.prev = o:action(L["Restore previous session..."], restore("prev", L["previous-session copy"]), {
        enabled = function() return copies.prev ~= nil end,
        note = function() return copies.prev and L["Previous session: %s"]:format(copyDetails(copies.prev)) or L["No previous session copy yet."] end })
      o:note(L["A safety copy is taken before a restore, a replacing import, /fal reset or an erase.\nSettings resets keep their own copy (Danger)."])

      o:head(L["Archive"])
      local arch = {}
      for _, m in ipairs(A.Archive.CHOICES) do
        arch[#arch + 1] = { value = m, text = m == 0 and L["Never"] or L["%s months"]:format(m) }
      end
      o:key("archiveMonths"):dropdown(L["Archive records older than"], arch, function() return A.Archive.Setting(st()) end,
        function(v)
          if v == 0 then st().archiveMonths = nil; return end
          popup("FAL_ARCHIVE", tostring(v), v)
        end)
      o:note(L["Archived records still count in totals, lists and charts."])
      o:action(L["Restore archived records"], function() A.Archive.Restore(A.DB.Get()) end, { w = 200 })
    end })

    -- Every addon the Ledger works with while you play. The one-time imports are in the backup card.
    b:feature("integrations", { top = function(o)
      -- Addon heading: name on the left, its state on the right (Loaded and its version, Disabled or Not installed) with a
      -- button left of it for each place its settings live (links: { text, section, card, module the place needs }; one whose
      -- module is off is hidden), a muted line on what we use it for.
      local function addon(title, name, uses, links, loadedExtra)
        local head = S.Heading(o.f, "", "section", { rule = false })
        head:SetText(title)
        o:index(title)
        local state = S.Text(o.f, S.FONT, "RIGHT")
        o:reg(function()
          local s, version = SE.AddonStatus(name, loadedExtra)
          local text, color = L["Not installed"], C.muted
          if s == "loaded" then text, color = L["Loaded"] .. (version and (" " .. version) or ""), C.green
          elseif s == "installed" then text, color = L["Disabled"], C.orange end
          state:SetText(text)
          state:SetTextColor(color[1], color[2], color[3])
        end)
        local btns = {}
        for i, l in ipairs(links or {}) do
          btns[i] = { button = UI.SettingsLink(o.f, l[1], l[2], l[3]), module = l[4] }
        end
        if #btns > 0 then
          o:reg(function() -- right to left from the state, skipping a link whose module is off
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
        o:row(function(x, y, w)
          head:ClearAllPoints()
          head:SetPoint("TOPLEFT", o.f, "TOPLEFT", x + 2, y)
          state:ClearAllPoints()
          state:SetPoint("TOPRIGHT", o.f, "TOPLEFT", x + w - 2, y - 1)
          return 22
        end)
        o:note(uses)
        local out = { head, state }
        for i, k in ipairs(btns) do out[2 + i] = k.button end
        return out
      end
      -- Use <addon>: on unless the key is false; off, its adapter reads nothing (Integration/SkillUp.lua, Polestar.lua).
      local function use(key, label, changed)
        local function after()
          if changed then changed() end
          local SA = A.SellAdvisor
          if SA and SA.Request then SA.Request() end
        end
        page.onReset[key] = after
        o:key(key):check(label, function() return st()[key] ~= false end, function(v)
          if v then st()[key] = nil else st()[key] = false end
          after()
          A.Data.Changed()
        end)
        o:sub(L["Off: the Ledger reads nothing from it, as if it were not installed."])
      end

      local badges = { L["Bag badges"], "bags", "bags", "bags" }
      local mail = { L["Mail helper"], "mail", "mailhelper", "mailhelper" }
      page.addons = {}
      page.addons.auctionator = addon("Auctionator", "Auctionator", L["Required. Prices, price history and Auctionator Lists."], nil,
        function() return A.History and A.History.Available() end)
      o:gap(6)
      page.addons.skillup = addon("SkillUp Forever", "SkillUpForever",
        L["Optional. Trainer skill levels and fees, skill-up colours, what your alts know and the reagents of your tracked routes. The Ledger sends it the AH prices you see."])
      use("useSkillUp", L["Use SkillUp Forever"], function() A.SkillUp.Reset() end)
      o:gap(6)
      page.addons.polestar = addon("Polestar", "Polestar",
        L["Optional. Keeps items your quests and guide still need off the sell lists; Guide me sets its arrow to a recipe's source or a map point."])
      use("usePolestar", L["Use Polestar"])
      -- key, title, folder name, what we use it for, where its settings live
      local tipEditor = { L["Tooltip Editor"], "tooltips", "tooltip", "tooltip" }
      for _, a in ipairs({
        { "auctionmaster", "AuctionMaster", "AuctionMaster",
          L["Optional. Its usual price in the item tooltip where Auctionator's is missing or old: turn on its line in the Tooltip Editor."], { tipEditor } },
        { "baganator", "Baganator", "Baganator", L["Optional. Sell badges on its item buttons, and its categories for the mail helper."], { badges, mail } },
        { "betterbags", "BetterBags", "BetterBags", L["Optional. Sell badges on its item buttons, and its categories for the mail helper."], { badges, mail } },
        { "bagnon", "Bagnon", "Bagnon", L["Optional. Its rules for the mail helper."], { mail } },
        { "ellesmere", "EllesmereUI", "EllesmereUI", L["Optional. The Ledger's windows take its font, accent colour and panel tone."], { { L["Look"], "everyday", "look" } } },
      }) do
        o:gap(6)
        page.addons[a[1]] = addon(a[2], a[3], a[4], a[5])
      end
      o:gap(10)
      o:action(L["Find one-time imports"], function() UI.OpenSettings("yours", "backup") end, { w = 180,
        note = function() return L["Journalator and TradeSkillMaster imports are in Export, import and backups."] end })
    end })

    b:feature("debug", {
      get = function() return st().debug == true end, set = function(v) st().debug = v and true or false end,
      words = L["Debug messages in chat (/fal log lists them either way)"],
      top = function(o) o:note(L["Debug messages in chat (/fal log lists them either way)"]) end })

    b:feature("danger", { top = function(o)
      o:action(L["Reset settings..."], function() UI.ShowReset(false) end,
        { w = 200, note = function() return L["Back to defaults. Keeps what you made, like watch groups."] end })
      o:action(L["Reset everything I made..."], function() UI.ShowReset(true) end,
        { w = 200, note = function() return L["Back to defaults and clears what you made; setup runs again.\nRecords and price history are kept."] end })
      local undo, undoNote = o:action(L["Restore settings from before the reset"], function()
        local _, msg = UI.RestoreReset()
        if msg then A.Print(msg) end
      end, { w = 200, note = function()
        local u = A.Settings.UndoInfo()
        return u and L["Puts back the settings of profile %s as they were %s ago. Records are not touched."]:format(u.profile, A.Util.Ago(time() - u.t)) or ""
      end })
      o:reg(function() local on = A.Settings.UndoInfo() ~= nil; undo:SetShown(on); undoNote:SetShown(on) end)
      o:action(L["Erase all records..."], function() StaticPopup_Show("FAL_ERASE_ALL") end,
        { w = 200, note = function() return L["A safety copy is kept (see Export, import and backups)."] end })
    end })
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

local MAIN = "main" -- the view of a group without tabs (About)
local TAB_ROW, MIN_TAB_ROW, TAB_INDENT = 24, 18, 30 -- a tab's row in the sidebar tree, under its open group
local HIT_INDENT, COUNT_W = 18, 36 -- a row under a bar (search hits, the Changed view); a bar's count column

-- Fields of the page that the section builders set (and the search index): reading one before its section is built
-- builds every section.
local LAZY_FIELDS = { profileList = true, tipEditorBtn = true,
  charList = true, tagList = true, groupList = true, keptList = true, ignoredList = true, undoButton = true, restoreButtons = true,
  addons = true, keyRows = true, homeSame = true, homePicks = true,
  aboutVersion = true, aboutBug = true, aboutHelp = true, aboutLinks = true }

-- Whether two settings values are the same: equal, or tables that hold the same values.
local function same(a, b, depth)
  if a == b then return true end
  depth = depth or 0
  if type(a) ~= "table" or type(b) ~= "table" or depth > 4 then return false end
  for k, v in pairs(a) do if not same(v, b[k], depth + 1) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

function UI.CreateSettingsPage(parent, ctx)
  -- cards[key]: every section card (Body:feature); keys[k]: the control of settings key k; essential[k]: k is on its
  -- group's Essentials tab; calls[k]: how its home control was built (the Essentials tab builds a copy from it)
  local page = { rows = {}, tabRows = {}, tabBtns = {}, secs = {}, regs = {}, keys = {}, ctx = ctx, cards = {},
    essential = {}, calls = {}, onReset = {} } -- onReset[k]: what k's own control runs on a change, run after a reset too
  for _, d in ipairs(SE.SECTIONS) do
    for _, k in ipairs(d.essentials or {}) do page.essential[k] = true end
  end
  -- Sections are built the first time one is shown (page.secs[key], Select), not with the page: the search index and
  -- the controls other code reaches into (LAZY_FIELDS) are what a section leaves on the page, so reading one of those
  -- builds the rest first. The index keeps the sections' order whatever order they were built in.
  local builders, lists, idx = {}, {}, {}
  local building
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

  -- ### Changed: what is off its default ----------------------------------------
  -- A key is changed while its stored value differs from a fresh reset's (SE.Defaults) and, once its control is built,
  -- while that control shows something else than it would with only this key reset (its get run with the key at its
  -- default): a value stored but equal to what the default shows counts as unchanged. A group not built yet can count
  -- such a value, so the other groups build in the background once Settings shows (buildRest) and the Changed view
  -- builds them all first. Keys Reset settings keeps never count; a card's module counts one while it is off. A row's
  -- reset arrow, a card's Reset, the tree's counts and the Changed view all read these.
  local defaults -- a reset's settings, for the stored values (taken once: SE.Defaults migrates a fresh table)
  local function copyOf(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k2, v2 in pairs(v) do t[k2] = copyOf(v2) end
    return t
  end
  function page.isChanged(k)
    if SE.ResetKeeps(k, false) then return false end
    defaults = defaults or SE.Defaults()
    local real = st()
    local stored = real[k]
    if same(stored, defaults[k]) then return false end
    local rec = page.keys[k]
    if not (rec and rec.get) then return true end
    local ok, cur = pcall(rec.get)
    if not ok then return true end
    real[k] = copyOf(defaults[k]) -- a copy: a get may fill a table it reads (T.Config)
    local ok2, d = pcall(rec.get)
    real[k] = stored
    return not (ok2 and same(cur, d))
  end
  local cardKeys = {} -- "section/card" -> the keys its reset clears (SE.WHERE is fixed at load)
  local function keysOf(section, card)
    local id = section .. "/" .. card
    cardKeys[id] = cardKeys[id] or SE.CardResetKeys(section, card)
    return cardKeys[id]
  end
  function page.cardChanged(section, card)
    local def = SE.CardDef(section, card)
    if not (def and SE.CardShown(def)) then return 0 end
    local n = 0
    for _, k in ipairs(keysOf(section, card)) do if page.isChanged(k) then n = n + 1 end end
    if def.module and not A.Modules.On(def.module) then n = n + 1 end
    return n
  end
  function page.tabChanged(section, t)
    local n = 0
    for _, card in ipairs(t.cards or {}) do n = n + page.cardChanged(section, card) end
    return n
  end
  function page.sectionChanged(section)
    local n = 0
    for _, t in ipairs(SE.Tabs(section)) do n = n + page.tabChanged(section, t) end
    return n
  end
  local function afterReset(keys)
    for _, k in ipairs(keys) do
      local fn = page.onReset[k]
      if fn then
        local ok, err = pcall(fn)
        if not ok then logError("reset " .. k, err) end
      end
    end
  end
  function page.resetKeys(keys) SE.ResetKeysNow(keys); afterReset(keys) end
  function page.resetCard(section, card)
    local def = SE.CardDef(section, card)
    local keys = keysOf(section, card)
    SE.ResetKeysNow(keys, (def and def.module) and { def.module } or nil)
    afterReset(keys)
  end

  -- ### Tree: the groups, the open one's tabs under it, About at the foot ---------
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  local function selectable(row)
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    S.SelectFill(row.sel)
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
    -- how many of its settings are off their default (empty when none)
    row.count = S.Text(row, S.FONT_SMALL, "RIGHT", C.gold)
    row.count:SetPoint("RIGHT", row, "RIGHT", -8, 0)
  end
  local function makeRow(d)
    local row = CreateFrame("Button", nil, left)
    row:SetHeight(LIST_ROW)
    row.key = d.key
    selectable(row)
    row.icon = S.Icon(row, 24)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.icon:SetPath(d.icon)
    row.name = S.Text(row, S.FONT_NORMAL, "LEFT", C.text)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
    row.name:SetWordWrap(false)
    row.name:SetText(d.label)
    row:SetScript("OnClick", function() page:ClearSearch(); page:ShowChanged(false); page:Select(d.key) end)
    local sep = row:CreateTexture(nil, "BACKGROUND")
    sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6, 0)
    sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 0)
    sep:SetHeight(1)
    S.SetColor(sep, C.rowline)
    return row
  end
  -- a tab's row: indented under its group, a thin bar on its left as in a tree
  local function makeTabRow(section, t)
    local row = CreateFrame("Button", nil, left)
    row:SetHeight(TAB_ROW)
    row.key, row.section = t.key, section
    selectable(row)
    row.bar = row:CreateTexture(nil, "BACKGROUND", nil, 2)
    row.bar:SetPoint("TOPLEFT", row, "TOPLEFT", TAB_INDENT - 10, 0)
    row.bar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", TAB_INDENT - 10, 0)
    row.bar:SetWidth(1)
    S.SetColor(row.bar, C.rowline)
    row.name = S.Text(row, S.FONT, "LEFT", C.muted)
    row.name:SetPoint("LEFT", row, "LEFT", TAB_INDENT, 0)
    row.name:SetWidth(LEFT_W - 6 - TAB_INDENT - 32) -- the count's column kept free at the right
    row.name:SetWordWrap(true) -- a long name (esES at the largest text) takes a second line; layoutList makes room
    row.name:SetText(SE.TabLabel(t))
    row:SetScript("OnClick", function() page:SelectTab(t.key) end)
    row:Hide()
    return row
  end
  for _, d in ipairs(SE.SECTIONS) do
    page.rows[d.key] = makeRow(d)
    if d.tabs then
      local set = {}
      if d.essentials then set[SE.ESSENTIALS] = makeTabRow(d.key, { key = SE.ESSENTIALS }) end
      for _, t in ipairs(d.tabs) do set[t.key] = makeTabRow(d.key, t) end
      page.tabRows[d.key] = set
    end
  end

  -- The tree: every group packed from the top, the open group's tabs under it, a rule above About. The rows give up
  -- height (down to MIN_LIST_ROW and MIN_TAB_ROW) when they would push the tree out of the panel: the smallest window
  -- with the largest text.
  local endRule = S.Divider(left, C.accent, 0.35)
  local function layoutList()
    local RULE_H = 8
    local tabs = page.section and SE.Tabs(page.section) or {}
    local avail = (left:GetHeight() or 0) - 8
    for _, set in pairs(page.tabRows) do for _, r in pairs(set) do r:Hide() end end
    -- Places every row for these heights and returns the height used. A tab row grows past tabH when its name wraps
    -- (large text), so the first pass measures and the loop below shrinks the rows until the tree fits.
    local function place(rowH, tabH)
      local y = -4
      for _, d in ipairs(SE.SECTIONS) do
        if d.key == "about" then
          endRule:ClearAllPoints()
          endRule:SetPoint("TOPLEFT", left, "TOPLEFT", 9, y - 3)
          endRule:SetPoint("TOPRIGHT", left, "TOPRIGHT", -9, y - 3)
          y = y - RULE_H
        end
        local row = page.rows[d.key]
        row:SetHeight(rowH)
        row.icon:SetSize(math.min(24, rowH - 2), math.min(24, rowH - 2))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", left, "TOPLEFT", 3, y)
        row:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, y)
        y = y - rowH
        if d.key == page.section then
          for _, t in ipairs(tabs) do
            local tr = page.tabRows[d.key][t.key]
            tr:ClearAllPoints()
            tr:SetPoint("TOPLEFT", left, "TOPLEFT", 3, y)
            tr:SetPoint("TOPRIGHT", left, "TOPRIGHT", -3, y)
            tr:Show() -- placed and shown before its name is measured
            local th = math.max(tabH, math.ceil(tr.name:GetStringHeight() or 0) + 6)
            tr:SetHeight(th)
            y = y - th
          end
        end
      end
      return -y
    end
    local rowH, tabH = LIST_ROW, TAB_ROW
    local used = place(rowH, tabH)
    local k = 1
    for _ = 1, 4 do
      if avail <= 0 or used <= avail or (rowH <= MIN_LIST_ROW and tabH <= MIN_TAB_ROW) then break end
      k = k * (avail - RULE_H) / (used - RULE_H)
      rowH = math.max(MIN_LIST_ROW, math.floor(LIST_ROW * k))
      tabH = math.max(MIN_TAB_ROW, math.floor(TAB_ROW * k))
      used = place(rowH, tabH)
    end
  end
  layoutList()
  left:HookScript("OnSizeChanged", layoutList)
  S.OnRelayout(layoutList)

  -- ### Heading: title, search, description, the tab band ------------------------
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
  desc:SetWordWrap(true) -- a long one (esES at the smallest window) takes a second line; placeHead moves the rest down
  -- The band: the open group's tabs (folder tabs; they wrap to a second line when out of width), All and Changed at
  -- its right (Changed shows every group's settings that are off their default).
  local function tabButtons(section)
    local set = page.tabBtns[section]
    if set then return set end
    set = {}
    local d = SE.SectionDef(section)
    local all = {}
    if d and d.essentials then all[1] = { key = SE.ESSENTIALS } end
    for _, t in ipairs(d and d.tabs or {}) do all[#all + 1] = t end
    for _, t in ipairs(all) do
      set[t.key] = S.NavTab(right, SE.TabLabel(t), function() page:SelectTab(t.key) end)
      set[t.key]:Hide()
    end
    page.tabBtns[section] = set
    return set
  end
  page.allBtn = S.FitWidth(S.Button(right, L["All"], 50, nil, function() page:ShowChanged(false) end), 50)
  page.changedBtn = S.FitWidth(S.Button(right, L["Changed %d"]:format(0), 80, nil, function() page:ShowChanged(true) end), 80)
  local rule = S.Divider(right, C.accent, 0.55)
  local scroll = CreateFrame("ScrollFrame", nil, right)
  scroll:EnableMouseWheel(true)
  page.scroll = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(DEFAULT_W, 400)
  scroll:SetScrollChild(content)
  page.content = content
  local sync = S.ScrollIndicator(right, scroll, content, PAD + 3)
  local hits = CreateFrame("Frame", nil, right)
  hits:Hide()
  page.hits = hits
  page.topY = 62 -- the scroll area's and the hit list's top, under the band (placeHead)
  local function placeHead()
    local y = math.min(-50, -38 - math.ceil(desc:GetStringHeight() or 0)) -- the band's top
    local cb, ab = page.changedBtn, page.allBtn
    cb:ClearAllPoints()
    cb:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, y)
    ab:ClearAllPoints()
    ab:SetPoint("RIGHT", cb, "LEFT", -4, 0)
    for _, set in pairs(page.tabBtns) do for _, b in pairs(set) do b:Hide() end end
    local tabs = page.section and SE.Tabs(page.section) or {}
    local set = tabButtons(page.section)
    local lineH = cb:GetHeight()
    for _, t in ipairs(tabs) do lineH = math.max(lineH, set[t.key]:GetHeight()) end
    local room = math.max(80, (right:GetWidth() or 0) - 2 * PAD - ab:GetWidth() - cb:GetWidth() - 16)
    local x, line = 0, 0
    for _, t in ipairs(tabs) do
      local b = set[t.key]
      b:SetSelected(t.key == page.tab and not page.changedOnly)
      local bw = b:GetWidth()
      if x > 0 and x + bw > room then x, line = 0, line + 1 end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", right, "TOPLEFT", PAD + x, y - line * (lineH + 2) - math.floor((lineH - b:GetHeight()) / 2))
      b:Show()
      x = x + bw + 2
    end
    local ry = y - (line + 1) * (lineH + 2) - 2
    rule:ClearAllPoints()
    rule:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, ry)
    rule:SetPoint("TOPRIGHT", right, "TOPRIGHT", -PAD, ry)
    page.topY = 6 - ry
  end

  buildSections(function(key, builder) builders[key] = builder end, page)

  -- The Essentials tab: a box with a copy of each Essentials row (its home control built again from page.calls; the
  -- copy claims no key and stays out of the search index), a link under its label to the card it lives on. A copy dims
  -- while its home card's module is off and hides with a Goblinomics-only home in Ledger mode.
  local function buildEssentials(section, d, eb)
    eb.replay = true
    eb.records = {}
    eb:box(L["Most used"], function(box)
      for _, k in ipairs(d.essentials) do
        local call, where = page.calls[k], SE.WHERE[k]
        local home = call and where and SE.CardDef(section, where[2])
        if home then
          local blk = box:block(function(kb)
            kb.pending = k
            kb.link = linkButton(kb.f, SE.TabLabel(SE.TabDef(section, home.tab)), function() page:Open(section, home.key) end)
            kb[call.method](kb, unpack(call, 1, call.n))
          end)
          if home.module then box:gate(blk, function() return not A.Modules.On(home.module) end) end
          if call.pro then box:reg(function() blk:setShown(A.Mode.Pro()) end) end
        end
      end
    end)
  end

  -- Builds one group, hidden: a view (frame and body) per tab, each holding its cards in the tab's order, then the
  -- Essentials tab; About is one view. Select shows the open tab's view and lays it out.
  ensure = function(key)
    if rawget(page.secs, key) or not builders[key] or building == key then return end
    local outer = building
    building = key
    local d = SE.SectionDef(key)
    local sec = { key = key, views = {} }
    page.regs[key] = {}
    local list = {} -- this group's search records
    lists[key] = list
    list[1] = { section = key, text = d.label .. " " .. d.desc, kind = "section" }
    local function newView(tab)
      local fr = CreateFrame("Frame", nil, content)
      fr:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -4)
      fr:SetWidth(DEFAULT_W)
      fr:Hide()
      local b = newBody(fr, page, key, nil, page.regs[key], list)
      b.ptab = tab
      sec.views[tab or MAIN] = { body = fr, b = b }
      return b
    end
    if d.tabs then
      -- the builder registers each card's spec; the tabs then build their cards in their own order
      local specs = {}
      local ok, err = pcall(builders[key], { feature = function(_, card, o) specs[card] = o or {} end })
      if not ok then logError("section " .. key, err) end
      for _, t in ipairs(d.tabs) do
        local b = newView(t.key)
        for _, card in ipairs(t.cards) do
          local ok2, err2 = pcall(b.feature, b, card, specs[card])
          if not ok2 then logError("card " .. card, err2) end
        end
      end
      if d.essentials then
        local ok3, err3 = pcall(buildEssentials, key, d, newView(SE.ESSENTIALS))
        if not ok3 then logError("essentials " .. key, err3) end
      end
    else
      local ok, err = pcall(builders[key], newView(nil))
      if not ok then logError("section " .. key, err) end
    end
    building = outer
    rawset(page.secs, key, sec)
    for i = #idx, 1, -1 do idx[i] = nil end -- every group's records, in the tree order (SE.SECTIONS)
    for _, s in ipairs(SE.SECTIONS) do
      for _, rec in ipairs(lists[s.key] or {}) do idx[#idx + 1] = rec end
    end
  end
  ensureAll = function() for _, d in ipairs(SE.SECTIONS) do ensure(d.key) end end
  setmetatable(page.secs, { __index = function(_, key) ensure(key); return rawget(page.secs, key) end })
  -- a card read before its group is built (another page's link, a test) builds every group first
  setmetatable(page.cards, { __index = function(_, key)
    if building then return nil end
    ensureAll()
    return rawget(page.cards, key)
  end })
  -- The view (frame and body) of a group's tab (default: the open tab; About's one view), building the group first.
  function page.view(section, tab)
    if not section then section, tab = page.section, page.tab end
    local sec = page.secs[section]
    return sec and sec.views[tab or MAIN]
  end

  -- Scroll so a search record's row (or sub-heading) is at the top of the scroll area.
  local function scrollToRec(rec)
    local range = scroll:GetVerticalScrollRange() or 0
    scroll:SetVerticalScroll(math.max(0, math.min(range, -rowOffset(rec) - 4)))
    sync()
  end

  -- ### The Changed view ----------------------------------------------------------
  -- In the scroll area in place of a tab: a bar per group with settings off their default (its name, how many, Open
  -- and Reset, which asks first), and a row per card under it (where it is, how many; a click opens it there).
  local changedView = CreateFrame("Frame", nil, content)
  changedView:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -4)
  changedView:Hide()
  changedView.bars, changedView.rows = {}, {}
  changedView.empty = S.Text(changedView, S.FONT, "LEFT", C.muted)
  changedView.empty:SetWordWrap(true)
  page.changedView = changedView
  local function changedBar(i)
    local b = changedView.bars[i]
    if b then return b end
    b = CreateFrame("Frame", nil, changedView)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    S.SetColor(b.bg, C.accent, 0.12)
    b.name = S.Text(b, S.FONT_NORMAL, "LEFT", C.gold)
    b.name:SetWordWrap(false)
    b.name:SetPoint("LEFT", b, "LEFT", 8, 0)
    b.count = S.Text(b, S.FONT_SMALL, "LEFT", C.muted)
    b.count:SetWordWrap(false)
    b.count:SetPoint("LEFT", b.name, "RIGHT", 8, 0)
    b.reset = S.FitWidth(S.Button(b, L["Reset"], 60, nil, function()
      popup("FAL_RESET_SECTION", b.label, { key = b.key, label = b.label })
    end), 60)
    b.reset:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b.open = S.FitWidth(S.Button(b, L["Open"], 60, nil, function() page:ShowChanged(false); page:Select(b.key) end), 60)
    b.open:SetPoint("RIGHT", b.reset, "LEFT", -4, 0)
    changedView.bars[i] = b
    return b
  end
  local function changedRow(i)
    local r = changedView.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, changedView)
    r:SetHighlightTexture(WHITE, "ADD")
    local hl = r:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    r.text = S.Text(r, S.FONT, "LEFT")
    r.text:SetWordWrap(true)
    r.text:SetPoint("LEFT", r, "LEFT", HIT_INDENT, 0)
    r.count = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.count:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r:SetScript("OnClick", function(self_) page:Open(self_.section, self_.card) end)
    changedView.rows[i] = r
    return r
  end
  local function layoutChanged(w)
    ensureAll() -- the list reads every key through its control, so it is exact
    local y, nb, nr = 0, 0, 0
    for _, d in ipairs(SE.SECTIONS) do
      local n = d.tabs and page.sectionChanged(d.key) or 0
      if n > 0 then
        nb = nb + 1
        local b = changedBar(nb)
        b.key, b.label = d.key, d.label
        b.name:SetText(d.label)
        b.count:SetText(L["%d changed"]:format(n))
        b.name:SetWidth(math.max(40, math.min(math.ceil(b.name:GetStringWidth() or 0) + 2,
          w - 30 - b.open:GetWidth() - b.reset:GetWidth() - math.ceil(b.count:GetStringWidth() or 0))))
        local bh = math.max(S.RowH(30), b.open:GetHeight() + 8)
        if nb > 1 then y = y - 8 end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", changedView, "TOPLEFT", 0, y)
        b:SetSize(w, bh)
        b:Show()
        y = y - bh
        for _, t in ipairs(SE.Tabs(d.key)) do
          for _, card in ipairs(t.cards or {}) do
            local cn = page.cardChanged(d.key, card)
            if cn > 0 then
              nr = nr + 1
              local r = changedRow(nr)
              r.section, r.card = d.key, card
              r.text:SetWidth(w - HIT_INDENT - COUNT_W)
              r.text:SetText(SE.Place(d.key, card))
              r.count:SetText(tostring(cn))
              local h = math.max(S.RowH(26), math.ceil(r.text:GetStringHeight() or 0) + 10)
              r:ClearAllPoints()
              r:SetPoint("TOPLEFT", changedView, "TOPLEFT", 0, y)
              r:SetSize(w, h)
              r:Show()
              y = y - h
            end
          end
        end
      end
    end
    for i = nb + 1, #changedView.bars do changedView.bars[i]:Hide() end
    for i = nr + 1, #changedView.rows do changedView.rows[i]:Hide() end
    local e = changedView.empty
    e:SetShown(nb == 0)
    if nb == 0 then
      e:SetWidth(w - 12)
      e:ClearAllPoints()
      e:SetPoint("TOPLEFT", changedView, "TOPLEFT", 6, -6)
      e:SetText(L["Every setting is at its default."])
      y = -(12 + math.ceil(e:GetStringHeight() or 0))
    end
    return -y
  end

  -- The hit list (SE.SearchPlaces): a bar per place (the group or card, the count; a click opens it) with its matching
  -- rows under it (the match in gold, the sub-heading in grey; a click lands on the row), as many as fit, and a line for
  -- the rest. Bars and rows are pooled, built on first use.
  hits.rows, hits.bars = {}, {}
  hits.more = S.Text(hits, S.FONT_SMALL, "LEFT", C.muted)
  hits.more:SetWordWrap(true)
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
        b.text:SetText(S.Color(p.place, "gold"))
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

  -- ### Footer: Reset this group (asks first; SE.SectionResetKeys only), Reload UI and Done (back to the page before)
  local footer = CreateFrame("Frame", nil, right)
  footer:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", PAD, 6)
  footer:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -PAD, 6)
  footer:SetHeight(34)
  footer.rule = S.Divider(footer, C.accent, 0.3)
  footer.rule:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
  footer.rule:SetPoint("TOPRIGHT", footer, "TOPRIGHT", 0, 0)
  page.footer = footer
  local function sectionLabel(key)
    local d = SE.SectionDef(key)
    return d and d.label or key
  end
  page.resetBtn = S.FitWidth(S.Button(footer, "", 120, nil, function()
    local key = page.section
    if key then popup("FAL_RESET_SECTION", sectionLabel(key), { key = key, label = sectionLabel(key) }) end
  end), 120)
  page.reloadBtn = S.FitWidth(S.Button(footer, L["Reload UI"], 90, nil, function() if ReloadUI then ReloadUI() end end), 90)
  page.doneBtn = S.FitWidth(S.ActionButton(footer, L["Done"], 80, nil, function()
    if ctx and ctx.CloseSettings then ctx.CloseSettings() end
  end), 80)
  local resetCount = {} -- group -> its reset keys and modules; SE.WHERE and the kept keys are fixed at load
  local function layoutFooter()
    local rh = page.doneBtn:GetHeight()
    local key = page.section
    if key and not resetCount[key] then resetCount[key] = #SE.SectionResetKeys(key) + #SE.SectionModules(key) end
    local canReset = key and resetCount[key] > 0 and not page.changedOnly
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

  -- The footer below the scroll area; the scroll area and the hit list take the room between it and the band.
  local function layoutPinned()
    local fh = layoutFooter()
    for _, fr in ipairs({ scroll, hits }) do
      fr:ClearAllPoints()
      fr:SetPoint("TOPLEFT", right, "TOPLEFT", PAD, -page.topY)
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

  -- The counts of settings off their default: each group's in the tree, the open group's tabs', and every group's on
  -- the Changed chip.
  local paintCounts
  -- While Settings shows, build the next group not built yet a frame later and paint the counts again, until every
  -- group is built: a built group's counts read its controls (page.isChanged), so they are exact.
  local buildPending
  local function buildRest()
    if buildPending or not page.frame:IsVisible() then return end
    for _, d in ipairs(SE.SECTIONS) do
      if builders[d.key] and not rawget(page.secs, d.key) then
        buildPending = true
        C_Timer.After(0, function()
          buildPending = false
          if not page.frame:IsVisible() then return end
          ensure(d.key)
          paintCounts()
        end)
        return
      end
    end
  end
  paintCounts = function()
    local total = 0
    for _, d in ipairs(SE.SECTIONS) do
      local n = d.tabs and page.sectionChanged(d.key) or 0
      total = total + n
      page.rows[d.key].count:SetText(n > 0 and tostring(n) or "")
      if d.key == page.section and d.tabs then
        for _, t in ipairs(SE.Tabs(d.key)) do
          local m = page.tabChanged(d.key, t)
          page.tabRows[d.key][t.key].count:SetText(m > 0 and tostring(m) or "")
        end
      end
    end
    local text = L["Changed %d"]:format(total)
    if page.changedBtn:GetText() ~= text then page.changedBtn:SetLabel(text) end
    page.changedBtn:SetSelected(page.changedOnly and true or false)
    page.allBtn:SetSelected(not page.changedOnly)
    buildRest()
  end

  -- Place the open tab's rows again (after a refresh, a text size or a skin change), or the Changed view.
  function page.layout()
    local sec = page.secs[page.section]
    if not sec then return end
    local v = sec.views[page.tab or MAIN]
    paintCounts()
    page:PaintRows()
    placeHead()
    fitSearch()
    for _, s in pairs(page.secs) do
      for _, view in pairs(s.views) do view.body:SetShown(view == v and not page.changedOnly) end
    end
    changedView:SetShown(page.changedOnly and true or false)
    local w = math.floor(scroll:GetWidth() or 0)
    if w <= 0 then w = DEFAULT_W end
    content:SetWidth(w)
    local h
    if page.changedOnly then
      changedView:SetWidth(w)
      h = layoutChanged(w)
      changedView:SetHeight(math.max(1, h + 4))
    else
      v.body:SetWidth(w)
      h = v.b:relayout(w)
      v.body:SetHeight(math.max(1, h + 4))
    end
    layoutPinned()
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
      if was then self.layout() end
      return
    end
    self.hitList, self.hitCount, self.hitCounts = SE.Search(self.index, text) -- builds every section: the index covers them all
    if was then self.layoutHits() else self.layout() end
  end

  function page:ClearSearch()
    if search:GetText() ~= "" then search:SetText("") end
    search.edit:ClearFocus()
    self:ShowSearch("")
  end

  -- All (false) or Changed (true): the Changed view in place of the open tab.
  function page:ShowChanged(on)
    on = on and true or false
    if (rawget(self, "changedOnly") or false) == on then return end
    self.changedOnly = on
    if on then self:ClearSearch() end
    scroll:SetVerticalScroll(0)
    self.layout()
  end

  -- A hit opens its group and the tab of its card and scrolls to its row (a card's own record: to the card).
  function page:OpenHit(rec)
    self:ClearSearch()
    self:Open(rec.section, rec.tab)
    if rec.kind ~= "section" and rec.rowY then scrollToRec(rec) end
  end

  function page.wheel(d)
    scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange() or 0, (scroll:GetVerticalScroll() or 0) - d * 36)))
    sync()
  end
  scroll:SetScript("OnMouseWheel", function(_, d) page.wheel(d) end)

  -- The tree's colours: the open group's and tab's labels gold, their fill and bar; re-run on a skin change.
  function page:PaintRows()
    for k, row in pairs(self.rows) do
      local on = k == self.section
      row.sel:SetShown(on)
      row.selBar:SetShown(on)
      local c = on and C.gold or C.text
      row.name:SetTextColor(c[1], c[2], c[3])
    end
    for section, set in pairs(self.tabRows) do
      for k, row in pairs(set) do
        local on = section == self.section and k == self.tab and not self.changedOnly
        row.sel:SetShown(on)
        row.selBar:SetShown(on)
        local c = on and C.gold or C.muted
        row.name:SetTextColor(c[1], c[2], c[3])
      end
    end
  end
  S.OnSkin(function() page:PaintRows() end)

  -- Open group key at a tab (default: the saved tab when it is the group open last, as when Settings opens again; else
  -- its first tab).
  function page:Select(key, keepScroll, tab)
    key = SE.SectionKey(key)
    if not tab and key == st().settingsSection then tab = st().settingsTab end
    key, tab = SE.MovedTab(key, tab) -- FAL-623: a saved (market, tooltip) is the Tooltips group now
    tab = SE.TabKey(key, tab)
    self.section, self.tab = key, tab
    st().settingsSection, st().settingsTab = key, tab
    layoutList()
    local d = SE.SectionDef(key)
    title:SetText(d.label)
    desc:SetText(d.desc)
    local sec = self.secs[key] -- builds the group on its first visit
    local v = sec and sec.views[tab or MAIN]
    if v then sec.body, sec.b = v.body, v.b end -- the view on screen, or on screen last
    if not keepScroll then scroll:SetVerticalScroll(0) end
    self.refresh()
  end

  -- Open a tab of the open group (Essentials too).
  function page:SelectTab(key)
    self:ClearSearch()
    self:ShowChanged(false)
    self:Select(self.section, false, key)
  end

  function page:Refresh()
    if not A.DB.ready then return end
    self:Select(st().settingsSection, self.section == st().settingsSection)
    if hits:IsShown() then self:ShowSearch(search:GetText()) end -- the mode decides which cards a search covers
  end

  -- Open a group from a link: at the tab of card, scrolled to the card; without one at its first tab.
  function page:Open(section, card)
    section, card = SE.Target(section, card)
    local def = card and SE.CardDef(section, card)
    self:ShowChanged(false)
    self:Select(section, false, def and def.tab or SE.TabKey(section))
    local c = card and rawget(self.cards, card)
    if c and c.rec.rowY then scrollToRec(c.rec) end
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

-- Show the Settings page at a section (and open one of its cards). Never closes it; opens the window if needed.
-- Links on other pages call this.
function UI.OpenSettings(section, card, view)
  view = settingsView(view)
  if not view then return end
  view:SetPage("settings")
  local page = view.pages and view.pages.settings
  if section and page and page.Open then page:Open(section, card) end
end

-- A small button that opens Settings at a section; the one way a "Settings > X" hint on another page links.
function UI.SettingsLink(parent, text, section, card)
  local b = S.Button(parent, text, 90, nil, function() UI.OpenSettings(section, card) end)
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
