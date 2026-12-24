-- Disenchant helper window (FAL-291): a small window with one "Disenchant next" button and the list behind it
-- (Ledger/DEHelper.lua: what the Bags page lists under Disenchant, less what the player keeps, ignores, wears in a set,
-- cannot use ...). Opens from the Bags page's "Disenchant (N)" button and its Disenchant column header, the Disenchant
-- group of the Auction House panel's Bags tab, the minimap button's right-click menu, and after the mailbox closes
-- (settings.deAfterMail). The button also answers the key binding FAL_DE_NEXT (Bindings.xml).
-- The button is a SecureActionButtonTemplate that casts the Disenchant spell on a bag slot (type "spell", spell,
-- target-bag, target-slot): never a macro, so a failed cast (global cooldown, moving, already casting) cannot equip
-- the item. Nothing here casts, clicks, binds a key or picks a slot on its own: every disenchant is the player's own
-- press, one item per press.
--   Out of combat only. The attributes are set only while InCombatLockdown() is false: blanked on PLAYER_REGEN_DISABLED
--   (before the lockdown), armed again on PLAYER_REGEN_ENABLED, the button hidden for the fight by a visibility driver, and
--   the window opens and closes only out of combat (a secure button makes its window protected). The button and the window
--   are built out of combat too (a login in combat builds them at PLAYER_REGEN_ENABLED), and a skin change in a fight reaches
--   the button after it (UI/Skin.lua): the client blocks a call that sizes or moves a protected frame in combat.
--   The target changes only between presses: after a bag update or the end of a fight (refresh), never to another item
--   inside a click. Attributes set in PreClick apply to the click already under way, so a click on a slot that no longer
--   holds the item on the label is blanked (type nil): the label moves to the new pick, PostClick arms it, and only the
--   next press acts on it (a press is a down and an up click: the up of a blanked press is blanked too).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util
local DH = A.DEHelper

-- Spacing as the other panels (Shopping list, Ledger Mail): PAD inside the inset, GAP between neighbours. Heights that hold
-- text are measured, not fixed (the text size and the language change them); the window is only as tall as what shows.
local W_MIN, TOP, ROWS, PAD, GAP = 300, 26, 8, 8, 6
local PICK_ICON, ROW_ICON, NAME_MIN, COL_MIN = 28, 18, 110, 72
local win, btn
local built, failed
local state -- DH.Build's last answer
local target -- the pick the button is armed with (and the label names)
local hold = false -- a click was blanked: PostClick arms the new pick for the next press
local skipUp = false -- the press that was blanked on its down click is blanked on its release too
local dirty = false -- a refresh was asked in combat
local openAfterScan = false

local function inCombat() return InCombatLockdown and InCombatLockdown() end
-- PLAYER_REGEN_DISABLED fires before InCombatLockdown() is true: the pick line says "in combat" from the event on.
local fighting = false

-- The localized spell name: the Disenchant attribute takes a name; its id when the client has no name for it.
local function spellName()
  local id = DH.SPELL
  local info = C_Spell and C_Spell.GetSpellInfo and select(2, pcall(C_Spell.GetSpellInfo, id))
  if type(info) == "table" and type(info.name) == "string" then return info.name end
  local name = GetSpellInfo and select(2, pcall(GetSpellInfo, id))
  return type(name) == "string" and name or id
end

-- ## The button's action (never in combat)

local function blank()
  if not btn or inCombat() then return end
  btn:SetAttribute("type", nil)
  btn:SetAttribute("spell", nil)
  btn:SetAttribute("target-bag", nil)
  btn:SetAttribute("target-slot", nil)
end

local function arm(t)
  if not btn or inCombat() then return end
  btn:SetAttribute("type", "spell")
  btn:SetAttribute("spell", spellName())
  btn:SetAttribute("target-bag", t.bag)
  btn:SetAttribute("target-slot", t.slot)
end

-- ## Painting

local function bagsOff() return not A.Modules.On("bags") end

-- Why there is no pick: the one line the button shows instead of an item.
local function whyNot()
  if not A.Modules.On("disenchant") then return L["%s is off"]:format(A.Modules.Label("disenchant")) end
  if bagsOff() then return L["%s is off"]:format(A.Modules.Label("bags")) end
  if not state or not state.ready then return L["Reading bags..."] end
  if state.known == false then return L["Disenchant not known"] end
  if state.setsUnread then return L["Can't read equipment sets"] end
  return L["Nothing to disenchant"]
end

