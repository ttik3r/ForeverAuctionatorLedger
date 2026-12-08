-- Level up panel (AHL-65): a compact floating panel opened by the "Level up" button of the profession
-- window helper (UI/ProfessionHelper.lua). Target skill, the plan's steps from Ledger/LevelUp.lua (recipe,
-- crafts, skill range, cost, resale credit, net), the totals, and "Shopping list": the reagents minus those
-- held onto the Auctionator list "AHLedger Level up". /fal levelup <target> updates it when shown.
local A = AHLedger
local UI = A.UI
local S = UI.Skin

local P = {}
UI.LevelUp = P

P.W, P.ROWS, P.ROW_H = 480, 12, 16
local COLS = { -- key, header, width, justify
  { "name", "Recipe", 160, "LEFT" }, { "crafts", "Crafts", 44, "RIGHT" }, { "skill", "Skill", 64, "RIGHT" },
  { "gross", "Cost", 66, "RIGHT" }, { "credit", "Resale", 60, "RIGHT" }, { "net", "Net", 66, "RIGHT" } }
local COLOUR_TOKEN = { orange = "orange", yellow = "gold", green = "green", grey = "grey" }

local panel
local state = { prof = nil, target = nil, offset = 0, res = nil }

local function coins(v) return A.Util.CoinsShort(v or 0) end

-- The open profession's skill, recorded now (the window scan runs a second later).
local function refreshSkill()
  local R = A.Recipes
  if not (R and R.Skill) then return nil end
  local ok, cur, max, prof = pcall(R.Skill)
  if ok and cur and prof then
    A.LevelUp.RecordSkill(A.DB.Get(), A.Util.Char(), prof, cur, max)
    return prof
  end
end

local function compute()
  local db = A.DB.Get()
  local prof, e = A.LevelUp.Skill(db, A.Util.Char(), state.prof)
  if not prof then prof, e = A.LevelUp.Skill(db, A.Util.Char()) end
  if not prof then
    state.res = A.LevelUp.Plan(db, {})
    return
  end
  state.prof = prof
  local target = state.target or e.max
  if not target or target <= e.cur then target = state.target or (e.cur + 25) end
  state.res = A.LevelUp.Plan(db, { prof = prof, current = e.cur, max = e.max, target = target })
  state.cur, state.max = e.cur, e.max
end

local function rowTip(row)
  local st = row.step
  if not (st and GameTooltip) then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(st.name)
  local function line(l, v) GameTooltip:AddDoubleLine(l, v, 0.75, 0.75, 0.75, 1, 1, 1) end
  line("Skill", string.format("%d to %d (%s at the start)", st.from, st.to, st.colour))
  line("Crafts (expected)", tostring(st.crafts))
  local v = st.perCraft
  line("Cost per craft", coins(v.gross) .. (v.fromCost > 0 and string.format(" (%d reagent%s at your cost)", v.fromCost, v.fromCost == 1 and "" or "s") or ""))
  line("Resale per craft", v.credit > 0 and string.format("%s (%.0f%% own sell chance)", coins(v.credit), (v.chance or 0) * 100)
    or (v.market and "0 (you have not sold it)" or "0 (no market value)"))
  line("Net", coins(st.net))
  if st.estimate then GameTooltip:AddLine("Estimate: the colour was not seen at every skill level of this step.", 0.6, 0.6, 0.6, true) end
  GameTooltip:Show()
end

local function build()
  local f = S.Panel(UIParent, { title = "Level up", tex = true })
  f:SetSize(P.W, 132 + P.ROWS * P.ROW_H)
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:SetClampedToScreen(true)
  f.close = S.Button(f, "x", 20, 18, function() f:Hide() end)
  f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

  f.skill = S.Text(f, S.FONT_SMALL, "LEFT", S.C.muted)
  f.skill:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -30)
  f.plan = S.Button(f, "Plan", 50, 20, function() P.SetTarget(tonumber(f.target:GetText())) end)
  f.plan:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -26)
  f.target = S.SearchBox(f, "skill")
  f.target:SetWidth(60)
  f.target:SetPoint("RIGHT", f.plan, "LEFT", -6, 0)
  f.target.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); P.SetTarget(tonumber(f.target:GetText())) end)
  f.targetLabel = S.Text(f, S.FONT_SMALL, "RIGHT", S.C.muted)
  f.targetLabel:SetPoint("RIGHT", f.target, "LEFT", -6, 0)
  f.targetLabel:SetText("Target")

  local x = 10
  f.head = {}
  for _, c in ipairs(COLS) do
    local h = S.Label(f, c[2])
    h:SetJustifyH(c[4])
    h:SetWidth(c[3])
    h:SetPoint("TOPLEFT", f, "TOPLEFT", x, -58)
    f.head[c[1]] = h
    x = x + c[3] + 6
  end
  f.rows = {}
  for i = 1, P.ROWS do
    local r = CreateFrame("Frame", nil, f)
    r:SetHeight(P.ROW_H)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -72 - (i - 1) * P.ROW_H)
    r:SetPoint("RIGHT", f, "RIGHT", -6, 0)
    r:EnableMouse(true)
    r:SetScript("OnEnter", rowTip)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    local cx = 4
    for _, c in ipairs(COLS) do
      local fs = S.Text(r, S.FONT_SMALL, c[4])
      fs:SetWidth(c[3])
      fs:SetWordWrap(false)
      fs:SetPoint("LEFT", r, "LEFT", cx, 0)
      r[c[1]] = fs
      cx = cx + c[3] + 6
    end
    f.rows[i] = r
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    local n = state.res and #state.res.steps or 0
    state.offset = math.max(0, math.min(math.max(0, n - P.ROWS), state.offset - delta))
    P.Render()
  end)

  f.total = S.Text(f, S.FONT_SMALL, "LEFT")
  f.total:SetWordWrap(false)
  f.total:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 40)
  f.total:SetPoint("RIGHT", f, "RIGHT", -10, 0)
  f.status = S.Text(f, S.FONT_SMALL, "LEFT", S.C.muted)
  f.status:SetWordWrap(false)
  f.status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 14)
  f.status:SetPoint("RIGHT", f, "RIGHT", -130, 0)
  f.list = S.ActionButton(f, "Shopping list", 110, 20, function() P.PushList() end)
  f.list:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
  f.list:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Shopping list")
    GameTooltip:AddLine("Every reagent of the plan, minus what your characters hold (bags, bank, mail), goes on the Auctionator list \""
      .. A.LevelUp.LIST_NAME .. "\".", 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
  end)
  f.list:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  _G.AHLedgerLevelUpFrame = f
  table.insert(UISpecialFrames, "AHLedgerLevelUpFrame")
  f:Hide()
  return f
