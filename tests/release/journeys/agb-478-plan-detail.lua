-- Plan detail panel (AGB-478): a click on a Plan row lists what to do in one sentence, the prices, how far to trust it
-- with the reasons behind the score, and the profit each and if everything sells. Every line is its own text (in game the
-- breakdown had shown only "CHANCE" and "...").

local function planView(P) return P.view().pages.goldmaking.planView end

-- The row of a Plan table whose action is `a`.
local function rowFor(P, pv, a)
  for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
    local d = c.f.data
    if d == a or (d and d.action == a) then return c.f end
  end
end

-- Auctionator's two weeks of prices for an item (Heart of Fire: falling hard today, so the Deals pick is a thin one).
local function auctionatorPrices(P, id, o)
  local D = P.PG.data
  local key = tostring(id)
  local today, n, h = D.today(), #o.lows, {}
  for i, low in ipairs(o.lows) do
    h[i] = { rawDay = today - (n - i), minSeen = low, maxSeen = math.floor(low * 1.1), available = o.listed[i] }
  end
  D.hist[key] = h
  D.cur[key] = o.lows[n]
  Auctionator.Database.db[key] = { m = D.cur[key] }
end
local function steadyLows(base, n) local t = {} for i = 1, n do t[i] = math.floor(base * (1 + ((i * 7) % 5 - 2) * 0.01)) end return t end
local function listedFalling(start, perDay, n) local t = {} for i = 1, n do t[i] = start - perDay * (i - 1) end return t end

