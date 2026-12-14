-- Craft cost/profit detail (AHL-89): opens over the Crafts list in Goldmaking when you click a craft row.
-- Shows what Crafting.Breakdown computed for that recipe: a Price -> AH cut -> Sells for (after the cut) ->
-- Materials -> Profit line (the Materials tile is the cost through SkillUp's sub-crafts when that is cheaper, FAL-505; a line
-- under the sale options names the parts to craft),
-- the reagent table (material, price source, units on hand, quantity, unit price, line cost) and, when a
-- reagent has no price, a notice instead of a profit. Nothing here computes a price: the numbers are the
-- Breakdown's, so they equal the Crafts list row of the same recipe. Above the table, Keep - [n] + sets the
-- product's target (Ledger/Targets.lua) and the line under it says what you have and where the shortfall goes.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U, M = A.Util, A.Market

local PAD = 12
local ARROW = 18 -- gap between the tiles
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- Pixel height of a skin font (the text size setting moves it).
local function fh(key) return math.ceil(select(2, S.Fonts[key]:GetFont()) or 12) end

local function money(v) return v and U.CoinsShort(v) or S.Color("-", "dim") end

local function nameOf(id)
  local n = M.NameOf(id)
  if not n then M.RequestName(id); n = L["Item %s"]:format(id) end
  return n
end

