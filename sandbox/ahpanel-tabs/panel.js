// AH side panel tab layouts (AHL-154). Item names and amounts are illustrative, not market data. Amounts are copper.
// URL: panel.html?v=0|a1|a2|b1|b2&mode=gob|ledger&skin=classic|stone|terminal&text=0|2&tab=<key>
(() => {
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const P = new URLSearchParams(location.search);
  const st = { v: P.get('v') || 'a1', mode: P.get('mode') || 'gob', skin: P.get('skin') || 'classic', text: P.get('text') || '0', tab: P.get('tab') || 'recent', menu: false, tip: null };

  const TABS = [
    ['recent', 'Recent'], ['undercut', 'Undercut'], ['bags', 'Bags'],
    ['plan', 'Plan'], ['snipe', 'Sniper'], ['restock', 'Restock'], ['crafts', 'Crafts'], ['disenchant', 'Disenchant'], ['vendor', 'Vendor'],
  ];
  const TOOLS = ['plan', 'snipe', 'restock', 'crafts', 'disenchant', 'vendor'];
  const LABEL = Object.fromEntries(TABS);
  const shown = () => TABS.filter(([k]) => st.mode === 'gob' || k === 'recent' || k === 'undercut');
  const isTool = (k) => TOOLS.includes(k);

  const coins = (c) => {
    const a = Math.abs(c), g = Math.floor(a / 10000), s = Math.floor((a % 10000) / 100), cu = a % 100;
    const t = g ? `${g}g${s ? ' ' + s + 's' : ''}` : s ? `${s}s${cu ? ' ' + cu + 'c' : ''}` : `${cu}c`;
    return t;
  };
  const money = (c) => c > 0 ? `<span class="k-pos">+${coins(c)}</span>` : c < 0 ? `<span class="k-neg">-${coins(c)}</span>` : '<span class="k-grey">0</span>';

  // [name, quality, icon hue] and the rows of each tab
  const I = {
    rune: ['Runecloth', 1, 292], mage: ['Mageweave Cloth', 1, 300], thor: ['Thorium Bar', 1, 198], arc: ['Arcanite Bar', 2, 280],
    mong: ['Elixir of the Mongoose', 2, 205], mhp: ['Major Healing Potion', 1, 350], dust: ['Illusion Dust', 1, 260], ess: ['Greater Eternal Essence', 2, 230],
    sword: ['Moonsteel Broadsword', 3, 210], pants: ['Ornate Mithril Pants', 3, 40], rugged: ['Rugged Leather', 1, 24], kings: ['Kingsblood', 1, 118],
    bag: ['Mageweave Bag', 1, 30], ruby: ['Star Ruby', 2, 0], fire: ['Heart of Fire', 1, 14], pattern: ['Pattern: Runecloth Bag', 3, 50],
    shoulder: ['Ornate Mithril Shoulder', 3, 45], bracer: ['Mithril Scale Bracers', 2, 190], vendorbow: ['Heavy Recurve Bow', 2, 32], flask: ['Flask of Distilled Wisdom', 1, 180],
  };
  const KIND = { sold: ['Sold', 'k-pos'], bought: ['Bought', 'k-blue'], posted: ['Posted', 'k-gold'], expired: ['Expired', 'k-grey'], cancelled: ['Cancelled', 'k-neg'] };
  const RECENT = [
    ['mong', 'sold', 1, 132400, '4m ago'], ['rune', 'sold', 20, 5180, '11m ago'], ['thor', 'posted', 12, 0, '18m ago'], ['arc', 'bought', 2, -184000, '25m ago'],
    ['mhp', 'sold', 5, 48100, '36m ago'], ['sword', 'expired', 1, 0, '1h ago'], ['dust', 'sold', 10, 26600, '1h ago'], ['kings', 'cancelled', 9, 0, '2h ago'],
    ['rugged', 'sold', 12, 49900, '2h ago'], ['ess', 'posted', 2, 0, '3h ago'], ['pants', 'sold', 1, 58900, '3h ago'], ['ruby', 'bought', 1, -13800, '4h ago'],
    ['mage', 'sold', 20, 2760, '5h ago'], ['fire', 'posted', 2, 0, '6h ago'], ['bag', 'sold', 2, 9120, '8h ago'],
  ];
  const UNDER = [
    ['thor', 'Undercut by 3s 10c', '<span class="k-orange">2h left</span>', 'Lowest 23g 40s'], ['mong', 'Undercut by 1g 20s', '12h left', 'Lowest 13g 10s'],
    ['ess', 'Lowest price', '24h left', '7g 80s'], ['fire', 'Undercut by 45s', '24h left', 'Lowest 4g 35s'], ['sword', 'Lowest price', '<span class="k-orange">1h left</span>', '8g 50s'],
  ];
  const TOOLROWS = {
    plan: [['arc', 'Buy 4 · flip', '+31%', 46000], ['shoulder', 'Buy 1 · disenchant', '+58%', 22000], ['rune', 'Restock 40', 'week', 18000], ['flask', 'Craft 3', '+24%', 35000], ['kings', 'Buy 20 · flip', '+19%', 7600]],
    snipe: [['arc', 'Buy 2 ≤ 9g 20s', '-32%', 52000], ['mong', 'Buy 1 ≤ 11g', '-18%', 21000], ['ruby', 'Buy 3 ≤ 1g 10s', '-27%', 11400], ['dust', 'Buy 20 ≤ 2s 10c', '-22%', 9600]],
    restock: [['rune', 'Restock 40 (have 12)', '3d', 0], ['thor', 'Restock 20 (have 6)', '5d', 0], ['mhp', 'Restock 15 (have 0)', '2d', 0], ['kings', 'Restock 30 (have 9)', '6d', 0]],
    crafts: [['flask', 'Craft 3 · mats on AH', '+24%', 35000], ['mong', 'Craft 5 · have 3 mats', '+41%', 51000], ['bag', 'Craft 4 · mats on AH', '+12%', 6800], ['arc', 'Transmute · cooldown ready', '+35%', 40000]],
    disenchant: [['shoulder', 'Buy ≤ 1g 20s · DE', '+58%', 22000], ['bracer', 'Buy ≤ 65s · DE', '+33%', 8600], ['sword', 'Buy ≤ 8g · DE', '+14%', 9000]],
    vendor: [['vendorbow', 'Buy ≤ 1g 40s · vendor 1g 92s', '', 5200], ['pants', 'Buy ≤ 4g · vendor 5g 10s', '', 11000]],
  };
  const TOOLEMPTY = { snipe: 'Press Scan to look for deals', vendor: 'No vendor flips at these prices' };
  const BAGS = [
    ['Post on the AH', 18, 1742000, [['Elixirs', [['mong', 1, 132400]]], ['Cloth', [['rune', 20, 5180], ['mage', 24, 3480]]], ['Herb', [['kings', 9, 1710]]]]],
    ['Sell to a vendor', 6, 41200, [['', [['vendorbow', 1, 19200], ['bag', 2, 1600]]]]],
    ['Disenchant', 2, 60000, [['', [['shoulder', 1, 38000], ['bracer', 1, 22000]]]]],
  ];

  const hueBg = (h) => `background:linear-gradient(135deg,hsl(${h} 45% 42%),hsl(${h} 50% 16%))`;
  const icon = (k, cls = 'ic') => `<span class="${cls}" style="${hueBg(I[k][2])}"></span>`;
  const nm = (k, n) => `<span class="q${I[k][1]}">${esc(I[k][0])}</span>${n > 1 ? ` <span class="k-grey">x${n}</span>` : ''}`;
  const row = (k, n, kind, ago, amount) => `<div class="row">${icon(k)}<span class="nm">${nm(k, n)}</span><span class="ago">${ago}</span><span class="kd">${kind}</span><span class="am">${amount}</span></div>`;

  function rows() {
    const t = st.tab;
    if (t === 'recent') return RECENT.map(([k, kind, n, a, ago]) => row(k, n, `<span class="${KIND[kind][1]}">${KIND[kind][0]}</span>`, ago, kind === 'sold' || kind === 'bought' ? money(a) : '')).join('');
    if (t === 'undercut') return UNDER.map(([k, kind, left, low]) => row(k, 1, kind.startsWith('Lowest') ? `<span class="k-pos">${kind}</span>` : `<span class="k-neg">${kind}</span>`, left, low)).join('');
    if (t === 'bags') {
      let h = `<div class="btot"><span class="k-gold">Bags</span> ${coins(1843200)} <span class="k-grey">at the best way each</span></div>`;
      for (const [way, n, tot, types] of BAGS) {
        h += `<div class="brow g"><span class="nm">${way} <span class="k-grey">${n}</span></span><span>${coins(tot)}</span></div>`;
        for (const [ty, items] of types) {
          if (ty) h += `<div class="brow sub"><span class="nm">${ty}</span></div>`;
          for (const [k, c, v] of items) h += `<div class="brow it">${icon(k)}<span class="nm">${nm(k, c)}</span><span>${coins(v * c)}</span></div>`;
        }
      }
      return h + '<div class="btot k-grey">Skipped 11 soulbound, 4 quest</div>';
    }
    const list = TOOLROWS[t] || [];
    if (!list.length) return `<div class="empty">${TOOLEMPTY[t] || 'Nothing to show'}</div>`;
    return list.map(([k, kind, ago, a]) => row(k, 1, `<span class="k-gold">${esc(kind)}</span>`, ago, a ? money(a) : '')).join('');
  }
  const toolbar = () => isTool(st.tab)
    ? `<div class="toolbar">${st.tab === 'snipe' || st.tab === 'plan' ? '<span class="btn s">Scan</span>' : '<span></span>'}<span class="btn w">Shopping list</span></div>` : '';

  const ftab = (k, l, cls = 'ftab') => `<span class="${cls}${st.tab === k ? ' on' : ''}" data-tab="${k}">${esc(l)}</span>`;
  const openTab = () => '<div class="opentab"><span class="btab" title="Opens the Ledger window">Open Ledger</span></div>';

  // B1 icons: a glyph on a tinted square, like an ability icon
  const G = {
    recent: '<circle cx="16" cy="16" r="9" fill="none" stroke="#fff" stroke-width="2.4"/><path d="M16 10v6l4 3" stroke="#fff" stroke-width="2.4" fill="none" stroke-linecap="round"/>',
    undercut: '<path d="M16 7v15M9 16l7 7 7-7" stroke="#fff" stroke-width="2.8" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
    bags: '<path d="M9 13h14l-1.5 12h-11z" fill="#fff" opacity=".92"/><path d="M12 13a4 4 0 0 1 8 0" stroke="#fff" stroke-width="2" fill="none"/>',
    plan: '<path d="M10 9h12M10 14h12M10 19h8M10 24h5" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>',
    snipe: '<circle cx="16" cy="16" r="7.5" fill="none" stroke="#fff" stroke-width="2.2"/><path d="M16 5v6M16 21v6M5 16h6M21 16h6" stroke="#fff" stroke-width="2.2"/>',
    restock: '<path d="M8 12l8-4 8 4v9l-8 4-8-4z" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/><path d="M8 12l8 4 8-4M16 16v9" stroke="#fff" stroke-width="2"/>',
    crafts: '<path d="M9 23l8-8" stroke="#fff" stroke-width="3" stroke-linecap="round"/><path d="M14 9l6-2 5 5-2 6z" fill="#fff"/>',
    disenchant: '<path d="M16 6l2.4 7.6L26 16l-7.6 2.4L16 26l-2.4-7.6L6 16l7.6-2.4z" fill="#fff"/>',
    vendor: '<circle cx="16" cy="16" r="8.5" fill="#f5c518" stroke="#fff" stroke-width="1.5"/><path d="M16 11v10M13 13.5h5M13 18.5h5" stroke="#6a4a00" stroke-width="1.8"/>',
  };
  const HUE = { recent: 40, undercut: 0, bags: 28, plan: 205, snipe: 350, restock: 140, crafts: 25, disenchant: 275, vendor: 45 };
  const TIP = { recent: 'Your latest sales, buys and posts', undercut: 'Your auctions against the lowest price', bags: 'Best way to sell each bag item',
    plan: 'What to do with your gold', snipe: 'Deals below market', restock: 'What you run low on', crafts: 'Profitable crafts',
    disenchant: 'Gear worth more as dust', vendor: 'AH items a vendor pays more for' };
  const stab = (k) => `<span class="stab${st.tab === k ? ' on' : ''}" data-tab="${k}" data-tip="${k}"><svg viewBox="0 0 32 32"><rect width="32" height="32" fill="hsl(${HUE[k]} 45% 26%)"/>${G[k]}</svg>${st.tip === k ? `<span class="stip">${LABEL[k]}<small>${TIP[k]}</small></span>` : ''}</span>`;

  function panel() {
    const tabs = shown();
    const v = st.v;
    let top = '', bottom = '', side = '', outside = '', sec = '';
    if (v === '0') { top = `<div class="ftabs">${tabs.map(([k, l]) => ftab(k, l)).join('')}</div>`; outside = openTab(); }
    if (v === 'a1') {
      const main = tabs.filter(([k]) => !isTool(k));
      const tool = isTool(st.tab) ? st.tab : null;
      outside = `<div class="htabs">${main.map(([k, l]) => `<span class="btab${st.tab === k ? ' on' : ''}" data-tab="${k}">${l}</span>`).join('')}${st.mode === 'gob'
        ? `<span class="btab${tool ? ' on' : ''}" data-menu="1">${tool ? LABEL[tool] : 'Tools'}<span class="car"></span></span>` : ''}</div>`;
      if (st.menu) outside += `<div class="menu" style="left:150px;bottom:-2px">${'<div class="mh">Goldmaking tools</div>'}${TOOLS.map((k) => `<div class="${st.tab === k ? 'on' : ''}" data-tab="${k}">${LABEL[k]}</div>`).join('')}</div>`;
    }
    if (v === 'a2') bottom = `<div class="gtabs${tabs.length <= 2 ? ' two' : ''}">${tabs.map(([k, l]) => ftab(k, l)).join('')}</div>`;
    if (v === 'b1') {
      outside = openTab() + `<div class="stabs">${tabs.map(([k]) => stab(k)).join('')}</div>`;
      sec = `<div class="sechead"><span>${LABEL[st.tab]}</span><span>${esc(TIP[st.tab])}</span></div>`;
    }
    if (v === 'b2') {
      outside = openTab();
      const groups = [tabs.filter(([k]) => k === 'recent' || k === 'undercut'), tabs.filter(([k]) => k === 'bags'), tabs.filter(([k]) => isTool(k))].filter((g) => g.length);
      side = `<div class="vtabs">${groups.map((g) => g.map(([k, l]) => ftab(k, l)).join('')).join('<div class="sep"></div>')}</div>`;
    }
    return `<div class="panel hangs">
      <span class="gob"><i>${st.mode === 'gob' ? '✓' : ''}</i>Goblinomics</span><div class="p-title">Ledger</div><span class="xbtn">x</span>
      <div class="inset">
        <div class="head"><div><span class="k-gold">Today</span>  ${money(318260)} <span class="k-grey">·</span> 7 sales</div>
        <div><span class="k-gold">14</span> on the AH <span class="k-grey">·</span> <span class="k-orange">2 expire within 2h</span></div></div>
        <div class="rule"></div>${top}${sec}
        <div class="listwrap"><div class="list">${rows()}</div>${side}</div>${toolbar()}${bottom}
      </div>${outside}</div>`;
  }
  const ah = () => `<div class="ah"><div class="ahtitle">Auctionator</div><div class="ahin"><div class="sellslot">sell slot</div><div class="line"></div><div class="line"></div><div class="line"></div><div class="line" style="width:60%"></div></div>
    <div class="ahtabs"><span class="btab">Buy</span><span class="btab">Sell</span><span class="btab">Shopping</span><span class="btab on">Selling</span><span class="btab">Cancelling</span></div></div>`;

  const CAP = {
    '0': ['Today', 'The nine tabs sit in a wrapping row above the list: three uneven rows in game (the browser font is narrower, so it may show two). Open Ledger hangs under the panel in the AH tab row.'],
    a1: ['A1 · Tabs at the bottom, tools in a menu', 'Blizzard tabs hang under the panel in the same row as the AH\'s own tabs, where Open Ledger was (dropped: Ctrl-click a row opens the Ledger). Recent, Undercut and Bags are tabs; the six Goldmaking tools share one tab that opens a menu and then shows the chosen tool\'s name. The list gets the whole panel height. Cost: a tool is two clicks away, and the tools tab label changes width.'],
    a2: ['A2 · Tab grid at the bottom', 'All tabs in a tidy 3 by 3 grid at the bottom of the panel, equal cells, one click each; Open Ledger dropped. The list starts right under the headline. Cost: three rows of tabs still take about 66 px (Ledger mode: one row of two).'],
    b1: ['B1 · Icon tabs down the right side', 'Square icon tabs hang off the panel\'s right edge, like the spellbook side tabs; hover names each one, the selected tab\'s name and purpose head the list. One click each, no wrapping, the panel keeps its size; Open Ledger stays under the panel. Cost: icons before you learn them (the hover tells you), and the strip needs 34 px free right of the panel.'],
    b2: ['B2 · Text strip inside the right edge', 'A 70 px column of text tabs inside the panel, grouped: Recent, Undercut | Bags | the tools. One click each, labels always readable. Cost: the list loses 70 px of width, so long item names truncate sooner.'],
  };

  function seg(name, key, opts) {
    return `<div class="seg"><b>${name}</b>${opts.map(([v, l]) => `<button data-set="${key}" data-val="${v}" class="${st[key] === v ? 'on' : ''}">${l}</button>`).join('')}</div>`;
  }
  function draw() {
    if (!shown().some(([k]) => k === st.tab)) st.tab = 'recent';
    const q = new URLSearchParams({ v: st.v, mode: st.mode, skin: st.skin, text: st.text, tab: st.tab });
    history.replaceState(null, '', '?' + q);
    document.getElementById('chrome').innerHTML = `<a class="back" href="./">&larr; AH panel tabs</a><h1>${CAP[st.v][0]}</h1>
      ${seg('Variant', 'v', [['0', 'Today'], ['a1', 'A1'], ['a2', 'A2'], ['b1', 'B1'], ['b2', 'B2']])}
      ${seg('Mode', 'mode', [['ledger', 'Ledger'], ['gob', 'Goblinomics']])}
      ${seg('Skin', 'skin', [['classic', 'Classic'], ['stone', 'Stone'], ['terminal', 'Terminal']])}
      ${seg('Text', 'text', [['0', '+0'], ['2', '+2']])}`;
    const sc = document.getElementById('scene');
    sc.dataset.skin = st.skin; sc.dataset.text = st.text;
    sc.innerHTML = ah() + panel();
    document.getElementById('cap').innerHTML = `<p>${CAP[st.v][1]}</p><p>Click the tabs; hover the side icons in B1. Rows, names and amounts are illustrative. The panel is drawn at 1.5x.</p>`;
  }
  document.addEventListener('click', (e) => {
    const set = e.target.closest('[data-set]');
    if (set) { st[set.dataset.set] = set.dataset.val; st.menu = false; return draw(); }
    const m = e.target.closest('[data-menu]');
    if (m) { st.menu = !st.menu; return draw(); }
    const t = e.target.closest('[data-tab]');
    if (t) { st.tab = t.dataset.tab; st.menu = false; return draw(); }
    if (st.menu) { st.menu = false; draw(); }
  });
  document.addEventListener('mouseover', (e) => {
    const t = e.target.closest('[data-tip]');
    const k = t ? t.dataset.tip : null;
    if (k !== st.tip) { st.tip = k; draw(); }
  });
  draw();
})();