return {
  name = "agb-478-plan-detail",
  title = "Clicking a Plan row shows its action line, prices, confidence with the reasons behind the score, and the profit each and in all, every line its own text",
  covers = { "agb-478-plan-detail" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A, S = P.A, P.A.UI.Skin
    local function plain(s) return P.Ids.plain(s or "") end
    local function coins(c) return plain(S.Money and S.Money(c) or A.Util.CoinsShort(c)) end

    P.game("Auctionator saw Heart of Fire fall hard today: a thin deal in Sniper's recommendations", function()
      local lows = steadyLows(280000, 14)
      lows[14] = 150000
      auctionatorPrices(P, 7077, { lows = lows, listed = listedFalling(60, 4, 14) })
      for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end
    end)
    P.wait(65) -- the add-on reads Auctionator's prices again after a minute
    P.open("plan")
    P.wait(3)
    local pv = planView(P)

    -- Everything the panel shows: { text, top } for each line of the scroll body, top first.
    local function lines()
      local out = {}
      for _, reg in ipairs({ pv.body:GetRegions() }) do
        if reg.GetText and reg:IsShown() and (reg:GetText() or "") ~= "" then
          out[#out + 1] = { text = plain(reg:GetText()), top = reg:GetTop(), fs = reg }
        end
      end
      table.sort(out, function(a, b) if a.top ~= b.top then return a.top > b.top end return (select(1, a.fs:GetLeft()) or 0) < (select(1, b.fs:GetLeft()) or 0) end)
      return out
    end
    local function has(ls, text) for _, l in ipairs(ls) do if l.text == text then return l end end end
    local function select_(a)
      local r = rowFor(P, pv, a)
      if not P.expect(r, "the Plan has a row for " .. tostring(a.itemName)) then return nil end
      if pv.sel == a.key then P.click(r) end
      P.click(r)
      return lines()
    end
    -- Each line is a text of its own: no newline inside one, no stub, nothing cut off.
    local function eachOwnLine(ls, what)
      for _, l in ipairs(ls) do
        P.expect(not l.text:find("\n", 1, true), what .. ": one line per text, not a block: '" .. l.text:sub(1, 40) .. "'")
        P.expect(l.text ~= "..." and l.text ~= "CHANCE", what .. ": no stub text '" .. l.text .. "'")
        P.expect(l.fs:GetStringHeight() <= l.fs:GetHeight() + 1, what .. ": '" .. l.text:sub(1, 30) .. "' is shown whole")
      end
    end
    -- The headings run top to bottom in this order.
    local function headingsInOrder(ls, what)
      local names = { "WHAT TO DO", "PRICES", "CONFIDENCE", "PROFIT" }
      local last
      for _, n in ipairs(names) do
        local l = has(ls, n)
        if P.expect(l, what .. ": the panel has the " .. n .. " section") and last then
          P.expect(l.top < last.top, what .. ": " .. n .. " comes under " .. last.text)
        end
        last = l or last
      end
    end
    local function value(ls, label)
      local l = has(ls, label)
      if not l then return nil end
      for _, v in ipairs(ls) do
        if v ~= l and math.abs(v.top - l.top) < 3 and v.fs:GetLeft() > l.fs:GetLeft() and v.text ~= label then
          local right = v.fs:GetRight()
          if right and right >= l.fs:GetRight() then return v.text end
        end
      end
    end

    local byKind = {}
    for _, a in ipairs(pv.result.actions) do byKind[a.kind] = byKind[a.kind] or a end
    if not P.expect(byKind.craft and byKind.de and byKind.buy, "the Plan holds a Craft, a Disenchant and a Buy") then return end

    P.step("select the Craft: what to do, prices, confidence and profit each")
    local a = byKind.craft
    local ls = select_(a)
    if not ls then return end
    local m = A.PlanDetail.Build(a, { horizon = pv.horizon, ah = pv.result.inputs and pv.result.inputs.ah })
    P.eq(plain(pv.title:GetText()), a.itemName, "the panel is titled with the item")
    P.expect(has(ls, "Craft and sell · x" .. a.qty), "it says what the action is and how many")
    headingsInOrder(ls, "Craft")
    P.expect(plain(m.what):find("^Craft " .. a.qty .. ", post at "), "the sentence is 'Craft <n>, post at <price>': " .. m.what)
    P.expect(has(ls, plain(m.what)), "the panel opens with the sentence: " .. m.what)
    for _, label in ipairs({ "Materials", "Market value", "AH cut", "Deposit to post it" }) do
      P.expect(has(ls, label), "PRICES lists " .. label)
    end
    P.expect(has(ls, "Net of the 5% AH cut"), "PRICES says the net of the 5% AH cut")
    P.expect(has(ls, "Level") and value(ls, "Level") == "low", "CONFIDENCE reads Level low for a craft with no trust score")
    local chance = has(ls, "Sell chance in 2 days")
    P.expect(chance, "CONFIDENCE has the sell chance in 2 days")
    P.eq(value(ls, "Sell chance in 2 days"), string.format("%d%%", math.floor(a.chance * 100 + 0.5)), "with its percentage")
    for _, c in ipairs(m.conf.checks) do
      P.expect(has(ls, plain(A.UI.TrustCheckText(c))), "each reason is its own line: " .. plain(A.UI.TrustCheckText(c)))
    end
    P.expect(#m.conf.checks >= 3, "a craft lists several market reasons")
    P.eq(value(ls, "Expected profit each"), plain(S.Signed(math.floor(m.each + 0.5))) .. " " .. string.format("%d%%", math.floor(m.ret * 100 + 0.5)), "Expected profit each, with the return")
    P.eq(value(ls, "Expected profit"), plain(S.Signed(math.floor(m.net + 0.5))), "Expected profit for the whole run")
    P.eq(value(ls, "If everything sells"), plain(S.Signed(math.floor(m.profit + 0.5))), "If everything sells")
    eachOwnLine(ls, "Craft")
    P.look("plan detail of a craft")

    P.step("select the Buy: the score and the reasons behind it, one line each")
    a = byKind.buy
    ls = select_(a)
    if not ls then return end
    m = A.PlanDetail.Build(a, { horizon = pv.horizon, ah = pv.result.inputs and pv.result.inputs.ah })
    headingsInOrder(ls, "Buy")
    P.expect(has(ls, plain(m.what)) and plain(m.what):find("^Buy 1 at "), "the sentence is 'Buy 1 at <price>, post at <price>': " .. m.what)
    P.expect(has(ls, "Score"), "CONFIDENCE opens with the Score")
    local score = value(ls, "Score")
    P.expect(score and score:find("^%a+ %(%d+/100%)$"), "the score reads level and points out of 100", score)
    P.expect(#m.conf.checks >= 5, "the trust has several checks")
    local seen = 0
    for _, c in ipairs(m.conf.checks) do
      if has(ls, plain(A.UI.TrustCheckText(c))) then seen = seen + 1 end
    end
    P.eq(seen, #m.conf.checks, "every check of the score is listed, each as its own line")
    if m.conf.rated then
      P.expect(has(ls, "The plan rates it " .. a.confidence .. ": the market behind it is thin or unsteady."), "the panel says why the plan rates it lower than the trust")
    end
    P.expect(has(ls, "Expected profit") and not has(ls, "Expected profit each"), "one unit: Expected profit, not each")
    P.eq(value(ls, "If everything sells"), plain(S.Signed(math.floor(m.profit + 0.5))), "If everything sells")
    eachOwnLine(ls, "Buy")
    P.look("plan detail of a buy")

    P.step("select a Disenchant: the line says to disenchant and sell the materials")
    a = byKind.de
    ls = select_(a)
    if not ls then return end
    m = A.PlanDetail.Build(a, { horizon = pv.horizon, ah = pv.result.inputs and pv.result.inputs.ah })
    headingsInOrder(ls, "Disenchant")
    P.expect(has(ls, plain(m.what)) and plain(m.what):find("^Buy at .*, disenchant, post the materials$"), "the line says buy, disenchant, post the materials: " .. m.what)
    P.expect(has(ls, "Materials sell for"), "PRICES says what the materials sell for")
    P.expect(not has(ls, "Score") and has(ls, "Level"), "no trust score: Level")
    P.expect(not has(ls, "Lowest listing") and not has(ls, "Materials"), "nothing is left of the Buy or Craft just before")
    eachOwnLine(ls, "Disenchant")
    P.look("plan detail of a disenchant")
  end,
}
