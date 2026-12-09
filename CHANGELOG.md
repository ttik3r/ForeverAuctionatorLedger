# Changelog

What changed in each release of Forever Auctionator Ledger, newest first. Entries
for the coming release wait in `changes/` until it is made (changes/README.md).

## 0.1.0 (2026-12-09)

### For players

- 1d (the last 24 hours) is a tooltip period, a minimap menu range ("Last 24
  hours") and an API period. Its market trend compares today's Auctionator
  price with yesterday's.
- Auction House: Open Ledger is a tab under the Ledger side panel, in the
  Auction House's own tab row, instead of a button inside it.
- The profession window helper line is gone (Settings > Professions Window
  with it); Stats > Crafts stays. The Characters row in Stats shows the net
  worth of all your characters instead of their count.
- Gold history no longer records 0 gold when the game reads your gold as 0
  while loading or logging out; the next login fixes the day's entry.
- Auction House side panel: taller rows, so the gold and time on the right no
  longer overlap in any tab. The Undercut tab shows the time left as "1m
  left" or "7h left" instead of a bare "1m", and Bags rows are taller too.
- Auction House panel: clicking a row now searches the item on the Auction
  House (shift-click adds it to a shopping list, ctrl-click opens it in the
  Ledger). After closing the panel with its X, a Ledger tab at the right end
  of the AH window's tab row (or /fal panel) brings it back. The time column
  no longer wraps onto the amount. In Goblinomics mode the panel gets Plan,
  Sniper, Crafts, Disenchant and Vendor tabs, each with a Shopping
  list button.
- Crafted items get a cost basis from the reagents of your recorded crafts.
  Stats > By item, the item view, the tooltip and the post hint show the sell
  chance (from the time your units were listed, with a confidence badge),
  sell-through and deposits lost, and a red "!" with Stop posting when an
  item loses more in deposits than it earns or under 25% of it sells.
- Settings > Tooltips > Hide the vendor sell price line removes the game's
  Sell Price line from item tooltips, for when another addon already shows
  vendor value. Off by default.
- The goblin logo's ring turns goblin green while Goblinomics is on, so you
  can tell the two modes apart at a glance; the window border keeps its own
  colour. Until you first turn Goblinomics on, a one-time "click me for
  Goblinomics mode" pointer next to the logo shows where the switch is.
- Tooltip: the sell verdict sits on the right of the "Ledger" header line as
  one word (AH, VENDOR or DISENCHANT). Settings > Tooltips > Sell verdict
  puts it back on its own line.
- Item tooltips: the age on the Last sold and Last bought lines (10d, 3h,
  5m) is grey, so it stands apart from the yellow label.
- Plan: sell chances no longer read close to 100% for items you rarely post,
  crafts are only the recipes the character knows, a craft sells at today's
  price when it is under the 14-day median, and Buy to disenchant adds the
  best Disenchant deals your Enchanting skill can handle. Characters whose
  surname the game reported as the realm keep one set of records, auction
  house included.
- Net worth counts your gold again for characters whose last login was before
  the logout fix; the Ledger page's Net worth panel now splits each character
  into Cash, Mats, Gear, Cons and Other columns with the total. Categories
  fill in at each character's next login.
- Activity: the Flips filter sits apart from the Sold, Bought, Posted,
  Expired and Cancelled filters, after a small divider.
- Crafts has a Min profit button (Any, 1s, 5s, 10s, 50s, 1g per craft).
  Recipes under it are hidden from the Crafts list and left off its shopping
  list, the Plan and the Plan's crafts card.
- Stats > Characters now leads with what you have: net worth with cash, items
  and items by category (materials, gear, consumables, other), then each
  character's share. Below it, the auction house table shows where the gold
  came from in the chosen range.
- Clicking an item in Bags, Activity, Stats or a Goblinomics list now opens
  its price chart in a drawer beside the window, so you stay on the page you
  were on. Shift-click, or Open in Market in the drawer, still opens Market.
- Sniper: after Add watchlist puts items on the snipe
  list, that button reads Undo add. A click takes back exactly the items it
  added; anything already on the list stays.
- The Stats section list fits the smallest window at every text size. With
  Large text the last sections no longer run off the bottom of the window.
- The Auction House side panel's tabs are now icon tabs down its right edge,
  named on hover, instead of rows that wrapped at the top. The Bags tab shows
  in Ledger mode too.
- In the Auction House panel, clicking an item in the Bags tab now puts it
  up for sale on Auctionator's Selling tab, ready for you to press Post
  (Ctrl-click still opens the Ledger). Expired or cancelled postings and
  Undercut rows do the same when you still hold the item (Alt-click searches
  instead), and a click that cannot search no longer opens the Ledger window;
  it tells you why in the chat.
- Auction House: the AHLedger Crafts shopping list no longer opens and
  searches itself on Auctionator's Shopping tab while you shop. When the list
  is new, or has to grow, the update waits until you close the Auction House.
- The Sniper recommends deals from Auctionator's prices for every item, so
  there is no list to keep: items seen today well under their usual price,
  listed often, worth at least 1g a unit after the cut and not already in
  your stock. Scan searches your own list first, then the top
  recommendations, and the buy list stops at the stock cap.
- Mail recording fixes: identical sales sent apart, and the same AH mail on
  two characters, are now each recorded. Journalator imports no longer
  duplicate sales and buys whose mail you opened late. A Replace import no
  longer records the mail still in your inbox a second time. A won auction
  whose mail a mail opener took before its invoice loaded is recorded at an
  estimated market price, then corrected to the price paid if the mail shows
  again. A failed post no longer takes the next post's auction, two quick
  cancels each keep their own fee, and Undo last import after a restore only
  removes the last import.
- Sniper: scrolling the mouse wheel down over the results now scrolls the list
  and no longer skips listings. A wheel-up confirm needs a short pause on the
  wheel; a bar fills on the Confirm button and the purchase goes through on
  the next tick once it is full, so a fast flick never buys. A purchase already
  sent is never cancelled by Buy next, the wheel or switching the Sniper off:
  if the Auction House does not answer, the Sniper says there is no answer yet
  and it may still go through, and later says if that earlier purchase failed.
- Less stutter while you loot, mail or trade: items recorded in the same moment
  refresh the window once, a closed window does no work at all, and the
  Disenchant, Vendor and Recommended lists no longer recheck every Auctionator
  item after each record.
- Sell chances are now one number, always "within 24h", across the item
  tooltip, the sell verdict, the AH panel, price advice, the Sniper buy list
  and Results, and the deposit they weigh is a 24h post's (or the length you
  pick in the AH sell frame). History imported from Journalator now counts,
  so many chances move. A cancelled auction no longer counts as a failed
  sale in sale rates, and the stop-posting flag on tooltips, Stats > By item
  and the Plan matches the Results list (last 30 days).
