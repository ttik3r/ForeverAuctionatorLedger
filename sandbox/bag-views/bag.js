/* Bag views mockups: sample bag data, the addon window (3 skins, 2 modes, narrow) and shared pieces. No external assets.
   Item names and prices are illustrative, not market data. Amounts are copper. */
const Bag = (() => {
  const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const WAYS = ['ah', 'vendor', 'de'];
  const WAY = {
    ah: { label: 'Post on the AH', short: 'AH', key: 'A' },
    vendor: { label: 'Sell to a vendor', short: 'Vendor', key: 'V' },
    de: { label: 'Disenchant', short: 'DE', key: 'D' },
  };
  const CUT = 0.05; // faction AH cut, as the addon's Verdict applies it
  const TYPE_MIN = 5; // a way with this many items or fewer is drawn flat (SellAdvisor.TYPE_MIN)

  // [name, type, quality 1-4, units, AH price, vendor price, disenchant value]  (per unit; de null = cannot be disenchanted)
  const RAW = [
    ['Spider Sausage', 'Food & Drink', 1, 8, 160, 25, null], ['Mightfish Steak', 'Food & Drink', 1, 5, 320, 40, null],
    ['Tender Wolf Steak', 'Food & Drink', 1, 6, 110, 10, null], ['Goldthorn Tea', 'Food & Drink', 1, 3, 70, 30, null],
    ['Refreshing Spring Water', 'Food & Drink', 1, 10, 2, 5, null],
    ['Major Healing Potion', 'Potions', 1, 3, 9800, 1200, null], ['Superior Mana Potion', 'Potions', 1, 1, 4200, 700, null],
    ['Elixir of the Mongoose', 'Elixirs', 2, 1, 140000, 4000, null], ['Elixir of Giants', 'Elixirs', 1, 2, 24000, 1500, null],
    ['Dense Sharpening Stone', 'Consumable', 1, 8, 180, 30, null], ['Anti-Venom', 'Consumable', 1, 5, 400, 90, null],
    ['Mageweave Cloth', 'Cloth', 1, 24, 145, 35, null], ['Runecloth', 'Cloth', 1, 20, 260, 55, null], ['Silk Cloth', 'Cloth', 1, 14, 160, 30, null],
    ['Wool Cloth', 'Cloth', 1, 9, 25, 31, null], ['Linen Cloth', 'Cloth', 1, 14, 8, 13, null],
    ['Peacebloom', 'Herb', 1, 10, 38, 10, null], ['Mageroyal', 'Herb', 1, 14, 52, 25, null], ['Liferoot', 'Herb', 1, 10, 110, 40, null],
    ['Kingsblood', 'Herb', 1, 9, 190, 60, null], ['Fadeleaf', 'Herb', 1, 6, 340, 80, null], ['Plaguebloom', 'Herb', 1, 5, 420, 100, null],
    ['Mithril Ore', 'Metal & Stone', 1, 8, 980, 200, null], ['Thorium Bar', 'Metal & Stone', 1, 6, 2300, 400, null],
    ['Iron Ore', 'Metal & Stone', 1, 14, 220, 55, null], ['Bronze Bar', 'Metal & Stone', 1, 12, 330, 100, null],
    ['Coarse Stone', 'Metal & Stone', 1, 10, 6, 15, null],
    ['Light Leather', 'Leather', 1, 12, 70, 20, null], ['Thick Leather', 'Leather', 1, 10, 190, 60, null], ['Rugged Leather', 'Leather', 1, 12, 420, 100, null],
    ['Core of Earth', 'Elemental', 1, 3, 1900, 600, null], ['Heart of Fire', 'Elemental', 1, 2, 4800, 800, null],
    ['Strange Dust', 'Enchanting', 1, 12, 130, 20, null], ['Greater Eternal Essence', 'Enchanting', 2, 2, 7800, 700, null],
    ['Star Ruby', 'Gem', 2, 2, 14500, 3000, null], ['Aquamarine', 'Gem', 2, 2, 7200, 1500, null], ['Malachite', 'Gem', 1, 3, 15, 40, null],
    ['Pattern: Runecloth Bag', 'Recipe', 3, 1, 52000, 2500, null], ['Mageweave Bag', 'Container', 1, 2, 4800, 800, null],
    ['Moonsteel Broadsword', 'Weapon', 3, 1, 85000, 9000, null], ['Cadet\'s Bow', 'Weapon', 1, 1, 800, 2210, null],
    ['Ornate Mithril Pants', 'Armor', 3, 1, 62000, 7000, null], ['Heavy Mithril Boots', 'Armor', 2, 1, 24000, 5000, null],
    ['Defender Tunic', 'Armor', 1, 1, 1100, 1480, null], ['Journeyman\'s Boots', 'Armor', 1, 1, 600, 1340, null],
    ['Ornate Mithril Shoulder', 'Armor', 3, 1, 12000, 6500, 38000], ['Heavy Mithril Gauntlet', 'Armor', 2, 1, 8000, 4800, 22000],
    ['Mithril Scale Bracers', 'Armor', 2, 1, 6500, 3600, 15000], ['Dazzling Mithril Rapier', 'Weapon', 3, 1, 16000, 8200, 31000],
  ];
  const HUE = { 'Food & Drink': 28, Potions: 350, Elixirs: 205, Consumable: 48, Cloth: 292, Herb: 118, 'Metal & Stone': 198, Leather: 24, Elemental: 14,
    Enchanting: 265, Gem: 335, Recipe: 52, Container: 36, Weapon: 215, Armor: 170 };
  const hash = s => { let h = 0; for (const c of s) h = (h * 31 + c.charCodeAt(0)) >>> 0; return h; };

  const ITEMS = RAW.map((r, id) => {
    const [name, type, q, n, ah, vendor, de] = r;
    const net = { ah: Math.floor(ah * (1 - CUT)), vendor, de: de == null ? null : Math.floor(de * (1 - CUT)) };
    const ranked = WAYS.filter(w => net[w] != null).sort((a, b) => net[b] - net[a]);
    const best = ranked[0], runner = ranked[1] || null;
    return { id, name, type, q, n, net, best, runner, margin: runner ? net[best] - net[runner] : 0,
      val: { ah: net.ah * n, vendor: net.vendor * n, de: net.de == null ? null : net.de * n }, total: net[best] * n, hue: (HUE[type] + hash(name) % 26) % 360 };
  });
  const SKIPPED = { soulbound: 11, quest: 15 };
  const byTotal = (a, b) => b.total - a.total || a.id - b.id;

  function groupTypes(items) {
    const by = new Map();
    items.forEach(it => { if (!by.has(it.type)) by.set(it.type, { type: it.type, items: [], units: 0, total: 0 }); const t = by.get(it.type); t.items.push(it); t.units += it.n; t.total += it.total; });
    const list = [...by.values()]; list.sort((a, b) => b.total - a.total || a.type.localeCompare(b.type));
    list.forEach(t => t.items.sort(byTotal));
    return list;
  }
  const G = {}; // per way: items, units, total, types
  WAYS.forEach(w => {
    const items = ITEMS.filter(i => i.best === w).sort(byTotal);
    G[w] = { way: w, items, units: items.reduce((a, i) => a + i.n, 0), total: items.reduce((a, i) => a + i.total, 0), types: groupTypes(items) };
  });
  const GRAND = WAYS.reduce((a, w) => a + G[w].total, 0);
  const UNITS = WAYS.reduce((a, w) => a + G[w].units, 0);
  const TYPES = groupTypes(ITEMS); // every type with units and the best-way total
  const share = (v, of = GRAND) => Math.round(v / of * 100);
  const flatWay = g => g.items.length <= TYPE_MIN || g.types.length < 2;

  // ----- formatting -----
  const coin = k => `<i class="coin ${k}"></i>`;
  function money(c, o = {}) { // gold with one decimal; below 1g silver and copper (as the addon's CoinsShort)
    const a = Math.abs(c);
    if (c == null) return '<span class="m z">-</span>';
    if (!a) return '<span class="m z">-</span>';
    let s;
    if (a >= 10000) s = (a / 10000).toFixed(1) + coin('g');
    else if (a >= 100) s = Math.floor(a / 100) + coin('s') + (a % 100 ? ' ' + (a % 100) + coin('c') : '');
    else s = a + coin('c');
    return `<span class="m${o.cls ? ' ' + o.cls : ''}">${s}</span>`;
  }
  const icon = it => `<i class="ico" style="--h:${it.hue}"></i>`;
  const nameHTML = it => `<span class="nm q${it.q}">${esc(it.name)}</span>${it.n > 1 ? `<span class="qty">x${it.n}</span>` : ''}`;
  const pill = w => `<span class="pill w-${w}">${WAY[w].short}</span>`;
  const itemRow = (it, o = {}) => `<div class="irow${o.indent ? ' ind' : ''}" data-item="${it.id}">${icon(it)}<span class="iname">${nameHTML(it)}</span><span class="iamt">${money(o.value != null ? o.value : it.total)}</span></div>`;
  const chev = open => `<i class="chev${open ? ' open' : ''}"></i>`;
  const skipNote = () => `Skipped ${SKIPPED.soulbound} soulbound, ${SKIPPED.quest} quest`;
  const headLine = () => `<span class="gold">Bags</span> <b class="big">${money(GRAND)}</b> <span class="dim">at the best way each</span>`;

  // tooltip text for a bag item (mirrors BagsList's: way, stack value, margin over the runner-up)
  function tipHTML(it) {
    const rows = WAYS.map(w => `<div class="trow${w === it.best ? ' best' : ''}"><span>${WAY[w].short}</span><span>${it.val[w] == null ? '<span class="dim">n/a</span>' : money(it.val[w])}</span></div>`).join('');
    const marg = it.runner ? `<div class="tgood">+${money(it.margin * it.n)} over ${WAY[it.runner].short.toLowerCase()}</div>` : '';
    return `<div class="tname q${it.q}">${esc(it.name)}</div><div class="tsub">${it.type}${it.n > 1 ? ', stack of ' + it.n : ''}</div>${rows}${marg}<div class="thint">Click to open in the Ledger</div>`;
  }

  // ----- window -----
  const NAV = { ledger: ['ledger', 'activity', 'market', 'bags', 'stats'], gob: ['home', 'market', 'activity', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags', 'stats'] };
  const LABEL = { ledger: 'Ledger', activity: 'Activity', market: 'Market', bags: 'Bags', stats: 'Stats', home: 'Home', sniper: 'Sniper', restock: 'Restock', crafts: 'Crafts', disenchant: 'Disenchant', vendor: 'Vendor' };
  const GEAR = '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="5" fill="none" stroke="currentColor" stroke-width="2.6" stroke-dasharray="1.9 1.6"/><circle cx="8" cy="8" r="3.4" fill="none" stroke="currentColor" stroke-width="2"/></svg>';
  const SKINS = [['stone', 'Stone'], ['classic', 'Classic'], ['terminal', 'Terminal']];
  const MODES = [['ledger', 'Ledger'], ['gob', 'Goblinomics']];
  const LOGO = '<button class="logo" title="Goblinomics switch"><img src="goblinomics.png" alt="Goblinomics"></button>';

  function fit(win) {
    const t = win.querySelector('.tabs'), menu = win.querySelector('.moremenu');
    const items = [...t.querySelectorAll(':scope > .tab')], more = t.querySelector(':scope > .more');
    items.forEach(i => i.hidden = false); more.hidden = true;
    const last = () => items.filter(i => !i.hidden).pop();
    const fits = () => { const l = last(); return !l || l.offsetLeft + l.offsetWidth + (more.hidden ? 0 : more.offsetWidth + 8) <= t.clientWidth; };
    if (!fits()) { more.hidden = false; while (!fits()) last().hidden = true; }
    menu.innerHTML = items.filter(i => i.hidden).map(i => `<button data-tab="${i.dataset.tab}">${LABEL[i.dataset.tab]}</button>`).join('');
    menu.hidden = true; markActive(win);
  }
  function markActive(win) {
    const cur = win.dataset.cur;
    win.querySelectorAll('[data-tab]').forEach(e => e.classList.toggle('on', e.dataset.tab === cur));
    win.querySelectorAll('.more').forEach(m => m.classList.toggle('on', !!win.querySelector('.moremenu [data-tab="' + cur + '"]')));
  }

  const VARIANTS = [['0-today.html', 'Today'], ['a-columns.html', 'A'], ['b-table.html', 'B'], ['c-grid.html', 'C'], ['d-summary.html', 'D']];

  // cfg: { id, title, init: {}, render(ctl) -> html of the Bags page, act(name, el, ctl) -> true when the page needs a redraw }
  function start(cfg) {
    const q = {}; location.hash.slice(1).split('&').forEach(p => { const [k, v] = p.split('='); if (k) q[k] = v == null ? true : v; });
    const ctl = { s: Object.assign({ collapsed: new Set() }, cfg.init), mode: q.mode === 'gob' ? 'gob' : 'ledger', skin: SKINS.some(s => s[0] === q.skin) ? q.skin : 'stone', narrow: !!q.narrow, cur: 'bags' };
    const chrome = document.getElementById('chrome'), root = document.getElementById('root');
    const seg = (name, list, cur) => `<span class="seg" data-seg="${name}"><b>${name === 'mode' ? 'Mode' : 'Skin'}</b>${list.map(x => `<button data-v="${x[0]}" class="${x[0] === cur ? 'on' : ''}">${x[1]}</button>`).join('')}</span>`;
    chrome.innerHTML = `<a class="back" href="./">&larr; bag-views</a><h1>${esc(cfg.title)}</h1>
      ${seg('mode', MODES, ctl.mode)}${seg('skin', SKINS, ctl.skin)}
      <label class="tog"><input type="checkbox" id="narrow"> Narrow (520x470)</label>
      <nav class="sw">${VARIANTS.map(v => `<a href="${v[0]}" class="${v[0].startsWith(cfg.id) ? 'on' : ''}">${v[1]}</a>`).join('')}</nav>`;
    root.innerHTML = `<div class="win"><div class="portrait">${LOGO}</div><div class="plaque">Forever Auctionator Ledger - <span class="ttl"></span></div>
      <div class="titlebar"><span class="ttltext">Forever Auctionator Ledger - <span class="ttl"></span></span><span class="tb-sp"></span><button class="gear" title="Settings">${GEAR}</button><button class="xbtn" title="Close">x</button></div>
      <div class="navrow"><div class="tabs"></div><div class="rng"></div></div>
      <div class="page"></div><div class="moremenu" hidden></div><div class="tip" hidden></div></div>`;
    const win = root.firstElementChild, page = win.querySelector('.page'), tabs = win.querySelector('.tabs'), menu = win.querySelector('.moremenu'), tip = win.querySelector('.tip'), rng = win.querySelector('.rng');
    ctl.win = win;

    const sync = () => {
      const p = []; if (ctl.narrow) p.push('narrow'); if (ctl.skin !== 'stone') p.push('skin=' + ctl.skin); if (ctl.mode !== 'ledger') p.push('mode=' + ctl.mode);
      const h = p.length ? '#' + p.join('&') : '';
      history.replaceState(null, '', location.pathname + location.search + h);
      chrome.querySelectorAll('.sw a').forEach(a => a.setAttribute('href', a.getAttribute('href').split('#')[0] + h));
    };
    const drawNav = () => {
      tabs.innerHTML = NAV[ctl.mode].map(id => `<button class="tab" data-tab="${id}">${LABEL[id]}</button>`).join('') + '<button class="more" hidden>More</button>';
      rng.innerHTML = '<button class="rbtn opt">1d</button><button class="rbtn opt">7d</button><button class="rbtn opt">All</button><button class="rbtn on">More</button><button class="rbtn flt">Filters</button>';
    };
    ctl.refresh = () => {
      const keep = [...page.querySelectorAll('[data-scroll]')].map(e => e.scrollTop);
      if (ctl.cur === 'bags') page.innerHTML = cfg.render(ctl);
      else page.innerHTML = `<div class="stub"><h2>${LABEL[ctl.cur]}</h2><p>This page is not part of the mockup and stays as it is today.</p><button class="btn" data-tab="bags">Open Bags</button></div>`;
      [...page.querySelectorAll('[data-scroll]')].forEach((e, i) => { if (keep[i]) e.scrollTop = keep[i]; });
      tip.hidden = true;
    };
    ctl.go = id => {
      ctl.cur = win.dataset.cur = id;
      win.querySelectorAll('.ttl').forEach(t => t.textContent = LABEL[id]);
      win.classList.toggle('norange', id === 'bags'); // Bags has no range and no Filters
      ctl.refresh(); fit(win);
    };
    const apply = () => {
      win.dataset.skin = ctl.skin; win.dataset.mode = ctl.mode; win.classList.toggle('narrow', ctl.narrow);
      win.querySelector('.logo').title = 'Goblinomics switch (' + (ctl.mode === 'gob' ? 'on' : 'off') + ')';
      chrome.querySelectorAll('[data-seg=mode] button').forEach(b => b.classList.toggle('on', b.dataset.v === ctl.mode));
      chrome.querySelectorAll('[data-seg=skin] button').forEach(b => b.classList.toggle('on', b.dataset.v === ctl.skin));
      document.getElementById('narrow').checked = ctl.narrow;
      document.querySelectorAll('[data-narrow-note]').forEach(n => n.classList.toggle('active', ctl.narrow));
      sync(); fit(win);
    };
    const setMode = m => { if (m === ctl.mode) return; ctl.mode = m; drawNav(); if (!NAV[m].includes(ctl.cur)) ctl.cur = 'bags'; apply(); ctl.go(ctl.cur); };

    chrome.addEventListener('click', e => {
      const b = e.target.closest('[data-seg] button'); if (!b) return;
      if (b.parentNode.dataset.seg === 'mode') setMode(b.dataset.v); else { ctl.skin = b.dataset.v; apply(); }
    });
    document.getElementById('narrow').addEventListener('change', e => { ctl.narrow = e.target.checked; apply(); ctl.refresh(); });

    win.addEventListener('click', e => {
      const t = e.target;
      if (t.closest('.logo')) { setMode(ctl.mode === 'gob' ? 'ledger' : 'gob'); return; }
      const more = t.closest('.more');
      if (more) { const r = more.getBoundingClientRect(), w = win.getBoundingClientRect(); menu.style.left = (r.left - w.left - 2) + 'px'; menu.style.top = (r.bottom - w.top + 2) + 'px'; menu.hidden = !menu.hidden; return; }
      menu.hidden = true;
      const tab = t.closest('[data-tab]'); if (tab) { ctl.go(tab.dataset.tab); return; }
      const act = t.closest('[data-act]');
      if (act && cfg.act && cfg.act(act.dataset.act, act, ctl)) ctl.refresh();
    });
    document.addEventListener('click', e => { if (!win.contains(e.target)) menu.hidden = true; });
    win.addEventListener('mousemove', e => {
      const el = e.target.closest('[data-item],[data-skip]');
      if (!el) { tip.hidden = true; return; }
      if (el.dataset.skip) tip.innerHTML = `<div class="tname">${el.dataset.name || 'Skipped item'}</div><div class="tsub">${el.dataset.skip === 'quest' ? 'Quest item' : 'Soulbound'}, skipped: it cannot be sold.</div>`;
      else tip.innerHTML = tipHTML(ITEMS[+el.dataset.item]);
      tip.hidden = false;
      const w = win.getBoundingClientRect(); let x = e.clientX - w.left + 14, y = e.clientY - w.top + 14;
      if (x + tip.offsetWidth > w.width - 4) x = e.clientX - w.left - tip.offsetWidth - 12;
      if (y + tip.offsetHeight > w.height - 4) y = w.height - tip.offsetHeight - 4;
      tip.style.left = Math.max(4, x) + 'px'; tip.style.top = Math.max(4, y) + 'px';
    });
    win.addEventListener('mouseleave', () => { tip.hidden = true; });
    win.addEventListener('focusin', e => { // keyboard: the same tooltip beside the focused slot
      const el = e.target.closest('[data-item]'); if (!el || !e.target.matches(':focus-visible')) return;
      tip.innerHTML = tipHTML(ITEMS[+el.dataset.item]); tip.hidden = false;
      const w = win.getBoundingClientRect(), r = el.getBoundingClientRect();
      tip.style.left = Math.min(r.right - w.left + 6, w.width - tip.offsetWidth - 4) + 'px'; tip.style.top = Math.min(r.top - w.top, w.height - tip.offsetHeight - 4) + 'px';
    });
    win.addEventListener('focusout', () => { tip.hidden = true; });

    window.addEventListener('hashchange', () => location.reload());
    drawNav(); apply(); ctl.go('bags');
    return ctl;
  }

  return { start, esc, ITEMS, G, WAYS, WAY, GRAND, UNITS, TYPES, SKIPPED, share, flatWay, groupTypes, byTotal, money, icon, nameHTML, pill, itemRow, chev, skipNote, headLine, tipHTML, LABEL };
})();
