/* Setup mockups: shared data, state, step content and the mockup bar. Each variant page sets `App` with
   render(), restart(), answered(kind), finish(), back() and optionally go(step), then calls boot(variant). */
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];

const PROFILE = 'Alt crafting';
const STOPS = [['mode', 'Mode'], ['alts', 'Alts'], ['addons', 'Add-ons'], ['data', 'Data'], ['done', 'Start']];
const CHARS = [
	['aldric', 'Aldric', 'Level 60 Warrior', 'Stonehand', true],
	['brynna', 'Brynna', 'Level 14 Mage', 'Stonehand'],
	['cassiel', 'Cassiel', 'Level 42 Priest', 'Stonehand'],
	['dunmar', 'Dunmar', 'Level 35 Rogue', 'Stonehand'],
	['elowen', 'Elowen', 'Level 60 Druid', 'Stonehand'],
	['none', 'Not yet', 'Pick one later', 'in Settings'],
];
const MODES = { ledger: 'Ledger', gob: 'Goblinomics' };
const USUAL = { mode: 'ledger', ah: 'none', de: 'none' };
const ON_USUAL = { journalator: true, posting: true, mastercraft: true, bags: true };

const S = { scen: 'fresh', found: 'all', picks: {}, on: { ...ON_USUAL }, tsm: false };
function resetState() { S.picks = {}; S.on = { ...ON_USUAL }; S.tsm = false; }
function useUsual() { S.picks = { ...USUAL, ...S.picks }; }
const fresh = () => S.scen === 'fresh';
const allFound = () => S.found === 'all';
const charName = (id) => { const c = CHARS.find((x) => x[0] === id); return id === 'none' ? 'Not yet' : c[1] + (c[4] ? ' (this character)' : ''); };

/* ----- text per step and scenario ----- */
const TXT = {
	who: () => (fresh() ? '<b>Setup</b> · first run' : `Setting up profile <b>${PROFILE}</b>`),
	skip: () => (fresh() ? 'Skip setup: Ledger mode and the usual settings. /fal setup opens it again.' : `Skip setup: profile ${PROFILE} keeps the usual settings.`),
	mode: () => (fresh()
		? ['Welcome to Forever Auctionator Ledger', 'How should the window work? Click one.']
		: [`Setting up profile ${PROFILE}`, 'Records and prices are shared by every profile. Only the settings here are new. Click one.']),
	alts: () => ['Alts for this profile', fresh() ? 'The characters the ledger has seen on this account. Click one in each row.' : `Which alts ${PROFILE} mails to. Click one in each row.`],
	addons: () => ['Add-ons', allFound() ? 'Add-ons the Ledger keeps reading from. Lit ones are on; click to switch.' : 'Only Auctionator was found on this account.'],
	data: () => ['Past records', allFound() ? 'One-time imports into the Ledger. They run when you finish setup. Lit ones are on; click to switch.' : 'One-time imports into the Ledger. They run when you finish setup. Journalator was not found.'],
	done: () => ["You're set", fresh() ? 'Every pick works now, no reload.' : `Profile ${PROFILE} is ready. Records and prices are the same as on your other profiles.`],
};
const head = (step, cls = '') => { const [h, s] = TXT[step](); return `<h1 class="${cls}">${h}</h1><p class="sub">${s}</p>`; };

/* ----- step 1: mode cards ----- */
const LEDGER_TABS = ['Ledger', 'Activity', 'Market', 'Stats'];
const GOB_TABS = ['Home', 'Market', 'Activity', 'Sniper', 'Restock', 'Crafts', 'Disenchant', 'Vendor', 'Bags', 'Stats'];
const nav = (tabs) => `<div class="mnav">${tabs.map((t, i) => `<span class="${i ? '' : 'sel'}">${t}</span>`).join('')}</div>`;
const ledgerPic = () => `<div class="pic">${nav(LEDGER_TABS)}
	<div class="kpi">Profit this week <b>1,284<i class="coin"></i></b><span class="pos">+212 today</span></div>
	<svg viewBox="0 0 300 46" preserveAspectRatio="none"><path d="M0 40 L30 36 L60 38 L90 30 L120 31 L150 24 L180 26 L210 17 L240 19 L270 10 L300 6 L300 46 L0 46Z" fill="#f2c94c16"/><polyline points="0,40 30,36 60,38 90,30 120,31 150,24 180,26 210,17 240,19 270,10 300,6" fill="none" stroke="#f2c94c" stroke-width="2" vector-effect="non-scaling-stroke"/></svg></div>`;