- Numbers now agree across the addon. Stats > Capital shows each item's
  market value and its value after the AH cut, and its totals count only
  items with both a price and a cost ("N of M items"). Net worth and the
  Stock line value items after the cut, so your stock value and net worth
  step down once after this update. "Sells for" on crafts is always the
  price after the cut. The most profitable item in Stats now ranks by
  profit, not net, so it may name a different item. Crafts remember what
  their reagents cost when you made them; older crafts are marked
  estimated. At the Blackwater AH, deals use Blackwater prices and its cut.
  The AH cut and deposit come from your own sales and postings. "Today"
  starts at midnight even on the day the clocks change. Cancel fees count
  in every net, the gold chart included.
- Ledger and Market now label numbers that follow the time range (for
  example, "Net · 7 days"). Where space is tight, they use a short label
  like "7d". If you haven't picked a range, Ledger mode still shows 30 days
  and Goblinomics shows 7 days.
- Dialog text (Manual entry, TSM import, Data import) was invisible in the
  Stone and Terminal skins, and Classic dialogs such as the bug report were
  too see-through to read. Both are fixed.
- Every page fits the smallest window (840 x 498) at the largest text size, in
  all three skins. Stats sections scroll when their content does not fit, and
  their notes wrap instead of running off the page. List columns and their
  headers grow with the text size. At the normal text size every column shows;
  above it, optional columns (Return, Sells, Confidence, among others) drop out
  before an item name is squeezed, never the column a list is sorted by. Only
  the sorted column keeps room for its sort arrow. Chart axes and the narrow
  money cells of the Stats, Plan and Blackwater lists show one coin unit
  ("45s"); the Sniper's Confirm button and other prices keep their copper.
  The Plan's detail pane narrows with the window. Chart price tags measure
  themselves and no longer wrap onto the axis, and phase marker labels close
  together stack instead of overlapping. The Phases before/after list sits
  under the markers however many there are. The Ledger page's tools card, net
  worth panel and Market header wrap or shorten instead of overlapping.
