-- Loads add-ons from their .toc, fires lifecycle events, slash commands, window/AH modes.
local PG = PG
PG.addonName = "ForeverAuctionatorLedger"
PG.ns = {}
-- Other add-ons the playground can run next to the ledger (?addons=Auctionator): read from playground/addons/<name>/,
-- a git-ignored link to a WoW AddOns folder (scripts/link-addons.sh). The ledger itself is read from the repo.
PG.ADDONS_DIR = "playground/addons/"
PG.loaded = {} -- add-on name -> true once its files ran
-- Forever runs the Midnight client as WOW_PROJECT_ID 18 (docs/research.md): a .toc line tagged
-- [AllowLoadGameType ...] loads when one of these is listed, [ExcludeLoadGameType ...] skips it.
PG.gameTypes = { mainline = true, camelot = true }

function PG.addonDir(name) return name == PG.addonName and name .. "/" or PG.ADDONS_DIR .. name .. "/" end

local function gameTypeOK(line)
  for list in line:gmatch("%[AllowLoadGameType%s+([^%]]*)%]") do
    local hit = false
    for t in list:gmatch("[%w_]+") do if PG.gameTypes[t] then hit = true end end
    if not hit then return false end
  end
  for list in line:gmatch("%[ExcludeLoadGameType%s+([^%]]*)%]") do
    for t in list:gmatch("[%w_]+") do if PG.gameTypes[t] then return false end end
  end
  return true
end