end

local function skippedText(sk)
  local parts = {}
  if sk.noColour > 0 then parts[#parts + 1] = string.format("%d without skill-up colours", sk.noColour) end
  if sk.noPrice > 0 then parts[#parts + 1] = string.format("%d without prices", sk.noPrice) end
  if sk.cooldown > 0 then parts[#parts + 1] = string.format("%d on cooldown", sk.cooldown) end
  if #parts == 0 then return "" end
  return "Recipes left out: " .. table.concat(parts, ", ")
end

function P.Render()
  local f = panel
  if not (f and f:IsShown()) then return end
  local res = state.res
  local LU = A.LevelUp
  f.skill:SetText(state.prof and string.format("%s %d / %s", state.prof, state.cur or 0, state.max and tostring(state.max) or "?") or "No profession seen yet")
  if not f.target.edit:HasFocus() then f.target:SetText(res and res.target and tostring(res.target) or "") end
  local steps = res and res.steps or {}
  -- rows grow with the text size: never shorter than the small font plus 4 px
  local _, size = S.Fonts.small:GetFont()
  local rh = math.max(P.ROW_H, math.ceil(size or 10) + 4)
  for i, r in ipairs(f.rows) do
    r:SetHeight(rh)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -72 - (i - 1) * rh)
    r:SetPoint("RIGHT", f, "RIGHT", -6, 0)
  end
  f:SetHeight(132 + P.ROWS * rh)
  state.offset = math.max(0, math.min(state.offset, math.max(0, #steps - P.ROWS)))
  for i, r in ipairs(f.rows) do
    local st = steps[i + state.offset]
    r.step = st
    if st then
      r.name:SetText(S.Color(st.name .. (st.estimate and " *" or ""), COLOUR_TOKEN[st.colour] or "text"))
      r.crafts:SetText(tostring(st.crafts))
      r.skill:SetText(st.from .. "-" .. st.to)
      r.gross:SetText(coins(st.gross))
      r.credit:SetText(st.credit > 0 and coins(st.credit) or S.Color("-", "muted"))
      r.net:SetText(st.net < 0 and S.Color(coins(st.net), "green") or coins(st.net))
      r:Show()
    else
      r:Hide()
    end
  end
  f.total:SetText(res and LU.SummaryText(res) or "")
  local status = res and skippedText(res.skipped) or ""
  if #steps > P.ROWS then status = string.format("%d steps (scroll)%s", #steps, status ~= "" and "; " .. status or "") end
  if res and res.estimate then status = (status ~= "" and status .. "; " or "") .. "* estimate" end
  f.status:SetText(status)
  f.list:SetShown(res ~= nil and #steps > 0)
end

function P.Refresh()
  if not (panel and panel:IsShown()) then return end
  compute()
  P.Render()
end

-- Open the panel (prof: that profession; default the one in the open window, else the last seen), beside
-- the profession window (right of its side panel when that shows) when it is placed on screen.
function P.Open(prof)
  panel = panel or build()
  state.prof = prof or refreshSkill() or state.prof
  state.offset = 0
  panel:ClearAllPoints()
  local side = UI.ProfPanel and UI.ProfPanel.IsShown() and UI.ProfPanel.Frame()
  local pf = side or (UI.ProfHelper and UI.ProfHelper.Host())
  local placed = type(pf) == "table" and pf.IsShown and pf.GetRect and pf:IsShown() and select(2, pcall(pf.GetRect, pf))
  if placed then
    if side and UI.ProfPanel.side == "left" then panel:SetPoint("TOPRIGHT", pf, "TOPLEFT", -4, 0) -- away from the window
    else panel:SetPoint("TOPLEFT", pf, "TOPRIGHT", 4, 0) end
  else
    panel:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
  panel:Show()
  P.Refresh()
end

function P.Toggle(prof)
  if panel and panel:IsShown() then panel:Hide() else P.Open(prof) end
end

function P.IsShown() return panel ~= nil and panel:IsShown() end

-- New target skill (nil keeps the current one); recomputes when shown.
function P.SetTarget(t)
  if t then state.target = math.floor(t) end
  P.Refresh()
end

-- The current plan's reagents onto "AHLedger Level up".
function P.PushList()
  if not state.res then return end
  local n, err, _, skipped = A.LevelUp.PushList(state.res)
  local msg
  if n then
    msg = string.format("\"%s\": %d reagent%s to buy%s", A.LevelUp.LIST_NAME, n, n == 1 and "" or "s",
      (skipped or 0) > 0 and string.format(" (%d names still loading)", skipped) or "")
  else
    msg = "Shopping list not updated: " .. tostring(err)
  end
  A.Print(msg)
  if panel then panel.status:SetText(msg) end
end

A.Data.Subscribe(function() if A.DB.ready then pcall(P.Refresh) end end)