- Fixed several clicks and keys: Shift-clicking an item into any focused
  text box now links it there instead of opening Market, Market prices
  refresh after an Auctionator scan, Market only takes Enter and Up/Down
  after you click in its list, and the Ledger tools card opens Bags on the
  Disenchant or Vendor items it counts. A mail-only reminder isn't a link.
  Editing a manual entry saves a changed name, and clicking items with
  Market off says so once. `/fal stats` opens Stats, and `/fal counts`
  prints the record counts. In Ledger mode, `/fal sniper` and `/fal plan`
  tell you to click the goblin.
- Ledger mode shows accounting only: Stats no longer lists Flips, Capital,
  Crafts, Blackwater and Phases. If one was open, Ledger mode shows Overview
  and Goblinomics brings back your selection.
- Switching Goblinomics on or off now keeps the page you are on (Ledger,
  Activity, Bags, Stats, Market, Settings). Leaving a Goblinomics-only page
  goes to the Ledger page. The title bar shows a "Goblinomics" pill while
  the mode is on, and the logo tooltip and `/fal pro` text describe what the
  mode does now.
- The item tooltip is shorter. Without Shift it shows four lines: the
  verdict, the sell chance, the market value and when you last sold. Hold
  Shift for the rest. The verdict line on the header now names only the
  way to sell; the line below it says what it beats and by how much, for
  example "AH beats disenchant 4g 40s by 12g 61s". The sell chance is the
  same number the verdict uses. Net per unit is part of Paid, the Destroy
  line is gone, and Flips shows only in Goblinomics. Each line's Always,
  Shift or Off is now followed as set, and "Hold Shift for more" shows when
  lines are hidden. The "Show the Ledger block" setting is gone: each
  line's own setting decides.
- Restoring a backup, or importing a string that replaces your records,
  now applies the restored skin, window size, text size and mode at once,
  without a /reload.
- Settings is reorganised into General, Look, Modules, Tooltips, Chat &
  alerts, Goblinomics, Characters & tags, Data & backups, Integrations and
  Key bindings. Every setting now has a control, including the price check
  channels, watch groups, phase markers, the restore buttons and the price
  history limits (shrinking one says what it will remove first). Goblinomics
  mode is a switch in General, a module's settings grey out when it is off in
  Modules, profiles sit in General, the mail helper in Chat & alerts, and
  hints elsewhere link straight to the setting they mention.
- Settings > Data & backups has two resets. Reset settings keeps what you
  made: watch groups, gold goal, raid targets, phase markers, ignored
  characters and Goblinomics mode. Reset everything I made clears those too
  and runs first-time setup again. Both keep your price history and archive
  limits, and each dialog lists what it clears and keeps. Your current
  settings are kept first, so a Restore button right after, or Restore
  settings from before the reset in Data & backups, brings them back without
  touching your records. The Erase all records prompt now says a safety copy
  is kept.
- Targets: craft stocks, raid prep and the Sniper stock cap are now one list of
  "keep N" targets. Crafts and Sniper show a "Targets (n)" button that opens a
  table with Item, Keep, Have, Short and Source, and a set picker. Raid prep is
  an editable, dated set that ends itself after its day. What is short goes on
  one Auctionator shopping list, "Ledger Targets" (a list you already have
  with that name is updated in place), and the old "AHLedger Crafts" list is
  deleted; a "Ledger Raid prep" list you made stays as it is.
  A craft's detail page has a Keep control, Plan crafts only what a target is
  short, the Sniper reads the targets, and `/fal keep` edits the same list.
  Existing craft stocks and the stock cap carry over, and so does raid prep if
  you used it (raid counts from every profile, the larger count winning).
  Backups and Export include the targets. The stock cap is now one setting for
  the whole account instead of one per profile, and neither reset in Data &
  backups changes the targets or the cap. `/fal phase watch` and `/fal phase
  target` are gone: the set picker's "Watch its items" pins a set's items to
  the watchlist, and the Keep controls or `/fal keep <item> <n>` set a target.
  Stats > Phases no longer has a raid prep list or its Create shopping list
  button.
