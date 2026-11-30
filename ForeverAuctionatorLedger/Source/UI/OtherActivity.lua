-- "Other" view of the Activity page: gold that is not the auction house (questing, looting, mail, trades,
-- vendors, taxis, trainers).
-- A table (time, character, type, source, amount) with type chips and a totals line; the page range and the
-- character filter apply. Built by ActivityPage into its toolbar (`bar`), body (`f`) and footer line.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local U, O = A.Util, A.Other

-- The type badge and chips read S.KINDS (UI/Skin.lua); add the types without touching that file.
for _, k in ipairs(O.KINDS) do S.KINDS[k.key] = { label = k.label, color = k.color } end

-- Returns { bar, list, kinds, Rows(), Refresh(), Export(), SetShown(on) }. `after` is the toolbar control the
-- chips start to the right of.
function UI.CreateOtherView(page, f, bar, footer, after, ctx)
  local ov = { kinds = {} }
  for _, k in ipairs(O.KINDS) do ov.kinds[k.key] = true end

  ov.bar = CreateFrame("Frame", nil, bar)
  ov.bar:SetPoint("TOPLEFT", after, "TOPRIGHT", 12, 0)
  ov.bar:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
  local prev
  ov.chips = {}
  for _, k in ipairs(O.KINDS) do
    local b = S.Button(ov.bar, k.label, 66, 22, function(self)
      if IsShiftKeyDown and IsShiftKeyDown() then
        -- Shift: only this type; again on the only one selected brings every type back
        local solo = ov.kinds[k.key]
        for _, o in ipairs(O.KINDS) do if o.key ~= k.key and ov.kinds[o.key] then solo = false end end
        for _, o in ipairs(O.KINDS) do
          ov.kinds[o.key] = solo or o.key == k.key
          ov.chips[o.key]:SetSelected(ov.kinds[o.key])
        end
      elseif IsAltKeyDown and IsAltKeyDown() then
        -- Alt: flip every other type, this one stays as it is
        for _, o in ipairs(O.KINDS) do
          if o.key ~= k.key then ov.kinds[o.key] = not ov.kinds[o.key]; ov.chips[o.key]:SetSelected(ov.kinds[o.key]) end
        end
      else
        ov.kinds[k.key] = not ov.kinds[k.key]
        self:SetSelected(ov.kinds[k.key])
      end
      page:Refresh()
    end)
    b:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(k.label, 1, 1, 1)
      GameTooltip:AddLine("Click to show or hide.", 0.8, 0.8, 0.8)
      GameTooltip:AddLine("Shift-click: only this type (again for all).", 0.8, 0.8, 0.8)
      GameTooltip:AddLine("Alt-click: flip every other type.", 0.8, 0.8, 0.8)
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetAccent(k.color)
    b:SetSelected(true)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", ov.bar, "LEFT", 0, 0) end
    ov.chips[k.key] = b
    prev = b
  end
  local hint = S.Text(ov.bar, S.FONT_SMALL, "RIGHT", S.C.dim)
  hint:SetPoint("RIGHT", ov.bar, "RIGHT", -2, 0)
  hint:SetPoint("LEFT", prev, "RIGHT", 12, 0)
  hint:SetText("Not part of AH profit.")

  local function rowTip(d, tip)
    tip:AddLine(O.KIND_LABEL[d.kind] or d.kind, 1, 1, 1)
    if d.t then tip:AddLine(date("%Y-%m-%d %H:%M:%S", d.t), 0.8, 0.8, 0.8) end
    if d.source and d.source ~= "" then tip:AddLine(d.source, 0.8, 0.8, 0.8) end
    tip:AddLine((d.amount >= 0 and "Received " or "Paid ") .. U.Coins(math.abs(d.amount), true), 0.8, 0.8, 0.8)
    if d.itemCount and d.itemCount > 0 then tip:AddLine(d.itemCount .. (d.itemCount == 1 and " item" or " items") .. " with it", 0.8, 0.8, 0.8) end
    if d.char and d.char ~= "" then tip:AddLine("Character: " .. d.char, 0.8, 0.8, 0.8) end
  end

  local cols = {
    { key = "t", title = "When", width = 76, text = function(r) return S.Color(U.Ago(time() - (r.t or 0)), "muted") end },
    { key = "char", title = "Character", weight = 22, firstAsc = true, text = function(r) return S.Color(r.char or "", "muted") end },
    { key = "kind", title = "Type", width = 92, firstAsc = true, kind = "badge", badge = function(r) return r.kind end },
    { key = "source", title = "Source", weight = 40, firstAsc = true, text = function(r) return r.source end },
    { key = "amount", title = "Amount", width = 124, align = "RIGHT", text = function(r) return S.Signed(r.amount) end },
  }
  ov.list = UI.CreateList(f, cols, { sortKey = "t", sortAsc = false, onSort = function() page:Refresh() end,
    onTooltip = rowTip, emptyText = "No other activity for this filter" })
  ov.list.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  ov.list.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 2, 4)
  ov.list.frame:Hide()
  ov.bar:Hide()

  function ov:Rows()
    local rows = O.Rows(A.DB.Get(), UI.Range(), UI.state.char, time(), self.kinds)
    return A.Query.Sort(rows, self.list.sortKey, self.list.sortAsc)
  end

  function ov:Refresh()
    local rows = self:Rows()
    self.list:SetRows(rows)
    local t = O.Totals(rows)
    footer:SetText(string.format("%d events    In %s    Out %s    Net %s", t.count,
      S.Color(U.CoinsShort(t.inn), "green"), S.Color(U.CoinsShort(t.out), "red"), S.Signed(t.net)))
  end

  function ov:Export() return O.CSV(self:Rows()) end

  function ov:SetShown(on)
    self.bar:SetShown(on)
    self.list.frame:SetShown(on)
  end
  return ov
end
