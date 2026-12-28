# Buddy — pre-ship regression checklist

Run TOP TO BOTTOM before every Mac release or TestFlight upload. Automated
gates first (cheap), then the interactive passes for whatever surface the
change touched, then sync, then the ship announcement. A change that "only
touches colors" still runs the interaction pass on its platform — the
2026-07-10 tray-tap regression came from a *scroll* fix.

## 1 · Automated gates (always, both platforms)

- [ ] **Adversarial review (RULE 6)** — for any sync / crypto / server-SQL / native
      window-lifecycle / multi-file / user-facing change, a skeptic subagent (or
      `/code-review`) attacked the diff and its CONFIRMED findings are fixed. Both
      prior reviews caught real shipped bugs; don't skip on risky work. Trivial diff:
      write "n/a — trivial".
- [ ] `pnpm ui:smoke` — 4/4 (wraps `__buddy.smokeTest()`: add/edit/Enter/Tab,
      escalation colors incl. lvl1 red pattern, merge suite, mid-edit sync guard)
- [ ] `pnpm test:flows` — Whale's real flows (`docs/flows.md`), then LOOK at every
      screenshot in `.screenshots/flows/`. Every bug he finds gets a flow.
- [ ] `pnpm test:merge` — prints EVERY failing assertion in `mergeTest`/`syncTest`/
      `skewTest` by name. `sync:validate` only reports the aggregate, which is
      useless while iterating on merge logic.
- [ ] `pnpm test:crossbuild` — **required for ANY change to merge semantics.** Boots
      one page on `origin/main`'s `dist/index.html` and one on the working tree's,
      feeds both the same wire blobs, and asserts they agree on what survives.
      Every other suite runs ONE build against itself, so nothing else in the repo
      can fail on an updated-Mac vs old-iPhone divergence — and that window is
      measured in DAYS (Mac auto-releases on merge; iOS ships manually, RULE 5).
      If the two builds disagree about whether a row is live, they push at each
      other every 1.5s with the task visibly flickering. That is worse than most
      bugs you'd be fixing. Caught exactly this on 2026-08-08.
- [ ] The **iPhone build** run is green (`.github/workflows/apple-build.yml`). GitHub's Mac starts it on every
      pull request that changes the iPhone app; for another branch:
      `gh workflow run apple-build.yml --ref <branch>`. Never on a Mac at home. It runs:
      - `BuddyTests` — unit suite (incl. token parity vs `design/escalation-tokens.json`, merge vectors shared
        with the Mac)
      - `BuddyUITests` — interaction suite, real gestures on a simulator: tap-to-edit stays in place · keyboard
        reveal · Future scrolls, adds and shrinks to fit · **swipe tray actions FIRE** (not just show) · task
        limit · sheet pass. When one fails, its film is in the run's `failed-gestures` file.
- [ ] `cd src-tauri && cargo check`
- [ ] `pnpm icons:qa` — if the release touches app icons: compiles `Buddy.icon`,
      renders it through the REAL macOS icon pipeline (NSWorkspace), and asserts
      flat black strokes (no liquid-glass relighting), the exact fold red, white
      body, glyph proportion, and no legacy icon jail. File inspection is NOT
      icon verification — only a system render is (learned 2026-07-17, three
      broken icon releases in one day). Needs a Mac, and never one at home:
      add it to GitHub's Mac job first (`.github/workflows/apple-build.yml`).

## 2 · Mac interactive pass (browser, `python3 -m http.server` over dist/)

Per CLAUDE.md RULE 2: every touched element in **lvl0 / lvl1 / lvl2** and in
every interactive state (rest / hover / focus / done).

- [ ] Escalation sweep: 4→5→6 active. lvl1 = ALL text red (done rows too);
      lvl2 = white on red. Check Today, Done, Future, Settings, date header.
- [ ] Sheets: calendar + settings SLIDE up (fast→slow), close DOWN (slow→fast);
      closed sheet can't block clicks (pointer-events guard).
- [ ] Editing: click text → caret in place · Enter commits (no new task, no
      complete) · Tab hops rows · empty text deletes.
- [ ] Future: + sends (row flips to "Sent to today!", no jitter), × removes,
      undo restores, + hidden at 6 active, list SCROLLS with a real wheel.
- [ ] Hover: rows darken (never lighten on light/red), post-transition color.

## 3 · Mac native spot-check (`pnpm tauri dev` — red tray icon = Dev Buddy)

Not from a chat in the cloud: that one says before the release which of these nobody has looked at. Never
ask Whale to build or run it.

