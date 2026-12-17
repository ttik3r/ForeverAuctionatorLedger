-- Tests for FAL-601: a vendor or mount line keeps the item it was about (itemID, and its count in itemCount) beside its
-- source text, so the Recent activity and Activity > Other lists show it like an auction row: icon, name, count. The
-- stored text never changes. A line recorded before has only the text: Other.VendorItem reads the name and the count from
-- it, and Other.RowItem finds the id by name. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local O = A.Other

  -- ## The text of a vendor or mount line: name, count, prefix
  do
    local function parts(source, kind)
      local name, count, prefix = O.VendorItem(source, kind)
      return tostring(name) .. "|" .. tostring(count) .. "|" .. tostring(prefix)
    end
    eq(parts("Thread", "vendor"), "Thread|1|nil", "item text: a plain name is one item")
    eq(parts("Linen Cloth \195\151 5", "vendor"), "Linen Cloth|5|nil", "item text: the count after the name")
    eq(parts("Buyback: Sword", "vendor"), "Sword|1|Buyback", "item text: a buyback")
    eq(parts("Buyback: Linen Cloth \195\151 20", "vendor"), "Linen Cloth|20|Buyback", "item text: a buyback of a stack")
    eq(parts("Mount: Brown Horse", "other"), "Brown Horse|1|Mount", "item text: a mount")
    eq(parts("Recipe: Gingerbread Cookie", "vendor"), "Recipe: Gingerbread Cookie|1|nil", "item text: a colon inside the name stays")
    eq(parts("Vendor", "vendor"), "nil|nil|nil", "item text: the generic line names no item")
    eq(parts("Buyback", "vendor"), "nil|nil|nil", "item text: a buyback without a name")
    eq(parts("Mount", "other"), "nil|nil|nil", "item text: a mount without a name")
    eq(parts("Repair", "repair"), "nil|nil|nil", "item text: a repair is no item")
    eq(parts("Sold \195\151 3", "vendor"), "nil|nil|nil", "item text: a folded run's label is no item")
    eq(parts("Wolves Again", "quest"), "nil|nil|nil", "item text: a quest title is no item")
    eq(parts(nil, "vendor"), "nil|nil|nil", "item text: no source")
  end

  -- ## The tracker hands the item to the record it files; a generic line has none
  do
    local v = O.NewVendorTracker()
    v:Open(10)
    v:Declare("sell", "Linen Cloth \195\151 5", 25, 10, 2589, 5)
    local r = v:Money(25, 10.1)[1]
    eq(r.itemID, 2589, "tracker: a sale keeps its item id"); eq(r.itemCount, 5, "tracker: and its count")
    eq(r.source, "Linen Cloth \195\151 5", "tracker: the text is as before")
    v:Declare("buy", "Thread", 10, 11, 2320, 1)
    r = v:Money(-10, 11.1)[1]
    eq(r.itemID, 2320, "tracker: a purchase keeps its item id"); eq(r.itemCount, 1, "tracker: a single item is a count of 1")
    v:Declare("buyback", "Buyback: Sword", 90, 12, 2133, 1)
    r = v:Money(-90, 12.1)[1]
    eq(r.itemID, 2133, "tracker: a buyback keeps its item id"); eq(r.source, "Buyback: Sword", "tracker: the buyback text")
    v:Declare("mount", "Mount: Brown Horse", 100, 13, 5656, 1)
    r = v:Money(-100, 13.1)[1]
    eq(r.kind, "other", "tracker: a mount is an other line"); eq(r.itemID, 5656, "tracker: a mount keeps its item id")
    v:Declare("sell", "Fang", nil, 14)
    r = v:Money(9, 14.1)[1]
    eq(r.itemID, nil, "tracker: an item declared without an id has none"); eq(r.itemCount, nil, "tracker: nor a count")
    -- a change no single action explains: the actions at their expected amounts keep their items, the rest is generic
    v:Declare("sell", "A", 10, 15, 11, 1); v:Declare("sell", "B", 20, 15.01, 22, 2)
    local out = v:Money(35, 15.5)
    eq(#out, 3, "tracker: a split makes three lines")
    eq(out[1].itemID, 11, "tracker: the first split line keeps its item"); eq(out[2].itemID, 22, "tracker: the second keeps its item")
    eq(out[3].source, "Vendor", "tracker: the remainder is generic"); eq(out[3].itemID, nil, "tracker: and has no item")
  end

  -- ## Rows carry the id and count; a folded run stands for several items and has none
  do
    fresh()
    local db = A.DB.Get()
    local function rec(ago, amount, source, more)
      local r = { id = A.DB.NextId(), t = NOW - ago, char = "Hero-Realm", kind = "vendor", amount = amount, source = source }
      for k, val in pairs(more or {}) do r[k] = val end
      db.other[#db.other + 1] = r
      return r
    end
    rec(1000, -100, "Thread \195\151 5", { itemID = 2320, itemCount = 5 })
    rec(900, 40, "Old Fang")
    A.Data.Changed()
    local rows = O.Rows(db, "all", nil, NOW)
    eq(rows[2].itemID, 2320, "rows: the item id reaches the row"); eq(rows[2].itemCount, 5, "rows: and the count")
    eq(rows[1].itemID, nil, "rows: an old line has no id")
    -- three sales inside five minutes fold; the run has no item of its own
    for i = 1, 3 do rec(100 - i, 10, "Junk " .. i, { itemID = 100 + i, itemCount = 1 }) end
    A.Data.Changed()
    local folded = O.Fold(O.Rows(db, "all", nil, NOW))
    eq(folded[1].parts ~= nil, true, "rows: three quick sales fold")
    eq(folded[1].itemID, nil, "rows: a folded run has no item id")
    eq(O.RowItem(folded[1], function() return 1 end), nil, "rows: a folded run is no item line")
  end

  -- ## An item line: its name, count and prefix, and its id: the record's own, else found by the name (an older line), else nil
  do
    local asked = {}
    local function idFor(name) asked[#asked + 1] = name; return ({ Thread = 2320, ["Linen Cloth"] = 2589 })[name] end
    local function item(row, lookup)
      local name, count, prefix, id = O.RowItem(row, lookup)
      return tostring(name) .. "|" .. tostring(count) .. "|" .. tostring(prefix) .. "|" .. tostring(id)
    end
    eq(item({ kind = "vendor", source = "Linen Cloth \195\151 5", itemID = 2589, itemCount = 5 }, idFor), "Linen Cloth|5|nil|2589", "row item: the record's own id and count")
    eq(#asked, 0, "row item: a recorded id is not looked up")
    eq(item({ kind = "vendor", source = "Linen Cloth \195\151 5", itemID = 2589, itemCount = 3 }, idFor), "Linen Cloth|3|nil|2589", "row item: a count edited by hand wins over the text")
    eq(item({ kind = "vendor", source = "Linen Cloth \195\151 5", itemID = 2589 }, idFor), "Linen Cloth|5|nil|2589", "row item: no count stored, the text's count")
    eq(item({ kind = "vendor", source = "Thread \195\151 2" }, idFor), "Thread|2|nil|2320", "row item: an old line is found by its name")
    eq(item({ kind = "vendor", source = "Buyback: Thread" }, idFor), "Thread|1|Buyback|2320", "row item: an old buyback is found by its name")
    eq(item({ kind = "vendor", source = "Unknown Thing \195\151 4" }, idFor), "Unknown Thing|4|nil|nil", "row item: a name nobody knows is still an item line, with no id")
    eq(item({ kind = "vendor", source = "Thread" }, nil), "Thread|1|nil|nil", "row item: without a lookup an old line has no id")
    eq(item({ kind = "other", source = "Mount: Brown Horse", itemID = 5656, itemCount = 1 }, idFor), "Brown Horse|1|Mount|5656", "row item: a mount")
    eq(item({ kind = "vendor", source = "Vendor" }, idFor), "nil|nil|nil|nil", "row item: the generic line is no item line")
    eq(item({ kind = "quest", source = "Thread" }, idFor), "nil|nil|nil|nil", "row item: a quest is no item line, whatever it is called")
    eq(item({ kind = "trainer", source = "Thread" }, idFor), "nil|nil|nil|nil", "row item: a trainer is no item line")
  end
end
