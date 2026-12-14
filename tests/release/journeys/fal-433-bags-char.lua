-- Bags > Stash: the character picker opens on the character you play; a pick (another character or All characters)
-- lasts until logout, and a /reload starts on the character you play again. A character with no inventory snapshot
-- opens as All characters.
local LINEN, WOOL = 2589, 2592

local function seed(P, withMe)
  local A = P.A
  local me = A.Util.Char()
  local realm = me:match("^.-%-(.+)$")
  local alt = "Goldbank-" .. realm
  P.game("seed the saved holdings of the player and an alt", function()
    local now = time()
    local inv = {
      [alt] = { bags = { [LINEN] = 30 }, t = { bags = now - 300 } },
    }
    if withMe then inv[me] = { bags = { [LINEN] = 10, [WOOL] = 5 }, bank = {}, mail = {}, t = { bags = now - 60, bank = now - 120, mail = now - 180 } } end
    P.db().inv = inv
    A.Inventory.rev = A.Inventory.rev + 1
    A.Data.Changed()
  end)
  return me, alt
end

local function stashOf(P)
  local bc = P.view().pages.bags.columns
  P.click(bc.viewButtons.stash)
  return bc
end

return {
  name = "fal-433-bags-char",
  title = "A player opens Bags > Stash on their own character; a picked character lasts to logout, not beyond",
  covers = { "fal-433-bags-char" },
  features = { "Selling" },
  boot = { pro = false },
  phases = {
    function(P)
      local A = P.A
      P.step("open Bags and let the login bag scan finish")
      P.open("bags")
      P.wait(4)
      local me, alt = seed(P, true)
      -- a pick saved by an older version must not follow the player to this login
      P.game("an older version left a saved pick of the alt", function() A.UI.Settings().bagsChar = alt end)

      P.step("Stash opens on the character you play")
      local bc = stashOf(P)
      P.eq(bc:Char(), me, "Stash opens on the character you play, not the old saved pick")
      P.expect(P.sees(me:match("^(.-)%-")), "the dropdown names the character you play")

      P.step("pick All characters and leave the page")
      P.choose(bc.dropdown.frame, "All characters")
      P.eq(bc:Char(), nil, "All characters shows every holder")
      P.open("settings")
      P.open("bags")
      bc = P.view().pages.bags.columns
      P.eq(bc:Char(), nil, "All characters stays after leaving the page and coming back")

      P.step("pick the alt and leave the page")
      P.choose(bc.dropdown.frame, "Goldbank")
      P.eq(bc:Char(), alt, "the alt shows")
      P.open("settings")
      P.open("bags")
      bc = P.view().pages.bags.columns
      P.eq(bc:Char(), alt, "the alt stays for the session")
    end,
    function(P)
      local A = P.A
      local me = A.Util.Char()
      P.step("after a reload Stash opens on the character you play again")
      P.open("bags")
      P.wait(4)
      local bc = stashOf(P)
      P.eq(bc:Char(), me, "the reload forgets the pick: the character you play")
      P.eq(A.UI.Settings().bagsChar, nil, "the old saved pick is gone after the reload")

      P.step("a character with no inventory snapshot opens as All characters")
      P.game("the character you play has no saved snapshot", function()
        P.db().inv[me] = nil
        A.Inventory.rev = A.Inventory.rev + 1
        A.Data.Changed()
      end)
      P.eq(bc:Char(), nil, "without a snapshot Stash shows All characters")
      P.look("bags stash on all characters")
    end,
  },
}
