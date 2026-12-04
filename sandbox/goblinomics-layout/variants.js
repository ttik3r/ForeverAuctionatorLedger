/* The four layouts. Each builds only the navigation chrome; pages come from gob.js. */
const GobVariants = (() => {
  const { mount, tabBtn, rangeHTML, pageBlock, svgIcon, LABEL } = Gob;
  const moreBtn = '<button class="more" hidden>More &#9662;</button>';
  const navrow = inner => `<div class="navrow">${inner}${rangeHTML()}</div>${pageBlock}`;

  // A: one row, two groups
  function A(root) {
    const trade = ['plan', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags'], ledger = ['ledger', 'activity', 'market', 'stats'];
    return mount(root, { start: 'plan', sel: 0,
      body: navrow(`<div class="tabs">${trade.map(tabBtn).join('')}<span class="div"></span>${ledger.map(tabBtn).join('')}${moreBtn}</div>`) });
  }

  // B: [Trade | Ledger] segmented switch, tabs belong to the section, last tab per section remembered
  function B(root) {
    const SEC = { trade: ['plan', 'market', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags'], ledger: ['ledger', 'activity', 'stats'] };
    const last = { trade: 'plan', ledger: 'ledger' };
    let sec = 'trade';
    const tabsHTML = () => SEC[sec].map(tabBtn).join('') + moreBtn;
    const memo = () => document.getElementById('memo') && (document.getElementById('memo').textContent = `Remembered: Trade → ${LABEL[last.trade]}, Ledger → ${LABEL[last.ledger]}`);
    const ctl = mount(root, { start: 'plan', sel: 0,
      body: navrow(`<div class="seg"><button data-sec="trade">Trade</button><button data-sec="ledger">Ledger</button></div><span class="seg-gap"></span><div class="tabs">${tabsHTML()}</div>`),
      onClick(e, c) {
        const b = e.target.closest('[data-sec]'); if (!b || b.dataset.sec === sec) return !!b;
        sec = b.dataset.sec; c.win.querySelector('.tabs').innerHTML = tabsHTML(); c.go(last[sec]); return true;
      },
      onGo(c) {
        if (SEC[sec].includes(c.cur)) last[sec] = c.cur;
        else { sec = SEC.trade.includes(c.cur) ? 'trade' : 'ledger'; c.win.querySelector('.tabs').innerHTML = tabsHTML(); last[sec] = c.cur; }
        c.win.querySelectorAll('[data-sec]').forEach(x => x.classList.toggle('on', x.dataset.sec === sec));
        memo();
      } });
    return ctl;
  }

  // C: sidebar with two headed groups; narrow collapses it to an icon rail
  function C(root) {
    const G = [['Trade', ['plan', 'market', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags']], ['Ledger', ['overview', 'activity', 'stats']]];
    const item = id => `<button class="sitem" data-tab="${id}" data-tip="${LABEL[id]}" title="${LABEL[id]}">${svgIcon(id)}<span>${LABEL[id]}</span></button>`;
    return mount(root, { start: 'plan', sel: 0,
      body: `<div class="cbody"><nav class="side">${G.map((g, i) => `<div class="ghead${i ? '' : ' first'}">${g[0].toUpperCase()}</div>${g[1].map(item).join('')}`).join('')}</nav>
        <div class="cmain"><div class="ctop"><h2></h2>${rangeHTML()}</div>${pageBlock}</div></div>`,
      onGo(c) { c.win.querySelector('.ctop h2').textContent = LABEL[c.cur]; } });
  }

  // D: Plan becomes Home (KPIs + actions, inspector shows recent activity when nothing is selected)
  function D(root) {
    const t = ['home', 'market', 'activity', 'sniper', 'restock', 'crafts', 'disenchant', 'vendor', 'bags', 'stats'];
    return mount(root, { start: 'home', sel: null,
      body: navrow(`<div class="tabs">${t.map(tabBtn).join('')}${moreBtn}</div>`) });
  }

  return { A, B, C, D };
})();
