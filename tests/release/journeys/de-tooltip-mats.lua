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
    local saved = { GetItemInfo = GetItemInfo, Current = A.History.Current, Auctionator = Auctionator }
    P.step("hover green armor whose materials Auctionator does not price")
    P.game("the item is known and Auctionator has only its own disenchant price", function()
      function GetItemInfo() return "Mail Coif", nil, 2, 22, nil, nil, nil, nil, "INVTYPE_HEAD", nil, nil, 4, 4 end
      A.History.Current = function() return nil end
      Auctionator = { API = { v1 = { GetDisenchantPriceByItemID = function() return 1629 end } } }
      IS.Invalidate()
    end)
    local lines = A.Tooltip.DisenchantLines(IS.Destroy({ itemID = 6 }, A.Util.Now and A.Util.Now() or time()))
    P.expect(lines and #lines > 1, "the materials are listed under the value")
    P.expect(lines and lines[1]:find("Auctionator, materials not priced", 1, true), "the line says why", lines and lines[1])
    P.expect(lines and lines[2] and lines[2]:find("Strange Dust", 1, true) and lines[2]:find("no price", 1, true), "a material shows its chance and no price", lines and lines[2])
    P.game("restore", function() GetItemInfo, A.History.Current, Auctionator = saved.GetItemInfo, saved.Current, saved.Auctionator; IS.Invalidate() end)
  end,
}
