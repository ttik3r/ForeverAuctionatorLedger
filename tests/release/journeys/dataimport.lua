-- FAL-381: what importing a data string keeps, drops and does not add twice. The string is another PC's export
-- (built in the game's world from that PC's data); the player pastes it into Settings > Data & backups > Import.
local BROKEN = "Release Broken Ore"   -- the record with a wrongly typed field
local POSTED = "Release Import Ore"   -- the posting that is open on the other PC
local KEPT_SALE = "Release Import Herb"
local LIST = "Release Import List"
local TSM_ITEM = 90077                -- a sale here whose item name this client has not loaded

local function dataPage(P, tab)
  P.open("settings")
  local page = P.view().pages.settings
  P.click(page.rows.data)
  P.settingsTab(tab)
  return page
end

local function clickAction(P, page, label)
  local target = { text = P.A.L[label], within = page.scroll }
  local scroll = page.scroll
  while not P.has(target) do
    local before = scroll:GetVerticalScroll()
    P.wheel(scroll, -4)
    if scroll:GetVerticalScroll() == before then break end
  end
  P.click(target)
end

local function paste(P, d, text)
  -- A single clipboard paste, not typing a whole string one character at a time.
  P.press("paste into the import box", d.edit.SetText, d.edit, text)
end

local function postings(P, name)
  local n = 0
  for _, p in pairs(P.db().postings) do if p.itemName == name then n = n + 1 end end
  return n
end

local function sales(P, name)
  local n = 0
  for _, s in ipairs(P.db().sales) do if s.itemName == name then n = n + 1 end end
  return n
end

local function destroyOf(P, itemID)
  for _, r in ipairs(P.db().destroys or {}) do if r.srcItemID == itemID then return r end end
end

-- Opens Import string... and pastes `text` into it; the dialog.
local function openImport(P, text)
  clickAction(P, dataPage(P, "import"), "Import string...")
  local d = AHLedgerDataImportFrame
  if not P.expect(d and d:IsShown(), "Import string opens the paste dialog") then return end
  paste(P, d, text)
  P.expect(d.merge:IsEnabled() and d.replace:IsEnabled(), "the string is valid: Merge and Replace are available")
  return d
end

