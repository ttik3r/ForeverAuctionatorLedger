-- Loads the addon from its .toc, fires lifecycle events, slash commands, window/AH modes.
local PG = PG
PG.addonName = "ForeverAuctionatorLedger"
PG.ns = {}

function PG.tocFiles(name)
  local toc = PG.read(name .. "/" .. name .. ".toc")
  assert(toc, "missing toc for " .. name)
  local files = {}
  for line in toc:gmatch("[^\r\n]+") do
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" and line:sub(1, 2) ~= "##" then files[#files + 1] = line:gsub("\\", "/") end
  end
  return files
end

function PG.loadAddon(name)
  for _, rel in ipairs(PG.tocFiles(name)) do
    local path = name .. "/" .. rel
    local src = PG.read(path)
    if not src then
      PG.reportError({ msg = "missing file listed in .toc: " .. path, tb = "" })
    elseif rel:lower():match("%.xml$") then
      PG.safecall(PG.xml.load, src, path)
    elseif rel:lower():match("%.lua$") then
      local fn, err = PG.loadstring(src, "@" .. path)
      if not fn then PG.reportError({ msg = err, tb = "" })
      else PG.safecall(fn, name, PG.ns) end
    end
  end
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

-- ## Auction House mode: a stub AuctionHouseFrame; the Ledger side panel docks to its right edge
function PG.ensureAH()
  if AuctionHouseFrame then return AuctionHouseFrame end
  local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent, "ButtonFrameTemplate")
  f:SetSize(800, 540); f:SetPoint("CENTER", -130, 20); f:SetFrameStrata("HIGH"); f:EnableMouse(true)
  f:SetTitle("Auction House")
  f.CloseButton:SetScript("OnClick", function() f:Hide() end)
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
  function f:SetPostItem(loc) self.postItem = loc end
  function f:SelectTab(i)
    for j, c in ipairs(contents) do c:SetShown(j == i) end
    self.numTabs = #tabs
    PanelTemplates_SetTab(self, i)
    self:SetTitle(tabs[i].header or "Auction House")
  end
  for _, name in ipairs({ "Buy", "Sell", "Orders" }) do
    local ph = CreateFrame("Frame", nil, f)
    ph:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -64); ph:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 30)
    local fs = ph:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge"); fs:SetPoint("CENTER"); fs:SetText("(" .. name .. " tab placeholder)")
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
    PG.fireEvent("AUCTION_HOUSE_SHOW")
  else
    if AuctionHouseFrame then AuctionHouseFrame:Hide() end
    if A and A.UI and A.UI.GetWindow then
      local w = A.UI.GetWindow()
      if w and not w:IsShown() then A.UI.Toggle() end
    end
  end
  PG.tick(0)
end

-- opts.real: load the player's saves (PG.realDir) instead of generating data; a failure is reported in the chat and
-- falls back to the generated data (PG.realError holds the reason).
function PG.boot(opts)
  opts = opts or {}
  PG.realError = nil
  if opts.real then
    local called, ok, err = pcall(PG.real.setup)
    if not called then ok, err = false, ok end
    if not ok then PG.realError = err; PG.addChat("|cffff5555[playground] real data not loaded: " .. tostring(err) .. "; using generated data|r") end
    PG.realLoaded = ok
  else
    PG.realLoaded = false
  end
  if not PG.realLoaded then PG.data.generate(opts.seed or 1) end
  PG.loadAddon(PG.addonName)
  PG.fireEvent("ADDON_LOADED", PG.addonName)
  if opts.skin and AHLEDGER_DB then AHLEDGER_DB.settings.skin = opts.skin end
  PG.fireEvent("PLAYER_LOGIN")
  PG.fireEvent("PLAYER_ENTERING_WORLD", true, false)
  if PG.data.afterLogin then PG.data.afterLogin() end
  PG.tick(0)
  PG.setMode(opts.mode or "standalone")
end

-- Bridge for the page (plain globals are the easiest thing to call from wasmoon).
function pg_frame(dt, force) return PG.frame(dt, force) end
function pg_mouse_move(x, y) PG.mouseMove(x, y) end
function pg_mouse_down(x, y, b) PG.mouseDown(x, y, b) end
function pg_mouse_up(x, y, b) PG.mouseUp(x, y, b) end
function pg_wheel(x, y, d) PG.wheel(x, y, d) end
function pg_char(c) PG.char(c) end
function pg_key(k) PG.key(k) end
function pg_slash(s) PG.slash(s) end
function pg_mode(m) PG.setMode(m) end
function pg_scan() PG.data.fireScan() end
function pg_boot(seed, mode, skin, real) PG.realDir = "/real/"; PG.boot({ seed = seed, mode = mode, skin = skin, real = real == true }) end
function pg_real_error() return PG.realError end
function pg_cursor() return PG.hover and (PG.hover._cname == "EditBox" and "text" or (PG.hover._cname == "Button" or PG.hover._cname == "DropdownButton") and "pointer" or "default") or "default" end