const gobPic = () => `<div class="pic">${nav(GOB_TABS)}<div class="buys">
	<div><span class="n">1</span><span class="it">Large Brilliant Shard ×6</span><span class="gp">+38<i class="coin"></i></span></div>
	<div><span class="n">2</span><span class="it g">Mageweave Cloth ×40</span><span class="gp">+21<i class="coin"></i></span></div>
	<div><span class="n">3</span><span class="it g">Elixir of the Mongoose ×5</span><span class="gp">+17<i class="coin"></i></span></div></div></div>`;
function modeCards(compact) {
	return `<div class="picks two">
		<button class="pick" data-pick="mode" data-value="ledger"><span class="key kbd">1</span>${ledgerPic()}
			<h2>Ledger <span class="badge">Most players</span></h2>
			<p>A record of your auction house gold.</p>
			${compact ? '' : '<ul><li>What you sold, bought, posted and lost</li><li>Gold from mail</li><li>Profit per item</li></ul>'}</button>
		<button class="pick" data-pick="mode" data-value="gob"><span class="key kbd">2</span>${gobPic()}
			<h2>Goblinomics</h2>
			<p>The Ledger plus gold-making tools.</p>
			${compact ? '' : '<ul><li>Price advice for what you post</li><li>What to buy, craft and disenchant</li><li>Sniper, restock and vendor lists</li></ul>'}</button>
	</div>
	<p class="note">Switch any time with the goblin logo on the window.</p>`;
}

/* ----- step 2: alts ----- */
function altsBlock() {
	const q = (id, label) => `<div class="q" data-q="${id}"><div class="qh"><b>${label}</b><span class="ans"></span></div><div class="chips">
		${CHARS.map(([cid, name, sub, realm, you], i) => `<button class="chip ${cid === 'none' ? 'none' : ''}" data-q="${id}" data-v="${cid}"${you ? ' title="This character"' : ''}><span class="kbd">${i + 1}</span><b>${name}${you ? ' <em class="you">you</em>' : ''}</b><small>${sub}</small><small>${realm}</small></button>`).join('')}
	</div></div>`;
	return `${q('ah', 'Who sells on the auction house?')}${q('de', 'Who disenchants?')}`;
}
const altsHow = () => (allFound()
	? 'At the mailbox, items in your BetterBags Auction category are offered for mail to the AH alt, Disenchant ones to the disenchanter (the mail helper, Settings > Mail helper).'
	: "At the mailbox, items to sell are offered for mail to the AH alt, items to disenchant to the disenchanter. With no bag add-on, the Ledger's sell advice decides which (the mail helper, Settings > Mail helper).");
function paintAlts(root = document) {
	let next = false;
	$$('.q', root).forEach((q) => {
		const v = S.picks[q.dataset.q];
		q.classList.toggle('answered', !!v);
		q.classList.toggle('next', !v && !next);
		if (!v) next = true;
		$$('.chip', q).forEach((c) => c.classList.toggle('chosen', c.dataset.v === v));
		$('.ans', q).textContent = v ? `✓ ${charName(v)}` : '';
	});
	$$('[data-act="alts-go"]', root).forEach((b) => (b.disabled = !(S.picks.ah && S.picks.de)));
}

/* ----- step 3: add-ons (live links) and step 4: data (one-time imports) ----- */
const AUC_TILE = '<div class="tile on fixed"><span class="st">FOUND</span><div class="top"><span class="ic">Au</span><b>Auctionator</b></div><small>Required. Prices, price history and shopping lists.</small><span class="cnt">Scan from today, 21,904 prices</span></div>';
const ADDONS = [
	['mastercraft', 'Mc', 'Mastercraft', 'Known recipes and material costs for Crafts.', '138 recipes on 3 characters'],
	['bags', 'BB', 'BetterBags', 'Its Auction and Disenchant categories feed the mail helper.', 'Auction: 14 items · Disenchant: 9'],
];
const IMPORTS = [
	['journalator', 'Jo', 'Journalator', 'Its auction history: sales, buys and failed auctions.', '2,418 sales and buys'],
	['posting', 'Ap', 'Posting history', 'The posts Auctionator remembers, as past postings.', '640 past posts'],
];
const switchTile = ([id, ic, name, desc, cnt]) => `<button class="tile ${S.on[id] ? 'on' : ''}" data-tile="${id}" aria-pressed="${!!S.on[id]}"><span class="st">${S.on[id] ? 'ON' : 'OFF'}</span><div class="top"><span class="ic">${ic}</span><b>${name}</b></div><small>${desc}</small><span class="cnt">${cnt}</span></button>`;
const absentTile = ([, ic, name, desc]) => `<div class="tile absent"><span class="st">NOT INSTALLED</span><div class="top"><span class="ic">${ic}</span><b>${name}</b></div><small>${desc}</small></div>`;
const tsmTile = () => `<div class="tile ${S.tsm ? 'on' : ''}" data-tsm><span class="st">${S.tsm ? 'READY' : 'NOT YET'}</span><div class="top"><span class="ic">TSM</span><b>TSM Accounting</b></div><small>Paste a TSM Accounting CSV export. TSM itself is not needed.</small>
	<div class="act"><button class="btn small" data-act="tsm">${S.tsm ? 'Paste again...' : 'Paste CSV...'}</button>${S.tsm ? '<span class="cnt" style="margin:0">186 sales and buys</span>' : ''}</div></div>`;
