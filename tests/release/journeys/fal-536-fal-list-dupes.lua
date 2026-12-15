-- FAL-536: Auctionator showed "(FAL) Vendor" twice. Its API replaces only the first list of a name, so a second one of the
-- same name stays for good. The Ledger merges them into one at login and with each write, and the Vendor row click and the
-- Vendor page's list button leave one list however often they are used.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

return {
  name = "fal-536-fal-list-dupes",
  title = "A player with \"(FAL) Vendor\" twice in Auctionator ends with one, and the Vendor row click and list button keep it one",
  covers = { "fal-536-fal-list-dupes" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local V = A.ListNames.VENDOR
    local data = {}
    local function count(n) local c = 0; for _, l in ipairs(data) do if l.name == n then c = c + 1 end end; return c end
    local function first(n) for i, l in ipairs(data) do if l.name == n then return i, l end end end

    P.step("Auctionator has the Vendor list twice")
    P.game("a list manager that allows two lists of a name, as Auctionator's does", function()
      local api = Auctionator.API.v1
      Auctionator.Shopping = { ListManager = {
        GetCount = function() return #data end,
        GetByIndex = function(_, i)
          local l = assert(data[i], "List index doesn't exist")
          return { GetName = function() return l.name end, GetAllItems = function() return { unpack(l.items) } end }
        end,
        Delete = function(_, n) table.remove(data, assert(first(n), "List doesn't exist")) end,
      } }
      api.GetShoppingListItems = function(_, n) local _, l = first(n); assert(l, "List does not exist: " .. n); return { unpack(l.items) } end
      api.CreateShoppingList = function(_, n, st)
        local i = first(n)
        if i then table.remove(data, i) end
        data[#data + 1] = { name = n, items = { unpack(st) } }
      end
      api.AlterShoppingListItem = function(_, n, old, new)
        local _, l = first(n); for i, e in ipairs(l.items) do if e == old then l.items[i] = new end end
      end
      data[#data + 1] = { name = V, items = { "Hand picked" } }
      data[#data + 1] = { name = "Mine", items = { "Keep me" } }
      data[#data + 1] = { name = V, items = { "Second" } }
    end)
    P.eq(count(V), 2, "two lists of the name")
    P.game("the add-on tidies its lists", function() A.ListNames.Tidy() end)
    P.eq(count(V), 1, "one is left")
    local _, kept = first(V)
    P.eq(table.concat(kept.items, ","), "Hand picked,Second", "with the entries of both")
    P.eq(count("Mine"), 1, "the player's own list is not touched")

    P.step("a Vendor row's shift-click, twice, keeps one list")
    P.open("vendor")
    P.wait(3)
    local row = rowOf(P, P.view().pages.goldmaking.vd.list, function(d) return d.kind == "under" and d.itemID and d.name end)
    if P.expect(row, "Vendor lists a deal to add") then
      P.shiftClick(row)
      P.shiftClick(row)
      P.eq(count(V), 1, "still one list")
      local _, l = first(V)
      P.eq(#l.items, 3, "the item is on it once, next to the two that were there")
    end

    P.step("a duplicate that comes back is merged by the Vendor page's list button")
    P.game("a second list appears", function() data[#data + 1] = { name = V, items = { "Late" } } end)
    P.ah(true)
    local ap = A.UI.AHPanelFrame()
    for _, tab in ipairs(ap.tabs) do
      if tab.key == "vendor" and tab:IsVisible() then P.click(tab) end
    end
    P.wait(3)
    if P.expect(ap.listBtn and ap.listBtn:IsEnabled(), "the Vendor tab has a list button") then
      P.click(ap.listBtn)
      P.eq(count(V), 1, "one list after the button")
    end
    P.ah(false)
    P.escape()
  end,
}
