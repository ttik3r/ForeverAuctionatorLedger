-- Ledger helper in the game's own profession window (AHL-125). Three parts, all behind the crafts module and the
-- Settings > Profession window switches:
--  * the line (settings.profHelper): on the modern form's Track Recipe row, the item's sales, market value and a
--    verdict (Ledger/CraftStats.lua); click opens the item in the Market view. At its right end "Keep N" (the item's
--    target, Ledger/Targets.lua), "x1" / "x5" (reagents of more crafts onto "Ledger Targets", Ledger/CraftStock.lua)
--    and, in Goblinomics mode, "Level up" (UI/LevelUpPanel.lua).
--  * a profit tag on each recipe row of the game's list (settings.profRows), modern and classic windows: the profit of
--    one craft at the Crafts tab's prices (CraftStats.Profits, built once per data / price change; a row only reads it).
--  * the side panel beside the window (settings.profPanel, UI/ProfessionPanel.lua), fed by PH.Selected().
-- Taint rules: only hooksecurefunc, HookScript and EventRegistry / ScrollBox callbacks; our own frames, and our own
-- FontString on a list row, kept in a weak side table. No field is written onto a Blizzard frame or recipe table and
-- no Blizzard label is changed. Every Blizzard read is pcall-guarded: a client without a piece just shows less.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local CS = A.CraftStats
local readable = A.Util.Readable -- false for a Midnight secret value

local PH = {}
UI.ProfHelper = PH

PH.TAG_PAD = 6     -- the profit tag's gap to the row's right edge
PH.MIN_ROW_W = 150 -- no tag on a narrower row (it would sit over the recipe name)

local installed, hookedList, hookedClassic, hookedHosts = false, false, false, {}
local state = { recipeID = nil, itemID = nil }
local section
local tags = setmetatable({}, { __mode = "k" }) -- list row -> our profit FontString
local owner = {}                                 -- our callback owner for the ScrollBox / EventRegistry

local function on() return A.Modules.On("crafts") and UI.Settings().profHelper ~= false end
function PH.Enabled() return on() end
function PH.RowsOn() return on() and UI.Settings().profRows ~= false end
function PH.PanelOn() return on() and UI.Settings().profPanel ~= false end

-- ## Blizzard reads (all guarded) ------------------------------------------------

local function professionsFrame()
  local f = rawget(_G, "ProfessionsFrame")
  return type(f) == "table" and f or nil
end

local function classicFrame()
  local f = rawget(_G, "TradeSkillFrame")
  return type(f) == "table" and f or nil
end

local function shown(f)
  if not (f and type(f.IsShown) == "function") then return false end
  local ok, v = pcall(f.IsShown, f)
  return ok and v and true or false
end

-- The profession window on screen (modern first), or nil.
function PH.Host()
  local pf = professionsFrame()
  if shown(pf) then return pf end
  local tf = classicFrame()
  if shown(tf) then return tf end
end

local function schematicForm(pf)
  local ok, form = pcall(function() return pf and pf.CraftingPage and pf.CraftingPage.SchematicForm end)
  return ok and type(form) == "table" and form or nil
end

local function recipeScrollBox()
  local ok, sb = pcall(function()
    local pf = professionsFrame()
    return pf and pf.CraftingPage and pf.CraftingPage.RecipeList and pf.CraftingPage.RecipeList.ScrollBox
  end)
  return ok and type(sb) == "table" and sb or nil
end

-- recipeID from hook arguments (a recipeInfo table or an id), else from the form itself.
local function recipeIDFrom(form, ...)
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "table" and type(v.recipeID) == "number" then return v.recipeID end
    if type(v) == "number" and v > 0 then return v end
  end
  if form and type(form.GetRecipeInfo) == "function" then
    local ok, info = pcall(form.GetRecipeInfo, form)
    if ok and type(info) == "table" and type(info.recipeID) == "number" then return info.recipeID end
  end
end

