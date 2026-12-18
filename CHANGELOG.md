# Changelog

What changed in each release of Forever Auctionator Ledger, newest first. Entries
for the coming release wait in `changes/` until it is made (changes/README.md).

## 0.1.7 (2026-12-17)

### Added

- **Sell badges on bag items.**
  A corner badge on each bag item showing how the Bags page would sell it.
  - **The badge**
    - **AH:** sell it at the auction house (BW at the Blackwater AH).
    - **DE:** disenchant it.
    - **V:** sell it to a vendor.
    - **K:** keep it.
  - **Where**
    - Items in your bags, and in the bank while it is open.
    - The Bags card picks the corner.
    - Baganator shows it as one of its corner widgets.
    - BetterBags shows it on its item buttons.
  - Turn it on in Settings > Bags and loot > Bags or with /fal badges.
  - It is off by default.
- **Cancel undercut shows the deposit a cancel loses (FAL-564).**
  Each undercut auction in the AH panel's Undercut tab shows its advice.
  - **The advice**
    - It shows the deposit a cancel loses.
    - It says Cancel & repost or Leave it up.
    - It weighs what a repost earns over leaving it up against that deposit
      and the new one.
  - **Skipping**
    - **Leave it up:** skip that row until the next scan.
    - Settings > Selling > At the Auction House > AH panel > Cancel undercut
      skips ones better left up makes the Cancel undercut button pass over
      them.
  - It is off by default.
  - Every cancel is still one press.
- **Warning when a buy is more than about 3 days of sales (FAL-565).**
  Sniper and Mass buy quotes say how many days of sales they cover.
  - It shows when the quote is for more than about 3 days of sales.
  - **Example:** "That's about 8 days of sales."
  - It is only a note, the quantity stays as it was.
  - Nothing is blocked.
  - An item with no sales data shows no warning.
- **Plan a profession nobody has yet: /fal levelup <profession> (FAL-566).**
  /fal levelup takes a profession name and an optional target.
  - **Names**
    - "tail" is enough for Tailoring.
    - English or your client's own profession names work.
  - **Where the plan starts**
    - Your character has it: from its skill.
    - Another character has it: from the best skill among them.
    - Nobody has it: from skill 1 to 75, unless you give a target.
  - A new profession uses the recipes you learn with it and the trainer's.
  - Can learn climbs from skill 1 count those starting recipes too.
  - Needs Recipe sources.
- **Mark vendor items worth waiting for in My Bags (FAL-567).**
  Adds "(wait)" to a My Bags row when the AH would pay more than the vendor.
  - It shows when the row's best way today is the vendor.
  - It needs the usual AH price to beat the vendor by the sell verdict's
    margin, after the AH cut and deposit.
  - The usual AH price is the mean of its last 60 days.
  - **Hover:** the usual AH net next to the vendor price.
  - Turn it on in Settings > Selling > Sell verdict.
  - It is off by default.
- **The goblin swaps his top hat for a Santa hat for the Feast of Winter
  Veil.**
  The goblin wears a Santa hat from December 16 to January 2.
  - **Where:** the window, the minimap button and the AH panel.
  - The dates follow your computer's date.
  - His top hat comes back on its own after the holiday.
- **A What's new window after an update.**
  The first login after an update opens a short list of what changed.
  - One line per new or changed feature.
  - **Hover:** the whole note.
  - The fixes are counted in one line.
  - **Full notes:** opens Help > What's new.
  - /fal new opens the window again.
  - Tick Don't show after updates to get the chat line instead.
  - You can also switch it off in Settings > General > Help > Help and what's new.
- **The Owned tooltip line shows who holds how many, and where (FAL-583).**
  An item's tooltip lists each character that has it.
  - Turn on Owned in the Tooltip Editor.
  - It waits for Alt in the Trader and Full presets.
  - **Each character**
    - The class icon and the name in its class colour.
    - An icon with a count for each place: bags, bank, mail, on the AH.
    - **Right:** that character's total.
  - **Order**
    - The character you play first, then the one with the most.
    - After four characters, a "+N more" row adds up the rest.
  - The Owned line holds the grand total.
  - A character or a place with none is left out.
- **Level up tab: plan every character's professions in the window
  (FAL-587).** A Ledger tab between Services and Bags, with Crafts on.
  - **The list**
    - Your characters with their professions, each its own plan.
    - Two tailors are two plans, each from its own skill.
    - Professions at their cap fold into one line.
    - **Plan from skill 1:** plan one your character doesn't have yet.
  - **A plan**
    - Each step shows its crafts, materials, resale and net.
    - The whole plan shows what to buy.
  - **Put on (FAL) Level up:** every kept route's materials on the list.
  - Have never counts a stack twice: a route listed earlier keeps what it
    needs.
  - Stock on another character says to mail it.
- **Settings > Your data > Integrations links to each addon's settings, and SkillUp
  Forever and Polestar can be switched off.** Each addon's row opens the
  Ledger settings that work with it.
  - **Baganator, BetterBags, Bagnon:** their bag badge and mail helper
    settings.
  - **EllesmereUI:** Look.
  - **Use SkillUp Forever, Use Polestar:** untick one to keep the addon
    running while the Ledger stops reading it.
- **Trend 7d and Trend 30d tooltip lines.** The Tooltip Editor lists them
  next to Trend 1d.
  - Each is On, Shift, Alt or Off.
  - A tooltip can show the day's move and the week's together.
  - Both start Off.
- **Level up: recipes you can learn (FAL-608).** A route may learn recipes
  your character doesn't know yet, when that makes it cheaper or takes it
  higher, and says by how much.
  - **Where from:** a trainer, a vendor that sells the recipe, or the AH.
    Recipes that only drop and have no AH price are left out.
  - **Price:** counts once, with the recipe's first step. When a trainer's
    fee isn't known, the saving reads "up to".
  - **To learn:** a list under the route names each recipe, the skill it is
    needed at, where to get it and its price.
  - **Recipes menu:** picks which ways count, or only the recipes you know.
    `/fal levelup` plans with the same choices.
  - **Known recipes:** once you open a character's profession window, only
    its own recipes count as known. A recipe only an alt knows is one to
    learn.
  - **All characters / This character:** shows only this character's
    professions, and Have counts only its bags, bank and mail.
  - Character names show in their class colours.
  - A plan from skill 1 offers every cap up to 300, and "Plan from skill 1"
    is now "Zero to Hero".
- **Min profit and Max price boxes on the Vendor tab (FAL-609).** The Vendor
  tab has Min profit and Max price boxes beside its section chips, as the
  Sniper's Deals view has. Deals that make less or cost more are hidden as
  you type; for Craft for vendor they apply per craft, to the profit and the
  materials. The Min profit in Settings > Prices and deals still applies when
  it is higher.
- **Crafts > Can learn has a filter bar: skill, craft cost, recipe price,
  profit, payback and source (FAL-611).** Under the Can learn now and All
  recipes chips: Skill at least / at most, Max craft cost (one craft's
  materials), Max recipe price, Min profit per craft, Pays back within so
  many crafts, and a source menu (AH, Vendor, Drop, Quest, Trainer). The
  chips and the profession menu count what the filters leave, the filters are
  kept between sessions, and Clear filters resets them. A recipe whose amount
  is unknown is hidden while that filter is set; the row tooltip now shows
  the craft cost. Suggested by ttik3r.
- **Shift-click an item with the Auction House open to search it in
  Auctionator (FAL-612).** On any page of the window (Sniper, Activity, Bags,
  Market and the rest), and for a bag item or chat link while the window is
  open, Shift-click opens Auctionator's Shopping tab on the item and leaves
  the page as it was. A plain click still opens the detail beside it. (thanks
  @ttik3r)
- **Set a Services price to Free or to the customer's choice, and reword the
  Trade message (FAL-620).** Each price list row has a Your tip menu, and a
  chat icon shows the message Post to Trade sends and lets you change it.
  - **Your tip menu**
    - **Average:** your average tip for that row, as before.
    - **Gold:** an amount you type. Its box shows an example such as 50s or
      2g.
    - **Free:** the charge is the materials alone.
    - **Their choice:** the post asks for the materials and welcomes a tip.
  - **Post to Trade**
    - A Free row with no materials posts as "free", and with materials as
      "(mats only)".
    - A Their choice row posts "tips welcome", after the materials when it has
      any.
    - The Charge column shows Free, or the materials with a "+ tip" marker.
  - **Trade message (the chat icon)**
    - On the Services tab it sits beside the (?). In Pop out it sits at the
      right of the page row.
    - **Click:** opens that page's message, a live preview and its length.
    - **Wording:** type your own. {list} stands for the ticked rows.
    - **Reset to default:** goes back to the page name and the rows.
    - Nothing is sent until you press Post to Trade.
  - The posted words follow the game's language.
- **Transmutes shows the item each recipe makes.** In the All view, a row
  under each recipe names the item it makes, with its price each; a click on
  it opens that item.
- **Recipe sources know Forever's vendors and drops (FAL-625).** Where to
  learn a recipe now comes with what players saw in WoW: Forever (data from
  Efficient Games' EG Link and Polestar's recordings, CC BY 4.0): the vendors
  selling 611 recipes with their price or Merchant's Favor, the mobs seen
  dropping 265 recipes (119 with a drop chance), and the skill and fee
  trainers ask for 358 trainer recipes. 576 of the 927 recipes new in Forever
  now have a source, and Classic sources seen in Forever no longer read
  "Classic data".
- **Import your Forever Profiteer history (FAL-626).**
  Brings in its ledger while Forever Profiteer is enabled.
  - AH sales, purchases, postings, expiries and cancels.
  - Vendor, repair, mail, quest, loot, trade, flight and training gold.
  - **Where**
    - /fal import profiteer.
    - Settings, Your data, Export, import and backups.
    - The first-time setup, when Journalator is not installed.
  - Running it again adds only what is new.
  - What you or another import already recorded is skipped.
  - Undo last import removes it.

### Changed

- **An item with no history reads "no data yet" for its sell chance.**
  No more made-up percent, the same one for every item you never posted.
  - **Where**
    - The item tooltip, Stats by item and the market detail.
    - The Sniper and the Results tooltips.
  - It reads no data yet in grey until your postings or scans cover it.
  - The scans now follow items your characters hold in bags and bank.
  - They come after the items you trade or watch.
  - A held item gets its chance after a few scans.
  - A random-suffix version reads its share of the item's scans, not an
    estimate.
- **The tooltip Trend still reads without a scan today, and its daily
  number says listed.**
  The item tooltip's Trend and Volume lines read clearer.
  - **Trend:** with no Auctionator price for today, it compares the newest
    two days and shows their age, like Stable +0.0% (1d ago).
  - It used to say "Not enough history".
  - **Volume:** now reads Listed N/day.
  - It counts the units listed a day, not sold.
  - The Tooltip Editor help and the Market header say so too.
- **The level up planner no longer counts on selling more than the AH
  buys (FAL-561).**
  /fal levelup and the Can learn climb price crafted items more carefully.
  - Crafted items count at 80% of their AH price.
  - At most a quarter of a week of AH sales per item, over the whole plan.
  - The rest count at the vendor price.
  - A route making hundreds of one item no longer looks free.
- **The level up planner keeps the route you bought materials for (FAL-568).**
  After /fal levelup ... list, later plans keep that route.
  - **Kept route**
    - The same recipes over the same skill, marked "kept".
    - It stays even when prices move.
    - Skill you gain drops the crafts already done.
    - The list asks only for what is still missing.
  - A kept recipe that turns grey early or can't be priced is let go with a
    note.
  - **/fal levelup replan:** drop the kept route and plan at today's prices.
- **The add-on's short name is now FAL (FAL-571).**
  Chat lines start with "FAL:" instead of "AHLedger:".
  - **What moves by itself**
    - Key bindings and windows use FAL inside.
    - Your key bindings move at the first login.
    - Your saved data stays, so going back to 0.1.6.1 still finds it.
  - **What you may need to change**
    - Macros with /click AHLedgerDEButton need /click FALDEButton.
    - Windows the game places by name may open at their default place once.
  - **What keeps working**
    - /run macros calling AHLedger_ToggleWindow and other AHLedger_ key
      functions work until 0.1.8.
    - Addons and WeakAuras reading AHLedger.API keep working.
    - FAL.API is its new name.
- **Settings > Your data > Integrations lists every addon the Ledger works with.**
  Auctionator, SkillUp Forever, Polestar, Baganator, BetterBags, Bagnon and
  EllesmereUI.
  - Each says what the Ledger uses it for.
  - Each says whether it is loaded, disabled or not installed.
- **Tooltip Editor samples cover more kinds of item.** The preview row
  offers more samples, each from your bags when you carry one.
  - **Samples:** Gear (soulbound), BoE, Trade good, Consumable, Recipe,
    Crate, Mob and Node.
  - The Herb nodes and Mining nodes lines are one Nodes line.
  - Your setting for them is kept.
- **The Trader and Full tooltip presets show Convert first.** The "Worth more
  as" row now shows with no key held in those Tooltip Editor presets.
  - For example ore that sells for more as bars.
- **The sell verdict no longer sends junk to the AH for a few copper.** Grey
  items and white gear you never sold on the AH now say VENDOR.
  - **Why**
    - Their AH price is only what sellers ask.
    - The AH scans count an expired listing as one that sold.
  - The runner-up row and the My Bags hover say what the AH would make and
    why it lost.
- **Sold, won and undercut cards grow from the centre.** The card stack is
  centred on the spot you drop it.
  - A wider or narrower card grows or shrinks the same on both sides.
  - Near a screen edge it shifts inward just enough to stay visible.
  - A spot saved earlier is converted and stays where it was.
- **The sell verdict no longer says AH when the AH pays about what a vendor
  does (FAL-603).** Linen Bandage said AH while the AH and the vendor both
  paid 10c.
  - **The new rules**
    - The AH is priced at today's listings, not the last two weeks' price.
    - The AH, or disenchanting, has to pay 25% more than the vendor to win.
    - Items that rarely sell count the deposits of every repost.
    - In My Bags, only the units of a stack expected to sell count at the AH
      price.
  - Trend rows no longer read one 1c listing as +900%.
  - The Settings > Selling > Sell verdict card sets the margin and turns each
    rule on or off.
- **Level up tab: the skill bar moves into the route (FAL-604).** Each step
  has its own colour on the bar and on its row.
  - **Hover:** a part of the bar shows its step.
  - **Click:** a part of the bar picks its step.
  - The professions list is wider.
  - In a window wider than the default, every tab keeps a margin from its
    left and right edges.
- **Settings has a new layout (FAL-605).**
  Nine groups in a list on the left, each opening into tabs.
  - **Groups:** General, Selling, Mail, Bags and loot, Prices and deals,
    Tooltips, Crafting, Your data, About.
  - **Tabs**
    - **Start tab:** General, Selling, Prices and deals and Your data open on
      Essentials, the settings players change most; the other groups on their
      first tab.
    - The other tabs hold the group's cards, one per feature.
    - Most cards have their own on/off switch.
  - **Changed settings**
    - The Changed button lists every setting you moved off its default.
    - A number beside a group or tab counts its changed settings.
    - **Put one back:** click the arrow beside it, or right-click its name.
    - **A card's Reset link:** puts back all its settings.
  - Hovering a setting's name shows its help.
  - **Gone**
    - The Modules page, the cogs and the old tabs.
    - The Expand less common settings option: every switch sits on its card.
