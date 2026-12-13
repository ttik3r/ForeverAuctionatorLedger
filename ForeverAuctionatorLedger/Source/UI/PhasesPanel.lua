-- Stats > Phases: your markers and the before/after price compare around the chosen marker for the watched
-- items. Numbers come from Ledger/Phases.lua. Raid prep is a dated target set (Ledger/Targets.lua).
-- UI.BuildPhases(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local MAX_WATCHED = 15
local MAX_MARKER_LINES = 7 -- marker lines shown around the chosen one; the rest are counted, so the compare list keeps its room

if StaticPopupDialogs then
  local function value(self)
    local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
    return box and box:GetText() or ""
  end
  local function done(ok, why)
    if ok then A.Data.Changed() else A.Print(why) end
  end
  StaticPopupDialogs.AHLEDGER_ADD_MARKER = {
    text = L["Enter the date and name, for example: 2026-12-05 Raid release"],
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel", hasEditBox = true,
    OnAccept = function(self)
      local day, name = value(self):match("^%s*(%S+)%s+(.-)%s*$")
      done(A.Phases.Add(A.DB.Get().settings, day, name))
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs.AHLEDGER_REMOVE_MARKER = {
    text = L["Remove the phase marker %s?"],
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
    OnAccept = function(_, id) done(A.Phases.Remove(A.DB.Get().settings, id)) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

function UI.BuildPhases(page, ctx, section, H)
  local P, M = A.Phases, A.Market
  local ph = section("phases")
  local chosenId -- chosen marker's id (page-local, defaults to the latest marker that has started); an id, not an
  -- index, so event markers entering or leaving the list don't switch the compare
  local function indexOf(ms, id) for i, m in ipairs(ms) do if m.id == id then return i end end end

  local function settings() return A.DB.Get().settings end

  -- ## Markers and the chosen one
  H.subheading(ph, L["Markers"], 0, 0)
  local removeMarker = S.FitWidth(S.Button(ph, L["Remove marker..."], 130, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, marker in ipairs(P.Markers(settings())) do
        root:CreateButton(marker.label, function() StaticPopup_Show("AHLEDGER_REMOVE_MARKER", marker.label, nil, marker.id) end)
      end
    end)
  end), 130)
  removeMarker:SetPoint("TOPRIGHT", ph, "TOPRIGHT", 0, 0)
  local addMarker = S.FitWidth(S.Button(ph, L["Add marker..."], 110, nil, function()
    StaticPopup_Show("AHLEDGER_ADD_MARKER")
  end), 110)
  addMarker:SetPoint("RIGHT", removeMarker, "LEFT", -6, 0)
  local markerFS = H.textBlock(ph, S.FONT, nil, 8)
  markerFS:SetPoint("TOPLEFT", ph, "TOPLEFT", 0, -26)
  markerFS:SetPoint("TOPRIGHT", ph, "TOPRIGHT", 0, -26)
  local cycle = S.FitWidth(S.Button(ph, L["Marker"], 270, nil, function()
    local ms = P.All(settings(), time())
    local nextM = ms[((indexOf(ms, chosenId) or 1) % math.max(1, #ms)) + 1]
    chosenId = nextM and nextM.id
    page.sections.phases.Refresh()
  end), 270)
  cycle:SetPoint("TOPLEFT", markerFS, "BOTTOMLEFT", 0, 0)
  local cmpNote = S.Text(ph, S.FONT_DISABLE_SMALL, "LEFT")
  cmpNote:SetPoint("LEFT", cycle, "RIGHT", 8, 0)
  cmpNote:SetPoint("RIGHT", ph, "RIGHT", 0, 0)
  -- ## Before / after for the watched items
  local cbox = CreateFrame("Frame", nil, ph)
  cbox:SetPoint("TOPLEFT", cycle, "BOTTOMLEFT", 0, -10) -- under the marker list, however many markers it holds
  cbox:SetPoint("BOTTOMRIGHT", ph, "BOTTOMRIGHT", 0, 30)
  H.subheading(cbox, L["Before and after (7 days each side)"], 0, 0)
  local function pctCell(v) return v and string.format("%+.0f%%", v) or "" end
  local clist = UI.CreateList(cbox, {
    { key = "itemName", title = L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "price", title = L["Price"], width = 140, align = "RIGHT", nosort = true,
      text = function(r) return r.R.ok and pctCell(r.R.closePct) or S.Color(L["not enough data"], "dim") end },
    { key = "vol", drop = 1, title = L["Volume"], width = 58, align = "RIGHT", nosort = true,
      text = function(r) return r.R.ok and pctCell(r.R.volumePct) or "" end },
  }, { id = "phases.compare", minFlex = 180, sortKey = "none", rowH = 26, onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
    emptyText = L["No watched items. Pin items on the Market page."],
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      if r.R.ok then
        tip:Line(L["Median close: %s before, %s after"]:format(U.Coins(r.R.before.close, true), U.Coins(r.R.after.close, true)), "white")
        if r.R.before.volume and r.R.after.volume then
          tip:Line(L["Median volume: %.0f before, %.0f after"]:format(r.R.before.volume, r.R.after.volume), "white")
        end
      else
        tip:Line(L["%d days before, %d days after; each side needs %d days with a recorded close."]:format(
          r.R.before.days, r.R.after.days, P.MIN_DAYS), nil, true)
      end
    end })
  clist.frame:SetPoint("TOPLEFT", cbox, "TOPLEFT", 0, -24)
  clist.frame:SetPoint("BOTTOMRIGHT", cbox, "BOTTOMRIGHT", 0, 0)
  local statusFS = S.Text(ph, S.FONT_DISABLE_SMALL, "LEFT")
  statusFS:SetPoint("BOTTOMLEFT", ph, "BOTTOMLEFT", 2, 0)
  statusFS:SetPoint("RIGHT", ph, "RIGHT", 0, 0)
  statusFS:SetWordWrap(true)
  statusFS:SetText(L["Raid prep is a dated target set: Crafts or Sniper > Targets."])

  function ph.Refresh()
    local db, now = A.DB.Get(), time()
    local st = db.settings
    local ms = P.All(st, now)
    removeMarker:SetEnabled(st.phaseMarkers and next(st.phaseMarkers) ~= nil)
    local idx = indexOf(ms, chosenId)
    if not idx then
      for i, m in ipairs(ms) do if m.t <= now then idx = i end end
      idx = idx or 1
      chosenId = ms[idx] and ms[idx].id
    end
    local marker = ms[idx]
    -- markers: a window of MAX_MARKER_LINES around the chosen one
    local first = math.max(1, math.min(idx - math.floor(MAX_MARKER_LINES / 2), #ms - MAX_MARKER_LINES + 1))
    local last = math.min(#ms, first + MAX_MARKER_LINES - 1)
    local lines = {}
    for i = first, last do
      local m = ms[i]
      lines[#lines + 1] = string.format("%s  %s  %s", date("%Y-%m-%d", m.t), S.Color(m.label, "text"), S.Color(m.event and L["(event)"] or "(" .. m.id .. ")", "dim"))
    end
    local hidden = {}
    if first > 1 then hidden[#hidden + 1] = L["%s earlier"]:format(first - 1) end
    if last < #ms then hidden[#hidden + 1] = L["%s later"]:format(#ms - last) end
    if #hidden > 0 then
      lines[#lines + 1] = S.Color(L["%s: Compare around steps through them"]:format(table.concat(hidden, ", ")), "dim")
    end
    markerFS:SetText(table.concat(lines, "\n"))
    cycle:SetLabel(marker and L["Compare around: %s"]:format(P.Short(marker)) or L["No markers"])
    cycle:SetEnabled(marker ~= nil)
    cmpNote:SetText(not marker and L["Add one with Add marker..."]
      or marker.t > now and L["Not started yet: the after side fills from that day."] or "")
    if cmpNote:GetUnboundedStringWidth() > (cmpNote:GetWidth() or 0) then cmpNote:SetText(L["Not started yet"]) end
    -- compare rows for the watched items
    local list = M.Watchlist(st, db, now)
    local rows = {}
    for _, key in ipairs(list) do
      local d = M.ParseKey(key)
      if marker and d.kind == "item" and #rows < MAX_WATCHED then
        rows[#rows + 1] = { itemName = M.NameOf(d.itemID) or L["Item %s"]:format(d.itemID), itemID = d.itemID,
          R = P.Compare(key, marker, P.DAYS, db) }
      end
    end
    clist:SetRows(rows)
  end
end
