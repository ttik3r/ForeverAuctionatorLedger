-- FAL-591 (with FAL-592's "you never sold one" rule): the sell verdict says VENDOR for junk, a grey item or white gear (weapon
-- or armor), until the player has sold it on the AH, whatever the AH pays and whatever the scans say about it; the
-- tooltip's runner-up row and the My Bags hover say what the AH would net and that the player never sold one.
local SCRAPS, LINEN, SWORD = 2934, 2589, 15210 -- a grey item, a white trade good, a gear item priced up for the white-gear check
local GREY, WHITE, GREEN = 0, 1, 2

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
local function hoverItem(P, id)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
  end)
end

-- The tooltip's rows as the player reads them: the left text, two spaces, the right text.
local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end
local function rowWith(P, text)
  for _, r in ipairs(rows(P)) do if r:find(text, 1, true) then return r end end
end

-- Hourly scan entries { t, units, lowest price } of the last `n` hours: `share` of the units clear each hour.
local function ring(units, share, n)
  local r, now = {}, time()
  for i = 0, n do
    r[#r + 1] = { now - (n - i) * 3600, math.floor(units + 0.5), 100 + (share > 0 and i or 0) }
    units = units * (1 - share)
  end
  return r
end

-- The bag row of an item on the Bags page: the player wheels each column (a long one lists the cheap items last) until the
-- item's row shows. Returns the row and its column's index.
local function bagRow(P, id)
  for ci, col in ipairs(P.view().pages.bags.columns.cols) do
    for _ = 0, 30 do
      for _, r in ipairs(col.rows) do
        if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r, ci end
      end
      local before = col.offset
      P.wheel(col.frame, -1)
      if col.offset == before then break end
    end
    for _ = 0, 30 do
      if col.offset == 0 then break end
      P.wheel(col.frame, 1)
    end
  end
end

return {
  name = "fal-591-verdict-junk",
  title = "A player hovers junk, grey items and white gear, and the sell verdict says VENDOR with what the AH would net, until she sells it on the AH",
  covers = { "fal-591-verdict-junk" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local quality = {}
    P.game("the client reports an item's quality from this table, so a gear item can be white", function()
      local info = C_Item.GetItemInfo
      function C_Item.GetItemInfo(x)
        local r = { info(x) }
        local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
        if id and quality[id] and r[1] then r[3] = quality[id] end
        return unpack(r, 1, 13)
      end
    end)
    P.step("Settings > Prices and deals > Item tooltip lines: show the runner-up row")
    P.tipLine("runnerUp", "always")
    P.escape()

    P.step("a white trade good is no junk: Linen Cloth says AH")
    hoverItem(P, LINEN)
    P.expect(rowWith(P, "Ledger") and rowWith(P, "Ledger"):find("AH", 1, true), "the header says AH", P.tooltip())
    P.expect(not rowWith(P, "never sold"), "no junk row on linen", P.tooltip())

    P.step("a grey item whose AH price beats the vendor's says VENDOR, with what the AH would net")
    hoverItem(P, SCRAPS)
    local header, held = rowWith(P, "Ledger"), rowWith(P, "never sold")
    P.expect(header and header:find("VENDOR", 1, true), "the header says VENDOR", P.tooltip())
    P.expect(held and held:find("AH would net %d+", 1, false), "a row says what the AH would net", P.tooltip())
    P.expect(held and held:find("but you never sold one", 1, true), "and why it lost: she never sold one", P.tooltip())
    P.expect(held and held:find("+%d+"), "with the gain over the vendor at its right", held)
    P.look("the grey item's tooltip", { GameTooltip })

    P.step("AH scans that count its listings as cleared do not make it sell")
    P.game("Auctionator's scans of the last 16 hours show the scraps clearing", function()
      local db = P.db()
      db.scanDiff = db.scanDiff or {}
      local house = A.ScanDiff.House()
      db.scanDiff[house] = db.scanDiff[house] or {}
      db.scanDiff[house][SCRAPS] = ring(400, 0.2, 16)
      A.ScanDiff.version = A.ScanDiff.version + 1
      A.Data.Changed(); A.ItemStats.Invalidate()
    end)
    local chance = A.SellChance.Chance(SCRAPS, { db = P.db(), now = time(), ah = A.Util.AH() })
    P.expect(chance.confidence == "inferred" and not chance.noData and (chance.sold or 0) == 0, "the scans give it a chance and she sold none", tostring(chance.confidence))
    hoverItem(P, SCRAPS)
    P.expect(rowWith(P, "Ledger") and rowWith(P, "Ledger"):find("VENDOR", 1, true), "still VENDOR", P.tooltip())
    P.expect(rowWith(P, "never sold"), "still the never sold row", P.tooltip())

    P.step("My Bags: the stack sits under Sell to a vendor and its hover says what the AH would net")
    P.bagAdd(SCRAPS, 5)
    P.open("bags")
    P.wait(4)
    local row = bagRow(P, SCRAPS)
    if P.expect(row, "the bags list the scraps") then
      local tip = P.hover(row) or ""
      P.expect(tip:find("Vendor x%d+"), "the hover names the vendor as the best way for the stack", tip)
      P.expect(tip:find("AH would net", 1, true) and tip:find("but you never sold one", 1, true), "and what the AH would net and why it lost", tip)
      P.unhover()
      P.eq(row.e.it.verdict.best, "vendor", "the row's verdict is the vendor")
    end

    P.step("white gear she never sold: a white sword whose AH price is far above the vendor's says VENDOR")
    P.game("the sword is a white weapon priced at 60s on the AH", function()
      quality[SWORD] = WHITE
      local data, key = P.PG.data, tostring(SWORD)
      for _, e in ipairs(data.hist[key]) do e.minSeen, e.maxSeen = 6000, 6000 end
      data.cur[key] = 6000
      Auctionator.Database.db[key].m = 6000
      A.History.Bump(); A.ItemStats.Invalidate()
    end)
    hoverItem(P, SWORD)
    P.expect(rowWith(P, "Ledger") and rowWith(P, "Ledger"):find("VENDOR", 1, true), "the white sword says VENDOR", P.tooltip())
    P.expect(rowWith(P, "never sold"), "with the never sold row", P.tooltip())
    P.step("the same sword as a green item is no junk")
    P.game("the sword is green again", function() quality[SWORD] = GREEN; A.ItemStats.Invalidate() end)
    hoverItem(P, SWORD)
    P.expect(not rowWith(P, "never sold"), "no never sold row for green gear", P.tooltip())

    P.step("she posts the scraps at the Auction House and they sell: the junk rule no longer holds the AH back")
    P.ah(true)
    P.wait(1)
    P.ahPost(SCRAPS, 1, 24, { deposit = 1 })
    P.ah(false)
    P.ahSell(SCRAPS, 1, 24, 1)
    P.escape()
    P.mail.open()
    P.wait(0.2)
    local seen = {}
    for _, letter in ipairs(P.mail.list()) do
      seen[letter.subject] = (seen[letter.subject] or 0) + 1
      P.click({ text = letter.subject, within = InboxFrame, n = seen[letter.subject] })
    end
    P.wait(0.2)
    for i = #P.mail.list(), 1, -1 do
      local m = P.mail.list()[i]
      if m.money > 0 or #m.items > 0 then P.mail.clickTake(i); P.wait(0.2) end
    end
    P.mail.close()
    P.game("the tooltip's numbers are read again", function() A.ItemStats.Invalidate() end)
    chance = A.SellChance.Chance(SCRAPS, { db = P.db(), now = time(), ah = A.Util.AH() })
    P.expect((chance.sold or 0) > 0, "the sale is recorded", tostring(chance.sold))
    hoverItem(P, SCRAPS)
    P.expect(not rowWith(P, "never sold"), "no never sold row once she sold one", P.tooltip())
    P.expect(rowWith(P, "Ledger") and rowWith(P, "Ledger"):find("AH", 1, true) and not rowWith(P, "Ledger"):find("VENDOR", 1, true), "the verdict is AH again", P.tooltip())
  end,
}