- **Sold, won, undercut and drop cards wear your skin.** The cards are framed
  like the window's title plaque in each skin.
  - **Stone:** a bronze bevel.
  - **Classic:** the tooltip border.
  - **Terminal, EllesmereUI:** a thin line.
  - They use your skin and text size before you first open the Ledger window.
  - *(thanks @ttik3r)*
- **The Crafts list shows Sale rate as a percentage.** The bar is gone, so
  the column is narrower and leaves more room for the rest of the list.
- **The Sniper and craft detail button reads Market graph.** It opens the
  item's price chart beside the window; it used to say Item details. (thanks
  @ttik3r)
- **Transmutes and Mooncloth are only in the Cooldowns list.** The Crafts
  list counted them as crafts you can repeat, with profit and pay back per
  craft; they wait 2 to 4 days between crafts, so the Cooldowns list, which
  weighs them per day, is where they belong.
- **Crafts > Cooldowns is now Transmutes, with All and My timers views.** All
  lists every transmute and other cooldown craft once, with who knows it, its
  profit per day and, for one nobody has learned, the days its recipe takes
  to pay back. My timers lists your characters' cooldowns with the time left,
  ready ones first.
- **A ready transmute or other profession cooldown is always the Plan's first
  step.** The Plan lists a profession cooldown that is ready (a transmute,
  Mooncloth) first, ahead of every buy and craft, whatever it earns.
- **Level up plans past your trainer cap.** Type any target up to 300: the
  route goes on past your cap and marks each skill where you train the next
  rank (Journeyman at 75, Expert at 150, Artisan at 225), on its step, on the
  skill bar and in `/fal levelup`. Every cap button up to 300 shows. The
  skill bar has a new look: a recessed track, textured step parts and a pin
  with the rank's name at each cap, your own cap in red.
- **Tooltips has its own group in Settings (FAL-623).** Settings > Tooltips > Tooltip
  Editor now holds the item tooltip lines switch, the lines and the Open
  Tooltip Editor button, right after Prices and deals.
- **Level up in sections (FAL-638).** The route column is now three sections: the skill bar, the
  steps, and the recipes to learn, the last two scrolling on their own, so
  the recipes stay in view on a long route. Zero to Hero has its own section
  under your professions.
- **The mail summary sits under Take gold while the mailbox is open
  (FAL-641).** It no longer floats over the world while you collect mail.
  - Drag it there and it remembers its place at the mailbox, apart from its
    usual spot.
  - Close the mailbox and it stays for its time, back at its usual spot.
  - Without the Take gold button it sits at the same place by the Inbox.
  - **Reset:** Settings > Mail > Mail summary puts both places back.

### Fixed

- **Disenchant values count an essence as the better of its two sizes.**
  Three lesser essences make one greater and a greater splits into three
  lesser, so a lesser now counts for at least a third of the greater's price
  and a greater for at least three lesser. The tooltip, Bags verdict,
  Disenchant deals, Plan and the Disenchanting stats no longer undervalue the
  size that sells for less per unit. The essence's own price in Market is
  unchanged.
- **The level up planner never plans Mooncloth or a transmute (FAL-562).** A
  cooldown craft can be made once a day, so /fal levelup no longer picks one
  as a skill-up step, even when the game gives it no Transmute name. When a
  recipe in the plan needs Mooncloth, an Arcanite Bar or another cooldown
  craft's product, the plan counts it at what you pay for it, not at what
  making it cost you.
