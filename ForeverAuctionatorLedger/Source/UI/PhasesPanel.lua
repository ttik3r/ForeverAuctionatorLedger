-- Stats > Before & after: did prices move after a date? The watched items' 7 days after a marker (your dated markers
-- and the game's events) against the 7 days before. Numbers come from Ledger/Phases.lua.
-- UI.BuildPhases(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

if StaticPopupDialogs then
  StaticPopupDialogs.FAL_REMOVE_MARKER = {
    text = L["Remove the date %s?"],
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
    OnAccept = function(_, id)
      local ok, why = A.Phases.Remove(A.DB.Get().settings, id)
      if ok then A.Data.Changed() else A.Print(why) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

-- The Add a date dialog: one line holding a date and a name in either order (Phases.ParseEntry). A mistake keeps the
-- dialog open with the text and says what to fix.
local addDialog
local function buildAddDialog()
  local d = S.Dialog("FALAddDateFrame", 380, 168, L["Add a date"])
  d.help = S.Text(d, S.FONT_SMALL, "LEFT", C.muted)
  d.help:SetWordWrap(true)
  d.help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -38)
  d.help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -38)
  d.help:SetText(L["A date and a name, in either order. For example: 2026-12-05 Raid release"])
  d.box = S.SearchBox(d, "2026-12-05 Raid release")
  d.box:SetPoint("TOPLEFT", d.help, "BOTTOMLEFT", 0, -8)
  d.box:SetPoint("TOPRIGHT", d.help, "BOTTOMRIGHT", 0, -8)
  d.status = S.Text(d, S.FONT_SMALL, "LEFT", C.red)
  d.status:SetWordWrap(true)
  d.status:SetPoint("TOPLEFT", d.box, "BOTTOMLEFT", 0, -6)
  d.status:SetPoint("TOPRIGHT", d.box, "BOTTOMRIGHT", 0, -6)
  d.ok = S.ActionButton(d, L["Add"], 90, nil, function() d:Submit() end)
  d.ok:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
  d.cancel = S.Button(d, L["Cancel"], 90, nil, function() d:Hide() end)
  d.cancel:SetPoint("RIGHT", d.ok, "LEFT", -6, 0)
  d.box.edit:HookScript("OnEnterPressed", function() d:Submit() end)
  function d:Submit()
    local day, t, label = A.Phases.ParseEntry(self.box:GetText())
    if not day then self.status:SetText(t); return end
    local mk = A.Phases.Add(A.DB.Get().settings, day, label)
    self:Hide()
    if self.onAdded then self.onAdded(mk) end
    A.Data.Changed()
  end
  return d
end

-- Opens the Add a date dialog empty; onAdded(marker) runs after a marker is added.
function UI.ShowAddDate(onAdded)
  if not A.DB.ready then return end
  addDialog = addDialog or buildAddDialog()
  addDialog.onAdded = onAdded
  addDialog.box:SetText("")
  addDialog.status:SetText("")
  addDialog:Show()
  addDialog.box.edit:SetFocus()
end

