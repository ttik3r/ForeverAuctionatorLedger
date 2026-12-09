-- Setup page (AHL-189): the first-run walk through Mode, Alts, Add-ons, Data and Start (A.Setup holds the logic).
-- It opens by itself on a profile that has not been set up (A.Profiles.CheckSetup, a few seconds after login, on a
-- new blank profile and after Reset everything I made, which clears setupDone; Reset settings keeps it), and from /fal setup and Settings > General > Profiles. While it shows, the
-- window's nav, cog and gold readout are hidden (UI/LedgerView.lua) and its row of steps sits where the nav was.
-- Every answer applies at once; closing the window counts as Skip setup.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C

local PAD = 24
local GAP = 14
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- the client's white disc, tinted for the step dots
local MAX_CHIPS = 7 -- alts with a chip of their own; the rest are in More...

local MODES = {
  { pro = false, title = L["Ledger"], badge = L["Most players"], desc = L["A record of your auction house gold."],
    bullets = { L["What you sold, bought, posted and lost"], L["Gold from mail"], L["Profit per item"] },
    tabs = { L["Ledger"], L["Activity"], L["Market"], L["Stats"] } },
  { pro = true, title = "Goblinomics", desc = L["The Ledger plus gold-making tools."],
    bullets = { L["Price advice for what you post"], L["What to buy, craft and disenchant"], L["Sniper, craft and vendor lists"] },
    tabs = { L["Ledger"], L["Plan"], L["Market"], L["Activity"], L["Sniper"], L["Crafts..."] } },
}
local QUESTIONS = { L["Who sells on the auction house?"], L["Who disenchants?"] }
local HINTS = { mode = L["Click a card, or press its number"], alts = L["Click a name, or press its number"],
  addons = L["Click a tile to switch it"], data = L["Click a tile to switch it"] }

local function tip(b, text)
  b:HookScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

local function wrapped(parent, font, color)
  local fs = S.Text(parent, font, "LEFT", color)
  fs:SetWordWrap(true)
  return fs
end

local function height(fs, least) return math.max(least or 12, math.ceil(fs:GetStringHeight() or 0)) end

-- A clickable box (Mode card, add-on and import tile): faint fill and a 1 px border, gold while lit.
local function box(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  S.SetColor(b.bg, C.text, 0.03)
  b.fill = b:CreateTexture(nil, "BORDER")
  b.fill:SetAllPoints()
  S.SelectFill(b.fill)
  b.fill:Hide()
  b.edge = S.Border(b, C.border)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetColorTexture(1, 1, 1, 0.04)
  b.hl:SetBlendMode("ADD")
  if onClick then b:SetScript("OnClick", onClick) end
  function b:SetLit(on, dim)
    self.fill:SetShown(on and true or false)
    self.edge.SetColor(on and C.gold or C.border)
    self:SetAlpha(dim and 0.55 or 1)
  end
  return b
end

-- An add-on or import tile: name, status top right, description, a count line at the bottom.
local function tile(parent, onClick)
  local b = box(parent, onClick)
  b.name = S.Text(b, S.FONT_NORMAL, "LEFT", C.text)
  b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -12)
  b.status = b:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
  b.status:SetPoint("TOPRIGHT", b, "TOPRIGHT", -12, -13)
  b.desc = wrapped(b, S.FONT_SMALL, C.muted)
  b.desc:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -8)
  b.desc:SetPoint("RIGHT", b, "RIGHT", -12, 0)
  b.count = S.Text(b, S.FONT_SMALL, "LEFT", C.text)
  b.count:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 12, 12)
  b.count:SetPoint("RIGHT", b, "RIGHT", -12, 0)
  -- o: name, desc, status, tone ("good" | "bad" | "on" | "off"), count, lit, dim, switch (clickable)
  function b:Set(o)
    self.name:SetText(o.name)
    self.desc:SetText(o.desc)
    self.status:SetText((o.status or ""):upper())
    local c = (o.tone == "good" and C.green) or (o.tone == "bad" and C.red) or (o.tone == "on" and C.gold) or C.dim
    self.status:SetTextColor(c[1], c[2], c[3])
    self.count:SetText(o.count or "")
    self:SetLit(o.lit, o.dim)
    self:EnableMouse(o.switch and true or false)
  end
  function b:Need() -- height the text needs
    return 12 + height(self.name, 14) + 8 + height(self.desc, 24) + 12 + height(self.count, 12) + 12
  end
  return b
end