return {
  {
    name = "data-import-keeps",
    title = "A player imports another PC's export: Replace keeps this machine's state and drops broken records, Merge adds no second posting, TSM matches a sale by item id",
    covers = { "fal-381-import" },
    features = { "Backups, imports and exports" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local text

      -- What this PC holds that no export string carries: Auctionator list pushes that wait, own auctions, cooldowns, and
      -- destroy results measured here. (Set in the save as the earlier sessions left it; no control writes these.)
      P.step("this machine's own state")
      P.game("this PC has its own Auctionator list state, auctions, cooldowns and a measured mill", function()
        local db, now = P.db(), time()
        db.shoppingLists = { [LIST] = true }
        db.shoppingSent = { [LIST] = "sent" }
        db.shoppingPending = { [LIST] = true }
        db.shoppingMirrorGone = { ["Ledger Shopping"] = true }
        db.owned = { ["Hereone-Normal"] = { t = now, list = { { auctionID = 5, itemID = 765, qty = 3 } } } }
        db.cooldowns = { ["Hereone-Normal"] = { [1] = now + 3600 } }
        db.destroys = { { t = now - 50, method = "mill", srcItemID = 765, srcQty = 5, results = { { 39151, 3 } } } }
      end)

      -- Another PC's export: its destroy results, an open posting, a sale with a wrongly typed quantity, a good sale.
      P.step("the string from another PC")
      P.game("another PC exports its records", function()
        local db, now = P.db(), time()
        local other = {}
        for k, v in pairs(db) do other[k] = v end
        local function copy(list) local out = {}; for i, r in ipairs(list or {}) do out[i] = r end; return out end
        other.sales = copy(db.sales)
        other.sales[#other.sales + 1] = { id = 9100001, t = now - 900, char = "Thereone-Normal", house = "Normal-Alliance",
          itemID = 90078, itemName = BROKEN, qty = "lots", gross = 100, cut = 5 }
        other.sales[#other.sales + 1] = { id = 9100002, t = now - 800, char = "Thereone-Normal", house = "Normal-Alliance",
          itemID = 90079, itemName = KEPT_SALE, qty = 2, gross = 400, cut = 20, ah = "faction" }
        other.postings = {}
        for id, p in pairs(db.postings) do other.postings[id] = p end
        other.postings[9100003] = { id = 9100003, t = now - 3600, char = "Thereone-Normal", house = "Normal-Alliance",
          itemID = 90080, itemName = POSTED, qty = 4, remaining = 4, unit = 100, deposit = 5, duration = 12, state = "open" }
        other.destroys = { { t = now - 90, method = "prospect", srcItemID = 2770, srcQty = 5, results = { { 774, 1 } } } }
        other.restrictedFixed, other.twinsFixed = true, true
        text = A.Export.Build(other, now)
      end)
      if not text then return end

      P.step("Replace import: asks twice, no error, the totals still show")
      local d = openImport(P, text)
      if not d then return end
      P.click(d.replace)
      P.eq(P.Ids.text(d.replace), P.A.L["Click again to replace"], "Replace shows its confirmation label")
      P.expect(sales(P, KEPT_SALE) == 0, "the first press replaces nothing")
      P.click(d.replace)
      P.escape()
      P.eq(sales(P, KEPT_SALE), 1, "the string's good sale is in the Ledger")
      P.eq(sales(P, BROKEN), 0, "the sale with a broken quantity is not in the Ledger")
      P.eq(postings(P, POSTED), 1, "the posting that is open on the other PC is in the Ledger")
      for _, key in ipairs({ "stats", "ledger" }) do
        P.open(key)
        P.eq(P.view().page, key, "the " .. key .. " page opens over the imported records")
        P.look("after Replace: " .. key)
      end

      P.step("Replace import keeps this machine's state")
      local db = P.db()
      P.expect(db.shoppingLists and db.shoppingLists[LIST] and db.shoppingSent and db.shoppingSent[LIST]
        and db.shoppingPending and db.shoppingPending[LIST] and db.shoppingMirrorGone and db.shoppingMirrorGone["Ledger Shopping"],
        "the Auctionator list state of this PC is still there")
      P.expect(type(db.owned) == "table" and db.owned["Hereone-Normal"], "this PC's own auctions are still there")
      P.expect(type(db.cooldowns) == "table" and db.cooldowns["Hereone-Normal"], "this PC's cooldowns are still there")
      P.eq(#(db.destroys or {}), 2, "the destroy results measured here and the string's are both there")
      P.expect(destroyOf(P, 765) ~= nil, "the mill measured here is there")
      P.expect(destroyOf(P, 2770) ~= nil, "the prospect from the other PC is there")
      P.eq(db.restrictedFixed, true, "the one-time cleanups stay done: the restricted-lines cleanup")
      P.eq(db.twinsFixed, true, "the one-time cleanups stay done: the twin-failure cleanup")

      P.step("the posting sells on this machine; the same string is merged again")
      P.game("the posting sold here and the auction closed", function()
        for _, p in pairs(P.db().postings) do
          if p.itemName == POSTED then
            p.remaining, p.soldQty, p.state, p.endT, p.auctionID, p.ah = 0, 4, "sold", time() - 60, 77, "faction"
          end
        end
      end)
      d = openImport(P, text)
      if not d then return end
      P.click(d.merge)
      P.escape()
      P.eq(postings(P, POSTED), 1, "Merge adds no second copy of the posting that sold here")
      P.eq(sales(P, KEPT_SALE), 1, "Merge adds no second copy of the sale")
      P.eq(sales(P, BROKEN), 0, "Merge leaves the broken record out as well")
      P.eq(#(P.db().destroys or {}), 2, "Merge adds no destroy result twice")
      for _, key in ipairs({ "stats", "ledger" }) do
        P.open(key)
        P.eq(P.view().page, key, "the " .. key .. " page opens after the Merge")
      end

      P.step("Merge brings in the other PC's destroy results")
      P.game("this PC loses its prospect record", function()
        local keep = {}
        for _, r in ipairs(P.db().destroys) do if r.srcItemID ~= 2770 then keep[#keep + 1] = r end end
        P.db().destroys = keep
      end)
      d = openImport(P, text)
      if not d then return end
      P.click(d.merge)
      P.escape()
      P.expect(destroyOf(P, 2770) ~= nil, "Merge brings the string's destroy result back")
      P.eq(#P.db().destroys, 2, "and the one measured here is kept once")

      P.step("TSM CSV: a row whose item name is not loaded matches the sale already recorded")
      local was
      P.game("the sale was recorded here, and the client has not loaded that item's name", function()
        local now = time()
        table.insert(P.db().sales, { id = 9100010, t = now - 590, char = A.Util.Char(), house = "Normal-Alliance",
          itemID = TSM_ITEM, itemName = "Release Unloaded Herb", qty = 3, gross = 7500, cut = 375 })
        was = C_Item.GetItemNameByID
        C_Item.GetItemNameByID = function(id) if id == TSM_ITEM then return nil end return was(id) end
      end)
      local before = #P.db().sales
      clickAction(P, dataPage(P, "import"), "Import TSM CSV...")
      local t = AHLedgerImportFrame
      if P.expect(t and t:IsShown(), "Import TSM CSV... opens its dialog") then
        paste(P, t, string.format("i:%d,1,3,2500,Buyer,Hereone,%d,Auction", TSM_ITEM, time() - 600))
        P.see("1 already recorded", "the preview counts the row as the sale the Ledger already recorded")
        P.expect(not t.import:IsEnabled(), "there is nothing new to import")
        P.escape()
      end
      P.eq(#P.db().sales, before, "the sales count does not grow")
      P.game("the client loads item names again", function() C_Item.GetItemNameByID = was end)
    end,
  },
}
