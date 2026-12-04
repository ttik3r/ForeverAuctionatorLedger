/* Shared data, page renderers and window controller for the Goblinomics layout mockups. */
const Gob = (() => {
  const ITEM_COL = {
    'Mageweave Cloth': ['#d060d0', '#6e2a70'], 'Mithril Ore': ['#4aa6d0', '#1d5f7a'], 'Runecloth': ['#9a6ae0', '#4a2a8a'],
    'Linen Cloth': ['#3fb497', '#1d6a58'], 'Elixir of the Mongoose': ['#4a7ae0', '#22408a'], 'Peacebloom': ['#d070b0', '#7a2a60'],
    'Wool Cloth': ['#c8664a', '#7a3320'], 'Thorium Bar': ['#4aa0cc', '#1d5a78'], 'Bronze Bar': ['#3aa0b0', '#1d5a66'],
    'Iron Ore': ['#58b858', '#2a6a2a'], 'Liferoot': ['#a060d0', '#502a7a'], 'Silk Cloth': ['#d85a78', '#7a2238'], 'Mageroyal': ['#d09a44', '#7a5520'],
  };
  const icon = n => { const c = ITEM_COL[n] || ['#999', '#555']; return `<i class="ico" style="background:linear-gradient(135deg,${c[0]},${c[1]})"></i>`; };
  const coin = k => `<i class="coin ${k}"></i>`;
  // amounts are copper; mirrors the addon: gold shows one decimal, below 1g silver + copper
  function money(c, o = {}) {
    const neg = c < 0, a = Math.abs(c);
    if (!a) return '<span class="m z">-</span>';
    let s;
    if (a >= 10000) s = (a / 10000).toFixed(1) + coin('g');
    else if (a >= 100) s = Math.floor(a / 100) + coin('s') + (a % 100 ? ' ' + (a % 100) + coin('c') : '');
    else s = a + coin('c');
    return `<span class="m ${neg ? 'neg' : o.sign ? 'pos' : ''}">${neg ? '-' : o.sign ? '+' : ''}${s}</span>`;
  };
  const ICONS = {
    plan: '<path d="M3 4l1.5 1.5L7 3M3 9l1.5 1.5L7 8M9 4.5h4M9 9.5h4M3 13h10"/>',
    market: '<path d="M2 13V3M2 13h12M5 10l3-3 2 2 4-5"/>',
    sniper: '<circle cx="8" cy="8" r="4.5"/><path d="M8 1.5v4M8 10.5v4M1.5 8h4M10.5 8h4"/>',
    restock: '<path d="M3 6l5-3 5 3v6l-5 2-5-2zM3 6l5 2 5-2M8 8v6"/>',
    crafts: '<path d="M3 13l6-6M7 3.5l3-1.5 3 3-1.5 3-1-1-1.5 1.5-2-2 1.5-1.5z"/>',
    disenchant: '<path d="M8 2v4M8 10v4M2 8h4M10 8h4M4 4l2 2M10 10l2 2M12 4l-2 2M6 10l-2 2"/>',
    vendor: '<circle cx="8" cy="8" r="5.5"/><path d="M8 5v6M6.2 6.5c0-1.7 3.6-1.7 3.6 0S6.2 8.3 6.2 9.5c0 1.7 3.6 1.7 3.6 0"/>',
    bags: '<path d="M4 6h8l1 8H3zM6 6V4.5a2 2 0 014 0V6"/>',
    overview: '<path d="M2 8l6-5 6 5M4 7v6h8V7"/>',
    ledger: '<path d="M3 3h8a2 2 0 012 2v8H5a2 2 0 01-2-2zM3 11a2 2 0 012-2h8"/>',
    activity: '<path d="M2 4h12M2 8h12M2 12h8"/>',
    stats: '<path d="M3 13V8M7 13V4M11 13V9M14 13V6"/>',
  };
  const svgIcon = id => `<svg viewBox="0 0 16 16">${ICONS[id]}</svg>`;

  const LABEL = { plan: 'Plan', market: 'Market', sniper: 'Sniper', restock: 'Restock', crafts: 'Crafts', disenchant: 'Disenchant', vendor: 'Vendor', bags: 'Bags',
    ledger: 'Ledger', activity: 'Activity', stats: 'Stats', home: 'Home', overview: 'Overview' };

  const ACTIONS = [
    { verb: 'Relist', item: 'Mageweave Cloth', qty: 6, net: 2674, gold: 269, min: 0.7, src: 'Expired, in your mail.', mkt: 1006, sells: 49, hrs: 8, unit: 446 },
    { verb: 'Post', item: 'Mithril Ore', qty: 20, net: 2100, gold: 1772, min: 0.6, src: 'In your bags.', mkt: 1140, sells: 62, hrs: 6, unit: 105 },
    { verb: 'Relist', item: 'Runecloth', qty: 5, net: 1450, gold: 330, min: 0.5, src: 'Expired, in your mail.', mkt: 480, sells: 71, hrs: 5, unit: 290 },
    { verb: 'Post', item: 'Linen Cloth', qty: 20, net: 930, gold: 44, min: 0.5, src: 'In your bags.', mkt: 52, sells: 83, hrs: 4, unit: 46 },
  ];
  const ACT = [
    ['52m ago', 'Posted', 'Mithril Ore', 20, -1772], ['1h ago', 'Posted', 'Runecloth', 5, -330], ['2h ago', 'Posted', 'Linen Cloth', 20, -44],
    ['21h ago', 'Sold', 'Mageweave Cloth', 20, 22000], ['1d ago', 'Sold', 'Elixir of the Mongoose', 3, 284000], ['1d ago', 'Bought', 'Peacebloom', 5, -410],
    ['1d ago', 'Posted', 'Mageweave Cloth', 20, -896], ['1d ago', 'Posted', 'Elixir of the Mongoose', 3, -11000], ['1d ago', 'Cancelled', 'Wool Cloth', 10, 0],
    ['2d ago', 'Posted', 'Wool Cloth', 10, -56], ['2d ago', 'Sold', 'Thorium Bar', 2, 17000], ['3d ago', 'Cancelled', 'Bronze Bar', 5, 0],
    ['3d ago', 'Posted', 'Thorium Bar', 2, -707], ['3d ago', 'Posted', 'Bronze Bar', 5, -80], ['3d ago', 'Expired', 'Iron Ore', 20, 0],
    ['4d ago', 'Bought', 'Liferoot', 20, -23000], ['4d ago', 'Posted', 'Iron Ore', 20, -478], ['5d ago', 'Bought', 'Silk Cloth', 40, -21000],
    ['1w ago', 'Expired', 'Mageroyal', 5, 0], ['1w ago', 'Expired', 'Linen Cloth', 5, 0],
    ['1w ago', 'Sold', 'Mageweave Cloth', 20, 19000], ['8d ago', 'Posted', 'Linen Cloth', 20, -44], ['8d ago', 'Bought', 'Runecloth', 20, -36000],
    ['9d ago', 'Sold', 'Runecloth', 10, 41000], ['9d ago', 'Posted', 'Mithril Ore', 20, -1772], ['10d ago', 'Sold', 'Mithril Ore', 20, 24000],
  ];
  const KPI = [
    ['Today', '-21' + coin('s') + ' 19' + coin('c'), 'neg', '-21' + coin('s') + ' 19' + coin('c') + ' vs yesterday'],
    ['This week', '+26.3' + coin('g'), 'pos', '+23.4' + coin('g') + ' (+795%) vs prev week'],
    ['Net (30d)', '+41.3' + coin('g'), 'pos', '+45.4' + coin('g') + ' (+1124%) vs prev 30d'],
    ['On the AH', '5.3' + coin('g'), '', '3 postings, none expire within 2h'],
  ];
  const GENERIC = {
    sniper: { sub: 'Listings priced well under market', cols: ['Item', 'Buyout', 'Market', 'Margin', 'Seller'], w: '1fr 90px 90px 80px 90px', rows: [
      ['Thorium Bar x4', '5.2g', '7.9g', '+34%', 'Gnomecorp'], ['Runecloth x20', '3.1g', '4.6g', '+32%', 'Bankalt'], ['Mithril Ore x10', '1.0g', '1.4g', '+28%', 'Oreking'],
      ['Silk Cloth x40', '1.9g', '2.5g', '+24%', 'Spindle'], ['Elixir of the Mongoose', '26.8g', '33.0g', '+19%', 'Alchy']] },
    restock: { sub: 'Stock below your target', cols: ['Item', 'In stock', 'Target', 'Missing', 'Cost to fill'], w: '1fr 80px 80px 80px 100px', rows: [
      ['Mageweave Cloth', '0', '40', '-40', '4.0g'], ['Runecloth', '5', '40', '-35', '1.7g'], ['Linen Cloth', '20', '60', '-40', '21s'], ['Mithril Ore', '20', '20', '0', '-'], ['Thorium Bar', '2', '10', '-8', '6.3g']] },
    crafts: { sub: 'Crafts ranked by profit per minute', cols: ['Craft', 'Cost', 'Sells for', 'Profit', 'Skill'], w: '1fr 80px 90px 90px 70px', rows: [
      ['Elixir of the Mongoose', '24.1g', '33.0g', '+8.9g', '300'], ['Mithril Bar', '3.4g', '4.0g', '+0.6g', '175'], ['Bolt of Runecloth', '1.8g', '2.3g', '+0.5g', '250'], ['Runecloth Bag', '9.0g', '8.6g', '-0.4g', '260']] },
    disenchant: { sub: 'Buy, disenchant, sell the dust', cols: ['Item', 'Buy at', 'Expected', 'Net', 'Chance'], w: '1fr 80px 90px 90px 70px', rows: [
      ['Jade Greatsword', '1.2g', '2.9g', '+1.7g', '81%'], ['Heavy Hide Belt', '0.4g', '1.1g', '+0.7g', '76%'], ['Cavalier Two-Handed Sword', '2.0g', '2.4g', '+0.4g', '70%'], ['Stonecloth Vest', '3.5g', '3.1g', '-0.4g', '66%']] },
    vendor: { sub: 'Buy from vendors, sell on the AH', cols: ['Item', 'Vendor', 'AH price', 'Gain', 'Limit'], w: '1fr 80px 90px 90px 70px', rows: [
      ['Rune Thread', '4s', '1.5g', '+1.4g', '-'], ['Star Wood', '1.2g', '1.9g', '+0.7g', '20'], ['Elemental Earth', '-', '-', '-', '-'], ['Imbued Vial', '5s', '9s', '+4s', '-']] },
    bags: { sub: 'What you are carrying', cols: ['Item', 'Count', 'Bag', 'Slot', 'Value'], w: '1fr 70px 80px 70px 90px', rows: [
      ['Mageweave Cloth', '20', 'Backpack', '3', '2.2g'], ['Mithril Ore', '20', 'Backpack', '4', '2.3g'], ['Linen Cloth', '40', 'Bag 1', '1', '19s'], ['Runecloth', '5', 'Bag 1', '2', '2.4g']] },
  };

  const rowHTML = r => `<div class="ar"><span class="t">${r[0]}</span><span class="badge b-${r[1]}">${r[1]}</span><span class="n">${icon(r[2])}${r[2]}</span><span class="q">x${r[3]}</span><span class="a">${money(r[4], { sign: true })}</span></div>`;

  function kpis(compact) {
    return `<div class="kpis${compact ? ' compact' : ''}">${KPI.map(k => `<div class="kpi"><div class="lab">${k[0]}</div><div class="v ${k[2]}">${k[1]}</div><div class="sub">${k[3]}</div></div>`).join('')}</div>`;
  }
  function planGrid(ctx, home) {
    const sel = ctx.state.sel, a = ACTIONS[sel];
    const rows = ACTIONS.map((x, i) => `<div class="prow${sel === i ? ' sel' : ''}" data-act="${i}"><span class="rk">${i + 1}</span><span class="act">${x.verb}</span><span class="it">${icon(x.item)}${x.item}</span><span class="r">${money(x.net, { sign: true })}</span><span class="r">${money(x.gold)}</span><span class="r">${x.min}</span></div>`).join('');
    let insp;
    if (a) insp = `<div class="itit">${a.item}</div><div class="lines"><div>${a.verb} x${a.qty} · step 1</div><div>Net ${money(a.net, { sign: true })} (${money(Math.round(a.net / a.min))} per min)</div><div>Gold needed ${money(a.gold)}</div><div>Time ${a.min} min · bag slots +0</div><div>Confidence high</div></div>
      <div class="note">${a.src} Market ${money(a.mkt)}: ${a.sells}% sells in ${a.hrs} h, ${money(a.unit)} per unit</div><div class="grow"></div><button class="openbtn" data-go="bags">Open in Bags</button>`;
    else if (home) insp = `<div class="ihead"><span class="itit">Recent activity</span><button class="alink" data-go="activity">All activity &gt;</button></div>${ACT.slice(0, 9).map(r => `<div class="arow"><span class="t">${r[0]}</span><span class="n">${r[1]} ${r[2]}</span>${money(r[4], { sign: true })}</div>`).join('')}<div class="note">Select an action to see its details here.</div>`;
    else insp = '<div class="itit">No action selected</div><div class="hintmsg">Select an action in the list to see its steps, time and market.</div>';
    return `<div class="plan"><div class="panel rail"><div class="lab">Gold reserve</div><div class="inp">0g</div><div class="lab">Minutes</div><div class="inp">30</div>
      <div class="sm">Spend 520${coin('g')} of your 520${coin('g')}</div><div class="sm">Bag space unknown</div><div class="sm">0.5 min per AH action (default)</div></div>
      <div class="panel list"><div class="ph"><span>#</span><span>Action</span><span>Item</span><span class="r">Net</span><span class="r">Gold</span><span class="r">Min</span></div>${rows}<div class="empty-rows"></div></div>
      <div class="panel insp">${insp}</div></div>`;
  }
  const planStatus = () => {
    const net = ACTIONS.reduce((s, x) => s + x.net, 0), gold = ACTIONS.reduce((s, x) => s + x.gold, 0);
    return `Plan: ${ACTIONS.length} actions, expected ${money(net, { sign: true })}, needs ${money(gold)} now, ${ACTIONS.reduce((s, x) => s + x.min, 0).toFixed(1)} of 30 min, bag slots +0`;
  };
  const hint = t => `<div class="hint"><span>${t}</span><b>(?)</b></div>`;
  const ledgerBody = () => `<div class="search"><input placeholder="Search any item for its price and your history..."><button tabindex="-1">&gt;</button></div>${kpis(false)}
    <div class="brk">30 days: Gross 71.7${coin('g')} - Cut 3.5${coin('g')} - Deposits 1${coin('g')} - Bought 25.7${coin('g')} = Net <span class="m pos">41.3${coin('g')}</span></div>
    <div class="acthead"><span class="lab">Recent activity</span><button class="alink" data-go="activity">All activity &gt;</button></div><div class="arows">${ACT.slice(0, 20).map(rowHTML).join('')}</div>`;
  function activityPage(ctx) {
    const f = ctx.state.flt, rows = ACT.filter(r => f === 'All' || r[1] === f);
    return `<div class="scroll"><div class="pg"><div class="pgtitle"><h2>Activity</h2><span>${rows.length} entries, newest first</span></div>
      <div class="chips">${['All', 'Posted', 'Sold', 'Bought', 'Cancelled', 'Expired'].map(c => `<button class="chip${c === f ? ' on' : ''}" data-flt="${c}">${c}</button>`).join('')}</div>
      <div class="arows" style="padding-top:4px">${rows.map(rowHTML).join('')}</div></div></div>`;
  }
  const marketPage = () => {
    const rows = [['Mageweave Cloth', 1006, '+4%', 812, 20], ['Mithril Ore', 1140, '-2%', 640, 20], ['Runecloth', 480, '+9%', 2210, 5], ['Linen Cloth', 52, '+1%', 5400, 40], ['Elixir of the Mongoose', 330000, '-6%', 96, 0], ['Thorium Bar', 79000, '+3%', 310, 2], ['Silk Cloth', 2500, '-1%', 1470, 0], ['Iron Ore', 240, '+0%', 3300, 0]];
    return `<div class="scroll"><div class="pg"><div class="search"><input placeholder="Search the market..." style="margin:2px"></div><div class="pgtitle"><h2>Market</h2><span>Median price, 7 day trend, items sold per day</span></div>
      <div class="tbl"><div class="tr h" style="grid-template-columns:1fr 100px 70px 80px 80px"><span>Item</span><span>Price</span><span>7d</span><span>Sold/day</span><span>You hold</span></div>
      ${rows.map(r => `<div class="tr" style="grid-template-columns:1fr 100px 70px 80px 80px"><span>${icon(r[0])}${r[0]}</span><span>${money(r[1])}</span><span class="${r[2][0] === '+' ? 'pos' : 'neg'}">${r[2]}</span><span>${r[3]}</span><span>${r[4] || '-'}</span></div>`).join('')}</div></div></div>`;
  };
  const statsPage = () => {
    const d = [3, 5, -1, 4, 6, 8, 2, 5, 7, -2, 4, 6, 9, 5, 3, 7, 10, 6, 4, 8, 12, 5];
    const mx = 12;
    return `<div class="scroll"><div class="pg"><div class="pgtitle"><h2>Stats</h2><span>Last 30 days</span></div>
      <div class="kpis">${[['Gross', '71.7g', ''], ['Cut', '-3.5g', 'neg'], ['Sold', '57', ''], ['Sale rate', '75%', '']].map(k => `<div class="kpi"><div class="lab">${k[0]}</div><div class="v ${k[2]}">${k[1]}</div></div>`).join('')}</div>
      <div class="pgtitle"><span class="lab">Daily net</span></div><div class="bars">${d.map(v => `<i class="${v < 0 ? 'n' : ''}" style="height:${Math.max(2, Math.abs(v) / mx * 100)}%"></i>`).join('')}</div>
      <div class="two"><div class="tbl">${[['Mageweave Cloth', '+21.9g'], ['Elixir of the Mongoose', '+28.4g'], ['Thorium Bar', '+9.3g']].map(r => `<div class="tr" style="grid-template-columns:1fr auto"><span>${icon(r[0])}${r[0]}</span><span class="pos">${r[1]}</span></div>`).join('')}</div>
      <div class="tbl">${[['Posted', '412'], ['Sold', '57'], ['Expired', '19']].map(r => `<div class="tr" style="grid-template-columns:1fr auto"><span>${r[0]}</span><span>${r[1]}</span></div>`).join('')}</div></div></div></div>`;
  };
  function genericPage(id) {
    const g = GENERIC[id];
    return `<div class="scroll"><div class="pg"><div class="pgtitle"><h2>${LABEL[id]}</h2><span>${g.sub}</span></div><div class="tbl">
      <div class="tr h" style="grid-template-columns:${g.w}">${g.cols.map(c => `<span>${c}</span>`).join('')}</div>
      ${g.rows.map(r => `<div class="tr" style="grid-template-columns:${g.w}">${r.map((c, i) => i ? `<span class="${c[0] === '+' ? 'pos' : c[0] === '-' && c.length > 1 ? 'neg' : ''}">${c}</span>` : `<span>${icon(c.replace(/ x\d+$/, ''))}${c}</span>`).join('')}</div>`).join('')}</div></div></div>`;
  }

  function render(id, ctx) {
    switch (id) {
      case 'plan': return hint('Your next actions, best net per minute first, within your gold, bag slots and minutes.') + planGrid(ctx, false);
      case 'home': return `<div class="ledger" style="padding-bottom:0">${kpis(true)}</div>` + hint('Where you stand today, then your next actions, best net per minute first.') + planGrid(ctx, true);
      case 'ledger': case 'overview': return `<div class="scroll"><div class="ledger">${ledgerBody()}</div></div>`;
      case 'activity': return activityPage(ctx);
      case 'market': return marketPage();
      case 'stats': return statsPage();
      default: return genericPage(id);
    }
  }
  const statusFor = id => (id === 'plan' || id === 'home') ? planStatus() : '';

  const PORTRAIT = '<svg viewBox="0 0 34 34" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 25l8-8 5 4 11-12M22 9h7v7"/><path d="M8 29v-3M15 29v-6M22 29v-8" stroke-width="3.4"/></svg>';
  const GEAR = '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-dasharray="1.9 1.6"/><circle cx="8" cy="8" r="3.4" fill="none" stroke="currentColor" stroke-width="2"/></svg>';
  const tabBtn = id => `<button class="tab" data-tab="${id}">${LABEL[id]}</button>`;
  const rangeHTML = () => `<div class="rng"><button class="rbtn opt" data-rng>1d</button><button class="rbtn opt" data-rng>7d</button><button class="rbtn opt" data-rng>All</button><button class="rbtn on" data-rng>More</button><button class="rbtn flt">Filters</button></div>`;
  const pageBlock = '<div class="page"></div><div class="status" hidden></div>';

  // fold tabs that do not fit into a "More" menu
  function fit(win) {
    const menu = win.querySelector('.moremenu');
    win.querySelectorAll('.tabs').forEach(t => {
      const items = [...t.querySelectorAll(':scope > .tab')], more = t.querySelector(':scope > .more'), divs = [...t.querySelectorAll(':scope > .div')];
      items.forEach(i => i.hidden = false); divs.forEach(d => d.hidden = false); more.hidden = true;
      const right = e => e.offsetLeft + e.offsetWidth;
      const last = () => items.filter(i => !i.hidden).pop();
      const fits = () => { const l = last(); return !l || right(l) + (more.hidden ? 0 : more.offsetWidth + 6) <= t.clientWidth; };
      if (!fits()) { more.hidden = false; while (!fits()) last().hidden = true; }
      divs.forEach(d => { let n = d.nextElementSibling, any = false; while (n) { if (n.classList.contains('tab') && !n.hidden) any = true; n = n.nextElementSibling; } d.hidden = !any; });
      const hid = items.filter(i => i.hidden);
      menu.innerHTML = hid.map(i => `<button data-tab="${i.dataset.tab}">${LABEL[i.dataset.tab]}</button>`).join('');
      menu.hidden = true;
    });
    markActive(win);
  }
  function markActive(win) {
    const cur = win.dataset.cur;
    win.querySelectorAll('[data-tab]').forEach(e => e.classList.toggle('on', e.dataset.tab === cur));
    win.querySelectorAll('.more').forEach(m => m.classList.toggle('on', !!win.querySelector('.moremenu [data-tab="' + cur + '"]')));
  }

  // cfg: {start, sel, titleFor?, body(), onClick?(e, ctl), onGo?(ctl)}
  function mount(root, cfg) {
    root.innerHTML = `<div class="win"><div class="portrait">${PORTRAIT}</div><div class="plaque">Forever Auctionator Ledger - <span class="ttl"></span></div>
      <div class="titlebar"><button class="swt" title="Goblinomics"><img src="goblinomics.png" alt="Goblinomics"></button><span class="tb-sp"></span><button class="gear" title="Settings">${GEAR}</button><button class="xbtn">x</button></div>${cfg.body}<div class="moremenu" hidden></div></div>`;
    const win = root.firstElementChild, page = win.querySelector('.page'), status = win.querySelector('.status'), menu = win.querySelector('.moremenu');
    const ctl = { win, state: { sel: cfg.sel, flt: 'All' }, cur: null };
    ctl.go = id => {
      ctl.cur = win.dataset.cur = id;
      page.innerHTML = render(id, ctl);
      const s = statusFor(id); status.hidden = !s; status.innerHTML = `<span>${s}</span>`;
      win.querySelector('.ttl').textContent = (cfg.titleFor && cfg.titleFor(id)) || LABEL[id];
      if (cfg.onGo) cfg.onGo(ctl);
      fit(win);
    };
    ctl.refit = () => fit(win);
    ctl.setNarrow = on => {
      win.classList.toggle('narrow', on);
      document.querySelectorAll('[data-narrow-note]').forEach(n => n.classList.toggle('active', on));
      const cb = document.getElementById('narrow'); if (cb) cb.checked = on;
      history.replaceState(null, '', on ? '#narrow' : location.pathname + location.search);
      fit(win);
    };
    win.addEventListener('click', e => {
      const t = e.target;
      const sw = t.closest('.swt'); if (sw) { sw.classList.toggle('off'); return; }
      if (cfg.onClick && cfg.onClick(e, ctl)) return;
      const more = t.closest('.more');
      if (more) {
        const r = more.getBoundingClientRect(), w = win.getBoundingClientRect();
        menu.style.left = (r.left - w.left - 2) + 'px'; menu.style.top = (r.bottom - w.top + 2) + 'px'; menu.hidden = !menu.hidden; return;
      }
      menu.hidden = true;
      const tab = t.closest('[data-tab]'), go = t.closest('[data-go]'), act = t.closest('[data-act]'), flt = t.closest('[data-flt]'), rng = t.closest('[data-rng]');
      if (tab) ctl.go(tab.dataset.tab);
      else if (go) ctl.go(go.dataset.go);
      else if (act) { const i = +act.dataset.act; ctl.state.sel = ctl.state.sel === i ? null : i; ctl.go(ctl.cur); }
      else if (flt) { ctl.state.flt = flt.dataset.flt; ctl.go(ctl.cur); }
      else if (rng) { win.querySelectorAll('[data-rng]').forEach(b => b.classList.toggle('on', b === rng)); }
    });
    document.addEventListener('click', e => { if (!win.contains(e.target)) menu.hidden = true; });
    const cb = document.getElementById('narrow');
    if (cb) cb.addEventListener('change', () => ctl.setNarrow(cb.checked));
    ctl.go(cfg.start);
    if (location.hash === '#narrow') ctl.setNarrow(true);
    return ctl;
  }

  return { mount, tabBtn, rangeHTML, pageBlock, svgIcon, LABEL, fit };
})();