-- What an unlearned craft row says about its recipe, as plain lines (the list's tooltip adds them one per line, the detail
-- joins the first `max` of them): the price and payback first, then where to get it, its AH and Merchant's Favor prices, who can learn it.
function UI.CraftLearnLines(r, max)
  local RS, lw, lines = A.RecipeSources, r.learn, {}
  local row = lw.row
  if r.recipePrice then
    lines[#lines + 1] = L["Recipe costs %s"]:format(U.CoinsShort(r.recipePrice))
  else
    lines[#lines + 1] = L["Recipe price unknown: not on the AH and no vendor price seen"]
  end
  if r.payback then lines[#lines + 1] = L["Pays back"] .. ": " .. (r.payback == 1 and L["%s craft"] or L["%s crafts"]):format(r.payback) end
  local where, classic = RS.WhereText(row)
  lines[#lines + 1] = where .. (classic and (" " .. L["(Classic data: not checked in Forever)"]) or "")
  if lw.ah then lines[#lines + 1] = L["On the AH: %s (Auctionator's last price)"]:format(U.CoinsShort(lw.ah)) end
  if lw.favorGold then
    lines[#lines + 1] = L["%d Favor: about %s at the cheapest crate fill"]:format(lw.favor, U.CoinsShort(lw.favorGold))
  end
  if lw.can then
    lines[#lines + 1] = L["%s %d. Can learn: %s"]:format(row.prof, row.skill, RS.Names(lw.can, nil, 99))
  elseif row.prof and row.skill then
    lines[#lines + 1] = L["Needs %s %s"]:format(row.prof, row.skill)
  end
  while max and #lines > max do lines[#lines] = nil end
  return lines
end

-- The sale options line of a craft's breakdown: the AH after the cut (what is expected when the deal math gave a chance
-- to sell) against what a vendor pays for the product (History.VendorPrice, per unit x units per craft), and which is
-- better. Plain text.
function UI.CraftSaleText(itemID, bd)
  local H = A.History
  local unit = H and H.VendorPrice and H.VendorPrice(itemID)
  local vendor = unit and unit * bd.outQty or nil
  local ah = bd.net and (bd.expected or bd.net) or nil
  local cutPct = string.format("%.0f%%", bd.cutRatio * 100)
  local parts = {}
  if ah then
    parts[#parts + 1] = (bd.expected and L["AH %s, net of the %s AH cut (expected)"] or L["AH %s, net of the %s AH cut"]):format(U.CoinsShort(ah), cutPct)
  else
    parts[#parts + 1] = L["AH: no sale price"]
  end
  parts[#parts + 1] = vendor and L["vendor %s"]:format(U.CoinsShort(vendor)) or L["vendor: no sell price"]
  if ah and vendor and ah ~= vendor then
    parts[#parts + 1] = (ah > vendor and L["better: the AH, by %s"] or L["better: the vendor, by %s"]):format(U.CoinsShort(math.abs(ah - vendor)))
  end
  return L["Sale options:"] .. " " .. table.concat(parts, "; ") .. "."
end

-- The table's lines: the raw materials of the sub-crafts when the cost goes through them (bd.sub, so the table adds up to the
-- Materials tile), else the recipe's own reagents.
local function linesOf(bd) return bd.sub and bd.sub.materials or bd.reagents end

-- The line under the sale options when SkillUp Forever's sub-crafts make the materials cheaper (bd.sub, FAL-505): which
-- parts to craft and what the materials cost that way against buying them. Plain text.
function UI.CraftSubText(bd)
  local sub = bd.sub
  local parts = {}
  for _, p in ipairs(sub.parts) do
    parts[#parts + 1] = nameOf(p.itemID) .. " (" .. (p.crafts == 1 and L["%s craft"] or L["%s crafts"]):format(p.crafts) .. ")"
  end
  return L["Crafting the parts: %s. Materials cost %s instead of %s."]:format(table.concat(parts, ", "), U.CoinsShort(bd.cost), U.CoinsShort(bd.direct))
end

-- parent: the page frame; anchor: the frame the detail sits under (same place as the list);
-- onBack(): back to the list; onPeek(itemID): show the product in the item peek.
-- Returns { frame, Show(row, breakdown), Hide() }.
function UI.CreateCraftDetail(parent, anchor, onBack, onPeek)
  local d = { rows = {} }
  local f = S.Panel(parent, { role = "main" })
  f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  f:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  f:Hide()
  d.frame = f

  -- Head: Back, the product, Item details (the peek).
  d.back = S.FitWidth(S.Button(f, L["< Crafts"], 80, "compact", function() onBack() end), 80)
  d.peekButton = S.FitWidth(S.Button(f, L["Item details"], 110, "compact", function() if d.row then onPeek(d.row.itemID) end end), 110)
  -- Guide me (FAL-500): an unlearned recipe's source through Polestar, shown only while it can guide
  d.guideButton = S.FitWidth(S.Button(f, L["Guide me (Polestar)"], 130, "compact", function()
    local lw = d.row and d.row.learn
    if lw then UI.GuideToRecipe(lw.recipeItem) end
  end), 130)
  d.guideButton:Hide()
  d.title = S.Text(f, S.FONT_TITLE, "LEFT", C.head)

  -- The five tiles with arrows between them, in reading order.
  local TILES = { "price", "cut", "sell", "cost", "profit" }
  d.order = TILES
  d.tiles, d.arrows = {}, {}
  for i, key in ipairs(TILES) do
    local t = S.Panel(f, { role = "side" })
    t.label = S.Label(t, "", C.label)
    t.value = S.Text(t, S.FONT_NORMAL, "LEFT", C.text)
    d.tiles[key] = t
    if i < #TILES then
      local a = S.Text(f, S.FONT_NORMAL, "CENTER", C.dim)
      a:SetText(">")
      d.arrows[i] = a
    end
  end

  d.note = S.Text(f, S.FONT_SMALL, "LEFT", C.muted)
  d.note:SetWordWrap(true)
  d.warn = S.Text(f, S.FONT_SMALL, "LEFT", C.orange)
  d.warn:SetWordWrap(true)
  d.sale = S.Text(f, S.FONT_SMALL, "LEFT", C.text)
  d.sale:SetWordWrap(true)
  d.sub = S.Text(f, S.FONT_SMALL, "LEFT", C.text)
  d.sub:SetWordWrap(true)
  d.learn = S.Text(f, S.FONT_SMALL, "LEFT", C.muted)
  d.learn:SetWordWrap(true)
  d.learnMax = 3

  -- Keep: the product's target. Enter in the box sets it; - and + step it; 0 removes it.
  local T = A.Targets
  d.keepLabel = S.Label(f, L["TARGET"], C.label)
  d.minus = S.Button(f, "-", 26, "compact", function() d:SetKeep(d:Keep() - 1) end)
  d.field = S.SearchBox(f, "0")
  d.field:SetWidth(52)
  d.field.edit:SetNumeric(true)
  d.field.edit:SetMaxLetters(5)
  d.field.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); d:SetKeep(tonumber(self:GetText()) or 0) end)
  d.field.edit:HookScript("OnEditFocusLost", function() d:ShowKeep() end)
  d.plus = S.Button(f, "+", 26, "compact", function() d:SetKeep(d:Keep() + 1) end)
  d.keepNote = S.Text(f, S.FONT_SMALL, "LEFT", C.muted)
  d.keepNote:SetWordWrap(true)

  -- Reagent table.
  d.head = CreateFrame("Frame", nil, f)
  d.cols = {}
  for _, def in ipairs({ { "name", L["Material"], "LEFT" }, { "source", L["Price from"], "LEFT" }, { "held", L["Have"], "RIGHT" },
      { "qty", L["Qty"], "RIGHT" }, { "unit", L["Each"], "RIGHT" }, { "cost", L["Cost"], "RIGHT" } }) do
    local fs = S.Label(d.head, def[2], C.label)
    fs:SetJustifyH(def[3])
    d.cols[def[1]] = fs
  end
  d.rule = S.Divider(f, C.label, 0.35)

  local function row(i)
    local r = d.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, f)
    r.sep = r:CreateTexture(nil, "BACKGROUND")
    r.sep:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    r.sep:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
    r.sep:SetHeight(1)
    S.SetColor(r.sep, C.rowline)
    r.f = {}
    for key, just in pairs({ name = "LEFT", source = "LEFT", held = "RIGHT", qty = "RIGHT", unit = "RIGHT", cost = "RIGHT" }) do
      r.f[key] = S.Text(r, S.FONT_SMALL, just, key == "source" and C.muted or C.text)
    end
    d.rows[i] = r
    return r
  end

  -- Column widths scale with the text size and hold their header; the Price from column goes when the room is short.
  local function widths(total)
    local k = math.max(1, fh("small") / 12)
    local w = { source = math.ceil(100 * k), held = math.ceil(46 * k), qty = math.ceil(36 * k), unit = math.ceil(84 * k), cost = math.ceil(90 * k) }
    for key, cw in pairs(w) do w[key] = math.max(cw, math.ceil(d.cols[key]:GetUnboundedStringWidth()) + 10) end -- the header fits
    if total - (w.source + w.held + w.qty + w.unit + w.cost) < math.ceil(150 * k) then w.source = 0 end
    return w
  end

  local function place(fs, owner, point, x, w)
    fs:ClearAllPoints()
    fs:SetPoint(point, owner, point, x, 0)
    fs:SetWidth(w)
  end

  -- Lays the columns of `owner` (a header or a row): cost at the right edge, then each, qty, have, source;
  -- the name takes what is left.
  local function columns(owner, fs, w)
    local x = 0
    for _, key in ipairs({ "cost", "unit", "qty", "held", "source" }) do
      local cw = w[key]
      fs[key]:SetShown(cw > 0)
      if cw > 0 then
        place(fs[key], owner, "RIGHT", -x - 4, cw - 8)
        x = x + cw
      end
    end
    fs.name:ClearAllPoints()
    fs.name:SetPoint("LEFT", owner, "LEFT", 4, 0)
    fs.name:SetPoint("RIGHT", owner, "RIGHT", -x - 4, 0)
  end

  -- The unlearned recipe's paragraph: the first `learnMax` lines of UI.CraftLearnLines (3 = price, payback, where; the
  -- layout takes the third off when the reagent table would not fit under it).
  function d:SetLearn()
    local r = self.row
    self.learn:SetText(r and r.unlearned and (L["Unlearned recipe:"] .. " " .. table.concat(UI.CraftLearnLines(r, self.learnMax), "; ") .. ".") or "")
  end

  function d:Layout()
    if not f:IsVisible() or not self.bd then return end -- closed window: the page's refresh on open lays it out
    local W = f:GetWidth() or 0
    if W <= 0 then W = 780 end
    local H = f:GetHeight() or 0
    local inner = W - 2 * PAD
    local y = 8
    -- head
    local headH = math.max(24, fh("title") + 2)
    self.back:ClearAllPoints()
    self.back:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y - (headH - 24) / 2)
    self.peekButton:ClearAllPoints()
    self.peekButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -y - (headH - 24) / 2)
    self.title:ClearAllPoints()
    self.title:SetPoint("LEFT", self.back, "RIGHT", 12, 0)
    self.guideButton:ClearAllPoints()
    self.guideButton:SetPoint("TOPRIGHT", self.peekButton, "TOPLEFT", -6, 0)
    self.title:SetPoint("RIGHT", self.guideButton:IsShown() and self.guideButton or self.peekButton, "LEFT", -12, 0)
    y = y + headH + 6
    -- tiles: as tall as the tallest label and value measure (coin icons run taller than the font), 5 px above and
    -- below, 4 px between
    local labelH, valueH = fh("label"), fh("normal")
    for _, t in pairs(self.tiles) do
      labelH = math.max(labelH, math.ceil(t.label:GetStringHeight() or 0))
      valueH = math.max(valueH, math.ceil(t.value:GetStringHeight() or 0))
    end
    local tileH = labelH + valueH + 14
    local n = #self.order
    local tw = math.floor((inner - (n - 1) * ARROW) / n)
    for i, key in ipairs(self.order) do
      local t = self.tiles[key]
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (i - 1) * (tw + ARROW), -y)
      t:SetSize(tw, tileH)
      t.label:ClearAllPoints()
      t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 8, -5)
      t.label:SetPoint("TOPRIGHT", t, "TOPRIGHT", -8, -5)
      t.value:ClearAllPoints()
      t.value:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 8, 5)
      t.value:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -8, 5)
      if self.arrows[i] then
        self.arrows[i]:ClearAllPoints()
        self.arrows[i]:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + i * tw + (i - 1) * ARROW, -y)
        self.arrows[i]:SetSize(ARROW, tileH)
      end
    end
    y = y + tileH + 6
    -- notes: the recipe and sale line, the missing-price notice, the sale options and, for an unlearned recipe, its price
    for _, fs in ipairs({ self.note, self.warn, self.sale, self.sub, self.learn }) do
      fs:ClearAllPoints()
      if fs:GetText() and fs:GetText() ~= "" then
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
        fs:SetWidth(inner)
        local h = math.max(fh("small"), math.ceil(fs:GetStringHeight() or 0))
        fs:SetHeight(h)
        fs:Show()
        y = y + h + 1
      else
        fs:Hide()
      end
    end
    y = y + 2
    -- keep: the label, - [n] + on one line, the have / short line under it
    local kh = math.max(S.Compact("btnH"), fh("normal") + 6)
    self.keepLabel:ClearAllPoints()
    self.keepLabel:SetPoint("LEFT", f, "TOPLEFT", PAD, -(y + kh / 2))
    self.minus:ClearAllPoints()
    self.minus:SetPoint("LEFT", self.keepLabel, "RIGHT", 10, 0)
    self.field:ClearAllPoints()
    self.field:SetPoint("LEFT", self.minus, "RIGHT", 4, 0)
    self.field:SetWidth(math.ceil(52 * math.max(1, fh("normal") / 12)))
    self.plus:ClearAllPoints()
    self.plus:SetPoint("LEFT", self.field, "RIGHT", 4, 0)
    y = y + kh + 4
    self.keepNote:ClearAllPoints()
    self.keepNote:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    self.keepNote:SetWidth(inner)
    local nh = math.max(fh("small"), math.ceil(self.keepNote:GetStringHeight() or 0))
    self.keepNote:SetHeight(nh)
    y = y + nh + 6
    -- table
    local w = widths(inner)
    local lh = fh("label") + 6
    self.head:ClearAllPoints()
    self.head:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    self.head:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -y)
    self.head:SetHeight(lh)
    columns(self.head, self.cols, w)
    self.rule:ClearAllPoints()
    self.rule:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(y + lh))
    self.rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(y + lh))
    y = y + lh + 1
    local n = #linesOf(self.bd)
    local floorH = fh("small") + 4
    if H > 0 and self.learnMax > 2 and self.row and self.row.unlearned and y + n * floorH + 6 > H then
      self.learnMax = 2
      self:SetLearn()
      return self:Layout()
    end
    -- rows share the room left, up to 26 px; past the learn paragraph's cut they close to the text plus 2 px before the
    -- table runs out of the panel (a wrapped Crafts toolbar at a big text size)
    local rh = floorH
    if H > 0 and n > 0 then rh = math.max(fh("small") + 2, math.min(S.RowH(26), math.floor((H - y - 6) / n))) end
    for i = 1, math.max(n, #self.rows) do
      local r = self.rows[i]
      if r then
        r:SetShown(i <= n)
        if i <= n then
          r:ClearAllPoints()
          r:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(y + (i - 1) * rh))
          r:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(y + (i - 1) * rh))
          r:SetHeight(rh)
          columns(r, r.f, w)
        end
      end
    end
  end

  -- rowData: the Crafts list row; bd: Crafting.Breakdown of it. With the deal math (bd.expected) the profit is what a
  -- craft is expected to bring (its chance to sell within a day, the deposit lost when it does not) less the materials.
  function d:Show(rowData, bd)
    self.row, self.bd = rowData, bd
    -- a redraw after Keep stepped to 0 (no row) keeps the set the row was in
    local db = A.DB.Get()
    local e = T.Items(db)[rowData.itemID]
    if e or self.keepItem ~= rowData.itemID then self.keepSet = T.Active(db, e, time()) and e.set or nil end
    self.keepItem = rowData.itemID
    f:Show()
    self.title:SetText(rowData.itemName)
    local rec = rowData.recipe
    local made = bd.outQty == 1 and L["1 unit"] or L["%s units"]:format(bd.outQty)
    local bits = { (rec.p and (rec.p .. ", ") or "") .. (#rec.r == 1 and L["%s material"] or L["%s materials"]):format(#rec.r) .. ", " .. L["makes %s per craft"]:format(made) }
    if rowData.canCraft and rowData.canCraft > 0 then bits[#bits + 1] = L["%s craftable from what you hold"]:format(rowData.canCraft) end
    local cutPct = string.format("%.0f%%", bd.cutRatio * 100)
    self.tiles.price.label:SetText((L["Price"]):upper())
    self.tiles.price.value:SetText(money(bd.gross and math.floor(bd.gross)))
    self.tiles.cut.label:SetText((L["AH cut %s"]:format(cutPct)):upper())
    self.tiles.cut.value:SetText(bd.cutAmt and S.Color("-" .. U.CoinsShort(bd.cutAmt), "red") or money(nil))
    self.tiles.sell.label:SetText((bd.expected and L["Expected"] or L["Sells for"]):upper())
    self.tiles.sell.value:SetText(money(bd.expected or bd.net))
    self.tiles.cost.label:SetText((L["Materials"]):upper())
    self.tiles.cost.value:SetText(money(bd.cost))
    self.tiles.profit.label:SetText((bd.margin and L["Profit (%s)"]:format(string.format("%+.0f%%", bd.margin * 100)) or L["Profit"]):upper())
    self.tiles.profit.value:SetText(bd.profit and S.Signed(bd.profit) or S.Color(L["unknown"], "dim"))

    if bd.unitSell then
      local price, named = (bd.outQty > 1 and (bd.outQty .. " x ") or "") .. U.CoinsShort(bd.unitSell), A.Crafting.NamedSources({ bd.sellSource })[1]
      bits[#bits + 1] = named and L["%s each, %s"]:format(price, named) or L["%s each"]:format(price)
    end
    if bd.chance then
      bits[#bits + 1] = L["%d%% sell chance in a day; the deposit is lost when it does not"]:format(math.floor(bd.chance * 100 + 0.5))
    end
    if bd.perHour then
      bits[#bits + 1] = L["%s an hour at your pace of %.1f crafts an hour"]:format(U.CoinsShort(bd.perHour), bd.craftsPerHour)
    end
    if bd.deposit then bits[#bits + 1] = L["deposit %s if posted for 24h, back when it sells"]:format(U.CoinsShort(bd.deposit)) end
    self.note:SetText(table.concat(bits, "; "))
    if bd.profit then
      self.warn:SetText("")
    else
      local names = {}
      for _, id in ipairs(bd.missing) do names[#names + 1] = nameOf(id) end
      self.warn:SetText(L["Profit unknown: %s%s. Scan the AH so Auctionator has a price."]:format(bd.reason,
        #names > 0 and (" (" .. table.concat(names, ", ") .. ")") or ""))
    end
    self.sale:SetText(UI.CraftSaleText(rowData.itemID, bd))
    self.sub:SetText(bd.sub and UI.CraftSubText(bd) or "")
    self.learnMax = 3
    self:SetLearn()
    self.guideButton:SetShown(rowData.unlearned == true and rowData.learn ~= nil and A.Polestar.CanGuide())

    for i, line in ipairs(linesOf(bd)) do
      local r = row(i)
      r.f.name:SetText(nameOf(line.itemID))
      r.f.source:SetText(line.source and (A.Crafting.SOURCE_LABEL[line.source] or line.source) or "")
      local held = line.held
      r.f.held:SetText(held and S.Color(tostring(held), held >= line.qty and "green" or "dim") or "")
      r.f.qty:SetText(tostring(line.qty))
      r.f.unit:SetText(line.unit and U.CoinsShort(line.unit) or S.Color(L["no price"], "orange"))
      r.f.cost:SetText(line.cost and U.CoinsShort(line.cost) or S.Color("-", "dim"))
    end
    self:ShowKeep()
    self:Layout()
  end

  -- The product's keep that counts now (0 = no target; a row in an ended set does not count).
  function d:Keep()
    return self.row and T.Keep(A.DB.Get(), self.row.itemID, time()) or 0
  end

  -- keepSet: the live set the product's row was in while the detail is open, so stepping to 0 (which drops the row)
  -- and back up puts it back there. A row in an ended set is no target: Targets.SetKeep moves it out on a new keep.
  function d:SetKeep(n)
    if not self.row then return end
    local db, id = A.DB.Get(), self.row.itemID
    local opts = { recipe = (A.CraftStock.Recipe(db, id, self.row.recipeID)) }
    local set = self.keepSet and T.Store(db).sets[self.keepSet]
    if not T.Items(db)[id] and set and not T.Ended(set, time()) then opts.set = self.keepSet end
    T.SetKeep(db, id, math.max(0, n), opts)
    self:ShowKeep()
  end

  -- The box shows the keep; the line under it what you have and whether the shortfall is on the list.
  function d:ShowKeep()
    if not self.row then return end
    local db, now, id = A.DB.Get(), time(), self.row.itemID
    local keep = self:Keep()
    local have = T.Have(db, now)[id] or 0
    if not self.field.edit:HasFocus() then self.field:SetText(tostring(keep)) end
    local text = L["Have %s across your characters."]:format(have)
    local short = math.max(0, keep - have)
    if keep == 0 then
      text = text .. " " .. L["No target: set one and what is short goes on \"%s\"."]:format(T.LIST_NAME)
    elseif short == 0 then
      text = text .. " " .. L["Stocked: nothing goes on \"%s\"."]:format(T.LIST_NAME)
    else
      local r = T.Row(db, id, now)
      text = text .. " " .. (r and r.onList and L["Short %s: goes on \"%s\"."]:format(short, T.LIST_NAME)
        or L["Short %s: not on \"%s\" (%s)."]:format(short, T.LIST_NAME, r and T.Status(r) or T.WHY_TEXT.ended))
    end
    self.keepNote:SetText(text)
    self.minus:SetEnabled(keep > 0)
  end

  function d:Hide()
    f:Hide()
    self.row, self.bd, self.keepSet, self.keepItem = nil, nil, nil, nil
  end

  f:SetScript("OnSizeChanged", function() d:Layout() end)
  S.OnRelayout(function() d:Layout() end)
  return d
end
