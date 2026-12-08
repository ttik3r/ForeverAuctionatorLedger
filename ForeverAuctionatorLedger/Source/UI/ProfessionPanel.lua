-- Side panel beside the game's profession window (AHL-125; modern ProfessionsFrame or classic TradeSkillFrame): the
-- selected recipe's materials at their prices, the materials total, the sale after the AH cut, the profit and margin,
-- the profit per hour at your own crafting pace, what you made and sold, and the best recipes of that profession.
-- The numbers are the Crafts tab's (Crafting.Breakdown with Crafting.Chains and the faction cut), the same as the
-- profit tags on the list (CraftStats.Profits). Read only: no button here spends, posts or buys anything.
-- Setting: settings.profPanel (Settings > Profession window), with the crafts module. The X hides it until the window
-- opens again. Lines are laid out top-down and trimmed to the panel's height, best recipes first, then materials,
-- so nothing runs past the edge at any text size.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local U = A.Util

local PP = {}
UI.ProfPanel = PP

PP.W = 250
PP.MAX_MATS = 6 -- material lines before "+n more"

-- Blizzard-style colours, fixed so the panel reads like the profession window whatever the addon skin.
local GOLD, GREEN, RED, GREY, WHITE = "|cffffd100", "|cff40ff40", "|cffff4040", "|cff9d9d9d", "|cffffffff"

local panel, failed
local dismissed = false

local function signed(v)
  if v > 0 then return GREEN .. "+" .. U.CoinsShort(v) .. "|r" end
  if v < 0 then return RED .. U.CoinsShort(v) .. "|r" end
  return GREY .. "0|r"
end

local function recipeOf(db, rid, now)
  if rid == nil then return nil end
  local rec = A.CraftStats.Recipe(db, rid, now) -- the profits map: no Mastercraft walk per render
  if rec then return rec end
  local _, r = UI.ProfHelper.ReadRecipe(rid)
  return type(r) == "table" and r or nil
end

