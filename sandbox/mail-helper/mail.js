// Mailbox helper mockups (AHL-187). Item names, character names and amounts are illustrative. Amounts are copper.
// URL: mail.html?v=a|b|c|routes&bags=baganator|betterbags|bagnon|none
(() => {
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const P = new URLSearchParams(location.search);
  const st = { v: P.get('v') || 'c', bags: P.get('bags') || 'baganator', to: '', att: [], popup: null, sending: null,
    gone: new Set(), off: new Set(), tip: null, toast: '', menu: null, fallback: true, badges: true, rule: 'All', alt: { ah: 'Goldbank', de: 'Dustmancer' } };

  const POSTAGE = 30; // copper per attached item (Classic)
  const MAX_ATT = 12; // attachments per mail
  const ME = 'Mainchar';
  const ROUTES = [
    { key: 'ah', match: 'Auction', cls: 'k-ah', verdict: 'Post on the AH', short: 'AH' },
    { key: 'de', match: 'Disenchant', cls: 'k-de', verdict: 'Disenchant', short: 'Disenchant' },
  ];
  const ALTS = [['Goldbank', 'bank alt'], ['Dustmancer', 'enchanter'], ['Herbalt', 'herbalist']];

  // key, name, quality, count, icon hue, category in the bag addon, our sell verdict (ah | de | vendor | null), soulbound/quest
  const ITEMS = [
    ['rune', 'Runecloth', 1, 20, 292, 'Auction', 'ah'], ['rune2', 'Runecloth', 1, 20, 292, 'Auction', 'ah'],
    ['mage', 'Mageweave Cloth', 1, 20, 300, 'Auction', 'ah'], ['thor', 'Thorium Bar', 1, 12, 198, 'Auction', 'ah'],
    ['mong', 'Elixir of the Mongoose', 2, 1, 205, 'Auction', 'ah'], ['ruby', 'Star Ruby', 2, 2, 0, 'Auction', 'ah'],
    ['sword', 'Moonsteel Broadsword', 3, 1, 210, 'Auction', 'ah'], ['pattern', 'Pattern: Runecloth Bag', 3, 1, 50, 'Auction', 'ah'],
    ['kings', 'Kingsblood', 1, 9, 118, 'Auction', 'ah'], ['rugged', 'Rugged Leather', 1, 12, 24, 'Auction', 'ah'],
    ['fire', 'Heart of Fire', 1, 2, 14, 'Auction', 'ah'], ['ess', 'Greater Eternal Essence', 2, 2, 230, 'Auction', 'ah'],
    ['arc', 'Arcanite Bar', 2, 2, 280, 'Auction', 'ah'], ['ore', 'Mithril Ore', 1, 8, 190, 'Auction', 'ah'],
    ['shoulder', 'Ornate Mithril Shoulder', 3, 1, 45, 'Disenchant', 'de'], ['gaunt', 'Heavy Mithril Gauntlet', 2, 1, 40, 'Disenchant', 'ah'],
    ['bracer', 'Mithril Scale Bracers', 2, 1, 190, 'Disenchant', 'de'], ['rapier', 'Dazzling Mithril Rapier', 3, 1, 215, 'Disenchant', 'de'],
    ['mhp', 'Major Healing Potion', 1, 5, 350, 'Consumables', null], ['dew', 'Morning Glory Dew', 1, 20, 200, 'Consumables', null],
    ['tunic', 'Defender Tunic', 1, 1, 170, 'Junk', 'vendor'], ['bow', "Cadet's Bow", 1, 1, 32, 'Junk', 'vendor'],
    ['hearth', 'Hearthstone', 1, 1, 210, 'Equipment', null, true], ['band', 'Band of the Ogre King', 3, 1, 60, 'Equipment', null, true],
    ['letter', 'Sealed Letter', 1, 1, 40, 'Quest', null, true],
  ].map(([key, name, q, n, hue, cat, verdict, bound]) => ({ key, name, q, n, hue, cat, verdict, bound: !!bound }));
  const BY = Object.fromEntries(ITEMS.map((it) => [it.key, it]));
  const BAG_ORDER = ['hearth', 'rune', 'mhp', 'shoulder', 'mage', 'dew', 'thor', 'band', 'mong', 'tunic', 'ruby', 'letter', 'sword', 'gaunt', 'pattern',
    'kings', 'bow', 'rugged', 'rune2', 'fire', 'bracer', 'ess', 'arc', 'rapier', 'ore'];
  const CAT_ORDER = ['Auction', 'Disenchant', 'Consumables', 'Equipment', 'Junk', 'Quest'];

  // where the categories come from. view: how the bag draws (cats = sections per category, rules = Bagnon's rule tabs over
  // one grid, grid = Blizzard bags). cats = false: nothing to read, so the sell verdict decides. badge: we can mark its buttons.
  const SOURCES = {
    baganator: { label: 'Baganator', title: `${ME}'s Bags`, view: 'cats', cats: true, kind: 'category', badge: true, what: 'Baganator categories' },
    betterbags: { label: 'BetterBags', title: 'Backpack', view: 'cats', cats: true, kind: 'category', badge: true, what: 'BetterBags categories' },
    bagnon: { label: 'Bagnon', title: `${ME}'s Inventory`, view: 'rules', cats: true, kind: 'rule', badge: false, what: 'Bagnon rules' },
    none: { label: 'Blizzard bags', title: 'Backpack', view: 'grid', cats: false, kind: '', badge: true, what: 'the sell verdict (no bag addon)' },
  };
  const src = () => SOURCES[st.bags];

  const coins = (c) => {
    const g = Math.floor(c / 10000), s = Math.floor((c % 10000) / 100), cu = c % 100;
    return [g && `${g}g`, s && `${s}s`, (cu || (!g && !s)) && `${cu}c`].filter(Boolean).join(' ');
  };
  const icon = (it, cls = 'ic') => `<span class="${cls}" style="background:linear-gradient(135deg,hsl(${it.hue} 45% 42%),hsl(${it.hue} 50% 16%))"></span>`;
  const iname = (it, n = true) => `<span class="q${it.q}">${esc(it.name)}</span>${n && it.n > 1 ? ` <span class="k-grey">x${it.n}</span>` : ''}`;

  // ---- matching -------------------------------------------------------------------------------------------
  function routeOf(it) {
    if (it.bound) return null;
    if (src().cats) return ROUTES.find((r) => it.cat.toLowerCase().includes(r.match.toLowerCase())) || null;
    return st.fallback ? ROUTES.find((r) => r.key === it.verdict) || null : null;
  }
  const altOf = (r) => st.alt[r.key];
  const pending = (r) => ITEMS.filter((it) => !st.gone.has(it.key) && routeOf(it) === r && altOf(r) !== ME);
  const chosen = (r) => pending(r).filter((it) => !st.off.has(it.key));
  const mailsFor = (n) => Math.ceil(n / MAX_ATT);
  const routeName = (r) => src().cats ? `<span class="${r.cls}">${r.match}</span>` : `<span class="${r.cls}">${r.verdict}</span>`;

  // ---- sending (simulated: 12 attachments per mail, one mail every 0.7 s) ------------------------------------
  function send(r, items) {
    if (st.sending || !items.length) return;
    const chunks = [];
    for (let i = 0; i < items.length; i += MAX_ATT) chunks.push(items.slice(i, i + MAX_ATT));
    st.sending = { r, done: 0, n: chunks.length }; st.popup = null;
    const step = () => {
      const c = chunks[st.sending.done];
      st.to = altOf(r); st.att = c.map((it) => it.key); draw();
      setTimeout(() => {
        c.forEach((it) => st.gone.add(it.key));
        st.sending.done++; st.att = [];
        if (st.sending.done < st.sending.n) { draw(); setTimeout(step, 250); return; }
        st.toast = `Sent ${items.length} item${items.length > 1 ? 's' : ''} to ${altOf(r)} in ${chunks.length} mail${chunks.length > 1 ? 's' : ''}`;
        st.sending = null; st.to = ''; draw();
        setTimeout(() => { st.toast = ''; draw(); }, 2600);
      }, 700);
    };
    step();
  }
  function flash(msg) { st.toast = msg; draw(); setTimeout(() => { if (st.toast === msg) { st.toast = ''; draw(); } }, 2600); }

  // ---- Send Mail frame --------------------------------------------------------------------------------------
  function mailFrame() {
    const slots = Array.from({ length: MAX_ATT }, (_, i) => {
      const it = BY[st.att[i]];
      return `<div class="slot">${it ? icon(it) + (it.n > 1 ? `<span class="ct">${it.n}</span>` : '') : ''}</div>`;
    }).join('');
    const strip = st.v === 'c' ? `<div class="mstrip"><span class="lg">Ledger</span>${ROUTES.map((r) => `${routeName(r)} &rarr; ${esc(altOf(r))}`).join(' <span class="k-grey">&middot;</span> ')}<a class="gear" href="?v=routes&bags=${st.bags}" title="Mail routes">&#9881;</a></div>` : '';
    const sending = st.sending ? `<span class="k-gold">Sending mail ${st.sending.done + 1} of ${st.sending.n}&hellip;</span>` : `<span class="post">Postage: ${coins(POSTAGE * Math.max(1, st.att.length))}</span>`;
    return `<div class="frame mail"><div class="portrait"></div><div class="f-title">Send Mail</div><div class="xbtn">x</div>
      <div class="mbody">${strip}
        <div class="field"><label>To:</label><div class="in ${st.to ? 'set' : 'ph'}">${st.to ? esc(st.to) : 'Name'}</div></div>
        <div class="field"><label>Subject:</label><div class="in ${st.att.length ? '' : 'ph'}">${st.att.length ? esc(BY[st.att[0]].name) + (st.att.length > 1 ? ` (+${st.att.length - 1})` : '') : ''}</div></div>
        <div class="paper"><span class="ph">${st.att.length ? '' : 'Right-click a bag item to attach it.'}</span></div>
        <div class="slots">${slots}</div>
        <div class="mfoot">${sending}<span><button class="btn" data-act="mailsend" ${st.att.length && st.to && !st.sending ? '' : 'disabled'}>Send</button> <button class="btn" data-act="clear">Cancel</button></span></div>
      </div>
      <div class="mtabs"><div class="btab">Inbox</div><div class="btab on">Send Mail</div></div>
      ${st.v === 'b' ? sendBar() : ''}</div>`;
  }

  // B: a bar hanging under the Send Mail frame, one line per route
  function sendBar() {
    return `<div class="bbar">${ROUTES.map((r) => {
      const list = pending(r);
      const busy = st.sending && st.sending.r === r;
      return `<div class="brt"><span class="nm"><span data-tip="route:${r.key}">${routeName(r)} ${list.length}</span> &rarr; ${esc(altOf(r))}${list.length ? ` <span class="k-grey">&middot; ${mailsFor(list.length)} mail${mailsFor(list.length) > 1 ? 's' : ''}</span>` : ''}</span>
        <button class="btn sm" data-send="${r.key}" ${list.length && !st.sending ? '' : 'disabled'}>${busy ? `${st.sending.done + 1}/${st.sending.n}` : 'Send'}</button></div>`;
    }).join('')}</div>`;
  }

  // A: the helper panel beside the Send Mail frame
  function helper() {
    let total = 0;
    const groups = ROUTES.map((r) => {
      const list = pending(r), pick = chosen(r);
      total += pick.length;
      const busy = st.sending && st.sending.r === r;
      const head = `<div class="rhead"><span class="t">${routeName(r)} &rarr; <span class="k-gold">${esc(altOf(r))}</span><br><small>${pick.length} of ${list.length} item${list.length === 1 ? '' : 's'}${pick.length ? ` &middot; ${mailsFor(pick.length)} mail${mailsFor(pick.length) > 1 ? 's' : ''}` : ''}</small></span>
        <button class="btn sm" data-send="${r.key}" ${pick.length && !st.sending ? '' : 'disabled'}>Send</button></div>`;
      const prog = busy ? `<div class="prog"><i style="width:${Math.round(100 * st.sending.done / st.sending.n)}%"></i></div>` : '';
      const rows = list.length ? list.map((it) => `<div class="irow ${st.off.has(it.key) ? 'off' : ''}" data-toggle="${it.key}"><span class="ck">${st.off.has(it.key) ? '' : '&#10003;'}</span>${icon(it)}<span class="nm">${iname(it)}</span></div>`).join('')
        : `<div class="note">Nothing in your bags for ${esc(altOf(r))}.</div>`;
      return head + prog + `<div class="rlist">${rows}</div>`;
    }).join('');
    return `<div class="frame helper"><div class="f-title">Ledger &middot; Mail</div><div class="xbtn">x</div>
      <div class="inset"><div class="src">From ${esc(src().what)} <a class="k-gold" href="?v=routes&bags=${st.bags}">Routes</a></div>
        <div style="overflow:auto;flex:1">${groups}</div></div>
      <div class="hfoot"><span class="post">${total} items &middot; postage ${coins(total * POSTAGE)}</span><button class="btn" data-act="sendall" ${total && !st.sending ? '' : 'disabled'}>Send all</button></div></div>`;
  }

  // D: a small side panel beside the Send Mail frame: one line per route, "Send 14 Auction items to Goldbank". A click only
  // fills the mail (To: and up to 12 attachments); the player presses Send, then clicks the line again for the rest.
  function attachedFor(r) { return st.to === altOf(r) ? st.att.filter((k) => routeOf(BY[k]) === r).length : 0; }
  function fill(r) {
    if (st.att.length && st.to !== altOf(r)) st.att = []; // another alt's mail: its attachments go back to the bags
    st.to = altOf(r);
    const add = pending(r).filter((it) => !st.att.includes(it.key)).slice(0, MAX_ATT - st.att.length);
    st.att.push(...add.map((it) => it.key));
    draw();
  }
  function sidePanel() {
    const lines = ROUTES.map((r) => {
      const n = pending(r).length, what = src().cats ? r.match : r.short, a = attachedFor(r);
      const word = `<span class="${r.cls}">${what}</span>`;
      let label, can = n > 0;
      if (a) {
        label = `${a} of ${n} ${word} items attached &middot; <span class="k-gold">press Send</span>`;
        can = a < n && st.att.length < MAX_ATT;
      } else label = n ? `Send ${n} ${word} item${n > 1 ? 's' : ''} to ${esc(altOf(r))}` : `No ${word} items for ${esc(altOf(r))}`;
      return `<button class="sline ${a ? 'filled' : ''}" data-send="${r.key}" data-tip="route:${r.key}" ${can ? '' : 'disabled'}>${label}</button>`;
    }).join('');
    return `<div class="frame side"><div class="f-title">Ledger &middot; Mail</div><a class="gear" href="?v=routes&bags=${st.bags}" title="Mail routes">&#9881;</a><div class="xbtn">x</div>
      <div class="sinset">${lines}</div></div>`;
  }

  // ---- bag addon frame ----------------------------------------------------------------------------------------
  function bslot(it) {
    if (!it) return '<div class="bslot empty"></div>';
    const r = routeOf(it);
    const cls = ['bslot', it.q > 1 ? `q${it.q}` : '', st.gone.has(it.key) ? 'gone' : '', st.att.includes(it.key) ? 'attached' : ''].join(' ');
    const badge = r && st.badges && src().badge && altOf(r) !== ME ? `<span class="badge ${r.key}"></span>` : '';
    return `<div class="${cls}" data-item="${it.key}" data-tip="item:${it.key}">${icon(it)}${badge}${it.n > 1 ? `<span class="ct">${it.n}</span>` : ''}</div>`;
  }
  function bagFrame() {
    const S = src();
    let body;
    if (S.view === 'cats') {
      body = CAT_ORDER.map((cat) => {
        const list = ITEMS.filter((it) => it.cat === cat && !st.gone.has(it.key));
        if (!list.length) return '';
        return `<div class="sec"><div class="cat"><span>${cat}</span><span class="src">${list.length}</span></div><div class="grid">${list.map(bslot).join('')}</div></div>`;
      }).join('');
    } else {
      // a Bagnon rule tab shows only the slots it matches; All (and Blizzard bags) show every slot in bag order
      const cells = BAG_ORDER.filter((k) => !st.gone.has(k) && (st.rule === 'All' || BY[k].cat === st.rule)).map((k) => BY[k]);
      if (st.rule === 'All') while (cells.length < 35) cells.push(null);
      body = `<div class="grid">${cells.map(bslot).join('')}</div>`;
      if (S.view === 'rules') {
        body = `<div class="rules">${['All', ...CAT_ORDER].map((r) => `<div class="rule ${st.rule === r ? 'on' : ''}" data-rule="${r}" title="${r}">${r === 'All' ? '&#9776;' : r.slice(0, 2)}</div>`).join('')}</div>${body}`;
      }
    }
    const used = ITEMS.filter((it) => !st.gone.has(it.key)).length;
    return `<div class="frame bags ${st.bags}"><div class="f-title">${esc(S.title)}</div><div class="xbtn">x</div>
      <div class="bin"><div class="search">Search</div>${body}<div class="bfoot"><span>${used}/64</span><span class="k-gold">214g 37s 10c</span></div></div></div>`;
  }

  // ---- C: the offer on click --------------------------------------------------------------------------------------
  function popup() {
    const p = st.popup;
    if (!p) return '';
    const r = p.r, list = pending(r), others = list.length - 1;
    return `<div class="popup"><p>${iname(BY[p.item])} is in ${routeName(r)}.</p>
      <p>Mail ${others > 0 ? `all ${list.length} ${src().cats ? r.match : r.verdict} items` : 'it'} to <span class="k-gold">${esc(altOf(r))}</span>?</p>
      <p class="sub">${mailsFor(list.length)} mail${mailsFor(list.length) > 1 ? 's' : ''} &middot; postage ${coins(list.length * POSTAGE)}</p>
      <div class="items">${list.map((it) => icon(it)).join('')}</div>
      <div class="acts"><button class="btn" data-act="popall">Send ${others > 0 ? `all ${list.length}` : 'it'}</button>${others > 0 ? '<button class="btn" data-act="popone">Just this one</button>' : ''}<button class="btn" data-act="popno">Cancel</button></div></div>`;
  }

  // ---- routes settings ----------------------------------------------------------------------------------------------
  function routesPage() {
    const S = src();
    const rows = ROUTES.map((r) => `<tr><td>${S.cats ? `<span class="tx">${r.match}</span>` : `<span class="${r.cls}">${r.verdict}</span> <span class="k-grey">(verdict)</span>`}</td>
      <td><span class="dd" data-menu="${r.key}">${esc(altOf(r))}</span></td><td>${pending(r).length} items</td></tr>`).join('');
    const menu = st.menu ? `<div class="menu" style="left:${st.menu.x}px;top:${st.menu.y}px"><div class="mh">Same realm and faction</div>${ALTS.map(([n, w]) => `<div data-pick="${n}">${n} <span class="k-grey">${w}</span></div>`).join('')}<div class="mh">Otherrealm-Alt (other realm)</div></div>` : '';
    const found = S.cats ? `<span>${S.label}</span><span><span class="k-pos">found</span> &mdash; ${S.kind}s matched: ${ROUTES.map((r) => r.match).join(', ')} (of ${CAT_ORDER.length})</span>`
      : `<span>${S.label}</span><span><span class="k-orange">no categories to read</span> &mdash; ${st.fallback ? 'using the sell verdict' : 'nothing is offered'}</span>`;
    return `<div class="frame settings"><div class="f-title">Settings &middot; Mail helper</div><div class="xbtn">x</div><div class="sin">
      <h3>Mail routes</h3>
      <p>At the mailbox, bag items in a matching ${S.cats ? `bag ${S.kind} (the name contains the word, any case)` : 'sell verdict'} are offered for sending to the alt. Nothing is sent without a click; soulbound and quest items are never offered.</p>
      <table class="rt"><tr><th>${S.cats ? `Bag ${S.kind}` : 'Sell verdict'}</th><th>Send to</th><th>In bags now</th></tr>${rows}
        <tr><td colspan="3"><span class="k-gold" style="cursor:pointer">+ Add route</span></td></tr></table>
      <h3>Where categories come from</h3>
      <div class="det">${found}</div>
      <label class="chk" data-act="fallback"><i>${st.fallback ? '&#10003;' : ''}</i>No bag categories: use the sell verdict (Post on the AH, Disenchant)</label>
      <label class="chk" data-act="badges"><i>${st.badges ? '&#10003;' : ''}</i>Mark matched items in the bags (envelope in the corner)</label>
    </div></div>${menu}`;
  }

  // ---- tooltips -------------------------------------------------------------------------------------------------------
  function tipHtml(k) {
    const [kind, id] = k.split(':');
    if (kind === 'route') {
      const r = ROUTES.find((x) => x.key === id);
      return pending(r).map((it) => `<div>${iname(it)}</div>`).join('') || '<div class="k-grey">Nothing to send</div>';
    }
    const it = BY[id], r = routeOf(it), S = src();
    const lines = [`<div>${iname(it, false)}</div>`];
    if (it.bound) lines.push('<div>Soulbound</div>');
    if (S.cats) lines.push(`<div class="k-grey">${S.label} ${S.kind}: ${it.cat}</div>`);
    if (it.verdict) lines.push(`<div class="k-grey">Sell verdict: ${{ ah: 'AH', de: 'Disenchant', vendor: 'Vendor' }[it.verdict]}</div>`);
    if (r && altOf(r) !== ME) lines.push(`<div style="color:var(--blue)">Ledger: mail to ${esc(altOf(r))}${st.v === 'c' ? ' (click)' : ''}</div>`);
    else if (it.bound) lines.push('<div class="k-grey">Never mailed</div>');
    return lines.join('');
  }

  // ---- page ------------------------------------------------------------------------------------------------------------
  const CAP = {
    a: ['A · Helper panel beside Send Mail', 'A panel docks to the right of the Send Mail frame, like the AH panel: one group per route (Auction &rarr; Goldbank, Disenchant &rarr; Dustmancer) with every matched bag item, a tick to leave one out, a Send per route and Send all. Sends 12 attachments per mail, as many mails as needed. <b>For:</b> you see exactly what leaves before you click; per-item opt-out. <b>Against:</b> a second frame at the mailbox; bag clicks still only attach (Blizzard default).'],
    b: ['B · Send bar under Send Mail', 'One bar hangs under the Send Mail frame with a line per route: category, count, alt, Send. Hover the count for the item list. <b>For:</b> smallest footprint, two clicks for everything. <b>Against:</b> no per-item opt-out (move the item out of the category in your bag addon instead); the list is only in a tooltip.'],
    c: ['C · Offer on click', 'Click (right-click in game) an item your bag addon has in Auction or Disenchant: a popup offers to mail every item of that category to its alt, or just this one (fills To: and attaches it, the Blizzard way). A line on the Send Mail frame shows the routes. <b>For:</b> no new frame, works from the bag you already use. <b>Against:</b> the offer only appears after a click; a popup each time you start a new route.'],
    d: ['D · Side panel, two lines (chosen)', 'A small panel docked to the right of the Send Mail frame with one line per route: "Send 14 Auction items to Goldbank", then "Send 4 Disenchant items to Dustmancer". A click fills the mail: To: gets the alt and up to 12 matching items are attached. The addon never sends; you press Send, and the line now reads "Send 2 Auction items to Goldbank": click it again for the rest. Clicking the other line while a mail is filled swaps it to that alt. Hover a line for the item list; the cog opens the routes. With no bag addon the sell verdict decides.'],
    routes: ['Routes settings', 'Settings > Mail helper (or the cog on the mail frame): which bag category (Bagnon: rule) goes to which alt, the alt list (same realm and faction only, from characters the ledger has seen), which bag addon was found, the fallback to the sell verdict when there is no bag addon, and the bag badge. Click a Send to box for the alt list; switch Bags to None to see the fallback.'],
  };
  function seg(name, key, opts) {
    return `<div class="seg"><b>${name}</b>${opts.map(([v, l]) => `<button data-set="${key}" data-val="${v}" class="${st[key] === v ? 'on' : ''}">${l}</button>`).join('')}</div>`;
  }
  function draw() {
    history.replaceState(null, '', '?' + new URLSearchParams({ v: st.v, bags: st.bags }));
    document.getElementById('chrome').innerHTML = `<a class="back" href="./">&larr; Mailbox helper</a><h1>${CAP[st.v][0]}</h1>
      ${seg('Variant', 'v', [['a', 'A'], ['b', 'B'], ['c', 'C'], ['d', 'D'], ['routes', 'Routes']])}
      ${seg('Bags', 'bags', [['baganator', 'Baganator'], ['betterbags', 'BetterBags'], ['bagnon', 'Bagnon'], ['none', 'None']])}
      <button class="reset" data-act="reset">Refill bags</button>`;
    const sc = document.getElementById('scene');
    sc.innerHTML = st.v === 'routes' ? routesPage() + bagFrame()
      : mailFrame() + (st.v === 'a' ? helper() : st.v === 'd' ? sidePanel() : '') + bagFrame() + popup() + (st.toast ? `<div class="toast">${esc(st.toast)}</div>` : '');
    if (st.tip) {
      const el = sc.querySelector(`[data-tip="${st.tip}"]`);
      if (el) {
        const a = el.getBoundingClientRect(), b = sc.getBoundingClientRect(), z = parseFloat(getComputedStyle(sc).zoom) || 1;
        sc.insertAdjacentHTML('beforeend', `<div class="tip" style="left:${(a.right - b.left) / z + 6}px;top:${(a.top - b.top) / z}px">${tipHtml(st.tip)}</div>`);
      }
    }
    document.getElementById('cap').innerHTML = `<p>${CAP[st.v][1]}</p><p>Bags switch: Baganator and BetterBags have categories, Bagnon has rules (the tabs down its left edge); the helper reads whichever is there (here the user made <b>Auction</b> and <b>Disenchant</b>). Bagnon gets no envelope badge (its buttons can't be marked reliably), only the tooltip line. With no bag addon the ledger's own sell verdict decides (note Heavy Mithril Gauntlet: Disenchant category, AH verdict). Hover bag items for their ${src().kind || 'verdict'} and route. Items and names are illustrative; drawn at 1.3x.</p>`;
  }

  function clickItem(it) {
    if (st.sending || st.gone.has(it.key) || st.att.includes(it.key)) return;
    if (it.bound) return flash(`${it.name} is soulbound`);
    const r = routeOf(it);
    if (st.v === 'c' && r && altOf(r) !== ME) {
      if (st.att.length && st.to && st.to !== altOf(r)) return flash(`This mail goes to ${st.to}; send it first`);
      if (!st.att.length) { st.popup = { r, item: it.key }; return draw(); }
      st.to = altOf(r);
    }
    if (st.att.length >= MAX_ATT) return flash('All 12 attachment slots are full');
    st.att.push(it.key); draw();
  }
  document.addEventListener('click', (e) => {
    const t = e.target;
    const rule = t.closest('[data-rule]');
    if (rule) { st.rule = rule.dataset.rule; return draw(); }
    const set = t.closest('[data-set]');
    if (set) { st[set.dataset.set] = set.dataset.val; st.popup = null; st.menu = null; st.tip = null; return draw(); }
    const pick = t.closest('[data-pick]');
    if (pick && st.menu) { st.alt[st.menu.key] = pick.dataset.pick; st.menu = null; return draw(); }
    const menu = t.closest('[data-menu]');
    if (menu) {
      const sc = document.getElementById('scene'), a = menu.getBoundingClientRect(), b = sc.getBoundingClientRect(), z = parseFloat(getComputedStyle(sc).zoom) || 1;
      st.menu = { key: menu.dataset.menu, x: (a.left - b.left) / z, y: (a.bottom - b.top) / z + 2 }; return draw();
    }
    if (st.menu) { st.menu = null; draw(); }
    const item = t.closest('[data-item]');
    if (item) return clickItem(BY[item.dataset.item]);
    const tog = t.closest('[data-toggle]');
    if (tog) { const k = tog.dataset.toggle; st.off.has(k) ? st.off.delete(k) : st.off.add(k); return draw(); }
    const sendBtn = t.closest('[data-send]');
    if (sendBtn) {
      const r = ROUTES.find((x) => x.key === sendBtn.dataset.send);
      return st.v === 'd' ? fill(r) : send(r, st.v === 'a' ? chosen(r) : pending(r));
    }
    const act = t.closest('[data-act]');
    if (!act) return;
    const a = act.dataset.act;
    if (a === 'reset') { st.gone.clear(); st.off.clear(); st.att = []; st.to = ''; st.popup = null; return draw(); }
    if (a === 'clear') { st.att = []; st.to = ''; return draw(); }
    if (a === 'fallback') { st.fallback = !st.fallback; return draw(); }
    if (a === 'badges') { st.badges = !st.badges; return draw(); }
    if (a === 'popno') { st.popup = null; return draw(); }
    if (a === 'popone') { const p = st.popup; st.popup = null; st.to = altOf(p.r); st.att = [p.item]; return draw(); }
    if (a === 'popall') return send(st.popup.r, pending(st.popup.r));
    if (a === 'sendall') {
      const [r1, r2] = ROUTES, l1 = chosen(r1), l2 = chosen(r2);
      if (l1.length) { send(r1, l1); if (l2.length) { const wait = setInterval(() => { if (!st.sending) { clearInterval(wait); send(r2, chosen(r2)); } }, 200); } }
      else send(r2, l2);
      return;
    }
    if (a === 'mailsend') {
      const n = st.att.length, to = st.to;
      st.att.forEach((k) => st.gone.add(k)); st.att = []; st.to = '';
      return flash(`Sent ${n} item${n > 1 ? 's' : ''} to ${to}`);
    }
  });
  document.addEventListener('mouseover', (e) => {
    const el = e.target.closest('[data-tip]');
    const k = el ? el.dataset.tip : null;
    if (k !== st.tip) { st.tip = k; draw(); }
  });
  draw();
})();
