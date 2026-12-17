// The release test's browser stage: the playground page (Lua 5.4 in wasmoon, painted on a canvas) as a player uses it.
// Per skin (a fresh page each), in Ledger and Goblinomics mode, at the default window and Normal text, at the smallest
// window with Large text and at the largest window the screen allows with Smaller text, it opens every page by its slash
// command (typed in the playground's slash box) or by clicking the nav, the cog and the Help button on the canvas, checks
// the window really landed on that page, and only then screenshots the canvas. At each of those settings it also opens the
// Auction House (the radio button) and clicks through the Ledger panel's tabs and its Open Ledger tab.
// A command or click that does nothing is a problem and takes no screenshot. Problems, Lua errors, JS page errors and
// missing-API warnings other than the one documented below all count in "errors".
// scripts/release-test.sh opens the page as /playground/#<absolute screenshot folder> and runs this file:
//   playwright-cli run-code --filename=tests/release/browser.js
// Returns { skins: [{ skin, status, errors, warns, shots, problems, ... }], shots, warns, errors }.
async page => {
  const url = new URL(page.url());
  const BASE = url.origin;
  const OUT = decodeURIComponent(url.hash.slice(1)).replace(/\/+$/, '');
  if (!OUT) throw new Error('open the playground as /playground/#<screenshot folder>');
  const SKINS = ['stone', 'blizzard', 'classicdark', 'terminal', 'ellesmere'];
  const W = 1280, H = 800; // the playground's screen, in the units the Lua side clicks in
  const MIN_W = 840, MIN_H = 498; // the window's smallest size (UI/Window.lua)
  // The mock has no AuctionHouseFrameDisplayModeTabTemplate (the Blizzard tab template under the Auction House); the Ledger
  // panel's "Open Ledger" tab falls back to PanelTabButtonTemplate. The one warning the stage accepts, and only once the
  // Auction House has been opened.
  const KNOWN_WARN = 'missing template: AuctionHouseFrameDisplayModeTabTemplate';
  const LEDGER_TABS = ['ledger', 'activity', 'market', 'bags', 'stats'];
  const TRADE_TABS = ['ledger', 'activity', 'plan', 'market', 'snipe', 'crafts', 'de', 'vendor', 'crates', 'bags', 'stats'];
  const TOOLS = new Set(['plan', 'snipe', 'crafts', 'de', 'vendor', 'crates']); // pages of the one Goldmaking page
  // slash command -> what the window must show afterwards ({ gold } is the Goldmaking tool)
  const LEDGER_SLASH = [['ledger', { page: 'ledger' }], ['activity', { page: 'activity' }], ['market', { page: 'market' }],
    ['bags', { page: 'bags' }], ['stats', { page: 'stats' }], ['help', { page: 'help' }], ['options', { page: 'settings' }]];
  const GOBLIN_SLASH = [['ledger', { page: 'ledger' }], ['activity', { page: 'activity' }], ['plan', { page: 'goldmaking', gold: 'plan' }],
    ['market', { page: 'market' }], ['bags', { page: 'bags' }], ['stats', { page: 'stats' }], ['help', { page: 'help' }],
    ['options', { page: 'settings' }]];
  const GOBLIN_CLICKED_ONLY = ['snipe', 'crafts', 'de', 'vendor', 'crates']; // pages with no honest slash command of their own

  const TEXT_OF = { default: 'normal', min: 'large', max: 'smaller' }; // the text size each window setting is run with
  const jsErrors = [];
  const onPageError = e => jsErrors.push('page error: ' + (e && e.message || e));
  const onConsole = m => { if (m.type() === 'error' && !/Failed to load resource/.test(m.text())) jsErrors.push('console: ' + m.text()); };
  page.on('pageerror', onPageError);
  page.on('console', onConsole);
  page.setDefaultTimeout(30000);
  await page.setViewportSize({ width: 1600, height: 1000 });

  // ---- the Lua side: finds a control, says where a click on it lands, reads what the window shows -----------------------
  const HELPERS = `
local A = FAL
local function win() return A.UI.GetWindow() end
local function view() local w = win(); return w and w.view end
local function under(f, anc) while f do if f == anc then return true end; f = f._parent end; return false end
local function plain(s) return ((tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))) end
local function isButton(f) return f._cname == "Button" or f._cname == "DropdownButton" end
local function byText(label, root)
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._mouse and isButton(f) and (not root or under(f, root)) and plain(f:GetText()) == label then return f end
  end
end
local function resolve(spec)
  local kind, arg = spec:match("^(%w+):?(.*)$")
  local v = view()
  local set = v and v.pages.settings
  if kind == "tab" then return v.tabs[arg]
  elseif kind == "trade" then return v.tradeTabs[arg]
  elseif kind == "gear" then return v.gear
  elseif kind == "help" then return v.helpBtn
  elseif kind == "more" then return v.tradeFlow.more
  elseif kind == "grip" then return win().grip
  elseif kind == "srow" then return set and set.rows[arg]
  elseif kind == "stab" then local g, t = arg:match("^(.-)/(.*)$"); return set and set.tabRows[g] and set.tabRows[g][t]
  elseif kind == "ctl" then local k = set and set.keys[arg]; return k and k.control
  elseif kind == "scroll" then return set and set.scroll
  elseif kind == "text" then return byText(arg, set and set.frame)
  elseif kind == "menu" then
    if PG.menu and PG.menu:IsShown() then
      for _, r in ipairs(PG.menu._rows) do if r:IsShown() and plain(r.txt:GetText()) == arg then return r end end
    end
  elseif kind == "ahtab" then
    local p = A.UI.AHPanelFrame()
    for _, t in ipairs(p and p.tabs or {}) do if t.key == arg then return t end end
  elseif kind == "ahopen" then local p = A.UI.AHPanelFrame(); return p and p.open
  end
end
-- where (screen units) a click on the control lands, and whether it would reach the control and not something over it
function FALB_pt(spec)
  local ok, f = pcall(resolve, spec)
  if not ok or not f then return PG.json({ ok = false, why = "no such control" }) end
  PG.tick(0)
  if not f:IsVisible() then return PG.json({ ok = false, why = "not visible" }) end
  local x, y = f:GetCenter()
  if not x then return PG.json({ ok = false, why = "no position" }) end
  local sx, sy = x, PG.SH - y
  local hit = PG.hit(x, y)
  if not (hit and under(hit, f)) then return PG.json({ ok = false, why = "covered or scrolled out of view" }) end
  return PG.json({ ok = true, x = sx, y = sy })
end
function FALB_version() return PG.version end
function FALB_sv() local v = view(); local s = v and v.pages.settings and v.pages.settings.scroll; return s and s:GetVerticalScroll() or -1 end
function FALB_state()
  local w, v, S = win(), view(), A.UI.Skin
  local panel, tab = A.UI.AHPanelFrame(), nil
  if panel then for _, t in ipairs(panel.tabs) do if t.sel:IsShown() then tab = t.key end end end
  local texts = 0
  for _, p in ipairs(PG.drawList(true)) do if p.k == "t" then texts = texts + 1 end end
  local gp = v and v.pages.goldmaking
  return PG.json({
    pro = A.Mode.Pro() == true, shown = (w and w:IsShown()) == true, page = v and v.page, trade = v and v.trade,
    gold = gp and A.UI.GoldMode(gp), title = w and w.titleText, section = v and v.pages.settings and v.pages.settings.section,
    lookOpen = v and v.pages.settings and v.pages.settings.cards.look and v.pages.settings.cards.look.frame:IsVisible() or false,
    w = w and w:GetWidth(), h = w and w:GetHeight(), skin = S.theme.name, saved = A.DB.Get().settings.skin,
    text = A.Settings.TextSize(A.UI.Settings()).key, ah = (AuctionHouseFrame and AuctionHouseFrame:IsShown()) == true,
    panel = (panel and panel:IsShown()) == true, panelTab = tab, menu = (PG.menu and PG.menu:IsShown()) == true, texts = texts })
end
function FALB_panelTabs()
  local p, out = A.UI.AHPanelFrame(), {}
  for _, t in ipairs(p and p.tabs or {}) do if t:IsVisible() then out[#out + 1] = t.key end end
  return PG.json(out)
end
function FALB_labels()
  local L, out = A.L, { reset = A.L["Reset window"], sizes = {}, skins = {}, tabs = {}, trade = {} }
  for _, t in ipairs(A.Settings.TEXT_SIZES) do out.sizes[t.key] = t.label end
  for _, k in ipairs(A.DB.SKIN_KEYS) do out.skins[k] = A.UI.Themes[k].label end
  local v = view()
  for k, b in pairs(v.tabs) do out.tabs[k] = plain(b:GetText()) end
  for k, b in pairs(v.tradeTabs) do out.trade[k] = plain(b:GetText()) end
  return PG.json(out)
end
-- EllesmereUI hands over its look, as the game does when that add-on is loaded (the skin is offered only then)
function FALB_attach()
  A.Ellesmere.Attach({
    GetFont = function() return "Fonts\\\\FRIZQT__.TTF", "" end,
    GetAccentColor = function() return 0.9, 0.3, 0.6 end,
    GetPanelColor = function() return 0.1, 0.1, 0.12, 0.92 end,
  })
  return A.Ellesmere.Loaded()
end
return true`;

  // wasmoon is not re-entrant: the helpers go in while the page's frame loop is paused, and are called through the
  // engine's synchronous global functions (as the page's own input handlers do), never through doString.
  const install = () => page.evaluate(async code => {
    const pg = window.pg.state, fns = pg.fns;
    pg.fns = null;
    try { await pg.lua.doString(code); } finally { pg.fns = fns; }
  }, HELPERS);
  const call = async (fn, arg) => JSON.parse(await page.evaluate(([f, a]) => window.pg.state.lua.global.get('FALB_' + f)(a), [fn, arg]));
  const version = () => page.evaluate(() => window.pg.state.lua.global.get('FALB_version')());
  const canvas = page.locator('#screen');

  const report = { skins: [], shots: 0, warns: 0, errors: 0 };

  for (const skin of SKINS) {
    const problems = [];
    const fail = msg => { if (!problems.includes(msg)) problems.push(msg); };
    const expect = (cond, msg) => { if (!cond) fail(msg); return !!cond; };
    const jsFrom = jsErrors.length;
    let shots = 0, unsettled = 0;
    let pro = false, cfg = 'default';
    let labels = null;

    // ---- load -----------------------------------------------------------------------------------------------------
    await page.goto(`${BASE}/playground/`);
    await page.waitForFunction(() => /^(Running|Startup failed)/.test(document.getElementById('status').textContent), null, { timeout: 180000 });
    const status = await page.evaluate(() => document.getElementById('status').textContent);
    let warnsBeforeAH = null;
    const panes = async () => page.evaluate(() => ({
      errors: window.pg.state.errors, warns: window.pg.state.warns,
      errorText: document.getElementById('errors').innerText.slice(0, 4000),
      warnKeys: [...document.querySelectorAll('#warns .warn')].map(d => d.textContent),
    }));

    if (status.startsWith('Running')) {
      try {
        await install();
        // Scripted checks run Lua through doString many times over: the page must keep its Lua state (FAL-352)
        const stack = await page.evaluate(async () => {
          const lua = window.pg.state.lua, top = lua.global.getTop();
          for (let i = 0; i < 100; i++) await lua.doString('return 1');
          return { grew: lua.global.getTop() - top, alive: await lua.doString('return type(_G) .. " " .. type(pg_frame)') };
        });
        expect(stack.grew === 0 && stack.alive === 'table function',
          `100 doString calls grew the Lua stack by ${stack.grew} and left ${stack.alive}`);

        // ---- how to act: real mouse on the canvas, the slash box, the mode radios ---------------------------------------
        const toPage = async (x, y) => {
          const b = await canvas.boundingBox();
          return [b.x + x * b.width / W, b.y + y * b.height / H];
        };
        const settle = async () => {
          let last = -1, same = 0;
          for (let i = 0; i < 100 && same < 3; i++) {
            await page.evaluate(() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))));
            const v = await version();
            if (v === last) same++; else { same = 0; last = v; }
          }
          if (same < 3) unsettled++;
        };
        const click = async spec => {
          const r = await call('pt', spec);
          if (!r.ok) return r;
          const [px, py] = await toPage(r.x, r.y);
          await page.mouse.move(px, py);
          await page.mouse.down();
          await page.mouse.up();
          await settle();
          return r;
        };
        // Scrolls the Settings page with the mouse wheel, down then up, until the control can be clicked.
        const click_reach = async spec => {
          let r = await click(spec);
          if (r.ok) return r;
          for (const dir of [1, -1]) {
            for (let i = 0; i < 40; i++) {
              const at = await call('pt', 'scroll');
              if (!at.ok) return r;
              const before = await call('sv');
              const [px, py] = await toPage(at.x, at.y);
              await page.mouse.move(px, py);
              await page.mouse.wheel(0, dir * 120);
              await settle();
              r = await click(spec);
              if (r.ok) return r;
              if (await call('sv') === before) break;
            }
          }
          return r;
        };
        const must = async (spec, what, scrolled) => {
          const r = await (scrolled ? click_reach : click)(spec);
          if (!r.ok) fail(`${what}: cannot click ${spec} (${r.why})`);
          return r.ok;
        };
        const drag = async (spec, tx, ty) => {
          const r = await call('pt', spec);
          if (!r.ok) return r;
          const [sx, sy] = await toPage(r.x, r.y), [ex, ey] = await toPage(tx, ty);
          await page.mouse.move(sx, sy);
          await page.mouse.down();
          await page.mouse.move(ex, ey, { steps: 14 });
          await page.mouse.up();
          await settle();
          return r;
        };
        const slash = async cmd => {
          await page.fill('#slash', `/fal ${cmd}`);
          await page.press('#slash', 'Enter');
          await settle();
        };
        const setRadio = async mode => { await page.locator(`input[name=mode][value=${mode}]`).check(); await settle(); };
        const st = () => call('state');
        // the screenshot is taken only when the window shows what `want` says
        const shoot = async (name, want, extra) => {
          const s = await st();
          const exp = { skin, saved: skin, pro, text: TEXT_OF[cfg], ...want };
          const bad = Object.keys(exp).filter(k => exp[k] !== s[k]).map(k => `${k} is ${s[k]}, wanted ${exp[k]}`);
          if (extra) bad.push(...extra(s));
          if (s.texts < 8) bad.push(`the screen draws only ${s.texts} text runs`);
          if (bad.length) { fail(`${pro ? 'Goblinomics' : 'Ledger'}/${cfg}/${name}: ${bad.join('; ')} (no screenshot)`); return false; }
          const [px, py] = await toPage(4, H - 4); // park the pointer on empty backdrop: no hover tint, no tooltip
          await page.mouse.move(px, py);
          await settle();
          const file = `${OUT}/${skin}-${pro ? 'goblin' : 'ledger'}-${cfg}-${name}`.replace(/[^A-Za-z0-9_\/.-]+/g, '-') + '.png';
          await canvas.screenshot({ path: file });
          shots++;
          return true;
        };

        // ---- start: the window, the skin, the labels ----------------------------------------------------------------
        await settle();
        if (!(await st()).shown) await slash('ledger');
        expect((await st()).shown, 'the Ledger window is open in standalone mode');
        expect(await call('attach') === true, 'EllesmereUI facade attaches');
        labels = await call('labels');

        const openLook = async () => {
          if ((await st()).page !== 'settings') await must('gear', 'open Settings from the cog');
          if ((await st()).section !== 'everyday') await must('srow:everyday', 'open Settings > Everyday', true);
          if (!(await st()).lookOpen) await must('stab:everyday/look', 'open the Look tab', true);
          const s = await st();
          return expect(s.page === 'settings' && s.section === 'everyday' && s.lookOpen, `Settings > General > Look is open (page ${s.page}, section ${s.section})`);
        };
        if (await openLook()) {
          if (await must('ctl:skin', 'open the skin menu', true)) {
            await must(`menu:${labels.skins[skin]}`, `pick the ${skin} skin`);
            expect((await st()).skin === skin && (await st()).saved === skin, `the ${skin} skin is chosen and saved`);
          }
        }

        // The text size: a click on the segment, saved as that size.
        const setText = async key => {
          if (!(await openLook())) return;
          await must(`text:${labels.sizes[key]}`, `choose ${key} text`, true);
          expect((await st()).text === key, `${key} text is chosen`);
        };
        // The window: Reset window (a click), the grip dragged to the top-left (smallest) or the bottom-right (largest).
        const setWindow = async how => {
          if (how === 'default') {
            if (await openLook()) await must(`text:${labels.reset}`, 'Reset window', true);
            const s = await st();
            expect(s.w >= MIN_W && s.h >= MIN_H && s.shown, `Reset window leaves a window of at least ${MIN_W}x${MIN_H} (got ${s.w}x${s.h})`);
          } else {
            const before = await st();
            const r = await drag('grip', how === 'min' ? 0 : W - 1, how === 'min' ? 0 : H - 1);
            if (!r.ok) return fail(`resize the window: cannot reach the grip (${r.why})`);
            const s = await st();
            if (how === 'min') expect(s.w === MIN_W && s.h === MIN_H, `dragging the grip to the top-left gives the smallest window ${MIN_W}x${MIN_H} (got ${s.w}x${s.h})`);
            else expect(s.w > 960 && s.h > 588 && s.w > before.w - 1, `dragging the grip to the bottom-right enlarges the window (got ${s.w}x${s.h})`);
          }
        };
        const CONFIGS = [['default', 'default', 'normal'], ['min', 'min', 'large'], ['max', 'max', 'smaller']];

        // ---- the pages --------------------------------------------------------------------------------------------------
        const viaSlash = async list => {
          for (const [cmd, want] of list) {
            // /fal options toggles Settings: leave it first so the command opens it
            if (cmd === 'options' && (await st()).page === 'settings') await slash('ledger');
            await slash(cmd);
            await shoot(`slash-${cmd}`, want);
          }
        };
        const viaClicks = async () => {
          if (!pro) {
            for (const key of LEDGER_TABS) {
              if (await must('tab:' + key, `click the ${key} tab`)) {
                await shoot(`tab-${key}`, { page: key, trade: undefined }, s => (s.title && s.title.endsWith(' - ' + labels.tabs[key]) ? [] : [`title is "${s.title}", wanted ... - ${labels.tabs[key]}`]));
              }
            }
          } else {
            for (const key of TRADE_TABS) {
              let ok = (await click('trade:' + key)).ok;
              if (!ok && (await click('more')).ok) ok = (await click('menu:' + labels.trade[key])).ok; // folded into More at a narrow window
              if (!ok) { fail(`click the ${key} trading tab: neither the tab nor More > ${labels.trade[key]} could be clicked`); continue; }
              const want = TOOLS.has(key) ? { page: 'goldmaking', trade: key, gold: key } : { page: key, trade: key };
              await shoot(`trade-${key}`, want, s => (s.title && s.title.endsWith(' - ' + labels.trade[key]) ? [] : [`title is "${s.title}", wanted ... - ${labels.trade[key]}`]));
            }
          }
          if (await must('help', 'click the Help button')) await shoot('help', { page: 'help' });
          if (await must('gear', 'click the cog')) await shoot('settings', { page: 'settings' });
        };
        const ahPass = async () => {
          // Open Ledger shows the page the window was left on: leave Settings or Help for the Ledger page first
          if (await must(pro ? 'trade:ledger' : 'tab:ledger', 'go back to the Ledger page before the Auction House')) {
            expect((await st()).page === 'ledger', 'the window is on the Ledger page before the Auction House opens');
          }
          if (warnsBeforeAH === null) warnsBeforeAH = (await panes()).warnKeys;
          await setRadio('ah');
          let s = await st();
          if (!expect(s.ah && s.panel, `the Auction House opens with the Ledger panel (ah ${s.ah}, panel ${s.panel})`)) { await setRadio('standalone'); return; }
          const tabs = await call('panelTabs');
          expect(tabs.length >= 3, `the Ledger panel shows its tabs (got ${tabs.join(',')})`);
          for (const key of tabs) {
            if (await must('ahtab:' + key, `click the ${key} panel tab`)) await shoot(`ah-panel-${key}`, { ah: true, panel: true, panelTab: key });
          }
          if (await must('ahopen', 'click Open Ledger on the Auction House')) await shoot('ah-open-ledger', { ah: true, panel: true, shown: true, page: 'ledger' });
          await setRadio('standalone');
          s = await st();
          expect(!s.ah && s.shown, `standalone mode closes the Auction House and shows the window (ah ${s.ah}, window ${s.shown})`);
        };

        for (const wantPro of [false, true]) {
          await slash(`pro ${wantPro ? 'on' : 'off'}`);
          pro = wantPro;
          expect((await st()).pro === wantPro, `/fal pro ${wantPro ? 'on' : 'off'} switches Goblinomics ${wantPro ? 'on' : 'off'}`);
          for (const [name, win, text] of CONFIGS) {
            cfg = name;
            await setWindow(win);
            await setText(text);
            await settle();
            if (name === 'default') {
              await viaSlash(wantPro ? GOBLIN_SLASH : LEDGER_SLASH);
              if (wantPro) {
                for (const key of GOBLIN_CLICKED_ONLY) {
                  let ok = (await click('trade:' + key)).ok;
                  if (!ok && (await click('more')).ok) ok = (await click('menu:' + labels.trade[key])).ok;
                  if (!ok) { fail(`click the ${key} trading tab: not reachable`); continue; }
                  await shoot(`trade-${key}`, { page: 'goldmaking', trade: key, gold: key });
                }
              }
            } else {
              await viaClicks();
            }
            await ahPass();
          }
        }
        await slash('pro off');
      } catch (e) {
        fail('the stage stopped: ' + (e && e.message || e));
      }
    }

    const p = await panes();
    const unexpected = p.warnKeys.filter(k => k !== KNOWN_WARN);
    const early = warnsBeforeAH && warnsBeforeAH.includes(KNOWN_WARN);
    if (early) fail('the Auction House template warning appeared before the Auction House was opened');
    const js = jsErrors.slice(jsFrom);
    const errors = p.errors + unexpected.length + js.length + problems.length + (status.startsWith('Running') ? 0 : 1);
    report.errors += errors; report.warns += p.warns; report.shots += shots;
    report.skins.push({
      skin, status, errors, warns: p.warns, shots, luaErrors: p.errors, errorText: p.errorText,
      unexpectedWarns: unexpected, knownWarns: p.warnKeys.filter(k => k === KNOWN_WARN).length, jsErrors: js, problems, unsettled,
    });
  }
  page.off('pageerror', onPageError);
  page.off('console', onConsole);
  return report;
}
