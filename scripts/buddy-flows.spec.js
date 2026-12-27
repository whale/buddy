// Buddy FLOWS — the things Whale actually does, run in a real browser, one screenshot per flow.
// The checklist this mirrors lives in docs/flows.md (keep the two in step). Run before every PR:
//
//   pnpm test:flows          (screenshots → .screenshots/flows/, look at every one)
//
// Every bug Whale finds that this missed gets a new flow here, named after the report.
// Native-only flows (edge reveal over full-screen apps, tray, Morning window, open at login,
// two real devices) are listed in docs/flows.md as manual checks — a browser can't drive them.
const { test, expect } = require('@playwright/test');
const path = require('path');

const APP = 'file://' + path.resolve(__dirname, '../dist/index.html');
const SHOTS = path.resolve(__dirname, '../.screenshots/flows');
const shot = (page, name) => page.screenshot({ path: SHOTS + '/' + name + '.png' });

async function boot(page, items = [], extra = {}) {
  await page.setViewportSize({ width: 452, height: 900 });
  await page.goto(APP);
  await page.waitForFunction(() => !!(window.__buddy && window.__buddy.render));
  await page.evaluate(({ list, extra }) => {
    const B = window.__buddy;
    B.suppressSave();
    document.getElementById('morning').classList.add('hidden');
    B.state.today = { date: B.localDate(), morningDone: true, items: list.map((t, i) => (
      { id: 'seed' + i, text: t, state: 'neutral', v: 1, src: null, doneAt: null, doneWord: null })) };
    if (extra.deferred) B.state.deferred = extra.deferred;
    B.openDrawer(); B.render();
  }, { list: items, extra });
  await page.waitForTimeout(150);
}
const texts = page => page.evaluate(() => window.__buddy.state.items.map(i => i.text));
const items = page => page.evaluate(() => window.__buddy.state.items.map(i => ({ text: i.text, state: i.state })));
const clickAdd = page => page.evaluate(() =>
  [...document.querySelectorAll('.addrow')].filter(el => !el.closest('#morning'))[0].click());
const rowButton = (page, id, title) => page.evaluate(({ id, title }) => {
  const f = [...document.querySelectorAll(`[data-tid="${id}"]`)].find(e => !e.closest('#morning'));
  f.parentElement.querySelector(`button[title="${title}"]`).click();
}, { id, title });