- **/fal levelup plans Enchanting (FAL-572).** Enchants make no item, so the
  planner skipped them and an Enchanting plan came out empty ("Enchanting 28
  to 28: cost 0"). It now plans on the enchants your Enchanting window shows
  and the trainer's, so a plan from skill 1 works too: an enchant's step
  costs its materials and has no resale. Open the Enchanting window once so
  its colours are recorded. When none of your recipes gives skill-ups at your
  skill, /fal levelup now says it can't plan from there instead of printing
  an empty plan, and asks you to open the profession window when some of
  your recipes have no skill-up colours yet.
- **A mail to a stranger cancelled at the confirm dialog is no longer booked
  (FAL-577).**
  - Gold or items to a player outside your guild, friends and characters ask
    you to confirm first.
  - Cancel there leaves no Mail line and no postage in All Activity.
  - Accept books the send once, when the mail goes out.
- **A sale linked to the wrong posting is moved to the right one (FAL-582).**
  Before the ledger matched a sale by price, it could link the sale to an old
  posting of the same item at another price that merely held the units. The
  posting the sale came from then stayed open (or closed with no sale), and a
  posting could show more sold than it held, which skewed On the AH, sell
  chance and the price hints. At your next login the ledger moves each such
  sale, on every character and in archived months, to the posting at its price
  that it came from, and gives the old posting its units back. A sale that
  fits no other posting stays where it is, or is left without a posting when
  its posting shows more sold than it held; a sale spread over postings at
  several prices stays on its first posting. The gold of every sale is
  unchanged. A posting that gets its units back and is long past its end is
  closed as lost without a lost deposit, since its expiry may already be
  counted on another posting. A sale at a price that two or more of your
  postings cover together now links to those, not to an older posting at
  another price.
- **Identical Auction House letters are each recorded.** Six buyouts of the
  same stack at the same price, sent within a minute of each other and taken
  over several trips to the mailbox, could be recorded as four: a new letter
  read as one of the earlier ones, already taken. Each letter now counts
  once, whatever order it is taken in, and a letter read again, over many
  visits or after a reload, is still recorded once. The same goes for
  identical sales, expiries and cancels. Letters lost this way before cannot
  be recovered from the saved data.
- **Not explained in the Ledger footer counts old sales on the day their money
  came (FAL-589).** A sale recorded before the take time existed counted at
  its sale time, a day before its money reached the wallet, which showed up
  as gold not explained on Today and 1d. It now counts at its mail time. Rows
  and Profit stay at the sale time.
- **Tooltip and sell verdict follow-ups.** If you had applied the Trader or
  Full tooltip preset, Convert first now turns On for you too, and the
  Tooltip Editor names your preset again. An item the game had not loaded yet
  gets the junk check once it loads. When disenchanting beats the vendor and
  the AH was held back, the tooltip and the My Bags hover show both lines.
- **A character the game reports with its surname as its realm is listed by
  its full name (FAL-593).** In Settings > Your data > Characters (the ignore list) and
  in the other character lists, such an alt showed as "First-Surname" while
  your other characters showed as "First Surname-PvP". It is now "First
  Surname" on your ruleset everywhere. A save that has the old name is fixed
  at the next login: gold, net worth, holdings, auctions, mail history and
  ignored characters move to the new name, and the character stays one of
  yours for mail between your characters.
- **Vendor purchases, sales and mounts show the item's icon, name and count
  (FAL-601).** Recent activity and Activity > Other list a vendor line the
  way they list an auction one: the item's icon, its name in the quality
  colour, and the count in its own place (x5 in Recent activity, the Qty
  column in Activity > Other). New lines remember the item. An older line
  finds it by its name when your trade history or the game knows the name,
  and shows a question mark until then. A Sold × n run, a trainer and a
  quest line stay text.
- **Period help names the trend windows.** Settings > Tooltips > Tooltip Editor: the Period
  help said the trend reads the last day; it now says each Trend line keeps
  its own span, 1d, 7d or 30d.
- **Level up: crafted items the sell verdict sends to a vendor count at the
  vendor price (FAL-606).** The planner's resale now follows the same
  AH-or-vendor verdict as Bags and the item tooltip, so an item a vendor buys
  for as much as the AH no longer shows as sold at the AH.
- **Plan's vendor deals show on the Vendor tab.** A Buy to vendor step in
  Plan opens the Vendor tab with its Min profit and Max price boxes cleared,
  so the deal it names is in the list. Plan and the AH panel no longer say
  they are looking for deals while only the Vendor tab's own filtered search
  runs.
- **The addon's tooltips have a solid background.**
  The list under a tooltip no longer shows through its text.
  - **Where:** help tips (?), hints, list rows and the charts.
  - Tooltips of the game and other addons keep their own look.
- **The dropdown arrow is centred again (FAL-617).** The arrow at the right
  end of a dropdown button, such as All characters, sits in the middle of the
  button's height and clear of its edge on every skin.
- **Stats waits for a few finished auctions before it judges an item, an
  hour or a duration (FAL-627).**
  A single stack, or one sale among auctions still up, no longer decides it.
  - **Stop posting:** an item needs 3 auctions that sold or expired, so one
    big stack that expired no longer puts it there.
  - **Post longer and Price lower:** each side needs 3 auctions that sold or
    expired.
  - **Timing:** the best hour and day need 3 auctions that sold or expired.
  - **Durations:** the best duration needs 5 items and 3 auctions that sold
    or expired, and says so until then.
- **Stats numbers match the pages they open (FAL-628).** The list, the header and the
  page of a Stats section now show the same figure.
  - **Money**
    - The list shows the all-gold total the page leads with.
    - Overview's net cells are named AH net and AH net / day.
    - The Deposits row reads refunded - paid and shows its sign.
    - Best / worst day shows the worst day's date.
  - **Postings**
    - The Expiry rate bar is gone, it was 100% minus the sale rate.
    - The cancel bar is named Cancelled / closed.
    - A note under the bars gives the sale rate formula.
  - **By item**
    - The list and header count the rows of the table.
  - **Characters**
    - The list's net worth follows the character you pick.
    - The section shows in a range with no AH record.
  - **Categories**
    - A sale taken from the mail counts in its item's category, not Unknown.
  - **Phases**
    - Volume % compares listed units only, never the scan count.
    - It stays empty when a side has fewer than 3 days with a listed quantity.
- **With many characters, you can reach every one on the Ledger home and in
  long menus (FAL-639).** Net worth (Simple) and Wealth (Detailed) showed only
  the characters that fit, and Detailed left the rest out without saying so.
  - **Ledger home:** the mouse wheel scrolls the character rows, and a thin
    bar beside them shows there are more. Total and Stock stay put.
  - **Menus:** a menu taller than 3/4 of the screen scrolls, such as the
    Filters characters, the Bags character list or Mail To:.
  - **Known by:** the Crafts and Cooldowns cells show first names, so two
    of them fit ("Thalindra, Valdrin +2"). The tooltip still gives full
    names.
  - **Tooltips:** the Gold chart's hover lists your 12 richest characters
    that day and sums the others, where it used to list nobody past 12.
    The Stats > Capital item tooltip counts the holders past the first four.
  - **Net worth Total:** "Total +N more" no longer runs into the first
    amount at the largest text size.
  - **Bags:** the "Not read yet" note names three characters and counts the
    rest.
- **A character the game names in full later is one row in Net worth.** A
  character known by its first name (or by its first name and
  surname-as-realm) and later by its full name was two keys, so Net worth
  counted it twice and listed it by its first name. The keys now merge
  once the full name has its first gold reading and class, and once at login
  for a save that already has the split: gold, worth, holdings, auctions,
  skills and every record move to the full name. Only a first name and a
  full name on the same realm, of the same class, with days that do not
  overlap and are at most 2 days apart merge; characters who only share a
  first name stay apart.
- **Where gold came from: the Not explained line no longer counts a new
  character or sale money still in the mail.** The footer compares the gold
  your characters hold with what the ledger recorded. A character first seen
  inside the range (a new alt) is now compared from the day after its first
  reading, so its first-day records no longer show up as gold nobody
  explains. A sale's money is counted when you take it from the mail, from
  this version on: sale money still in the mailbox shows as "In the mail" in
  the footer instead of as not explained, and a sale booked before the range
  whose money you took inside it no longer leaves a gap. The footer names
  where its window starts (the start of the UTC day the range starts in, as
  its tooltip always said); the rows above it still start at the range's own
  start. Sales recorded before this version have no take time and count as
  before.
- **Gold mailed to your own characters: the postage is the postage, and the
  gold is a transfer.** A mail with gold could record its postage as the gold
  sent (or the gold plus the postage), so All Activity and Where gold came
  from counted the gold twice; the postage is now the 30c per mail and
  attachment. At your next login the ledger fixes the postage lines it saved
  that way, on every character and in archived months, including small sends
  and Journalator imports: a postage line beside its gold line that equals the
  gold, or holds the gold plus the postage, gets the postage alone (30c when
  the attachments are unknown); real postage is left as it was, and importing
  from Journalator again adds nothing. Gold mailed to one of your characters
  by its full name ("First Surname") now counts as a transfer even when the
  ledger knows that character by its first name only, and the other way
  round, also for mail sent before, so a send between your characters nets
  to zero and only the postage is spent. Once the ledger knows a character's
  full name, someone else who shares its first name stays a stranger.
- **Coin looted in combat is booked as Loot, and old double counts in the
  gold books are repaired.** Looting while the add-on is restricted (in
  combat) no longer lands in Unexplained (restricted): the coin chat line is
  a Loot line, and a coin whose chat line comes just after the reconcile is
  taken out of that line instead of being counted twice. At your next login
  the ledger repairs what the older version saved: a restricted line beside
  the loot that holds the same coins is removed, loot that follows a larger
  restricted line takes its amount out of it, and a line that booked a whole
  balance out at logout is shrunk to what the wallet shows,
  or removed when the gold was still there. Nothing is
  changed when the wallet snapshots do not support it.
- **The Stats list's Results figure is no longer cut at the largest text.**
  Under 1 gold it now shows whole silver, as the Crafts figure does;
  the Results page keeps the copper.

### Removed

- **Targets is gone (FAL-621).** The Targets button on Crafts and the
  Sniper, and the "keep N" lists behind it.
  - **Gone with it**
    - The Target box on a craft's detail page.
    - Settings' Default target, the Sniper's limit for items with no target.
    - `/fal target`, `/fal keep` and `/fal craftlist`.
    - "hold N" on the Sniper's Recommended rows; the row's tooltip still
      says how many you hold.
  - The Sniper and Plan no longer stop at what you hold.
  - Bags, the Mail helper and the Disenchant helper hold units back only
    for a tracked SkillUp route.
  - Your targets and sets are cleared from the save at the next login.
  - The "(FAL) Targets" Auctionator List goes once, with any items you
    added to it by hand, and so do its old names "Ledger Targets" and
    "AHLedger Crafts".
    - At login, or when you close the AH if it is open then.
  - *(thanks @ttik3r)*
- **Classic dark skin removed (FAL-622).** Settings > Look > Skin no longer
  offers Classic dark; Stone, Classic, Terminal and EllesmereUI remain.
  - If you used Classic dark, the window opens in Classic.
  - *(thanks @ttik3r)*

### For contributors

- **The playground and the layout sweep can run with many alts (FAL-639).**
  `?alts=24` in the playground, `FAL_ALTS=24` headless and `alts = 24` in a
  release journey's boot add characters up to that count.
  `scripts/release-test.sh` sweeps the layout with 24.

## 0.1.6.1 (2026-12-15)

### Added

- **Crafts > Can learn shows the item a recipe makes under it.**
  A row under each recipe that makes an item, in Can learn and All recipes.
  - **The row**
    - The item's icon and its name in quality colour.
    - x2 when one craft makes more than one.
    - **Profit:** its market value per unit.
  - **Clicks**
    - **Hover:** the item's tooltip.
    - **Shift-click:** link it.
  - Sorting and filtering keep it with its recipe.
  - The chip counts are still recipes only.
  - *Suggested by ttik3r.*

### Changed

- **Tooltip Editor.**
  A window to choose and order every tooltip line, with a live preview.
  - **Opening it**
    - Settings > Tooltips has an Open Tooltip Editor button.
    - The Settings sidebar has a Tooltip Editor entry under Tooltips.
    - /fal tooltips opens it too.
  - **The window**
    - **Left:** every tooltip line with On, Shift, Alt and Off buttons.
    - Presets, a filter and Reset.
    - **Right:** a live tooltip for a gear piece, herb, recipe, crate, mob,
      ore vein or herb node.
    - Shift-click or drop any item on it to preview it.
  - **Preview**
    - **Click a line:** cycle it.
    - **Drag a line:** move it inside its block.
    - **On, Shift or Alt chip:** show what a player sees with that key.
    - **Hold the key:** the same view without clicking.
  - Last sold and last bought, the hold-key hint, the game's sell price
    line, the sell verdict spot and the AH that prices disenchanting moved
    into it.
- **Mob and node tooltips price items at Auctionator's scan price.**
  Per kill, Per gather, Skinning and drop rows use your last scan price.
  - They used the Market value after the cut, so a Tin Vein read 1s 90c.
  - The ore's own tooltip said 2s, the scan price before the 5% AH cut.
  - An item with no scan price falls back to Market value, then vendor.
  - The Farming tab and other pages still count after the cut.
  - *(thanks @ttik3r)*

### Fixed

- **Bags > Stash values soulbound gear at its vendor price.** A BoE item you
  have equipped is soulbound and can no longer go on the AH, so its row, the
  column totals, Stats > Capital and the recorded net worth now use the vendor
  sell price, and the % column says vendor. An item with free and bound
  copies gets one row of each. Bags update on the next bag change, the bank on
  the next visit.
- **Sell chance for items you have never sold now follows how fast the AH
  clears them.** With no postings of yours, the tooltip, Bags, Sniper,
  Capital and the verdict read the chance from Auctionator's scans as a unit
  posted at or under the lowest price: a steady seller with a deep listing
  now reads 90%, as its Speed line says, where it showed about 6%. An item
  with a thin listing that rarely clears stays low, a speed read from few
  scans counts less, and scans over 2 days old are not used. Until you have
  sold 10 of an item, your own postings and the scans blend, so one unsold
  posting no longer drops it to a few percent. Stats' rate and Capital's days
  to sell follow the same chance.

## 0.1.6 (2026-12-15)

### Added

- **Services: tips tied to enchants, portals, summons and Pick Lock, with
  an enchant price list (FAL-284).** The Services tab's Overview
  totals the tips players gave you in a trade tied to a service (an enchant,
  a portal, a summon, Pick Lock, conjured food and water handed over) for the
  range and character picked: tips, average tip and best customer, each service with its times and tips, and a feed of who
  tipped for what. Next to it, the enchants you know with what their
  materials cost now, your tip (your average until you type one) and the
  charge; tick the ones to offer and Post to Trade sends one message to the
  Trade channel per press.
- **Sold, won and undercut cards (FAL-297).** A card with the item's icon
  pops up when an auction sells (with the money after the AH cut), when you
  win an auction, and when an Undercut scan or an Auctionator scan finds one
  of your auctions undercut. Each has a sound; switch them off, or the sound,
  under Settings > Chat & alerts. Drag the cards to move them.
- **Valuable drop card (FAL-377).** Looting a drop worth 10g or more pops a
  card with the item, what it is worth at today's AH value after the cut and
  the mob it came from. Set the amount (1g to 100g) or turn it off under
  Settings > Chat & alerts > Drops.
- **Walk the Farming places with the keyboard (FAL-377).** After a click on a
  place in Farming > Gathering, Up and Down pick the place above or below,
  Right and Left open and close a zone's subzones, and Enter opens or closes
  it. Escape or moving the mouse off the page hands the keys back to the game.
- **Gold waiting in your mailbox counts toward your net worth (FAL-435).**
  Opening the mailbox records the gold in it (sales, refunds, money from your
  alts), and it is read again as you take it, so it is never counted twice.
  It shows as the MAIL column of the Net worth panel, in the Net worth chart
  and its export, and in the net worth totals. The net worth beside the cog
  includes it; hover it to see the mailbox gold.
- **A person chip on the Bags page's Stash view hides the character names
  (FAL-438).** Left of the % chip, the chip with a person icon hides the
  holder part of the rows' tags (the name, or "2 characters"); the count
  stays and the item names get the room. The hover still lists who holds each
  item, and the choice is saved.
- **Crafts > Can learn lists every recipe you could get, in any profession
  (FAL-440).** The new All recipes chip shows the recipes none of your
  characters knows, even above your skill or in a profession nobody has, by
  profit per craft. A profession button filters the list. The source says AH
  when the recipe sells there, and a recipe sold for Merchant's Favor is
  priced at the cheapest crate fill, so the payback counts the real cost of
  getting it.
- **Farming has a Materials view: the price of every herb, ore, leather,
  cloth, fish and elemental, with a button to watch them all
  (FAL-441).** Open Farming
  and press Materials. Pick a kind (Herbs, Mining, Skinning, Cloth, Fish &
  meat, Elementals) to see its prices, the normal price, the 24h change and
  the gold a day each one makes, and press Add to Watchlist to put them in Market
  in a group for each kind. Items you already watch stay where they are.
- **Crafts has a Cooldowns list that prices each profession cooldown
  (FAL-442).** The new Cooldowns button on the Crafts bar lists every
  transmute, Mooncloth and other cooldown your characters know: who, when it
  is ready, the profit of one craft after the AH cut, and the profit per day
  of the cooldown. Recipes that share one cooldown, such as the transmutes,
  count once, with the best one per day. A cooldown recipe none of your
  characters has learned shows its price and how many days of cooldown profit
  pay it back (for a transmute, the gain over the best one you know). Ready
  cooldowns stay in the list, and the length of each is recorded the next
  time you open the profession window.
- **Plan can hide tools and low-confidence actions with saved filters (FAL-443).** On
  the Plan page, the Filters row now holds Quick | Week, a chip per tool
  (Buy, Craft, Disenchant, Vendor) that shows how many actions it has and
  turns the tool off, and a confidence menu (Any, Medium+, High). The summary
  says how many actions the filters hide, and Reset filters brings them back.
- **All recipes now lists the recipes a profession trainer teaches, and shows
  the standing a recipe's vendor needs (FAL-444, FAL-445).** In Crafts > Can learn > All
  recipes, trainer recipes show Source "Trainer" with their materials and
  profit (the skill is an estimate, marked ~). A recipe sold only at a
  reputation standing says so in its tooltip and Source column (for example
  Vendor, Honored), and your best character's standing with that faction
  shows once the game has told Forever.
- **All recipes counts the skill climb in a new recipe's payback (FAL-446).**
  A recipe above your best skill, or in a profession none of your characters
  has, now shows what it costs to level up to it (the Level up planner's net
  cost, from your best skill or from 1) in a Climb column and in its tooltip,
  and Pays back counts the recipe's price plus that climb. A climb the
  planner cannot price says why in the tooltip. A plain click on a Can learn
  row now opens the item peek.
- **Crafts shows who knows each recipe, a Trust level for the product, and
  recipes nobody knows yet (FAL-447).** The Crafts list has Known by and Trust columns.
  Switch off Known recipes only (next to Min profit) to also list recipes
  none of your characters knows, marked Unlearned, with the recipe's price
  and how many crafts pay it back. A craft's detail now has Sale options: AH
  after the cut against what a vendor pays, and which is better.
- **Market can now narrow items by category, quality, level and what you can
  use, and shows item level, market value and units listed
  (FAL-448).** On Market, the left pane has Groups, Category and Filters
  tabs: pick an item class and subclass, a quality, a required or item level range, or tick Usable, Exact
  name, Owned and Sold before. New columns show item level, the market value
  and units listed. The filters cut your watchlist or search results.
- **Market lists the other versions of a piece of gear under its row (FAL-449).** On
  Market, a row for gear that Auctionator prices in several versions (item
  levels, or random suffixes) has a + at its left. Press it to see each other
  version's price, normal price and units listed under the item, and click
  one to see its chart. It shows how much the version you hold is worth next
  to the others.
- **Sniper has a Flips view that lists items you can buy on one auction house
  and resell for more on the other (FAL-450).** Open Sniper > Flips to see every item
  cheaper on your faction AH than on Blackwater, or the other way, with the
  profit after the cut, the margin, how old the price is and a trust level.
  Low-trust rows are hidden until you press Show risky. To buy one, open the
  AH it says to buy on and scan there.
- **Click a Sniper row to see why it is a deal: its prices, profit, age and
  each trust check (FAL-451).** In Sniper, click a scan result, a Recommended deal or a
  Flips row to open a pane with the lowest listing, the normal value, the
  value after the cut, the profit and margin, the price age and every trust
  check in green, orange or red. The scan and Recommended tables also get
  Margin and Age columns.
- **Item tooltips show what a crafted item costs to make, the lowest AH price
  with units listed and its age, and the vendor price (FAL-453).** Hold Alt on
  a crafted item: it says what it costs to make, who knows the recipe and the
  profit after the cut. Two more lines start off: how many are listed at the
  AH and how old that price is, and a single item's vendor price. Each line
  has its own setting in Settings > Tooltips.
- **Farming shows how far to trust each item's gold a day, and where its
  price is heading (FAL-454).** In Farming, What to gather and Materials have two new
  columns: 7d, the price change over the last week (green up, red down), and
  Confidence, high, medium or low from how many days of prices there are, how
  much the price swings and how much sells a day. Hover a row for the
  reasons. The list stays in order of gold a day; rows of low confidence are
  dimmed, not hidden.
- **The Shopping list button shows how many items are on the list (FAL-482).**
  A small number sits on the button's corner (99+ above 99) and follows the
  list as you add and remove items from any page or from /fal shopping. When
  you add an item the number pops and the button flashes gold once. The
  button's tooltip says how many items are on the list.
- **Mass buy (FAL-489).** In Goblinomics, the Auction House panel's new Mass
  buy tab buys a quantity of one item within a price range: pick the item
  (type it, shift-click it, or Mass buy from any item's right-click menu),
  set the quantity and the most you pay each, and press Start. Each press of
  Buy next (or its key under Key bindings) does one step: search, buy, then
  confirm, with all of the Sniper's gold, bag and price checks. A price above
  your max is never bought. Commodities buy cheapest first, so Min applies to
  single auctions.
- **Services tab: Disenchanting history, with its own window (FAL-490).** A
  Services tab in Ledger mode, between Crates and Bags (in Goblinomics,
  /fal services opens it), one row of pages. One of its pages, Disenchanting, shows what you
  disenchanted in the range for the character picked in Filters: how many,
  what the materials were worth when you got them and what they are worth
  now, the items and the materials. Pop out opens it in a window of its own
  that you can move and resize; /fal services disenchanting, a key binding,
  the minimap menu and the Disenchant helper's History button open it too.
  Disenchants are now kept for a year.
- **Mob tooltips: what a kill is worth and its best drops (FAL-494, FAL-377).**
  Hovering a mob you have looted shows what a kill gave you on average (its
  drops at today's value after the AH cut, and its coin) with your kill
  count, and the three drops worth the most a kill with how often each
  dropped. Hold Shift for more of its drops and the coin a kill. Each line has
  its mode under Settings > Tooltips > Mob and node tooltips.
- **SkillUp Forever: trainer skill and fee, skill-up colours, fees in the
  climb.** With SkillUp Forever loaded, Crafts > Can learn shows the real
  skill a trainer asks and the trainer's fee as the recipe's price, with its
  payback, and offers it under Can learn now. The Level up planner and the
  climbs use SkillUp's skill-up colours for recipes your profession windows
  never gave colours for. A climb that crafts a trainer recipe nobody knows
  adds its trainer fee once, and the row's tooltip says so. Without SkillUp,
  or while it is loading, nothing changes.
- **Items Polestar still needs stay in your bags (FAL-499).** With Polestar loaded, an
  item a quest in your log or a guide step ahead still asks for goes to the
  Keep group on the Bags lists and the tooltip verdict says KEEP. The
  Disenchant helper never offers it and the Mail helper leaves it in your
  bags.
- **Guide me to a recipe's source with Polestar (FAL-500).** With Polestar loaded, a
  Crafts > Can learn row's right-click menu and an unlearned craft's detail
  offer Guide me to its source: Polestar's guide then takes you to the
  vendor, the drop or the quest. When it cannot build one, a chat line says
  why.
- **SkillUp Forever: recipes your alts learned.** With SkillUp Forever
  loaded, the recipes it saw your characters learn count as known: Crafts >
  Can learn no longer offers a recipe to an alt that knows it, and the Known
  by column names the alt, even for characters you never opened a profession
  window on. Nothing is saved from SkillUp. Without it nothing changes.
- **SkillUp Forever: keep the reagents of a tracked route.** With SkillUp
  Forever loaded, the reagents a tracked profession route still needs stay in
  your bags: they are listed under Keep (up to what the route needs) with the
  reason "SkillUp route: <profession> to <target>", outside the sell totals,
  and the Disenchant and Mail helpers do not offer them. Untrack the route
  and they sell again. Without SkillUp nothing changes.
- **SkillUp Forever: craft cost through cheaper sub-crafts.** With SkillUp
  Forever loaded, the Crafts detail shows when crafting a recipe's parts
  yourself is cheaper than buying them: the Materials tile, the reagent
  table and the profit use that cost, and a line names the parts to craft.
  The Crafts list follows only when every raw material has a price, the
  shopping list buys those raw materials and the Plan counts their cost. Sub-craft knowledge is
  the current character's. Without SkillUp nothing changes.
- **Guide me to a farming place with Polestar (FAL-506).** With Polestar loaded, a
  right-click on a place in Farming's Gathering view offers Guide me there
  and sets Polestar's arrow to a spot where you gathered or killed in that
  place. Each place remembers a few such spots, and the saved data for them
  stays small.
- **Item tooltips: your auctions sold, who drops it, the other AH, and the AH
  for Disenchant (FAL-510).** Settings > Tooltips has three new lines. "Your postings"
  (on by default) says how many of the units you posted sold, like "7 of 9
  sold"; it shows only for items you posted. "Dropped by" (off by default)
  lists the top three mobs that drop the item with their zone and percent,
  from the Classic data with your own loot counts put over it. "Other
  auction house" (Shift by default) shows the price at
  Blackwater, or at the faction AH when you are at Blackwater, with its
  median. A new button next to the Disenchant line picks which AH prices the
  materials: the current one, Blackwater, or the better of the two for each
  material. Suggested by ttik3r.
- **Services has a page per service: water and food, portals, summons and
  lockboxes (FAL-523).** Services opens on Overview, with a page
  for each service your character can offer. Each page lists its own tips, a
  price list with your tip per row, and Post to Trade for that page's rows:
  conjured food and water, portals with a Rune of Portals, Ritual of
  Summoning, and the lockboxes your Lockpicking skill opens.
- **A Trust column on Deals (FAL-531).** Each deal shows its trust out of 100
  in its level's colour, the same score and words as the detail pane and
  Deals you bought, and the header sorts by it. The tooltip names the level.
  The list keeps more room for the item name and its tags, so at a narrow
  window the number columns are squeezed. Reported by ttik3r.
- **Mass buy and the Sniper: pick the item from a list of names (FAL-534).**
  Type two letters of an item's name in the Mass buy Item box or the Sniper's
  Add box and the names that match drop down, with icon, quality colour and
  Auctionator price. Click one, or press Down and Enter, to take it. A new
  magnifier button next to the box takes the item you last searched in
  Auctionator. (requested by ttik3r)
- **Tooltip editor in Settings > Tooltips.** Settings > Tooltips now lets you
  build the item tooltip with a preview. Pick Minimal, Trader or Full, or
  tick the lines you want as chips under No key, Shift or Alt, and watch a
  sample item change beside the window. Click a line in the preview to turn
  it off. The mob lines have their own Mob tooltips section.
- **Tooltips: Skinning, Herbs and Mining lines of their own (FAL-545).** A
  mob you skinned now shows a Skinning line with what skinning a corpse gave
  on average and the best skins (it used to wait under Shift, below more
  drops). A herb node or an ore vein you gathered shows a Per gather line
  with what a gather gave on average and the items worth the most, with how
  often a gather gave each; a node is named from the gathers you make from
  this version on. Each has its own On, Shift, Alt or Off under Settings >
  Tooltips > Mob and node tooltips, and all three are On.
- **Market: switch between your faction's AH and Blackwater.** The Market
  list has a Faction AH / Blackwater switch above the column headers, saved
  with the other Market settings. With Blackwater on, the rows and the item
  detail show the Blackwater price, change and price history from our own
  scans there, the detail names the AH's 15% cut and what the market value
  nets after it, and an item with no Blackwater prices says so instead of
  showing a faction price or a vendor price. Sold, Net, the buy and sell
  markers and the sell chance count only the AH picked. Purchases are now
  recorded with the AH they were bought at; older ones have none, so they
  are left out at Blackwater.

### Changed

- **The AH panel header shows only Today and Listed.** Today reads "+4g 20s ·
  3 sales", or "no sales" on a day with nothing; Listed reads "7 on the AH ·
  2 end in 2h", or "nothing on the AH". The post price, sell chance and price
  points that followed the item you picked are gone from the panel, with
  their Settings > Goblinomics > AH panel check box; the item tooltip's Post
  near line stays.
- **Activity folds long runs of looting, vendor sales, trainers, repairs and
  unexplained gold into one row (FAL-425).** In Activity > Other and the
  Ledger page's Recent activity, three or more of one character's looted coins
  (30 minutes apart at most), group shares, sales at a merchant, trainer
  visits, repairs or unexplained gold (5 minutes apart) show as one row such as
  "Looted × 12" with the summed amount; its tooltip lists each line. Purchases
  stay one row each. Totals, filters, exports and your records stay one line
  per event.
- **Recent activity on the Ledger page scrolls (FAL-426).** Use the mouse wheel or the
  scroll bar to go back through the newest 100 events, in the Simple and the
  Detailed layout; All activity > still opens the full list.
- **The Bags page's Stash character picker opens on the character you play
  (FAL-433).** Each login starts on the character you are playing (All
  characters when it has no inventory snapshot or is ignored). A pick,
  another character or All characters, lasts until you log out instead of
  following you to every character.
- **The Ledger page's chart has a Profit | Gold | Net worth switch, and your
  gold stays on the Ledger page (FAL-434).** Gold shows the gold you hold per
  day over the picked range, Net worth the gold plus your items and auctions,
  each for the character picked in Filters or all of them, with the Export
  button writing the view you see. A click on a Net worth row picks that
  character and shows its Net worth chart, instead of opening Market. The
  title bar number now counts only the current realm's characters, like the
  charts and the Net worth rows. Market's Your gold and Net worth views are
  gone; the Ledger page's chart replaces them.
- **The title bar shows your net worth (FAL-439).** The number left of the
  cog is now the Ledger page's Net worth total (cash, items and auctions
  after the AH cut, and gold in the mailbox) for the character picked in
  Filters or all of them, instead of cash only. Its tooltip splits it into
  those parts, and a click opens the Ledger chart on Net worth.
- **Can learn now leaves out characters whose standing is too low, and recipe
  faction names follow your game language (FAL-445).** A recipe that needs a
  reputation standing no longer counts a character as able to learn it when
  that character's recorded standing is lower; All recipes names who has the
  skill and the standing they have. Faction names in the tooltips use the
  game's own language, and the Source column no longer adds a standing to
  recipes whose seller has not been seen yet.
- **Sniper's Flips list ends in a footer with its count and price freshness
  (FAL-452).** Under the Flips list one line says how many flips are shown,
  how many low-trust ones Show risky would add, and how old your last scan
  is. The line above the list keeps how many items were compared.
- **Sniper, Crafts, Disenchant and Vendor end in a footer with counts and
  price freshness (FAL-452).** Under each list one line says how many rows
  are shown, how many are profitable, their total profit and, on the Sniper,
  how many risky listings Hide risky holds back. On the right it shows how
  old your last scan is ("Your scan 1h ago") or "No scan yet". The counts
  left the line above the list, which is shorter now. A narrow window drops
  the parts it cannot fit instead of cutting the text.
- **Plan: cooldown crafts, crate fills and cross-AH flips are actions
  (FAL-455).** The Plan now suggests three more moves, each with its own
  chip, count and confidence. Cooldown: a ready profession cooldown of a
  recipe you know that makes money becomes "<recipe> on <character>", one per
  group per character, for any of your characters. Crates: a crate fill for
  Merchant's Favor appears when the Favor buys recipes you can learn that
  cost more on the AH than the fill (writs give reputation, not gold, so they
  have no action). Flips: an item from Sniper > Flips is a buy at the cheap
  auction house, sell at the other action, with the flip's trust as its
  confidence. They are advice only: the button opens Crafts > Cooldowns,
  Crates or Sniper > Flips, and nothing is bought, crafted or posted.
- **Each source of gold has its own colour on every skin (FAL-457, FAL-458).** Auction house,
  mail, trades, questing, vendors, looting and spending keep one colour
  across the Ledger, Activity and the profit chart, and none of them is the
  green or red of a gain or loss. Type badges take these colours in their skin's own style, the KPI tiles
  show a coloured bar on every skin, and the Out column of Where gold came
  from is muted so Net carries the colour.
- **The Ledger's panels breathe and its headings go quiet: a 4/8/12/16
  spacing scale, sentence-case titles and captions, a bar behind each source
  (FAL-459, FAL-460).** Panel titles and KPI captions are now sentence case
  ("Profit curve · 30 days", "Net") instead of capitals, with the range in a
  small muted chip and the captions muted; column heads stay capitals,
  totals rows are plain text, and a value that is not known yet shows
  a dim dash instead of a question mark. Panels and tiles sit 8 px apart,
  panel rows are 21 px and a panel's first row starts a fixed distance under
  its title. In "Where gold came from" a bar in the source's colour sits
  behind each name, as wide as the source is large, instead of the small dot.
  Gold is kept for money, totals and selection: links such as "All activity
  >" use the accent colour.
- **Buttons, dropdowns, headings and icon buttons look the same everywhere (FAL-461, FAL-462, FAL-464).**
  Every button takes the skin's own height (Stone 24, Classic 22, Terminal
  20) instead of a mix of 18 to 24, dropdowns show a small arrow at their
  right edge, section headings share one look in the skin's heading colour, and the cog, mail and similar
  icon buttons dim at rest and turn gold when on or hovered. A disabled check
  box dims and ignores clicks.
- **Empty lists offer a way back (FAL-463, FAL-465).** An empty list now shows an icon, what is
  missing and why, and a Show all button that clears the filters hiding the
  rows. Tooltip hints all read the same way, the key first and then what it
  does (for example "Click open it in Activity"), in one dim colour, after a
  blank line.
- **Market keeps the [+] on a gear row whose versions your filters hide, and
  says so (FAL-472).** Open a row with other gear versions and set filters
  that drop all of them: the row keeps its [-] and a line under it reads "All
  versions hidden by the filters", so you can close it or clear the filters.
- **Plan detail panel shows the whole picture (FAL-478).** Click a row in
  Plan and the panel on the right now lists what to do in one sentence, the
  prices, how far to trust it with the reasons behind the score, and the
  profit each and if everything sells. This also fixes the breakdown that
  showed only "CHANCE" and "..." in game: each line is now its own text.
- **The item tooltip's Ledger block now reads in two columns.** Labels sit on
  the left and every amount on the right, one fact per line (Market value,
  Volatility and Volume, Trend and Listed). The Disenchant lines show each
  result's icon in its quality colour, its count and chance (2-5x 75%) and
  its value, as suggested by ttik3r. The per-material unit price is gone: a row now
  shows that material's expected value after the AH cut, so the rows add up to
  the total, and "AH beats ..." keeps the runner-up's value.
- **A click on an item row shows the item, Shift-click adds it to the
  shopping list (FAL-480).** On Disenchant, Vendor (both views) and Crates
  (both views) a click opens the item peek beside the window and Shift-click
  puts the row on its shopping list, as a click did before; the right-click
  menu is unchanged. The Farming Gathering item, What to farm and Materials
  lists open the peek on a click too. Shift-click on a row no longer opens
  Market on any list: the peek's Open in Market button does. Asked for by
  ttik3r.
- **Market groups come in sections, and Category sits under Filters
  (FAL-481).** The Groups list on the Market page shows All watched and
  Ungrouped, then My groups (the ones you made) and Default groups (the ones
  Add to Watchlist on the Farming page made: Herbs, Mining, Skinning, Cloth, Fish
  & meat, Elementals). The Category tree moved into the Filters tab, under
  the other filters, and the tab's count includes the category you picked.
- **The Disenchant helper is narrower and its button wears the skin (FAL-483).** The
  window now sizes to its content instead of being about 440 px wide, and the
  Disenchant next button keeps the skin's look (dimmed, not the stock flat
  grey) when there is nothing to disenchant. Suggested by ttik3r.
