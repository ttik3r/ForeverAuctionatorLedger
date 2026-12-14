-- FAL-393: the disenchant tooltip lists the materials and chances even when Auctionator's price stands in.
return {
  name = "de-tooltip-mats",
  title = "A player hovers disenchantable gear whose dust and shards have no price, and still sees what it gives",
  covers = { "fal-393-de-tooltip-mats" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local IS = A.ItemStats
    local saved = { GetItemInfo = C_Item.GetItemInfo, Current = A.History.Current, Auctionator = Auctionator }
    P.step("hover green armor whose materials Auctionator does not price")
    P.game("the item is known and Auctionator has only its own disenchant price", function()
      -- The client has no global GetItemInfo: the add-on reads the item's quality, level and class through C_Item.
      function C_Item.GetItemInfo() return "Mail Coif", nil, 2, 22, nil, nil, nil, nil, "INVTYPE_HEAD", nil, nil, 4, 4 end
      A.History.Current = function() return nil end
      Auctionator = { API = { v1 = { GetDisenchantPriceByItemID = function() return 1629 end } } }
      IS.Invalidate()
    end)
    local d = IS.Destroy({ itemID = 6 }, A.Util.Now and A.Util.Now() or time())
    -- The lines are two-column rows: the header names the source with its value on the right, then one indented row per
    -- material with its odds on the left and its value on the right.
    local rows = A.Tooltip.DisenchantLines(d)
    P.expect(rows and #rows > 1, "the materials are listed under the value")
    P.expect(rows and rows[1].text:find("Auctionator, materials not priced", 1, true), "the header says why", rows and rows[1].text)
    P.eq(rows and P.Ids.plain(rows[1].right), P.Ids.plain(A.Util.CoinsShort(d.net)), "the header's value is on the right")
    local mat = rows and rows[2]
    P.expect(mat and mat.text:find("Strange Dust", 1, true) and mat.text:find("%d%%"), "a material shows its name and chance on the left", mat and mat.text)
    P.eq(mat and P.Ids.plain(mat.right), "no price", "and no price on the right")
    P.game("restore", function() C_Item.GetItemInfo, A.History.Current, Auctionator = saved.GetItemInfo, saved.Current, saved.Auctionator; IS.Invalidate() end)
  end,
}