function UI.BuildPhases(page, ctx, section, H)
  local P = A.Phases
  local ph = section("phases")
  local function settings() return A.DB.Get().settings end
  local function dayText(t) return date("%Y-%m-%d", t) end

  -- The marker compared around: page.phasesMarker (an id, page-local; an id rather than an index, so event markers
  -- entering or leaving the list don't switch it), else Phases.Default. Returns the list and the marker.
  local function current(now)
    local ms = P.All(settings(), now)
    for _, m in ipairs(ms) do if m.id == page.phasesMarker then return ms, m end end
    local m = P.Default(ms, now)
    page.phasesMarker = m and m.id
    return ms, m
  end

  -- The biggest price move around the marker, for the section list and the header: { row, marker } or nil. Set by
  -- the section's Refresh from the rows it shows and kept in page.cache (dropped with the data), so the list shows
  -- "-" until Before & after has been opened, like Crafts: Phases.Rows builds the watchlist, too dear for every
  -- refresh.
  local function setTop(marker, rows)
    local c = page.cache
    if not c then return end
    local r = marker and rows and rows[1]
    c.PhasesTop = marker and { id = marker.id, top = r and r.R.ok and r.R.closePct and { row = r, marker = marker } or false } or nil
  end
  function page:PhasesTop()
    local t = self.cache and self.cache.PhasesTop
    if not (t and t.id == self.phasesMarker) then return nil end
    return t.top or nil
  end

  -- ## What it does, and the date picked
  local intro = H.textBlock(ph, S.FONT, nil, 8)
  intro:SetText(L["Did prices move after a date? Compares your watched items in the 7 days after a date with the 7 days before."])
  local bar = CreateFrame("Frame", nil, ph)
  bar:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", intro, "BOTTOMRIGHT", 0, 0)
  bar:SetHeight(S.theme.btnH)
  local removeBtn = S.FitWidth(S.Button(bar, L["Remove"], 80, nil, function()
    local _, m = current(time())
    if m and not m.event then StaticPopup_Show("FAL_REMOVE_MARKER", m.label, nil, m.id) end
  end), 80)
  removeBtn:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
  local addBtn = S.FitWidth(S.Button(bar, L["Add date..."], 100, nil, function()
    UI.ShowAddDate(function(mk) page.phasesMarker = mk.id end)
  end), 100)
  addBtn:SetPoint("RIGHT", removeBtn, "LEFT", -6, 0)
  -- newest first, yours and the game's under their own headings
  local function items()
    local mine, events = {}, {}
    local ms = P.All(settings(), time())
    for i = #ms, 1, -1 do
      local m = ms[i]
      local list = m.event and events or mine
      -- the picker shows the chart's short label when the whole entry does not fit it (a small window, a big text size)
      list[#list + 1] = { value = m.id, text = dayText(m.t) .. "  ·  " .. m.label, short = dayText(m.t) .. "  ·  " .. P.Short(m) }
    end
    local out = {}
    if #mine > 0 then out[#out + 1] = { title = L["Your dates"] } end
    for _, it in ipairs(mine) do out[#out + 1] = it end
    if #events > 0 then out[#out + 1] = { title = L["Game events"] } end
    for _, it in ipairs(events) do out[#out + 1] = it end
    return out
  end
  local picker = S.Dropdown(bar, { width = 200, items = items,
    get = function() local _, m = current(time()); return m and m.id end,
    set = function(id) page.phasesMarker = id; page:Select("phases") end })
  picker.frame:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
  picker.frame:SetPoint("RIGHT", addBtn, "LEFT", -8, 0)
  local window = H.textBlock(ph, S.FONT, bar, 4)
  window:ClearAllPoints()
  window:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
  window:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -8)
  local source = H.textBlock(ph, S.FONT_DISABLE_SMALL, window, 8)

  -- ## The watched items, before and after
  local cbox = CreateFrame("Frame", nil, ph)
  cbox:SetPoint("TOPLEFT", source, "BOTTOMLEFT", 0, 0)
  cbox:SetPoint("BOTTOMRIGHT", ph, "BOTTOMRIGHT", 0, 0)
  local function pctCell(v) return v and string.format("%+.0f%%", v) or "" end
  -- a row compared on Auctionator's daily prices ends its figures in a * (the legend is under the window line)
  local function mark(r) return r.R.source == "auctionator" and "*" or "" end
  local clist = UI.CreateList(cbox, {
    { key = "itemName", title = L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "price", title = L["Price change"], width = 110, align = "RIGHT", nosort = true,
      text = function(r) return r.R.ok and pctCell(r.R.closePct) .. mark(r) or S.Color(L["too few scans"], "dim") end },
    { key = "vol", drop = 1, title = L["Listed change"], width = 110, align = "RIGHT", nosort = true,
      text = function(r) return r.R.ok and r.R.volumePct and pctCell(r.R.volumePct) .. mark(r) or "" end },
  }, { id = "phases.compare", minFlex = 160, sortKey = "none", rowH = 26, onClick = function(d) H.openMarket(d) end,
    emptyText = L["Add a date to compare around."],
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Gap()
      if r.R.ok then
        tip:Data(L["Median price before"], U.Coins(r.R.before.close, true))
        tip:Data(L["Median price after"], U.Coins(r.R.after.close, true))
        if r.R.before.volume and r.R.after.volume then
          tip:Data(L["Median listed before"], string.format("%.0f", r.R.before.volume))
          tip:Data(L["Median listed after"], string.format("%.0f", r.R.after.volume))
        end
        if r.R.source == "auctionator" then
          tip:Foot(L["From Auctionator's daily prices (each day's lowest): your own scans have too few days."])
        end
      else
        tip:Line(L["%d days before, %d days after; each side needs %d days with a recorded price."]:format(
          r.R.before.days, r.R.after.days, P.MIN_DAYS), nil, true)
      end
    end })
  clist.frame:SetPoint("TOPLEFT", cbox, "TOPLEFT", 0, 0)
  clist.frame:SetPoint("BOTTOMRIGHT", cbox, "BOTTOMRIGHT", 0, 0)
  ph.picker, ph.add, ph.remove, ph.window, ph.source, ph.list = picker, addBtn, removeBtn, window, source, clist
  H.fillList(ph, clist)

  function ph.Refresh()
    local db, now = A.DB.Get(), time()
    local _, marker = current(now)
    picker.Update()
    picker.frame:SetEnabled(marker ~= nil)
    if not marker then picker.frame:SetText(L["No dates yet"]) end
    removeBtn:SetEnabled(marker ~= nil and not marker.event)
    if not marker then
      setTop(nil)
      window:SetText("")
      source:SetText("")
      clist:SetEmptyText(L["Add a date to compare around."])
      clist:SetRows({})
      return
    end
    local w = P.Window(marker, now)
    local span = L["Before %s - %s  ·  After %s - %s"]:format(dayText(w.beforeFrom), dayText(w.beforeTo),
      dayText(w.afterFrom), dayText(w.afterTo))
    local note
    if w.startsIn > 0 then
      note = S.Color((w.startsIn == 1 and L["Starts tomorrow: nothing to compare yet."]
        or L["Starts in %d days: nothing to compare yet."]:format(w.startsIn)), "orange")
    elseif w.days < P.MIN_DAYS then
      note = S.Color(L["Too soon: each side needs %d days of scans."]:format(P.MIN_DAYS), "orange")
    elseif w.days < P.DAYS then
      note = S.Color(L["%d of %d days so far"]:format(w.days, P.DAYS), "dim")
    end
    window:SetText(note and (span .. "\n" .. note) or span)
    local rows, src = P.Rows(db, db.settings, now, marker)
    setTop(marker, rows)
    clist:SetEmptyText(L["No watched items. Pin items on the Market page."])
    local text = ""
    if src.total > 0 and src.pinned then
      text = src.total > #rows and L["Your Market watchlist: %d items, the first %d shown."]:format(src.total, #rows)
        or src.total == 1 and L["Your Market watchlist: 1 item."]
        or L["Your Market watchlist: %d items."]:format(src.total)
    elseif src.total > 0 then
      text = src.total == 1 and L["Your best seller. Pin items on the Market page to choose your own."]
        or L["Your %d best sellers. Pin items on the Market page to choose your own."]:format(src.total)
    end
    for _, r in ipairs(rows) do
      if r.R.source == "auctionator" then
        text = text .. (text == "" and "" or "\n") .. L["* From Auctionator's daily prices: too few days of your own scans."]
        break
      end
    end
    source:SetText(text)
    clist:SetRows(rows)
  end
end