function UI.CreateSetupPage(parent, ctx)
  local Setup, MH = A.Setup, A.MailHelper
  local f = S.Panel(parent) -- covers the view, the nav row included
  local page = { frame = f, step = "mode", lines = {}, run = 0 }
  local state, steps = Setup.NewState(), { "mode", "start" }
  local stepFrames = {}

  local function landing()
    if A.Mode.Pro() and ctx.Page("goldmaking") and ctx.Page("goldmaking").Pick then
      ctx.Page("goldmaking").focus = nil
      ctx.Page("goldmaking"):Pick("plan")
      return function() ctx.Go("goldmaking") end
    end
    return function() ctx.Go("ledger") end
  end

  -- ## the row of steps -------------------------------------------------------
  local stops = CreateFrame("Frame", nil, f)
  stops:SetHeight(20)
  stops:SetPoint("TOP", f, "TOP", 0, -10)
  local stopPool = {}
  local function paintStop(s)
    local done, cur = s.state == "done", s.state == "current"
    local c = (done or cur) and C.gold or C.dim
    s.outer:SetVertexColor(c[1], c[2], c[3])
    s.inner:SetShown(not done)
    s.inner:SetVertexColor(C.panel[1], C.panel[2], C.panel[3])
    local t = cur and C.gold or done and C.text or C.muted
    s.label:SetTextColor(t[1], t[2], t[3])
    s.line:SetVertexColor(C.border[1], C.border[2], C.border[3])
  end
  local function stopItem(i)
    if stopPool[i] then return stopPool[i] end
    local s = CreateFrame("Frame", nil, stops)
    s:SetHeight(20)
    s.outer = s:CreateTexture(nil, "ARTWORK")
    s.outer:SetTexture(DISC)
    s.outer:SetSize(10, 10)
    s.outer:SetPoint("LEFT", s, "LEFT", 0, 0)
    s.inner = s:CreateTexture(nil, "OVERLAY")
    s.inner:SetTexture(DISC)
    s.inner:SetSize(6, 6)
    s.inner:SetPoint("CENTER", s.outer, "CENTER", 0, 0)
    s.label = s:CreateFontString(nil, "OVERLAY", S.FONT_SMALL)
    s.label:SetPoint("LEFT", s.outer, "RIGHT", 6, 0)
    s.line = s:CreateTexture(nil, "ARTWORK")
    s.line:SetTexture("Interface\\Buttons\\WHITE8X8")
    s.line:SetSize(18, 1)
    s.line:SetPoint("RIGHT", s, "LEFT", -6, 0)
    S.Track(s, paintStop)
    stopPool[i] = s
    return s
  end
  local function layoutStops()
    local x = 0
    for i, k in ipairs(steps) do
      local s = stopItem(i)
      s.label:SetText(Setup.LABEL[k])
      s.state = k == page.step and "current" or state.seen[k] and "done" or "todo"
      paintStop(s)
      s.line:SetShown(i > 1)
      if i > 1 then x = x + 30 end
      local w = 16 + math.ceil(s.label:GetStringWidth() or 0)
      s:SetWidth(w)
      s:ClearAllPoints()
      s:SetPoint("LEFT", stops, "LEFT", x, 0)
      s:Show()
      x = x + w
    end
    for i = #steps + 1, #stopPool do stopPool[i]:Hide() end
    stops:SetWidth(math.max(1, x))
  end

  local rule = S.Divider(f, C.border, 1)
  rule:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -38)
  rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -38)

  local title = S.Text(f, S.FONT_TITLE, "LEFT", C.gold)
  title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -54)
  title:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
  local sub = wrapped(f, S.FONT, C.muted)
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
  sub:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)

  -- ## footer ------------------------------------------------------------------
  local foot = CreateFrame("Frame", nil, f)
  foot:SetHeight(40)
  foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local footRule = S.Divider(foot, C.border, 1)
  footRule:SetPoint("TOPLEFT", foot, "TOPLEFT", 0, 0)
  footRule:SetPoint("TOPRIGHT", foot, "TOPRIGHT", 0, 0)
  local back = S.FitWidth(S.Button(foot, L["Back"], 70, 22, function() page:Back() end), 70)
  back:SetPoint("LEFT", foot, "LEFT", PAD, 0)
  local skip = S.FitWidth(S.Button(foot, L["Skip setup"], 90, 22, function() page:Skip() end), 90)
  skip:SetPoint("RIGHT", foot, "RIGHT", -PAD, 0)
  tip(skip, function()
    if Setup.First() then return L["Skip setup: what you picked stays, the rest keeps the usual settings. /fal setup opens it again."] end
    return L["Skip setup: profile %s keeps the usual settings. /fal setup opens it again."]:format(A.Profiles.Active())
  end)
  local usual = S.FitWidth(S.Button(foot, L["Use the usual for the rest"], 170, 22, function() page:Usual() end), 170)
  usual:SetPoint("RIGHT", skip, "LEFT", -8, 0)
  tip(usual, L["Ledger mode, no alts, Mastercraft on and the imports that have something to add, for whatever is not answered yet."])
  local hint = S.Text(foot, S.FONT_SMALL, "RIGHT", C.dim)

  local function stepFrame(key)
    local s = CreateFrame("Frame", nil, f)
    s:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -18)
    s:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", -PAD, 12)
    s:Hide()
    stepFrames[key] = s
    return s
  end

  -- ## Mode ---------------------------------------------------------------------
  local modeF = stepFrame("mode")
  local cards = {}
  for i, m in ipairs(MODES) do
    local c = box(modeF, function() page:PickMode(m.pro) end)
    c.key = CreateFrame("Frame", nil, c)
    c.key:SetSize(18, 18)
    c.key:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -12)
    S.Border(c.key, C.border)
    local n = S.Text(c.key, S.FONT_SMALL, "CENTER", C.muted)
    n:SetPoint("CENTER", c.key, "CENTER", 0, 0)
    n:SetText(tostring(i))
    local strip = CreateFrame("Frame", nil, c)
    strip:SetHeight(20)
    strip:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -11)
    strip:SetPoint("RIGHT", c.key, "LEFT", -10, 0)
    local sbg = strip:CreateTexture(nil, "BACKGROUND")
    sbg:SetAllPoints()
    S.SetColor(sbg, C.text, 0.05)
    local last
    for j, t in ipairs(m.tabs) do
      local fs = S.Text(strip, S.FONT_SMALL, "LEFT", j == 1 and C.gold or C.muted)
      fs:SetText(t)
      if last then fs:SetPoint("LEFT", last, "RIGHT", 10, 0) else fs:SetPoint("LEFT", strip, "LEFT", 8, 0) end
      if j == 1 then
        local u = strip:CreateTexture(nil, "ARTWORK")
        u:SetHeight(2)
        u:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 6, 0)
        u:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 2, -4)
        S.SetColor(u, C.gold)
      end
      last = fs
    end
    c.title = S.Text(c, S.FONT_TITLE, "LEFT", C.text)
    c.title:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, -14)
    c.title:SetText(m.title)
    if m.badge then
      local bd = CreateFrame("Frame", nil, c)
      bd:SetHeight(16)
      bd:SetPoint("LEFT", c.title, "RIGHT", 8, 0)
      local bg = bd:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      S.SetColor(bg, C.gold, 0.16)
      local bt = S.Text(bd, S.FONT_SMALL, "CENTER", C.gold)
      bt:SetPoint("CENTER", bd, "CENTER", 0, 0)
      bt:SetText(m.badge)
      local function fit() bd:SetWidth(math.ceil(bt:GetStringWidth() or 0) + 12) end
      S.OnTextSize(fit)
      fit()
    end
    c.desc = wrapped(c, S.FONT, C.text)
    c.desc:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -8)
    c.desc:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.desc:SetText(m.desc)
    c.bullets = {}
    local prev = c.desc
    for j, t in ipairs(m.bullets) do
      local fs = wrapped(c, S.FONT_SMALL, C.muted)
      fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, j == 1 and -10 or -5)
      fs:SetPoint("RIGHT", c, "RIGHT", -12, 0)
      fs:SetText("- " .. t)
      c.bullets[j] = fs
      prev = fs
    end
    function c:Need()
      local h = 11 + 20 + 14 + height(self.title, 16) + 8 + height(self.desc, 14) + 10
      for _, b in ipairs(self.bullets) do h = h + height(b, 12) + 5 end
      return h + 14
    end
    cards[i] = c
  end
  cards[1]:SetPoint("TOPLEFT", modeF, "TOPLEFT", 0, 0)
  cards[2]:SetPoint("TOPLEFT", cards[1], "TOPRIGHT", 16, 0)
  page.cards = cards
  local modeNote = S.Text(modeF, S.FONT_SMALL, "LEFT", C.muted)
  modeNote:SetPoint("TOPLEFT", cards[1], "BOTTOMLEFT", 0, -10)
  modeNote:SetText(L["Switch any time with the goblin logo on the window."])
  local copyLabel = S.Text(modeF, S.FONT_SMALL, "LEFT", C.text)
  copyLabel:SetPoint("TOPLEFT", modeNote, "BOTTOMLEFT", 0, -16)
  copyLabel:SetText(L["Or copy the settings of:"])
  local copyPool = {}
  local function layoutMode()
    local w = math.max(120, math.floor(((modeF:GetWidth() or 0) - 16) / 2))
    for _, c in ipairs(cards) do c:SetWidth(w) end
    local h = math.max(160, cards[1]:Need(), cards[2]:Need())
    for i, c in ipairs(cards) do
      c:SetHeight(h)
      c:SetLit(state.answered.mode and (A.Mode.Pro() == MODES[i].pro))
    end
    local others = {}
    if not Setup.First() then
      for _, name in ipairs(A.Profiles.List()) do
        if name ~= A.Profiles.Active() then others[#others + 1] = name end
      end
    end
    copyLabel:SetShown(#others > 0)
    -- the buttons follow the label and wrap onto more rows, as the Alts chips do
    local W = math.max(200, modeF:GetWidth() or 0)
    local x, row = math.ceil(copyLabel:GetStringWidth() or 0) + 8, 0
    for i, name in ipairs(others) do
      local b = copyPool[i]
      if not b then
        b = S.FitWidth(S.Button(modeF, "", 60, 22, function(self) page:Copy(self.profile) end), 60)
        copyPool[i] = b
      end
      b.profile = name
      b:SetLabel(name)
      local bw = b:GetWidth()
      if x > 0 and x + bw > W then x, row = 0, row + 1 end
      b:ClearAllPoints()
      b:SetPoint("LEFT", copyLabel, "LEFT", x, -row * 28)
      b:Show()
      x = x + bw + 8
    end
    for i = #others + 1, #copyPool do copyPool[i]:Hide() end
  end

  -- ## Alts ---------------------------------------------------------------------
  local altsF = stepFrame("alts")
  local alts = {}
  local rows = {}
  for route = 1, 2 do
    local r = { chips = {} }
    r.q = S.Text(altsF, S.FONT_NORMAL, "LEFT", C.text)
    r.q:SetText(QUESTIONS[route])
    for i = 1, MAX_CHIPS do
      r.chips[i] = S.FitWidth(S.Button(altsF, "", 60, 22, function(self) page:PickAlt(route, self.alt) end), 60)
    end
    r.more = S.FitWidth(S.Button(altsF, L["More..."], 70, 22, function(self)
      UI.OpenMenu(self, function(_, root)
        for i = MAX_CHIPS + 1, #alts do
          local name = alts[i]
          root:CreateRadio(name, function() return MH.Alt(route) == name end, function() page:PickAlt(route, name) end)
        end
      end)
    end), 70)
    r.notYet = S.FitWidth(S.Button(altsF, L["Not yet"], 70, 22, function() page:PickAlt(route, nil) end), 70)
    rows[route] = r
  end
  local altsHow = wrapped(altsF, S.FONT_SMALL, C.muted)
  local altsGo = S.FitWidth(S.ActionButton(altsF, L["Continue"], 100, 24, function() page:Next() end), 100)
  local function keyLabel(n, text) return S.Color(tostring(n), "dim") .. "  " .. text end
  local function layoutAlts()
    alts = MH.Alts(A.DB.Get())
    local W = math.max(200, altsF:GetWidth() or 0)
    local shown = math.min(#alts, MAX_CHIPS)
    local y = 0
    for route = 1, 2 do
      local r, cur = rows[route], MH.Alt(route)
      r.q:ClearAllPoints()
      r.q:SetPoint("TOPLEFT", altsF, "TOPLEFT", 0, -y)
      y = y + height(r.q, 14) + 8
      local items = {}
      for i = 1, MAX_CHIPS do
        local b = r.chips[i]
        if i <= shown then
          b.alt = alts[i]
          b:SetLabel(keyLabel(i, alts[i]))
          b:SetSelected(cur == alts[i])
          items[#items + 1] = b
        else
          b:Hide()
        end
      end
      local inMore = false
      for i = MAX_CHIPS + 1, #alts do if alts[i] == cur then inMore = true end end
      r.more:SetShown(#alts > MAX_CHIPS)
      if #alts > MAX_CHIPS then
        r.more:SetLabel(inMore and cur or L["More..."])
        r.more:SetSelected(inMore)
        items[#items + 1] = r.more
      end
      r.notYet:SetLabel(keyLabel(shown + 1, L["Not yet"]))
      r.notYet:SetSelected(state.answered[route] and not cur)
      items[#items + 1] = r.notYet
      local x = 0
      for _, b in ipairs(items) do
        local bw = b:GetWidth()
        if x > 0 and x + bw > W then x = 0; y = y + 28 end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", altsF, "TOPLEFT", x, -y)
        b:Show()
        x = x + bw + 6
      end
      y = y + 22 + 20
    end
    local src = MH.Source()
    local bag = src and MH.SOURCE_NAME[src]
    altsHow:SetText(bag and L["At the mailbox, items in your %s Auction category are offered for mail to the AH alt, Disenchant ones to the disenchanter. Settings > Mail helper changes it."]:format(bag)
      or L["At the mailbox, items to sell are offered for mail to the AH alt, items to disenchant to the disenchanter. Settings > Mail helper changes it."])
    altsGo:ClearAllPoints()
    altsGo:SetPoint("TOPRIGHT", altsF, "TOPRIGHT", 0, -y)
    altsHow:ClearAllPoints()
    altsHow:SetPoint("TOPLEFT", altsF, "TOPLEFT", 0, -y)
    altsHow:SetPoint("RIGHT", altsGo, "LEFT", -16, 0)
    altsGo:SetEnabled(state.answered[1] and state.answered[2])
  end

  -- ## Add-ons and Data tiles ------------------------------------------------------
  local addonsF = stepFrame("addons")
  local addonTiles = {
    tile(addonsF),
    tile(addonsF, function()
      Setup.SetMastercraft(not A.Mastercraft.Enabled())
      page:Refresh()
    end),
    tile(addonsF),
  }
  local addonsNote = wrapped(addonsF, S.FONT_SMALL, C.muted)
  local addonsGo = S.FitWidth(S.ActionButton(addonsF, L["Continue"], 100, 24, function() page:Next() end), 100)

  local dataF = stepFrame("data")
  local function flip(key) return function() state.imports[key] = not state.imports[key]; page:Refresh() end end
  local dataTiles = { tile(dataF, flip("journalator")), tile(dataF, flip("posting")), tile(dataF) }
  page.dataTiles = dataTiles
  local paste = S.FitWidth(S.Button(dataTiles[3], L["Paste CSV..."], 90, 22, function() UI.ShowTSMImport() end), 90)
  paste:SetPoint("BOTTOMLEFT", dataTiles[3], "BOTTOMLEFT", 12, 10)
  local dataNote = wrapped(dataF, S.FONT_SMALL, C.muted)
  local dataGo = S.FitWidth(S.ActionButton(dataF, L["Continue"], 100, 24, function() page:Next() end), 100)

  local function layoutTiles(parent, tiles, note, go)
    local W = math.max(300, parent:GetWidth() or 0)
    local w = math.floor((W - 2 * 12) / 3)
    local h = 110
    for i, t in ipairs(tiles) do
      t:SetWidth(w)
      t:ClearAllPoints()
      if i == 1 then t:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
      else t:SetPoint("TOPLEFT", tiles[i - 1], "TOPRIGHT", 12, 0) end
    end
    for _, t in ipairs(tiles) do h = math.max(h, t:Need()) end
    for _, t in ipairs(tiles) do t:SetHeight(h) end
    go:ClearAllPoints()
    go:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(h + 14))
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", tiles[1], "BOTTOMLEFT", 0, -16)
    note:SetPoint("RIGHT", go, "LEFT", -16, 0)
  end

  local function bagName()
    local src = MH.Source()
    return src and MH.SOURCE_NAME[src]
  end

  local function layoutAddons()
    local found = A.History.Available()
    addonTiles[1]:Set({ name = "Auctionator", desc = L["Required. Prices, price history and shopping lists."],
      status = found and L["Found"] or L["Not installed"], tone = found and "good" or "bad" })
    local MC = A.Mastercraft
    if MC.Installed() then
      local on = MC.Enabled()
      addonTiles[2]:Set({ name = MC.NAME or "Mastercraft", desc = L["Known recipes and material costs for Crafts."],
        status = on and L["On"] or L["Off"], tone = on and "on" or "off", lit = on, switch = true })
    else
      addonTiles[2]:Set({ name = MC.NAME or "Mastercraft", desc = L["Known recipes and material costs for Crafts."],
        status = L["Not installed"], dim = true })
    end
    local bag = bagName()
    addonTiles[3]:Set({ name = bag or L["Bag add-on"], desc = L["Its Auction and Disenchant categories feed the mail helper."],
      status = bag and L["Found"] or L["Not installed"], tone = bag and "good" or nil, dim = not bag })
    addonsNote:SetText(L["Add-ons installed later are picked up by themselves (Settings > Integrations)."])
    layoutTiles(addonsF, addonTiles, addonsNote, addonsGo)
  end

  local function plural(n, one, many) return (n == 1 and one or many):format(n) end

  local function layoutData()
    local J = A.JImport
    local jt = { name = "Journalator", desc = L["Its auction history: sales, buys and failed auctions."] }
    if not J.Available() then
      jt.status, jt.dim = L["Not installed"], true
    else
      local st, count = page.jcount, nil
      if st == nil then count = L["Counting..."]
      elseif st == false then count = L["Count not available"]
      else
        local n = Setup.NewRecords(st)
        count = n > 0 and plural(n, L["%s new record"], L["%s new records"]) or ((st.dup or 0) > 0 and L["Already imported"] or L["Nothing to import"])
      end
      local usable = not (type(st) == "table" and Setup.NewRecords(st) == 0)
      local on = usable and state.imports.journalator
      jt.status, jt.tone, jt.lit, jt.switch, jt.count = on and L["On"] or L["Off"], on and "on" or "off", on, usable, count
      jt.dim = not usable
    end
    dataTiles[1]:Set(jt)
    local pt = { name = L["Posting history"], desc = L["The posts Auctionator remembers, as past postings."] }
    if not A.AuctionatorPosts.Available() then
      pt.status, pt.dim = L["Not installed"], true
    else
      local n = page.pcount or 0
      local on = n > 0 and state.imports.posting
      pt.status, pt.tone, pt.lit, pt.switch = on and L["On"] or L["Off"], on and "on" or "off", on, n > 0
      pt.count = n > 0 and plural(n, L["%s past post"], L["%s past posts"]) or L["Nothing to import"]
      pt.dim = n == 0
    end
    dataTiles[2]:Set(pt)
    page.dataSwitch = jt.switch or pt.switch
    dataTiles[3]:Set({ name = "TSM Accounting", desc = L["Paste a TSM Accounting CSV export. TSM itself is not needed."] })
    dataNote:SetText(L["Settings > Data & backups can undo the last import."])
    layoutTiles(dataF, dataTiles, dataNote, dataGo)
  end

  -- ## Start -----------------------------------------------------------------------
  local startF = stepFrame("start")
  local sumRows = {}
  local SUMMARY = {
    { key = "mode", label = L["Mode"], step = "mode",
      value = function() return A.Mode.Pro() and "Goblinomics" or L["Ledger"] end },
    { key = "ah", label = L["AH alt"], step = "alts", value = function() return MH.Alt(1) or L["Not yet"] end },
    { key = "de", label = L["Disenchanter"], step = "alts", value = function() return MH.Alt(2) or L["Not yet"] end },
    { key = "addons", label = L["Add-ons"], step = "addons", value = function()
        local out = {}
        if A.History.Available() then out[#out + 1] = "Auctionator" end
        if A.Mastercraft.Installed() and A.Mastercraft.Enabled() then out[#out + 1] = A.Mastercraft.NAME or "Mastercraft" end
        local bag = bagName()
        if bag then out[#out + 1] = bag end
        return #out > 0 and table.concat(out, ", ") or L["None found"]
      end },
    { key = "imports", label = L["Imports"], step = "data", value = function()
        local out = {}
        for _, it in ipairs(Setup.ImportList(state)) do out[#out + 1] = it.label end
        return #out > 0 and table.concat(out, ", ") or L["None"]
      end },
  }
  for i, d in ipairs(SUMMARY) do
    local r = CreateFrame("Frame", nil, startF)
    r:SetHeight(26)
    r.k = S.Label(r, d.label, C.muted)
    r.k:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.v = S.Text(r, S.FONT, "LEFT", C.text)
    r.v:SetPoint("LEFT", r, "LEFT", 110, 0)
    r.change = S.FitWidth(S.Button(r, L["Change"], 64, 20, function() page:Go(d.step) end), 64)
    r.change:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.v:SetPoint("RIGHT", r.change, "LEFT", -8, 0)
    r.div = S.Divider(r, C.border, 0.6)
    r.div:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    r.div:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
    r.d = d
    sumRows[i] = r
  end
  local goBox = box(startF)
  goBox:EnableMouse(false)
  local goDesc = wrapped(goBox, S.FONT_SMALL, C.muted)
  goDesc:SetPoint("TOPLEFT", goBox, "TOPLEFT", 14, -14)
  goDesc:SetPoint("RIGHT", goBox, "RIGHT", -14, 0)
  local goBtn = S.FitWidth(S.ActionButton(goBox, L["Open the Ledger"], 160, 28, function() page:Start() end), 160)
  goBtn:SetPoint("TOPLEFT", goDesc, "BOTTOMLEFT", 0, -12)
  local progress = {}
  for i = 1, #Setup.IMPORTS do
    local fs = wrapped(goBox, S.FONT_SMALL, C.text)
    fs:SetPoint("TOPLEFT", i == 1 and goBtn or progress[i - 1], "BOTTOMLEFT", 0, i == 1 and -10 or -4)
    fs:SetPoint("RIGHT", goBox, "RIGHT", -14, 0)
    progress[i] = fs
  end
  local startNote = S.Text(startF, S.FONT_SMALL, "LEFT", C.dim)
  startNote:SetText(L["Every option is in Settings  \194\183  /fal setup opens this again"])

  local function layoutStart()
    local W = math.max(300, startF:GetWidth() or 0)
    local left = math.floor(W * 0.55)
    local y, has = 0, {}
    for _, k in ipairs(steps) do has[k] = true end
    for _, r in ipairs(sumRows) do
      local show = has[r.d.step] -- Alts and Imports only when their step is shown
      r:SetShown(show)
      if show then
        r.v:SetText(r.d.value())
        r.change:SetShown(not page.running)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", startF, "TOPLEFT", 0, -y)
        r:SetWidth(left)
        y = y + 30
      end
    end
    local pro = A.Mode.Pro()
    local n = #Setup.ImportList(state)
    goDesc:SetText(page.running and L["Importing. The window can close; the imports go on."]
      or (n > 0 and (pro and L["Runs the imports, then opens Plan."] or L["Runs the imports, then opens the Ledger."])
        or (pro and L["Opens Plan."] or L["Opens the Ledger."])))
    goBtn:SetLabel(page.running and L["Close"] or (pro and L["Open Plan"] or L["Open the Ledger"]))
    for i, fs in ipairs(progress) do fs:SetText(page.lines[i] or "") end
    goBox:ClearAllPoints()
    goBox:SetPoint("TOPLEFT", startF, "TOPLEFT", left + 24, 0)
    goBox:SetPoint("TOPRIGHT", startF, "TOPRIGHT", 0, 0)
    local gh = 14 + height(goDesc, 12) + 12 + 28 + 14
    for i, fs in ipairs(progress) do if page.lines[i] then gh = gh + height(fs, 12) + 6 end end
    goBox:SetHeight(math.max(y, gh))
    startNote:ClearAllPoints()
    startNote:SetPoint("TOPLEFT", startF, "TOPLEFT", 0, -(math.max(y, gh) + 16))
  end

  -- ## flow --------------------------------------------------------------------------
  local function index(step) for i, k in ipairs(steps) do if k == step then return i end end end

  local function preview()
    page.pcount = Setup.PostingCount()
    Setup.ImportDefaults(state)
    page.jcount = nil
    if not A.JImport.Available() then return end
    local run = page.run
    A.JImport.Preview(function(st)
      if run ~= page.run then return end
      page.jcount = st or false
      if st and Setup.NewRecords(st) == 0 then state.imports.journalator = false end
      if page.step == "data" then page:Refresh() end
    end)
  end

  function page:Go(step)
    if not index(step) then step = "start" end
    if step == "data" and not state.seen.data then
      state.seen.data = true
      preview()
    end
    state.seen[step] = true
    self.step = step
    self:Refresh()
  end
  function page:Next() self:Go(steps[(index(self.step) or 0) + 1] or "start") end
  function page:Back()
    local i = index(self.step) or 1
    if i > 1 then self:Go(steps[i - 1]) end
  end

  function page:Begin()
    self.run = self.run + 1
    state, steps = Setup.NewState(), Setup.Steps()
    self.lines, self.running, self.jcount, self.pcount = {}, false, nil, nil
    self.active = true
    self.step = steps[1]
    state.seen[self.step] = true
  end

  function page:PickMode(pro)
    Setup.SetMode(pro)
    state.answered.mode = true
    self:Next()
  end
  function page:PickAlt(route, name)
    Setup.SetAlt(route, name)
    state.answered[route] = true
    self:Refresh()
  end
  function page:Usual()
    Setup.Usual(state)
    self:Go("start")
  end
  function page:Skip()
    self.active = false
    Setup.Skip()
    landing()()
  end
  function page:Copy(name)
    local ok, why = Setup.CopyFrom(name)
    if not ok then return A.Print(why) end
    self.active = false
    A.Print(L["copied the settings of profile %s."]:format(name))
    landing()()
  end
  function page:Start()
    if self.running then
      local w = UI.GetWindow and UI.GetWindow()
      if w then w:Hide() end
      return
    end
    local list, run, open = Setup.ImportList(state), self.run, landing()
    self.active = false
    self.lines = {}
    if #list == 0 then
      Setup.Finish(list)
      return open()
    end
    self.running = true
    self:Refresh()
    Setup.Finish(list, function(i, line)
      if run ~= self.run then return end
      self.lines[i] = line
      self:Refresh()
    end, function()
      if run ~= self.run then return end
      self.running = false
      if ctx.Current() == "setup" then open() end
    end)
  end

  -- Number keys pick a Mode card or answer the first open Alts row; every other key goes on to the game.
  function page:Key(n)
    if self.step == "mode" and MODES[n] then
      self:PickMode(MODES[n].pro)
      return true
    end
    if self.step == "alts" then
      local route = (not state.answered[1] and 1) or (not state.answered[2] and 2) or nil
      local shown = math.min(#alts, MAX_CHIPS)
      if route and n >= 1 and n <= shown then self:PickAlt(route, alts[n]); return true end
      if route and n == shown + 1 then self:PickAlt(route, nil); return true end
    end
    return false
  end
  f:SetScript("OnKeyDown", function(self, key)
    -- only while the mouse is on the window and no edit box has the keyboard: action-bar keys stay with the game
    local n = self:IsMouseOver() and not (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()) and tonumber(key)
    UI.SetPropagate(self, not (n and page:Key(n)))
  end)
  f:SetScript("OnShow", function(self) UI.SetKeyboard(self, true) end)
  -- Leaving setup by closing the window (or by a slash command opening another page) counts as Skip setup.
  f:SetScript("OnHide", function(self)
    UI.SetKeyboard(self, false)
    if not page.active then return end
    page.active = false
    Setup.Skip()
    if ctx.Current() == "setup" then landing()() end -- the window opens on its page next time
  end)

  function page:Refresh()
    if not A.DB.ready then return end
    local step = self.step
    for k, s in pairs(stepFrames) do s:SetShown(k == step) end
    layoutStops()
    local first = Setup.First()
    local name = A.Profiles.Active()
    if step == "mode" then
      if first then
        title:SetText(L["Welcome to Forever Auctionator Ledger"])
        sub:SetText(L["How should the window work? Click one."])
      else
        title:SetText(L["Setting up profile %s"]:format(name))
        sub:SetText(L["Records and prices are shared by every profile. Only the settings here are new. Click one."])
      end
      layoutMode()
    elseif step == "alts" then
      title:SetText(L["Alts for this profile"])
      sub:SetText(first and L["The characters the ledger has seen on this realm. Click one in each row."]
        or L["Which alts %s mails to. Click one in each row."]:format(name))
      layoutAlts()
    elseif step == "addons" then
      title:SetText(L["Add-ons"])
      sub:SetText(L["Add-ons the Ledger keeps reading from. Lit ones are on."])
      layoutAddons()
    elseif step == "data" then
      title:SetText(L["Past records"])
      sub:SetText(L["One-time imports into the Ledger. They run when you finish setup."])
      layoutData()
    else
      title:SetText(L["You're set"])
      sub:SetText(first and L["Every pick works now, no reload."]
        or L["Profile %s is ready. Records and prices are the same as on your other profiles."]:format(name))
      layoutStart()
    end
    local isFirst = index(step) == 1
    back:SetShown(not isFirst and not self.running)
    usual:SetShown(step ~= "start")
    skip:SetShown(not self.running and self.active and true or false)
    local h = HINTS[step]
    if (step == "addons" and not A.Mastercraft.Installed()) or (step == "data" and not self.dataSwitch) then h = nil end
    hint:SetText(h or "")
    hint:ClearAllPoints()
    hint:SetPoint("RIGHT", usual:IsShown() and usual or skip, "LEFT", -12, 0)
  end

  f:SetScript("OnSizeChanged", function() if f:IsVisible() then page:Refresh() end end)
  return page
end

-- Open the setup page from its first step (/fal setup, Run setup again, A.Profiles.CheckSetup).
function UI.OpenSetup()
  local w = UI.GetWindow()
  local page = w and w.view and w.view.pages.setup
  if not page then return end
  page:Begin()
  w.view:SetPage("setup")
  w:Show()
end

-- Leave setup without counting it as Skip (a restore brought setupDone back), returning to Settings > Data & backups,
-- where the reset was made.
function UI.CloseSetup()
  local w = UI.GetWindow()
  local view = w and w.view
  local page = view and rawget(view.pages, "setup") -- not built: nothing to close
  if not (page and page.active) then return end
  page.active = false
  if view.page == "setup" then UI.OpenSettings("data") end
end

-- A profile that has not been set up gets it a moment after login, once the window can open; in combat, once
-- combat ends.
local afterCombat = false
local function check()
  if not A.DB.ready then return end
  if InCombatLockdown and InCombatLockdown() then afterCombat = true; return end
  A.Profiles.CheckSetup()
end
A.Events.Register("PLAYER_LOGIN", function()
  if C_Timer and C_Timer.After then C_Timer.After(3, check) else check() end
end)
A.Events.Register("PLAYER_REGEN_ENABLED", function()
  if afterCombat then afterCombat = false; check() end
end)