local function basicType()
  return (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
end

-- itemID, recipe for a modern recipe id (the schematic, else the cached recipe); nil when unknown.
local function readRecipe(recipeID)
  if type(recipeID) ~= "number" then return nil end
  local TS = rawget(_G, "C_TradeSkillUI")
  local get = type(TS) == "table" and rawget(TS, "GetRecipeSchematic")
  if type(get) == "function" then
    local ok, schematic = pcall(get, recipeID, false)
    if ok and type(schematic) == "table" and type(schematic.outputItemID) == "number" then
      local okR, rec = pcall(A.Crafting.FromSchematic, schematic, nil, nil, basicType())
      if not (okR and rec) then rec = (A.DB.Get().recipes or {})[recipeID] end
      return schematic.outputItemID, rec
    end
  end
  local rec = CS.Recipe(A.DB.Get(), recipeID)
  if rec and type(rec.o) == "number" then return rec.o, rec end
end
PH.ReadRecipe = readRecipe

-- recipeID of a modern list row's element data (a tree node whose data holds recipeInfo; a plain table too).
-- nil for a header (categoryInfo) or anything else.
function PH.RowRecipeID(elementData)
  local ok, id = pcall(function()
    local d = elementData
    if type(d) == "table" and type(d.GetData) == "function" then d = d:GetData() end
    local info = type(d) == "table" and d.recipeInfo
    return type(info) == "table" and info.recipeID or nil
  end)
  return ok and type(id) == "number" and readable(id) and id or nil
end

-- ## Profit tags on the recipe rows ------------------------------------------------

local COLOUR = { green = "|cff40ff40", red = "|cffff4040", muted = "|cff9d9d9d" } -- fixed: Blizzard's window, not our skin

-- CraftStats.Profits, looked up at most once per frame (GetTime) or after PH.Invalidate.
local cache = {}
local function profits()
  local t = type(GetTime) == "function" and GetTime() or nil
  if cache.R ~= nil and t ~= nil and cache.t == t then return cache.R or nil end
  local ok, R = pcall(CS.Profits, A.DB.Get(), time())
  cache.t, cache.R = t, ok and R or false
  return cache.R or nil
end
PH.Profits = profits
function PH.Invalidate() cache.t, cache.R = nil, nil end

-- Tag text for a recipe: "+12g" in green, "-3s" in red, "-" muted when unpriced; nil for a recipe we do not cache.
function PH.TagText(recipeID, R)
  R = R or profits()
  local p = R and recipeID ~= nil and R.byID[recipeID]
  if p == nil then return nil end
  local text, colour = CS.ProfitTag(p or nil)
  return COLOUR[colour] .. text .. "|r"
end

-- Show (or hide) our tag on one row. recipeID nil: a header or unknown line, the tag hides.
local function tagRow(row, recipeID, R)
  local fs = tags[row]
  local text = recipeID ~= nil and PH.RowsOn() and PH.TagText(recipeID, R) or nil
  if text and type(row.GetWidth) == "function" then
    local ok, w = pcall(row.GetWidth, row)
    if ok and type(w) == "number" and w > 0 and w < PH.MIN_ROW_W then text = nil end
  end
  if not fs then
    if not text or type(row.CreateFontString) ~= "function" then return end
    fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("RIGHT", row, "RIGHT", -PH.TAG_PAD, 0)
    fs:SetJustifyH("RIGHT")
    tags[row] = fs
  end
  if text then fs:SetText(text); fs:Show() else fs:Hide() end
end
PH.TagOf = function(row) return tags[row] end

-- A ScrollBox callback: (frame, elementData), or (owner, frame, elementData) when called through an owner.
local function onModernRow(...)
  local row, data
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v ~= owner and type(v) == "table" and type(v.CreateFontString) == "function" then
      row, data = v, (select(i + 1, ...))
      break
    end
  end
  if not row then return end
  if data == nil and type(row.GetElementData) == "function" then
    local ok, d = pcall(row.GetElementData, row)
    if ok then data = d end
  end
  tagRow(row, PH.RowRecipeID(data))
end

local function eachModernRow(fn)
  local sb = recipeScrollBox()
  if not sb then return end
  if type(sb.ForEachFrame) == "function" then
    pcall(sb.ForEachFrame, sb, fn)
  elseif type(sb.GetFrames) == "function" then
    local ok, frames = pcall(sb.GetFrames, sb)
    if ok and type(frames) == "table" then for _, f in ipairs(frames) do fn(f) end end
  end
end

-- Classic: index of the trade skill on visible button i (the list's scroll offset + i).
local function classicOffset()
  local sf, get = rawget(_G, "TradeSkillListScrollFrame"), rawget(_G, "FauxScrollFrame_GetOffset")
  if sf and type(get) == "function" then
    local ok, o = pcall(get, sf)
    if ok and type(o) == "number" then return o end
  end
  return 0
end

-- Recipe key of classic trade skill line `index` (nil for a header or an uncached recipe).
local function classicRecipeID(R, index)
  local info = rawget(_G, "GetTradeSkillInfo")
  if type(info) ~= "function" or type(index) ~= "number" then return nil end
  local ok, name, kind = pcall(info, index)
  if not ok or not readable(name) or type(name) ~= "string" or kind == "header" or kind == "subheader" then return nil end
  local link
  local getLink = rawget(_G, "GetTradeSkillRecipeLink")
  if type(getLink) == "function" then
    local okL, l = pcall(getLink, index)
    if okL and readable(l) and type(l) == "string" then link = l end
  end
  return CS.ClassicRecipeID(R, link, name)
end
PH.ClassicRecipeID = classicRecipeID

-- Tag every shown classic row (after TradeSkillFrame_Update).
function PH.TagClassic()
  local n = tonumber(rawget(_G, "TRADE_SKILLS_DISPLAYED")) or 8
  local R = PH.RowsOn() and profits() or nil
  local off = classicOffset()
  for i = 1, n do
    local b = rawget(_G, "TradeSkillSkill" .. i)
    if type(b) == "table" then tagRow(b, R and shown(b) and classicRecipeID(R, off + i) or nil, R) end
  end
end

-- Tag again every row on screen (prices or records moved, a setting changed).
function PH.RetagAll()
  PH.Invalidate()
  eachModernRow(function(...) pcall(onModernRow, ...) end)
  if hookedClassic then pcall(PH.TagClassic) end
end

-- ## The line ------------------------------------------------------------------------

local function mastercraftLoaded()
  return A.Mastercraft and A.Mastercraft.Loaded and A.Mastercraft.Loaded() or false
end

-- Lines that can be switched in Settings: key, Settings label, default.
PH.LINES = {
  { "sales", "Sales", true }, { "last", "Last sold", true }, { "market", "Market value", true },
  { "listed", "Listed", true }, { "profit", "Real profit per craft", false }, { "tag", "Verdict tag", true },
  { "crafts", "Crafts made, sold and profit per hour", true },
}

-- Effective per-line switches: settings.profLines over the defaults.
function PH.Lines(settings)
  local set = type(settings) == "table" and type(settings.profLines) == "table" and settings.profLines or {}
  local out = {}
  for _, d in ipairs(PH.LINES) do
    if type(set[d[1]]) == "boolean" then out[d[1]] = set[d[1]] else out[d[1]] = d[3] end
  end
  return out
end

local ROW_H = 18

-- Where the line goes: the bottom row of the form, left of the "Track Recipe" checkbox, a strip no
-- addon we know of draws into (Mastercraft's section sits above that row and can fill everything up to
-- the reagents). Without the checkbox: the same row, leaving the usual room for it on the right.
local function rectIn(frame, form)
  local ok, l, b, w, h = pcall(frame.GetRect, frame)
  if not (ok and l and b and w and h) then return end
  local okS, s = pcall(frame.GetEffectiveScale, frame)
  local okF, fs = pcall(form.GetEffectiveScale, form)
  local k = (okS and okF and s and fs and fs > 0) and s / fs or 1
  return l * k, b * k, w * k, h * k
end

-- Returns y (bottom offset from the form's bottom edge) and right (offset from the form's left edge).
function PH.Spot(form)
  local fl, fb, fw = rectIn(form, form)
  local track = form.TrackRecipeCheckbox or form.TrackRecipeCheckBox
  local tl, tb, _, th
  if track then tl, tb, _, th = rectIn(track, form) end
  if fl and tl and tl > fl then
    return tb - fb + (th - ROW_H) / 2, tl - fl - 8
  end
  return 8, (fw or 400) - 130
end

local function place(f, form)
  local y, right = PH.Spot(form)
  f:ClearAllPoints()
  f:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 8, y)
  f:SetPoint("BOTTOMRIGHT", form, "BOTTOMLEFT", right, y)
end

-- ## Keep and x1 / x5 (Ledger/Targets.lua, Ledger/CraftStock.lua) ---------------------------------------------

-- The selected recipe's key, cached into db.recipes when the scan has not stored it yet.
local function stockRecipe()
  local db, id = A.DB.Get(), state.recipeID
  if id and not (db.recipes or {})[id] then
    local _, rec = readRecipe(id)
    if rec then A.Crafting.Add(db, id, rec) end
  end
  return id
end

-- Set (n) or clear (nil) the keep target of the selected item.
function PH.SetKeep(n)
  if not state.itemID then return end
  A.Targets.SetKeep(A.DB.Get(), state.itemID, n, { recipe = stockRecipe() })
  A.Targets.Refresh(true)
  PH.Refresh()
end

-- The selected item's CraftStock row, or nil when it has no keep or extra crafts.
local function stockRow()
  if not state.itemID then return nil end
  for _, r in ipairs(A.CraftStock.Compute(A.DB.Get(), time()).rows) do if r.itemID == state.itemID then return r end end
end

-- Reagents of n more crafts onto "Ledger Targets" (on top of the target), pushed now. Nothing is stored without a
-- cached recipe (the item would sit on the list as "no recipe cached"); the message follows the item's row.
function PH.AddCrafts(n)
  local id = state.itemID
  if not id then return end
  local STK, T, db = A.CraftStock, A.Targets, A.DB.Get()
  local name = A.Market.NameOf(id) or ("item " .. id)
  local key = STK.Recipe(db, id, stockRecipe())
  if key == nil then
    A.Print("no recipe cached for " .. name .. ": nothing added to \"" .. T.LIST_NAME .. "\"")
    return PH.Refresh()
  end
  STK.AddCrafts(db, id, n, key, time())
  local items, err, _, skipped = T.Refresh(true)
  local r = stockRow()
  if not items then
    A.Print("shopping list not updated: " .. tostring(err))
  elseif r and r.onList then
    A.Print(string.format("\"%s\": reagents for %d more craft%s added, %d items to buy%s", T.LIST_NAME, n, n == 1 and "" or "s",
      items, (skipped or 0) > 0 and string.format(" (%d names still loading)", skipped) or ""))
  else
    A.Print(string.format("\"%s\": %d more craft%s of %s, nothing to buy (%s)", T.LIST_NAME, n, n == 1 and "" or "s",
      name, r and STK.Status(r) or "no"))
  end
  PH.Refresh()
end

function PH.KeepMenu(btn)
  local id = state.itemID
  if not id then return end
  UI.OpenMenu(btn, function(_, root)
    local cur = A.Targets.Keep(A.DB.Get(), id, time())
    local listed = false
    for _, n in ipairs(A.CraftStock.KEEP_CHOICES) do
      if n == cur then listed = true end
      root:CreateRadio(tostring(n), function() return cur == n end, function() PH.SetKeep(n) end)
    end
    if cur and not listed then root:CreateRadio(tostring(cur), function() return true end, function() end) end
    if cur then root:CreateButton("Clear target", function() PH.SetKeep(nil) end) end
  end)
end

local function stockTip(self)
  if not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Targets")
  local r = stockRow()
  if r then
    local function line(l, v) GameTooltip:AddDoubleLine(l, v, 0.75, 0.75, 0.75, 1, 1, 1) end
    line("Keep", r.keep and tostring(r.keep) or "-")
    line("Stock (bags, bank, alts, AH)", tostring(r.stock))
    line("Missing", tostring(r.missing))
    line("Profit per craft", r.profit and (S.Signed(r.profit) .. (r.source == "realised" and " (realised)" or "")) or "unknown")
    if (r.extra or 0) > 0 then line("Extra crafts asked for", tostring(r.extra)) end
    line("On the list", A.CraftStock.Status(r))
  end
  GameTooltip:AddLine(self.tipText or "", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function stockButtons(f)
  local LIST = A.Targets.LIST_NAME
  f.ctl = CreateFrame("Frame", nil, f)
  f.ctl:SetHeight(ROW_H)
  f.ctl:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  f.keep = S.Button(f.ctl, "Keep", 60, ROW_H, function(b) PH.KeepMenu(b) end)
  f.x5 = S.Button(f.ctl, "x5", 26, ROW_H, function() PH.AddCrafts(5) end)
  f.x1 = S.Button(f.ctl, "x1", 26, ROW_H, function() PH.AddCrafts(1) end)
  f.x5:SetPoint("RIGHT", f.ctl, "RIGHT", 0, 0)
  f.x1:SetPoint("RIGHT", f.x5, "LEFT", -2, 0)
  f.keep:SetPoint("RIGHT", f.x1, "LEFT", -4, 0)
  f.lvl = S.Button(f.ctl, "Level up", 56, ROW_H, function() UI.LevelUp.Toggle() end)
  f.lvl:SetPoint("RIGHT", f.keep, "LEFT", -4, 0)
  f.ctl:SetWidth(56 + 4 + 60 + 4 + 26 + 2 + 26)
  f.lvl:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Level up")
    GameTooltip:AddLine("Plan this profession to a target skill: the cheapest recipe per skill point at your own costs, with the resale value of what you craft, and one click to put the reagents on \""
      .. A.LevelUp.LIST_NAME .. "\".", 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
  end)
  f.lvl:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f.keep.tipText = "Keep this many on hand (bags, bank, alts and the AH). The missing crafts' reagents go on the Auctionator list \"" .. LIST .. "\" while the craft still makes a profit."
  f.x1.tipText = "Shopping list x1: the reagents for 1 more craft go on \"" .. LIST .. "\", on top of the target."
  f.x5.tipText = "Shopping list x5: the reagents for 5 more crafts go on \"" .. LIST .. "\", on top of the target."
  for _, b in ipairs({ f.keep, f.x1, f.x5 }) do
    b:SetScript("OnEnter", stockTip)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
end

-- One compact line, no box: icon, gold "Ledger", a short summary of the chosen stats and the verdict tag,
-- on the Track Recipe row (PH.Spot). Click opens the item in the Ledger; hover shows every line.
local function build(form)
  local f = CreateFrame("Button", nil, form)
  f:SetFrameLevel((form:GetFrameLevel() or 1) + 5)
  f:SetHeight(ROW_H)
  place(f, form)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(14, 14)
  f.icon:SetPoint("LEFT", f, "LEFT", 0, 0)
  f.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
  if f.icon.SetTexCoord then f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  f.title = S.Text(f, S.FONT_NORMAL, "LEFT", S.C.gold)
  f.title:SetPoint("LEFT", f.icon, "RIGHT", 4, 0)
  f.title:SetText("Ledger")
  f:SetScript("OnClick", function() if state.itemID then UI.OpenItem(state.itemID) end end)
  f:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  f:GetHighlightTexture():SetVertexColor(1, 0.82, 0, 0.08)
  f.tag = S.Text(f, S.FONT_SMALL, "RIGHT")
  stockButtons(f)
  f.tag:SetPoint("RIGHT", f.ctl, "LEFT", -8, 0)
  f.summary = S.Text(f, S.FONT_SMALL, "LEFT")
  f.summary:SetPoint("LEFT", f.title, "RIGHT", 8, 0)
  f.summary:SetPoint("RIGHT", f.tag, "LEFT", -8, 0)
  if f.summary.SetWordWrap then f.summary:SetWordWrap(false) end
  f.rule = f:CreateTexture(nil, "ARTWORK") -- thin gold rule under the line, like the window's own headers
  f.rule:SetHeight(1)
  f.rule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, -2)
  f.rule:SetPoint("BOTTOMRIGHT", f.tag, "BOTTOMLEFT", -8, -4)
  S.SetColor(f.rule, S.C.gold, 0.35)
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self)
    if not (GameTooltip and self.lines) then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Ledger", 0.4, 0.8, 1)
    for _, l in ipairs(self.lines) do GameTooltip:AddDoubleLine(l[1], l[2], 0.75, 0.75, 0.75, 1, 1, 1) end
    if self.tagText and self.tagText ~= "" then GameTooltip:AddLine(self.tagText) end
    GameTooltip:AddLine("Click to open this item in the Ledger's Market view", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f:Hide()
  return f
end

local TAG_COLOR = { good = "green", loss = "red", slow = "orange", none = "muted", unknown = "text" }
local ROW_LINE = { sold = "sales", last = "last", profit = "profit", market = "market", listed = "listed" }
local ROW_GROUP = { sold = "YOUR SALES", last = "YOUR SALES", profit = "YOUR SALES", market = "MARKET", listed = "MARKET" }

-- { label, value, group } for the stat lines (pure formatting; testable). `lines` = PH.Lines() result.
function PH.Format(st, hasMC, lines)
  lines = lines or PH.Lines(UI.Settings and UI.Settings())
  local out = {}
  for _, key in ipairs(CS.Rows(st)) do
    local text
    if key == "sold" then
      local rate = st.rate and (" (" .. math.floor(st.rate * 100 + 0.5) .. "% sell rate)") or ""
      text = { "Sold 7 days", tostring(st.sold7) .. rate }
    elseif key == "last" then
      text = { "Last sold", A.Util.Ago(time() - st.lastSoldT) .. (st.lastSoldUnit and (" at " .. S.Money(st.lastSoldUnit)) or "") }
    elseif key == "profit" then
      local mats = CS.ShowMats(st, hasMC) and ("  (mats " .. S.Money(st.matCost) .. ")") or ""
      text = { "Real profit", S.Signed(st.profit) .. mats }
    elseif key == "market" then
      text = { "Market value", S.Money(st.market) }
    elseif key == "listed" then
      text = { "Listed", tostring(st.listed) }
    end
    if text and lines[ROW_LINE[key]] then out[#out + 1] = { text[1], text[2], ROW_GROUP[key] } end
  end
  return out
end

local function hideSection() if section then section:Hide() end end

local function update(form)
  if not (PH.Enabled() and form and state.itemID) then return hideSection() end
  local db = A.DB.Get()
  local now = time()
  local _, recipe = readRecipe(state.recipeID)
  local okM, market = pcall(A.Market.FairPrice, state.itemID, now)
  if not okM then market = nil end
  local okL, listed = pcall(function() return A.Query.ListedQty(db, now).byID[state.itemID] end)
  local priceOf = A.Crafting.Chains(db)
  local st = CS.Compute(db, state.itemID, recipe, now, { priceOf = priceOf, market = market, listed = okL and listed or nil })
  if not st then return hideSection() end
  section = section or build(form)
  local want = PH.Lines(UI.Settings())
  local lines = PH.Format(st, mastercraftLoaded(), want)
  if #lines == 0 and not want.tag and not want.crafts then return hideSection() end
  local tagText = want.tag and S.Color(st.tag, TAG_COLOR[st.tagKey] or "text") or ""
  section.tag:SetText(tagText)
  local parts = {}
  local SHORT = { ["Sold 7 days"] = "Sold 7d", ["Last sold"] = "Last", ["Market value"] = "Market", ["Real profit"] = "Profit" }
  for _, line in ipairs(lines) do
    local v = line[2]:gsub("%% sell rate%)", "%%)")
    parts[#parts + 1] = S.Color(SHORT[line[1]] or line[1], "muted") .. " " .. v
  end
  -- Craft loop: "Made 40 · sold 31 · 12g/h" for this item (all time), when you have crafted it.
  if want.crafts then
    local loop = A.CraftStock.Loop(db, now)
    local it = loop and loop.byID[state.itemID]
    local hint = it and A.CraftLoop.Hint(it)
    if hint then
      parts[#parts + 1] = S.Color(hint, "text")
      lines[#lines + 1] = { "Crafted", hint }
    end
  end
  section.summary:SetText(table.concat(parts, S.Color("  ·  ", "muted")))
  section.lines, section.tagText = lines, tagText
  local keep = A.Targets.Keep(db, state.itemID, now)
  section.lvl:SetShown(A.Mode.Pro()) -- Level up is Goblinomics only
  section.keep:SetText(keep and ("Keep " .. keep) or "Keep")
  section.keep:SetSelected(keep ~= nil)
  place(section, form)
  section:Show()
end

-- The selected recipe: recipeID, itemID (either may be nil).
function PH.Selected() return state.recipeID, state.itemID end

local function panelUpdate() if UI.ProfPanel then pcall(UI.ProfPanel.Update) end end

-- Whether the window shows its recipes: the modern window's Recipes tab (not Specializations or Crafting Orders);
-- the classic window always.
function PH.OnRecipes()
  local host = PH.Host()
  if not host then return false end
  if host ~= professionsFrame() then return true end
  local ok, page = pcall(function() return host.CraftingPage end)
  if not (ok and type(page) == "table") then return true end
  return shown(page)
end

-- Classic: the selected trade skill line (TradeSkillFrame_SetSelection, or the client's selection index).
local function classicSelection(index)
  if type(index) ~= "number" then
    local get = rawget(_G, "GetTradeSkillSelectionIndex")
    if type(get) ~= "function" then return end
    local ok, i = pcall(get)
    index = ok and i or nil
  end
  local R = profits()
  local id = R and classicRecipeID(R, index)
  local rec = id ~= nil and R.recs[id]
  state.recipeID = id
  state.itemID = type(rec) == "table" and rec.o or nil
end

-- The window's current selection, read once when we hold none (after the helper is switched back on).
local function readSelection(form)
  local host = PH.Host()
  if not host then return end
  if host == professionsFrame() then
    local id = form and recipeIDFrom(form)
    if id then state.recipeID, state.itemID = id, readRecipe(id) end
  elseif hookedClassic then
    classicSelection()
  end
end

-- Refresh everything for the current selection. Off: forget it, so turning the helper on reads it again.
function PH.Refresh()
  local pf = professionsFrame()
  local form = pf and schematicForm(pf)
  if not PH.Enabled() then
    state.recipeID, state.itemID, state.selT = nil, nil, nil
    hideSection()
    panelUpdate()
    return
  end
  if state.recipeID == nil then readSelection(form) end
  if form then update(form) end
  panelUpdate()
end

-- One selection fires the list's OnRecipeSelected, Init and SetRecipeInfo: refresh once per recipe and frame.
local function onSelect(form, ...)
  if not PH.Enabled() then return end
  local id = recipeIDFrom(form, ...)
  local t = type(GetTime) == "function" and GetTime() or nil
  if id and id == state.recipeID and t ~= nil and t == state.selT then return end
  state.selT = t
  if id then
    state.recipeID = id
    state.itemID = readRecipe(id)
  end
  PH.Refresh()
end

local function onClassicSelect(index)
  if not PH.Enabled() then return end
  classicSelection(index)
  panelUpdate()
end

-- ## Install ----------------------------------------------------------------------------

-- The line on the modern form. Idempotent; returns true once hooked, false without the form.
function PH.Install()
  if installed then return true end
  local pf = professionsFrame()
  if not pf then return false end
  local form = schematicForm(pf)
  if not form then return false end
  installed = true
  -- Primary: the schematic form is (re)initialised for every selected recipe.
  for _, method in ipairs({ "Init", "SetRecipeInfo" }) do
    if type(form[method]) == "function" then
      pcall(hooksecurefunc, form, method, function(self, ...) pcall(onSelect, self, ...) end)
    end
  end
  -- Also the list's selection event, when this client has it.
  if EventRegistry and EventRegistry.RegisterCallback then
    pcall(EventRegistry.RegisterCallback, EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected",
      function(_, ...) pcall(onSelect, form, ...) end, owner)
  end
  pcall(PH.Refresh)
  return true
end

-- The modern recipe list: a callback on every row the ScrollBox lays out (recycled rows included).
function PH.HookList()
  if hookedList then return true end
  local sb = recipeScrollBox()
  if not sb then return false end
  local cb = function(...) pcall(onModernRow, ...) end
  local SU = rawget(_G, "ScrollUtil")
  local ok = false
  if type(SU) == "table" and type(SU.AddInitializedFrameCallback) == "function" then
    ok = pcall(SU.AddInitializedFrameCallback, sb, cb, owner, true)
  end
  if not ok and type(sb.RegisterCallback) == "function" then ok = pcall(sb.RegisterCallback, sb, "OnInitializedFrame", cb, owner) end
  if not ok and type(SU) == "table" and type(SU.AddAcquiredFrameCallback) == "function" then
    ok = pcall(SU.AddAcquiredFrameCallback, sb, cb, owner, true)
  end
  hookedList = ok and true or false
  if hookedList then PH.RetagAll() end
  return hookedList
end

-- The classic window: tag after each list update, follow the selection.
function PH.HookClassic()
  if hookedClassic then return true end
  if type(rawget(_G, "TradeSkillFrame_Update")) ~= "function" then return false end
  hookedClassic = pcall(hooksecurefunc, "TradeSkillFrame_Update", function() pcall(PH.TagClassic) end) and true or false
  if hookedClassic and type(rawget(_G, "TradeSkillFrame_SetSelection")) == "function" then
    pcall(hooksecurefunc, "TradeSkillFrame_SetSelection", function(index) pcall(onClassicSelect, index) end)
  end
  return hookedClassic
end

-- Show / hide with the window: OnShow and OnHide of each window we find, hooked once; on the modern window also
-- its Recipes tab page, so the side panel leaves with the tab.
local function hookHost(f, classic)
  if not f or hookedHosts[f] or type(f.HookScript) ~= "function" then return end
  hookedHosts[f] = true
  pcall(f.HookScript, f, "OnShow", function()
    if classic then pcall(onClassicSelect) end
    pcall(PH.RetagAll); pcall(PH.Refresh)
  end)
  pcall(f.HookScript, f, "OnHide", function() panelUpdate() end)
  if classic then return end
  local ok, page = pcall(function() return f.CraftingPage end)
  if ok and type(page) == "table" and not hookedHosts[page] and type(page.HookScript) == "function" then
    hookedHosts[page] = true
    pcall(page.HookScript, page, "OnShow", function() panelUpdate() end)
    pcall(page.HookScript, page, "OnHide", function() panelUpdate() end)
  end
end

-- Every part that this client has; safe to call again. Nothing hooks while the helper or the crafts module is off.
function PH.InstallAll()
  if not (A.DB.ready and PH.Enabled()) then return end
  pcall(PH.Install)
  pcall(PH.HookList)
  pcall(PH.HookClassic)
  hookHost(professionsFrame(), false)
  hookHost(classicFrame(), true)
end

function PH.Reset()
  installed, hookedList, hookedClassic, hookedHosts = false, false, false, {}
  section = nil
  state = { recipeID = nil, itemID = nil }
  PH.Invalidate()
end

-- ## Probe (/fal craft probe) -------------------------------------------------------------------------------------

-- Keys and value types of a table, sorted, at most 10 (functions and frames' userdata left out).
local function shape(v)
  if type(v) ~= "table" then return type(v) end
  local keys = {}
  for k, x in pairs(v) do
    if type(k) == "string" and type(x) ~= "function" and type(x) ~= "userdata" then keys[#keys + 1] = k .. "=" .. type(x) end
  end
  table.sort(keys)
  local more = #keys > 10 and (" +" .. (#keys - 10)) or ""
  for i = #keys, 11, -1 do keys[i] = nil end
  return "{" .. table.concat(keys, " ") .. more .. "}"
end

-- Lines on what this client's profession window offers the helper.
function PH.Probe()
  local out = {}
  local function has(name, v) out[#out + 1] = name .. ": " .. (v ~= nil and type(v) or "missing") end
  local pf = professionsFrame()
  has("ProfessionsFrame", pf)
  has("ProfessionsFrame.CraftingPage.SchematicForm", schematicForm(pf))
  has("ProfessionsFrame.CraftingPage.RecipeList.ScrollBox", recipeScrollBox())
  local SU = rawget(_G, "ScrollUtil")
  has("ScrollUtil.AddInitializedFrameCallback", type(SU) == "table" and rawget(SU, "AddInitializedFrameCallback") or nil)
  for _, name in ipairs({ "TradeSkillFrame", "TradeSkillFrame_Update", "TradeSkillFrame_SetSelection", "TradeSkillSkill1",
    "TradeSkillListScrollFrame", "FauxScrollFrame_GetOffset", "GetTradeSkillInfo", "GetTradeSkillRecipeLink",
    "GetTradeSkillSelectionIndex", "TRADE_SKILLS_DISPLAYED" }) do
    has(name, rawget(_G, name))
  end
  -- The list starts with a category header: report the first header and the first recipe row separately.
  local header, recipe
  eachModernRow(function(...)
    if recipe then return end
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if type(v) == "table" and type(v.CreateFontString) == "function" then
        local e = select(i + 1, ...)
        if e == nil and type(v.GetElementData) == "function" then
          local ok, got = pcall(v.GetElementData, v)
          if ok then e = got end
        end
        local node = type(e) == "table" and type(e.GetData) == "function"
        local ok, d = pcall(function() return node and e:GetData() or e end)
        d = ok and d or nil
        local entry = { node = node, d = d }
        if type(d) == "table" and type(d.recipeInfo) == "table" then recipe = entry
        elseif d ~= nil and not header then header = entry end
        break
      end
    end
  end)
  local function row(label, e)
    out[#out + 1] = label .. (e.node and " (node:GetData())" or "") .. ": " .. shape(e.d)
  end
  if header then row("header row data", header) end
  if recipe then
    row("recipe row data", recipe)
    out[#out + 1] = "recipeInfo.recipeID: " .. type(recipe.d.recipeInfo.recipeID)
  elseif header then
    out[#out + 1] = "recipe row data: none on screen (expand a category)"
  else
    out[#out + 1] = "row data: no rows on screen (open the window first)"
  end
  out[#out + 1] = string.format("hooked: line %s, rows %s, classic %s", tostring(installed), tostring(hookedList), tostring(hookedClassic))
  return out
end

-- ## Events ------------------------------------------------------------------------------

A.Events.Register("ADDON_LOADED", function(_, addon)
  if addon == "Blizzard_Professions" or addon == "Blizzard_TradeSkillUI" then pcall(PH.InstallAll) end
end)
A.Events.Register("TRADE_SKILL_SHOW", function()
  pcall(PH.InstallAll)
  if hookedClassic then pcall(onClassicSelect) end
  pcall(PH.RetagAll); pcall(PH.Refresh)
end)
A.Events.Register("TRADE_SKILL_LIST_UPDATE", function() if PH.Host() then pcall(PH.RetagAll) end end)
A.Events.Register("TRADE_SKILL_CLOSE", function() panelUpdate() end)
A.OnReady(function() pcall(PH.InstallAll) end)
A.Mode.Subscribe(function() if section then section.lvl:SetShown(A.Mode.Pro()) end end)
A.Modules.Subscribe(function() pcall(PH.InstallAll); pcall(PH.RetagAll); pcall(PH.Refresh) end)
-- Records change often while the window is open (loot, mail, crafts): rebuild the profits at most twice a second.
-- Prices need no call here: CraftStats.ProfitKey holds Auctionator's stamp, so the next read (a scroll, a list update,
-- a selection) rebuilds with them.
local dataPending = false
local function afterData()
  dataPending = false
  if A.DB.ready and PH.Host() then pcall(PH.RetagAll); pcall(PH.Refresh) end
end
A.Data.Subscribe(function()
  if dataPending or not (A.DB.ready and PH.Host()) then return end
  if C_Timer and C_Timer.After then dataPending = true; C_Timer.After(0.5, afterData) else afterData() end
end)
