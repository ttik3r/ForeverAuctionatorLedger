-- The Level up page (FAL-587): the plan of Ledger/LevelUp.lua for one character's profession, in three columns. On the
-- left a rail of every character's professions (LU.Roster) over a section with a picker for one this character has not
-- learned (planned from skill 1); in the middle the route in three sections (FAL-638): a skill bar of the steps (one
-- colour per step, the same as its row's tick; hover a part for the step, click it to pick the step), one row per step,
-- and the recipes the route learns; on the right the picked step's materials
-- or the whole plan's (need, have, buy, cost). Over them the target (the cap buttons or a typed skill), the summary and
-- the plan's notes. Too narrow for the three (a small window, large text): the rail becomes a dropdown at the
-- left of the header and Route / Materials share one pane under two tabs. Put on (FAL) Level up puts the materials on the
-- Auctionator list on the player's press and keeps the route (LU.ListPlan); Replan drops the kept route and plans again.
-- Plans are cached per selection and target for one data version: a repaint never plans.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

-- the rail and the materials at the normal text size (they grow with the text), or this share of the page when wider
local RAIL_W, DETAIL_W, RAIL_SHARE, DETAIL_SHARE = 200, 300, 0.22, 0.28
local WIDE_W = 760 -- the least page width (at the normal text size) for the rail and the three columns
local GAP = 8
local PAD = 6
local BAR_H = 12
local LINE_SHARE, LEARN_SHARE = 0.1, 1 / 3 -- the route line's share of the route column; To learn's share of the rest
local PIN_HEAD = 6 -- the square head of a train pin, over the bar
local STATUS_TEX = "Interface\\TargetingFrame\\UI-StatusBar" -- the client's status bar fill, tinted per step
-- a step's colour on the skill bar and its row's tick: the skin's category colours in turn
local STEP_KEYS = { "catAh", "catTrade", "catQuest", "catVendor", "catMail", "catLoot", "catSpend", "catOther" }
local function stepColour(i) return C[STEP_KEYS[(i - 1) % #STEP_KEYS + 1]] or C.catOther end
-- the game's own skill-up colours: they mean the same in every skin
local SKILL = { orange = { 1, 0.5, 0.25 }, yellow = { 1, 0.82, 0.1 }, green = { 0.25, 0.75, 0.25 }, grey = { 0.5, 0.5, 0.5 } }
local COLOUR_TEXT = { orange = L["orange"], yellow = L["yellow"], green = L["green"], grey = L["grey"] }
local DROPPED_TEXT = { grey = L["grey there"], unusable = L["no price or skill-up colours"], unknown = L["no longer among your recipes"] }

local function textScale()
  local _, size = S.Fonts.base:GetFont()
  size = size or 12
  return size / math.max(1, size - (S.textOffset or 0))
end
local function fontH(font)
  local _, size = font:GetFont()
  return math.ceil(size or 12)
end
local function sn(char) return A.Inventory.ShortName(char) end
-- the character's short name in its class colour (MailHelper.ClassColor), as it is when the class is unknown
local function classSn(char)
  local c = A.MailHelper and A.MailHelper.ClassColor(char)
  return c and (c .. sn(char) .. "|r") or sn(char)
end
-- how a recipe to learn is had (LevelUp rec.learn.how), on a step and in the To learn list
local LEARN_TEXT = { trainer = L["Learn it at a trainer, once"], vendor = L["Buy the recipe from a vendor, once"],
  ah = L["Buy the recipe on the AH, once"] }
local WAY_TEXT = { trainer = L["Trainer"], vendor = L["Vendor"], ah = L["AH"] }
local WAY_MENU = { trainer = L["Trainer recipes"], vendor = L["Recipes vendors sell"], ah = L["Recipes on the AH"] }
local function coins(v) return U.CoinsShort(math.floor((v or 0) + 0.5)) end
-- net: below 0 the resale beats the cost, a profit
local function netText(v)
  if v and v < 0 then return S.Color("+" .. coins(-v), "green") end
  return coins(v)
end
local function craftsText(n) return (n == 1 and L["%d craft"] or L["%d crafts"]):format(n) end
-- A step's skill-up chance per craft (FAL-661): "60% to 35%" from its first point to its last, one number when both round
-- alike; nil for a step without one.
local function chanceText(st)
  if not st.chanceFrom then return nil end
  local a, b = math.floor(st.chanceFrom * 100 + 0.5), math.floor((st.chanceTo or st.chanceFrom) * 100 + 0.5)
  if a == b then return a .. "%" end
  return L["%d%% to %d%%"]:format(a, b)
end
local function chancePart(st)
  local t = chanceText(st)
  return t and L[", %s chance"]:format(t) or ""
end
local function spellIcon(id)
  local get = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
  if not (get and id) then return nil end
  local ok, tex = pcall(get, id)
  return ok and tex or nil
end
local function setStepIcon(icon, st)
  if st.itemID then icon:Set(st.itemID) else icon:SetPath(spellIcon(st.recipeID)) end
end
local function hasItems(res)
  for _, st in ipairs(res.steps) do if st.itemID then return true end end
  return false
end
local function keptRoute(res) return res and ((res.kept or 0) > 0 or res.keptT ~= nil) end
local function selId(s) return s.char .. "\1" .. s.key .. "\1" .. (s.fromOne and "1" or "0") end
local function hideTip() if GameTooltip then GameTooltip:Hide() end end

-- A pool of frames or font strings made by make(); Reset hides them all, Get shows the next one.
local function pool(make)
  local p = { n = 0, items = {} }
  function p:Get()
    self.n = self.n + 1
    local it = self.items[self.n]
    if not it then it = make(); self.items[self.n] = it end
    it:ClearAllPoints()
    it:Show()
    return it
  end
  function p:Reset()
    for _, it in ipairs(self.items) do it:Hide() end
    self.n = 0
  end
  return p
end

-- A scroll frame on host (its own frame: the indicator takes host's OnUpdate) with a child sized by the caller.
local function scroller(host)
  local sf = CreateFrame("ScrollFrame", nil, host)
  sf:EnableMouseWheel(true)
  local content = CreateFrame("Frame", nil, sf)
  content:SetSize(10, 10)
  sf:SetScrollChild(content)
  sf:SetScript("OnMouseWheel", function(self, d)
    local max = self:GetVerticalScrollRange() or 0
    self:SetVerticalScroll(math.max(0, math.min(max, (self:GetVerticalScroll() or 0) - d * 30)))
  end)
  sf.content = content
  sf.sync = S.ScrollIndicator(host, sf, content, 3)
  return sf
end

-- A panel with a header row: panel.head (a frame along its top), panel.body (the rest).
local function column(parent)
  local p = S.Panel(parent)
  p.head = CreateFrame("Frame", nil, p)
  p.head:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -4)
  p.head:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -4)
  p.body = CreateFrame("Frame", nil, p)
  p.body:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -4)
  p.body:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -PAD, PAD)
  return p
end

