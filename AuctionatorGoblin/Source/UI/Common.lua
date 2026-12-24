-- Shared UI helpers: filter state, the global range, context menus, the export and import dialogs (skin dialogs).
local A = AGB
local L = A.L
local UI = {}
A.UI = UI

UI.state = { char = nil, ah = nil }   -- filters shared by every page; range lives in settings, the realm is the current one

local logged = {}
function UI.LogOnce(key, msg)
  if logged[key] then return end
  logged[key] = true
  A.Print(msg)
end

-- Keyboard capture (a frame with EnableKeyboard takes every key unless it propagates them). SetPropagateKeyboardInput
-- is protected in combat: a blocked call leaves propagation off, and a shown keyboard frame then eats the whole
-- keyboard until combat ends (and the blocked call raises "Interface action failed because of an AddOn"). So a frame
-- never has the keyboard in combat: UI.SetKeyboard turns it on only out of combat, after propagation is on, and off
-- again on PLAYER_REGEN_DISABLED; it comes back on PLAYER_REGEN_ENABLED.
local keyFrames = setmetatable({}, { __mode = "k" }) -- frame -> true while the frame wants the keyboard
local function inCombat() return InCombatLockdown and InCombatLockdown() end

local function applyKeyboard(f)
  if keyFrames[f] and not inCombat() then
    f:SetPropagateKeyboardInput(true)
    f:EnableKeyboard(true)
  else
    f:EnableKeyboard(false)
  end
end

-- Want (or stop wanting) key presses on f; its OnKeyDown decides per key with UI.SetPropagate.
function UI.SetKeyboard(f, on)
  keyFrames[f] = on or nil
  applyKeyboard(f)
end

-- SetPropagateKeyboardInput from a key handler; false (and no call) in combat.
function UI.SetPropagate(f, propagate)
  if inCombat() then return false end
  f:SetPropagateKeyboardInput(propagate)
  return true
end

A.Events.Register("PLAYER_REGEN_DISABLED", function() for f in pairs(keyFrames) do applyKeyboard(f) end end)
A.Events.Register("PLAYER_REGEN_ENABLED", function() for f in pairs(keyFrames) do applyKeyboard(f) end end)

function UI.Settings()
  local db = A.DB.Get()
  db.settings = db.settings or {}
  return db.settings
end

-- The Ledger Mail panel keeps Blizzard's stock frame under every Ledger skin, like the mailbox beside it.
-- name: the frame's global name (optional; a window Escape closes needs one, UI.Skin.EscapeCloses).
function UI.MailPanel(title, top, name)
  local ok, f = pcall(CreateFrame, "Frame", name, UIParent, "ButtonFrameTemplate")
  if ok then
    if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
    if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(f) end
  else
    f = CreateFrame("Frame", name, UIParent, "BasicFrameTemplateWithInset")
  end
  local heading = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
  if f.SetTitle then f:SetTitle(title) elseif heading then heading:SetText(title) end
  if heading then heading:SetFontObject(UI.Skin.Fonts.normal) end
  if f.Inset then
    f.Inset:ClearAllPoints()
    f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -top)
    f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
  end
  return f
end

-- The one range every page uses (Market.RANGES). Never picked: 7 days in Goblinomics, 30 days in Ledger mode.
function UI.Range()
  local r = UI.Settings().range
  for _, v in ipairs(A.Market.RANGES) do if v.key == r then return r end end
  return A.Mode.Pro() and "7d" or "30d"
end

function UI.SetRange(key) UI.Settings().range = key end

-- A pick of range, character or AH changes what every page shows: the Ledger window refreshes for it at once, past
-- the wait it puts on ordinary data changes (UI.DATA_REFRESH).
UI.nowStamp = 0
function UI.ChangedNow() UI.nowStamp = UI.nowStamp + 1; A.Data.Changed() end

UI.RANGE_NAME = { session = L["this session"], today = L["today"], ["1d"] = L["last 24 hours"], ["7d"] = L["7 days"],
  ["30d"] = L["30 days"], ["90d"] = L["90 days"], reset = L["since weekly reset"], all = L["all time"] }