- **Tool headers lose the info line.** Plan, Sniper, Crafts, Disenchant,
  Vendor and Crates now show only their controls, in at most two rows, with
  the (?) and the main action at the right end of the first. What the line
  used to say, such as not enough data for N more or N more items loading, is
  in the (?) tooltip under the help. On Plan the (?) sits with the gold on
  hand on the Invest row. Suggested by ttik3r.
- **The (?) help tooltips are laid out, not a block of text.** Each one now
  has a gold title, a short intro, headed sections (how it is ranked, filters
  and settings, clicks), formulas on their own coloured line and a dim last
  line, wrapped to a narrow width. What the tool is doing right now (a scan,
  not enough data) shows in orange under the title, and the (?) turns gold
  while there is something to read. Every tool lists what its clicks do.
  Suggested by ttik3r (FAL-487).
- **Amounts no longer say "after the AH cut" where every amount already is
  (FAL-488).** The Bags page's Stash line, the net worth and Capital tied up
  tooltips, the Disenchant helper, a cooldown's tooltip and a Results reason
  now just show the amount. Where a list also shows a price before the cut
  (item tooltips, Stats > Capital, Plan reasons, Disenchant deals, Flips,
  Farming), the long "after the cut" is a short "net". Suggested by ttik3r.
- **Shorter, consistent text for shopping lists, Goblinomics and /fal help.**
  A shopping list says one thing once (Added X to "list", Auctionator list "name": N
  items, Nothing to add), in the window or in chat, not both. Goblinomics
  mode has one explanation everywhere. /fal help prints one command per line,
  without the old names, which still work. The hints that told you the
  obvious are gone (show its details, click a header to sort, Select an
  action, Click a card, Click a category, click me for Goblinomics mode).
  Suggested by ttik3r.
- **Plan reasons are short facts.** Each Plan action's reason lists 2 to 4
  short facts that the table's columns do not show (resale value, market
  pace, trust, what you are short of), and the detail panel opens with one
  line such as "Buy 3 at 4g, post at 6g". The Plan note counts what it left
  out with one set of wording. Suggested by ttik3r.
- **A tidier item tooltip (FAL-493).** The Shift hint shows only while rows
  are hidden. The AH lowest price is now a row of the market value, the vendor
  row is left to the game's own Sell Price line unless you hide it, the AH net
  sits beside it, and every row is a grey label with its value on the right.
  The market and the sell chance lines were split so volatility, volume, speed
  and stop can be set one by one; a line you changed keeps its mode and its
  parts follow it. Item tooltips of the equipped comparison get no Ledger
  block, and Settings > Tooltips can turn the block off in Ledger's own lists.
  (suggested by ttik3r)
- **Skill climbs use the game data's skill-up colours.** Crafts > Can learn
  shows the skill a trainer recipe needs without a ~ where the game data has
  it. A known recipe whose colours your profession window gave only at some
  skills is planned from the game data's thresholds, so a climb over it is no
  longer marked an estimate.
- **Shorter text on Ledger home, Stats, Capital and Results.** Tooltips,
  notes and empty states there say one thing each: Capital's row qualifiers
  moved into tooltips, the click-a-header and click-a-number hints are gone,
  and the undercut, deposit, Blackwater and aging notes are shorter.
  Suggested by ttik3r.
- **Shorter text in Settings, the AH panel, the mail helper and trust
  lines.** Tab hovers, empty lists, confirm and chat lines, settings labels
  and notes and the trust lines lose restated hints and say one fact each.
  The mail button is now Take gold. Suggested by ttik3r.
- **Shorter text on Bags, Market and Farming.** Bag hover hints, the Bags
  summary and empty-column lines, the Market no-match notes, filter help and
  range prompt, the price-history notes and the Farming headings and Watch
  these tip say the same with fewer words (suggested by ttik3r).
- **Item tooltip settings read clearer (FAL-510).** The Lines note now lists On,
  Shift or Alt, and Off, the hint check no longer names Shift, and the
  labels of the runner-up, Bags and Crates lines are shorter. On a bag, the
  cheapest one says "Cheapest now" and another bag is "Cheaper: ...".
  Suggested by ttik3r.
- **Settings > Tooltips groups its lines, has a master switch and a (?) on
  every row.** The page opens with the Item tooltip lines switch, the same
  one as on the Modules page, and dims the rest while it is off. The line
  buttons sit under Advice, Market, Your trades, Values and Recipes and
  crates, and each row has a (?) that says in one line what it shows. The
  mode that shows every time is now called On. Suggested by ttik3r.
- **One name for each thing in the add-on's text (FAL-512).** The 14-day
  median is now Market value everywhere; stock levels are Target and Keep is
  only for items you never sell; your lists are the Shopping list, My list
  (Sniper), Watchlist and the Auctionator list; Min profit, AH, posting,
  Deals, Trust, Net, AH cut and Sale rate each read the same on every tab,
  tooltip, setting, help text and chat line, in all five languages. Renamed
  tabs and buttons: Recommended is now Deals, Listings is Postings, Show
  risky is Show low-trust, and /fal target replaces /fal keep (keep still
  works). On Settings > Tooltips, Period and the trend and low-supply
  thresholds now each have a (?), and the two thresholds sit on the page
  instead of behind a cog. Suggested by ttik3r.