-- Files of an add-on's .toc (paths under its folder) and its "## Key: value" metadata.
function PG.toc(name)
  local src = PG.read(PG.addonDir(name) .. name .. ".toc")
  if not src then return nil end
  local files, meta = {}, {}
  for raw in src:gmatch("[^\r\n]+") do
    local line = raw:gsub("^%s+", ""):gsub("%s+$", "")
    local k, v = line:match("^##%s*([^:]-)%s*:%s*(.-)$")
    if k then meta[k] = v
    elseif line ~= "" and line:sub(1, 1) ~= "#" and gameTypeOK(line) then
      files[#files + 1] = (line:gsub("%s*%[.*$", ""):gsub("\\", "/"))
    end
  end
  return files, meta
end
function PG.tocFiles(name)
  local files = PG.toc(name)
  assert(files, "missing toc for " .. name)
  return files
end

-- "a/b/../c" -> "a/c"; file paths in .toc and XML are relative to the .toc or XML file and may use backslashes.
function PG.joinPath(dir, rel)
  local parts = {}
  for p in (dir .. rel:gsub("\\", "/")):gmatch("[^/]+") do
    if p == ".." then parts[#parts] = nil elseif p ~= "." then parts[#parts + 1] = p end
  end
  return table.concat(parts, "/")
end

-- Runs one .lua or .xml file of the add-on being loaded (PG.loading: { name, ns }); XML follows its Script/Include files.
function PG.runAddonFile(path)
  local src = PG.read(path)
  local ctx = PG.loading
  if not src then
    PG.reportError({ msg = "missing file listed in " .. ctx.name .. ": " .. path, tb = "" })
  elseif path:lower():match("%.xml$") then
    PG.safecall(PG.xml.load, src, path)
  elseif path:lower():match("%.lua$") then
    local fn, err = PG.loadstring(src, "@" .. path)
    if not fn then PG.reportError({ msg = err, tb = "" })
    else PG.safecall(fn, ctx.name, ctx.ns) end
  end
end

-- Loads an add-on's files in .toc order, then fires its ADDON_LOADED, as the client does.
function PG.loadAddon(name)
  local dir = PG.addonDir(name)
  local prev = PG.loading
  PG.loading = { name = name, ns = name == PG.addonName and PG.ns or {} }
  for _, rel in ipairs(PG.tocFiles(name)) do PG.runAddonFile(PG.joinPath(dir, rel)) end
  PG.loading = prev
  PG.loaded[name] = true
  PG.fireEvent("ADDON_LOADED", name)
end

-- The client API surface only other add-ons need (Blizzard FrameXML mixins and templates, the Auction House): run by
-- PG.boot when an add-on runs, never in plain mock mode, so the ledger alone sees the same client as before.
PG.CLIENT_FILES = { "playground/wow/framexml.lua", "playground/wow/blizzui.lua", "playground/wow/auctionhouse.lua" }

-- Every file an add-on would load whose source PG.read does not have yet (the page fetches them and asks again, since
-- the XML files name more files). Returns a list of paths; empty when everything is there.
function PG.addonNeeds(names)
  local need, seen = {}, {}
  local function want(path)
    if seen[path] then return end
    seen[path] = true
    local src = PG.read(path)
    if not src then need[#need + 1] = path; return end
    if path:lower():match("%.xml$") then
      local dir = path:match("^(.*/)") or ""
      for _, f in ipairs(PG.xml.includes(src)) do want(PG.joinPath(dir, f)) end
    end
  end
  if #names > 0 then for _, f in ipairs(PG.CLIENT_FILES) do want(f) end end
  for _, name in ipairs(names) do
    local dir = PG.addonDir(name)
    local toc = dir .. name .. ".toc"
    if not PG.read(toc) then need[#need + 1] = toc
    else for _, rel in ipairs(PG.tocFiles(name)) do want(PG.joinPath(dir, rel)) end end
  end
  return need
end

function PG.slash(line)
  local cmd, rest = line:match("^(/%S+)%s*(.*)$")
  PG.addChat("|cffaaaaaa> " .. line .. "|r")
  if not cmd then return end
  for k, v in pairs(_G) do
    if type(k) == "string" and type(v) == "string" and k:match("^SLASH_.-%d+$") and v:lower() == cmd:lower() then
      local h = SlashCmdList[k:match("^SLASH_(.-)%d+$")]
      if h then PG.safecall(h, rest); PG.tick(0); return end
    end
  end
  PG.addChat("|cffff5555Unknown command: " .. cmd .. "|r")
end
SlashCmdList = SlashCmdList or {}

-- Blizzard's ItemSellFrame / CommoditiesSellFrame, reduced to what add-ons read: the item (a { itemID } location),
-- the quantity box, the price in copper (PriceInput:GetAmount, per unit), the duration and the Post button.
local function stubSellFrame(parent, commodity)
  local s = CreateFrame("Frame", nil, parent)
  s:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0); s:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0); s:SetWidth(300)
  s:Hide()
  local name = s:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  name:SetPoint("TOPLEFT", s, "TOPLEFT", 12, -12)
  local function box(label, y, w)
    local e = CreateFrame("EditBox", nil, s, "InputBoxTemplate")
    e:SetPoint("TOPLEFT", s, "TOPLEFT", 110, y); e:SetSize(w, 22); e:SetNumeric(true); e:SetAutoFocus(false)
    local l = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); l:SetPoint("RIGHT", e, "LEFT", -8, 0); l:SetText(label)
    return e
  end
  local qty, price = box("Quantity", -50, 60), box(commodity and "Unit price (c)" or "Buyout (c)", -84, 120)
  s.QuantityInput = { InputBox = qty }
  s.PriceInput = { GetAmount = function() return price:GetNumber() end,
    SetAmount = function(_, c) price:SetText(tostring(math.floor(c or 0))) end }
  s.duration = 2
  function s:GetDuration() return self.duration end
  function s:GetItem() return self.itemLocation end
  function s:GetQuantity() return qty:GetNumber() end
  function s:UpdatePostButtonState() end
  function s:SetItem(loc)
    self.itemLocation = loc
    name:SetText(loc and C_Item.GetItemNameByID(loc.itemID) or "")
    qty:SetText(loc and "1" or ""); price:SetText("")
  end
  local post = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
  post:SetPoint("BOTTOM", s, "BOTTOM", 0, 12); post:SetSize(120, 24); post:SetText("Post")
  post:SetScript("OnClick", function()
    local loc = s.itemLocation
    if not loc then return end
    local n, amount = math.max(1, qty:GetNumber()), price:GetNumber()
    if commodity then C_AuctionHouse.PostCommodity(loc, s.duration, n, amount)
    else C_AuctionHouse.PostItem(loc, s.duration, n, nil, amount) end
  end)
  s.PostButton = post
  return s
end

-- ## Auction House mode: a stub AuctionHouseFrame; the Ledger side panel docks to its right edge
function PG.ensureAH()
  if AuctionHouseFrame then return AuctionHouseFrame end
  local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent, "ButtonFrameTemplate")
  f:SetSize(800, 540); f:SetPoint("CENTER", -130, 20); f:SetFrameStrata("HIGH"); f:EnableMouse(true)
  f:SetTitle("Auction House")
  -- closing the auctioneer: the client fires AUCTION_HOUSE_CLOSED (the shopping list's waiting push listens for it)
  f.CloseButton:SetScript("OnClick", function() f:Hide(); PG.fireEvent("AUCTION_HOUSE_CLOSED") end)
  f:Hide()
  table.insert(UISpecialFrames, "AuctionHouseFrame")
  local tabs, contents, prev = {}, {}, nil
  local function addTab(label, content, header)
    local b = CreateFrame("Button", nil, f, "PanelTabButtonTemplate")
    b:SetID(#tabs + 1); b:SetText(label)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", -15, 0) else b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 11, 2) end
    PanelTemplates_TabResize(b, 20, nil, 60)
    tabs[#tabs + 1], contents[#contents + 1] = b, content
    b:SetScript("OnClick", function() f:SelectTab(b:GetID()) end)
    b.header = header
    prev = b
    return b
  end
  f.Tabs = tabs
  -- the Sell tab with the item's sell frame (gear: ItemSellFrame, anything else: CommoditiesSellFrame)
  function f:SetPostItem(loc)
    self.postItem = loc
    local id = type(loc) == "table" and loc.itemID
    if not id then return end
    local classID = select(12, C_Item.GetItemInfo(id))
    local commodity = classID ~= 2 and classID ~= 4
    self:SelectTab(2)
    self.ItemSellFrame:SetShown(not commodity); self.CommoditiesSellFrame:SetShown(commodity)
    local sell = commodity and self.CommoditiesSellFrame or self.ItemSellFrame
    sell:SetItem(loc)
  end
  function f:SelectTab(i)
    for j, c in ipairs(contents) do c:SetShown(j == i) end
    self.numTabs = #tabs
    PanelTemplates_SetTab(self, i)
    self:SetTitle(tabs[i].header or "Auction House")
  end
  for _, name in ipairs({ "Buy", "Sell", "Orders" }) do
    local ph = CreateFrame("Frame", nil, f)
    ph:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -64); ph:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 30)
    if name == "Sell" then
      f.ItemSellFrame, f.CommoditiesSellFrame = stubSellFrame(ph, false), stubSellFrame(ph, true)
    else
      local fs = ph:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge"); fs:SetPoint("CENTER"); fs:SetText("(" .. name .. " tab placeholder)")
    end
    ph:Hide()
    addTab(name, ph, "Auction House")
  end
  f:SelectTab(1)
  return f
end

function PG.setMode(mode)
  PG.mode = mode
  local A = AHLedger
  if mode == "ah" then
    if A and A.UI and A.UI.GetWindow then local w = A.UI.GetWindow(); if w then w:Hide() end end
    local f = PG.ensureAH()
    f:Show()
    -- the Blizzard-like frame (wow/auctionhouse.lua, with add-ons) fires the auctioneer events itself
    if not f._pgEvents then PG.fireEvent("AUCTION_HOUSE_SHOW") end
  else
    local f = AuctionHouseFrame
    if f and f:IsShown() then f:Hide(); if not f._pgEvents then PG.fireEvent("AUCTION_HOUSE_CLOSED") end end
    if A and A.UI and A.UI.GetWindow then
      local w = A.UI.GetWindow()
      if w and not w:IsShown() then A.UI.Toggle() end
    end
  end
  PG.tick(0)
end

-- opts.real: load the player's saves (PG.realDir) instead of generating data; a failure is reported in the chat and
-- falls back to the generated data (PG.realError holds the reason).
-- opts.addons: names of other add-ons to run before the ledger (its dependencies first), from PG.ADDONS_DIR. One that is
-- not there is reported in the chat and left out; Auctionator left out means the mock Auctionator (data/dummy.lua).
-- PG.withAddon[name] is true for each one that runs, so the data setup fills its saved variables instead of mocking it.
function PG.boot(opts)
  opts = opts or {}
  PG.realError = nil
  PG.withAddon = {}
  local extra = {}
  for _, name in ipairs(opts.addons or {}) do
    if PG.toc(name) then PG.withAddon[name] = true; extra[#extra + 1] = name
    else PG.addChat("|cffff5555[playground] add-on " .. name .. " not found in " .. PG.addonDir(name) .. " (scripts/link-addons.sh links it); running without it|r") end
  end
  if opts.real then
    local called, ok, err = pcall(PG.real.setup)
    if not called then ok, err = false, ok end
    if not ok then PG.realError = err; PG.addChat("|cffff5555[playground] real data not loaded: " .. tostring(err) .. "; using generated data|r") end
    PG.realLoaded = ok
  else
    PG.realLoaded = false
  end
  if not PG.realLoaded then PG.data.generate(opts.seed or 1) end
  if #extra > 0 then for _, f in ipairs(PG.CLIENT_FILES) do PG.runFile(f) end end
  for _, name in ipairs(extra) do PG.loadAddon(name) end
  PG.loadAddon(PG.addonName)
  if opts.skin and AHLEDGER_DB then AHLEDGER_DB.settings.skin = opts.skin end
  PG.fireEvent("VARIABLES_LOADED")
  PG.fireEvent("PLAYER_LOGIN")
  PG.fireEvent("PLAYER_ENTERING_WORLD", true, false)
  if PG.data.afterLogin then PG.data.afterLogin() end
  PG.tick(0)
  PG.setMode(opts.mode or "standalone")
end

-- Bridge for the page (plain globals are the easiest thing to call from wasmoon).
function pg_frame(dt, force) return PG.frame(dt, force) end
function pg_mouse_move(x, y) PG.mouseMove(x, y) end
-- shift, ctrl, alt: the modifier keys held during the click (IsShiftKeyDown and friends read them); released after it
function pg_mouse_down(x, y, b, shift, ctrl, alt) PG.setMods(shift, ctrl, alt); PG.mouseDown(x, y, b) end
function pg_mouse_up(x, y, b, shift, ctrl, alt) PG.setMods(shift, ctrl, alt); PG.mouseUp(x, y, b); PG.setMods() end
function pg_wheel(x, y, d) PG.wheel(x, y, d) end
function pg_char(c) PG.char(c) end
function pg_key(k) PG.key(k) end
function pg_slash(s) PG.slash(s) end
function pg_mode(m) PG.setMode(m) end
function pg_scan() PG.data.fireScan() end
-- Runs a chunk for the page's scripted checks (app.js routes the engine's doString here) and returns its first value.
function pg_eval(code) local chunk, err = load(code) if not chunk then error(err, 0) end return chunk() end
local function names(csv) local t = {} for n in (csv or ""):gmatch("[^,%s]+") do t[#t + 1] = n end return t end
function pg_boot(seed, mode, skin, real, addons)
  PG.realDir = "/real/"
  PG.boot({ seed = seed, mode = mode, skin = skin, real = real == true, addons = names(addons) })
end
function pg_addon_needs(addons) return table.concat(PG.addonNeeds(names(addons)), "\n") end
function pg_real_error() return PG.realError end
function pg_cursor() return PG.hover and (PG.hover._cname == "EditBox" and "text" or (PG.hover._cname == "Button" or PG.hover._cname == "DropdownButton") and "pointer" or "default") or "default" end
