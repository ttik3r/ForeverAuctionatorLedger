-- Ledger helper in the game's own profession window (Blizzard_Professions, load on demand):
--  * a "Ledger" button in the title bar that opens our window on the selected recipe's output item;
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
local button, section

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

local function build(form)
  local f = S.Panel(form, { role = "side" })
  f:SetFrameLevel((form:GetFrameLevel() or 1) + 5)
  f:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 8, 6)
  f:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -8, 6)
  f.head = S.Label(f, "Ledger")
  f.head:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -6)
  f.tag = S.Text(f, S.FONT_SMALL, "RIGHT")
  f.tag:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -5)
  f.rows = {}
  for i = 1, PH.MAX_ROWS do
    local l = S.Text(f, S.FONT_SMALL, "LEFT", S.C.muted)
    l:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -6 - 4 - i * PH.ROW_H)
    local v = S.Text(f, S.FONT_SMALL, "RIGHT")
    v:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -6 - 4 - i * PH.ROW_H)
    f.rows[i] = { l = l, v = v }
  end
  f:Hide()
  return f
end

local TAG_COLOR = { good = "green", loss = "red", slow = "orange", none = "muted", unknown = "text" }

-- { label, value } texts for the stats lines (pure formatting; testable).
function PH.Format(st, hasMC)
  local out = {}
  for _, key in ipairs(CS.Rows(st)) do
    if key == "sold" then
      local rate = st.rate and (" (" .. math.floor(st.rate * 100 + 0.5) .. "% sell rate)") or ""
      out[#out + 1] = { "Sold, 7 days", tostring(st.sold7) .. rate }
    elseif key == "last" then
      out[#out + 1] = { "Last sold", A.Util.Ago(time() - st.lastSoldT) .. (st.lastSoldUnit and (" at " .. S.Money(st.lastSoldUnit)) or "") }
    elseif key == "profit" then
      local mats = CS.ShowMats(st, hasMC) and ("  (mats " .. S.Money(st.matCost) .. ")") or ""
      out[#out + 1] = { "Real profit / craft", S.Signed(st.profit) .. mats }
    elseif key == "market" then
      out[#out + 1] = { "Market value", S.Money(st.market) }
    elseif key == "listed" then
      out[#out + 1] = { "You have listed", tostring(st.listed) }
    end
  end
  return out
end

local function hideSection() if section then section:Hide() end end

local function update(form)
  if not (PH.Enabled() and form and state.itemID) then return hideSection() end
  local db = A.DB.Get()
  local now = time()
  local _, recipe = readRecipe(state.recipeID)
  local H = A.History
  local market = H and (H.Current(state.itemID) or H.PriceByKey(tostring(state.itemID))) or nil
  local okL, listed = pcall(function() return A.Query.ListedQty(db, now).byID[state.itemID] end)
  local st = CS.Compute(db, state.itemID, recipe, now, {
    priceOf = A.Crafting.PriceChain(A.Crafting.DefaultSources(db)),
    market = market, listed = okL and listed or nil })
  if not st then return hideSection() end
  section = section or build(form)
  local lines = PH.Format(st, mastercraftLoaded())
  section.tag:SetText(S.Color(st.tag, TAG_COLOR[st.tagKey] or "text"))
  for i, row in ipairs(section.rows) do
    local line = lines[i]
    row.l:SetText(line and line[1] or "")
    row.v:SetText(line and line[2] or "")
  end
  section:SetHeight(6 + 4 + (#lines + 1) * PH.ROW_H + 4)
  section:Show()
end

-- ## Title bar button -----------------------------------------------------------------

-- A Mastercraft frame directly under the profession window (by name), if it has one showing.
local function mastercraftButton(pf)
  local ok, found = pcall(function()
    for _, child in ipairs({ pf:GetChildren() }) do
      local name = child.GetName and child:GetName()
      if type(name) == "string" and name:lower():find("mastercraft", 1, true) and child:IsShown() then return child end
    end
  end)
  return ok and found or nil
end

local function placeButton(pf)
  if not button then return end
  button:ClearAllPoints()
  local mc = mastercraftButton(pf)
  local anchor = mc or pf.MaximizeMinimize or pf.CloseButton
  if mc then
    button:SetPoint("RIGHT", mc, "LEFT", -4, 0)
  elseif anchor then
    button:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
  else
    button:SetPoint("TOPRIGHT", pf, "TOPRIGHT", -64, -4)
  end
end

local function buildButton(pf)
  local b = S.Button(pf, "Ledger", 54, 20, function()
    UI.OpenItem(state.itemID)
  end)
  b:SetFrameLevel((pf:GetFrameLevel() or 1) + 10)
  if b.SetPoint then b:SetPoint("TOPRIGHT", pf, "TOPRIGHT", -64, -4) end
  return b
end

-- Refresh everything for the current selection.
function PH.Refresh()
  local pf = professionsFrame()
  if not pf then return end
  if button then
    button:SetShown(PH.Enabled())
    placeButton(pf)
  end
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
  button = buildButton(pf)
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

function PH.Reset() installed = false; button = nil; section = nil; state = { recipeID = nil, itemID = nil } end

A.Events.Register("ADDON_LOADED", function(_, addon)
  if addon == "Blizzard_Professions" and UI.Settings then pcall(PH.Install) end
end)
A.OnReady(function() pcall(PH.Install) end)
