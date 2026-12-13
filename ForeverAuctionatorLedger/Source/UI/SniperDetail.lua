-- The detail pane beside the Sniper lists (FAL-451): select a scan listing, a Recommended deal or a Flips row and it
-- shows why the row is there. The lines are the model of Ledger/SniperDetail.lua (lowest listing, normal value,
-- after the cut, profit, price age, and the trust score with each check coloured by whether it passed); nothing here
-- computes a price. The pane scrolls when the lines do not fit, so a small window or a large text size loses nothing.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C

local PAD = 12
local GAP = 6

-- Pixel height of a skin font (the text size setting moves it).
local function fh(key) return math.ceil(select(2, S.Fonts[key]:GetFont()) or 12) end

-- check.status -> colour: passed, did not pass, did not pass badly, no data
local STATUS_COLOR = { ok = "green", warn = "orange", bad = "red", unknown = "dim" }

-- One check of a trust score as the panes list it: its points ("+10  ", "-15  ", none at 0) then its reason, in the
-- colour of its status. The Plan's detail panel lists its reasons the same way.
function UI.TrustCheckText(c)
  local pts = (c.points or 0) ~= 0 and string.format("%+d  ", c.points) or ""
  return S.Color(pts .. c.text, STATUS_COLOR[c.status] or "muted")
end

-- parent: the Sniper frame the pane sits on; opts.onClose(): the x button; opts.onItem(itemID): Item details.
-- Returns { frame, Show(model, name), Hide(), Layout(), Key() }.
function UI.CreateSniperDetail(parent, opts)
  local d = { facts = {}, checks = {} }
  local f = S.Panel(parent, { role = "main" })
  f:Hide()
  d.frame = f

  d.close = S.FitWidth(S.Button(f, "x", 24, "compact", function() if opts.onClose then opts.onClose() end end), 24)
  d.title = S.Text(f, S.FONT_TITLE, "LEFT", C.head)
  d.title:SetWordWrap(false)
  d.item = S.FitWidth(S.Button(f, L["Item details"], 100, "compact", function() if d.model and opts.onItem then opts.onItem(d.model.itemID) end end), 100)
  d.rule = S.Divider(f, C.label, 0.35)

  d.scroll = CreateFrame("ScrollFrame", nil, f)
  d.scroll:EnableMouseWheel(true)
  d.content = CreateFrame("Frame", nil, d.scroll)
  d.content:SetSize(200, 100)
  d.scroll:SetScrollChild(d.content)
  local sync = S.ScrollIndicator(f, d.scroll, d.content, 5)
  local function wheel(delta)
    local range = d.scroll:GetVerticalScrollRange() or 0
    d.scroll:SetVerticalScroll(math.max(0, math.min(range, (d.scroll:GetVerticalScroll() or 0) - delta * 36)))
    sync()
  end
  d.scroll:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)

  d.trustHead = S.Text(d.content, S.FONT_NORMAL, "LEFT", C.text)
  d.trustHead:SetWordWrap(true)
  d.note = S.Text(d.content, S.FONT_SMALL, "LEFT", C.muted)
  d.note:SetWordWrap(true)

  local function factRow(i)
    local r = d.facts[i]
    if r then return r end
    r = { label = S.Label(d.content, "", C.label), value = S.Text(d.content, S.FONT_NORMAL, "LEFT", C.text) }
    r.value:SetWordWrap(true)
    d.facts[i] = r
    return r
  end
  local function checkRow(i)
    local r = d.checks[i]
    if r then return r end
    r = S.Text(d.content, S.FONT_SMALL, "LEFT", C.text)
    r:SetWordWrap(true)
    d.checks[i] = r
    return r
  end

  -- Fill the lines from a model (Ledger/SniperDetail.lua Build) and the item's name.
  function d:Show(model, name)
    local fresh = not self.model or self.model.itemID ~= model.itemID or self.model.kind ~= model.kind
    self.model = model
    self.title:SetText(name or "")
    for i, fact in ipairs(model.facts) do
      local r = factRow(i)
      r.label:SetText(fact.label)
      r.value:SetText(fact.text)
    end
    self.nFacts = #model.facts
    local t = model.trust
    if t then
      self.trustHead:SetText(S.Color(L["Trust: %s (%d/100)"]:format(t.label, t.score), t.color))
    else
      self.trustHead:SetText(S.Color(L["Trust: not rated"], "dim"))
    end
    local n = t and #t.checks or 0
    for i = 1, n do
      local c = t.checks[i]
      checkRow(i):SetText(UI.TrustCheckText(c))
    end
    self.nChecks = n
    self.note:SetText(model.note or "")
    f:Show()
    if fresh then self.scroll:SetVerticalScroll(0) end
    self:Layout()
  end

  function d:Hide()
    self.model = nil
    f:Hide()
  end

  function d:Key() return self.model and self.model.itemID end

  function d:Layout()
    if not f:IsVisible() or not self.model then return end
    local W = f:GetWidth() or 0
    if W <= 0 then return end
    local closeH = self.close:GetHeight() or 24
    local headH = math.max(closeH, math.ceil(self.title:GetStringHeight() or fh("title")) + 2)
    self.close:ClearAllPoints()
    self.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -8 - (headH - closeH) / 2)
    self.title:ClearAllPoints()
    self.title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -8)
    self.title:SetPoint("RIGHT", self.close, "LEFT", -8, 0)
    self.title:SetHeight(headH)
    local y = 8 + headH + 6
    -- a pet or other key that is no item has no peek to open
    self.item:SetShown(self.model.itemID ~= nil)
    if self.model.itemID then
      self.item:ClearAllPoints()
      self.item:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
      y = y + math.ceil(self.item:GetHeight() or 24) + 6
    end
    self.rule:ClearAllPoints()
    self.rule:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    self.rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -y)
    y = y + 6
    local sc = self.scroll
    sc:ClearAllPoints()
    sc:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    sc:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - 6, 6)
    local cw = math.max(60, W - 2 * PAD - 6)
    self.content:SetWidth(cw)
    -- lines: each fact is its label over its value, then the trust and its checks, then the note
    local cy = 0
    local function place(fs, extra)
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -cy)
      fs:SetWidth(cw)
      local h = math.max(fh("small"), math.ceil(fs:GetStringHeight() or 0))
      fs:SetHeight(h)
      cy = cy + h + (extra or 0)
    end
    for i, r in ipairs(self.facts) do
      local on = i <= self.nFacts
      r.label:SetShown(on)
      r.value:SetShown(on)
      if on then place(r.label, 1); place(r.value, GAP) end
    end
    cy = cy + 2
    place(self.trustHead, 3)
    for i, fs in ipairs(self.checks) do
      local on = i <= self.nChecks
      fs:SetShown(on)
      if on then place(fs, 3) end
    end
    local hasNote = (self.note:GetText() or "") ~= ""
    self.note:SetShown(hasNote)
    if hasNote then cy = cy + GAP; place(self.note) end
    self.content:SetHeight(math.max(cy + 4, sc:GetHeight() or 0))
    local range = sc:GetVerticalScrollRange() or 0
    if (sc:GetVerticalScroll() or 0) > range then sc:SetVerticalScroll(range) end
    sync()
  end

  f:SetScript("OnSizeChanged", function() d:Layout() end)
  S.OnRelayout(function() if f:IsVisible() then d:Layout() end end)
  return d
end