-- The compact chip matches the range dropdown.
function UI.ShortRangeName(range)
  for _, r in ipairs(A.Market.RANGES) do if r.key == range then return r.label end end
end

-- An item's link, for a list row's hover and for linking it: the client's, else built from its name.
function UI.ItemLink(id, name)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if fn then
    local ok, _, link = pcall(fn, id)
    if ok and type(link) == "string" and link ~= "" then return link end
  end
  return ("%s|Hitem:%d::::::::|h[%s]|h|r"):format(UI.Skin.QualityColor(id), id, name)
end

-- A value that is not known yet (shown dim: S.Color(UI.UNKNOWN, "dim")): an en dash, never "?" (the tooltip says why).
UI.UNKNOWN = "\226\128\147"

-- A heading's width: its text plus the chip after it (a panel heading's fs.chip, S.Heading).
function UI.HeaderWidth(fs)
  local function w(x) return (x.GetUnboundedStringWidth or x.GetStringWidth)(x) or 0 end
  return w(fs) + (fs.chip and w(fs.chip) or 0)
end

-- Keep the range even when the full heading doesn't fit. Steps: 1 full ("Net · 30 days"), 2 short chip ("Net · 30d"),
-- 3 short title too. Returns the step used; minStep starts there (headings shown side by side shorten together).
-- A panel heading (S.Heading "panel") shows the chip " · 30 days" in its own small muted font string; any other font string
-- gets the whole text.
function UI.FitRangeHeader(fs, room, title, range, shortTitle, minStep)
  minStep = minStep or 1
  local function set(t, chip)
    if fs.chip then fs:SetText(t); fs.chip:SetText(chip) else fs:SetText(t .. chip) end
    return UI.HeaderWidth(fs)
  end
  if minStep <= 1 and set(title, " · " .. UI.RANGE_NAME[range]) <= room then return 1 end
  local chip = " · " .. UI.ShortRangeName(range)
  if not shortTitle or (minStep <= 2 and set(title, chip) <= room) then
    set(title, chip)
    return 2
  end
  set(shortTitle, chip)
  return 3
end