-- "Rare, Not soulbound": the pick's second line (and the tooltip's).
local function itemDetail(t)
  return string.format("%s, %s", DH.QualityName(t.quality), t.bound and L["Soulbound"] or L["Not soulbound"])
end

local function itemText(t)
  local name = UI.RecordItemName(t) or ("item:" .. tostring(t.itemID))
  return string.format("%s %s", S.ItemName(name, t.itemID, t.link), S.Color("(" .. itemDetail(t) .. ")", "muted"))
end

local function skippedText()
  local k = state and state.skipped
  if not k then return "" end
  local parts = {}
  for _, d in ipairs({ { "kept", L["%d kept"] }, { "ignored", L["%d ignored"] }, { "sets", L["%d in equipment sets"] },
    { "epic", L["%d epic"] }, { "bound", L["%d bound"] }, { "sold", L["%d worth more sold"] }, { "skill", L["%d need more Enchanting"] } }) do
    if (k[d[1]] or 0) > 0 then parts[#parts + 1] = d[2]:format(k[d[1]]) end
  end
  return #parts > 0 and (L["Left out: %s"]:format(table.concat(parts, ", "))) or ""
end

-- The line under the button: the next item (icon, name, quality and bound state), or why there is none.
local function paintPick()
  local pick = win and win.pick
  if not pick then return end
  local msg
  if fighting or inCombat() then msg = L["In combat: it comes back when the fight ends."]
  elseif not target then msg = whyNot() end
  pick.icon:SetShown(not msg)
  pick.name:SetShown(not msg)
  pick.sub:SetShown(not msg)
  pick.msg:SetText(msg or "")
  if msg then return end
  pick.icon:Set(target.itemID or target.link, UI.RecordItemName(target))
  pick.name:SetText(S.ItemName(UI.RecordItemName(target) or ("item:" .. tostring(target.itemID)), target.itemID, target.link))
  pick.sub:SetText(itemDetail(target))
end

-- A list row's tooltip: the item, whole (a long name is cut to the row).
local function rowTip(self)
  local t = self.item
  local tip = t and S.Tip(self, "ANCHOR_RIGHT")
  if not tip then return end
  local shown = t.link and A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, t.link)
  if not shown then tip:Title(UI.RecordItemName(t) or ("item:" .. tostring(t.itemID))) end
  tip:Show()
end

