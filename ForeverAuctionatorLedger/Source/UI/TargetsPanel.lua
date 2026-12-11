-- Targets (AHL-177): the "keep N" table (Ledger/Targets.lua), opened over the Crafts list or the Sniper by the bar's
-- "Targets (n)" button. Columns Item / Keep / Have / Short / Source. The set picker shows every target that counts
-- now (All targets) or one dated set, ended or not, and holds the set actions (new, edit, delete, watch). A row
-- click sets its keep (0 removes it; a sniper cap row opens empty, for a target of its own); Add puts an item into
-- the picked set.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local T = A.Targets

local PAD = 12

local function boxText(self)
  local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
  return box and box:GetText() or ""
end

local function fill(self, text)
  local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
  if box then box:SetText(text or ""); if box.HighlightText then box:HighlightText() end end
end

-- "Raid 2026-12-16" -> "Raid", "2026-12-16" (the last word is the day).
local function nameDay(text)
  return tostring(text or ""):match("^%s*(.-)%s+(%S+)%s*$")
end

-- data.panel: the panel to redraw after a popup (nil when a test calls the popup alone).
local function done(data, ok, why)
  if not ok then A.Print(tostring(why or L["not changed"])); return end
  if data and data.panel then data.panel:Changed() end
end

local function popup(key, def)
  def.button1, def.button2 = ACCEPT or "Accept", CANCEL or "Cancel"
  def.timeout, def.whileDead, def.hideOnEscape, def.preferredIndex = 0, true, true, 3
  StaticPopupDialogs[key] = def
end

popup("AHLEDGER_TARGET_NEW_SET", {
  text = L["Name and day of the new target set, for example Raid 2026-12-16. It ends by itself after that day."],
  hasEditBox = true,
  OnAccept = function(self, data)
    local name, day = nameDay(boxText(self))
    local id, why = T.AddSet(A.DB.Get(), name, day)
    if id and data and data.panel then data.panel.set = id end
    done(data, id, why)
  end,
})

popup("AHLEDGER_TARGET_EDIT_SET", {
  text = L["New name and day of %s (name YYYY-MM-DD):"],
  hasEditBox = true,
  OnShow = function(self, data)
    local set = data and T.Store(A.DB.Get()).sets[data.set]
    if set then fill(self, set.name .. " " .. set.day) end
  end,
  OnAccept = function(self, data)
    local name, day = nameDay(boxText(self))
    if not name then return done(data, nil, L["type a name and a day, for example Raid 2026-12-16"]) end
    done(data, T.EditSet(A.DB.Get(), data and data.set, name, day))
  end,
})

popup("AHLEDGER_TARGET_DELETE_SET", {
  text = L["Delete the target set %s and its items' targets?"],
  OnAccept = function(_, data)
    local n = T.RemoveSet(A.DB.Get(), data and data.set)
    if n and data and data.panel then data.panel.set = nil end
    done(data, n, L["no such set"])
  end,
})

popup("AHLEDGER_TARGET_ADD", {
  text = L["Item to keep and how many (a link, id or name, then a number)%s:"],
  hasEditBox = true,
  OnAccept = function(self, data)
    local db = A.DB.Get()
    local id, n = A.CraftStock.ParseCommand(db, boxText(self))
    if not (id and n) then return done(data, nil, L["type an item and a number, for example Major Healing Potion 20"]) end
    local e = T.Items(db)[id]
    done(data, T.SetKeep(db, id, n, { set = data and data.set or nil,
      recipe = (A.CraftStock.Recipe(db, id, e and e.recipe)) }))
  end,
})

popup("AHLEDGER_TARGET_KEEP", {
  text = L["Units of %s to keep%s:"],
  hasEditBox = true,
  OnShow = function(self, data) if data then fill(self, tostring(data.keep or "")) end end,
  OnAccept = function(self, data)
    local n = tonumber(boxText(self))
    if not (n and data and data.itemID) then return done(data, nil, L["type a number"]) end
    local db = A.DB.Get()
    local e = T.Items(db)[data.itemID]
    -- a set row stays in its set, ended or not (Targets.SetKeep would move it out of an ended one)
    T.SetKeep(db, data.itemID, n, { set = data.set, recipe = (A.CraftStock.Recipe(db, data.itemID, e and e.recipe)) })
    done(data, true)
  end,
})