-- The Query filter every page uses: the current realm (Forever's ruleset) and the auction house picked in Filters
-- (UI.state.ah: "Alliance" or "Horde" = that faction's AH, "blackwater" = the neutral one, nil = all).
function UI.Extra()
  local ah = UI.state.ah
  return { realm = A.Util.Ruleset(), ah = ah and (ah == "blackwater" and "blackwater" or "faction") or nil,
    faction = ah ~= "blackwater" and ah or nil }
end

UI.AH_LABEL = { Alliance = L["Alliance"], Horde = L["Horde"], blackwater = L["Blackwater"] }

-- The second line of a list's empty text: what hides its rows. "Current filters: Alliance AH, Ann" names the character and
-- auction house picked in Filters plus o.extra (more filter names the list has: a search, a group); o.range adds
-- "Current range: 7 days" (any range but all time). o.noChar / o.noAH leave a pick out for a list it does not cut.
-- Nil when nothing is active, so a list that is empty for another reason gets no second line.
function UI.FilterHint(o)
  o = o or {}
  local parts, out = {}, {}
  if not o.noChar and UI.state.char then parts[#parts + 1] = UI.state.char end
  if not o.noAH and UI.state.ah then parts[#parts + 1] = L["%s AH"]:format(UI.AH_LABEL[UI.state.ah] or UI.state.ah) end
  for _, e in ipairs(o.extra or {}) do parts[#parts + 1] = e end
  if #parts > 0 then out[1] = L["Filters: %s"]:format(table.concat(parts, ", ")) end
  local range = o.range and UI.Range()
  if range and range ~= "all" then out[#out + 1] = L["Range: %s"]:format(UI.RANGE_NAME[range] or tostring(range)) end
  return out[1] and table.concat(out, "; ") or nil
end

-- Clear what UI.FilterHint(o) names: the character and AH picks back to all and, with o.range, the range to all time;
-- every page refreshes at once (UI.ChangedNow).
function UI.ClearFilters(o)
  o = o or {}
  if not o.noChar then UI.state.char = nil end
  if not o.noAH then UI.state.ah = nil end
  if o.range then UI.SetRange("all") end
  UI.ChangedNow()
end

-- The empty list's "Show all" button (opts.emptyAction) for a reason made by UI.FilterHint(o): it runs own() first (the
-- page's own filters: a search, chips), then UI.ClearFilters(o). o may be a function returning the table.
function UI.ShowAllAction(o, own)
  return { text = L["Show all"], run = function()
    if own then own() end
    UI.ClearFilters(type(o) == "function" and o() or o)
  end }
end

-- A money box (Plan's Invest and Min profit, the Sniper's Min profit and Max price): an S.SearchBox read with
-- Cost.ParseMoney ("2g", "50s", "1g 50s", "12.5"). box.shown is the saved amount as text, which the owner sets and the
-- box shows while it is not edited. onValue(copper, or nil for an empty box) runs on Enter and when the box loses focus,
-- and with live also after each pause in typing (S.SearchBox's delay) while the text is an amount. A typo prints on
-- Enter or focus loss and puts box.shown back.
function UI.MoneyBox(parent, placeholder, onValue, live)
  local b
  local function apply(text, final)
    text = ((text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if text == b.shown then return end
    local v = A.Cost.ParseMoney(text)
    if text ~= "" and not v then
      if final then
        A.Print(L["not an amount: %s"]:format(text))
        b:SetText(b.shown or "")
      end
      return
    end
    onValue(v)
  end
  b = UI.Skin.SearchBox(parent, placeholder, live and function(text) apply(text) end or nil)
  b.edit:HookScript("OnEnterPressed", function(e) apply(b:GetText(), true); e:ClearFocus() end)
  b.edit:HookScript("OnEditFocusLost", function() apply(b:GetText(), true) end)
  return b
end

-- A money box's width at the current text size: room for "99g 99s 99c", what it shows (box.shown) and its
-- placeholder, at least minW and at most 160 px. The edit sits 8 px in from each side, and its own text insets come on top.
function UI.FitMoneyBox(b, minW)
  local S = UI.Skin
  if not b.measure then
    b.measure = S.Text(b, S.FONT)
    b.measure:Hide()
  end
  local w = 0
  for _, t in ipairs({ "99g 99s 99c", b.shown or "", b.edit.placeholder:GetText() or "" }) do
    b.measure:SetText(t)
    w = math.max(w, b.measure:GetUnboundedStringWidth())
  end
  local l, r = b.edit:GetTextInsets()
  b:SetWidth(math.min(160, math.max(minW, math.ceil(w) + 16 + (l or 0) + (r or 0) + 2)))
end

-- Context menu at owner (modern MenuUtil). gen(owner, root) adds entries with root:CreateRadio,
-- CreateButton, CreateTitle, CreateDivider. A menu taller than 3/4 of the screen scrolls (AGB-639: a character list
-- with 24 alts ran off the screen).
function UI.OpenMenu(owner, gen)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(owner, function(o, root)
    if root.SetScrollMode then root:SetScrollMode(math.floor((UIParent:GetHeight() or 768) * 0.75)) end
    gen(o, root)
  end)
end

-- The mark entries of an item's right-click menu (root: the MenuUtil root of UI.OpenMenu): Keep (the sell advice never
-- suggests selling it, Ledger/Kept.lua) and Ignore (it is in no list, Ledger/IgnoredItems.lua), each turning into its
-- opposite while it is set. Nothing is added for a row without an item ID.
function UI.AddMarkEntries(root, itemID)
  if type(itemID) ~= "number" then return end
  local db = A.DB.Get()
  root:CreateButton(A.Kept.Is(db, itemID) and L["Stop keeping this item"] or L["Keep this item"], function()
    A.Kept.Toggle(A.DB.Get(), itemID)
  end)
  local ignored = A.IgnoredItems.Is(db, itemID)
  root:CreateButton(ignored and L["Stop ignoring this item"] or L["Ignore this item"], function()
    A.IgnoredItems.Mark(A.DB.Get(), itemID, not ignored)
  end)
end

-- Is the Auction House window open?
function UI.AHOpen()
  return type(AuctionHouseFrame) == "table" and AuctionHouseFrame:IsShown() == true
end

-- Mass buy can run (the item menu entry, UI/MassBuyPane.lua): Goblinomics, the Sniper and AH panel modules on, the AH open.
function UI.MassBuyAvailable()
  return A.Mode.Pro() and A.Modules.On("sniper") and A.Modules.On("ahpanel") and UI.AHOpen()
end

-- An item id, or nil: a positive whole number. A client lookup that finds nothing may answer 0.
local function itemID(v)
  if type(v) == "number" and v >= 1 and v == math.floor(v) then return v end
end

-- Item id for what an item box holds: a link, a number, an exact client lookup, then the Market search (the Sniper's
-- Add box, Mass buy). Always a positive number, or nil, why when nothing matches.
function UI.ItemIDFromText(text)
  text = tostring(text or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil, L["Type an item name or id, or shift-click an item into the box."] end
  local U, M = A.Util, A.Market
  local id = itemID(U.ItemIDFromLink(text) or tonumber(text:match("^(%d+)$")) or tonumber(text:match("^item:(%d+)")))
  if id then return id end
  if C_Item and C_Item.GetItemIDForItemInfo then
    local ok, v = pcall(C_Item.GetItemIDForItemInfo, text)
    if ok and itemID(v) then return v end
  end
  local _, ours = M.OurItems(A.DB.Get(), time())
  local first
  for _, it in ipairs(M.Search(text, ours, 30)) do
    local hit = itemID(it.itemID)
    if hit then
      if (it.displayName or ""):lower() == text:lower() then return hit end
      first = first or hit
    end
  end
  if first then return first end
  return nil, L["No item called \"%s\" is known yet. Shift-click the item into the box instead."]:format(text)
end

-- ## Item boxes -----------------------------------------------------------------------------------------------
-- An item box (the Sniper's Add box, Mass buy's Item box) takes an item the player shift-clicks while it has focus:
-- from the bags, a chat link, Auctionator's result rows, and our own rows. take(itemID, link) fills the box; link is nil
-- when the click gave only an id. The click reaches the client by different functions: Blizzard's bags and chat links by
-- HandleModifiedItemClick, Auctionator's result rows by ChatFrameUtil.InsertLink (the name its own code prefers over the
-- global ChatEdit_InsertLink). A hook on one name never sees a call made through another, so all three are hooked.
local itemBoxes = {}
function UI.ItemBox(edit, take) itemBoxes[#itemBoxes + 1] = { edit = edit, take = take } end

-- item: a link or an item id. True when the box that has focus took it.
function UI.TakeItem(item)
  local link = type(item) == "string" and item or nil
  local id = itemID(type(item) == "number" and item or A.Util.ItemIDFromLink(link))
  if not id then return false end
  for _, b in ipairs(itemBoxes) do
    if b.edit:HasFocus() then
      b.take(id, link and link:find("|H", 1, true) and link or nil)
      return true
    end
  end
  return false
end

-- A click on one of our own item rows: with an item box focused, a shift-click (the client's chat-link click)
-- fills the box instead of the row's own action. True when it did.
function UI.TakeItemClick(item)
  if not ((IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())) then return false end
  return UI.TakeItem(item)
end

if hooksecurefunc then
  local function hooked(link) UI.TakeItem(link) end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then pcall(hooksecurefunc, ChatFrameUtil, "InsertLink", hooked) end
  if ChatEdit_InsertLink then pcall(hooksecurefunc, "ChatEdit_InsertLink", hooked) end
  if HandleModifiedItemClick then pcall(hooksecurefunc, "HandleModifiedItemClick", hooked) end
end

-- Searches the Auction House for an item by its exact name on Auctionator's Shopping tab (the AH must be open). A search
-- that cannot run says why in chat; it never opens another window.
function UI.SearchOnAH(name)
  if not UI.AHOpen() then return A.Print(L["can't search the AH: %s"]:format(L["AH closed"])) end
  if type(name) ~= "string" or name == "" then return A.Print(L["item name not loaded"]) end
  local ok, why = A.History.SearchExact({ name })
  if not ok then A.Print(L["can't search the AH: %s"]:format(tostring(why))) end
end

-- A Shift-click on an item while the AH is open (AGB-612) searches it on Auctionator's Shopping tab: from a row of any
-- page of the window, a bag item or a chat link. item: a link or an item id; name: the row's item name when neither
-- gives one. False, and nothing done, while Shift is up, the AH is closed or a chat box takes the link.
function UI.SearchItemClick(item, name)
  if not (IsShiftKeyDown and IsShiftKeyDown()) or not UI.AHOpen() or UI.ChatBoxActive() then return false end
  local link = type(item) == "string" and item or nil
  local id = type(item) == "number" and item or A.Util.ItemIDFromLink(link)
  if not (link or id or name) then return false end
  UI.SearchOnAH(A.Util.NameFromLink(link) or (id and A.Market.NameOf(id)) or name)
  return true
end

-- The Shift hint of a row whose Shift-click does something else while the AH is closed (other: that action).
function UI.ShiftHint(other) return UI.AHOpen() and L["search the AH"] or other end

-- After sending a named list: what happened on Auctionator's side, when it is not in sync yet.
local function shoppingSyncNote(why, listName)
  if not why then return end
  if why == A.History.WAIT_AH then
    return A.Print(L["Auctionator List \"%s\" updates when you close the AH"]:format(listName))
  end
  A.Print(L["Auctionator List not saved: %s"]:format(tostring(why)))
end

-- Puts the item on the Ledger's shopping list (Ledger/Shopping.lua), or takes it off when it is on it. name: the item's
-- exact name when the caller has it. An item whose name is not loaded yet is not added (its placeholder is for chat only).
function UI.ToggleShoppingItem(itemID, name)
  local db, S = A.DB.Get(), A.Shopping
  local real = A.Market.NameOf(itemID) or name
  local label = real or L["item %s"]:format(itemID)
  if S.Has(db, itemID) then
    S.Remove(db, itemID)
    return A.Print(L["%s taken off the Ledger Shopping List"]:format(label))
  end
  local added, why = S.Add(db, itemID, real)
  if added == nil then return A.Print(L["%s: not added to the Ledger Shopping List: %s"]:format(label, tostring(why))) end
  A.Print(L["%s added to the Ledger Shopping List (/agb shopping opens it)"]:format(label))
end

UI.AH_LIST_NAME = A.ListNames.PANEL -- the AH panel's Auctionator list (UI/AHPanel.lua): its Recent and Undercut rows shift-clicked

-- Sends item keys (a Market watch group's) to the Auctionator shopping list called listName, holding exactly those items
-- (A.Shopping.SendList: its push waits for the AH to close). Only items whose real name is loaded go on it;
-- the chat line says how many were skipped. Nothing else is touched, and nothing is bought or posted. A name the Ledger
-- fills on its own is refused; a list of that name the Ledger has not written before is the player's, so it is replaced
-- only after a confirm (confirmed: the player said yes).
function UI.SendToShoppingList(listName, keys, confirmed)
  local S = A.Shopping
  if S.OwnList(listName) then
    return A.Print(L["Auctionator List not saved: %s"]:format(L["that name is used by the Ledger Shopping List"]))
  end
  local specs, skipped, seen = {}, 0, {}
  for _, key in ipairs(keys) do
    local id = tonumber(key)
    local name = id and A.Market.NameOf(id)
    if name and name ~= "" then
      if not seen[name] then seen[name] = true; specs[#specs + 1] = S.Spec({ name = name }) end
    else
      skipped = skipped + 1
    end
  end
  if #specs == 0 then
    return A.Print(L["nothing to send to the Auctionator List \"%s\": no item with a loaded name"]:format(listName))
  end
  local db = A.DB.Get()
  if not confirmed and not S.WasSent(db, listName) and A.History.ShoppingListExists(listName) ~= false then
    -- the player's own list (or one that cannot be checked): replace it only on their yes
    if StaticPopup_Show then StaticPopup_Show("AGB_REPLACE_LIST", listName, nil, { name = listName, keys = keys }) end
    return
  end
  local ok, why = S.SendList(db, listName, specs)
  if not ok and why ~= A.History.WAIT_AH then return A.Print(L["Auctionator List not saved: %s"]:format(tostring(why))) end
  A.Print(L["%d items sent to the Auctionator List \"%s\""]:format(#specs, listName))
  if skipped > 0 then A.Print(L["%d skipped: item names not loaded yet"]:format(skipped)) end
  shoppingSyncNote(why, listName)
end

if StaticPopupDialogs then
  -- Replace a shopping list the player made in Auctionator with a watch group's items; data = { name, keys }.
  StaticPopupDialogs["AGB_REPLACE_LIST"] = {
    text = L["Replace your Auctionator List %s?"],
    button1 = ACCEPT or L["Accept"],
    button2 = CANCEL or L["Cancel"],
    OnAccept = function(_, data) UI.SendToShoppingList(data.name, data.keys, true) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

-- Is the item on the Market watch? An empty watchlist shows (and pinning starts from) the default list, so that counts.
function UI.ItemWatched(itemID)
  local key, W, st = tostring(itemID), A.Watch, UI.Settings()
  if #W.All(st) == 0 then return A.Market.IsPinned(A.Market.DefaultWatchlist(A.DB.Get(), time(), 10), key) end
  return W.GroupOf(st, key) ~= nil
end

-- The entries every item row's right-click menu shares, in this order: Add to / Remove from the shopping list, Add to /
-- Remove from Market watch, Search on the AH now (greyed out while the Auction House is closed), Mass buy (while
-- UI.MassBuyAvailable: the AH panel's Mass buy tab with the item), Open in Market, a divider and the Keep / Ignore marks
-- (UI.AddMarkEntries). root: the MenuUtil root of UI.OpenMenu. opts.name: the item's name when the caller has it.
-- Nothing is added for a row without an item ID. The shopping list and Market entries are left out while their module
-- is off.
function UI.AddItemEntries(root, itemID, opts)
  if type(itemID) ~= "number" then return end
  local name = (opts and opts.name) or A.Market.NameOf(itemID)
  if A.Modules.On("shopping") then
    local on = A.Shopping.Has(A.DB.Get(), itemID)
    root:CreateButton(on and L["Remove from Ledger Shopping List"] or L["Add to Ledger Shopping List"], function()
      UI.ToggleShoppingItem(itemID, name)
    end)
  end
  local market = A.Modules.On("market")
  if market then
    local key = tostring(itemID)
    local pinned = UI.ItemWatched(itemID)
    root:CreateButton(pinned and L["Remove from Watchlist"] or L["Add to Watchlist"], function()
      A.Market.TogglePin(UI.Settings(), key, A.DB.Get(), time())
      A.Data.Changed()
    end)
  end
  local open = UI.AHOpen()
  local search = root:CreateButton(open and L["Search on the AH now"] or L["Search on the AH now (AH closed)"], function()
    UI.SearchOnAH(name)
  end)
  if not open and search and search.SetEnabled then search:SetEnabled(false) end
  if UI.MassBuyAvailable() then -- the AH panel's Mass buy tab with the item, and its Ledger Shopping list quantity
    root:CreateButton(L["Mass buy"], function()
      local qty
      for _, e in ipairs(A.Modules.On("shopping") and A.Shopping.Items(A.DB.Get()) or {}) do
        if e.itemID == itemID then qty = A.Shopping.Qty(e) break end
      end
      UI.AHPanelMassBuy(itemID, qty)
    end)
  end
  if market then
    root:CreateButton(L["Open in Market"], function() UI.OpenItem(itemID) end)
  end
  root:CreateDivider()
  UI.AddMarkEntries(root, itemID)
end

-- Why Polestar could not guide the player to a recipe's source (Polestar.P.GuideRecipe's reason), as a chat phrase.
local GUIDE_WHY = {
  unknown = L["Polestar has no data for this recipe"],
  nosource = L["Polestar knows no source for this recipe"],
  noguide = L["Polestar can't build a guide to its source"],
  nolocation = L["its source has no known place"],
  refused = L["Polestar would not open the guide"],
  missing = L["Polestar is not loaded"],
  error = L["Polestar failed"],
}

-- Guide me: sets Polestar's guide to where a recipe item comes from (A.Polestar.GuideRecipe), on the player's click. A
-- guide that cannot be built says why in chat.
function UI.GuideToRecipe(itemID)
  local ok, why = A.Polestar.GuideRecipe(itemID)
  if ok then return true end
  A.Print(L["can't guide you to the recipe: %s"]:format(GUIDE_WHY[why] or L["Polestar refused it (%s)"]:format(tostring(why))))
  return false
end

-- A "Guide me to its source" entry under a divider, for a recipe item's menu: only while Polestar can guide (nothing is
-- added without it).
function UI.AddGuideEntry(root, itemID)
  if type(itemID) ~= "number" or not A.Polestar.CanGuide() then return end
  root:CreateDivider()
  root:CreateButton(L["Guide me to its source (Polestar)"], function() UI.GuideToRecipe(itemID) end)
end

-- The shared item menu on its own: a title with the item's name, then UI.AddItemEntries, then extra(root) when a list
-- adds entries of its own. Rows whose list has no menu of its own open this one on right-click (UI.CreateList).
function UI.OpenItemMenu(owner, itemID, name, extra)
  if type(itemID) ~= "number" then return end
  name = name or A.Market.NameOf(itemID)
  UI.OpenMenu(owner, function(_, root)
    root:CreateTitle(name or L["item %s"]:format(itemID))
    UI.AddItemEntries(root, itemID, { name = name })
    if extra then extra(root) end
  end)
end

-- Scrollable, selectable text box with the CSV .
local exportFrame
function UI.ShowExport(text, caption)
  if not exportFrame then
    local d = UI.Skin.Dialog("AGBExportFrame", 520, 320)
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 14, -34)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -34, 14)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetMaxLetters(0) -- no cap: a long CSV export shows whole, like the import box
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(460)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sf:SetScrollChild(eb)
    d.edit = eb
    exportFrame = d
  end
  exportFrame:SetTitle(caption or L["Export Results (Ctrl+C to copy)"])
  exportFrame:Show()
  exportFrame.edit:SetText(text)
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end

-- Paste box for a TSM Accounting CSV: kind for rows without a Type column, Preview and Import.
local importFrame
function UI.ShowTSMImport()
  if not importFrame then
    local S = UI.Skin
    local d = S.Dialog("AGBImportFrame", 560, 400, L["Import TSM Accounting CSV"])
    local function button(text, w) return S.Button(d, text, w, nil) end
    local help = S.Text(d, S.FONT_SMALL, "LEFT")
    help:SetWordWrap(true)
    help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -32)
    help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -32)
    help:SetText(L["Paste the CSV text below (Ctrl+V). Rows without a Type column are imported as:"])
    d.kind = "sale"
    local sales, buys = button(L["Sales"], 90), button(L["Purchases"], 90)
    sales:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -52)
    buys:SetPoint("LEFT", sales, "RIGHT", 6, 0)
    local current = S.Text(d, S.FONT_SMALL, "LEFT", S.C.gold)
    current:SetPoint("LEFT", buys, "RIGHT", 10, 0)
    local function setKind(k)
      d.kind = k
      current:SetText(k == "sale" and L["Now: sales"] or L["Now: purchases"])
      if sales.SetEnabled then sales:SetEnabled(k ~= "sale"); buys:SetEnabled(k ~= "buy") end
      d:Preview()
    end
    sales:SetScript("OnClick", function() setKind("sale") end)
    buys:SetScript("OnClick", function() setKind("buy") end)
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -82)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(500)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    eb:SetScript("OnTextChanged", function() if d.Preview then d:Preview() end end)
    sf:SetScrollChild(eb)
    d.edit = eb
    local status = S.Text(d, S.FONT, "LEFT")
    status:SetWordWrap(true)
    status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
    status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
    d.status = status
    local import = button(L["Import"], 100)
    import:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
    local undo = button(L["Undo last import"], 130)
    undo:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 14)
    d.import, d.undo = import, undo
    function d:Preview()
      local text = self.edit:GetText() or ""
      if not text:find("%S") then self.status:SetText(""); self.import:SetEnabled(false); return end
      local plan, why = A.TSMImport.Map(text, self.kind)
      if not plan then self.status:SetText(why or "") ; self.import:SetEnabled(false); return end
      local st = plan.stats
      self.status:SetText(L["Would add %s"]:format(A.TSMImport.Summary(st)))
      self.import:SetEnabled(st.sales + st.purchases + st.failures > 0)
    end
    function d:RefreshUndo()
      local last = A.ImportLog.Last(A.DB.Get())
      self.undo:SetEnabled(last ~= nil)
    end
    import:SetScript("OnClick", function()
      local stats, why = A.TSMImport.Run(d.edit:GetText() or "", d.kind, function() d:Preview(); d:RefreshUndo() end)
      if not stats then d.status:SetText(why or "") end
    end)
    undo:SetScript("OnClick", function()
      A.ImportLog.RequestUndo(function() d:Preview(); d:RefreshUndo() end)
    end)
    importFrame = d
    setKind("sale")
  end
  importFrame:Show()
  importFrame:RefreshUndo()
  importFrame:Preview()
  importFrame.edit:SetFocus()
end

-- Paste box for an export string: Merge adds what is missing, Replace swaps everything (asks twice).
local dataFrame
function UI.ShowDataImport()
  if not dataFrame then
    local S = UI.Skin
    local d = S.Dialog("AGBDataImportFrame", 520, 340, L["Import export string"])
    local function button(text, w) return S.Button(d, text, w, nil) end
    local help = S.Text(d, S.FONT_SMALL, "LEFT")
    help:SetWordWrap(true)
    help:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -32)
    help:SetPoint("TOPRIGHT", d, "TOPRIGHT", -16, -32)
    help:SetText(L["Paste an export string below (Ctrl+V). A safety copy is kept first (/agb restore safety)."])
    local sf = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", d, "TOPLEFT", 16, -56)
    sf:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal or GameFontHighlight)
    eb:SetWidth(460)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sf:SetScrollChild(eb)
    d.edit = eb
    local status = S.Text(d, S.FONT, "LEFT")
    status:SetWordWrap(true)
    status:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 16, 44)
    status:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 44)
    d.status = status
    local merge, replace = button(L["Merge"], 110), button(L["Replace all records"], 150)
    replace:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -16, 14)
    merge:SetPoint("RIGHT", replace, "LEFT", -6, 0)
    d.merge, d.replace = merge, replace
    function d:Check()
      self.confirm = nil
      if self.replace.SetText then self.replace:SetText(L["Replace all records"]) end
      local text = self.edit:GetText() or ""
      if not text:find("%S") then self.status:SetText(""); self.merge:SetEnabled(false); self.replace:SetEnabled(false); return end
      local p, why = A.Export.Parse(text)
      if not p then self.status:SetText(S.Color(why, "red")); self.merge:SetEnabled(false); self.replace:SetEnabled(false); return end
      self.status:SetText(string.format(L["Valid string: %d records, made %s"], (p.counts or {}).total or 0, date("%Y-%m-%d %H:%M", p.t or 0)))
      self.merge:SetEnabled(true); self.replace:SetEnabled(true)
    end
    eb:SetScript("OnTextChanged", function() d:Check() end)
    local function run(mode)
      local res, why = A.Export.Import(d.edit:GetText() or "", mode)
      if not res then d.status:SetText(S.Color(tostring(why), "red")); return end
      local msg = A.Export.Describe(res)
      A.Print(L["import: %s"]:format(msg))
      d.edit:SetText("")
      d.status:SetText(msg)
    end
    merge:SetScript("OnClick", function() run("merge") end)
    replace:SetScript("OnClick", function()
      if not d.confirm then
        d.confirm = true
        if replace.SetText then replace:SetText(L["Click again to replace"]) end
        return
      end
      run("replace")
    end)
    dataFrame = d
  end
  dataFrame:Show()
  dataFrame:Check()
  dataFrame.edit:SetFocus()
end