local function paintList()
  if not win then return end
  local list = state and state.list or {}
  local db, now = A.DB.Get(), time()
  for i = 1, ROWS do
    local row, t = win.rows[i], list[i]
    if t then
      local w = DH.Worth(db, t, now)
      row.icon:Set(t.itemID or t.link, UI.RecordItemName(t))
      row.item = t
      row.mark:SetShown(i == 1) -- the next one the button takes
      row.name:SetText(S.ItemName(UI.RecordItemName(t), t.itemID, t.link))
      row.faction:SetText(w.faction and U.CoinsShort(w.faction) or S.Color("-", "muted"))
      row.bw:SetText(w.blackwater and U.CoinsShort(w.blackwater) or S.Color("-", "muted"))
      row:Show()
    else
      row.item = nil
      row:Hide()
    end
    -- a repaint under the mouse: the tooltip follows the row's new item, or goes with an emptied row
    if GameTooltip and GameTooltip:IsShown() and GameTooltip:GetOwner() == row then
      if t then rowTip(row) else GameTooltip:Hide() end
    end
  end
  local more = #list - ROWS
  win.more:SetText(more > 0 and L["+%d more"]:format(more) or "")
  win.head:SetShown(#list > 0)
  win.intro:SetShown(#list > 0)
end

-- The text's height once wrapped at its width (an empty text takes none).
local function textH(fs)
  if (fs:GetText() or "") == "" then return 0 end
  return math.ceil(fs:GetStringHeight() or 12)
end

-- Place every part from the top and size the window to what shows: a pick or not, the list's rows, the note. The widths
-- follow the text size: the worth columns hold the widest amount, the name keeps NAME_MIN. Out of combat only (the secure
-- button makes the window protected: the client blocks moving or resizing it in a fight; refresh lays out again after).
local function layout()
  if not win then return end
  if inCombat() then dirty = true; return end
  local probe = win.probe
  probe:SetText(U.CoinsShort(99999990000))
  local colW = math.max(COL_MIN, math.ceil(probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or probe:GetStringWidth() or 0) + GAP)
  -- a header wraps between words, never inside one: the column holds the longest word of either
  for _, key in ipairs({ "faction", "bw" }) do
    for word in (win.head[key]:GetText() or ""):gmatch("%S+") do
      probe:SetText(word)
      colW = math.max(colW, math.ceil(probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or probe:GetStringWidth() or 0) + GAP)
    end
  end
  -- the window is as narrow as its content: the list's columns, or the button's label (at the text size) when wider
  local labelW = math.ceil(btn.fs.GetUnboundedStringWidth and btn.fs:GetUnboundedStringWidth() or btn.fs:GetStringWidth() or 0) + 24
  local w = math.max(W_MIN, 2 * PAD + 10 + 4 + ROW_ICON + GAP + NAME_MIN + GAP + 2 * colW + GAP, 2 * PAD + 10 + labelW)
  local inner = w - 10 - 2 * PAD -- the inset keeps 4 px on the left and 6 on the right of the window
  win:SetWidth(w)
  probe:SetText("Ag")
  local rowH = math.max(22, textH(probe) + 8)
  local n = state and #state.list or 0
  local shown = math.min(n, ROWS)
  local inset = win.Inset or win
  local y = PAD
  local function put(f, h, x)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", inset, "TOPLEFT", x or PAD, -y)
    y = y + h
  end
  btn:SetWidth(inner)
  put(btn, btn:GetHeight()) -- the theme's button height
  y = y + GAP
  local pick = win.pick
  pick:SetWidth(inner)
  pick.msg:SetWidth(inner)
  pick.name:SetWidth(inner - PICK_ICON - GAP)
  pick.sub:SetWidth(inner - PICK_ICON - GAP)
  local ph = (pick.msg:GetText() or "") ~= "" and math.max(textH(pick.msg), PICK_ICON)
    or math.max(PICK_ICON, textH(pick.name) + 2 + textH(pick.sub))
  pick:SetHeight(ph)
  put(pick, ph)
  y = y + GAP
  local hist = win.history -- History at the right of the status line
  win.status:SetWidth(inner - hist:GetWidth() - GAP)
  hist:ClearAllPoints()
  hist:SetPoint("TOPRIGHT", inset, "TOPLEFT", PAD + inner, -y)
  put(win.status, math.max(textH(win.status), hist:GetHeight()))
  if n > 0 then
    y = y + GAP
    win.intro:SetWidth(inner)
    put(win.intro, textH(win.intro))
    y = y + GAP / 2
    local head = win.head
    -- place the header row first: a header's wrapped height is measured at its column's width, which needs a placed row
    head:SetWidth(inner)
    head:SetHeight(rowH)
    put(head, 0)
    head.faction:SetWidth(colW)
    head.bw:SetWidth(colW)
    local hh = math.max(rowH, textH(head.faction), textH(head.bw)) -- a second line only where a header wraps (FAL-431)
    head:SetHeight(hh)
    head.faction:SetHeight(hh)
    head.bw:SetHeight(hh)
    y = y + hh
    for i = 1, ROWS do
      local r = win.rows[i]
      r:SetHeight(rowH)
      r:SetWidth(inner)
      r.bw:SetWidth(colW)
      r.faction:SetWidth(colW)
      if i <= shown then put(r, rowH) end
    end
    if n > ROWS then
      win.more:ClearAllPoints()
      win.more:SetPoint("TOPLEFT", inset, "TOPLEFT", PAD + ROW_ICON + GAP, -y - 2)
      y = y + rowH
    end
  end
  win.note:SetWidth(inner)
  local nh = textH(win.note)
  if nh > 0 then
    y = y + GAP
    put(win.note, nh)
  end
  win:SetHeight(TOP + y + PAD + 6)
end

local function paintStatus()
  if not win then return end
  local n = state and #state.list or 0
  win.status:SetText(L["%d disenchanted this session, %d left"]:format(DH.SessionCount(A.DB.Get()), n))
  win.note:SetText(skippedText())
end

local function paint()
  paintPick()
  paintList()
  paintStatus()
  layout()
end

-- Bound to a key: the button works with the window closed, so it keeps its pick fresh.
local function wanted()
  if win and win:IsShown() then return true end
  return GetBindingKey and GetBindingKey("CLICK FALDEButton:LeftButton") ~= nil
end

-- ## Refresh: read the bags, pick, arm. Out of combat only.

-- Only while someone can press the button (the window shows or a key is bound) or the mailbox asked to open it: a
-- closed, unbound helper reads no bags and stays blank (UI.OpenDisenchant and a new key binding pick again).
local function refresh()
  if not (btn and A.DB.ready) then return end
  if not (wanted() or openAfterScan) then
    if not inCombat() then target = nil; blank() end
    return
  end
  if inCombat() then dirty = true; return end
  dirty = false
  state = (A.Modules.On("disenchant") and not bagsOff()) and DH.Build(A.DB.Get(), time())
    or { ready = false, known = true, list = {}, skipped = {} }
  target = state.list[1]
  paint()
  if target and not hold then arm(target) else blank() end
  -- no pick: the themed button dimmed, not disabled (the stock disabled look is a flat grey outside the theme). It is
  -- blanked, so a press does nothing.
  btn:SetAlpha(target and 1 or 0.55)
end
UI.RefreshDisenchant = refresh

local pending = false
local function later()
  if pending then return end
  pending = true
  local function run() pending = false; refresh() end
  if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end

-- The slot still holds the item on the label, unlocked, and the item is still one to disenchant.
local function stale(t)
  local SA = A.SellAdvisor
  local api = SA.ContainerApi()
  local e = api and SA.ReadSlot(api, t.bag, t.slot)
  if not (e and e.itemID == t.itemID and e.link == t.link and not e.locked) then return true end
  local db = A.DB.Get()
  if A.Kept.Is(db, t.itemID) or (db.ignoredItems ~= nil and db.ignoredItems[t.itemID] ~= nil) then return true end
  if A.Polestar.Needed(t.itemID) then return true end -- a quest or guide step changed since the last pass
  local sets = DH.SetItems()
  if not sets or sets[t.itemID] then return true end -- in a set, or the sets cannot be read: fail closed
  -- units held back since the last pass (a tracked SkillUp route: SA.HeldUnits): what is left to disenchant must
  -- still cover this slot; a count that cannot be read fails closed
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  local ok, have = false, nil
  if count then ok, have = pcall(count, t.itemID) end
  if not (ok and type(have) == "number") then return true end
  local okH, held = pcall(SA.HeldUnits, db, t.itemID, have, time())
  if not (okH and type(held) == "number") or have - held < (t.count or 1) then return true end
  return false
end

local function preClick(_, _, down)
  if inCombat() then return end -- the attributes were blanked before the fight; none can change now
  if down then skipUp = false end
  local blanked = false
  if skipUp then
    skipUp, blanked = false, true -- the release of a press already blanked on its down click
  elseif not target or stale(target) then
    blanked = true
    if down then skipUp = true end
  end
  if blanked then
    -- this click does nothing; the label moves to the new pick now and PostClick arms it for the next press
    hold = true
    blank()
    refresh()
  end
end

local function postClick()
  if hold and not inCombat() then
    hold = false
    if target then arm(target) end
  end
end

-- ## The window

local function savePosition(f)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then UI.Settings().dePos = { point = point, relPoint = relPoint, x = x, y = y } end
end

local function place(f)
  local p = UI.Settings().dePos
  f:ClearAllPoints()
  if type(p) == "table" and p.point then f:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 80) end
end

local function buttonTip(self)
  local tip = S.Tip(self, "ANCHOR_RIGHT")
  if not tip then return end
  if target and not inCombat() then
    local ok = A.Tooltip.OwnRow(GameTooltip.SetBagItem, GameTooltip, target.bag, target.slot)
    if not ok and target.link then A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, target.link) end
    tip:Gap()
    tip:Line(itemText(target), "white")
    tip:Hint("click", L["disenchant it"])
  else
    tip:Title(L["Disenchant next"])
    tip:Line(inCombat() and L["In combat: it comes back when the fight ends."] or whyNot(), "white", true)
  end
  tip:Show()