- With Mastercraft not installed, cost lookups no longer search every global
  each time, which removes small hitches on list pages and tooltips.
- Login reuses unchanged backup data and skips migrations already applied. The
  upgrade safety copy stays for 7 days, then goes away at a login. The price
  recorder warns how much recording every item adds each day, and `/fal reset`
  tells you which data the safety copy cannot restore.
- Copy and cleanup: the Stats "Items per day" section is gone. Market chart indicators are off until you turn them on. The minimap tooltip says Net, not profit. Disenchant and Vendor say "Loading item info" while items load instead of "No deals". The AH panel's Sniper tab says what to do next, and the Ledger page's "No gold goal" line links to the setting. The README is up to date.
- No more half-second hitch when the Plan page or the Sniper opens: the
  Recommended deals are worked out a few milliseconds per frame in the
  background, and the last list stays on screen until the new one is ready.
- After you collect mail, a small summary shows what came in: sales, gold
  mail, COD paid, auctions won and items back, with the gold total. Click it
  for the full list, drag it anywhere (it remembers the spot), right-click to
  close. Settings > Alerts turns it off and resets its position.
- At the mailbox, a Mail helper panel beside the Send Mail tab fills a mail
  with the bag items your bag addon files under Auction or Disenchant
  (BetterBags, Baganator or Bagnon; with none, the Ledger's sell verdict
  picks) for the alt you set in Settings > Mail helper. It only fills To: and
  the attachments: you press Send. Drag the panel to move it; turn it off in
  Settings > Modules.
- Settings > Profiles keeps named sets of settings (mode, modules, skin, watch
  groups and more) and switches between them live; records and prices are
  shared, and so are the price history and archive limits. Also /fal profile.
- Setup: on first login, a new blank profile or after Reset everything I
  made..., the window asks for the mode, your AH alt and disenchanter,
  Mastercraft and the one-time Journalator and posting history imports. Each
  answer applies at once; "Use the usual for the rest" and Skip setup keep the
  defaults. Another profile's settings can be copied instead. /fal setup
  opens it again.
- The Ledger Mail panel and collection summary now match the Classic WoW
  mailbox, even when Ledger uses another skin. The summary is narrower.
- The mail collection summary is compact again: a slim box in the Classic
  tooltip style instead of a full window, without the stray bars above it.
  Ledger Mail button labels are centred.
- The Ledger Mail panel is half as wide. Its buttons show short labels such as
  "Send 3 Auction"; hover one for the alt and the items.
- Ledger Mail buttons are easier to read: "None for Auction" and "None to
  Disenchant" when there is nothing to send, and "Can't send to self" on the
  alt the route mails to. The panel is a little wider so the labels fit.
- The mail summary is now plain shadowed text with no box, like the game's
  loot messages. Click it to see the rows, click a row to open Activity,
  right-click to close.
- Button labels stay on one line: "Under the vendor price" on the Vendor
  page and "Set gold goal" on the Ledger page no longer wrap onto a second
  line at a bigger text size.
- Plan offers items a vendor pays more for than the AH asks, sizes a craft
  you have sold before to what you sell within the horizon (less what you
  hold and list), counts the deposit an unsold post loses, and leaves out
  actions that return under 10%. The summary says how much of your amount has
  no use, Return is the expected return, and Sells and Confidence hide when
  every chance is a guess.
- Sniper: the Scan button lives on the Auction House panel's Sniper tab
  only, where it shows its progress and Rescan once a scan is done. The
  window's Sniper page drops its own Scan button, which only said "Open the
  Auction House" while the AH was closed; it keeps the progress, messages,
  Show risky and the results. The Scan key works as before.
- Button labels keep their size under the mouse and when greyed out: they
  no longer grow, shrink or disappear on hover.
- Item peek: the drawer beside the window is no longer see-through on the
  Classic theme.