function addonTiles() {
	const tiles = ADDONS.map(allFound() ? switchTile : absentTile).join('');
	const note = allFound() ? 'Switching one off stops reading it; nothing is deleted.' : 'Mastercraft and a bag add-on are picked up when installed. Settings > Integrations.';
	return `<div class="tiles-wrap" data-k="addons"><div class="tiles">${AUC_TILE}${tiles}</div><p class="note">${note}</p></div>`;
}
function dataTiles() {
	const jo = allFound() ? switchTile(IMPORTS[0]) : absentTile(IMPORTS[0]);
	return `<div class="tiles-wrap" data-k="data"><div class="tiles">${jo}${switchTile(IMPORTS[1])}${tsmTile()}</div><p class="note">Settings > Integrations can undo the last import.</p></div>`;
}
function repaintTiles() { $$('.tiles-wrap').forEach((t) => (t.outerHTML = t.dataset.k === 'data' ? dataTiles() : addonTiles())); }

/* ----- step 4: summary ----- */
function importsText() {
	const list = [];
	if (allFound() && S.on.journalator) list.push('Journalator');
	if (S.on.posting) list.push('posting history');
	if (S.tsm) list.push('TSM CSV');
	const s = list.join(', ');
	return s ? s[0].toUpperCase() + s.slice(1) : 'None';
}
function addonsText() {
	const list = ['Auctionator'];
	if (allFound() && S.on.mastercraft) list.push('Mastercraft');
	if (allFound() && S.on.bags) list.push('BetterBags');
	return list.join(', ');
}
function summaryRows(change = true) {
	const all = { ...USUAL, ...S.picks };
	const rows = [['Mode', MODES[all.mode], 'mode'], ['AH alt', charName(all.ah), 'alts'], ['Disenchanter', charName(all.de), 'alts'], ['Add-ons', addonsText(), 'addons'], ['Imports', importsText(), 'data']];
	return `<div class="rows">${rows.map(([k, v, s]) => `<div class="row"><span class="k">${k}</span><span class="v">${v}</span>${change ? `<button class="btn link" data-go="${s}">Change</button>` : ''}</div>`).join('')}</div>`;
}
const openLabel = () => (({ ...USUAL, ...S.picks }).mode === 'gob' ? 'Open Goblinomics Home' : 'Open the Ledger');
const openButton = () => `<button class="btn big" data-act="open">${openLabel()}</button>`;
const laterLine = () => '<div class="later"><span>Every option is in Settings</span><span>·</span><span><code>/fal setup</code> opens this again</span><span>·</span><span>Settings > Profiles has Run setup again</span></div>';

/* ----- stops ----- */
const stopsHTML = () => STOPS.map(([id, name], i) => `${i ? '<em></em>' : ''}<span data-s="${id}"><i></i>${name}</span>`).join('');
function paintStops(at, done) {
	const i = STOPS.findIndex((s) => s[0] === at);
	$$('.stops span').forEach((s) => {
		const j = STOPS.findIndex((x) => x[0] === s.dataset.s);
		const d = done ? done(s.dataset.s) : j < i;
		s.className = j === i ? 'now' : d ? 'done' : '';
	});
}

/* ----- the mockup bar ----- */
function barHTML(v) {
	const link = (id, href, name) => `<a class="v ${v === id ? 'on' : ''}" href="${href}">${name}</a>`;
	return `<a class="back" href="/sandbox/">&larr; sandbox</a><b>Setup</b>
		${link('o', './', 'Overview')}${link('a', 'a.html', 'A · Wizard')}${link('b', 'b.html', 'B · One page')}${link('c', 'c.html', 'C · Popups')}
		<span class="grow"></span>
		<span class="lab">When</span><span class="seg"><button data-scen="fresh">Fresh install</button><button data-scen="profile">New profile</button></span>
		<span class="lab">Add-ons found</span><span class="seg"><button data-found="all">All</button><button data-found="auc">Only Auctionator</button></span>
		<button data-act="restart">Restart</button>`;
}
function paintBar() {
	$$('[data-scen]').forEach((b) => b.classList.toggle('on', b.dataset.scen === S.scen));
	$$('[data-found]').forEach((b) => b.classList.toggle('on', b.dataset.found === S.found));
}

