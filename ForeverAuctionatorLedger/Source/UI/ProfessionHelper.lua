-- Ledger helper in the game's own profession window (Blizzard_Professions, load on demand):
-- one line on the form's Track Recipe row with the item's sales, market value and a verdict; click opens
-- the item in our window (see Ledger/CraftStats.lua for the numbers and tag rules). At its right end,
-- "Keep N" (craft stock target) and "x1" / "x5" (reagents onto "AHLedger Crafts"), see Ledger/CraftStock.lua,
-- and "Level up", which opens the level up planner (UI/LevelUpPanel.lua).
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

-- ## Craft stock controls (AHL-66, Ledger/CraftStock.lua) ------------------------------------------------

-- The selected recipe's key, cached into db.recipes when the scan has not stored it yet.
local function stockRecipe()
  local db, id = A.DB.Get(), state.recipeID
  if id and not (db.recipes or {})[id] then
    local _, rec = readRecipe(id)
    if rec then A.Crafting.Add(db, id, rec) end
  end
  return id
end

-- Set (n) or clear (nil) the "keep in stock" target of the selected item.
function PH.SetKeep(n)
  if not state.itemID then return end
  A.CraftStock.SetTarget(A.DB.Get(), state.itemID, n, stockRecipe())
  PH.Refresh()
end

-- Reagents of n more crafts onto "AHLedger Crafts" (on top of the targets), pushed now. Nothing is stored
-- without a cached recipe (the item would sit on the list as "no recipe cached"); the message follows the
-- item's computed row.
function PH.AddCrafts(n)
  local id = state.itemID
  if not id then return end
  local STK, db = A.CraftStock, A.DB.Get()
  local name = A.Market.NameOf(id) or ("item " .. id)
  local key = STK.Recipe(db, id, stockRecipe())
  if key == nil then
    A.Print("no recipe cached for " .. name .. ": nothing added to \"" .. STK.LIST_NAME .. "\"")
    return PH.Refresh()
  end
  STK.AddCrafts(db, id, n, key, time())
  local items, err, _, skipped = STK.Refresh(true)
  local r
  for _, row in ipairs(STK.Compute(db, time()).rows) do if row.itemID == id then r = row end end
  if not items then
    A.Print("shopping list not updated: " .. tostring(err))
  elseif r and r.onList then
    A.Print(string.format("\"%s\": reagents for %d more craft%s added, %d reagents to buy%s", STK.LIST_NAME, n, n == 1 and "" or "s",
      items, (skipped or 0) > 0 and string.format(" (%d names still loading)", skipped) or ""))
  else
    A.Print(string.format("\"%s\": %d more craft%s of %s, nothing to buy (%s)", STK.LIST_NAME, n, n == 1 and "" or "s",
      name, r and STK.Status(r) or "no"))
  end
  PH.Refresh()
end

function PH.KeepMenu(owner)
  local id = state.itemID
  if not id then return end
  UI.OpenMenu(owner, function(_, root)
    local cur = (A.CraftStock.Entries(A.DB.Get())[id] or {}).keep
    root:CreateTitle("Keep in stock")
    local listed = false
    for _, n in ipairs(A.CraftStock.KEEP_CHOICES) do
      if n == cur then listed = true end
      root:CreateRadio(tostring(n), function() return cur == n end, function() PH.SetKeep(n) end)
    end
    if cur and not listed then root:CreateRadio(tostring(cur), function() return true end, function() end) end
    if cur then root:CreateButton("Clear target", function() PH.SetKeep(nil) end) end
  end)
end

-- The selected item's craft stock row (CraftStock.Compute), or nil when it has no entry.
local function stockRow()
  local db = A.DB.Get()
  if not (state.itemID and A.CraftStock.Entries(db)[state.itemID]) then return nil end
  for _, r in ipairs(A.CraftStock.Compute(db, time()).rows) do if r.itemID == state.itemID then return r end end
end

local function stockTip(self)
  if not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Craft stock")
  local r = stockRow()
  if r then
    local function line(l, v) GameTooltip:AddDoubleLine(l, v, 0.75, 0.75, 0.75, 1, 1, 1) end
    line("Keep", r.keep and tostring(r.keep) or "-")
    line("Stock (bags, bank, alts, AH)", tostring(r.stock))
    line("Missing", tostring(r.missing))
    line("Profit per craft", r.profit and (S.Signed(r.profit) .. (r.source == "realised" and " (realised)" or "")) or "unknown")
    if r.extra > 0 then line("Extra crafts asked for", tostring(r.extra)) end
    line("On the list", A.CraftStock.Status(r))
  end
  GameTooltip:AddLine(self.tipText or "", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function stockButtons(f)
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
  f.keep.tipText = "Keep this many on hand (bags, bank, alts and the AH). The missing crafts' reagents go on the Auctionator list \"" .. A.CraftStock.LIST_NAME .. "\" while the craft still makes a profit."
  f.x1.tipText = "Shopping list x1: the reagents for 1 more craft go on \"" .. A.CraftStock.LIST_NAME .. "\", on top of the target."
  f.x5.tipText = "Shopping list x5: the reagents for 5 more crafts go on \"" .. A.CraftStock.LIST_NAME .. "\", on top of the target."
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
  f:SetScript("OnClick", function() UI.OpenItem(state.itemID) end)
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
  local st = CS.Compute(db, state.itemID, recipe, now, {
    priceOf = A.Crafting.PriceChain(A.Crafting.DefaultSources(db)),
    market = market, listed = okL and listed or nil })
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
    local okC, loop = pcall(A.CraftLoop.Compute, db, "all", nil, now)
    local it = okC and loop and loop.byID[state.itemID]
    local hint = it and A.CraftLoop.Hint(it)
    if hint then
      parts[#parts + 1] = S.Color(hint, "text")
      lines[#lines + 1] = { "Crafted", hint }
    end
  end
  section.summary:SetText(table.concat(parts, S.Color("  ·  ", "muted")))
  section.lines, section.tagText = lines, tagText
  local keep = (A.CraftStock.Entries(db)[state.itemID] or {}).keep
  section.lvl:SetShown(A.Mode.Pro()) -- Level up is Goblinomics only
  section.keep:SetText(keep and ("Keep " .. keep) or "Keep")
  section.keep:SetSelected(keep ~= nil)
  place(section, form)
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
A.Mode.Subscribe(function() if section then section.lvl:SetShown(A.Mode.Pro()) end end)