- Item peek: the drawer beside the window now has the window's own frame on
  every skin.
- Sniper: the scan banner above the results is gone. Its progress and
  messages now show on the toolbar's info line (hover the (?) for the full
  summary), Show risky sits in the toolbar beside Targets, and the "Deals you
  bought" line is slimmer, so the results get more room.
- The Ledger page counts all gold, not only the AH: quests, loot, vendors,
  repairs and mail add to Today, This week, the range tile, the profit curve
  (its bars split into AH and other gold) and Recent activity. A new Where
  gold came from panel shows in, out and net per source, the total and how
  much of the change in gold on hand nothing recorded. It replaces Since last
  login, the top winners and losers and the profession cooldowns (still in
  /fal cd); the profit waterfall line is gone too, Stats > Money keeps the
  breakdown. Both modes show the same page; Goblinomics adds the From your
  tools card. The gold goal (Settings and /fal goal) is removed.
- Market looks the same in Ledger and Goblinomics mode: Ledger mode gets the
  watch groups, the category and Owned / Sold before filters, sortable
  columns and Move to group. Each watch group shows its 24h price change next
  to its item count.
- Lists: drag a column header's right edge to size the column, and
  right-click a header to show or hide columns (the item column always
  shows); Reset columns in that menu puts the list back. Each list remembers
  its columns. Hiding the column a list is sorted by sorts it the default way
  again (Activity: newest first). Activity's columns and headers are all
  left-aligned.
- Stats: the Durations section has an icon in the section list instead of an
  empty square.
- The sell advice's deposit estimate for stacks now matches what the game
  charges: it rounds down and charges the 1c minimum once per auction, not
  per item. Stacks of cheap items cost less to post than it said (20 items
  with a 1c vendor price: 12c for 24 hours, not 20c), so some verdicts move
  from Vendor to AH.
- Kept items: right-click an item in a Bags list, or type /fal kept <item>,
  to keep it. The sell advice then never suggests selling it: the tooltip
  verdict says KEEP and the Bags lists leave it out of the sell ways and the
  total. /fal kept lists your kept items; /fal kept clear lets them all go.
- The command is now /fal (was /ahl). It clashed with the AHledger addon, so
  only one of the two worked.
- Sell protection: on the Auction House, Post is blocked while a post pays
  less than a vendor would after the AH cut and deposit, with the lowest
  price that beats the vendor shown above it. Alt-click to post anyway. Turn
  it off in Settings > Modules.
- The Undercut tab has a Cancel undercut button. It opens Auctionator's
  Cancelling tab, whose scan checks live prices.
- At login a chat line tells you about sales waiting in your mailbox and
  auctions that ended while you were away. Switch it off in Settings >
  Modules (While you were away). The mail summary says when pending gold
  arrives, when the game gives a delay.
- A bag's tooltip shows its slots, what it costs a slot and the cheapest bag
  a slot on the AH now (Settings > Tooltips > Bags, Shift by default).
- A short coin sound plays when a new Sniper listing or Recommended pick
  shows up while the Auction House is open. Settings > Chat & alerts > Deals
  turns it off.
- New Crates tool in Goblinomics: every Waylaid Crate with its cheapest fill
  and gold per Merchant's Favor, and every Craftsman's Writ with the cheaper
  of buying or crafting it and gold per reputation point. Crate and writ
  tooltips show the same line.
- Recipe tooltips now say where to learn the recipe, which of your characters
  know it or can learn it, and (with Shift) the profit per craft and after
  how many crafts it pays for itself. Crafts has a Can learn list of the
  recipes your characters have the skill for. Opening a vendor that sells
  recipes updates the data, which starts from original Classic. Turn it off
  in Settings > Modules > Recipe sources.
- Help page behind the ? next to the cog (also /fal help): short answers on
  getting started, prices, the mailbox, sell chance, Sniper buying, backups
  and bug reports. After an update one chat line says so, and /fal new shows
  what changed. Settings has a search box: type a few words and click a hit
  to jump to that setting.
- Sell speed: after each Auctionator scan at the AH, items you trade, watch
  or craft get a speed rating (Fast, Steady, Slow or Rare), shown as inferred
  with its confidence in the tooltip and on Market. It also feeds the sell
  chance. The addon never scans itself. Turn it off in Settings > Modules.
