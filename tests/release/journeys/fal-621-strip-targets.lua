-- Targets is gone (FAL-621). A save from before, with targets and the craft stocks before them, loads clean after a
-- /reload and drops both; Crafts, a craft's detail and the Sniper have no Targets button or Target box; /fal target and
-- /fal craftlist answer with the command list; the "(FAL) Targets" Auctionator List and its old names go at login when
-- the AH is closed, and wait for the AH to close when it is open, hand-added entries and all.
local LINEN = 2589
local OLD = { "(FAL) Targets", "Ledger Targets", "AHLedger Crafts" }

local function chatFrom(P, mark)
  local out = {}
  for i = mark + 1, #P.PG.chat do
    local line = P.Ids.plain(P.PG.chat[i])
    if line:sub(1, 2) ~= "> " then out[#out + 1] = line end -- not the typed command itself
  end
  return table.concat(out, "\n")
end

-- the old lists as an older version left them, one entry added by hand, and a list of the player's own
local function oldLists(P)
  P.game("Auctionator still has the old Targets lists, one with an entry added by hand, and a list of the player's own", function()
    local lists = P.PG.data.shoppingLists
    lists["(FAL) Targets"] = { '"Linen Cloth";;0;0;0;0;0;0;0;0;20', '"Hand picked";;0;1' }
    lists["Ledger Targets"] = { '"Silk Cloth";;0;0;0;0;0;0;0;0;5' }
    lists["AHLedger Crafts"] = { '"Wool Cloth";;0;1' }
    lists["Mine"] = { '"Not ours";;0;1' }
    P.db().listsDropped = nil
  end)
end

local function gone(P, why)
  local lists = P.PG.data.shoppingLists
  for _, name in ipairs(OLD) do P.expect(lists[name] == nil, why .. ": " .. name .. " is gone") end
  P.expect(lists["Mine"] and #lists["Mine"] == 1, why .. ": the player's own list is untouched")
  P.eq(P.db().listsDropped, true, why .. ": marked done in the save")
end

return {
  name = "fal-621-strip-targets",
  title = "After Targets is removed, an old save loads clean, no Targets control is left and the old Targets lists go once",
  covers = { "fal-621-strip-targets" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  phases = {
    function(P)
      P.step("a save from before 0.1.7 holds targets, a dated set, the stock cap and craft stocks")
      P.game("the save as an older version wrote it", function()
        local db = P.db()
        db.version = 4
        db.targets = { items = { [LINEN] = { keep = 40, t = time() } }, sets = { { id = 1, name = "Raid", day = time() + 86400 } }, cap = 20 }
        db.craftStock = { [LINEN] = 10 }
      end)
    end,
    function(P)
      local A, L = P.A, P.A.L
      local db = P.db()

      P.step("after the /reload the old save loaded clean: targets and craft stocks are gone, the raid marker stays")
      P.eq(db.targets, nil, "the targets store is gone")
      P.eq(db.craftStock, nil, "the craft stocks are gone")
      P.eq(db.version, A.DB.VERSION, "the save is on the current version")
      local marker
      for _, m in ipairs(db.settings.phaseMarkers or {}) do if m.short == "Raids open" and m.label:find("^Raids open") then marker = m end end
      P.expect(marker, "the 9 Dec raid marker from the v5 migration is in Phases")

      P.step("Crafts has no Targets button, a craft's detail no Target box")
      P.open("crafts")
      local page = P.view().pages.goldmaking
      P.eq(page.targetsButton, nil, "the Crafts page has no Targets button")
      P.notSee("Targets", "nothing on Crafts says Targets")
      local row
      for _, c in ipairs(P.all({ kind = "Button", within = page.clist.frame })) do
        if c.f.data and c.f.data.recipe and c.f:IsVisible() then row = c.f; break end
      end
      if P.expect(row, "Crafts lists a craft") then
        P.click(row)
        local cd = page.craftDetail
        P.expect(cd.frame:IsShown(), "the row opens the craft's detail")
        P.expect(cd.keepLabel == nil and cd.field == nil and cd.keepNote == nil, "the detail has no Target box")
        P.notSee("TARGET", "the detail has no TARGET label")
        P.look("craft detail without the Target box")
        P.click(cd.back or row)
      end

      P.step("the Sniper has no Targets button")
      P.open("snipe")
      page = P.view().pages.goldmaking
      P.eq(page.targetsButton, nil, "the Sniper has no Targets button")
      P.notSee("Targets", "nothing on the Sniper says Targets")

      P.step("/fal target and /fal craftlist answer with the command list and change nothing")
      for _, line in ipairs({ "/fal target Linen Cloth 20", "/fal craftlist" }) do
        local mark = #P.PG.chat
        P.slash(line)
        local out = chatFrom(P, mark)
        P.expect(out:find(P.Ids.plain(L["/fal: open the window"]), 1, true), line .. " prints the command list", out)
        P.expect(not out:find("/fal target", 1, true) and not out:find("/fal craftlist", 1, true), "the list names neither command", out)
      end
      P.eq(db.targets, nil, "no targets store came back")

      P.step("at login with the AH closed the old lists go, quietly, with the entry added by hand")
      oldLists(P)
      local mark = #P.PG.chat
      P.event("PLAYER_LOGIN")
      gone(P, "login with the AH closed")
      P.expect(not chatFrom(P, mark):find("could not be removed", 1, true), "nothing is said about them")

      P.step("at login with the AH open they wait, and go once the AH closes")
      oldLists(P)
      P.ah(true)
      P.event("PLAYER_LOGIN")
      local lists = P.PG.data.shoppingLists
      P.expect(lists["(FAL) Targets"] and #lists["(FAL) Targets"] == 2, "with the AH open the list stays as it is")
      P.eq(db.listsDropped, nil, "and is not marked done")
      P.ah(false)
      P.wait(1)
      gone(P, "after the AH closed")
    end,
  },
}