-- The panel's lines for a recipe (pure; tests): { { text, value, kind = "title" | "head" | "row" | "note",
-- group = "mats" | "top" | nil } }, top to bottom. rid: recipe key (nil: nothing selected).
function PP.Lines(db, rid, itemID, now)
  local out = {}
  local function add(text, value, kind, group) out[#out + 1] = { text = text, value = value, kind = kind or "row", group = group } end
  local rec = recipeOf(db, rid, now)
  local C = A.Crafting
  local priceOf, sellOf = C.Chains(db)
  if not rec then
    add(GREY .. "Pick a recipe to see its costs.|r", nil, "note")
  else
    itemID = itemID or rec.o
    local name = rec.n or (itemID and A.Market.NameOf(itemID)) or ("Recipe " .. tostring(rid))
    add(GOLD .. name .. "|r", nil, "title")
    local loop = A.CraftStock.Loop(db, now)
    local it = loop and itemID and loop.byID[itemID]
    local pace = it and it.hours > 0 and it.made > 0 and it.made / it.hours or nil
    local ok, B = pcall(C.Breakdown, rec, priceOf, U.Cut(), sellOf, { unitsPerHour = pace })
    if ok and type(B) == "table" then
      for i, g in ipairs(B.reagents) do
        if i > PP.MAX_MATS then
          add(GREY .. "+" .. (#B.reagents - PP.MAX_MATS) .. " more|r", nil, "row", "mats")
          out[#out].more = #B.reagents - PP.MAX_MATS
          break
        end
        local n = A.Market.NameOf(g.itemID) or ("Item " .. g.itemID)
        add(g.qty .. " x " .. n, g.cost and (WHITE .. U.CoinsShort(g.cost) .. "|r") or (RED .. "no price|r"), "row", "mats")
      end
      add("Materials", B.cost and (WHITE .. U.CoinsShort(B.cost) .. "|r") or (GREY .. "-|r"))
      add("Sells for, after cut", B.net and (WHITE .. U.CoinsShort(B.net) .. "|r") or (GREY .. "-|r"))
      if B.profit then
        local margin = B.margin and string.format(" (%s%d%%)", B.margin > 0 and "+" or "", math.floor(B.margin * 100 + 0.5)) or ""
        add("Profit", signed(B.profit) .. margin)
        if B.perHour then add("Per hour", signed(B.perHour)) end
      else
        add("Profit", GREY .. "-|r")
        if B.reason then add(GREY .. B.reason .. "|r", nil, "note") end
      end
    end
    local hint = it and A.CraftLoop.Hint(it)
    if hint then add(hint, nil, "note") end
  end
  local R = UI.ProfHelper.Profits()
  local top = A.CraftStats.Top(R, A.CraftStats.TOP, rec and rec.p or nil)
  if #top > 0 then
    add(GOLD .. "Best recipes|r", nil, "head", "top")
    for _, e in ipairs(top) do
      add(e.rec.n or ("Recipe " .. tostring(e.id)), UI.ProfHelper.TagText(e.id, R), "row", "top")
    end
  end
  return out
end

-- Drop lines until the heights fit in h: the best recipes from the bottom (their heading with the last one), then
-- the material lines (their place taken by "+n more"), then whatever is left at the bottom.
function PP.Fit(lines, h, heightOf)
  local function total()
    local t = 0
    for _, l in ipairs(lines) do t = t + heightOf(l) end
    return t
  end
  local function dropLast(group)
    for i = #lines, 1, -1 do
      if lines[i].group == group then table.remove(lines, i); return true end
    end
  end
  while total() > h and dropLast("top") do
    local rows = 0
    for _, l in ipairs(lines) do if l.group == "top" and l.kind == "row" then rows = rows + 1 end end
    if rows == 0 then dropLast("top") end
  end
  local first, countMats, hidden = nil, 0, 0
  for i, l in ipairs(lines) do
    if l.group == "mats" then first = first or i; countMats = countMats + (l.more or 1) end
  end
  while total() > h and dropLast("mats") do hidden = hidden + 1 end
  if hidden > 0 then
    -- shown reagents stay in their place; one "+n more" line after them stands for the rest
    local shownMats = 0
    for _, l in ipairs(lines) do if l.group == "mats" then shownMats = shownMats + 1 end end
    table.insert(lines, first + shownMats, { text = GREY .. "+" .. (countMats - shownMats) .. " more|r", kind = "row", group = "matsMore" })
  end
  while total() > h and #lines > 0 do table.remove(lines) end
  return lines
end

local function fontSize(obj, default)
  local ok, _, size = pcall(obj.GetFont, obj)
  return ok and type(size) == "number" and size > 0 and size or default
end

local function lineHeight(l)
  local size = l.kind == "title" and fontSize(S.Fonts.normal, 12) or fontSize(S.Fonts.small, 10)
  return math.ceil(size * 1.3) + (l.kind == "head" and 6 or 2)
end

local function build()
  local f = UI.MailPanel("Ledger", 26)
  f:SetWidth(PP.W)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:Hide()
  f.inset = f.Inset or f
  f.left, f.right = {}, {}
  if f.CloseButton then
    f.CloseButton:SetScript("OnClick", function() dismissed = true; PP.Update() end)
  end
  f:SetScript("OnSizeChanged", function() PP.Render() end)
  return f
end

local function fontString(parent, list, i, justify)
  local fs = list[i]
  if not fs then
    fs = parent:CreateFontString(nil, "OVERLAY", S.FONT_SMALL)
    fs:SetJustifyH(justify)
    fs:SetWordWrap(false)
    list[i] = fs
  end
  return fs
end

-- Draw the selected recipe's lines into the panel.
function PP.Render()
  local f = panel
  if not (f and f:IsShown()) then return end
  local db, now = A.DB.Get(), time()
  local rid, itemID = UI.ProfHelper.Selected()
  local ok, lines = pcall(PP.Lines, db, rid, itemID, now)
  if not ok then
    UI.LogOnce("profpanel", "profession panel lines failed: " .. tostring(lines))
    lines = {}
  end
  local inset = f.inset
  local w, h = inset:GetWidth() or PP.W, inset:GetHeight() or 0
  lines = PP.Fit(lines, math.max(0, h - 16), lineHeight)
  local inner = math.max(40, w - 16)
  local y = -8
  for i, l in ipairs(lines) do
    local left, right = fontString(inset, f.left, i, "LEFT"), fontString(inset, f.right, i, "RIGHT")
    left:SetFontObject(l.kind == "title" and S.FONT_NORMAL or S.FONT_SMALL)
    left:SetTextColor(1, 1, 1)
    right:SetTextColor(1, 1, 1)
    local top = l.kind == "head" and 6 or 0
    left:ClearAllPoints(); right:ClearAllPoints()
    left:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, y - top)
    right:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -8, y - top)
    right:SetText(l.value or "")
    right:SetShown(l.value ~= nil)
    local rw = l.value and math.min(inner * 0.5, right:GetStringWidth() or 0) or 0
    if l.value then right:SetWidth(rw + 1) end
    left:SetWidth(math.max(20, inner - (l.value and rw + 6 or 0)))
    left:SetText(l.text or "")
    left:Show()
    y = y - lineHeight(l)
  end
  for i = #lines + 1, #f.left do f.left[i]:Hide(); f.right[i]:Hide() end
  f.lineCount = #lines
end

-- The window's side with room for the panel, in screen pixels: its right unless only the left fits (a narrow
-- screen or a window pushed right; the panel is clamped to the screen, so a side without room would put it over
-- the window). With room on neither side, the roomier one.
local function dockSide(host, scale)
  local ok, side = pcall(function()
    local hs, us = host:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local l, r = host:GetLeft(), host:GetRight()
    local screen = UIParent:GetRight()
    if not (l and r and screen and hs and us) then return "right" end
    local need = PP.W * scale * us
    local roomR, roomL = screen * us - r * hs, l * hs
    if roomR >= need or roomR >= roomL then return "right" end
    return "left"
  end)
  return ok and side or "right"
end

-- Show or hide to match the profession window (its Recipes tab), the setting and the X.
function PP.Update()
  local PH = UI.ProfHelper
  local host = PH.Host()
  if not host then dismissed = false end
  if not (host and PH.PanelOn() and PH.OnRecipes() and not dismissed) then
    if panel then panel:Hide() end
    return
  end
  if not panel and not failed then
    local ok, res = pcall(build)
    if ok then panel = res else
      failed = true
      UI.LogOnce("profpanel", "could not build the profession panel: " .. tostring(res))
    end
  end
  if not panel then return end
  local scale = A.Settings.Scale(UI.Settings())
  panel:SetScale(scale)
  local okS, strata = pcall(host.GetFrameStrata, host)
  if okS and type(strata) == "string" then panel:SetFrameStrata(strata) end
  PP.side = dockSide(host, scale)
  panel:ClearAllPoints()
  if PP.side == "left" then
    panel:SetPoint("TOPRIGHT", host, "TOPLEFT", 0, 0)
    panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", 0, 0)
  else
    panel:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, 0)
    panel:SetPoint("BOTTOMLEFT", host, "BOTTOMRIGHT", 0, 0)
  end
  panel:Show()
  PP.Render()
end

function PP.Frame() return panel end
function PP.IsShown() return panel ~= nil and panel:IsShown() end