- Settings > Goblinomics has a minimum profit per deal (typed, like 50s or
  2g): Sniper listings (the whole stack), crafts, Disenchant, under-vendor
  and Blackwater deals that make less are hidden and stay out of Plan.
- The Ledger block on item tooltips now sits at the bottom, after the lines
  other addons add, with a blank line above it.
- Lists: the column menu (right-click a header) has a grip at the right of
  each column; drag it to move the column. Each list remembers its order, and
  Reset columns puts it back.
- EllesmereUI support: with EllesmereUI loaded, the addon's text uses your
  EllesmereUI font (Settings > Look > Font switches back to the game font),
  and a new EllesmereUI skin follows your EllesmereUI accent colour live.
- Soulbound gear and quest items in your bags get a sell verdict. Soulbound
  gear: Vendor or Disenchant, never the AH, and Disenchant only when the
  character you are on has Disenchant and enough Enchanting skill. Worn gear
  gets none. Quest items: KEEP while a quest in your log asks for the item or
  hands it out, or when it begins a quest. Vendor or DESTROY only when every
  quest in your log asks just for items and none of them is this one; any
  other quest (kill, deliver, speak with) could still need it, so it gets no
  verdict. The Bags list shows the ones a vendor or disenchanting pays for.
- Sniper: keybinds for Snipe Scan and Buy next; every buy takes two presses
  (the first searches the auction again and arms it only if it is still
  listed and under your price). The mouse wheel over the results buys (up) or
  skips (down); switch it off in Settings. Items whose Auctionator price is
  older than Max Auctionator price age are not searched, and the buy list
  ranks deals by profit after the cut times the chance to sell within 48
  hours, within your budget.
- Stats > Buyers lists your top buyers and sellers with count, units, gold
  and share. Stats > Durations shows sold, expired, cancelled and lost units
  and the sell-through of 2, 8 and 24 hour postings, overall and per item.
- Stats > Crafts shows, per item you crafted, units made, sold and still
  held, the profit at the reagent cost and the profit per craft hour.
- Auction House panel: the tabs now run Recent, Bags, Undercut. The Vendor
  and Disenchant tabs show each item once, and a Crafts row lists its
  materials. The Bags total moved into the tab header.
- Auction House panel: the Undercut tab's icon is a down arrow.
- The Market chart and Stats > Phases now show the Darkmoon Faire weeks and
  the raid unlock on their own, next to your markers.
- Stats > Phases lists at most 7 markers around the one you compare, with a
  count of the rest, so a long list no longer covers the before and after
  table.
- The addon list describes Ledger as an Auctionator plugin that records your
  auction house activity and turns it into possible next steps.
- The Disenchant and Vendor deal lists no longer freeze the game after each
  Auctionator scan: they look through prices in the background, at most once
  a minute, and they and the Plan say so while the first look runs.
- Browsing the Auction House no longer stutters while the ledger records
  prices, and deal lists stop rebuilding after a browse that changed no price.
- The saved file is smaller: a safety copy left by an upgrade from an older
  version is now cleared after its week. A cancel fee, and loot moved into or
  restored from the archive, now show in the open window at once.
- Exporting a list of more than about 8000 rows to CSV (Activity, Stats
  items, other gold) no longer fails.
- Two sales of the same item at different prices, collected minutes apart
  (for example by a mail opener), are both recorded, wherever the clock falls
  in the hour; before, one could be lost when the two mails straddled a
  half-hour mark.
- Fixed a freeze of about half a second on every recorded sale, post or mail
  (several seconds when opening a full mailbox, and on opening the Auction
  House). The ledger window no longer refreshes while it is closed, and the
  Sniper's recommended deals are worked out at most once a minute instead of
  after every recorded event.
- Forever Auctionator Ledger is now under the MIT licence, so anyone can
  reuse and build on it.
- In the Terminal skin, the goblin's ring lights up in the skin's cyan
  accent (the colour under the selected tab) while Goblinomics is on,
  instead of green.

### For contributors

- Playground: `python3 playground/fetch_art.py` downloads the real item icons
  and tiled backgrounds into the git-ignored `playground/art/`; anything not
  downloaded keeps its drawn stand-in.
