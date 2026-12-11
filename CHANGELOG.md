# Changelog

What changed in each release of Forever Auctionator Ledger, newest first. Entries
for the coming release wait in `changes/` until it is made (changes/README.md).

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