end

local function build()
  local f = UI.MailPanel(L["Disenchant helper"], TOP)
  f:SetWidth(W_MIN)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  -- the secure button makes the window protected: the client blocks moving it in combat. A drag released in combat
  -- is stopped at PLAYER_REGEN_ENABLED.
  f:SetScript("OnDragStart", function(self) if not inCombat() then self.dragging = true; self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self)
    if inCombat() then return end
    self.dragging = nil
    self:StopMovingOrSizing()
    savePosition(self)
  end)
  if f.CloseButton then f.CloseButton:SetScript("OnClick", function() UI.CloseDisenchant() end) end
  f:Hide()
  local inset = f.Inset or f

  local cog = S.IconButton(f, UI.COG, 14, function() if UI.OpenSettings then UI.OpenSettings("selling", "disenchant") end end, nil, { fixed = true })
  cog:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -5)
  cog:HookScript("OnEnter", function(self)
    if GameTooltip then
      S.Tip(self, "ANCHOR_RIGHT"):Title(L["Disenchant helper settings"]):Hint("click", L["open the settings"]):Show()
    end
  end)
  cog:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  -- the secure button: a named frame so the key binding can click it (Bindings.xml); the skin's primary-action look
  local b = S.SecureActionButton(inset, "FALDEButton", L["Disenchant next"], W_MIN - 2 * PAD)
  b:RegisterForClicks("AnyDown", "AnyUp")
  b:SetScript("PreClick", preClick)
  b:SetScript("PostClick", postClick)
  b:HookScript("OnEnter", buttonTip)
  b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  if RegisterStateDriver then pcall(RegisterStateDriver, b, "visibility", "[combat] hide; show") end
  btn = b

  -- the next item: icon, name, quality and bound state; or the one line that says why there is none
  local pick = CreateFrame("Frame", nil, inset)
  f.pick = pick
  pick.icon = S.Icon(pick, PICK_ICON)
  pick.icon:SetPoint("TOPLEFT", pick, "TOPLEFT", 0, 0)
  pick.name = S.Text(pick, S.FONT, "LEFT")
  pick.name:SetPoint("TOPLEFT", pick.icon, "TOPRIGHT", GAP, 0)
  pick.name:SetPoint("RIGHT", pick, "RIGHT", 0, 0)
  pick.name:SetWordWrap(true) -- a long name takes a second line; layout measures it
  pick.sub = S.Text(pick, S.FONT_SMALL, "LEFT", C.muted)
  pick.sub:SetPoint("TOPLEFT", pick.name, "BOTTOMLEFT", 0, -2)
  pick.sub:SetPoint("RIGHT", pick, "RIGHT", 0, 0)
  pick.msg = S.Text(pick, S.FONT_SMALL, "CENTER", C.muted)
  pick.msg:SetWordWrap(true)
  pick.msg:SetPoint("TOPLEFT", pick, "TOPLEFT", 0, 0)

  f.status = S.Text(inset, S.FONT_SMALL, "LEFT", C.muted)
  f.status:SetWordWrap(true)
  -- what you disenchanted so far: the Disenchanting helper's own window (UI/Helpers.lua; not secure, works in combat)
  f.history = S.FitWidth(S.Button(inset, L["History"], 60, "compact", function() UI.OpenHelperWindow("disenchanting") end), 60)
  f.history:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_RIGHT")
    if tip then tip:Title(L["History"]):Line(L["What you disenchanted and what the materials are worth now (Services > Disenchanting)."], "white", true):Hint("click", L["open the history"]):Show() end
  end)
  f.history:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f.probe = S.Text(inset, S.FONT_SMALL, "LEFT")
  f.probe:Hide()

  -- what the worth columns mean, then their headers (which may wrap: "Casa de subastas de facción" is long)
  f.intro = S.Text(inset, S.FONT_SMALL, "LEFT", C.muted)
  f.intro:SetWordWrap(true)
  f.intro:SetText(L["Materials sell for"])
  f.head = CreateFrame("Frame", nil, inset)
  f.head.bw = S.Text(f.head, S.FONT_SMALL, "RIGHT", C.muted)
  f.head.bw:SetWordWrap(true)
  f.head.bw:SetJustifyV("BOTTOM")
  f.head.bw:SetPoint("BOTTOMRIGHT", f.head, "BOTTOMRIGHT", 0, 0)
  f.head.bw:SetText(L["Blackwater"])
  f.head.faction = S.Text(f.head, S.FONT_SMALL, "RIGHT", C.muted)
  f.head.faction:SetWordWrap(true)
  f.head.faction:SetJustifyV("BOTTOM")
  f.head.faction:SetPoint("BOTTOMRIGHT", f.head.bw, "BOTTOMLEFT", -GAP, 0)
  f.head.faction:SetText(L["Faction AH"])

  f.rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Frame", nil, inset)
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetSize(2, ROW_ICON)
    r.mark:SetPoint("LEFT", r, "LEFT", 0, 0)
    S.SetColor(r.mark, C.gold)
    r.mark:Hide()
    r.icon = S.Icon(r, ROW_ICON)
    r.icon:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.bw = S.Text(r, S.FONT_SMALL, "RIGHT", C.num)
    r.bw:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.faction = S.Text(r, S.FONT_SMALL, "RIGHT", C.num)
    r.faction:SetPoint("RIGHT", r.bw, "LEFT", -GAP, 0)
    r.name = S.Text(r, S.FONT_SMALL, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", GAP, 0)
    r.name:SetPoint("RIGHT", r.faction, "LEFT", -GAP, 0)
    -- a long name is cut to the row: the item's tooltip shows it whole
    r:EnableMouse(true)
    r:SetScript("OnEnter", rowTip)
    -- a row takes the mouse, so a drag that starts on it moves the window like one anywhere else
    r:RegisterForDrag("LeftButton")
    r:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
    r:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    r:Hide()
    f.rows[i] = r
  end
  f.more = S.Text(inset, S.FONT_SMALL, "LEFT", C.muted)
  f.note = S.Text(inset, S.FONT_SMALL, "LEFT", C.muted)
  f.note:SetWordWrap(true)
  S.OnRelayout(function() if win then if inCombat() then dirty = true else paint() end end end)
  return f
end

local function ensure()
  if win then return true end
  if failed then return false end
  local ok, res = pcall(build)
  if not ok then
    failed = true
    UI.LogOnce("dehelper", "could not build the Disenchant helper: " .. tostring(res))
    return false
  end
  win = res
  return true
end

local function front(f)
  f:SetFrameStrata("DIALOG")
  f:SetScale(A.Settings.Scale(UI.Settings()))
end

-- Open the window (out of combat: its button is secure, so the client blocks showing or hiding it in a fight).
function UI.OpenDisenchant()
  if not A.Modules.On("disenchant") then A.Modules.Tell("disenchant"); return false end
  if inCombat() then A.Print(L["Disenchant helper: not in combat"]); return false end
  if not ensure() then return false end
  front(win)
  place(win)
  win:Show()
  A.SellAdvisor.Request()
  refresh()
  return true
end

function UI.CloseDisenchant()
  if not win then return end
  if inCombat() then A.Print(L["Disenchant helper: not in combat"]); return end
  win:Hide()
end

function UI.ToggleDisenchant()
  if win and win:IsShown() then UI.CloseDisenchant() else UI.OpenDisenchant() end
end

function UI.DisenchantFrame() return win end
function UI.DisenchantButton() return btn end
function UI.DisenchantTarget() return target end

-- The Bags page header's count: the items of the Bags page's Disenchant group.
function UI.DisenchantCount()
  local R = A.SellAdvisor.state.result
  for _, g in ipairs(R and R.groups or {}) do
    if g.action == "de" then return g.count end
  end
  return 0
end

-- ## Events

A.OnReady(function()
  -- the secure button and the window above it are built out of combat only (the client blocks sizing a protected frame in
  -- a fight): a login in combat builds them when the fight ends
  if not inCombat() then
    ensure()
    refresh()
  end
  A.Events.Register("PLAYER_REGEN_DISABLED", function()
    fighting = true
    if btn and not inCombat() then pcall(blank) end
    pcall(paint)
  end)
  A.Events.Register("PLAYER_REGEN_ENABLED", function()
    hold, skipUp, fighting = false, false, false
    if not inCombat() then ensure() end
    if win and win.dragging and not (IsMouseButtonDown and IsMouseButtonDown("LeftButton")) then
      win.dragging = nil
      win:StopMovingOrSizing()
      savePosition(win)
    end
    refresh()
  end)
  A.Events.Register("BAG_UPDATE_DELAYED", function()
    if not wanted() then return end
    A.SellAdvisor.Request()
    later()
  end)
  A.Events.Register("SPELLS_CHANGED", later)
  A.Events.Register("PLAYER_EQUIPMENT_CHANGED", later)
  A.Events.Register("EQUIPMENT_SETS_CHANGED", later)
  A.Events.Register("UPDATE_BINDINGS", function() if wanted() then A.SellAdvisor.Request() end end)
  A.Events.Register("MAIL_CLOSED", function()
    if DH.AfterMail() and A.Modules.On("disenchant") then openAfterScan = true; A.SellAdvisor.Request() end
  end)
  A.Data.Subscribe(function() if wanted() then A.SellAdvisor.Request(); later() end end)
  A.SellAdvisor.Subscribe(function()
    -- refresh only reads the bags while the window shows, a key is bound or the mailbox asked to open it
    refresh()
    if openAfterScan then
      openAfterScan = false
      if state and #state.list > 0 and not (win and win:IsShown()) then UI.OpenDisenchant() end
    end
  end)
end)

A.Modules.Subscribe(function(key)
  if key == nil or key == "disenchant" or key == "bags" then later() end
end)