-- parent: the page frame; anchor: the frame the panel sits under; onClose(); onChange() after an edit (the
-- page redraws, the button count included). Returns { frame, list, set, Refresh(), Changed(), Count() }.
function UI.CreateTargetsPanel(parent, anchor, onClose, onChange)
  local p = {}
  local f = S.Panel(parent, { role = "main" })
  f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  f:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  f:Hide()
  p.frame = f
  local BTN_H = S.Compact("btnH")

  local back = S.FitWidth(S.Button(f, L["< Back"], 70, BTN_H, function() onClose() end), 70)
  back:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -8)
  p.back = back
  local title = S.Text(f, S.FONT_TITLE, "LEFT", C.head)
  title:SetPoint("LEFT", back, "RIGHT", 12, 0)
  title:SetText(L["Targets"])

  local add = S.FitWidth(S.Button(f, L["Add..."], 70, BTN_H, function()
    local set = p.set and T.Store(A.DB.Get()).sets[p.set]
    StaticPopup_Show("AHLEDGER_TARGET_ADD", set and (" " .. L["in %s"]:format(T.SetLabel(set))) or "", nil, { panel = p, set = p.set })
  end), 70)
  add:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -8)
  p.add = add

  local picker
  picker = S.FitWidth(S.Button(f, "", 150, BTN_H, function(self)
    local db, now = A.DB.Get(), time()
    UI.OpenMenu(self, function(_, root)
      root:CreateRadio(L["All targets"], function() return p.set == nil end, function() p.set = nil; p:Refresh() end)
      for _, s in ipairs(T.Sets(db, now)) do
        root:CreateRadio(s.label .. (s.ended and (" " .. L["(ended)"]) or ""), function() return p.set == s.id end,
          function() p.set = s.id; p:Refresh() end)
      end
      root:CreateDivider()
      root:CreateButton(L["New set..."], function() StaticPopup_Show("AHLEDGER_TARGET_NEW_SET", nil, nil, { panel = p }) end)
      local set = p.set and T.Store(db).sets[p.set]
      if set then
        local data = { panel = p, set = p.set }
        root:CreateButton(L["Edit set..."], function() StaticPopup_Show("AHLEDGER_TARGET_EDIT_SET", T.SetLabel(set), nil, data) end)
        root:CreateButton(L["Delete set..."], function() StaticPopup_Show("AHLEDGER_TARGET_DELETE_SET", T.SetLabel(set), nil, data) end)
        root:CreateButton(L["Watch its items"], function()
          local n = T.WatchSet(db, db.settings, data.set, time())
          A.Data.Changed()
          A.Print(L["%d items of %s added to the watch group \"%s\""]:format(n, T.SetLabel(set), set.name))
        end)
      end
    end)
  end), 150)
  picker:SetPoint("TOPRIGHT", add, "TOPLEFT", -6, 0)
  p.picker = picker
  title:SetPoint("RIGHT", picker, "LEFT", -12, 0)

  local function short(r)
    if r.short == 0 then return S.Color("0", "dim") end
    return S.Color(tostring(r.short), r.onList and "orange" or "dim")
  end
  local list = UI.CreateList(f, {
    { key = "itemName", title = L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "keep", title = L["Keep"], width = 56, align = "RIGHT", nosort = true, text = function(r) return tostring(r.keep) end },
    { key = "have", title = L["Have"], width = 56, align = "RIGHT", nosort = true, text = function(r) return tostring(r.have) end },
    { key = "short", title = L["Short"], width = 56, align = "RIGHT", nosort = true, text = short },
    { key = "source", title = L["Source"], width = 150, nosort = true,
      text = function(r) return r.ended and S.Color(T.SourceText(r) .. " " .. L["(ended)"], "dim") or T.SourceText(r) end },
  }, { id = "targets.list", sortKey = "none", rowH = S.Compact("rowH"),
    emptyText = L["No targets. Add one here, with Keep on a craft, or /fal keep <item> <n>"],
    onClick = function(r)
      -- a sniper cap row has no target yet: an empty box, not one filled with the cap
      local cap = r.kind == "cap"
      StaticPopup_Show("AHLEDGER_TARGET_KEEP", r.itemName, cap and (" " .. L["(its own target; 0 leaves it on the stock cap)"]) or (" " .. L["(0 removes the target)"]),
        { panel = p, itemID = r.itemID, keep = not cap and r.keep or nil, set = r.kind == "set" and r.set or nil })
    end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddDoubleLine(L["On \"%s\""]:format(T.LIST_NAME), T.Status(r), 0.75, 0.75, 0.75, 1, 1, 1)
      local how = r.kind == "craft" and L["Its materials go on the list while the craft profits."]
        or r.kind == "cap" and L["No target of its own: the Sniper's stock cap (Settings > Goblinomics > Recommended). The Sniper buys up to it."]
        or r.ended and L["The set has ended: move its day (Edit set) to use it again."]
        or L["The units short go on the list."]
      tip:AddLine(how, 0.8, 0.8, 0.8, true)
      tip:AddLine(r.kind == "cap" and L["Click to give it a target of its own."] or L["Click to change the keep (0 removes it)."], 0.5, 0.8, 1, true)
    end })
  list.frame:SetPoint("TOPLEFT", back, "BOTTOMLEFT", 0, -8)
  list.frame:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
  p.list = list

  local note = S.Text(f, S.FONT_SMALL, "LEFT", C.muted)
  note:SetWordWrap(true)
  note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 8)
  note:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 8)
  note:SetText(L["What is short goes on one Auctionator shopping list, \"%s\": a craft's materials while it profits, other items themselves. Sniper cap rows are the Sniper's limit for items with no target."]:format(T.LIST_NAME))
  p.note = note
  list.frame:SetPoint("BOTTOM", note, "TOP", 0, 8)

  local function layout()
    note:SetHeight(math.max(1, math.ceil(note:GetStringHeight() or 0)))
  end
  f:SetScript("OnSizeChanged", layout)
  S.OnRelayout(layout)

  -- Rows of the table now (the picked set's, or every target that counts plus the sniper cap rows).
  function p:Rows()
    local db = A.DB.Get()
    if self.set and not T.Store(db).sets[self.set] then self.set = nil end
    return T.Compute(db, time(), self.set).rows
  end

  function p:Count() return #T.Compute(A.DB.Get(), time()).rows end

  function p:Refresh()
    if not f:IsShown() then return end
    local rows = {}
    for i, r in ipairs(self:Rows()) do
      rows[i] = { itemName = r.name, itemID = r.itemID, keep = r.keep, have = r.have, short = r.short, source = r.source,
        kind = r.kind, set = r.set, ended = r.ended, onList = r.onList, why = r.why, craft = r.craft }
    end
    list:SetRows(rows)
    local set = self.set and T.Store(A.DB.Get()).sets[self.set]
    picker:SetLabel(L["Set: %s"]:format(set and (set.name .. " " .. T.DayLabel(set.day)) or L["All targets"]))
    layout()
  end

  function p:Changed()
    if onChange then onChange() else self:Refresh() end
  end

  function p:Show() f:Show(); self:Refresh() end
  function p:Hide() f:Hide() end
  return p
end