- Pull requests go to next; main holds releases only. CI runs every offline
  test, a Lua 5.1 syntax check and the changelog fragments on each pull
  request. CONTRIBUTING.md, SECURITY.md, docs/RELEASING.md, issue forms and a
  pull request template describe the process.
- Opt-in real data for the playground and a headless run:
  scripts/fetch-saves.sh copies your SavedVariables from the test PC into a
  folder outside the repo, ?data=real in the playground and
  scripts/real_smoke.lua then use them instead of the generated data. The
  default data, ui_smoke and CI are unchanged.
- Playground: `scripts/link-addons.sh` links your installed Auctionator and
  `?addons=Auctionator` (or Real Auctionator in the side panel) runs it next
  to the ledger, so the AH panel's searches, shopping lists and Selling tab
  hint can be tried against it; `lua5.1 scripts/addons_smoke.lua` checks the
  same headless.
- The UI smoke test and `scripts/real_smoke.lua` flag text over text, text over
  a control, truncated text and text covered by another frame, at the default
  and minimum window size, normal and largest text size, and all three skins,
  on both modes' pages, Activity Other, the AH panel, item peek, craft detail
  and a mode round trip. The layout allowlist `tests/layout_known.lua` is empty:
  any finding fails the UI smoke test, and so does `scripts/real_smoke.lua` on
  real saves. `--report-layout` (or `REAL_SMOKE_REPORT_LAYOUT=1`) reports them
  without failing. The real-saves report lists the sizes and the skin, text
  size and window size cells, never drawn text. Item names that carry a Market
  gear suffix and characters shown without a realm count as names with a
  tooltip. The headless text width comes from a glyph table measured in the
  browser playground's font (`playground/wow/render.lua`), scaled by 1.08 to
  cover Friz Quadrata, the font the game draws with. The taint test now fails
  without a luac (5.1, 5.4 or 5.5) instead of passing on nothing.
- Auctionator's globals, internals and saved variables are touched only in
  Source/Integration, each behind a guarded wrapper with a fallback.
  tests/integration_rule.lua scans Source/ for the rule; PRODUCT.md states it.
- AHLedgerProbe: /ahlprobe scan records what Auctionator's browse and
  replicate scans leave readable to another addon (scan events, row fields,
  time-left bands, read cost), listening only.
- The README is rewritten for the public release: install steps, the two
  modes, credits. The full feature list moved to docs/features.md.
- docs/curseforge/ holds the CurseForge listing: description, avatar, feature
  icons, settings and the upload steps. tools/readme/brand.ts also draws the
  avatar.
- tools/readme/gallery.sh renders the CurseForge gallery
  (docs/curseforge/gallery/) from the playground's demo data, in headless
  Chromium with sRGB forced.
- Agents get a second skill, skills/fal-triage, for checking a bug report
  against the code before anyone agrees it is a bug, and drafting the reply.
  The bug report form now names /fal bug (was /ahl bug).
- AHLedgerProbe: `/ahlprobe calendar` logs the game calendar's events
  (Darkmoon Faire, raid resets), the weekly reset, raid lockouts and Darkmoon
  tickets; docs/research-events.md and docs/plan-events.md hold the research
  and plan for raid and Faire support in Plan (FAL-245).
- Addon authors get an agent skill, skills/fal-api, for reading the Ledger
  from their own addon through AHLedger.API.v1. docs/api.md now lists the 1d
  period and the crafted cost basis.
- The fal-api skill installs as a Claude Code or Codex plugin, or with npx
  skills, so it works in your own addon's repository without a clone of the
  Ledger (CONTRIBUTING.md, Installing fal-api).
- scripts/deploy-pc.sh and scripts/fetch-saves.sh read the test PC's ssh host
  and game folder from FAL_PC_HOST and FAL_PC_WOW, in the environment or
  .fal_local/pc.env in the main checkout (git-ignored, shared by its
  worktrees); snapshots go to .fal_local/saves unless FAL_SAVES_DEST says
  otherwise.
- The PR base check runs on the pull_request event: GitHub blocks
  pull_request_target on public repositories, so it failed to start on every
  pull request.
