-- AGB-627: small samples no longer pick winners on the Stats page. One big stack that expired is no Stop posting
-- verdict and no best auction length; three closed postings are. The Timing note names both minimums.
local RUNECLOTH, DEPOSIT = 14047, 1000

return {
  name = "agb-627-stats-sample-minimums",
  title = "A player whose one big Runecloth stack expired is not told to stop posting it until three postings have failed",
  covers = { "agb-627-stats-sample-minimums" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    local L = A.L
    local function postAndExpire(stacks, qty)
      P.ah(true)
      for _ = 1, stacks do
        P.ahPost(RUNECLOTH, qty, 30000, { deposit = DEPOSIT })
        P.wait(1)
      end
      P.ah(false)
      for _ = 1, stacks do
        P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format(("Runecloth (%d)"):format(qty)), items = { { RUNECLOTH, qty } } }
      end
      P.mail.open()
      P.wait(0.2)
      for i = #P.mail.list(), 1, -1 do P.mail.clickTake(i); P.wait(0.2) end
      P.mail.close()
    end
    local function results(page)
      P.click(page.rows.results)
      P.wait(0.2)
    end

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("Post one stack of 20 Runecloth; it expires and comes back by mail")
    P.bagAdd(RUNECLOTH, 24)
    postAndExpire(1, 20)
    P.eq(#P.db().failures, 1, "one expiry recorded")

    P.step("Stats: one expired stack puts nothing on Stop posting and names no best auction length")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.timing)
    P.click(L["By auction length"])
    P.wait(0.2)
    P.see(L["no duration has enough postings yet"], "When to post > By auction length says why it names no length")
    results(page)
    P.see(L["No item to stop posting in the last 30 days"], "one expired stack is no stop-posting verdict")
    P.look("Results after one expired stack")

    P.step("Post two more stacks of 2; both expire")
    postAndExpire(2, 2)
    P.eq(#P.db().failures, 3, "three expiries recorded")

    P.step("Stats: three expired postings put Runecloth on Stop posting and name a best auction length")
    P.open("stats")
    page = P.view().pages.stats
    P.click(page.rows.timing)
    P.click(L["By auction length"])
    P.wait(0.2)
    P.notSee(L["no duration has enough postings yet"], "When to post > By auction length names a length")
    results(page)
    P.notSee(L["No item to stop posting in the last 30 days"], "three expired postings are a verdict")
    P.see("Runecloth", "Runecloth is on the Stop posting list")
    P.look("Results after three expired postings")

    P.step("When to post: the note names both minimums")
    P.click(page.rows.timing)
    P.click(L["Sale rate by posting time"])
    P.wait(0.2)
    P.see(P.Ids.plain(L["Bar: share sold. Number: postings. Short grey bar: under %s postings, or under %s sold or expired, too few to rank."]
      :format(A.StatsMore.MIN_POSTS, A.StatsMore.MIN_FINISHED)), "the When to post note shows both minimums")
    P.look("When to post note")
  end,
}