// ---------------------------------------------------------------- add (every path)
test('F01 add: click Add, type, Enter', async ({ page }) => {
  await boot(page, ['one']);
  await clickAdd(page); await page.waitForTimeout(100);
  await page.keyboard.type('Buy milk', { delay: 30 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['one', 'Buy milk']);
  await shot(page, 'F01-add-click');
});

test('F02 add: keyboard "a" opens a new task', async ({ page }) => {
  await boot(page, ['one']);
  await page.keyboard.press('a'); await page.waitForTimeout(150);
  await page.keyboard.type('From the keyboard', { delay: 30 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['one', 'From the keyboard']);
  await shot(page, 'F02-add-keyboard');
});

test('F03 add: Tab past the last task chains a new one', async ({ page }) => {
  await boot(page, ['one']);
  await page.locator('[data-tid="seed0"]').first().click(); await page.waitForTimeout(100);
  await page.keyboard.press('Tab'); await page.waitForTimeout(150);
  await page.keyboard.type('Chained', { delay: 30 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['one', 'Chained']);
  await shot(page, 'F03-add-tab');
});

test('F04 add: click Add while editing another task keeps both', async ({ page }) => {
  await boot(page, ['one', 'two']);
  await page.locator('[data-tid="seed1"]').first().click(); await page.waitForTimeout(100);
  await page.keyboard.press('End'); await page.keyboard.type(' edited');
  await clickAdd(page); await page.waitForTimeout(180);
  await page.keyboard.type('third', { delay: 30 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['one', 'two edited', 'third']);
  await shot(page, 'F04-add-while-editing');
});

// Bug 2026-12-19 "Buddy didn't save the task I added": tick one off, click Add, type at a normal
// pace — the Donezo morph re-rendered mid-word and split/ate the new task.
test('F05 add: typing through the Donezo morph keeps the whole task (bug 2026-12-19)', async ({ page }) => {
  await boot(page, ['one', 'two']);
  await rowButton(page, 'seed0', 'Mark done'); await page.waitForTimeout(150);
  await clickAdd(page); await page.waitForTimeout(100);
  await page.keyboard.type('Call the dentist about Tuesday', { delay: 90 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(300);
  expect(await texts(page)).toEqual(['one', 'two', 'Call the dentist about Tuesday']);
  await shot(page, 'F05-add-through-donezo');
});

// Same bug, any background render (sync adopt, notice, timer): keystrokes, a trailing space and
// the caret position all survive.
test('F06 add: a background render mid-typing loses nothing (bug 2026-12-19)', async ({ page }) => {
  await boot(page, ['one']);
  await clickAdd(page); await page.waitForTimeout(100);
  await page.keyboard.type('Helo ', { delay: 20 });
  await page.evaluate(() => window.__buddy.render());
  await page.keyboard.type('world', { delay: 20 });
  for (let i = 0; i < 8; i++) await page.keyboard.press('ArrowLeft');
  await page.evaluate(() => window.__buddy.render());
  await page.keyboard.type('l');
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['one', 'Hello world']);
  await shot(page, 'F06-add-through-render');
});

// Japanese / Chinese input and dictation confirm with Enter (WebKit: keyCode 229). That Enter
// belongs to the input method; it must not end the edit.
test('F07 add: input-method confirm-Enter does not end the edit (bug 2026-12-19)', async ({ page }) => {
  await boot(page, ['one']);
  await clickAdd(page); await page.waitForTimeout(100);
  await page.keyboard.type('kanji');
  const still = await page.evaluate(() => {
    const el = document.activeElement;
    el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', keyCode: 229, bubbles: true, cancelable: true }));
    return document.activeElement === el;
  });
  expect(still).toBe(true);
  await page.keyboard.press('Enter'); await page.waitForTimeout(150);
  expect(await texts(page)).toEqual(['one', 'kanji']);
  await shot(page, 'F07-add-ime-enter');
});

test('F08 add: the drawer tucking away mid-typing still saves the task', async ({ page }) => {
  await boot(page, ['one']);
  await clickAdd(page); await page.waitForTimeout(100);
  await page.keyboard.type('Half typed', { delay: 20 });
  await page.evaluate(() => window.closeDrawer());
  await page.waitForTimeout(400);
  await page.evaluate(() => window.__buddy.render());   // the next render after the tuck
  expect(await texts(page)).toContain('Half typed');
  await shot(page, 'F08-add-then-tuck');
});

test('F09 add: Future Add, type, Enter', async ({ page }) => {
  await boot(page, ['one']);
  await page.evaluate(() => { window.openFutureTab(); });
  await page.waitForTimeout(300);
  await page.evaluate(() => window.addFutureAndEdit());
  await page.waitForTimeout(150);
  await page.keyboard.type('Someday task', { delay: 30 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  const future = await page.evaluate(() => window.__buddy.state.deferred.map(d => d.text));
  expect(future).toContain('Someday task');
  await shot(page, 'F09-add-future');
});

test('F10 add: Morning planner add, then Buddy!', async ({ page }) => {
  await boot(page, []);
  await page.evaluate(() => { window.__buddy.state.today.morningDone = false; return window.__buddy.showMorning(); });
  await page.waitForSelector('#morning:not(.hidden)');
  await page.waitForTimeout(300);
  await page.locator('#morningList .addrow').first().click();   // (#morning also holds a hidden "Add undone" row)
  await page.waitForTimeout(150);
  await page.keyboard.type('Planned in the morning', { delay: 30 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  await shot(page, 'F10-morning-add');
  expect(await texts(page)).toEqual(['Planned in the morning']);
  await page.locator('#buddyBtn').click(); await page.waitForTimeout(400);
  expect(await page.evaluate(() => window.__buddy.state.today.morningDone)).toBe(true);
});

// ---------------------------------------------------------------- complete / undo / edit / delete
test('F11 complete a task, it becomes Donezo, then undo', async ({ page }) => {
  await boot(page, ['one', 'two']);
  await rowButton(page, 'seed0', 'Mark done'); await page.waitForTimeout(1600);
  expect((await items(page))[0].state).toBe('done');
  await shot(page, 'F11-complete-donezo');
  await page.evaluate(() => window.__buddy.state.items[0].state === 'done' &&
    window.restoreItem && window.restoreItem('seed0'));
  await page.waitForTimeout(300);
  expect((await items(page)).find(i => i.text === 'one').state).not.toBe('done');
});

test('F12 edit a task in place', async ({ page }) => {
  await boot(page, ['Old title']);
  await page.locator('[data-tid="seed0"]').first().click(); await page.waitForTimeout(100);
  await page.keyboard.press('End'); await page.keyboard.type(' (new)');
  await page.keyboard.press('Enter'); await page.waitForTimeout(150);
  expect(await texts(page)).toEqual(['Old title (new)']);
  await shot(page, 'F12-edit');
});

test('F13 delete a task', async ({ page }) => {
  await boot(page, ['keep', 'remove me']);
  await rowButton(page, 'seed1', 'Remove'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['keep']);
  await shot(page, 'F13-delete');
});

// ---------------------------------------------------------------- Today ↔ Future
test('F14 send a task from Today to Future', async ({ page }) => {
  await boot(page, ['stay', 'later']);
  await rowButton(page, 'seed1', 'Move to Future'); await page.waitForTimeout(250);
  expect(await texts(page)).toEqual(['stay']);
  expect(await page.evaluate(() => window.__buddy.state.deferred.map(d => d.text))).toContain('later');
  await shot(page, 'F14-today-to-future');
});

test('F15 send a task from Future to Today', async ({ page }) => {
  await boot(page, ['one'], { deferred: [{ id: 'fut1', text: 'From the future', wake: '', v: 1 }] });
  await page.evaluate(() => window.addDeferredToToday('fut1')); await page.waitForTimeout(250);
  expect(await texts(page)).toContain('From the future');
  await shot(page, 'F15-future-to-today');
});

// ---------------------------------------------------------------- persistence, drawer, levels
test('F16 tasks survive a reload', async ({ page }) => {
  await page.setViewportSize({ width: 452, height: 900 });
  await page.goto(APP);
  await page.waitForFunction(() => !!(window.__buddy && window.__buddy.render));
  await page.evaluate(() => window.__buddy.clear());   // clear() also stops the unload flush re-writing it
  await page.goto(APP);
  await page.waitForFunction(() => !!(window.__buddy && window.__buddy.render));
  await page.evaluate(() => { document.getElementById('morning').classList.add('hidden');
    window.__buddy.state.today.morningDone = true; window.__buddy.openDrawer(); window.__buddy.render(); });
  await clickAdd(page); await page.waitForTimeout(100);
  await page.keyboard.type('Persist me', { delay: 20 });
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  await page.evaluate(() => window.__buddy.flush());
  await page.goto(APP);
  await page.waitForFunction(() => !!(window.__buddy && window.__buddy.render));
  expect(await texts(page)).toEqual(['Persist me']);
  await page.evaluate(() => { document.getElementById('morning').classList.add('hidden'); window.__buddy.openDrawer(); window.__buddy.render(); });
  await page.waitForTimeout(500);
  await shot(page, 'F16-reload');
});

test('F17 drawer: pointer at the right edge reveals it, leaving tucks it', async ({ page }) => {
  await boot(page, ['one']);
  await page.evaluate(() => window.closeDrawer()); await page.waitForTimeout(400);
  await page.mouse.move(100, 400); await page.mouse.move(451, 400); await page.waitForTimeout(800);
  const open = await page.evaluate(() => !document.getElementById('drawer').classList.contains('translate-x-full'));
  expect(open).toBe(true);
  await shot(page, 'F17-edge-reveal');
});

test('F18 escalation levels lvl0 / lvl1 / lvl2 render (look at the three shots)', async ({ page }) => {
  for (const [n, name] of [[4, 'lvl0'], [5, 'lvl1'], [6, 'lvl2']]) {
    await boot(page, Array.from({ length: n }, (_, i) => 'Task ' + (i + 1)));
    await page.evaluate(() => window.__buddy.render());
    await page.waitForTimeout(150);
    expect(await page.evaluate(() => window.__buddy.warnLevel())).toBe(name === 'lvl0' ? 0 : name === 'lvl1' ? 1 : 2);
    await shot(page, 'F18-' + name);
  }
});

// Bug 2026-12-19 "something flashes": every time the cursor left the right-edge band, the native
// edge watcher asked an ALREADY-tucked drawer to close, and each close re-set the sliver window's
// size + position (~2,300 times in six days). A repeat must not touch the native window.
test('F19 tucked drawer: repeated hides do not re-size the native window (bug 2026-12-19)', async ({ page }) => {
  await page.addInitScript(() => {
    window.__calls = [];
    const win = { label: 'main', setSize: async () => { window.__calls.push('size'); }, setPosition: async () => { window.__calls.push('pos'); },
      setFocus: async () => {}, show: async () => {}, hide: async () => {} };
    window.__TAURI__ = {
      core: { invoke: async () => null },
      event: { listen: async () => () => {}, emit: async () => {} },
      window: { getCurrentWindow: () => win, currentMonitor: async () => ({ size: { width: 3024, height: 1964 }, position: { x: 0, y: 0 }, scaleFactor: 2 }) },
      dpi: { PhysicalSize: function (w, h) { this.width = w; this.height = h; }, PhysicalPosition: function (x, y) { this.x = x; this.y = y; } },
    };
  });
  await page.setViewportSize({ width: 452, height: 900 });
  await page.goto(APP);
  await page.waitForFunction(() => !!(window.__buddy && window.__buddy.render));
  await page.waitForTimeout(2500);   // boot shows the drawer, then tucks it to the sliver
  const r = await page.evaluate(async () => {
    await window.nativeFit('sliver');
    window.__calls.length = 0;
    for (let i = 0; i < 5; i++) await window.nativeFit('sliver');
    const repeats = window.__calls.length;
    await window.nativeFit('drawer'); await window.nativeFit('sliver');
    return { repeats, realChange: window.__calls.length };
  });
  expect(r.repeats, 'a tucked drawer re-sized the native window').toBe(0);
  expect(r.realChange, 'drawer → sliver must still resize').toBe(4);
});

// Japanese typing while the list re-draws (found by the 2026-12-19 review): the rebuild must wait
// for the input method, or its provisional text is copied as real text (or, before, lost).
// Chromium only — it drives the input method through the browser's debugging protocol.
test('F20 add: Japanese input survives a re-draw mid-conversion (bug 2026-12-19)', async ({ page, browserName }) => {
  test.skip(browserName && browserName !== 'chromium', 'needs Chromium IME emulation');
  await boot(page, ['one']);
  await page.evaluate(() => window.addAndEdit()); await page.waitForTimeout(150);
  await page.keyboard.type('ab');
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Input.imeSetComposition', { text: 'かな', selectionStart: 2, selectionEnd: 2 });
  await page.evaluate(() => window.__buddy.render());
  await cdp.send('Input.insertText', { text: '仮名' });
  await page.waitForTimeout(100);
  await page.keyboard.type('x');
  await page.keyboard.press('Enter'); await page.waitForTimeout(200);
  expect(await texts(page)).toEqual(['one', 'ab仮名x']);
  await shot(page, 'F20-add-japanese');
});

// Bug 2026-12-19 "I'm not seeing the update. I shouldn't have to quit Buddy": the running app
// only looked for a new version every 3 hours (a timer that also stops while the Mac sleeps) or
// on window focus, which an always-on panel almost never gets. The banner must now appear on its
// own within 20 minutes, right after a wake, and the moment the panel is revealed — no quitting,
// no reload — and Install must hand over to the native updater.
async function bootNativeUpdater(page) {
  await page.clock.install();
  await page.addInitScript(() => {
    window.__invokes = []; window.__listeners = {}; window.__latest = null;   // null = "you're up to date"
    const win = { label: 'main', setSize: async () => {}, setPosition: async () => {}, setFocus: async () => {}, show: async () => {}, hide: async () => {} };
    window.__TAURI__ = {
      core: { invoke: async (cmd) => {
        window.__invokes.push(cmd);
        if (cmd === 'check_for_update') return window.__latest;
        return null;
      } },
      event: { listen: async (name, fn) => { (window.__listeners[name] = window.__listeners[name] || []).push(fn); return () => {}; }, emit: async () => {} },
      window: { getCurrentWindow: () => win, currentMonitor: async () => ({ size: { width: 3024, height: 1964 }, position: { x: 0, y: 0 }, scaleFactor: 2 }) },
      dpi: { PhysicalSize: function (w, h) { this.width = w; this.height = h; }, PhysicalPosition: function (x, y) { this.x = x; this.y = y; } },
    };
    window.__fire = (name, payload) => (window.__listeners[name] || []).forEach(fn => fn({ payload }));
  });
  await page.setViewportSize({ width: 452, height: 900 });
  await page.goto(APP);
  await page.waitForFunction(() => !!(window.__buddy && window.__buddyUpdate));
  await page.clock.runFor(3000);                       // the launch check (2.5 s) runs: no update yet
  // A fresh profile opens the morning planner (its own window natively), and the banner waits
  // for it to close before revealing the drawer — so plan the day and close it, like Whale's day.
  await page.evaluate(() => { window.__buddy.state.today.morningDone = true; window.__fire('buddy://morning-closed'); });
  await page.clock.runFor(1000);
}
const bannerUp = page => page.evaluate(() => !document.getElementById('updateBanner').classList.contains('hidden'));
const checks = page => page.evaluate(() => window.__invokes.filter(c => c === 'check_for_update').length);

test('F21 update banner appears without quitting: timer, wake, reveal; Install updates (bug 2026-12-19)', async ({ page }) => {
  // (a) the 20-minute check, by the wall clock
  await bootNativeUpdater(page);
  expect(await checks(page)).toBe(1);
  expect(await bannerUp(page)).toBe(false);
  await page.evaluate(() => { window.__latest = '0.4.99'; });   // a release lands while Buddy runs
  await page.clock.fastForward('10:00');
  expect(await bannerUp(page), 'checked again before 20 min').toBe(false);
  await page.clock.fastForward('11:00');                       // 21 min after launch
  await page.waitForFunction(() => !document.getElementById('updateBanner').classList.contains('hidden'));
  expect(await page.evaluate(() => document.getElementById('updateTitle').textContent)).toBe('Buddy 0.4.99 is ready');
  await page.clock.runFor(1000); await page.waitForTimeout(700);   // drawer + banner finish sliding in (CSS runs on real time)
  await shot(page, 'F21-update-banner');
  // Install hands over to the native updater (which downloads, installs and relaunches).
  await page.click('#updateInstall');
  await page.waitForFunction(() => window.__invokes.includes('install_update'));
  expect(await page.evaluate(() => document.getElementById('updateInstall').textContent)).toBe('Updating…');
});

test('F21b update banner appears on wake from sleep (bug 2026-12-19)', async ({ page }) => {
  await bootNativeUpdater(page);
  await page.evaluate(() => { window.__latest = '0.4.99'; });
  await page.clock.fastForward('02:00');                       // past the 1-minute throttle, well inside 20 min
  await page.evaluate(() => window.__fire('buddy://system-resumed'));
  await page.waitForFunction(() => !document.getElementById('updateBanner').classList.contains('hidden'));
  expect(await checks(page)).toBe(2);
});

test('F21c update banner appears when the panel is revealed (bug 2026-12-19)', async ({ page }) => {
  await bootNativeUpdater(page);
  await page.evaluate(() => { window.__latest = '0.4.99'; });
  await page.clock.fastForward('02:00');
  await page.evaluate(() => window.__fire('buddy://reveal', { morningOpen: false }));
  await page.waitForFunction(() => !document.getElementById('updateBanner').classList.contains('hidden'));
  expect(await checks(page)).toBe(2);
});

// Bug 2026-12-27 "I kept pressing Buddy on the full-screen window and it just kept coming back":
// the Mac went from Japan to US time, where it was still the day before. Buddy rolled the list back
// a day, the merge brought the later day back, and each close of the planner re-opened it.
// Two real Buddy pages (drawer + Morning window) share one fake native layer, like the installed app.
async function bootTwoWindows(context, tz) {
  await context.route('http://buddy.test/**', r => {
    const f = path.join(__dirname, '../dist', new URL(r.request().url()).pathname.replace(/^\/$/, '/index.html'));
    return require('fs').existsSync(f) ? r.fulfill({ path: f }) : r.fulfill({ status: 404 });
  });
  const app = { opens: 0, visible: false, disk: null, wins: {}, tz };
  const zone = async (p, z) => { p.cdp = p.cdp || await context.newCDPSession(p); await p.cdp.send('Emulation.setTimezoneOverride', { timezoneId: z }); };
  app.fire = (label, name) => Promise.all(Object.entries(app.wins).filter(([l]) => !label || l === label)
    .map(([, p]) => p.evaluate(n => window.__fire && window.__fire(n), name)));
  app.setZone = async z => { app.tz = z; for (const p of Object.values(app.wins)) await zone(p, z); };
  const open = async label => {
    const p = app.wins[label] = await context.newPage();
    await zone(p, app.tz);
    await p.addInitScript(label => {
      const on = {}; window.__fire = n => (on[n] || []).forEach(f => f({}));
      const win = { label, setSize: async () => {}, setPosition: async () => {}, setFocus: async () => {}, show: async () => {}, hide: async () => {} };
      window.__TAURI__ = {
        core: { invoke: (cmd, args) => window.__native(cmd, args || {}) },
        event: { listen: async (n, f) => { (on[n] = on[n] || []).push(f); return () => {}; }, emit: async () => {} },
        window: { getCurrentWindow: () => win, currentMonitor: async () => ({ size: { width: 1200, height: 800 }, position: { x: 0, y: 0 }, scaleFactor: 1 }) },
        dpi: { PhysicalSize: function () {}, PhysicalPosition: function () {} },
      };
    }, label);
    await p.goto('http://buddy.test/');
  };
  await context.exposeBinding('__native', async (_, cmd, args) => {
    if (cmd === 'load_state' || cmd === 'load_recovery_state') return app.disk;
    if (cmd === 'save_state') app.disk = args.blob;
    if (cmd === 'open_morning_window') { app.opens++; app.visible = true; app.wins.morning ? app.fire('morning', 'buddy://morning-open') : await open('morning'); }
    if (cmd === 'hide_morning_window') app.close();
    return null;
  });
  app.close = () => { app.visible = false; return app.fire(null, 'buddy://morning-closed'); };   // Buddy!, or the red button
  await open('main');
  await expect.poll(() => app.visible && !!app.wins.morning).toBe(true);                         // an unplanned day opens the planner
  await app.wins.morning.waitForSelector('#morning:not(.hidden)');
  await app.wins.morning.waitForTimeout(500);
  return app;
}
const listDay = app => app.wins.main.evaluate(() => ({ list: window.__buddy.state.today.date, local: window.__buddy.localDate(), planned: window.__buddy.state.today.morningDone, items: window.__buddy.state.items.map(i => i.text) }));

test('F22 planner stays closed after the Mac moves to an earlier time zone (bug 2026-12-27)', async ({ context, browserName }) => {
  test.skip(browserName && browserName !== 'chromium', 'needs Chromium time zone emulation');
  const app = await bootTwoWindows(context, 'Pacific/Kiritimati');   // UTC+14; UTC-11 below is always a day behind
  await app.wins.morning.locator('#morningList .addrow').first().click();
  await app.wins.morning.keyboard.type('Planned in Japan'); await app.wins.morning.keyboard.press('Enter');
  await app.wins.morning.click('#buddyBtn');
  await expect.poll(async () => (await listDay(app)).planned).toBe(true);
  const before = await listDay(app);

  await app.setZone('Pacific/Pago_Pago');
  for (const nudge of ['wake', 'focus', 'close']) {
    if (nudge === 'wake') await app.fire(null, 'buddy://system-resumed');
    if (nudge === 'focus') await app.wins.main.evaluate(() => window.dispatchEvent(new Event('focus')));
    if (nudge === 'close') await app.close();
    await app.wins.main.waitForTimeout(700);
    expect(app.opens, 'the planner came back on ' + nudge).toBe(1);
  }
  const after = await listDay(app);
  expect(after.local < before.local, 'the clock really went back a day').toBe(true);
  expect(after).toEqual({ ...before, local: after.local });          // same day, still planned, same tasks
  // What you finished "yesterday" in Japan carries this local date: Done must still show it.
  expect(await app.wins.main.evaluate(() => {
    window.__buddy.state.history = [{ date: window.__buddy.localDate(), weekday: 'x', items: [{ id: 'h', text: 'Finished in Japan', done: true }] }];
    const n = [window.histTabCount('past'), window.doneDays().length]; window.__buddy.state.history = []; return n;
  })).toEqual([1, 1]);
  await app.wins.main.evaluate(() => window.__buddy.openDrawer()); await app.wins.main.waitForTimeout(500);
  await shot(app.wins.main, 'F22-time-zone');
});

test('F23 closing the planner without pressing Buddy! leaves it closed until the next wake (bug 2026-12-27)', async ({ context, browserName }) => {
  test.skip(browserName && browserName !== 'chromium', 'shares the F22 harness');
  const app = await bootTwoWindows(context, 'Asia/Tokyo');
  await app.close(); await app.wins.main.waitForTimeout(900);
  expect(app.opens, 'closing it re-opened it').toBe(1);
  await app.wins.main.waitForTimeout(4300);                          // past the 5 s wake throttle
  await app.fire(null, 'buddy://system-resumed');
  await expect.poll(() => app.opens).toBe(2);                        // the day is still unplanned → it asks again
});

// Found by the 2026-12-27 review: a day another device started first (iPhone still in Japan) waits
// until it starts here, then asks to be planned once, even if the Mac never slept.
test('F24 an unplanned day from an eastern time zone opens the planner when it starts here', async ({ context, browserName }) => {
  test.skip(browserName && browserName !== 'chromium', 'shares the F22 harness');
  const app = await bootTwoWindows(context, 'Pacific/Kiritimati');
  const focus = async () => { await app.wins.main.evaluate(() => window.dispatchEvent(new Event('focus'))); await app.wins.main.waitForTimeout(700); };
  await app.setZone('Pacific/Pago_Pago');                            // the list is now a day ahead, and unplanned
  await app.close(); await app.wins.main.waitForTimeout(500);
  await app.fire(null, 'buddy://system-resumed'); await app.wins.main.waitForTimeout(700);
  await focus();
  expect(app.opens, 'asked to plan a day that has not started here').toBe(1);
  await app.setZone('Pacific/Kiritimati');                           // the calendar catches up; no wake
  await focus();
  expect(app.opens, 'the day started and the planner never came').toBe(2);
  await app.close(); await focus(); await focus();
  expect(app.opens, 'asked more than once').toBe(2);
});

// Same review: the planner left open across midnight. Closing it rolls into a day that has not
// been offered yet, so that one opens (once).
test('F25 closing the planner after midnight still offers the new day', async ({ context, browserName }) => {
  test.skip(browserName && browserName !== 'chromium', 'shares the F22 harness');
  const app = await bootTwoWindows(context, 'Pacific/Pago_Pago');
  await app.setZone('Pacific/Kiritimati');                           // the date moves on while it is open
  await app.close(); await app.wins.main.waitForTimeout(900);
  expect(app.opens).toBe(2);
  await app.close(); await app.wins.main.waitForTimeout(900);
  expect(app.opens, 'came back twice').toBe(2);
});

// Two-device sync is `pnpm sync:live` (real backend, throwaway key) — see docs/flows.md.