/* ----- toast and the TSM paste dialog ----- */
function toast(t) {
	const el = $('#toast'); el.textContent = t; el.classList.add('on');
	clearTimeout(toast.t); toast.t = setTimeout(() => el.classList.remove('on'), 2800);
}
function openPaste() {
	$('#modal').classList.add('on');
	$('#modal textarea').focus();
}
function closePaste() { $('#modal').classList.remove('on'); }
const extras = () => `<div class="toast" id="toast" role="status"></div>
	<div class="modal-bg" id="modal"><div class="modal" role="dialog" aria-label="Paste a TSM Accounting export">
		<h3>Paste a TSM Accounting export</h3>
		<p>In TSM: Accounting, Export, copy the CSV, then paste it here.</p>
		<textarea spellcheck="false">itemString,itemName,stackSize,quantity,price,otherPlayer,player,time,source
i:14047,Runecloth,20,40,1800,Merchant,Aldric,1764892800,Auction
i:8153,Wildvine,1,6,2450,Merchant,Brynna,1764806400,Auction
...</textarea>
		<div class="acts"><button class="btn" data-act="paste-cancel">Cancel</button><button class="btn primary" data-act="paste-ok">Import 186 rows</button></div>
	</div></div>`;

/* ----- one set of handlers for every variant ----- */
function skip() { toast(fresh() ? 'Setup skipped: Ledger mode and the usual settings' : `Setup skipped: ${PROFILE} keeps the usual settings`); }
document.addEventListener('click', (e) => {
	const t = e.target;
	const pick = t.closest('.pick[data-pick]');
	if (pick) {
		S.picks[pick.dataset.pick] = pick.dataset.value;
		$$(`.pick[data-pick="${pick.dataset.pick}"]`).forEach((p) => p.classList.toggle('chosen', p === pick));
		clearTimeout(App.t); App.t = setTimeout(() => App.answered(pick.dataset.pick), 220);
		return;
	}
	const chip = t.closest('.chip');
	if (chip) { S.picks[chip.dataset.q] = chip.dataset.v; paintAlts(); App.chip?.(chip.dataset.q); return; }
	const tile = t.closest('.tile[data-tile]');
	if (tile) { S.on[tile.dataset.tile] = !S.on[tile.dataset.tile]; repaintTiles(); $(`.tile[data-tile="${tile.dataset.tile}"]`)?.focus(); return; }
	const go = t.closest('[data-go]');
	if (go) { App.go(go.dataset.go); return; }
	const sc = t.closest('[data-scen]');
	if (sc) { S.scen = sc.dataset.scen; paintBar(); App.render(); return; }
	const fd = t.closest('[data-found]');
	if (fd) { S.found = fd.dataset.found; paintBar(); App.render(); return; }
	const act = t.closest('[data-act]')?.dataset.act;
	if (!act) return;
	if (act === 'restart') { resetState(); App.restart(); }
	else if (act === 'alts-go') App.answered('alts');
	else if (act === 'addons-go') App.answered('addons');
	else if (act === 'data-go') App.answered('data');
	else if (act === 'usual') { useUsual(); App.finish(); }
	else if (act === 'back') App.back();
	else if (act === 'skip') skip();
	else if (act === 'open') toast(`Setup closes and ${openLabel() === 'Open the Ledger' ? 'the Ledger opens on its Ledger tab' : 'Goblinomics opens on Home'}`);
	else if (act === 'tsm') openPaste();
	else if (act === 'paste-cancel') closePaste();
	else if (act === 'paste-ok') { S.tsm = true; closePaste(); repaintTiles(); toast('186 sales and buys from TSM ready to import'); }
});
document.addEventListener('keydown', (e) => {
	if (e.metaKey || e.ctrlKey || e.altKey) return;
	if ($('#modal').classList.contains('on')) { if (e.key === 'Escape') closePaste(); return; }
	if (e.key === 'Escape') { skip(); return; }
	const n = Number(e.key);
	if (!n) return;
	const cards = $$('.live .pick');
	if (cards.length) { cards[n - 1]?.click(); return; }
	const qs = $$('.live .q');
	const q = $('.live .q.next') || (qs.length === 1 ? qs[0] : null);
	if (q) $$('.chip', q)[n - 1]?.click();
});

function boot(v) {
	const p = new URLSearchParams(location.search);
	if (p.get('scen') === 'profile') S.scen = 'profile';
	if (p.get('found') === 'auc') S.found = 'auc';
	$('.bar').innerHTML = barHTML(v);
	$('.stops').innerHTML = stopsHTML();
	document.body.insertAdjacentHTML('beforeend', extras());
	paintBar();
	App.restart();
}