- [ ] Drawer reveals from right edge; pin works; only ONE Buddy running.
- [ ] Tray → Morning… opens a real window with the planner rendered (not
      blank), closes clean, no ghost window left behind (`swift` CGWindowList
      dump if suspicious).
- [ ] Update banner path untouched? If the release changes updater/windows,
      install the previous release and take the actual update.

## 4 · iOS interactive pass (simulator, `-uiFixture` states)

On GitHub's Mac only: its pictures and gesture tests (§ 1) show part of this. For the rest, add a picture or a
test there, or say before the release what nobody has looked at.

- [ ] `xcrun simctl launch booted fyi.whale.buddy -uiFixture lvl1` (and lvl2):
      red states match the Mac.
- [ ] Tap a task: text does NOT move; type; Done commits.
- [ ] Edit the LOWEST row: it lifts above the keyboard, settles back after.
- [ ] Add a task: one calm insert, no font flashing.
- [ ] Future (`future-long`): scrolls; swipe reveals tray; **tap each action —
      it must fire**; sent-row undo works.
- [ ] Sheets: slide up/down with the Mac's curves; NO flash above the bottom
      bar on close; escalation colors correct while a sheet is open.

## 5 · Sync (any release, and always after touching merge/sync/store code)

- [ ] `pnpm sync:doctor` — all containers on ONE bucket, version sane.
- [ ] Settings on both devices show the SAME bucket suffix ("Synced HH:MM · abc123").
- [ ] `pnpm sync:live` — two-device harness end-to-end (future→today, undo, dedupe).
- [ ] `pnpm sync:unlink` — two-device LIVE **mutual unlink** (A unlinks → B self-unlinks,
      keeps its tasks, flags peer-unlinked). Run whenever you touch unlink / the `unlinkedAt` marker.
- [ ] Cross-device smoke: add a task on one device → appears on the other;
      edit mid-poll → the FULL text survives (the "Thing→Thi" class).

## 5b · Sync change gate (touching the WIRE — see `SYNC-COMPAT.md`)

Trigger: any PR that changes the envelope, the crypto suite, the CAS
push/pull path, or `KNOWN_WIRE_KEYS`. Mac and iOS update on different clocks —
version skew is permanent, so a wire change is never "atomic across platforms."

- [ ] **Name the axis that moved** — `wire` / `crypto` / `schema` (they're
      independent). More than one ⇒ split the PR. Be honest: "just a new shape"
      is how the v0.4.0 encryption flip slipped through with `schema` still 1.
- [ ] **Additive?** New top-level data key = safe (spreads through). Changing
      the envelope or crypto is **BREAKING** — no spread saves you.
- [ ] Old↔new tested **both directions** against **frozen golden fixtures** of
      every shipped version: new-reads-old is correct; old-reads-new **fails
      safe (no-op), never destructive (clobber)**.
- [ ] CAS ping-pong test: alternating mismatched-version pushes to one key
      converge or cleanly lock out — **never oscillate or corrupt**.
- [ ] Tombstone GC unchanged, or proven past the SLOWEST peer's watermark.
      Default: **don't GC.**

**If BREAKING, also:**
- [ ] Bump `wire`/`crypto`; set `minReader`; never reuse a retired number.
- [ ] **Readers before writers** — ship the version that READS the new format
      to both platforms, let it saturate, THEN ship the one that WRITES it.
- [ ] **Dual-write the old format** until `buddy-events.jsonl` shows zero
      old-reader writes for **≥14 days** (covers App Store review lag). End
      condition is telemetry, not a release count.
- [ ] Server-side floor raised only after saturation (rejects `wire < floor`).
- [ ] Degraded-mode UX verified on BOTH sides, all 3 escalation levels:
      non-blocking notice, local list keeps working, **no "please update" wall**.
- [ ] AAD binding confirmed — tampered/downgraded header fails decrypt.

## 6 · Ship + announce (memory: feedback-ship-announcements)

- [ ] Versions bumped in lockstep where relevant (`package.json`,
      `src-tauri/Cargo.toml`, `tauri.conf.json`); the iOS build number is
      made by the TestFlight workflow.
- [ ] Mac release run green AND `gh release view` shows the tag; the
      TestFlight run on GitHub ends with "is on TestFlight, ready to install".
- [ ] Tell the user, unprompted: Mac version + how it arrives (update banner),
      TestFlight version and build number, Dev vs real Buddy, and the exact things to check.

## When something slips through anyway

Write the regression as a TEST first (UI test / smokeTest case / sync vector),
watch it fail, then fix — this file exists because "swipe shows but doesn't
act" had every gate green except the one that didn't exist yet.
