-- Ledger helper in the game's own profession window (Blizzard_Professions, load on demand):
--  * an "Open in Ledger" button in the section header that opens our window on the output item;
--  * a small Ledger section under the recipe (see Ledger/CraftStats.lua for the numbers and tag rules).
-- Taint rules: only secure hooks on Blizzard methods and EventRegistry callbacks, our own frames
-- parented to theirs, no field written onto a Blizzard frame. Every Blizzard access is guarded: when
-- the client differs from retail the helper just does not show. Setting: settings.profHelper (default on).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local CS = A.CraftStats

local PH = {}
UI.ProfHelper = PH

PH.ROW_H = 14
PH.MAX_ROWS = 5

local installed = false
local state = { recipeID = nil, itemID = nil }
local section

function PH.Enabled() return UI.Settings().profHelper ~= false end

-- ## Blizzard reads (all guarded) ------------------------------------------------

local function professionsFrame()
  local f = rawget(_G, "ProfessionsFrame")
  return type(f) == "table" and f or nil
end

local function schematicForm(pf)
  local ok, form = pcall(function() return pf and pf.CraftingPage and pf.CraftingPage.SchematicForm end)
  return ok and type(form) == "table" and form or nil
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

-- { itemID, recipe } for a recipe id; both may be nil.
local function readRecipe(recipeID)
  if type(recipeID) ~= "number" or not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return nil end
  local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
  if not ok or type(schematic) ~= "table" then return nil end
  local itemID = type(schematic.outputItemID) == "number" and schematic.outputItemID or nil
  local okR, rec = pcall(A.Crafting.FromSchematic, schematic, nil, nil, basicType())
  if not itemID then return nil end
  if not (okR and rec) then rec = (A.DB.Get().recipes or {})[recipeID] end
  return itemID, rec
end

-- ## Window ------------------------------------------------------------------------

-- Open the ledger window on an item (Market view). Without an item just opens the window.
function UI.OpenItem(itemID)
  local win = UI.GetWindow()
  if not win then return end
  win:Show()
  if win.view and win.view.SetPage then
    if type(itemID) == "number" then win.view:SetPage("market", tostring(itemID)) else win.view:SetPage("market") end
  end
end

-- ## Section -------------------------------------------------------------------------

local function mastercraftLoaded()
  return A.Mastercraft and A.Mastercraft.Loaded and A.Mastercraft.Loaded() or false
end

-- Lines that can be switched in Settings: key, Settings label, default.
PH.LINES = {
  { "sales", "Sales", true }, { "last", "Last sold", true }, { "market", "Market value", true },
  { "listed", "Listed", true }, { "profit", "Real profit per craft", false }, { "tag", "Verdict tag", true },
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

local TITLE_W, ROW_H, HEAD_H = 76, 13, 18

-- Flat section, no box: icon + gold title + gold rule + tag + Open on top, then indented lines behind a thin
-- gold rule. Group names sit in the first column, each stat is "label value" beside it.
local function build(form)
  local f = CreateFrame("Frame", nil, form)
  f:SetFrameLevel((form:GetFrameLevel() or 1) + 5)
  f:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 8, 6)
  f:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -8, 6)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(14, 14)
  f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -1)
  f.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
  if f.icon.SetTexCoord then f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  f.title = S.Text(f, S.FONT_NORMAL, "LEFT", S.C.gold)
  f.title:SetPoint("LEFT", f.icon, "RIGHT", 4, 0)
  f.title:SetText("Ledger")
  f.open = S.Button(f, "Open", 42, 16, function() UI.OpenItem(state.itemID) end)
  f.open:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  f.tag = S.Text(f, S.FONT_SMALL, "RIGHT")
  f.tag:SetPoint("RIGHT", f.open, "LEFT", -6, 0)
  f.rule = f:CreateTexture(nil, "ARTWORK")
  f.rule:SetHeight(1)
  f.rule:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
  f.rule:SetPoint("RIGHT", f.tag, "LEFT", -6, 0)
  S.SetColor(f.rule, S.C.gold, 0.5)
  f.vrule = f:CreateTexture(nil, "ARTWORK")
  f.vrule:SetWidth(1)
  f.vrule:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -HEAD_H)
  f.vrule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 0)
  S.SetColor(f.vrule, S.C.gold, 0.35)
  f.rows = {}
  for i = 1, PH.MAX_ROWS do
    local y = -HEAD_H - 2 - (i - 1) * ROW_H
    local g = S.Text(f, S.FONT_LABEL, "LEFT", S.C.gold)
    g:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y)
    local l = S.Text(f, S.FONT_SMALL, "LEFT", S.C.muted)
    l:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + TITLE_W, y)
    local v = S.Text(f, S.FONT_SMALL, "LEFT")
    v:SetPoint("LEFT", l, "RIGHT", 6, 0)
    f.rows[i] = { g = g, l = l, v = v }
  end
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
  local st = CS.Compute(db, state.itemID, recipe, now, {
    priceOf = A.Crafting.PriceChain(A.Crafting.DefaultSources(db)),
    market = market, listed = okL and listed or nil })
  if not st then return hideSection() end
  section = section or build(form)
  local want = PH.Lines(UI.Settings())
  local lines = PH.Format(st, mastercraftLoaded(), want)
  if #lines == 0 and not want.tag then return hideSection() end
  section.tag:SetText(want.tag and S.Color(st.tag, TAG_COLOR[st.tagKey] or "text") or "")
  local lastGroup
  for i, row in ipairs(section.rows) do
    local line = lines[i]
    row.l:SetText(line and line[1] or "")
    row.v:SetText(line and line[2] or "")
    row.g:SetText(line and line[3] ~= lastGroup and line[3] or "")
    if line then lastGroup = line[3] end
  end
  section:SetHeight(HEAD_H + (#lines > 0 and (2 + #lines * ROW_H) or 0))
  section:Show()
end

-- Refresh everything for the current selection.
function PH.Refresh()
  local pf = professionsFrame()
  if not pf then return end
  update(schematicForm(pf))
end

local function onSelect(form, ...)
  local id = recipeIDFrom(form, ...)
  if id then
    state.recipeID = id
    state.itemID = readRecipe(id)
  end
  PH.Refresh()
end

-- ## Install ----------------------------------------------------------------------------

-- Idempotent. Returns true once hooked. Called on ADDON_LOADED of Blizzard_Professions and at
-- startup (the addon may already be loaded).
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
      function(_, ...) pcall(onSelect, form, ...) end, PH)
  end
  -- Window shown again (e.g. after reopening): refresh from whatever is selected.
  if pf.HookScript then pcall(pf.HookScript, pf, "OnShow", function() pcall(PH.Refresh) end) end
  pcall(PH.Refresh)
  return true
end

function PH.Reset() installed = false; section = nil; state = { recipeID = nil, itemID = nil } end

A.Events.Register("ADDON_LOADED", function(_, addon)
  if addon == "Blizzard_Professions" and UI.Settings then pcall(PH.Install) end
end)
A.OnReady(function() pcall(PH.Install) end)