- **Services lists each portal, conjured item and lockbox (FAL-523).** The
  Service list on the Services tab named a portal tip just Portal. Tips
  from now on count under the portal you opened, the conjured item you handed
  over most of and the lockbox you picked; older tips stay under Portal,
  Conjured food and water and Pick Lock.
- **Market groups show the change over the range you pick (FAL-524).** The
  percent beside each group in the Market Groups list was always the 24 hour
  change and did not move with the range button. It now adds up the price
  change of the group's items over the selected range, the same one the Change
  column shows, and the group's tooltip names the range. For 24 hours, Today
  and Session, where Auctionator keeps one price a day, it is the 24h change
  (today's price against the last priced day before it), as in the 24h column.
  A group shows a dash when none of its items has anything to compare, and the
  Change column and the item header show a dash too, not a 0%, for an item with
  a single priced day in the range, so items and groups agree
  (thanks @ttik3r).
- **Switch to Goblinomics from the AH panel.** The goblin logo now sits as a
  small tab at the bottom of the panel's side tabs: it is lit while
  Goblinomics is on, and a click switches between Ledger and Goblinomics. The
  header's Goblinomics box, which did not show in game, is gone (FAL-526).
- **The Services tab's (?) sits beside Pop out.** Every page of Services
  keeps one (?) on the top row with headings and terms, so their cards use the
  full width; Pop out windows drop it. Disenchanting also gets a Disenchant
  helper button that opens the Disenchant helper. (thanks @ttik3r)
- **Mass buy: Max each starts at the item's lowest price (FAL-534).** Picking
  an item (a name from the list, a shift-clicked link, the last-search
  button, a drop or the Mass buy menu entry) fills Max each with its current
  lowest price when the box is empty or still holds a price filled this way.
  A Max you typed stays, and with no price known the box stays empty. You
  still press every buy. (requested by ttik3r)
- **Mass buy: Min each is optional (FAL-534).** Leave Min each empty and the
  run buys the cheapest units first, up to your Quantity and never above Max
  each. The empty box now says "optional". Max each stays required: it is
  your spending cap. (reported by ttik3r)
- **Mass buy: a clearer pane, and Pause (FAL-534).** The item shows its icon
  and name in its quality colour, with the lowest price under it. A run shows
  a progress bar, what you spent and the average price each, and a table of
  the listings it will buy, with the next buy marked. Pause holds a run: Buy
  next, the key and the wheel do nothing until Resume, which searches again.
  A finished run offers New run. The order is locked while a run is on, and
  the explanatory lines are gone. Every purchase is still one press.
  (requested by ttik3r)
- **The AH panel's goblin tab has no glow (FAL-535).** The Goblinomics switch
  at the bottom of the AH panel's side tabs shows its state by colour only:
  in colour while Goblinomics is on, grey in Ledger mode. Requested by ttik3r.
- **Two lists, two names (FAL-536).** The Ledger's own list is now the Ledger
  Shopping list everywhere (its window, the coin-bag button, the AH panel's side
  tab, "Add to Ledger Shopping list" in the item menu, /fal shopping), and the
  lists the add-on writes into Auctionator are Auctionator lists: the tool tabs'
  button reads "To Auctionator list". Those lists are now named "(FAL) Plan",
  "(FAL) Sniper", "(FAL) Targets", "(FAL) Crafts", "(FAL) Disenchant",
  "(FAL) Crates", "(FAL) Writs", "(FAL) Vendor", "(FAL) Craft Vendor", "(FAL) Level up"
  and "(FAL) AH panel", so they sit together at the top of Auctionator's list of
  lists, and Auctionator's search list is "(FAL) Search (temporary)". Lists you have
  under the old names ("Ledger Plan", "Ledger Vendor", ...) move to the new names at login
  and when the Auction House closes, entries you added by hand included; the old list is
  deleted only after the new one holds every entry, and a move that fails is tried again
  later. A list of yours called just "Ledger" is left alone. Requested by ttik3r.
- **Item tooltips start minimal (FAL-537).** With no key held, an item shows
  only the sell verdict. Hold Shift for the market: market value,
  volatility, volume per day, the trend over the last day and, on gear, what
  it disenchants into. Hold Alt for the crafting lines. The other lines, Last
  sold and Last bought included, start off; turn any of them back on in
  Settings > Tooltips. After the update, every line you never changed takes
  the new setting, and the lines you changed keep theirs. Ctrl is no longer a
  line mode: a line you had on Ctrl now shows with Alt. The Trend line always
  reads the last day.
- **The Services tab's buttons share the row of pages (FAL-541).** The page
  tabs and the buttons for the picked page are one row now: (?), Disenchant
  helper and Pop out at its right, and the lists start right under it. When
  the tabs and buttons do not fit side by side, the tabs become the dropdown
  of pages. (thanks @ttik3r)
- **Market has one Change column, and its headers show in full (FAL-542).**
  On the Market list, vs Market and Trend are now one Change column: the
  price change over the range you picked, + in green and - in red. The
  headers were cut off (VS..., TREN..., SOL...); each now shows in full, with
  the range under it, and a column that does not fit is left out instead.
  Hover a header to read what its column means. (thanks @ttik3r)
- **Market has a Groups button in the narrow layout (FAL-542).**
  When the window is too narrow for the group pane, a Groups button beside
  Filters opens the group list next to the item list. Pick a group to filter
  the list; click the button again or press Escape to close it. The Filters
  menu still holds the groups too. (thanks @ttik3r)
- **Sniper Recommended and Plan count a dip only when it is new (FAL-546).**
  A cheap price that already sat that low on the previous scan is the new price,
  not a dip: Auctionator's usual price lags a falling market, so these showed
  up as deals and resold under what they promised. They are left out and
  counted on the empty Recommended page. Plan's picks from Recommended read
  as leads for a live Sniper scan: low confidence, so a confidence floor
  hides them.
- **Plan: ranks by what each trade is worth, not by return per gold
  (FAL-547).** Every purchase the Plan asks you to make to resell (a buy, a
  flip, a disenchant or a vendor deal) now carries a fixed cost of 50s for the
  time and effort of searching, buying and posting it, taken off its expected
  net, and Plan lists them by that net: a 5 copper listing that returns
  24,000% no longer outranks a 3g buy. The price tiers of one item count as
  one trade. A purchase under 50s is left out and counted in the banner
  ("costing under 50s"); the detail panel shows the cost as "Time and effort".
- **Plan: each item gets its own selling window, and one strong buy may go
  over the cap (FAL-548).** Plan gave every item the same 2 days (or 7 under
  Week), so a slow item, a recipe or a piece of gear selling about a unit a
  day, showed almost no expected profit and dropped under the return floor.
  Under Quick each item now has the window its market needs: 7 days for the
  slow sellers, down to 2 days for items that sell in bulk, and the detail
  panel and the summary name it ("Sell chance in 5 days", "back within 2-7
  days"). Week still gives every item 7 days. The cap of 25%
  of the amount on one item stays, with one exception: the best buy that returns
  30% or more, resells at 1.4 times its price or more and sells almost surely
  may take up to half the amount, and its detail panel says so.
- **Plan: the Quick button no longer says 2d.** The Plan's Quick button reads
  just "Quick", with a tooltip: it sells each item within 2 to 7 days, by how
  fast it sells (FAL-548). Quick gives every item its own window since the
  selling window change, so a flat "2d" was wrong. Week is unchanged.
- **Plan and the deal tools no longer read every drop in the listings as a
  sale (FAL-549).** The sell speed Plan, Crafts and Disenchant
  planned on was the units dropping off an item's listings each
  day, but expired and cancelled auctions drop off too, so most picks showed
  a sure sale within two days. The market's pace now counts 40% of those
  drops (checked against your own postings: single units sold slower than the
  full rate said, most of all when priced above the day's low). Your own
  postings take over as you close them: with many of an item, its sell chance
  is yours. Fewer actions fit what the market takes, and the chances are
  lower.
- **One wording for the Auctionator list button.** The main-window pages (Crates, Crafts, Deals and the other Goblinomics tool pages) read To Auctionator List, like the Auction House tool tabs, instead of Create Auctionator List. Requested by ttik3r.
- **A crate's Auctionator List now holds the crate too.** Shift-clicking a Waylaid
  Crate row (AH panel Crates tab, and the Crates page) puts the crate itself on
  "(FAL) Crates", then its cheapest fill, so you can search the crates on the AH
  as well. The Crates tab's To Auctionator List button is gone, since a crate row
  builds its own list, and the rows use the room. Requested by ttik3r.
- **The Disenchant helper follows the skin and the text size (FAL-467).** Its button
  takes the skin's primary-button look, the next item shows under it with its
  icon, name and quality, and the window grows with the text size and the
  language instead of clipping, and has no empty space when there is nothing
  to list. The Russian column headers no longer cut a word.
- **Auctionator List and Ledger Shopping List are capitalised.** The button
  reads To Auctionator List and the Ledger's own list is the Ledger Shopping
  List in every button, tooltip, menu and message. Only the displayed text
  changed: your lists and their saved names are untouched. Requested by
  ttik3r. The Services page and post prefix for conjured food and drink read Water & Food.
- **A click on an item in Crafts and Bags opens the item peek, not the Market
  tab (FAL-469).** The Cooldowns rows, the craft detail (its button now says
  Item details) and a Bags row with the Auction House closed show the item
  beside the window and the page stays.

### Fixed

- **The Vendor and Crates buttons are no longer covered by the Min profit and
  Max price boxes.** On the Goblinomics Vendor or Crates tool, an item name
  arriving from the game (after you had browsed the Sniper) brought the
  Sniper's Min profit and Max price boxes back over
  the section buttons. They stay hidden outside the Sniper now.
- **Dropdown arrows point down.** The small arrow at the right of every
  dropdown, and on the Bags group headers, pointed up. It now points down,
  and a closed Bags group turns it to the right.
- **An odd last setting stays in the left column.** In Settings, when a section
  has an odd number of settings (the Mining nodes line under Tooltips, for one),
  the last one used to stretch across the full width with its button under the
  right column. It now sits in the left column, its button where the ones above
  have theirs.
- **Market level boxes take digits only.** The level and item level boxes on
  the Market filters now accept only numbers, so typed text no longer shows
  up cut off, like a half colour code.
- **The item tooltip lists the disenchant materials and chances in game, and
  enchanter-made wands get no disenchant value (FAL-427).** The tooltip read
  item facts through a lookup the WoW: Forever client lacks, so it fell back to
  Auctionator's bare price with no materials; your disenchants were saved
  without the item's quality and level, so they never added up to measured
  chances. Both now read the client's item facts. Gear the game won't let you
  disenchant (Lesser and Greater Magic Wand, Lesser and Greater Mystic Wand,
  PvP rank rewards and more, from the client's own item flags) no longer shows
  a disenchant value on the tooltip, in the sell advice or on the Disenchant
  tab.
- **A world drop of one mob reads in the singular.** Farming > Mobs & Drops
  showed "World drop: 1 mobs" in an item's Classic drop data; it now reads "1
  mob", in every language (FAL-429).
- **No empty band above the Disenchant helper's columns.** The Faction AH and
  Blackwater headers always kept room for two lines, which left an empty band
  between the intro line and the headers when they fit on one; they now take
  a second line only in a language where they wrap (FAL-431).
- **Crafts > Can learn > All recipes: the Who column fits long character
  names (FAL-440).** It shows first names only, such as "Aldric 142/175", so
  "Name Surname" characters fit at the largest text size; the row's tooltip
  names each character in full.
- **Farming's 7d and Confidence in What to gather follow a new scan and a new
  day (FAL-454).** In Farming, the 7d trend and the Confidence of What to
  gather were kept until the loot data was rebuilt, so after an Auction House
  scan or past midnight they could show the old figures. They now update with
  the prices, as they do in Materials.
- **The Plan's detail panel no longer runs its text into the Open button
  (FAL-471).** At the smallest window with the largest text, the detail of a
  selected action could overlap its Open in button. The title, reason and
  breakdown now scroll in their own area above the button, which stays at the
  bottom.
- **The AH panel's Undercut tab checks the auction house before it calls an
  auction undercut (FAL-474, reported by ttik3r).** It used to compare each
  auction with Auctionator's price for the bare item, which for random-suffix
  gear is the cheapest copy of any suffix, and counted your own listings, so
  it marked auctions undercut that were not. Now the Undercut scan button
  searches the AH, one search per press for each item, item level and suffix
  you have up, skips your own listings and marks each row "Undercut by X · n
  ahead", "Lowest" or "Not checked"; the header says how many it checked and
  how long ago. Cancel undercut cancels the auction undercut by the most, one
  per press, instead of opening Auctionator's Cancelling tab; it never
  cancels an auction with a bid.
- **Items Auctionator has no price for show their vendor price in Market and
  in Bags (FAL-475).** The Market detail header read "no price" and the Bags
  page's Bank and Mail columns a dash for an item only a vendor buys, such as
  Cartilage Shapers. Both now show what a vendor pays (Market labels it
  "vendor"), and the Stock, the Wealth held stock and the recorded net worth
  count those items at it too, with no AH cut, so the net worth chart steps
  up once, on the day you update. Only items Auctionator has never priced
  qualify. Reported by ttik3r.
- **A dropdown's label stays centred again (FAL-476).** Since the arrow was
  added the label sat to the left. The label is centred as before, with room
  for the arrow on both sides, and the arrow sits close to the right edge.
  Reported by ttik3r.
- **You can drag the Disenchant helper by its list again (FAL-483).** The
  list rows took the mouse for their item tooltip, so a drag that started on
  a row did not move the window. They pass the drag on, and a row's tooltip
  now follows the list when it changes under the mouse.
- **Settings rows no longer turn solid white when you point at them.** The
  highlight on a Settings checkbox row was drawn at full strength, hiding the
  setting's name. It is a faint tint again. Reported by ttik3r.
- **Sale, won and undercut cards sit flush against any screen edge or corner
  (FAL-485).** The stack no longer stops short of the edge or runs its text
  off the screen: it hangs from the corner nearest to where you drop it, and
  a wider or taller stack grows away from that edge. The cards also get an
  even border in your skin, are 25% larger, wrap a long item name instead of
  cutting it, and a sale reads "2s 75c · mail in ~1h"
  without the "after the cut" every figure in the addon already means.
  (reported by ttik3r)
- **A cooldown's whole name shows in the Plan.** A cooldown action such as
  "Mooncloth on Elowen" was cut to "Mooncloth on Elo..." in the Item column
  at the smallest window. While one is in the table, the Plan's rows are two
  lines tall and the name wraps onto a second line, in every language
  (FAL-517).
- **The AH panel's Undercut tab follows your auctions.** After you cancel or
  post an auction, the tab shows the new list at once; it used to keep the old
  one until you picked the tab again (FAL-518).
- **Open pages follow a scan and a new day.** An Auctionator scan or the
  market's new day now refreshes the page you are looking at, so Farming >
  What to gather shows the new 7d change and Confidence without picking the
  tab again (FAL-519).
- **Conjured Cinnamon Rolls handed over in a trade count as a service (FAL-523).**
  Services listed every conjured food but the top rank on Forever, so those
  tips went uncounted. Trades now also keep which portal you opened, which
  lockbox you picked and which conjured items you handed over, for the
  Services pages to come.
- **The Shopping list button's badge counts what you have to buy (FAL-527).**
  The count on the button in the main window's top-right corner now adds up
  the quantities on the list (10 Steam Tonk Controllers read 10, not 1) and
  follows every quantity edit, add, remove and Clear. Above 99 it reads 99+;
  the button's tooltip has the exact numbers. Reported by ttik3r.
- **Mass buy: shift-click fills the Item box, and a typed name starts the run
  (FAL-528).** The Item box now takes an item you shift-click from your bags,
  a chat link, an Auctionator result row or one of the add-on's own rows,
  including items you do not own, and the Sniper's Add box does the same. The
  empty box says "Shift-click or type a name". An item the game could not
  look up by name used to make Start answer "Pick an item first."; it now
  looks the name up in the Market search instead. (reported by ttik3r)
- **Show low-trust now works on Deals (FAL-531).** The Deals list left out
  nothing: low-trust deals were listed whatever the button said, and Deals
  (N) counted them. Deals now hides the deals rated Low trust until you click
  Show low-trust (the button then reads Hide low-trust, and its tooltip says
  which they are), and Deals (N), the chime, the Plan and the Ledger card
  count only the deals shown. A list emptied this way says how many low-trust
  deals it holds. Reported by ttik3r.
- **Trust no longer rates almost every deal Low (FAL-531).** A deal is cheap
  because today's price dipped, and the Falling fast check measured the last
  7 days including that dip, so a flat market read as falling and capped the
  deal at Low. The fall is now measured over the days before today. The stock
  check no longer counts units you bought and have since used up (crafted,
  vendored, mailed on) as stuck: only the units you still hold, by your
  recorded bags, bank, mail and auctions. Reported by ttik3r.
- **Hidden names stay hidden in the Not read yet note (FAL-532).** With the
  person chip off in Bags > Stash, the note over the Bank and Mail columns
  now counts the characters whose bank or mail was not read yet instead of
  naming them.
- **Mass buy: the Item box shows its typing bar (FAL-534).** The grey "Item"
  hint sat right where the typing bar blinks, so a focused box could look as
  if it had none. The hints in the Item and Min each boxes now step aside
  while the box has the focus, and typing in the Item box no longer sets its
  state again on every key. (reported by ttik3r)
- **Auctionator showed "(FAL) Vendor" twice.** Auctionator's API replaces and reads only the first list of a name, so a
  second list of the same name stayed for good. The Ledger now merges such lists into one, with the entries of both and
  none twice, at login, when the Auction House closes and with every write to one of its own lists (the Vendor row
  click, the tool tabs' list button, Crates and the others), out of combat and with the Auction House closed. The
  merged list is made and read back before the old ones are deleted, so a failure never loses a list, and you are
  told once if it could not be merged. Lists you named yourself are never merged. Requested by ttik3r.
- **Each random-suffix version of gear is priced as its own item (FAL-539).**
  Knight's Legguards of the Owl and of the Bear are different items: the
  tooltip, the sell verdict, Bags, net worth, Stats > Capital, Flips, Sniper,
  the price check, posting and gold per hour now price each suffix only from
  its own Auctionator data, never from another suffix or the plain item,
  whose price is the cheapest listing of any suffix. A suffix nobody has
  priced shows no AH price, and its verdict falls to vendor or disenchant.
  The "Price from another version" tooltip line, its setting and the ~ marks
  are gone. (thanks @ttik3r)
- **Your trade history keeps each random-suffix version of gear apart (FAL-540).**
  Sales, purchases, failed auctions and postings of Knight's Legguards of
  the Owl now count only for the Owl version: the Market tab lists each
  version as its own item, and its detail, the tooltip's sales lines and last
  trades, the sell rate, the Auction House panel's post hint and price
  points, Stats > Capital, the Results lists and Flips no longer mix the Owl,
  the Bear and the plain item. A sale or a failed auction closes a posting of
  its own version only. Your existing records are sorted into versions a
  little after login, and a cost you set by hand on such gear applies to each
  of its versions. (thanks @ttik3r)
- **Farming no longer counts loot another group member won (FAL-553).** In a
  party or raid, Farming and the drop card record a loot window item only
  once your own "You receive loot" line confirms it, so items another player
  won are left out. Alone, every item you loot is recorded as before.
- **No blocked action from the Disenchant helper in combat (FAL-97).** The
  helper's secure button is built when a login in combat ends, and a skin
  change in a fight reaches it when the fight ends, so the game no longer
  shows "Interface action failed because of an AddOn".
- **Sorting who drops an item in Farming no longer errors.** In Farming >
  Mobs & Drops, a click on a column header of an item's drop list (Rate,
  Dropped on, Per kill) raised a Lua error; it now sorts the list.

## 0.1.5 (2026-12-11)

### Added

- **Classic dark skin.** A skin next to Classic with flat near-black panels,
  gold headings over a thin gold rule, gold check boxes and a gold-filled
  selected tab and sidebar item. Pick it in Settings > Look > Skin. (FAL-295)
- **The addon speaks Spanish, Russian and Chinese.** On a Spanish (esES,
  esMX), Russian (ruRU) or Chinese (zhCN, zhTW) game client the pages,
  tooltips, settings, help and chat messages show in that language; What's
  new and other clients stay in English. The translations are new: a fix
  from a native speaker is welcome.
- **Join the Discord (FAL-239).** A new About section in Settings shows the
  version, a Report a bug button and the Discord and GitHub links to copy. The
  /fal bug window shows the Discord link too. The /fal help page has a new
  answer with the invite, and the README, website and CurseForge page link it.
  Ask questions in #help, post bugs in #bugs and ideas in #suggestions.
- **A website.** ttik3r.github.io/ForeverAuctionatorLedger has the install
  steps, every feature by area, the answers from the in-game help and this
  changelog, to read away from the game.
- **Gold only button at the mailbox (FAL-283).** Beside the Inbox, one click
  takes the gold from every mail and leaves items, letters and C.O.D. mail
  where they are, so a mailbox you keep things in stays as it is. Click again
  to stop. Sales it collects keep their buyer, cut and deposit in the ledger,
  as when you open the mail yourself. Drag the button anywhere; Settings >
  Chat & alerts > Mail helper turns it off or puts it back.
- **Farming tab.** Gathering shows your gold per hour by zone and subzone
  from herbs, ore, skins, cloth, fish and chests, with each place's items,
  trips and what to gather there. Mobs & Drops ranks the mobs you killed by
  gold per kill, finds which mobs dropped an item and how often, and lists
  the recipes they can drop. It reads your own loot, at today's prices; /fal
  farming opens it.
- **Disenchant helper.** A window with a "Disenchant next" button that casts
  Disenchant on the next item the Bags page lists under Disenchant, one item
  per press and out of combat only, with the materials' worth at each AH and
  a session count. It skips equipped gear, Equipment Manager sets, kept and
  ignored items, and soulbound and account-bound items. Epics, soulbound
  items you cannot use and items worth more sold are options in Settings >
  Chat & alerts. Open it from the Bags page's "Disenchant (N)" button or
  Disenchant header, the Auction House panel's Disenchant group, the minimap
  button's right-click menu, or after the mailbox closes; bind a key to
  "Disenchant next" under Key bindings.
- **The item tooltip shows what a disenchant gives.** A new Disenchant line
  (Shift by default) shows the value and whether it is an estimate or from
  your own casts, then each material with its quantity range, chance and
  price. The tooltip, the Bags advice and the Disenchant deals now use the
  same value, your measured casts from 5 on, else the estimate. Every tooltip
  line can also be set to Alt or Ctrl, and a Whole stack line multiplies
  market, vendor and disenchant value by the stack under the cursor.
- **Safer Sniper buys.** Settings > Goblinomics > Sniper > Buy safety: a buy
  is not started above the gold you have less an amount you keep back, above
  a most-per-purchase cap you set, or when it does not fit your bags (free
  slots against the stacks it needs). The Sniper also asks before paying,
  always, above an amount or by default only when the price went up since the
  scan: a window with the price, and nothing is paid until you press Buy in
  it. When a price rose above the deal price, the window offers the new price
  instead of dropping the buy.
- **Ignored items.** Right-click an item in the Bags lists, the Market,
  Activity or Stats and pick Ignore this item (or type `/fal ignore <item>`).
  This hides it from Sniper, deals, Flips, Bags, Crafts, Plan, Convert advice
  and the Mail helper. Records, targets and needed materials stay. Use
  `/fal unignore <item>` to bring it back. Keep and Ignore replace each
  other; manage both in Settings > Characters & tags.
- **Flash the taskbar icon on a new deal, and fade Ledger windows while you
  move (FAL-296).** Two new options in Settings > Chat & alerts, both off by
  default: the deal chime can also flash the game's taskbar icon, and the
  Ledger window and Auction House panel can drop to a chosen opacity while
  your character moves and return when it stops.
- **Gold that nothing else explains shows as Unattributed (FAL-308).** A gold
  change of 1 gold or more that is not an auction, mail, trade, loot, quest,
  vendor, taxi, trainer or respec line is now recorded in Activity > Other as
  Unattributed, with the NPC, bank, guild bank, barber or stable that was
  open. It counts in the net, so your gold adds up (a dual spec purchase, a
  bank slot).
- **Right-click any item for a shopping list, Market watch and search.** An
  item row anywhere (Activity, Market, Bags, Stats, the Disenchant, Vendor
  and Crates lists, the Auction House panel) now opens one menu on a
  right-click: Add to shopping list, Add to Market watch, Search on the AH
  now (greyed out while the Auction House is closed), Open in Market, then
  Keep and Ignore. The shopping list is a new small window (the minimap
  button's right-click menu, or /fal shopping) that shows your items,
  searches one on a click, and mirrors them to the Auctionator shopping list
  "Ledger Shopping" (one way: it follows your list; with the Auction House
  open a new item reaches it when you close the Auction House, so its
  Shopping tab does not jump). A right-click on a Disenchant, Vendor or Crates row
  opens the menu instead of running the row's left-click action.
- **Ledger Mail: fill To: with an alt in one click.** Each Ledger Mail row
  has a paper plane that puts the route's alt in To: and attaches nothing,
  and an arrow beside Send Mail's To: box lists your alts on this realm in
  their class colours, so a mail you fill by hand no longer needs the name
  typed. Class colours show once each alt has logged in. With Postal, the
  arrow sits right of Postal's contact button.
- **Send a watch group to Auctionator.** Right-click a watch group on the
  Market page (All watched, Ungrouped or one of yours) and pick Send to
  Auctionator shopping list. Auctionator gets a shopping list named after the
  group, holding exactly its items, and sending again updates it. Items whose
  names are not loaded yet are skipped, and the chat says how many. With the
  Auction House open the list updates when you close it. If you already made
  an Auctionator list with that name, you're asked before it is replaced.
- **Disenchant helper button on the Disenchant tab.** The Disenchant tab's
  bar has a Disenchant helper button that opens the helper, as the Bags
  page's Disenchant button does.
- **Last scan in the window's title bar.** The window's top left shows how
  long ago Auctionator last scanned the Auction House, such as "Last scan 10
  min" or "Last scan 2 h".
- **Bags page: a Stash view of everything you hold, and the % change of your
  stock.** A switch at the left of the Bags page's top bar picks Sell action
  (the three ways, as before) or Stash: your bags, bank and mailbox in three
  columns, for every character or one, each item with the character that
  holds it, the type sub-headers always on, and a bank or mailbox never
  opened on a character says so. A 24h, 72h or 7d switch shows, on every row,
  type, column and the headline, how today's price after the AH cut compares
  with N days ago for the units you hold.
- **Bags page: hide the % change with one click.** A % chip beside the 24h,
  72h and 7d switches hides the % on every row, type and column header and
  the headline, in Stash and Sell action; the gold amounts and the gold
  change stay, and item names get the freed room so fewer cut off. The choice
  is kept after a /reload. (thanks @ttik3r)
- **The shopping list in the Auction House panel.** A small ribbon right of
  the Ledger panel's X, with the coin icon of the main window's Shopping
  button, swaps its list for your shopping list, with Search on
  AH and Clear under it; click it again to go back. The panel now opens on
  Bags, its top tab.
- **Sniper: Min profit and Max price on the toolbar.** Sniper > Recommended
  has a Min profit box (profit per unit after the AH cut) and a Max price box
  (price now per unit) at the left of its toolbar. The list follows them as
  you type, and they stay set after a reload. Min profit moved here from
  Settings > Goblinomics > Recommended. The Recommended settings button is
  now Recommended limits, and its tooltip says it opens Settings. The tool's
  description moved from the toolbar into the (?) help.
- **Crates tab in Ledger mode.** Crates now sits between Market and Bags in
  Ledger mode too, with the same crates and writs lists as in Goblinomics;
  switching modes keeps it open. When the tab row runs out of room, tabs fold
  into More.

### Changed

- **Bag sell advice respects your Targets keep.** Units a Targets keep row
  asks for (a keep you set, a craft stock or an active set; not the Sniper's
  stock cap) go to the Keep group in the Bags lists and out of the totals,
  counting what your other characters, bank, mail and open auctions already
  hold. Only the surplus gets a way to sell, and the Bags lists follow a
  keep change at once. The item tooltip says KEEP while you hold no more
  than the keep.
- **Stats opens faster and stays smooth while sales come in.** It works out
  only the section you are looking at, keeps the numbers until your records
  change, and By item sorts and searches without recounting. Tag totals and
  the daily net are far quicker on a long history. Flips, Crafts and
  Blackwater show "-" in the section list until you open them.
- **Item search in Market and the Ledger search box is much faster** on big
  price databases. The item list is indexed once per session, so each letter
  you type costs a few milliseconds instead of a tenth of a second.
- **Search boxes wait for a short pause in typing,** so typing a long name no
  longer stutters on every letter.
- **Charts redraw less.** The profit and price charts redraw once when you
  resize the window instead of on every step, and not at all when their data
  did not change.
- **Goblinomics > Crafts opens and closes a craft without pricing every
  recipe again.**
- **Lists that price many items open faster.** Market values read only the
  last 14 days of an item's history instead of all of it.
- **Pages filtered by realm or search do less work** (Ledger, Activity,
  Stats) on a large history.
- **The Ledger window opens faster and uses less memory.** Its pages and the
  Settings sections are built the first time you open them.
- **Lighter on the game while you craft, loot, open the mailbox and post.**
  Mail is read once per inbox update, bags are only scanned for recipes the
  addon does not know yet, and loot windows are scanned once.
- **Less work on every refresh** for the Sniper buy list, Crafts lists,
  Sessions and other addons' tooltip lookups of your item numbers. The
  Auction House panel no longer redraws for items it is not showing.
- **The Disenchant and Vendor deal lists no longer freeze the game for a
  moment when they refresh (FAL-268).** After you record a sale or
  Auctionator updates, the lists copy Auctionator's prices and read your
  records a little each frame instead of all in one, so the longest frame
  of a refresh is a few milliseconds instead of over a hundred.
- **Recipe sources uses less memory when it is off (FAL-279).** With the
  module off in Settings > Modules, the addon no longer builds its recipe
  table at login. With it on, nothing changes.
- **Goblinomics while the Auction House is open (FAL-290).** Settings >
  General has a new option (off by default): it switches to Goblinomics when
  the Auction House opens and back when it closes, unless you switched
  yourself in between.
- **Settings are denser and easier to scan.** Each setting is one row, its
  name on the left and its control on the right, two to a line when the
  window is wide enough, under small-caps headings. Long sections have tabs
  across the top. Settings you rarely change sit behind a cog on their row;
  Settings > General > Expand less common settings shows them all. Each page
  has Reset (it asks first and only resets that page), Reload UI and Done at
  the bottom, and the Tooltips row in the sidebar has its own on/off switch.
  (FAL-299)
- **Settings is easier to find your way around.** The sidebar groups its
  sections under Set up, Tools, Alerts & info and Data. Long sections (Chat &
  alerts, Data & backups and others when the window is small) show a Jump to
  row of their sub-headings above the controls. Search results are grouped by
  section, with the matching words in gold and the sub-heading each setting
  sits under; clicking a result goes straight to that setting. Each section's
  count covers all its matches, and Russian searches now ignore case. (FAL-299)
- **Activity's toolbar keeps two fixed rows.** The first row holds the view
  switch, the search, Group by and Add entry; the second holds the current
  view's filter chips, so switching between Auction House and Other no longer
  moves the first row or the list. Chips that do not fit the window fold into
  More, which shows selected while a folded chip is on.
- **Plan has a Min profit box.** Type an amount right of Reserve on the Plan
  page and actions that would make less, if everything sells, leave the plan.
  The note on the summary bar counts them. Empty means no minimum.
- **Sniper: the Recommended list gets three quarters of the page.** On the
  Sniper tab, Recommended and My list now fill 75% of the height instead of a
  fixed short box, so more deals show without scrolling; Deals you bought and
  the scan results take the rest.
- **Goblinomics keeps its Activity tab, now right of Ledger (FAL-322).** Your
  sales, purchases and other gold are one click away in either mode, and
  switching modes on Activity stays on Activity.
- **Stats: the character you click shows as picked.** In Stats > Characters
  and Stats > Capital, clicking a character filters the window to it, as
  before, and its row now stays highlighted, so you can see which one is
  picked. Filters clears it.
- **Ledger: the Recent activity rows have a tooltip.** It names the row and
  says a click opens it in Activity.
- **Shift-click on a Disenchant, Vendor or Writs row opens it in Market.** As
  on the other item lists. A plain click still puts it on the page's shopping
  list. The Sniper's empty results now say where Scan is: the AH panel's
  Sniper tab or the Scan key.
- **Reporting a bug is easier.** /fal bug now asks where the bug is (preset
  to the page you have open) and what happens, with a line for your own
  words, and adds facts about that part of the addon. Then copy one box: a
  line to paste in the Discord's #bugs, or a link that opens the GitHub bug
  report already filled in. Names, realms and gold amounts are still left
  out, and nothing is sent.
- **Deals trust your own sell rate in proportion to how often you posted.**
  The Disenchant and Crafts lists and the Plan used to cap an item's chance
  to sell at your own sell chance, even when that rested on one or two
  postings. Your own rate is now blended with the market's: a few postings of
  yours barely move it, and many make it yours, so items you have posted
  little are no longer hidden, and items you post often and never sell stay
  low.
- **Goblinomics tab row.** Goblinomics: Market now sits left of Plan in the
  tab row, and a Shopping list button (a scroll icon) at the right end of the row opens or
  closes the Shopping list window.
- **Plan: Invest and Min profit first, no reserve.** The Plan page's top row
  now reads Invest, Min profit, Quick (2 days), Week (7 days), with your gold
  on hand at the right end. The Plan reserve setting is gone: type the amount
  you want to invest, or leave Invest empty to plan with all your gold on
  hand. Amounts take gold, silver and copper, and silver rolls over, so 1050s
  is 10g 50s.
- **Shopping list button in both modes.** The Shopping list button at the
  right end of the tab row now shows in Ledger mode too, looks like the 7d
  and Filters buttons beside it, and carries the auctioneer's coin stack.
- **Plan's empty hints say where new buys come from.** When the Plan has
  nothing to show, it now says to scan the AH in Sniper for new buys, the one
  Plan source that needs a scan; Crafts, Disenchant and Vendor read
  Auctionator's prices already.
- **The Shopping list window shows how many to buy and what it costs, and
  Search on AH looks up the whole list.** Each row has a quantity box (1 to
  9999) with the Auction House price of one and the total, and the footer
  adds up the list. Search on AH, with the Auction House open, starts an
  Auctionator search for every item with its quantity. The list is no longer
  copied to an Auctionator list: the old "Ledger Shopping" list is deleted
  once, and the help text is gone.
- **Mouse-wheel buying in the Sniper is off by default.** A wheel tick over
  the Sniper results now only scrolls. Turn wheel buying on in Settings >
  Goblinomics > Sniper ("Mouse wheel over the results buys").
- **Set the Sniper and Disenchant keys in Settings.** Settings > Key
  bindings: Scan the next item, Buy next and Disenchant next each have a key
  button and Clear, like Toggle window. Click the button, press the key, and
  Escape cancels. It works out of combat only.
- **Farming: Mobs & Drops ranks mobs by gold per hour and finds who drops an
  item.** Four tiles sum your looted items, coin, gold per hour and best mob.
  Where to farm lists each mob by gold per hour over its runs; Find loot
  searches what you looted and, for items you never looted, the Classic drop
  data. Click a mob for its loot, rates and runs, or an item for the mobs
  that drop it. Near my level and the Drop finder are gone.
- **Hide vendor price moved to What shows.** In Settings > Tooltips, "Hide
  the vendor sell price line" now sits under What shows with the other
  tooltip choices. It still works when the Tooltips module is off.
- **Plan, Sniper results and Recommended name the active threshold when it
  empties them.** A second line under the empty message says the current Min
  profit (and, on Recommended, the max price), so you can see why nothing
  shows.
- **Disenchant and Vendor deals show the Min profit that hides them.** When
  Min profit per deal leaves the Disenchant, Vendor deals or Craft for vendor
  list empty, a second line says "Current min profit: …", so you can see why
  nothing shows.
- **An empty list names the Filters, search and range that hide its rows.**
  Ledger, Activity, Market, Farming and Stats lists that come up empty under
  a picked character, auction house, search, group or range now end with a
  second line such as "Current filters: Alliance AH, Ann" or "Current range:
  7 days", so you see what to change.
- **Choose a Simple or Detailed Ledger page.** In Settings > Ledger page,
  choose a layout for each mode or share one. Simple has three tiles and a
  clearer profit chart. Detailed adds held stock and links chart bars to
  their gold sources. Both show a tools ribbon in Goblinomics mode.
- **A smaller settings cog, and Last scan on the same line.** The title bar's
  settings cog is now no bigger than the ? and your gold beside it, and "Last
  scan" at the top left sits on their line, in the same type as your gold.
- **Where gold came from: an open row's own amount fades.** In the Detailed
  Ledger page, opening Other (or a folded group of small sources) draws its
  Net at a quarter opacity, so the rows under it no longer look like a second
  copy of the same gold. Closing it brings the amount back to full. Reported
  by ttik3r.
- **Shorter tooltips and help tips.** Tooltips, the (?) tips on each tool,
  Settings notes and Help answers are shorter, one idea per line. Goblinomics
  mode shows the formula behind Plan, Sniper, Crafts, Disenchant, Vendor,
  Crates, the Stats sections and the sell chance.
- **Crafts tooltips no longer say "Prices from Auctionator, realistic
  price".** Hovering a Crafts row names a price source only when a material
  is priced from your cost, your history or the vendor price; Auctionator's
  prices are the default. The craft detail's sale note drops "realistic
  price" too. (thanks @ttik3r)

### Fixed

- **A list that opens before the window has its size now draws its rows.**
  Activity and the other lists could open blank, with no column headers,
  until a /reload; they now lay out as soon as they have room.
- **Item posts of more than one record the right price.** A post of several
  of a non-commodity item (gear, for example) was recorded at its buyout
  divided by the quantity, so Activity, post hints and price history showed
  it too cheap. Journalator imports of such posts were cut the same way when
  they had a bid. Item posts of more than one recorded on 0.1.0 keep their
  old, too-low price.
- **Bag price per slot.** The cheapest-bag line no longer shows the answer
  for another auction house or max age while a new one is worked out, a bag
  whose item data had not loaded yet is asked again instead of being given up
  on for the session, and a failed price pass no longer blocks later ones
  until /reload.
- **The Ledger window no longer rebuilds on every frame while records
  arrive.** During a loot window, a mail sweep or a busy auction house it
  refreshes at most twice a second and always ends on the latest numbers.
- **Item tooltips no longer pause on the first hover** after you loot
  something or earn quest or vendor gold.
- **Activity no longer lags when you search, filter or sort a long history.**
  It keeps the events it built and only filters and re-sorts them.
- **Disenchant and Vendor deals no longer say "Looking through Auctionator's
  prices for deals..." forever when reading the prices keeps failing.** After
  three failed tries the page shows the last deals with a note, or says it
  couldn't read Auctionator's prices. Switching AH, changing the deal
  settings or reloading tries again.
- **The deal lists no longer show an old "couldn't read" note after you
  switch AH and back (FAL-278).** The note now goes away as soon as the list
  can read Auctionator's prices again, not only when the next look through
  them finishes.
- **Other gold no longer counts your whole balance out and back.** After
  combat or a loading screen, the Ledger page's Where gold came from showed
  your whole balance as Other, out and in again, and counted some looted
  coins twice. Those lines are now left out, and the old pairs are removed
  from your saved data. Records merged in from an export made before this
  fix keep their old pairs.
- **Gold only waits a step for the sale invoice.** The sale can show its buyer
  and cut instead of an estimate. The tooltip keeps up as you collect, and the
  button reports the client's gold cap when you hit it.
- **Sales and expiries find their auction again (FAL-304).** A sale, expiry
  or cancel that the ledger logged without its posting (no deposit, no item)
  is tied to it at the next login: the posting closes as sold, expired or
  cancelled, an expiry counts the deposit it lost, and a Journalator copy of
  a mail the addon logged itself is dropped. New sales and expiries go to the
  posting with the same price and quantity instead of the oldest one, can
  close a posting Journalator imported, and an expiry takes its item from the
  returned item in the mail. A posting a sale closed is no longer booked as
  lost.
- **A purchase is no longer booked as a cancel fee.** The gold of an Auction
  House purchase made seconds after a cancel was counted twice, as the
  purchase and as the cancel's fee. Money that leaves right after a purchase or
  a buy confirm is the purchase's. Fees recorded that way are cleared once, on
  login, when a purchase in the same minute has the same price (or the same
  total, for a commodity bought in several price tiers). A fee whose cancel
  mail or buyer invoice has not been read yet is not cleaned. A merge or
  import brings its records back through the same step at the next login.
- **Sales read from the mailbox days later are dated when they sold.** A sale
  is no longer dated at the moment you opened the mail: a sale tied to its
  auction is dated no later than that auction's end, so day and week totals,
  best hours and days, time to sell and the sell chance count it on the right
  day. Sales already recorded are corrected once.
- **Imported Journalator sales and expiries are tied to the right posting.**
  The import now pairs each sale, expiry and cancel with the post it closed
  by deposit, quantity, price and time, instead of the oldest post of that
  item, and tags the post with its auction house. Your history imported
  earlier is paired again once at the next login, so posts no longer sit as
  sold or expired with nothing behind them. Lost-deposit totals of imported
  auctions can change with it, and so can the net: each expiry or cancel now
  counts the deposit of the post it really closed, as a recorded one does.
  Other gold stays in time order after an import.
- **Session played time.** Only the reply to the addon's own /played request
  is stored, so your own /played or another addon's no longer overwrites it.
- **Looted gold names its corpse, container or node.** A loot line in the
  Other activity list now names what you looted when the game says what it
  was, and stays plain Loot when it does not. The name no longer carries over
  to gold looted after the window closed.
- **Quest gold keeps the quest title.** A quest turned in no longer shows as
  just Quest in the Other activity list when the game has already dropped it
  from the quest log: the title is remembered from when you accepted it or
  opened its reward dialog.
- **Small repairs are filed as Repairs.** At a merchant that repairs, a gold
  drop that no sale or purchase explains and that is no more than the
  repair-all cost now shows as a Repair in the Other activity list, not as
  Vendor. The totals are the same.
- **Fast vendor sales name the right item.** When you sell several items
  quickly, the Other activity list no longer gives one item's gold to
  another. A change the sold items do not add up to is split by each item's
  vendor price, and any rest is a plain Vendor line. The totals are the same.
- **Profession tools you use are no longer advised for sale (FAL-311).** A
  Skinning Knife, Mining Pick, Blacksmith Hammer, enchanting rod, fishing
  pole or other tool your character's profession needs now says KEEP on its
  tooltip, sits in the Bags lists' Keep group and stays out of the Mail
  helper's AH pile. A character without that profession still gets the usual
  advice. (thanks @ttik3r)
- **Mail helper:** without a bag addon it no longer routes items you marked
  Keep or items Targets holds back to your AH or disenchant alt: the whole
  stack stays in your bags.
- **Switching profile, resetting or importing during an Auction House visit
  keeps your mode (FAL-314).** With Goblinomics while the Auction House is
  open on, closing the Auction House no longer flips you back to Ledger after
  you changed profile, reset settings or imported while it was open.
- **The chart legend no longer sits on top of the bars.** The AH / Other key
  of the Ledger profit curve and the Supply line of the Market chart now sit
  in their own strip above the daily bars, so they stay readable.
- **Other activity labels are more careful.** A repair paid from guild funds
  no longer makes a later small gold drop at that merchant show as a Repair.
  Looted gold names a node only when the tooltip is on the world, and an
  opened item by finding it in your bags, so a moved cursor cannot give a
  wrong name. Abandoned quests no longer keep their titles for the session.
- **A typo in Invest or Min profit keeps the amount you had.** The box on the
  Plan page shows it again and chat says what it could not read.
- **The Disenchant header counts every deal.** "N of M profitable" counted
  the profitable deals among all gear but M among the 300 rows shown, so it
  could read "4345 of 300". M now counts every deal too.
- **Disenchant and Vendor rows go on your Auctionator shopping list.** A
  click on a Goblinomics Disenchant or Vendor row now puts the item on the
  "Ledger Disenchant" or "Ledger Vendor" shopping list (up to its DE or
  vendor value) with the Auction House open too, as Crates rows do, so it
  shows on Auctionator's Shopping tab. It no longer starts a hidden Sniper
  search and jumps to the Sniper page.
- **Long item names and amounts in silver and copper now show whole on the
  Ledger's change tile, Stats > Characters, Crates and Plan (FAL-328).**
- **Mail gold at the gold cap** is no longer booked in Other Activity when
  the server keeps it in the mail, and a C.O.D. you can't afford is no longer
  booked as paid. (FAL-329)
- **The /fal sniper command opens Sniper.** It selects Sniper even if you
  last used Plan or another Goblinomics tab.
- **Activity keeps item and character names readable at the largest text in a
  small window.** With the largest text size in a small window, the Auction
  House list on Activity hid item names behind "..." and cut character names
  short. The names now get their room first: in Goblinomics the Unit column
  gives way when the window is too narrow for every column (the unit price is
  the amount divided by the quantity). At the normal text size every column
  shows as before.
- **Market's no-match message fits a small window.** A Market search with no
  match shows a short header (No matches, or No matches in this group) and
  the reason on its own line under it, so neither is cut off at the smallest
  window.
- **The Filters button no longer cuts off its count at the largest text
  size.** It reads "Filters (1)" in full in the smallest window too.
- **Settings rows no longer overlap a long setting.** A setting whose label
  takes two lines (Chat & alerts in the Terminal skin, for one) no longer has
  the next row drawn over its second line the first time the section opens.
  (FAL-336)
- **Filters (2) is no longer cut off at the largest text size.** The Filters
  button in the window's top bar now grows with its label, so the count of
  active filters stays readable with a character and an auction house both
  picked.
- **The Crafts gold per hour in the Stats list fits in Chinese.** The Crafts
  row in the Stats section list shows its gold per hour in one coin unit
  (62s/h rather than 62s 87c/h), so it is no longer cut off in Chinese at the
  smallest window with the largest text.
- **The mail summary stays on one line.** After collecting mail with many
  kinds of results, the closed summary no longer wraps onto a second line
  that spills out of it: it lists as many counts as fit and folds the rest
  into "+N more". Click it for every row. (FAL-340)
- **Stats > Capital's By character list now shows amounts of a thousand gold
  or more and turn times of 100 days or more whole at the smallest window
  size (FAL-341).**
- **Stats > Fees: the bars no longer draw over the amounts at the largest
  text size; a label too long for the row is cut and shows in full on hover.**
- **Plan and Sniper's recommended picks no longer offer bad deals.** They
  price a resale at a safe price that follows recent days, skip items whose
  prices are too thin, unsteady or old to trust, and skip dips that are only
  a flood of new listings. Plan buys and crafts only as many as the market
  takes within its horizon, leaves out actions worth under 1g, puts at most a
  quarter of the amount on one item, and says how many items it left out for
  unsteady prices. How it works: docs/deal-math.md. (FAL-343)
- **Crafts lists only recipes that make money.** The product counts at the
  price it really sells for and its chance to sell within a day; recipes that
  lose money are no longer listed, and one whose prices are too thin to trust
  is counted as not enough data when it would make your minimum profit at
  today's prices. Plan still weighs every recipe at its own horizon. (FAL-344)
- **Disenchant lists only gear that pays to disenchant.** Each material
  counts at the price it really sells for and the chance it sells within a
  day, less the deposit lost when it does not; gear whose listing Auctionator
  last saw over a day ago, or that pays only on materials with too little
  price data, is counted as not enough data instead of listed. Plan still
  weighs gear whose materials take longer to sell, over its own horizon. Rare
  gear up to item level 20 needs Enchanting 25. (FAL-344)
- **Vendor lists only items you can still buy under a vendor's price.** An
  item whose listing Auctionator last saw over a day ago is counted instead
  of listed, and the rows that lose money (use an item, then sell it to a
  vendor) are off unless you turn them on in Settings. (FAL-344)
- **Vendor prices no longer show what a merchant charges.** For an item the
  game had not loaded yet, the tooltip, the sell verdict, the Bags tab and
  the post check could take Auctionator's merchant price as the vendor
  price, 4 to 5 times what a vendor pays. They now use only the game's own
  sell price, and show the item without a vendor price until it loads.
- **Sniper bar buttons no longer cover the (?).** When a hint line appeared
  on Sniper, Crafts or Plan, Targets, Min profit and Show risky sat on top of
  the (?) until the page refreshed.
- **Plan: the Min profit box shows a whole amount.** An amount in gold,
  silver and copper, such as 3g 55s 26c, was cut off; the box now widens to
  fit it at every text size.
- **Rows you scroll into view in a list now widen its columns, so their
  amounts show whole (FAL-349).**
- **Random-suffix gear is priced for its own suffix.** A Knight's Legguards
  of the Bear is valued at what Bear versions sell for, not the cheapest
  listing of any suffix, so the bag and tooltip verdict no longer says vendor
  when the AH pays more. Sniper hits, the chat price check and recorded post
  prices use it too. Without a price for the suffix, the item's price stands
  in, marked as not exact.
- **With no gold in the mail, the Inbox Gold only button is greyed out and
  reads Gold Only Open. The Ledger Mail buttons sit centred in their panel,
  and the panel widens so a long translation or a big text size shows the
  labels whole (FAL-351).**
- **Escape closes only the dialog on top.** Escape on the bug report (or
  another Ledger dialog such as Add entry or Import) closes that dialog and
  leaves the Ledger window open; the next Escape closes the window.
- **Long item names and short tile notes fit.** The Market detail header
  gives a long item name a second line instead of cutting it, and the Stats >
  Characters tiles make room for their short note (next login) at the
  smallest window and largest text.
- **Random-suffix gear you hold is valued at its own suffix's price.** Gear
  like Knight's Legguards of the Bear in your bags, bank, mail and auctions
  now counts at what that suffix sells for in net worth, Stats > Capital and
  aging stock, and so does such gear you loot (gold per hour) or buy (Flips
  and its recorded market price). A suffix without a price of its own still
  uses the item's price.
- **Resizing the window restacks the Market item header (FAL-360).** When the
  window is resized, the item's name, market value and price-range lines move
  down to make room when they wrap, so they no longer overlap or run past the
  header.
- **Smoother frames after a sale or posting.** With the auction house open, a
  record no longer stalls a frame on a big ledger: the AH panel and the deal
  tabs build the posting list over several frames, and sort it faster when
  imported posts are out of time order.
- **Plan finds buys without a Sniper scan, and its Profit column matches the
  summary.** Sniper Recommended deals now fill the plan, one unit each at
  the price Auctionator saw (marked by when it saw them; a click opens the
  deal in Sniper, where Scan checks it live), so a bigger amount funds more
  steps. Items your scan already searched or bought, and items sold out
  since, stay out. Profit shows what you expect to make, the number Return
  and the summary use. Min profit is the only floor: 1g unless you set it,
  and 0 lets every action in. The banner says how much stays unused and why.
- **The Ledger block shows on the profession window's crafted item.**
  Hovering the item a recipe makes now shows the Ledger lines (market value,
  volume, sell chance, and the Shift lines while you hold Shift), per unit
  like the rest of the block, while Auctionator shows the price of what one
  craft makes. The window redraws that tooltip every frame, which wiped the
  block before it was drawn.
- **Goblinomics info line.** While deals are still loading, the line above a
  Goblinomics tool list fits at the smallest window and the largest text: the
  loading note moves to the (?) tooltip instead of running past the edge.
- **Gold records are right after a /reload, in a group and at the mailbox.**
  A /reload no longer starts a new session, so the This session range keeps
  counting. Coin looted in a group counts once: your share, not also the
  whole corpse's coin. Two identical gold mails opened one after the other
  both count. Session gold per hour no longer counts what you disenchant,
  prospect, mill or open as new loot.
- **Auction House mail is read only from the Auction House.** A player's mail
  with an Auction House subject ("Auction expired: ...", "Auction successful:
  ...") no longer records an expiry or a sale, nor shows as one in the mail summary, and its gold counts as mail.
  An "Outbid on" refund is your own bid coming back, so it no longer shows as
  mail income in Other activity. When you cancel one of two identical stacks,
  the cancel and its fee go to the one you cancelled. (FAL-380)
- **Importing a data string keeps what it should.** A Replace import keeps
  this machine's own auctions, cooldowns, Auctionator list state and measured
  destroy results, and the one-time cleanups don't run again over the
  imported ledger (nor after Erase records or a reset). A Merge import no
  longer adds a second copy of a posting that sold or expired since the
  export, brings in destroy results, and leaves out records with broken
  fields instead of breaking the totals. Archived repair lines and loot get
  the same repairs as live ones, and a TSM row whose item name isn't loaded
  yet still matches the sale the Ledger already recorded.
- **Plan and Targets fixes.** The AH panel's Plan tab and the Plan export
  (CSV) now show the same profit and return as the Plan page, after the
  chance to sell. Plan no longer offers again a Recommended deal the Sniper
  already searched today at that auction house, after you close it. Plan and
  the Bags page now read your Enchanting skill in every game language, and
  from your profession list without opening the Enchanting window. A new keep
  on a row of an ended target set keeps it in that set, and 0 removes it.
- **Stats, Capital and Market numbers follow your filters and new prices.**
  Capital and Results reprice after an Auctionator scan instead of up to an
  hour later, and Capital counts only the stock of characters on the realm
  you are logged in to. Market's Sold, Net and item detail follow the
  character, AH and realm picked in Filters. Stats > Money and Overview show
  your quest, loot and vendor gold for a range without auction house records.
  The Buyers and Durations entries in the Stats list update when you pick
  another range or character.
- **!pc never repeats what the asker typed.** When a !pc request names no
  item, the reply says [Item]: no price data instead of echoing their words
  in party, raid or guild under your name. Someone who keeps asking after
  five replies in 5 minutes gets no reply until they stop for 5 minutes, so
  one player can't keep your character talking.
- **A shopping list the Ledger rebuilds is kept when Auctionator refuses the
  new one.** When a Ledger list grows past its entries it is made again; if
  Auctionator won't make the new list, the old entries are put back instead
  of the list being gone.
- **Ledger home: the percent against the previous period only shows when it
  means something, the fifth tile is "Next move", and a day or less shows the
  profit curve per hour.** A tile no longer shows figures like -6926% when
  the previous period was a few copper or the other side of zero; it shows
  just the gold difference then. The tile that opens Stats > Results is now
  titled Next move instead of Change this week, which was wrong for any range
  but a week. On Session, Today, 1d and any range of a day or less the profit
  curve draws one bar per hour (the CSV export dates carry the hour), and its
  shaded area now runs between the line and zero instead of down to the
  bottom of the chart.
- **Disenchant tooltip lists the materials.** When Auctionator's own
  disenchant price stands in because the materials have no price yet, the
  item tooltip now still lists what a disenchant gives and each chance, with
  the line marked "Auctionator, materials not priced".
- **The Sniper's Confirm button shows its whole label.** With many units at a
  high price, or at a large text size or in another language, the button
  grows to fit "Confirm 13× @ price" instead of cutting it off.
- **The Market chart no longer goes empty on a short range.** With Today or 24
  selected, an item with weeks of price history showed an empty chart and
  "Not enough history — raise Auctionator's price history days". The chart now
  widens to the last 7 days (or all the history) and a grey note says why; the
  header and footer keep following the range. The Auctionator hint stays for
  items whose whole history is under two days, and that note now spans the
  chart's width and wraps evenly. The chart also no longer leaves a gap on the
  right with a lone 0 and 1 scale beside an empty volume pane.
- **Crafts no longer says no recipe makes money when some do.** When Min
  profit hides every recipe, the list says how many make money under it, and
  a second line shows the current Min profit.
- **Big spends no longer land in Unexplained (restricted).** Riding, a talent
  respec, a flight or a mount bought while you are still in combat keep their
  names in Activity > Other, a dual spec bought at your class trainer shows as
  Dual spec and a mount bought from a vendor as Mount (thanks @ttik3r).

### Removed

- **Mastercraft is no longer read (FAL-313).** Cost basis comes from manual
  costs, your purchases and your crafts; craft prices from Auctionator and
  your own history; known recipes from the profession windows you open. The
  Use Mastercraft data setting, its setup switch and /fal craft probe are
  gone.

### For contributors

- **Probe the client's real glyph widths for the layout check (FAL-192).**
  AHLedgerProbe's /ahlprobe glyphs measures the game font, and
  scripts/glyphs_from_probe.lua turns the result into the table the headless
  layout checks use in place of the Palatino estimate.
- **scripts/bench.lua covers the slow paths (FAL-258).** It uses an
  Auctionator stub with about 59k price keys and the realm filter, and has
  limits for a Stats page refresh, a cold tooltip after an other-gold record,
  a Market search and the DE and Vendor deal walks.
- **CI runs on GitHub again** once a pull request is ready for review (drafts
  run nothing). Tests (syntax, tests under Lua 5.1 and LuaJIT, changelog,
  package build) and the PR base check must pass to merge into next. A pushed
  vX.Y.Z tag builds the zip and publishes the GitHub Release.
- **New issue forms and pull request template.** The bug report asks whether
  you searched, the last version that worked and whether it still happens
  with only Auctionator and the Ledger, and keeps private data and security
  problems off public issues. The feature request names what the addon never
  does. Blank issues are off. Pull requests name the AI model when AI helped
  (the harness is optional). docs/release-notes.md has the template for the
  GitHub release and the CurseForge changelog. The fal-api install commands
  name main, since next is the default branch.
- **Changelog entries are grouped as Added, Changed, Fixed, Removed and For
  contributors,** each starting with a bold subject:
  `scripts/changelog.sh add <group> --subject "..." --text "..."`.
  `scripts/changelog.sh notes` prints a release's notes with emoji group
  headings, and the Release workflow publishes them.
- **The probe keeps its topic dumps (FAL-282).** AHLedgerProbe saves each
  /ahlprobe topic dump apart from the event log, so an hour of profession
  casts can't push it out. Profession casts are logged only after /ahlprobe
  casts on.
- **Pre-release tests walk the playground as a player.** Before cutting a
  release from next, check that each player-facing changelog entry has a
  journey, then run scripts/release-test.sh for the local report.
- **Tests run in parallel.** scripts/test.sh runs one test file per core (-j
  N sets the count) and prints only the files that fail. CI runs Lua 5.1 and
  LuaJIT side by side in the one Tests check. (FAL-368)

## 0.1.0 (2026-12-09)

The first public release: an Auctionator plugin that records your auction
house activity and turns it into possible next steps. Every number is after
the AH cut, deposits, cancels and expiries.

### Added

- **A ledger of your auction house gold.** Sales, purchases, expiries, cancels
  and other gold are recorded as they happen, with today, this week and any
  range on the Ledger page.
- **Real profit.** The AH cut and deposits come from the game, and each
  sale's profit uses what you paid: your purchases, a manual cost, your
  crafts' reagents or Mastercraft.
- **Two modes, one click apart.** Ledger keeps it simple with Activity,
  Market, Bags and Stats. Goblinomics adds Plan, Sniper, Crafts, Disenchant,
  Vendor and Crates. The goblin logo or /fal pro switches between them.
- **An Auction House side panel** with today's net, a post price hint, the
  chance to sell and your latest sales.
- **Sell advice in item tooltips:** AH, VENDOR or DISENCHANT, from one sell
  chance worked out from your own posting history.
- **Blackwater.** Postings and sales are tagged with their auction house,
  your faction's (5%) or Blackwater (15%), with the price gap between them.
- **Imports, backups and profiles.** Journalator, Auctionator and TSM
  Accounting imports with undo, automatic backups, export strings and named
  settings profiles.
- **You stay in control.** The addon never scans the AH and never automates a
  protected action: one purchase per key press, no auto-posting, cancelling,
  mailing or vendoring.

Everything, by area:
[docs/features.md](https://github.com/ttik3r/ForeverAuctionatorLedger/blob/main/docs/features.md).