function UI.CreateLevelUpPage(parent, ctx)
  local LU = A.LevelUp
  local f = CreateFrame("Frame", nil, parent)
  local obj = { frame = f, targets = {}, cache = {}, step = 1, scope = "step", pane = "route", roster = {}, notLearned = {} }

  -- ## Header: [profession dropdown (narrow)] from <cur> to [target] 75 150 225 300 ... Replan, Put on (FAL) Level up
  local head = CreateFrame("Frame", nil, f)
  local profDrop = S.Dropdown(head, { width = 130, fit = true,
    items = function()
      local out = {}
      for _, ch in ipairs(obj.roster) do
        out[#out + 1] = { title = classSn(ch.char) .. (ch.me and " " .. L["(you)"] or "") }
        for _, p in ipairs(ch.profs) do
          local s = { char = ch.char, key = p.key, en = p.en, fromOne = p.fromOne }
          out[#out + 1] = { value = selId(s), sel = s,
            text = p.fromOne and L["%s from 1"]:format(p.key) or ("%s %d/%d"):format(p.key, p.cur, p.max or p.cur) }
        end
      end
      if #obj.notLearned > 0 then
        out[#out + 1] = { title = L["Not learned"] }
        for _, p in ipairs(obj.notLearned) do
          local s = { char = A.Util.Char(), key = p.key, en = p.en, fromOne = true }
          out[#out + 1] = { value = selId(s), sel = s, text = L["%s from 1"]:format(p.key) }
        end
      end
      if not obj.sel then table.insert(out, 1, { value = "", text = L["Pick a profession"] }) end
      return out
    end,
    get = function() return obj.sel and selId(obj.sel) or "" end,
    set = function(v) obj:SelectId(v) end })
  obj.profDrop = profDrop
  local fromFS = S.Text(head, S.FONT, "LEFT", C.muted)
  fromFS:SetText(L["from"])
  local curFS = S.Text(head, S.FONT, "LEFT", C.num)
  local toFS = S.Text(head, S.FONT, "LEFT", C.muted)
  toFS:SetText(L["to"])
  local box = S.SearchBox(head, "", nil, 0)
  box.edit:SetMaxLetters(3)
  if box.edit.SetNumeric then box.edit:SetNumeric(true) end
  local function commitTarget()
    local n = tonumber(box:GetText())
    if not (obj.sel and n and n >= 1) then return end
    n = math.floor(n)
    local id = selId(obj.sel)
    if obj.targets[id] == n and obj.res and obj.res.target == n then return end
    obj.targets[id] = n
    obj:Replan()
  end
  box.edit:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box.edit:HookScript("OnEditFocusLost", commitTarget)
  obj.targetBox = box
  local capBtns = {}
  for i, cap in ipairs(LU.CAPS) do
    capBtns[i] = S.FitWidth(S.Button(head, tostring(cap), 34, "compact", function()
      if not obj.sel then return end
      obj.targets[selId(obj.sel)] = cap
      obj:Replan()
    end), 34)
    capBtns[i].cap = cap
  end
  obj.capButtons = capBtns
  local listBtn = S.FitWidth(S.ActionButton(head, L["Put on (FAL) Level up"], 90, "compact", function() obj:ListPlan() end), 90)
  listBtn:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if not tip then return end
    tip:Title(self:GetText() or "")
    tip:Line(L["Put the materials still missing, minus what your characters hold, on the Auctionator list. The route is kept."], nil, true)
    tip:Show()
  end)
  listBtn:HookScript("OnLeave", hideTip)
  obj.listButton = listBtn
  local replanBtn = S.FitWidth(S.Button(head, L["Replan"], 60, "compact", function() obj:Replan(true) end), 60)
  replanBtn:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Title(L["Replan"]):Line(L["Drop the kept route and plan again at today's prices."], nil, true):Show() end
  end)
  replanBtn:HookScript("OnLeave", hideTip)
  obj.replanButton = replanBtn

  -- The ways the plans may learn recipes by (FAL-608: LevelUp.WAYS; the ones turned off are kept in the settings) and
  -- whose bags count: every character's, or this character's alone (the rail then lists only it). LU.PageOpts reads both.
  local function ways() return LU.PageOpts(A.DB.Get()).ways end
  local function mine() return LU.PageOpts(A.DB.Get()).mine end
  local function waysLabel()
    local on, names = ways(), {}
    for _, w in ipairs(LU.WAYS) do if on[w] then names[#names + 1] = WAY_TEXT[w] end end
    if #names == #LU.WAYS then return L["All recipes"] end
    if #names == 0 then return L["Known recipes"] end
    return L["Known + %s"]:format(table.concat(names, ", "))
  end
  local waysBtn
  waysBtn = S.FitWidth(S.Button(head, L["All recipes"], 80, "compact", function()
    UI.OpenMenu(waysBtn, function(_, root)
      root:CreateTitle(L["Plan with the recipes you know and"])
      for _, w in ipairs(LU.WAYS) do
        root:CreateCheckbox(WAY_MENU[w], function() return ways()[w] == true end, function()
          local cfg = UI.Settings()
          local off = cfg.levelUpWaysOff or {}
          off[w] = not off[w] or nil
          cfg.levelUpWaysOff = next(off) and off or nil
          obj:Replan()
        end)
      end
      root:CreateDivider()
      root:CreateButton(L["Only recipes I know"], function()
        local off = {}
        for _, w in ipairs(LU.WAYS) do off[w] = true end
        UI.Settings().levelUpWaysOff = off
        obj:Replan()
      end)
    end)
  end), 80)
  waysBtn:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then
      tip:Title(L["Recipes to learn"]):Line(L["A route may learn recipes you don't know yet, when that makes it cheaper or takes it higher. The price of each counts once, with its first step."], nil, true):Show()
    end
  end)
  waysBtn:HookScript("OnLeave", hideTip)
  obj.waysButton = waysBtn
  local charsDrop = S.Dropdown(head, { width = 110, fit = true,
    items = function() return { { value = "all", text = L["All characters"] }, { value = "me", text = L["This character"] } } end,
    get = function() return mine() and "me" or "all" end,
    set = function(v)
      UI.Settings().levelUpMine = v == "me" or nil
      obj:Refresh()
    end })
  obj.charsDrop = charsDrop

  -- ## Summary line, notes
  local sumFS = S.Text(f, S.FONT, "LEFT")
  sumFS:SetWordWrap(true)
  obj.summaryFS = sumFS
  local notes = pool(function()
    local fs = S.Text(f, S.FONT_SMALL, "LEFT", C.text)
    fs:SetWordWrap(true)
    return fs
  end)
  obj.notes = notes

  -- narrow: Route / Materials over one pane
  local tabRoute = S.FitWidth(S.Button(f, L["Route"], 80, "compact", function() obj.pane = "route"; obj:Paint() end), 80)
  local tabMats = S.FitWidth(S.Button(f, L["Materials"], 80, "compact", function() obj.pane = "mats"; obj:Paint() end), 80)
  obj.routeTab, obj.matsTab = tabRoute, tabMats

  -- ## Rail
  local rail = column(f)
  local railTitle = S.Heading(rail.head, L["Professions"], "section", { rule = false })
  railTitle:SetPoint("TOPLEFT", rail.head, "TOPLEFT", 0, 0)
  local railSF = scroller(rail)
  railSF:SetAllPoints(rail.body)
  local rc = railSF.content
  local railHeads = pool(function() return S.Text(rc, S.FONT, "LEFT", C.head) end)
  local railCaps = pool(function()
    local fs = S.Text(rc, S.FONT_SMALL, "LEFT", C.muted)
    fs:SetWordWrap(true)
    return fs
  end)
  -- a profession's row: its name, skill and a bar of it to its cap; click to plan it
  local function railRow(parent)
    local r = CreateFrame("Button", nil, parent)
    r.fill = r:CreateTexture(nil, "BACKGROUND")
    r.fill:SetAllPoints()
    S.SelectFill(r.fill)
    r.lit = r:CreateTexture(nil, "HIGHLIGHT")
    r.lit:SetAllPoints()
    r.lit:SetColorTexture(1, 1, 1, 0.05)
    r.name = S.Text(r, S.FONT, "LEFT")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -4)
    r.stat = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.stat:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -5)
    r.name:SetPoint("RIGHT", r.stat, "LEFT", -4, 0)
    r.bar = S.Bar(r, 80, 3)
    r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 4, 4)
    r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 4)
    r:SetScript("OnClick", function(self) obj:Select(self.sel) end)
    return r
  end
  local railRows = pool(function() return railRow(rc) end)
  obj.railRows = railRows
  local railEmpty = S.Text(rc, S.FONT_SMALL, "LEFT", C.muted)
  railEmpty:SetWordWrap(true)
  railEmpty:SetText(L["No skill seen yet: open a profession window once."])
  -- Not learned, its own section under the rail (FAL-638): the picker, then the picked one's row while it is not a
  -- profession in the rail
  local nlCol = column(f)
  local nlTitle = S.Heading(nlCol.head, L["Not learned"], "section", { rule = false })
  nlTitle:SetPoint("TOPLEFT", nlCol.head, "TOPLEFT", 0, 0)
  local nlRow = railRow(nlCol.body)
  obj.notLearnedRow = nlRow
  local nlDrop = S.Dropdown(nlCol.body, { width = 120,
    items = function()
      local out = { { value = "", text = L["Zero to Hero"] } }
      for _, p in ipairs(obj.notLearned) do out[#out + 1] = { value = p.key, text = p.key } end
      return out
    end,
    get = function()
      local s = obj.sel
      if s and s.fromOne and s.char == A.Util.Char() then
        for _, p in ipairs(obj.notLearned) do if p.key == s.key then return p.key end end
      end
      return ""
    end,
    set = function(v)
      for _, p in ipairs(obj.notLearned) do
        if p.key == v then return obj:Select({ char = A.Util.Char(), key = p.key, en = p.en, fromOne = true }) end
      end
    end })
  obj.notLearnedDrop = nlDrop

  -- ## Route, in three sections (FAL-638): the route line (its heading and the skill bar), the steps, To learn
  local route = column(f)
  local routeTitle = S.Heading(route.head, L["Route"], "section", { rule = false })
  routeTitle:SetPoint("TOPLEFT", route.head, "TOPLEFT", 0, 0)
  local routeCrafts = S.Text(route.head, S.FONT_SMALL, "RIGHT", C.muted)
  routeCrafts:SetPoint("TOPRIGHT", route.head, "TOPRIGHT", 0, -2)
  local steps = column(f)
  local stepsHead = S.Label(steps.head, L["Steps"])
  stepsHead:SetPoint("LEFT", steps.head, "LEFT", 0, 0)
  local routeSF = scroller(steps)
  routeSF:SetAllPoints(steps.body)
  local roc = routeSF.content
  local function stepTip(owner, st, anchor)
    local tip = S.Tip(owner, anchor or "ANCHOR_RIGHT")
    if not tip then return end
    tip:Title(st.name or "")
    tip:Line(L["%s, skill %d to %d, %s at %d"]:format(craftsText(st.crafts), st.from, st.to, COLOUR_TEXT[st.colour] or st.colour, st.from))
    if st.chanceFrom then tip:Data(L["Skill-up chance"], chanceText(st)) end
    if st.train then tip:Line(LU.TrainText(st.train) .. ": " .. L["your cap stops you there until you do"], "red", true) end
    tip:Data(L["Cost"], coins(st.gross))
    if st.learnFirst then tip:Data(LEARN_TEXT[st.learn.how], st.learn.cost and coins(st.learn.cost) or "?") end
    if st.itemID then
      tip:Data(L["Resale"], coins(st.credit))
      if st.ahUnits then tip:Line(L["%d at the AH, %d to a vendor"]:format(st.ahUnits or 0, st.vendorUnits or 0), "dim") end
      tip:Data(L["Net"], netText(st.net))
    else
      tip:Line(L["An enchant makes no item: no resale."], "dim", true)
    end
    if st.kept then tip:Line(L["Kept: on the route you put on the list, crafted here even when another recipe got cheaper."], "gold", true) end
    if st.estimate then tip:Line(L["Estimate: its colours above your skill are guessed until you get there."], "orange", true) end
    tip:Show()
  end
  local rungs = pool(function()
    local r = CreateFrame("Button", nil, roc)
    r.fill = r:CreateTexture(nil, "BACKGROUND")
    r.fill:SetAllPoints()
    S.SelectFill(r.fill)
    r.lit = r:CreateTexture(nil, "HIGHLIGHT")
    r.lit:SetAllPoints()
    r.lit:SetColorTexture(1, 1, 1, 0.05)
    r.lv = S.Text(r, S.FONT, "LEFT", C.num)
    r.lv:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -5)
    r.lvTo = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.lvTo:SetPoint("TOPLEFT", r.lv, "BOTTOMLEFT", 0, -2)
    r.tick = r:CreateTexture(nil, "ARTWORK")
    r.tick:SetWidth(3)
    r.icon = S.Icon(r, 16)
    r.net = S.Text(r, S.FONT, "RIGHT")
    r.net:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -5)
    r.netLab = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.netLab:SetPoint("TOPRIGHT", r.net, "BOTTOMRIGHT", 0, -2)
    r.name = S.Text(r, S.FONT, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.name:SetPoint("RIGHT", r.net, "LEFT", -6, 0)
    r.sub = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.sub:SetPoint("TOPLEFT", r.icon, "BOTTOMLEFT", 0, -3)
    r.sub:SetPoint("RIGHT", r.netLab, "LEFT", -6, 0)
    r:SetScript("OnClick", function(self)
      if not self.i then return end
      obj.step, obj.scope = self.i, "step"
      obj:Paint()
    end)
    r:SetScript("OnEnter", function(self) if self.st then stepTip(self, self.st) end end)
    r:SetScript("OnLeave", hideTip)
    return r
  end)
  -- the skill bar at the top of the route: a recessed track with one part per step (hover for the step, click to pick it:
  -- its row lights up), a pin at each skill the route trains the next rank at (FAL-618), its rank over the bar
  local bar = CreateFrame("Frame", nil, route)
  bar.track = bar:CreateTexture(nil, "BACKGROUND")
  bar.track:SetAllPoints()
  S.SetColor(bar.track, { 0, 0, 0 }, 0.5)
  bar.edge = {}
  for i, pt in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local e = bar:CreateTexture(nil, "BORDER")
    e:SetPoint(pt[1], bar, pt[1], 0, 0)
    e:SetPoint(pt[2], bar, pt[2], 0, 0)
    if i <= 2 then e:SetHeight(1) else e:SetWidth(1) end
    S.SetColor(e, C.border, 1)
    bar.edge[i] = e
  end
  obj.skillBar = bar
  local segs = pool(function()
    local t = CreateFrame("Button", nil, bar)
    t:SetHitRectInsets(0, 0, -4, -4)
    t.fill = t:CreateTexture(nil, "ARTWORK")
    t.fill:SetAllPoints()
    t.gloss = t:CreateTexture(nil, "ARTWORK", nil, 1) -- a light top half: the fill reads as a raised bar
    t.gloss:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0)
    t.gloss:SetPoint("TOPRIGHT", t, "TOPRIGHT", 0, 0)
    t.gloss:SetHeight(math.floor((BAR_H - 2) / 2))
    t.gloss:SetColorTexture(1, 1, 1, 1)
    local ok = t.gloss.SetGradient and CreateColor
      and pcall(t.gloss.SetGradient, t.gloss, "VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.22))
    if not ok then t.gloss:SetColorTexture(1, 1, 1, 0.1) end
    t.top = t:CreateTexture(nil, "OVERLAY")
    t.top:SetHeight(2)
    t.top:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0)
    t.top:SetPoint("TOPRIGHT", t, "TOPRIGHT", 0, 0)
    t.lit = t:CreateTexture(nil, "HIGHLIGHT")
    t.lit:SetAllPoints()
    t.lit:SetColorTexture(1, 1, 1, 0.25)
    t:SetScript("OnEnter", function(self)
      if not self.st then return end
      stepTip(self, self.st, "ANCHOR_BOTTOM")
      local r = rungs.items[self.i]
      if r and r:IsShown() then r:LockHighlight() end
    end)
    t:SetScript("OnLeave", function(self)
      hideTip()
      local r = rungs.items[self.i]
      if r then r:UnlockHighlight() end
    end)
    t:SetScript("OnClick", function(self)
      obj.step, obj.scope = self.i, "step"
      obj:Paint()
    end)
    return t
  end)
  obj.skillSegs = segs
  local ticks = pool(function() return S.Text(route, S.FONT_SMALL, "CENTER", C.muted) end)
  -- a train pin: a line through the bar under a square head with a dark rim, over the step parts; hover says why and
  -- names the nearest trainer that teaches the rank, a click sets a waypoint to it (FAL-619)
  local function trainerAt(r)
    local zone = A.Trainers.ZoneName(r[8])
    return zone and r[2] .. ", " .. zone or r[2]
  end
  local pins = pool(function()
    local p = CreateFrame("Button", nil, bar)
    p:SetFrameLevel(bar:GetFrameLevel() + 5)
    p:SetSize(PIN_HEAD + 4, BAR_H + PIN_HEAD + 3)
    p.line = p:CreateTexture(nil, "ARTWORK")
    p.line:SetWidth(2)
    p.line:SetPoint("BOTTOM", p, "BOTTOM", 0, 0)
    p.line:SetHeight(BAR_H + 1)
    p.rim = p:CreateTexture(nil, "BORDER")
    p.rim:SetSize(PIN_HEAD + 2, PIN_HEAD + 2)
    p.rim:SetPoint("TOP", p, "TOP", 0, 0)
    p.rim:SetColorTexture(0, 0, 0, 0.85)
    p.head = p:CreateTexture(nil, "ARTWORK")
    p.head:SetSize(PIN_HEAD, PIN_HEAD)
    p.head:SetPoint("CENTER", p.rim, "CENTER", 0, 0)
    p:SetScript("OnEnter", function(self)
      local tip = S.Tip(self, "ANCHOR_TOP")
      if not tip then return end
      tip:Title(LU.RANKS[self.skill] or tostring(self.skill))
      tip:Line(LU.TrainText(self.skill) .. ": " .. L["your cap stops you there until you do"], nil, true)
      local r, near = A.Trainers.Find(self.en, self.skill)
      if r then
        tip:Data(near and L["Nearest trainer"] or L["A trainer"], trainerAt(r))
        tip:Line(L["Click to set a waypoint there."], "dim", true)
      else
        tip:Line(L["No trainer known for this rank yet."], "dim", true)
      end
      tip:Show()
    end)
    p:SetScript("OnLeave", hideTip)
    p:SetScript("OnClick", function(self)
      local how, r = A.Trainers.Guide(self.en, self.skill)
      if not how then A.Print(L["No trainer known for this rank yet."]); return end
      local where = trainerAt(r)
      if how == "arrow" then A.Print(L["Waypoint: Polestar's arrow to %s."]:format(where))
      elseif how == "pin" then A.Print(L["Waypoint: map pin on %s."]:format(where))
      else A.Print(L["Couldn't set a waypoint. The trainer is %s."]:format(where)) end
    end)
    return p
  end)
  obj.trainPins = pins
  local ranks = pool(function() return S.Text(route, S.FONT_SMALL, "CENTER", C.gold) end)

  -- ## To learn, the route column's last section (FAL-608, FAL-638): each recipe the route learns, where to get it and
  -- its price, scrolling on its own
  local function whereOf(lr, full)
    local RS = A.RecipeSources
    if lr.how == "trainer" then return L["Taught by a profession trainer"] end
    if lr.how == "ah" then return L["On the AH"] end
    local row = RS and lr.recipeItem and RS.Get(A.DB.Get(), lr.recipeItem)
    if not row then return L["Sold by %s"]:format(L["a vendor"]) end
    return (full and RS.WhereText or RS.SourceText)(row)
  end
  local learnCol = column(f)
  local learnHead = S.Label(learnCol.head, "")
  learnHead:SetPoint("LEFT", learnCol.head, "LEFT", 0, 0)
  local learnTotal = S.Text(learnCol.head, S.FONT_SMALL, "RIGHT", C.muted)
  learnTotal:SetPoint("RIGHT", learnCol.head, "RIGHT", 0, 0)
  learnHead:SetPoint("RIGHT", learnTotal, "LEFT", -6, 0)
  local learnSF = scroller(learnCol)
  learnSF:SetAllPoints(learnCol.body)
  local loc = learnSF.content
  local learnRows = pool(function()
    local r = CreateFrame("Button", nil, loc)
    r.lit = r:CreateTexture(nil, "HIGHLIGHT")
    r.lit:SetAllPoints()
    r.lit:SetColorTexture(1, 1, 1, 0.05)
    r.icon = S.Icon(r, 16)
    r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -5)
    r.cost = S.Text(r, S.FONT, "RIGHT")
    r.cost:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -5)
    r.name = S.Text(r, S.FONT, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.name:SetPoint("RIGHT", r.cost, "LEFT", -6, 0)
    r.sub = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.sub:SetPoint("TOPLEFT", r.icon, "BOTTOMLEFT", 0, -3)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.sub:SetWordWrap(true) -- a long where (a vendor's name and zone) takes a second line: paintLearn grows the row
    r:SetScript("OnEnter", function(self)
      local lr = self.lr
      local tip = lr and S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      tip:Title(lr.name or "")
      tip:Line(L["Used from skill %d on this route."]:format(lr.at))
      tip:Line(whereOf(lr, true), nil, true)
      if lr.classic then tip:Line(L["(Classic data: not checked in Forever)"], "dim", true) end
      tip:Data(LEARN_TEXT[lr.how], lr.cost and coins(lr.cost) or "?")
      if not lr.cost then tip:Line(L["The trainer's fee is not known: SkillUp Forever gives it."], "dim", true) end
      tip:Show()
    end)
    r:SetScript("OnLeave", hideTip)
    return r
  end)
  obj.learnRows = learnRows
  -- the To learn rows, w wide, and the section's heading and total
  local function paintLearn(w, res)
    learnRows:Reset()
    loc:SetWidth(w)
    local list = res.learn or {}
    local fh, fs = fontH(S.Fonts.base), fontH(S.Fonts.small)
    learnHead:SetText(((#list == 1 and L["To learn, %d recipe"]) or L["To learn, %d recipes"]):format(#list):upper())
    local total = 0
    local unknown = false
    for _, lr in ipairs(list) do total = total + (lr.cost or 0); unknown = unknown or not lr.cost end
    learnTotal:SetText((total > 0 or not unknown) and coins(total) .. (unknown and " + ?" or "") or "?")
    local y = 0
    local rh = fh + fs + 14
    for _, lr in ipairs(list) do
      local r = learnRows:Get()
      r.lr = lr
      r:SetPoint("TOPLEFT", loc, "TOPLEFT", 0, -y)
      r:SetSize(w, rh)
      if lr.recipeItem then r.icon:Set(lr.recipeItem) elseif lr.itemID then r.icon:Set(lr.itemID) else r.icon:SetPath(spellIcon(lr.recipeID)) end
      r.name:SetText(lr.name or "")
      r.cost:SetText(lr.cost and coins(lr.cost) or S.Color("?", "dim"))
      r.sub:SetText(L["skill %d · %s"]:format(lr.at, whereOf(lr)))
      local h = rh
      if (r.sub:GetUnboundedStringWidth() or 0) > (r.sub:GetWidth() or 0) then
        h = fh + math.ceil(r.sub:GetStringHeight() or fs) + 14
        r:SetHeight(h)
      end
      y = y + h + 1
    end
    loc:SetHeight(math.max(1, y))
  end
  obj.rungs = rungs
  obj.railColumn, obj.notLearnedColumn, obj.routeSections = rail, nlCol, { route, steps, learnCol }

  -- ## Detail: This step / Whole plan
  local detail = column(f)
  obj.detailColumn = detail
  local stepBtn = S.FitWidth(S.Button(detail.head, L["This step"], 70, "compact", function() obj.scope = "step"; obj:Paint() end), 70)
  stepBtn:SetPoint("TOPLEFT", detail.head, "TOPLEFT", 0, 0)
  local planBtn = S.FitWidth(S.Button(detail.head, L["Whole plan"], 70, "compact", function() obj.scope = "plan"; obj:Paint() end), 70)
  planBtn:SetPoint("LEFT", stepBtn, "RIGHT", 4, 0)
  obj.stepButton, obj.planButton = stepBtn, planBtn
  local buyFS = S.Text(detail.head, S.FONT_SMALL, "RIGHT", C.muted)
  buyFS:SetPoint("RIGHT", detail.head, "RIGHT", 0, 0)
  buyFS:SetPoint("TOP", stepBtn, "TOP", 0, 0)
  buyFS:SetPoint("BOTTOM", stepBtn, "BOTTOM", 0, 0)
  local foot = CreateFrame("Frame", nil, detail)
  foot:SetPoint("BOTTOMLEFT", detail.body, "BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", detail.body, "BOTTOMRIGHT", 0, 0)
  local totL = S.Text(foot, S.FONT, "LEFT")
  local totR = S.Text(foot, S.FONT, "RIGHT")
  local hint = S.Text(foot, S.FONT_SMALL, "LEFT", C.dim)
  hint:SetWordWrap(true)
  obj.totalFS = totL
  local area = CreateFrame("Frame", nil, detail) -- above the footer
  area:SetPoint("TOPLEFT", detail.body, "TOPLEFT", 0, 0)
  area:SetPoint("RIGHT", detail.body, "RIGHT", 0, 0)
  area:SetPoint("BOTTOM", foot, "TOP", 0, 4)
  local stepSF = scroller(area)
  stepSF:SetAllPoints(area)
  local sc = stepSF.content
  local dIcon = S.Icon(sc, 18)
  local dName = S.Text(sc, S.FONT, "LEFT", C.head)
  local dSub = S.Text(sc, S.FONT_SMALL, "LEFT", C.muted)
  dSub:SetWordWrap(true)
  local labels = pool(function() return S.Label(sc, "") end)
  local lines = pool(function()
    local l = CreateFrame("Frame", nil, sc)
    l.icon = S.Icon(l, 14)
    l.icon:SetPoint("LEFT", l, "LEFT", 0, 0)
    l.right = S.Text(l, S.FONT_SMALL, "RIGHT")
    l.right:SetPoint("RIGHT", l, "RIGHT", 0, 0)
    l.left = S.Text(l, S.FONT_SMALL, "LEFT")
    l.left:SetPoint("RIGHT", l.right, "LEFT", -6, 0)
    return l
  end)
  obj.detailLines = lines

  -- the whole plan's materials: need, have, buy, cost
  local function haveText(d)
    local g = d.g
    local have = math.min(g.held or 0, g.want or 0)
    if have <= 0 then return S.Color("-", "dim") end
    if (g.reserved or 0) > 0 then return S.Color(tostring(have), "orange") end
    if (g.here or 0) < have then return S.Color(tostring(have), "muted") end
    return tostring(have)
  end
  local mo = { id = "levelup.mats", rowH = 20, sortKey = "cost", sortAsc = false, emptyText = L["No materials."] }
  mo.onSort = function()
    local list = obj.matsList
    A.Query.Sort(list.rows or {}, list.sortKey, list.sortAsc)
    list:SetRows(list.rows or {})
  end
  mo.onTooltip = function(d, gt)
    local tip, g, res = S.TipOn(gt), d.g, obj.res
    if not res then return end
    tip:Line(L["The plan needs %d"]:format(g.want or 0))
    if (g.here or 0) > 0 then tip:Data(sn(res.char), tostring(g.here)) end
    for _, a in ipairs(g.away or {}) do
      tip:Data(L["%s, mail it to %s"]:format(sn(a.char), sn(res.char)), tostring(a.n))
    end
    for _, rb in ipairs(res.reservedBy or {}) do
      local n = rb.items and rb.items[g.itemID]
      if n and n > 0 then tip:Data(L["Counted by %s's %s route"]:format(sn(rb.char), rb.prof), tostring(n), "orange") end
    end
    tip:Data(L["AH %s each"]:format(d.each and coins(d.each) or "-"), g.need > 0 and L["buy %d"]:format(g.need) or L["all held"])
    if g.need > 0 then tip:Data(L["Cost"], d.cost and coins(d.cost) or "-") end
  end
  local mats = UI.CreateList(area, {
    { key = "name", title = L["Material"], weight = 50, kind = "item", firstAsc = true },
    { key = "want", title = L["Need"], width = 40, align = "RIGHT", text = function(d) return tostring(d.want) end },
    { key = "have", title = L["Have"], width = 40, align = "RIGHT", text = haveText },
    { key = "need", title = L["Buy"], width = 40, align = "RIGHT",
      text = function(d) return d.need > 0 and tostring(d.need) or S.Color(L["ok"], "green") end },
    { key = "cost", title = L["Cost"], width = 56, align = "RIGHT", drop = 1,
      text = function(d) return d.need > 0 and (d.cost and coins(d.cost) or S.Color("-", "dim")) or "" end },
  }, mo)
  mats.frame:SetAllPoints(area)
  obj.matsList = mats

  -- no plan, or nothing to pick
  local emptyArea = CreateFrame("Frame", nil, f)
  local empty = S.Empty(f, emptyArea)
  obj.empty = empty

  local footFS = S.Text(f, S.FONT_SMALL, "RIGHT", C.dim)
  obj.footFS = footFS

  -- ## Selection and plans

  -- What a plan reads besides the selection: the data, the bags/bank/mail, the AH prices and the kept routes.
  local function stamp()
    return table.concat({ A.Data.version, A.Inventory.Stamp(), A.History and A.History.Stamp() or 0, LU.rev }, "|")
  end

  -- The target of the selection: the one typed or clicked, else the end of its kept route when the skill is below it
  -- (the route the list was filled for), else none (planOne's default: the cap, or LU.FROM_ONE_TARGET from 1).
  local function targetOf(s)
    local t = obj.targets[selId(s)]
    if t then return t end
    local db = A.DB.Get()
    local saved = LU.SavedPlan(db, s.char, s.key)
    local _, e = LU.Skill(db, s.char, s.key)
    local to = saved and saved[#saved].to
    if to and to > (tonumber(e and e.cur) or 1) then return to end
  end

  -- The plan for the selection at its target, cached while stamp() holds (Replan(true) plans again). A plan can change
  -- the kept routes (it drops a passed one, cuts one at a let-go step), so the stamp is read after it.
  local function plan(replan)
    local s = obj.sel
    if not s then return nil end
    if obj.cacheV ~= stamp() then obj.cache = {} end
    local t = targetOf(s)
    local opts = LU.PageOpts(A.DB.Get())
    local wk = {}
    for _, w in ipairs(LU.WAYS) do if opts.ways[w] then wk[#wk + 1] = w end end
    local ck = selId(s) .. "\1" .. tostring(t) .. "\1" .. table.concat(wk, ",") .. "\1" .. tostring(opts.mine)
    local hit = obj.cache[ck]
    if hit and not replan then return hit.res, hit.err end
    local res, err = LU.ForChar(A.DB.Get(), t, s.key, time(), s.en, replan and true or false, s.char, opts)
    local v = stamp()
    if v ~= obj.cacheV then obj.cache, obj.cacheV = {}, v end
    obj.cache[ck] = { res = res, err = err }
    return res, err
  end

  -- replan: the player's Replan press. Dropping a kept route takes its reagents off the list (LU.SyncList).
  function obj:Replan(replan)
    self.res, self.err = plan(replan)
    if replan and self.res and self.res.replanned then
      local n, err, _, skipped = LU.SyncList(A.DB.Get(), time())
      A.Print(LU.ListText(n, err, skipped))
    end
    local n = self.res and #self.res.steps or 0
    if self.step > n then self.step = 1 end
    self:Paint()
  end

  function obj:Select(s)
    if not s then return end
    if not (self.sel and selId(self.sel) == selId(s)) then self.step, self.revealSel = 1, true end
    self.sel = s
    self:Replan()
  end

  function obj:SelectId(v)
    if v == "" then return end
    local s = {}
    s.char, s.key, s.fromOne = v:match("^(.-)\1(.-)\1(%d)$")
    if not s.char then return end
    s.fromOne = s.fromOne == "1"
    for _, ch in ipairs(self.roster) do
      for _, p in ipairs(ch.profs) do if ch.char == s.char and p.key == s.key then s.en = p.en end end
    end
    for _, p in ipairs(self.notLearned) do if p.key == s.key then s.en = s.en or p.en end end
    self:Select(s)
  end

  function obj:ListPlan()
    local res = self.res
    if not (res and #res.steps > 0) then return end
    local n, err, _, skipped = LU.ListPlan(A.DB.Get(), res, time())
    A.Print(LU.ListText(n, err, skipped))
    self:Refresh()
  end

  -- the selection after the roster changed: kept when it is still there, else my last seen profession, else the first
  local function pickSelection()
    local db, me = A.DB.Get(), A.Util.Char()
    local s = obj.sel
    if s then
      for _, ch in ipairs(obj.roster) do
        for _, p in ipairs(ch.profs) do if ch.char == s.char and p.key == s.key then return s end end
      end
      if s.fromOne and s.char == me then
        for _, p in ipairs(obj.notLearned) do if p.key == s.key then return s end end
      end
    end
    local last = LU.Skill(db, me)
    for _, ch in ipairs(obj.roster) do
      for _, p in ipairs(ch.profs) do
        if ch.me and p.key == last then return { char = ch.char, key = p.key, en = p.en, fromOne = p.fromOne } end
      end
    end
    local ch = obj.roster[1]
    local p = ch and ch.profs[1]
    if p then return { char = ch.char, key = p.key, en = p.en, fromOne = p.fromOne } end
    return nil
  end

  -- ## Painting

  local function noPlan(res)
    return not res or res.why ~= nil or res.reached or #res.steps == 0
  end

  local function noteLines(res)
    local out = {}
    local db, me = A.DB.Get(), A.Util.Char()
    local who = sn(res.char)
    local kept = keptRoute(res)
    if res.char ~= me and not res.fromOne then
      out[#out + 1] = L["Planned for %s, from %s's skill (%d): craft it on %s."]:format(who, who, res.from, who)
        .. (kept and " " .. L["The route is kept for %s."]:format(who) or "")
    end
    if res.fromOne then
      out[#out + 1] = L["%s doesn't have %s: the plan starts at skill 1, on the recipes learned with it and the ones to learn."]:format(who, res.prof or res.key)
    end
    local vs = res.vsKnown
    if vs then
      local n = #(res.learn or {})
      if vs.to < res.to then
        out[#out + 1] = (n == 1 and L["Learning %d recipe takes the plan to %d: the ones you know stop at %d."]
          or L["Learning %d recipes takes the plan to %d: the ones you know stop at %d."]):format(n, res.to, vs.to)
      else
        -- a recipe with no price (a trainer fee nobody gave) is not in the net: the saving is at most this
        local unknown = false
        for _, lr in ipairs(res.learn or {}) do unknown = unknown or lr.cost == nil end
        local fmt = unknown and (n == 1 and L["Learning %d recipe saves up to %s over the ones you know: its price isn't known."]
          or L["Learning %d recipes saves up to %s over the ones you know: a price isn't known."])
          or (n == 1 and L["Learning %d recipe saves %s over the ones you know."] or L["Learning %d recipes saves %s over the ones you know."])
        out[#out + 1] = fmt:format(n, coins(vs.net - res.net))
      end
    end
    if res.replanned then out[#out + 1] = L["Kept route dropped: planned again at today's prices."] end
    if res.passed then out[#out + 1] = L["Your skill passed the kept route: its materials stay on \"%s\" until you update the list."]:format(LU.LIST_NAME) end
    if res.dropped then
      out[#out + 1] = L["%s left the kept route at %d (%s): planned again from there."]:format(res.dropped.name, res.dropped.at,
        DROPPED_TEXT[res.dropped.why] or res.dropped.why)
    end
    if (res.kept or 0) > 0 then
      local saved = LU.SavedPlan(db, res.char, res.key)
      local since = saved and saved[1] and saved[1].from
      if res.keptT and since and since < res.from then
        out[#out + 1] = L["Kept: the route you put on the list on %s, from %d. You are at %d: the crafts done dropped off. Replan plans again at today's prices."]:format(
          date("%d %b", res.keptT), since, res.from)
      elseif res.keptT then
        out[#out + 1] = L["Kept: the route you put on the list on %s. Replan plans again at today's prices."]:format(date("%d %b", res.keptT))
      else
        out[#out + 1] = L["Kept: the route whose materials you put on the list. Replan plans again at today's prices."]
      end
    end
    for _, rb in ipairs(res.reservedBy or {}) do
      local items = {}
      for id, n in pairs(rb.items or {}) do items[#items + 1] = { id = id, n = n } end
      table.sort(items, function(a, b) return a.id < b.id end)
      local parts = {}
      for i, it in ipairs(items) do parts[i] = ("%s %d"):format(A.Market.NameOf(it.id) or ("#" .. it.id), it.n) end
      if #parts > 0 then
        out[#out + 1] = L["Have leaves out what %s's %s route counts, as it went on the list first: %s."]:format(sn(rb.char), rb.prof,
          table.concat(parts, ", "))
      end
    end
    if res.stuckAt and #res.steps > 0 then
      out[#out + 1] = L["No recipe gives skill-ups at %d: learn more %s recipes to plan past it."]:format(res.stuckAt, res.prof or res.key)
    end
    if #(res.train or {}) > 0 then
      out[#out + 1] = L["Train at %s on the way: your cap stops the climb there until you do."]:format(LU.TrainList(res.train))
    end
    return out
  end

  local function summaryText(res)
    local parts = { S.Color(L["%s %d to %d"]:format(res.prof or res.key or "", res.from, res.to), "head"),
      L["for %s"]:format(sn(res.char)), L["Cost %s"]:format(coins(res.gross)) }
    if hasItems(res) then
      parts[#parts + 1] = L["Resale %s"]:format(coins(res.credit))
      parts[#parts + 1] = L["Net %s"]:format(netText(res.net))
    end
    local n = 0
    for _, st in ipairs(res.steps) do n = n + st.crafts end
    parts[#parts + 1] = craftsText(n)
    if (res.fees or 0) > 0 then parts[#parts + 1] = L["incl. recipes %s"]:format(coins(res.fees)) end
    if res.estimate then parts[#parts + 1] = S.Color(L["estimate"], "orange") end
    return table.concat(parts, "   ")
  end

  -- the header row; returns its height
  local function paintHead(W, narrow, res)
    local h = math.max(S.Compact("barH"), S.theme.btnH or 22)
    head:ClearAllPoints()
    head:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    head:SetHeight(h)
    local x = 0
    profDrop.frame:SetShown(narrow)
    if narrow then
      profDrop.Update()
      profDrop.frame:ClearAllPoints()
      profDrop.frame:SetPoint("LEFT", head, "LEFT", 0, 0)
      x = profDrop.frame:GetWidth() + GAP
    end
    local planned = res and not res.why
    for _, w in ipairs({ fromFS, curFS, toFS, box }) do w:SetShown(planned and true or false) end
    for _, b in ipairs(capBtns) do b:Hide() end
    local canList = res and not noPlan(res)
    listBtn:SetShown(canList and true or false)
    replanBtn:SetShown(canList and keptRoute(res) and true or false)
    if canList then
      local kept = keptRoute(res)
      listBtn:SetLabel(narrow and (kept and L["Update list"] or L["Put on list"])
        or (kept and L["Update (FAL) Level up"] or L["Put on (FAL) Level up"]))
      listBtn:ClearAllPoints()
      listBtn:SetPoint("RIGHT", head, "RIGHT", 0, 0)
      replanBtn:ClearAllPoints()
      replanBtn:SetPoint("RIGHT", listBtn, "LEFT", -4, 0)
    end
    local edge = x -- where the left part of the row ends
    if planned then
      fromFS:ClearAllPoints(); fromFS:SetPoint("LEFT", head, "LEFT", x, 0)
      curFS:SetText(tostring(res.from))
      curFS:ClearAllPoints(); curFS:SetPoint("LEFT", fromFS, "RIGHT", 4, 0)
      toFS:ClearAllPoints(); toFS:SetPoint("LEFT", curFS, "RIGHT", 6, 0)
      box:ClearAllPoints(); box:SetPoint("LEFT", toFS, "RIGHT", 6, 0)
      box:SetWidth(math.ceil(58 * textScale()))
      if not box.edit:HasFocus() then box:SetText(tostring(res.target or "")) end
      edge = math.ceil(fromFS:GetStringWidth() + curFS:GetStringWidth() + toFS:GetStringWidth()) + 16 + box:GetWidth() + x
    end
    -- the recipe ways and the characters, left of the list buttons; on a second row when the first has no room for them
    local showWays = A.Modules.On("recipes")
    waysBtn:SetShown(showWays and true or false)
    if showWays then waysBtn:SetLabel(waysLabel()) end
    charsDrop.Update()
    local anchor = replanBtn:IsShown() and replanBtn or listBtn:IsShown() and listBtn or nil
    local listW = anchor and (listBtn:GetWidth() + (replanBtn:IsShown() and replanBtn:GetWidth() + 4 or 0) + 8) or 0
    local ctlW = charsDrop.frame:GetWidth() + (showWays and waysBtn:GetWidth() + 4 or 0)
    local second = W - listW - ctlW < edge + 8
    charsDrop.frame:ClearAllPoints()
    if second then charsDrop.frame:SetPoint("TOPRIGHT", head, "TOPRIGHT", 0, -(h + 4))
    elseif anchor then charsDrop.frame:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
    else charsDrop.frame:SetPoint("RIGHT", head, "RIGHT", 0, 0) end
    waysBtn:ClearAllPoints()
    waysBtn:SetPoint("RIGHT", charsDrop.frame, "LEFT", -4, 0)
    local rowH = second and 2 * h + 4 or h
    if not planned then return rowH end
    -- every cap from where the plan starts: past the trainer cap the plan trains the ranks on the way (FAL-618)
    local right = W - listW - (second and 0 or ctlW + 8)
    local prev, used, full = box, edge, false
    for _, b in ipairs(capBtns) do
      if b.cap >= res.from then
        local gap = prev == box and 8 or 3
        -- the cap buttons give way to the buttons at the right when the row is too narrow for both (largest text)
        if not full and used + gap + b:GetWidth() <= right - 4 then
          b:ClearAllPoints()
          b:SetPoint("LEFT", prev, "RIGHT", gap, 0)
          b:SetSelected(b.cap == res.target)
          b:Show()
          prev, used = b, used + gap + b:GetWidth()
        else
          full = true
        end
      end
    end
    return rowH
  end

  local function headH() return math.max(S.Compact("btnH"), fontH(S.Fonts.normal) + 4) end
  -- a column from y down, w wide: to bottom px over the page's foot, or h tall
  local function placeColumn(p, x, y, w, bottom, h)
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    if h then p:SetHeight(h) else p:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, bottom) end
    p:SetWidth(w)
    p.head:SetHeight(headH())
    p:Show()
  end

  -- the rail from top down, rw wide, over the Not learned section when that has a picker or a row (FAL-638)
  local function paintRail(top, rw, bottom)
    local w = rw - 2 * PAD
    railHeads:Reset(); railRows:Reset(); railCaps:Reset()
    rc:SetWidth(w)
    local fh = fontH(S.Fonts.base)
    local rowH = fh + 14
    local y = 2
    local me = A.Util.Char()
    local sel = obj.sel and selId(obj.sel)
    local inRoster = false
    local selTop, selBot
    for _, ch in ipairs(obj.roster) do
      local hd = railHeads:Get()
      hd:SetPoint("TOPLEFT", rc, "TOPLEFT", 2, -y)
      hd:SetWidth(w - 4)
      hd:SetText(classSn(ch.char) .. (ch.me and " " .. S.Color(L["(you)"], "muted") or ""))
      y = y + fh + 6
      for _, p in ipairs(ch.profs) do
        local r = railRows:Get()
        r.sel = { char = ch.char, key = p.key, en = p.en, fromOne = p.fromOne }
        r:SetPoint("TOPLEFT", rc, "TOPLEFT", 0, -y)
        r:SetSize(w, rowH)
        r.name:SetText(p.key .. (p.kept and "  " .. S.Color(L["kept"], "gold") or ""))
        if p.fromOne then
          r.stat:SetText(L["from 1"])
          r.bar:Hide()
        else
          r.stat:SetText(("%d/%d"):format(p.cur, p.max or p.cur))
          r.bar:Show()
          r.bar:SetValue(p.max and p.max > 0 and p.cur / p.max or 0, "gold")
        end
        local on = selId(r.sel) == sel
        inRoster = inRoster or on
        if on then selTop, selBot = y, y + rowH end
        r.fill:SetShown(on)
        y = y + rowH + 2
      end
      if #ch.atCap > 0 then
        local parts, top = {}, 0
        for i, p in ipairs(ch.atCap) do parts[i] = ("%s %d"):format(p.key, p.cur); top = math.max(top, p.max or 0) end
        local cl = railCaps:Get()
        cl:SetPoint("TOPLEFT", rc, "TOPLEFT", 4, -y)
        cl:SetWidth(w - 8)
        cl:SetText((top >= 300 and L["At cap: %s"] or L["At cap, train for more: %s"]):format(table.concat(parts, ", ")))
        y = y + math.ceil(cl:GetStringHeight() or fh) + 4
      end
      y = y + 4
    end
    railEmpty:SetShown(#obj.roster == 0)
    if #obj.roster == 0 then
      railEmpty:ClearAllPoints()
      railEmpty:SetPoint("TOPLEFT", rc, "TOPLEFT", 2, -y)
      railEmpty:SetWidth(w - 4)
      y = y + math.ceil(railEmpty:GetStringHeight() or fh) + 8
    end
    rc:SetHeight(math.max(1, y))
    local hasDrop = #obj.notLearned > 0
    local fromOne = obj.sel and obj.sel.fromOne and obj.sel.char == me and not inRoster
    nlDrop.frame:SetShown(hasDrop)
    nlRow:SetShown(fromOne and true or false)
    local nlH = 0
    if hasDrop or fromOne then
      local ny = 0
      if hasDrop then
        nlDrop.frame:ClearAllPoints()
        nlDrop.frame:SetPoint("TOPLEFT", nlCol.body, "TOPLEFT", 0, 0)
        nlDrop.frame:SetWidth(w)
        nlDrop.Update()
        ny = nlDrop.frame:GetHeight()
      end
      if fromOne then
        if ny > 0 then ny = ny + 4 end
        nlRow.sel = obj.sel
        nlRow:ClearAllPoints()
        nlRow:SetPoint("TOPLEFT", nlCol.body, "TOPLEFT", 0, -ny)
        nlRow:SetSize(w, rowH)
        nlRow.name:SetText(obj.sel.key)
        nlRow.stat:SetText(L["from 1"])
        nlRow.bar:Hide()
        nlRow.fill:Show()
        ny = ny + rowH
      end
      nlH = 4 + headH() + 4 + ny + PAD
      placeColumn(nlCol, 0, f:GetHeight() - bottom - nlH, rw, nil, nlH)
    else
      nlCol:Hide()
    end
    placeColumn(rail, 0, top, rw, bottom + (nlH > 0 and nlH + PAD or 0))
    -- a new selection, or a rail that grew shorter (notes over it, a smaller window), scrolls the selection into view
    local view = railSF:GetHeight() or 0
    if (obj.revealSel or view ~= obj.railView) and selTop and view > 0 then
      local cur = railSF:GetVerticalScroll() or 0
      local want = selBot > cur + view and selBot - view + 2 or selTop < cur and selTop or cur
      railSF:SetVerticalScroll(math.max(0, math.min(want, y - view)))
      obj.revealSel, obj.railView = nil, view
    end
  end

  local function paintRoute(w, res)
    rungs:Reset()
    roc:SetWidth(w)
    local fh, fs = fontH(S.Fonts.base), fontH(S.Fonts.small)
    local rh = fh + fs + 14
    local lvW = math.ceil(34 * textScale())
    local y, crafts = 0, 0
    for i, st in ipairs(res.steps) do
      crafts = crafts + st.crafts
      local r = rungs:Get()
      r.i, r.st = i, st
      r:SetPoint("TOPLEFT", roc, "TOPLEFT", 0, -y)
      r:SetSize(w, rh)
      r.lv:SetText(tostring(st.from))
      r.lvTo:SetText(L["to %d"]:format(st.to))
      r.lvTo:Show()
      r.tick:ClearAllPoints()
      r.tick:SetPoint("TOPLEFT", r, "TOPLEFT", 4 + lvW, -4)
      r.tick:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 4 + lvW, 4)
      local c = stepColour(i)
      S.SetColor(r.tick, c, st.kept and 0.55 or 1)
      r.tick:Show()
      r.icon:ClearAllPoints()
      r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 4 + lvW + 9, -5)
      setStepIcon(r.icon, st)
      r.icon:Show()
      local badges = st.train and "  " .. S.Color(LU.TrainText(st.train), "red") or ""
      if st.kept then badges = badges .. "  " .. S.Color(L["kept"], "gold") end
      if st.estimate then badges = badges .. "  " .. S.Color(L["est."], "orange") end
      if st.learnFirst then
        badges = badges .. "  " .. S.Color(st.learn.cost and L["learn %s"]:format(coins(st.learn.cost)) or L["learn"], "muted")
      end
      r.name:ClearAllPoints()
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
      r.name:SetPoint("RIGHT", r.net, "LEFT", -6, 0)
      r.name:SetText((st.name or "") .. badges)
      r.sub:SetText(L["%s, %s at %d"]:format(craftsText(st.crafts), COLOUR_TEXT[st.colour] or st.colour, st.from) .. chancePart(st))
      r.sub:Show()
      r.net:SetText(st.itemID and netText(st.net) or coins(st.gross))
      r.netLab:SetText(st.itemID and L["net"] or L["cost"])
      r.netLab:Show()
      r.fill:SetShown(obj.scope == "step" and obj.step == i)
      y = y + rh + 1
    end
    local e = rungs:Get()
    e.i, e.st = nil, nil
    e:SetPoint("TOPLEFT", roc, "TOPLEFT", 0, -y)
    e:SetSize(w, fh + 12)
    e.fill:Hide(); e.tick:Hide(); e.icon:Hide(); e.lvTo:Hide(); e.sub:Hide(); e.netLab:Hide()
    e.net:SetText("")
    e.name:ClearAllPoints()
    e.name:SetPoint("LEFT", e, "LEFT", 4 + lvW + 9, 0)
    e.name:SetPoint("RIGHT", e, "RIGHT", -4, 0)
    if res.stuckAt then
      e.lv:SetText(tostring(res.stuckAt))
      e.name:SetText(S.Color(L["stuck at %d: no recipe gives skill-ups"]:format(res.stuckAt), "orange"))
    else
      e.lv:SetText(tostring(res.to))
      e.name:SetText(L["Target"])
    end
    y = y + fh + 12
    roc:SetHeight(math.max(1, y))
    routeTitle:SetText(L["Route"])
    routeTitle:SetCount((#res.steps == 1 and L["%d step"] or L["%d steps"]):format(#res.steps))
    routeCrafts:SetText(craftsText(crafts))
  end

  -- The skill bar under the route line's heading, w wide: from the plan's start to its end, one part per step in its
  -- colour (kept steps dimmer under a gold edge), a pin at each skill the route trains a rank at (the rank over it, the
  -- player's cap in red), the train skills, the start, the end and the step ends with room marked under it. Skins with
  -- textures fill the parts with the client's status bar texture; the flat skins with flat colour. Returns the height
  -- the route line's section needs for it.
  local function paintBar(w, res)
    segs:Reset(); ticks:Reset(); pins:Reset(); ranks:Reset()
    local th = fontH(S.Fonts.small)
    local train = res.train or {}
    local topH = #train > 0 and th + PIN_HEAD + 5 or 0
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", route.head, "BOTTOMLEFT", 0, -(4 + topH))
    bar:SetSize(w, BAR_H)
    local textured = S.theme.tex and next(S.theme.tex) ~= nil
    local start = res.from
    local stop = math.max(res.to, res.target or res.to)
    local span = math.max(1, stop - start)
    local function px(v) return 1 + (v - start) / span * (w - 2) end
    for i, st in ipairs(res.steps) do
      local t = segs:Get()
      t.i, t.st = i, st
      t:SetPoint("TOPLEFT", bar, "TOPLEFT", px(st.from), -1)
      t:SetSize(math.max(1, px(st.to) - px(st.from) - 1), BAR_H - 2)
      local c, a = stepColour(i), st.kept and 0.55 or 0.95
      if textured then
        t.fill:SetTexture(STATUS_TEX)
        t.fill:SetVertexColor(c[1], c[2], c[3], a)
      else
        t.fill:SetVertexColor(1, 1, 1, 1)
        t.fill:SetColorTexture(c[1], c[2], c[3], a)
      end
      t.gloss:SetShown(textured and true or false)
      t.top:SetShown(st.kept and true or false)
      S.SetColor(t.top, C.gold, 1)
    end
    -- labels: each keeps 6 px from the ones placed before it, the first placed win
    local function placer()
      local placed = {}
      return function(left, width)
        for _, p in ipairs(placed) do if left < p[2] + 6 and left + width + 6 > p[1] then return false end end
        placed[#placed + 1] = { left, left + width }
        return true
      end
    end
    local function label(pl, fs, v, align, text, y)
      fs:SetText(text)
      local tw = math.ceil(fs:GetStringWidth() or 20)
      local x = px(v)
      local left = align == "LEFT" and x or align == "RIGHT" and x - tw or x - tw / 2
      left = math.max(0, math.min(w - tw, left))
      if not pl(left, tw) then fs:Hide(); return end
      fs:SetWidth(tw + 2)
      if y then fs:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", left, y) else fs:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", left, -2) end
    end
    local under, over, trainAt = placer(), placer(), {}
    for _, s in ipairs(train) do
      trainAt[s] = true
      local mine = s == res.cap and not res.fromOne -- a plan from 1 has no cap yet
      local p = pins:Get()
      p.skill, p.en = s, obj.sel and obj.sel.en
      p:SetPoint("BOTTOM", bar, "BOTTOMLEFT", px(s), -1)
      S.SetColor(p.line, mine and C.red or C.gold, 1)
      S.SetColor(p.head, mine and C.red or C.gold, 1)
      label(under, ticks:Get(), s, nil, mine and S.Color(L["%d = your cap"]:format(s), "red") or tostring(s))
      label(over, ranks:Get(), s, nil, LU.RANKS[s] or tostring(s), PIN_HEAD + 4)
    end
    label(under, ticks:Get(), start, "LEFT", tostring(start)) -- gives way to a train label: the summary has the start
    label(under, ticks:Get(), stop, "RIGHT", tostring(stop))
    for _, st in ipairs(res.steps) do
      if st.to < stop and not trainAt[st.to] then label(under, ticks:Get(), st.to, nil, tostring(st.to)) end
    end
    return 4 + headH() + 4 + topH + BAR_H + 2 + th + PAD
  end

  -- The route column from y down, w wide, in three sections (FAL-638): the route line (a tenth of the column, at least
  -- its bar's height), then the steps and To learn sharing the rest 2:1, each scrolling on its own; with nothing to learn
  -- the steps take it all.
  local function paintRouteColumn(x, y, w, bottom, res)
    local iw = w - 2 * PAD
    local colH = f:GetHeight() - y - bottom
    local lineH = math.max(paintBar(iw, res), math.floor(colH * LINE_SHARE))
    local learning = res.learn and #res.learn > 0
    placeColumn(route, x, y, w, nil, lineH)
    local sy = y + lineH + PAD
    if learning then
      -- each of the two keeps room for its heading and one row while the column has it
      local rest = colH - lineH - 2 * PAD
      local minH = 4 + headH() + 4 + fontH(S.Fonts.base) + fontH(S.Fonts.small) + 14 + PAD
      local learnH = math.min(math.max(math.floor(rest * LEARN_SHARE), minH), math.max(0, rest - minH))
      placeColumn(steps, x, sy, w, bottom + learnH + PAD)
      placeColumn(learnCol, x, f:GetHeight() - bottom - learnH, w, nil, learnH)
      paintLearn(iw, res)
    else
      placeColumn(steps, x, sy, w, bottom)
      learnCol:Hide()
      learnRows:Reset()
    end
    paintRoute(iw, res)
  end
  local function hideRouteColumn() route:Hide(); steps:Hide(); learnCol:Hide() end

  local function paintDetail(w, res)
    local now = time()
    local total, nBuy = 0, 0
    for _, g in ipairs(res.buy or {}) do
      nBuy = nBuy + 1
      local p = A.Market.FairPrice(g.itemID, now)
      if p then total = total + p * g.need end
    end
    buyFS:SetText(L["buy %s"]:format(coins(total)))
    stepBtn:SetSelected(obj.scope == "step")
    planBtn:SetSelected(obj.scope == "plan")
    totL:SetText((nBuy == 1 and L["To buy, %d reagent"] or L["To buy, %d reagents"]):format(nBuy))
    totR:SetText(coins(total))
    local fh = fontH(S.Fonts.base)
    totL:ClearAllPoints(); totL:SetPoint("TOPLEFT", foot, "TOPLEFT", 0, 0)
    totR:ClearAllPoints(); totR:SetPoint("TOPRIGHT", foot, "TOPRIGHT", 0, 0)
    totL:SetPoint("RIGHT", totR, "LEFT", -6, 0)
    hint:SetText(mine() and L["Have: this character's bags, bank and mail, less what a route listed earlier counts. Orange: an earlier route counts some. Putting it on the list keeps this route."]
      or L["Have: your characters' bags, bank and mail, less what a route listed earlier counts. Orange: an earlier route counts some. Grey: on another character, mail it. Putting it on the list keeps this route."])
    hint:ClearAllPoints()
    hint:SetPoint("TOPLEFT", foot, "TOPLEFT", 0, -(fh + 4))
    hint:SetWidth(w)
    foot:SetHeight(fh + 4 + math.ceil(hint:GetStringHeight() or 0))

    local plan = obj.scope == "plan"
    mats.frame:SetShown(plan)
    stepSF:SetShown(not plan)
    if plan then
      local rows = {}
      for i, g in ipairs(res.reagents or {}) do
        local each = A.Market.FairPrice(g.itemID, now)
        rows[i] = { id = g.itemID, itemID = g.itemID, itemName = A.Market.NameOf(g.itemID) or ("#" .. g.itemID), g = g,
          name = A.Market.NameOf(g.itemID) or "", want = g.want, have = math.min(g.held or 0, g.want or 0), need = g.need,
          each = each, cost = each and each * g.need or nil }
        if not A.Market.NameOf(g.itemID) and A.Market.RequestName then A.Market.RequestName(g.itemID) end
      end
      mats.rows = rows
      mo.onSort()
      return
    end
    labels:Reset(); lines:Reset()
    sc:SetWidth(w)
    local st = res.steps[math.min(obj.step, #res.steps)]
    local y = 0
    dIcon:ClearAllPoints(); dIcon:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -y)
    setStepIcon(dIcon, st)
    dName:ClearAllPoints(); dName:SetPoint("LEFT", dIcon, "RIGHT", 4, 0)
    dName:SetPoint("RIGHT", sc, "RIGHT", 0, 0)
    dName:SetText(st.name or "")
    y = y + math.max(18, fh) + 4
    dSub:ClearAllPoints(); dSub:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -y)
    dSub:SetWidth(w)
    dSub:SetText(L["%s, skill %d to %d, %s at %d"]:format(craftsText(st.crafts), st.from, st.to, COLOUR_TEXT[st.colour] or st.colour, st.from)
      .. chancePart(st) .. (st.kept and L[", kept"] or "") .. (st.estimate and L[", estimate"] or ""))
    y = y + math.ceil(dSub:GetStringHeight() or fh) + 8
    local lh = math.max(16, fontH(S.Fonts.small) + 4)
    local function label(text)
      local l = labels:Get()
      l:SetText(text:upper())
      l:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -y)
      y = y + fontH(S.Fonts.small) + 6
    end
    local function line(left, right, itemID)
      local l = lines:Get()
      l:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -y)
      l:SetSize(w, lh)
      l.icon:SetShown(itemID ~= nil)
      if itemID then l.icon:Set(itemID) end
      l.left:ClearAllPoints()
      l.left:SetPoint("LEFT", l, "LEFT", itemID and 18 or 0, 0)
      l.left:SetPoint("RIGHT", l.right, "LEFT", -6, 0)
      l.left:SetText(left)
      l.right:SetText(right or "")
      y = y + lh
    end
    label(L["Materials"])
    for _, e in ipairs(st.r or {}) do
      local n = e[2] * st.crafts
      local p = A.Market.FairPrice(e[1], now)
      line(("%s x%d"):format(A.Market.NameOf(e[1]) or ("#" .. e[1]), n), p and coins(p * n) or S.Color("-", "dim"), e[1])
    end
    if st.learnFirst then line(LEARN_TEXT[st.learn.how], st.learn.cost and coins(st.learn.cost) or "?") end
    if st.train then line(S.Color(LU.TrainText(st.train), "red"), "") end
    y = y + 4
    label(L["Step"])
    line(L["Cost"], coins(st.gross))
    if st.itemID then
      line(st.ahUnits and L["Resale: %d at the AH, %d to a vendor"]:format(st.ahUnits, st.vendorUnits or 0) or L["Resale"], coins(st.credit))
      line(L["Net"], netText(st.net))
    else
      line(L["An enchant makes no item: no resale."], "")
    end
    sc:SetHeight(math.max(1, y))
  end

  function obj:Paint()
    if not A.DB.ready then return end
    local W, H = f:GetWidth(), f:GetHeight()
    if not W or W <= 0 or not H or H <= 0 then return end
    local scale = textScale()
    local narrow = W < WIDE_W * scale
    self.narrow = narrow
    local res, err = self.res, self.err
    local none = noPlan(res)
    local y = paintHead(W, narrow, res) + GAP

    -- summary
    notes:Reset()
    local showSum = res and not none
    sumFS:SetShown(showSum and true or false)
    if showSum then
      sumFS:ClearAllPoints()
      sumFS:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
      sumFS:SetWidth(W)
      sumFS:SetText(summaryText(res))
      y = y + math.ceil(sumFS:GetStringHeight() or 14) + GAP / 2
    end
    if res and not res.why then
      for _, text in ipairs(noteLines(res)) do
        local fs = notes:Get()
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -y)
        fs:SetWidth(W - 2)
        fs:SetText("· " .. text)
        y = y + math.ceil(fs:GetStringHeight() or 12) + 2
      end
      if notes.n > 0 then y = y + GAP / 2 end
    end

    -- footer
    local fsH = fontH(S.Fonts.small)
    footFS:ClearAllPoints()
    footFS:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    footFS:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 0) -- clear of the window's resize grip
    footFS:SetShown(showSum and true or false)
    if showSum then
      footFS:SetText(hasItems(res) and L["Resale: 80% of the AH price, at most a quarter of a week's sales · cooldown crafts never planned"]
        or L["An enchant makes no item: its step costs its materials, with no resale"])
    end
    local bottom = showSum and fsH + 4 or 0

    -- narrow tabs
    tabRoute:SetShown(narrow and showSum and true or false)
    tabMats:SetShown(narrow and showSum and true or false)
    if narrow and showSum then
      tabRoute:ClearAllPoints(); tabRoute:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
      tabMats:ClearAllPoints(); tabMats:SetPoint("LEFT", tabRoute, "RIGHT", 4, 0)
      tabRoute:SetSelected(self.pane == "route")
      tabMats:SetSelected(self.pane == "mats")
      y = y + tabRoute:GetHeight() + GAP / 2
    end

    -- columns
    local x = 0
    rail:SetShown(not narrow)
    if narrow then nlCol:Hide() end
    if not narrow then
      local rw = math.max(math.floor(RAIL_W * scale), math.floor(W * RAIL_SHARE))
      paintRail(y, rw, bottom)
      x = rw + GAP
    end
    local rest = W - x
    emptyArea:ClearAllPoints()
    emptyArea:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    emptyArea:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, bottom)
    if none then
      hideRouteColumn(); detail:Hide()
      local line
      if not self.sel then line = L["No skill seen yet: open a profession window once."]
      else
        local named = res and (not res.why and LU.SummaryText(res)) -- already names the profession
        line = named or (L["Level up %s"]:format(self.sel.key) .. " (" .. sn(self.sel.char) .. "): "
          .. (res and LU.SummaryText(res) or err or ""))
      end
      empty:SetText(line)
      empty:Show()
      return
    end
    empty:Hide()
    if narrow then
      if self.pane == "route" then
        detail:Hide()
        paintRouteColumn(x, y, rest, bottom, res)
      else
        placeColumn(detail, x, y, rest, bottom); hideRouteColumn()
        paintDetail(rest - 2 * PAD, res)
      end
    else
      local dw = math.max(math.floor(DETAIL_W * scale), math.floor(W * DETAIL_SHARE))
      local mw = rest - dw - GAP
      placeColumn(detail, x + mw + GAP, y, dw, bottom)
      paintRouteColumn(x, y, mw, bottom, res)
      paintDetail(dw - 2 * PAD, res)
    end
  end

  -- Data changed (or the page opened): the roster again, and the plan for the selection (cached per data version).
  function obj:Refresh()
    if not A.DB.ready then return end
    local db = A.DB.Get()
    self.roster = LU.Roster(db)
    if mine() then
      local me = {}
      for _, ch in ipairs(self.roster) do if ch.me then me[1] = ch end end
      self.roster = me
    end
    self.notLearned = LU.NotLearned(db, A.Util.Char())
    local s = pickSelection()
    if s ~= self.sel then self.step, self.revealSel = 1, true end
    self.sel = s
    self.res, self.err = plan(false)
    local n = self.res and #self.res.steps or 0
    if self.step > n then self.step = 1 end
    self:Paint()
  end

  f:SetScript("OnSizeChanged", function() obj:Paint() end)
  S.OnRelayout(function() if f:IsVisible() then obj:Paint() end end)
  return obj
end
