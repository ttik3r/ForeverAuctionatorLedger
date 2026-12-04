/* Goblinomics Ledger mockups: sample data, the Stone window with the Goblinomics nav, the Ledger page, module toggles.
   Item names and amounts are illustrative. Amounts are copper. */
const LT = (() => {
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const coin = k => `<i class="coin ${k}"></i>`;
  function money(c, o = {}) { // as the addon's CoinsShort: gold with one decimal, below 1g silver and copper
    const a = Math.abs(c);
    const sign = o.sign ? (c < 0 ? '-' : '+') : (c < 0 ? '-' : '');
    let s;
    if (a >= 1000000) s = Math.round(a / 10000).toLocaleString('en-US') + coin('g');
    else if (a >= 10000) s = (a / 10000).toFixed(1) + coin('g');
    else if (a >= 100) s = Math.floor(a / 100) + coin('s') + (a % 100 ? ' ' + (a % 100) + coin('c') : '');
    else s = a + coin('c');
    return `<span class="m${o.cls ? ' ' + o.cls : ''}">${sign}${s}</span>`;
  }
  const g = n => Math.round(n * 10000);
  const hash = s => { let h = 0; for (const c of s) h = (h * 31 + c.charCodeAt(0)) >>> 0; return h; };
  const ico = n => `<i class="ico" style="--h:${hash(n) % 360}"></i>`;
  const nm = (n, q) => `<span class="nm q${q || 1}">${esc(n)}</span>`;
  const gain = c => money(c, { sign: true, cls: 'pos' });

  // ----- the seven Goblinomics modules: one summary line (A) and one compact card (B) each -----
  const MODS = [
    { id: 'sniper', label: 'Sniper',
      line: { tx: '3 buys from the last scan', rt: `<em>best</em>${gain(g(4.2))}`, tip: 'Best buy: Elixir of the Mongoose' },
      card: { sum: '3 buys', rows: [['Elixir of the Mongoose', 2, gain(g(4.2))], ['Major Mana Potion', 1, gain(g(2.6))], ['Thorium Bar', 1, gain(g(1.8))]] } },
    { id: 'restock', label: 'Restock',
      line: { tx: '5 items below stock', rt: `<em>to refill</em>${money(g(38))}` },
      card: { sum: '5 short', more: '+2 more, 5.0g', rows: [['Major Healing Potion', 1, `<em>need 6</em>${money(g(15))}`], ['Runecloth', 1, `<em>need 20</em>${money(g(12))}`], ['Elixir of Fortitude', 2, `<em>need 4</em>${money(g(6))}`]] } },
    { id: 'crafts', label: 'Crafts',
      line: { tx: 'Greater Fire Protection Potion', rt: `${gain(g(1.1))}<em style="margin:0 0 0 5px">each</em>` },
      card: { sum: 'profit each', rows: [['Greater Fire Protection Potion', 1, gain(g(1.1))], ['Mighty Rage Potion', 1, gain(g(0.9))], ["Major Troll's Blood Potion", 1, gain(g(0.6))]] } },
    { id: 'disenchant', label: 'Disenchant',
      line: { tx: '4 bag items worth more as dust', rt: gain(g(1.6)) },
      card: { sum: '4 items', more: '+1 more, 0.1g', rows: [['Battleworn Thrash Blade', 3, gain(g(0.7))], ['Spiked Chain Belt', 2, gain(g(0.5))], ['Emberscale Cape', 2, gain(g(0.3))]] } },
    { id: 'vendor', label: 'Vendor',
      line: { tx: '13 bag items worth more to a vendor', rt: gain(g(2.4)) },
      card: { sum: '13 items', more: '+10 more, 0.4g', rows: [['Blackened Defias Gloves', 2, gain(g(0.9))], ['Gnarled Ash Staff', 1, gain(g(0.6))], ["Hillman's Cloak", 2, gain(g(0.5))]] } },
    { id: 'bags', label: 'Bags',
      line: { tx: 'In bags at the best way each', rt: money(g(41)) },
      card: { sum: money(g(41)), ways: [['ah', 'AH', 22, g(37)], ['vendor', 'Vendor', 13, g(2.4)], ['de', 'Disenchant', 4, g(1.6)]] } },
    { id: 'market', label: 'Market',
      line: { tx: '2 watched items moved over 10%', rt: `Black Lotus <span class="neg">-12%</span>`, tip: 'Also: Arcane Crystal +14%' },
      card: { sum: '2 moved', rows: [['Black Lotus', 3, `<em>162.0g</em><span class="neg">-12%</span>`], ['Arcane Crystal', 3, `<em>31.5g</em><span class="pos">+14%</span>`]] } },
  ];
  const NAV = ['ledger', 'plan', 'market', 'activity', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags', 'stats'];
  const LABEL = { ledger: 'Ledger', plan: 'Plan', market: 'Market', activity: 'Activity', sniper: 'Sniper', restock: 'Restock', crafts: 'Crafts', disenchant: 'Disenchant', vendor: 'Vendor', bags: 'Bags', stats: 'Stats' };
  const GEAR = '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-dasharray="1.9 1.6"/><circle cx="8" cy="8" r="3.4" fill="none" stroke="currentColor" stroke-width="2"/></svg>';

  // ----- the page's own sections -----
  const NET = [['Cassie-Normal', 692], ['Aldric-Normal', 628], ['Brynna-Normal', 545], ['Dunmar-Normal', 467], ['Elowen-Normal', 349]];
  const DAYS = ['11/27', '11/28', '11/29', '11/30', '12/01', '12/02', '12/03'];
  const DAILY = [4.1, 6.8, -2.2, 9.4, 5.0, 9.9, 5.5];
  function chart() {
    let cum = 0; const C = DAILY.map(d => cum += d), W = 300, n = DAYS.length, x = i => (i + .5) * W / n;
    const top = 6, bot = 62, max = Math.max(...C), y = v => bot - (v / max) * (bot - top);
    const line = C.map((v, i) => `${i ? 'L' : 'M'}${x(i).toFixed(1)} ${y(v).toFixed(1)}`).join(' ');
    const bars = DAILY.map((d, i) => { const h = Math.abs(d) / 10 * 20, y0 = 84; return `<rect x="${(x(i) - 10).toFixed(1)}" y="${(d >= 0 ? y0 - h : y0).toFixed(1)}" width="20" height="${h.toFixed(1)}" fill="${d >= 0 ? '#3fae5c' : '#c85a4e'}"/>`; }).join('');
    return `<div class="chart"><svg viewBox="0 0 ${W} 100" preserveAspectRatio="none" role="img" aria-label="Profit curve, 7 days">
      <path d="M0 ${y(max / 2)} H${W} M0 ${y(max)} H${W}" stroke="rgba(120,100,64,.28)" stroke-width="1" vector-effect="non-scaling-stroke"/>
      <path d="${line}" fill="none" stroke="#5fd678" stroke-width="1.6" vector-effect="non-scaling-stroke"/>
      <path d="M0 84 H${W}" stroke="rgba(120,100,64,.5)" stroke-width="1" vector-effect="non-scaling-stroke"/>${bars}</svg>
      <div class="ax"><span>${DAYS[0]}</span><span>${DAYS[3]}</span><span>${DAYS[6]}</span></div></div>`;
  }
  const RECENT = [
    ['8m ago', 'Posted', 'Greater Fire Protection Potion', 5, -g(0.12), 1], ['21m ago', 'Sold', 'Major Mana Potion', 5, g(14.2), 1],
    ['34m ago', 'Posted', 'Thorium Bar', 20, -g(0.64), 1], ['48m ago', 'Sold', 'Mighty Rage Potion', 2, g(3.1), 1],
    ['1h ago', 'Bought', 'Arcane Crystal', 2, -g(55.5), 3], ['1h ago', 'Posted', 'Elixir of the Mongoose', 3, -g(0.9), 2],
    ['2h ago', 'Sold', 'Runecloth', 40, g(21.4), 1], ['2h ago', 'Expired', 'Frostweave Bag', 1, -g(0.4), 2],
    ['3h ago', 'Sold', 'Elixir of Fortitude', 4, g(6.3), 2], ['3h ago', 'Posted', 'Black Lotus', 1, -g(1.2), 3],
    ['5h ago', 'Sold', 'Thorium Bar', 20, g(31.0), 1], ['6h ago', 'Posted', 'Major Healing Potion', 10, -g(0.5), 1],
  ];
  const KCLS = { Posted: 'post', Sold: 'sold', Expired: 'exp', Bought: '' };

  function ledgerPage(toolsHTML) {
    const total = NET.reduce((a, r) => a + r[1], 0) + 404;
    return `<div class="lpage" data-scroll>
      <div class="lsearch">Search any item for its price and your history...</div>
      <div class="tiles">
        <div class="tile"><div class="tl">Today</div><div class="tv">${money(g(5.5), { sign: true })}</div><div class="ts">+1.4g vs yesterday</div></div>
        <div class="tile"><div class="tl">This week</div><div class="tv">${money(g(38.5), { sign: true })}</div><div class="ts">+14.0g (+58%) vs last week</div></div>
        <div class="tile"><div class="tl">Net (7d)</div><div class="tv">${money(g(38.5), { sign: true })}</div><div class="ts">after cut and deposits</div></div>
        <div class="tile"><div class="tl">On the AH</div><div class="tv plain">${money(g(412))}</div><div class="ts">9 listings, 2 expire in 2h</div></div>
      </div>
      <div class="sumline"><span>7 days:</span><span>Gross ${money(g(97.5))}</span>-<span>Cut ${money(g(6.8))}</span>-<span>Deposits ${money(g(2.8))}</span>-<span>Bought ${money(g(49.4))}</span>=<span>Net ${money(g(38.5))}</span></div>
      ${toolsHTML.top || ''}
      <div class="mid">
        <div class="pn"><div class="ph">Net worth</div><div class="pb">${NET.map(r => `<div class="nwrow"><span>${r[0]}</span>${money(g(r[1]))}</div>`).join('')}<div class="nwrow"><span>In stock</span>${money(g(404))}</div><div class="nwrow tot"><span>Total</span>${money(g(total))}</div></div></div>
        <div class="pn"><div class="ph">Profit curve - 7 days<span class="sp"></span><span class="r">${money(g(38.5), { sign: true })}</span></div><div class="pb">${chart()}</div></div>
        <div class="pn login"><div class="ph">Since last login<span class="sp"></span><span class="more-l">2d 4h ago</span></div><div class="pb">
          <div class="line"><span class="pos">${money(g(35.7), { sign: true })}</span><span>13 sold, 3 expired (3.8g)</span><span class="neg">${money(g(7.0))} lost</span></div>
          <div class="goal"><span>Goal 2,500g</span><span class="bar"><i></i></span><span>76%</span></div>
          <div class="wl"><div><div class="slab">Top winners</div>
            <div class="r">${nm('Elixir of the Mongoose', 2)}${money(g(10.1), { sign: true, cls: 'pos' })}</div><div class="r">${nm('Major Mana Potion')}${money(g(5.3), { sign: true, cls: 'pos' })}</div><div class="r">${nm('Mighty Rage Potion')}${money(g(1.2), { sign: true, cls: 'pos' })}</div></div>
            <div><div class="slab l">Top losers</div>
            <div class="r">${nm('Arcane Crystal', 3)}${money(-g(3.9))}</div><div class="r">${nm('Frostweave Bag', 2)}${money(-g(0.4))}</div><div class="r">${nm('Black Lotus', 3)}${money(-g(0.3))}</div></div></div>
          <div class="cd"><b>Cooldowns</b>Transmute: Arcanite - Brynna-Normal - ready</div></div></div>
      </div>
      ${toolsHTML.mid || ''}
      <div class="pn recent"><div class="ph">Recent activity<span class="sp"></span><span class="more-l">All activity</span></div><div class="pb" data-scroll>
        ${RECENT.map(r => `<div class="ar"><span class="ago">${r[0]}</span><span class="kind ${KCLS[r[1]]}">${r[1]}</span>${ico(r[2])}<span>${nm(r[2], r[5])}</span><span class="qt">x${r[3]}</span><span class="am">${r[4] > 0 ? gain(r[4]) : money(r[4])}</span></div>`).join('')}
      </div></div>
    </div>`;
  }

  // ----- window + page chrome + module toggle -----
  function start(cfg) {
    const read = () => { const m = /on=([^&]*)/.exec(location.hash); return m ? new Set(m[1].split(',').filter(Boolean)) : new Set(MODS.map(x => x.id)); };
    const on = read();
    const chrome = document.getElementById('chrome'), root = document.getElementById('root'), metrics = document.getElementById('metrics');
    chrome.innerHTML = `<a class="back" href="./">&larr; ledger-tools</a><h1>${esc(cfg.title)}</h1>
      <div class="chrome-mods" role="group" aria-label="Modules on">
        <b>Modules on</b>${MODS.map(m => `<label class="tog"><input type="checkbox" data-mod="${m.id}"> ${m.label}</label>`).join('')}
        <button class="pre" data-pre="all">All 7</button><button class="pre" data-pre="sniper,crafts">Sniper + Crafts</button><button class="pre" data-pre="">None</button></div>
      <nav class="sw"><a href="a-one-card.html" class="${cfg.id === 'a' ? 'on' : ''}">A</a><a href="b-card-per-module.html" class="${cfg.id === 'b' ? 'on' : ''}">B</a></nav>`;
    root.innerHTML = `<div class="win" data-skin="stone" data-mode="gob" data-cur="ledger"><div class="portrait"><button class="logo" title="Goblinomics switch (on)"><img src="../bag-views/goblinomics.png" alt="Goblinomics"></button></div>
      <div class="plaque">Forever Auctionator Ledger - <span class="ttl">Ledger</span></div>
      <div class="titlebar"><span class="tb-sp"></span><button class="gear" title="Settings">${GEAR}</button><button class="xbtn" title="Close">x</button></div>
      <div class="navrow"><div class="tabs"></div><div class="rng"><button class="rbtn" style="width:50px">7d<i class="chev" style="margin:0 0 2px 6px;transform:rotate(45deg)"></i></button><button class="rbtn flt">Filters</button></div></div>
      <div class="page"></div></div>`;
    const win = root.firstElementChild, page = win.querySelector('.page'), tabs = win.querySelector('.tabs');
    let cur = 'ledger';
    const modOf = id => MODS.find(m => m.id === id);
    const shown = () => MODS.filter(m => on.has(m.id));
    const sync = () => {
      const h = on.size === MODS.length ? '' : '#on=' + MODS.filter(m => on.has(m.id)).map(m => m.id).join(',');
      history.replaceState(null, '', location.pathname + location.search + h);
      chrome.querySelectorAll('[data-mod]').forEach(i => i.checked = on.has(i.dataset.mod));
    };
    const measure = () => {
      const lp = page.querySelector('.lpage'); if (!lp) { metrics.innerHTML = ''; return; }
      const rec = lp.querySelector('.recent'), hdTop = rec.offsetTop - lp.offsetTop, vis = lp.clientHeight, all = lp.scrollHeight;
      const rows = Math.max(0, Math.min(12, Math.floor((Math.min(vis, hdTop + rec.offsetHeight) - hdTop - 22) / 21)));
      const tools = lp.querySelector('[data-tools]');
      metrics.innerHTML = `<b>${on.size} of 7 modules on.</b> Module info takes ${tools ? tools.offsetHeight : 0}px. The page is ${all}px tall in a ${vis}px window${all > vis ? ` (it scrolls ${all - vis}px)` : ' (no scroll)'}. Recent activity starts ${hdTop}px down and shows ${hdTop >= vis ? 'no rows without scrolling' : rows + ' of 12 rows'}${hdTop + 22 > vis ? ' (header cut off)' : ''}.`;
    };
    const draw = () => {
      tabs.innerHTML = NAV.filter(id => !modOf(id) || on.has(id)).map(id => `<button class="tab" data-tab="${id}">${LABEL[id]}</button>`).join('');
      if (!NAV.filter(id => !modOf(id) || on.has(id)).includes(cur)) cur = 'ledger';
      win.dataset.cur = cur; win.querySelector('.ttl').textContent = LABEL[cur];
      tabs.querySelectorAll('[data-tab]').forEach(t => t.classList.toggle('on', t.dataset.tab === cur));
      win.querySelector('.rng').style.visibility = ['ledger', 'activity', 'stats', 'market', 'plan'].includes(cur) ? '' : 'hidden';
      if (cur === 'ledger') page.innerHTML = ledgerPage(cfg.tools(shown()));
      else page.innerHTML = `<div class="stub"><h2>${LABEL[cur]}</h2><p>This page is not part of the mockup and stays as it is today.</p><button class="btn" data-tab="ledger">Back to Ledger</button></div>`;
      measure();
    };
    win.addEventListener('click', e => { const t = e.target.closest('[data-tab]'); if (t) { cur = t.dataset.tab; draw(); } });
    chrome.addEventListener('change', e => { const i = e.target.closest('[data-mod]'); if (!i) return; i.checked ? on.add(i.dataset.mod) : on.delete(i.dataset.mod); sync(); draw(); });
    chrome.addEventListener('click', e => { const b = e.target.closest('[data-pre]'); if (!b) return; on.clear(); (b.dataset.pre === 'all' ? MODS.map(m => m.id) : b.dataset.pre.split(',').filter(Boolean)).forEach(x => on.add(x)); sync(); draw(); });
    window.addEventListener('hashchange', () => location.reload());
    sync(); draw();
  }
  return { start, esc, money, gain, ico, nm, MODS, g };
})();
