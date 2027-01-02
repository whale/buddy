# Status — Buddy

_Last updated: 2026-12-27 (time zone fix approved by Whale for the next Mac release after 0.4.48; iPhone build still owed, live there: build 52)_

## Next

00. Buddy's update key is changing (2027-01-02, [RELEASE-UPDATER.md](RELEASE-UPDATER.md)). After the release that carries it: check that Whale's Macs run it. After the one after that installs too: with Whale's yes, remove the old `TAURI_SIGNING_PRIVATE_KEY` pair from GitHub.
0. iPhone half of the time zone fix: owed. It goes to TestFlight from GitHub's Mac, when Whale asks for it ([docs/TESTFLIGHT.md](docs/TESTFLIGHT.md)); the first send from there is still to come. It doesn't reach the Friends group: they stay on build 52 until Whale decides how they get versions. Never ask Whale to send it from a Mac. The Mac half (0.4.49) was tested in a browser and in iPhone unit tests, not in the installed Mac app. Don't ask Whale to test it; fix it if they report something.
1. The lost-typing fix (Mac 0.4.47) was never tested on real devices, nor was Japanese typing on the Mac. Don't ask Whale to test; if they report cut or split tasks, start here.
2. Make the version bump also update `src-tauri/Cargo.lock`. Today the auto bump leaves main's lock one version behind, so every cargo build dirties the file.
3. Fix iOS writing some deletion timestamps 1000x too large (milliseconds written into the seconds map). Harmless for now; needs an iOS build, so ship it with the next one.
4. When the next iOS build goes out to friends (only `pnpm ios:beta` announces one), check the iPhone "Update ready" card shows up and its "Update" button opens TestFlight. Build 52 (v0.4.44) has the card but can't announce itself; the next build is the first it can announce.
5. iPhone, Today: the last task is no longer cut off, typing in a long task wraps it, and tapping a task no longer moves the list up (pull request 193). It reaches the iPhone with the next TestFlight send (item 0). The morning planner on the iPhone shares its height the old way (`MorningView.swift`), which could cut a long task the same way; it is switched off there.

### Earlier Next items (from before the 2026-12-19 wrap, kept as written; 00 and 0 are done, see the Log)

00. Whale decides on fix/buddy-update-prompt: merging = Mac 0.4.47, whose banner then finds the NEXT release within 20 min / on wake / on reveal. Installed 0.4.45 still has the old 3-hour timer, so it finds 0.4.46 on its own within ~3 awake hours. The iPhone banner needs one iOS build (`pnpm ios:beta`), and only the build AFTER that can be announced to it (ios:beta publishes `ios-latest.json` to the `ios-build` pre-release).
0. Whale decides on the macOS 27.3 PR (fix/buddy-os27-1219): merge = Mac 0.4.46 release. No iOS code changed, so no iOS build is owed for it. After it installs: open Buddy, confirm tasks + iPhone pairing are still there (Tauri 2.13 changed the page URL to `tauri://localhost/`), tray click opens the menu, edge reveal works.
1. Whale checks the "Sent to today!" fix on both devices: update Mac (0.4.45 includes it) and iPhone to TestFlight build 51, send a Future task to Today, close the panel/screen, reopen — the row is gone on both; the 4 old stuck rows go after the first open+close.
2. Whale checks the edge reveal and drawer still behave on 0.4.45 (core-graphics 0.24→0.25 bump; compiled + tests passed, not run natively).

## Where it stands

- Latest releases: Mac 0.4.44 (2026-11-30, PR #177, sent-rows fix) confirmed; Mac 0.4.45 (PR #179, combined Dependabot updates) confirmed 2026-11-30 — first release on the new Actions versions, CI green. iOS 0.4.44 build 51 (2026-11-30) VALID on TestFlight, distributed to external testers.
- Dev machine: new Mac set up 2026-11-13. Xcode is now signed into the Apple account (2026-11-30) — required for `pnpm ios:beta` export, the fallback; the ASC API key lacks cloud-signing rights, so GitHub's Mac signs with a certificate. The update signing key is in 1Password (`buddy - BUDDY_UPDATE_KEY`); releases go through CI. iOS simulator here: iPhone 17, iOS 27.2 (`-destination 'id=A6B87B37-AC05-49E2-A314-A5399D01B8D1'`).
- Sandbox notes for agents: Playwright can't launch from Bash (use the Playwright MCP); `cargo` needs `CARGO_HOME="$TMPDIR/cargo-home"`; Xcode and the simulator run on GitHub's Macs (`.github/workflows/apple-build.yml`), never through a line for Whale to run.
- Buddy Cloud Supabase project (`awzkpkhsigbhfeklogzk`) on a paid org since 2026-09-28.
- Known limits (by design): cross-device order when both devices add at once; concurrent edits to one row resolve by tie-break.
- Not verified: sent-rows fix on real devices; 0.4.45 natively; real two-device sync of Future items (live sync harness passed).

## Open tasks

- [ ] The 6 open security alerts (glib, rustls x4, cookie) clear when fix/buddy-os27-1219 merges.
- [ ] `pnpm ui:smoke` can't run here: the global Playwright wants chromium-headless-shell 1259, not installed (`npx playwright install chromium-headless-shell` outside the sandbox).
- [ ] Owner confirms the edge on installed Mac (half-second rest reveals, also after idle).
  If it ever feels slow again: `grep edge-alive` in the diag log — `ticks`/300 = checks per second.
- [ ] Trim AGENTS.md (272 lines, limit 180) — doc-check flag.
- [ ] Owner checks build 50 on a real iPhone — keyboard + shrink-to-fit while drafting
  at a mid step, and the "N more" roll (only simulator-verified).
- [ ] Two-device check: add/edit a Future item on Mac 0.4.41, confirm it lands on the
  phone and back (live sync harness passed; real devices not yet).
- [ ] Consider: "N more ↓" contrast at lvl0 (20% black at 15px, matches Add — reviewer
  flagged as faint); Done-heading weekday edge in DST week (Mac + iOS match).
- [ ] Optional cleanup: delete the stale local branch `codex/task-limit-availability`
  (its 2 docs commits landed via #166).
- [ ] If cross-device add order ever bothers: add a creation stamp to deferred rows and
  sort by it (touches the sync wire — ship Mac + iOS together, RULE 5).

## Log

Newest first. Carried over from the old STATUS.md (original kept in [docs/history/STATUS.md](docs/history/STATUS.md)). The "Useful commands" block moved to AGENTS.md.

### Fix — 2026-12-27 — "I kept pressing Buddy on the full-screen window and it just kept coming back"

Not a bad build: the time zone. After Japan → US the list is dated a day ahead of the Mac. `maybeRollover()` took any date difference as a new day and rolled BACK to the earlier one (unplanned → planner opens), while `merge()` always keeps the later day, so closing the planner brought the later day back and it opened again. Reproduced with two real Buddy pages (drawer + Morning) on a fake native layer, switching Tokyo → New York live: every press of Buddy! re-opened it. In the code since the first commit. Fix (Mac + iPhone): a list dated ahead is kept until the calendar catches up; the Done tab uses the list's day meanwhile; iPhone day strings are always Gregorian. Second bug found on the way: closing the planner with the red button re-opened it at once; now it stays closed until the next wake. A held day that starts while the Mac is awake opens the planner once. New flows F22 to F25, two iPhone unit tests. An independent review tried to break it; its findings are fixed. Until the phone has the new build, a phone that is west of the list's day still rolls it back on opening: finished tasks leave Today early and show in Done a day later. Not checked: the diag log of the Mac it happened on (`pnpm diag`: look for repeating `rollover` + `morning-auto` lines), and the installed Mac app. Known limit: a Mac whose clock was once set far ahead keeps that date until the calendar reaches it. `test:settings` "dismissing a modal cannot leave a delayed full-width native window" fails on main too (its fake window has no addEventListener). Nothing for Buddy runs on the mini: releases build on GitHub's Macs, the site is on Vercel, Cloudflare only does DNS.

### Wrap — 2026-12-19 — PRs #182 and #183 merged (Mac 0.4.46 and 0.4.47), iOS build 52 on TestFlight

[#182](https://github.com/whale/buddy/pull/182) (Mac 0.4.46): lost-typing fix, tray icon template, log timestamps, sync doctor treats blob.ct as ciphertext, `docs/flows.md` + `pnpm test:flows`; its Cargo.lock closed the 6 Dependabot alerts (rustls x4, glib, cookie). [#183](https://github.com/whale/buddy/pull/183) (Mac 0.4.47): update checks every 20 min, on wake and on panel reveal; iOS "Update ready" card (button says "Update", Whale's pick) that opens TestFlight, fed by `ios-latest.json` on the `ios-build` pre-release. iOS build 52 (v0.4.44) is VALID on TestFlight and has the card. Whale updated both devices and is testing typing. Known: iOS deletion timestamps 1000x too large; Cargo.lock lags the version bump; the flashing was not reproduced natively (only a defensive fix shipped). Unverified: typing and Japanese input in real Mac WebKit, native relaunch after Install, the card on a real iPhone, XCTest AppUpdateTests in Xcode. Old work copy `.claude/worktrees/buddy-os27-1219` (only Cargo.lock drift) is left to remove.

### Fix — 2026-12-19 — "I'm not seeing the update; I shouldn't have to quit Buddy"

0.4.46's latest.json, platforms and signature check out against the app's public key (verified with Ed25519 + BLAKE2b; it is GitHub's Latest release). The installed 0.4.45 had simply not looked yet: it checks 2.5 s after launch, every 3 hours (a timer that stops while the Mac sleeps) and on window focus, which the panel almost never gets; the release was 4 minutes old. Failures were also invisible (trace() goes to stderr). Now: a 1-minute wall-clock tick checks every 20 min, plus on wake/unlock and every panel reveal (60 s throttle, retry in 2 min after a failure), failures and a 6-hourly "none" go to the diag log, main window only, Install saves state first. iOS: new "Update ready" card mirroring the Mac banner, opens Buddy in TestFlight when `ios-latest.json` names a newer build. Flows 23/23 (new F21 timer/wake/reveal/Install), smokeTest 62/62, cargo test pass, iOS logic checked with a macOS harness (Xcode not run).

### Fix — 2026-12-19 — "didn't save the task I added" + "something flashes"

Not saved: reproduced in the browser on main. Tick a task off, click Add, type at normal speed: the Donezo change re-draws the list ~1.2s later, tears the text field out mid-word, and the rest of the typing hits shortcuts ('a' opens a new row), so one task comes out cut or split. Any re-draw while typing did the same. Fix: the re-draw re-opens the field with its text and caret; Add commits the row you were editing; an input method's confirm-Enter (keyCode 229) no longer ends the edit. Flashing: not reproduced (needs the native app); the diag log shows ~2,300 native "hide" events against 24 reveals in six days, each re-setting the tucked window's size and position, so those repeats are now skipped. New: `docs/flows.md` + `pnpm test:flows` (19 flows, a screenshot each). Also found (not fixed): iOS writes some tombstones in ms into its seconds map, so they reach the wire 1000× too large (two seen in the Mac state); harmless today, fix needs an iOS build.

### Check — 2026-12-19 — macOS 27.3 (installed 2026-12-15 16:08 UTC)

Diag log (13–19 Dec): no Buddy crash reports; edge watcher healthy (~54 checks/s, reveals logged); webview timers still every 60s after the update (no WebKit 27.3 hidden-page throttling seen); sync errors only in sleep windows, same before and after the update. Mac, server and stats agree (3 active, 5 Future, 181 history days, v173). The two "missing" Today rows were one completed 18 Dec and one deleted 17 Dec 03:17 UTC (tombstone with a fractional-ms stamp, which points to the iPhone; unverified). Branch fix/buddy-os27-1219: cargo update (Tauri 2.13.1, #181, 6 security alerts), ISO timestamps on native diag lines, tray `icon_templated`, sync doctor reads wire-2 rows (it printed "today=0 future=0" for a full bucket). cargo check/test (debug + release check) pass, smokeTest 61/61 via Playwright MCP.

### Deps — 2026-11-30 — combined Dependabot PR #179 (→ Mac 0.4.45)

Merged #173–#176 as one branch: base64 0.23, core-graphics 0.25, 8 minor/patch crates, GitHub Actions majors (send-mail v24 inputs checked against its action.yml). `cargo check` + `cargo test` passed locally; release CI green, v0.4.45 published with all 3 assets.

### Ship — 2026-11-30 — Mac 0.4.44 + iOS TestFlight build 51

Shipped the sent-rows fix on both rails: Mac v0.4.44 (GitHub release confirmed), iOS 0.4.44 build 51 VALID on TestFlight and distributed to external testers. First iOS release from the new Mac: export failed until Xcode was signed into the Apple account (the ASC API key lacks cloud-signing rights — passing it to xcodebuild gives "Cloud signing permission error"; don't retry that route).

### Fix — 2026-11-30 — "Sent to today!" rows lingered for days

Rollover deleted sent rows with a plain filter; the iPhone's copy re-added them on every sync (absence never wins the union). Now both platforms clear sent rows when the window closes (Mac: panel close / drawer tuck; iOS: leaving Future / backgrounding) — only rows that device showed — plus all at rollover. Each clear writes a done-mark at v+1 that `mergeDeferred` judges on both platforms, so a peer undo still wins (adversarial review caught a task-loss race with plain tombstones). Mac smokeTest 61/61, iOS 173 tests pass (5 live skipped). Simulator on this Mac: iPhone 17, iOS 27.2 (`-destination 'id=A6B87B37-AC05-49E2-A314-A5399D01B8D1'`).

### Setup — 2026-11-13 — new Mac

- Installed Buddy 0.4.42 to /Applications (codesign verified, running).
- Dev toolchain: Rust via Homebrew `rustup` (PATH added to `~/.zshrc`), fastlane, global `@playwright/test` (needed by `pnpm ui:smoke`), `pnpm install`.
- Verified: `cargo check` passes; `pnpm ui:smoke` 4/4; iOS Release build for device signs automatically (Apple Development, team T9TX6U9WDB) with no upload.
- Not on this Mac (owner chose not to recover): the OLD updater key `~/.tauri/buddy-updater.key` — its only copy is the GitHub secret, needed for one more release; the new key is in 1Password; local releases (RELEASE-UPDATER.md) not possible here.

### Shipped — 2026-10-21 — Mac 0.4.42 (edge reveal timing)

Field report: resting on the right edge did nothing until ~3s. Diag log showed the edge
watcher alive but running at 7–14 ticks/s (App Nap throttles its 16ms sleep), so the
31-tick "500ms" dwell took 2–4s. PR #168 measures the reveal dwell (500ms) and hide grace
(160ms) with `Instant`. Verified: installed 0.4.41 ignored a 0.7s touch (repro); dev build
forced to 125ms ticks ignored 0.3s and caught 0.7s (`edge-reveal`). Release run
39621086693 succeeded; GitHub v0.4.42 has DMG, Buddy.app.tar.gz, latest.json. Not yet
verified on the installed 0.4.42. Note: terminal-launched dev builds are not napped
(~53 ticks/s) — simulate by raising TICK_MS. Also merged #169 (project-shape docs).

### Shipped — 2026-10-01 — Mac 0.4.41 + iOS 0.4.41 (50)

PR #165 merged (squash ff85afb); Mac release run 36924585708 succeeded. GitHub
v0.4.41 published with DMG, Buddy.app.tar.gz and latest.json; the owner's Mac reports
0.4.41 after updating. iOS build 50 (0.4.41) uploaded via `pnpm ios:beta`; App Store
Connect confirms VALID and distributed to external testers (Friends).

What shipped (Mac + iOS): add items directly in Future with Today's Add UX; Future
fills the panel, shrinks text/rows step by step to the "Sent to today!" size, then
scrolls under a sticky Add with a quiet "N more ↓" count; sent rows on top, compact;
"Future (n)" / "Done (n)" tabs; Done pages 30 completed items. iOS addInk lvl1 token
parity fix. Fastfile `BETA_INTERNAL_ONLY=1` = just-me TestFlight build (used for
build 49 during design iteration).

Verification: `pnpm test:future` 29/29 (WebKit + Chromium) plus ui:smoke, test:edit,
test:settings, test:merge, test:crossbuild; iOS unit 171 + UI 27, 0 failures; Release
builds sim + device. Six adversarial review rounds (3 Mac, 3 iOS), all CONFIRMED
findings fixed with regression tests (incl. a 10–100× Future render slowdown and
iOS keyboard/overflow bugs). Live two-device sync run converged. Not verified: real
iPhone hardware beyond TestFlight install.

Known limits (by design): cross-device order when both devices add at once;
concurrent edits to one row resolve by tie-break.

Handoff (end of session 2026-10-01): clean tree after the docs-fold merge (#166).
Review: update Buddy on Mac (banner → 0.4.41) and iPhone (TestFlight build 50), open
Future, add items, watch rows shrink → "N more ↓" on a long list; Done tab → Load more.
Tests: `pnpm test:future` (+ ui:smoke, test:edit, test:settings, test:merge,
test:crossbuild); iOS `xcodebuild test` per RELEASE-CHECKLIST §1.

Next:
1. Owner checks build 50 on a real iPhone — keyboard + shrink-to-fit while drafting
   at a mid step, and the "N more" roll (only simulator-verified).
2. Two-device check: add/edit a Future item on Mac 0.4.41, confirm it lands on the
   phone and back (live sync harness passed; real devices not yet).
3. Consider: "N more ↓" contrast at lvl0 (20% black at 15px, matches Add — reviewer
   flagged as faint); Done-heading weekday edge in DST week (Mac + iOS match).
4. Optional cleanup: delete the stale local branch `codex/task-limit-availability`
   (its 2 docs commits landed via #166).
5. If cross-device add order ever bothers: add a creation stamp to deferred rows and
   sort by it (touches the sync wire — ship Mac + iOS together, RULE 5).


### Infra — 2026-09-28 — Supabase outage fixed, project moved to paid org

**What happened:** the Buddy Cloud project (`awzkpkhsigbhfeklogzk`) was paused
(INACTIVE) by its free org from 2026-09-24 → Mac logged `sync-error` "Load
failed" every minute; Mac ⇄ iOS sync was down for ~4 days.

**Fixed:** project transferred into the paid Pro org "hi-whalefyi's projects"
(the old free org was then deleted), then restored through the Management API
`POST /v1/projects/{ref}/restore` (~4 min). Transfer does NOT unpause a project.
Project ref, URL, and anon key are unchanged → no app code or config changes.

**Verified:** project `ACTIVE_HEALTHY`; `pnpm sync:validate` 10/10;
`pnpm sync:live` 4/4 (the first run right after the restore failed while the
server warmed up); the Mac log shows successful syncs + `sync-peer-seen ios`;
the user confirmed on the iPhone that sync works. `sync:doctor` "split brain" =
the Dev container on its own bucket (expected), not real Buddy vs iPhone.

**CLI access:** a never-expiring `SUPABASE_ACCESS_TOKEN` in `~/.config/secrets.env`
(the old one was expired → 401). Run CLI calls through `zsh -ic '…'` so the key loads.

**Follow-up idea:** Buddy can't tell a *paused server* apart from other sync
failures — consider surfacing "server unreachable for >1h" in diagnostics/UI.

### Shipped — 2026-09-16 — Mac 0.4.40 + iOS 0.4.40 (48)

PR164 merged; Mac release run 35112725517 succeeded. GitHub v0.4.40 and live
latest.json confirmed, both darwin-aarch64 and darwin-x86_64 available. Installed
through the actual Buddy update banner, app relaunched; /Applications/Buddy.app
reports 0.4.40, codesign verification passes, spctl accepts Notarized Developer ID,
and lipo confirms x86_64 + arm64. Production tasks remained visible after relaunch.
Final native QA screenshot showed centered modal, solid left OK without automatic
outline, no duplicate inline explanation; OK/Escape restore narrow settings.

iOS 0.4.40 (48) release archive/upload completed. Direct Apple API confirms VALID,
internal IN_BETA_TESTING and external IN_BETA_TESTING. Existing testers can update.
Final source commit df885d3. Release evidence: /private/tmp/buddy-final-release/,
latest.json, mac-release.log, testflight48.log, apple48.log.

All earlier blocked/pending checkpoints below are historical and superseded.


### Final cleanup — 2026-09-16

Removed the duplicate inline lower-limit explanation on both platforms. Mac keeps
a native hover tooltip and accessibility description; tapping opens the single
centered modal. OK uses a solid primary style; focus ring appears only after Tab.
Native Mac launch now authorized and successful: centered modal inspected, OK and
Escape restore the narrow settings drawer. Native final appearance inspected.
Mac browser 1280×800 and 452×800, all three themes inspected; iPhone 17 Pro and SE
settings/modal screenshots inspected, no duplicate panel. Updated Mac tests 25/25
and iOS dialog suites 2/2 on both devices passed. Earlier full-suite, live-sync and
skeptical review results still apply. Final cleanup review: n/a, trivial UI removal
and focus styling, no task/sync mutation changes.
iOS build 48 upload started; Mac PR164 ready for release. Do not infer publication
until GitHub and Apple confirm it. Evidence: /private/tmp/buddy-final-release/.


### Latest delivery — 2026-09-16 — iOS 0.4.40 (47) live, Mac blocked

User explicitly requested shipping everything again. Latest copy is now uploaded
as iOS **0.4.40 (47)**. Fastlane and the wrapper completed successfully. Apple
direct API confirms VALID, internal IN_BETA_TESTING, external IN_BETA_TESTING;
beta review APPROVED. Both tester audiences can update through TestFlight.
Logs: `/private/tmp/buddy-final-release/testflight.log`, `apple-final.log`.

Mac is still 0.4.39. Latest QA bundle rebuilt; settings 18/18, smoke 4/4, merge
3/3, cross-build 3/3 and live sync 4/4 re-passed on current source. Native launch
remains blocked pending explicit approval of “Buddy Settings QA”; an asynchronous
question was sent again. Do not bypass the previous safety rejection. PR #164
stays draft, not merged. No Mac release or installed-app replacement performed.


### Copy follow-up — not released

Both dialogs now say “Your list needs room” and explain: “You have 5 active tasks.
To lower your limit to 3, first complete 2 tasks or move them to Future.” Counts
and singular/plural are dynamic; the entire description stays regular weight.
This replaces the copy in uploaded iOS build 46; a subsequent build is needed.
Mac native-launch approval remains outstanding. Copy tests/visual artifacts:
`/private/tmp/buddy-copy-*`.


### Release checkpoint — 2026-09-16 — iOS 0.4.40 (46), Mac pending

- User requested a new release with the single OK button on the left, plus iOS visuals.
- Commit `c283dab`, draft PR https://github.com/whale/buddy/pull/164.
- iOS **0.4.40 (46)** archive/upload succeeded; App Store Connect confirms VALID,
  internal IN_BETA_TESTING, external WAITING_FOR_BETA_REVIEW as of 11:05 Rome.
  Assigned to Friends through the existing fastlane lane. Do not claim external
  testers can update until Apple approves. Hosted config restored cleanly.
- Mac remains **0.4.39**. PR is intentionally draft, not merged (main auto-releases).
  Native QA launch was blocked by computer-use safety review pending explicit
  user approval to launch “Buddy Settings QA”. Asynchronous approval question is
  outstanding. Do not bypass it through shell/another launcher.
- User was shown the corrected iPhone screenshot before committing. Native iOS
  screenshots inspected in all 3 themes on iPhone 17 Pro and SE; largest text
  scrolls while left OK stays visible. Final 2-test dialog suite passes on both.
- Logs/results/screenshots: `/private/tmp/buddy-ok-release/`. TestFlight log and
  Apple status are `testflight.log` and `apple-status.log`; final test bundles are
  `ios-approved.xcresult` and `ios-small-approved.xcresult`.
- Next: after explicit launch approval, verify Mac native centering, OK/Escape
  restores narrow drawer without click interception, and Morning handoff. Then
  mark PR ready/merge, wait for signed/notarized 0.4.40 Mac workflow and verify
  GitHub tag + updater manifest. User also requested relaunch of the new release.

### Local follow-up — centered limit explanation (release requested)

The latest requested design is an explanatory Buddy modal, not task selection or
move confirmation. Single **OK** aligned left, no Cancel. Mac uses a top-layer
HTML dialog and serialized full-screen native sizing; Morning dismisses it before
opening. iOS presents the matching full-screen overlay with a compact, measured
card and scrollable content at large Dynamic Type. Neither action mutates tasks or
the limit. Both platforms keep unavailable options dimmed.

Native Mac QA launch is waiting on explicit user approval after the computer-use
safety gate rejected running the local test bundle. Do not claim native centering
or release verification until this is observed. iOS 138 unit tests (5 local-backend skips) and all 10 existing interaction tests
passed; final dialog tests pass on iPhone 17 Pro + SE at default and largest
Dynamic Type. Inspected screenshots in all three themes; text scrolls with OK
fixed below it at large sizes. Mac settings 18/18, smoke 4/4, merge 3/3,
cross-build 3/3, live sync 4/4 and Rust check pass. Read-only sync doctor still
flags the already-known stale DEV bucket versus installed app, not a new regression.
iOS 0.4.40 (46) upload completed; see checkpoint above. Release logs and screenshot results:
`/private/tmp/buddy-ok-release`.

### Earlier local follow-up — unavailable lower limits (not released)

User replaced 0.4.39's automatic overflow-confirmation design: lower choices must
be dimmed until the active list fits. Implemented on `codex/task-limit-availability`.
With five active tasks, 3/4 are unavailable; hover/focus/tap explains exact removal
count. User completes or manually moves tasks first. Mutation guards on both
platforms reject over-cap selection; changing this preference never relocates tasks.
Existing concurrent-sync overflow preservation stays intact for lossless merging.

Checks: Mac settings 16/16, merge 3/3, cross-build 3/3, live sync 4/4 and smoke 4/4
pass. iOS 138 unit tests (5 local-backend skips) + new interaction test pass; small
phone three-theme interaction pass also succeeds (retry after simulator boot busy). Skeptical source review found no blocking issue.
Mac controls inspected at 452×900 in all themes and 452×650; iPhone native test
screenshots inspected with the explanation visible on iPhone 17 Pro and SE. No new release uploaded yet.


### Release checkpoint — 2026-09-16 — 0.4.39

User explicitly authorized shipping to all users. Feature PR #163 merged.
- **Mac 0.4.39 published**: signed/notarized universal release workflow
  `35031597706` succeeded. The live `/releases/latest/download/latest.json`
  serves 0.4.39 with Intel and Apple Silicon entries. Release:
  https://github.com/whale/buddy/releases/tag/v0.4.39
- **iOS 0.4.39 (45)** uploaded and VALID. Apple reports internal IN_BETA_TESTING,
  external WAITING_FOR_BETA_REVIEW. Verified build assignment to both existing
  internal “Buddy To Do App Testing” and external “Friends” groups. Each currently
  has one tester. Do NOT claim external testers can update until Apple approves.
- Final release run: Mac smoke/merge/crossbuild/settings + sync validation pass;
  Rust check passes. Full iOS: 138 unit tests (5 local-backend skips), all 10 UI
  tests pass. Prior hosted live sync 4/4 and mutual unlink 1/1 pass.
- Native lifecycle/physical-device gaps in FEATURE-PLAN section 9 remain explicitly
  unobserved; release authorization is not a claim that those checks were run.
- Read-only sync doctor still flags the previously documented stale DEV bucket
  versus installed container. No personal pairing/data changed to “fix” diagnostics.
- Release logs: `/private/tmp/buddy-039-testflight.log`,
  `/private/tmp/buddy-039-apple-status.log`, `/private/tmp/buddy-039-mac-release.log`.
- Hosted cloud source injection restored cleanly after archive. No credentials
  committed. No automatic overnight implementation run is active.

The earlier work-in-progress checkpoints below are historical, superseded by this
release record. Apple external beta approval remains the only distribution gate.


### Current local work — 2026-09-16

Branch: `codex/buddy-settings-and-quiet-opening`. **Unreleased.** User clarified:
start immediately; morning switch on Mac only. Scheduled heartbeat is PAUSED.

Implemented Mac-only local automatic-Morning switch, optional ⌘⌥B (off by default),
removed global bare-backtick trigger and passive focus calls, and synced 3–6 active
task limits on Mac/iPhone. Reduction confirms overflow to Future; warning colors,
slot gates, restore/rollover and Boss threshold follow the limit. No task deletion.

Detailed review, math, scope, evidence and still-owed checks:
`FEATURE-PLAN-2026-09-15.md` sections 6–9. Native QA used a separate bundle identifier
and disposable simulators; no production app replacement or release. Do not merge
main until remaining native wake/typing and real paired-device checks are completed.

Follow-through: hosted live sync 4/4 + unlink 1/1 pass; settings 16/16; iOS 138
unit tests (5 local-backend skips) + 1 UI test pass. Native shortcut off observed.
Physical phone QA install and disruptive sleep/wake checks await user permission.

The historical release information below has NOT been refreshed by this feature work.


_Last updated: 2026-09-02. Branch `main`. Latest **Mac**: **`v0.4.36`** (PR #160 merged; the auto-release run was still in progress at wrap — confirm with `gh release view v0.4.36`). Latest **iOS**: **TestFlight `0.4.34 (build 44)`** — unchanged; this session was Mac-only by design (no shared plumbing touched). Live docs: THIS file + `RELEASE-CHECKLIST.md` + `SYNC-COMPAT.md` + `VALIDATION.md`._

### Session summary — 2026-09-02 — "I scanned the QR and the Mac didn't respond" (Mac v0.4.36)

Field report: phone scanned the pairing QR and showed sync; the Mac's Settings pill sat on
"Waiting for iPhone…" with no response. Diag + `pnpm sync:doctor` showed the phone HAD joined
(bucket v1→v3, v2 written by the phone). The gap was UI, not sync: `syncShowQR` only cleared
when Settings closed — nothing watched for the peer arriving. The wire-2 envelope already names
its writer's platform (`writer.plat`: mac / ios / web), so the fix is a **peer-join doorbell**:
`makeEncryptedStore.pull` surfaces `writer`, `syncOnce` calls `notePeerWriter()` right after
the unlink-marker check, and the first pass that reads a blob written by ANOTHER platform hides
the QR, flips the pill to "Synced HH:MM · bucket", and logs `sync-peer-seen`. Own echo never
trips it; `syncPeerPlat` resets on connect / resync / unlink.

Also learned while reading the log:
- `sync-skipped-editing reason:poll` in a burst is NORMAL while the user is typing a task —
  the post-blur `change` pass catches up (it did: pushed v3 twelve seconds later).
- The event log shows TWO tick writers in one process (one `vis:visible showing:false`, one
  `vis:hidden showing:true sync:false`) — a second webview (morning/celebration window) loads
  `index.html` and has no `syncStore`. Looks harmless (it never syncs) but it is unexplained.
  Parked; see "still owed".
- `sync:doctor` still flags the stale DEV container (bucket `0dc16090`) as split-brain. No dev
  process was running; it is noise until the DEV container is re-paired or wiped.

#### Verified (2026-09-02)
- `pnpm test:merge` — mergeTest / syncTest (new #36) / skewTest pass; `smokeTest` 51/51.
- New live two-device test in `scripts/buddy-two-device.spec.js` ("pairing view ends on its own
  once the phone writes the bucket"): a browser "phone" writes as `ios` (harness hook
  `__buddy.setWirePlatform`) against the REAL backend; the Mac's pill flips with no Settings
  close. Screenshots reviewed (RULE 4). Full spec 3/3 live.
- Adversarial review (RULE 6) on stale-bucket reuse, re-entrancy/QR redraw, web-vs-mac,
  writer-less wire-1/hybrid blobs, unlink ordering, test hygiene — no findings.
- Red-state sweep n/a — no colour/border/token changes (status text + visibility only).

#### NOT verified / still owed (2026-09-02)
- **Native (real Buddy.app) observation of the flip** — Playwright only. The user's own phone
  was paired BEFORE this shipped, so the next real scan (Resync or a friend's pairing) is the
  first native proof. Diag line to look for: `sync-peer-seen {plat:"ios"}`.
- v0.4.36 release assets not yet confirmed at source (run was in progress at wrap).
- The second tick-writing webview (above) — identify it and decide whether it should log at all.
- New harness hooks (`setWirePlatform`, `renderSyncUI`, `openSettings`, `closeSettings`) are
  test-only and live on `window.__buddy`; nothing in-app calls them.

### Session summary — 2026-08-08/12 — Two field reports: resurrecting tasks, and a cap that lied

Shipped **Mac v0.4.32 / v0.4.34** and **iOS TestFlight build 42 / build 44**. Two separate
bugs, four adversarial reviews, and one bad merge worth remembering.

#### 1. "I checked off Ghost pricing pages and it keeps coming back" (Mac 0.4.32 / iOS build 42)

`today.items` is a CRDT merged by union keyed by id. Every destructive op in Buddy emits a
tombstone — **except the day rollover**, which expressed "drop the completed rows" as pure
ABSENCE. Absence never wins a union, so the peer that never saw the completion re-added its own
still-active copy, every morning. Rollover also RE-MINTED carried-forward tasks (`newItem(text)`
→ new id, v back to 1), so the two devices minted different ids for the same task each day and
merge could not tell a carry-over from a task you just typed.

- **`doneTombs`** — new wire field `{id: {v, t}}`, the version at which a rollover archived an id
  as done. Version-aware so a later undo still returns. Paired with a plain tombstone so an
  UN-UPDATED peer converges instead of push-fighting every 1.5s.
- **`merge()`'s different-date branch** took the calendar-later day's list WHOLESALE — no
  tombstones, no marks. That is the branch the bug actually lands in (one device rolled, one
  didn't), and it silently undid genuine deletes too.
- Rollover carries items forward with the SAME id and v. History rows keep the REAL item id +
  `ord` (the positional `h-<date>-<i>` key only LOOKED stable — the index is that device's list
  position, so the union collapsed two different tasks into one, destroying a text and moving a
  checkmark).
- Restore paths skip tombstoned/done-marked rows (a second resurrection route).
- **Background sync**: the Mac only PULLED while the drawer was on screen, so it pushed all day
  and never pulled — the phone's day then landed in one lump and tripped the red alarm. Now
  two-speed: 1.5s visible, one catch-up pass a minute otherwise.

#### 2. "I was at 5 tasks and it wouldn't let me add the 6th" (Mac 0.4.34 / iOS build 44)

`renderToday()` wipes and rebuilds every row, and the ONLY thing that commits typed text or
cleans up a blank row is the contenteditable's `blur` handler — which **WebKit does not fire when
the focused node is REMOVED** (Chromium does). So any foreign render (ticking ✓ on another row,
the Donezo morph ~1.2s after a completion, a sync adopt) stranded the just-added row with
`text:''`. That corpse counts toward HARD_CAP → five visible tasks, Add row gone, no explanation.
A stranded row that still had TEXT also left `editingId` dangling, which makes the global key
layer inert AND blocks re-entering that row — the report's second face ("pressing return wasn't
sticking").

`pruneStrandedBlanks()` sweeps untitled actives every render, guarded by **DOM liveness**
(`liveEditId()`), plus `pendingAddId` for the frame between `addAndEdit()` and `startEdit()`.
`render()` calls `editingActive()` to heal an orphaned guard. iOS got `sweepStrandedBlanks()`.

### Verified
- Mac 18 Playwright specs · `sync:validate` 10/10 · iOS 130 tests, Debug AND Release.
- Both regression suites confirmed FAILING without their fix, in BOTH engines.
- New `scripts/buddy-crossbuild.spec.js` boots one page on `origin/main` and one on the branch —
  the only thing in the repo that can fail on an updated-Mac vs old-iPhone divergence.
- Live two-device backend test reproduces the resurrection field report end to end.
- **Native, observed** (RULE 4): with Buddy occluded, `tick` fires every 60s — a TUCKED drawer
  reports `visibilityState: "visible"` with `buddyUiShowing()` false, and macOS does NOT suspend
  those timers. Both halves of the background-sync fix confirmed on the real app.
- Release assets confirmed at source (`gh release view`, ASC build list).

### NOT verified / still owed
- **The edit fix (0.4.34) was never verified natively** — Playwright only, not the shipping
  WKWebView. Needs Buddy quit (single-instance lock).
- **Typing AFTER a foreign render still goes nowhere.** Deliberately out of scope: the real fix is
  to not tear the edited row out of the DOM at all. Restoring focus afterwards races every other
  focus mover and was measurably WORSE (see JOURNAL).
- `liveEditId()` is PER-WINDOW: the morning planner is a separate webview, so a drawer-side render
  can sweep a blank it is editing. Bounded (blank actives are stripped on every reconcile, no
  tombstone written), documented in code, not fixed.
- Pre-existing history rows corrupted by the old positional-id merge are NOT rewritten; they age
  out. Days archived across the upgrade boundary may show a task twice (transitional, self-limiting).
- iOS `isEditing` heals only on foreground; a sheet presented over a live editor is untested
  (needs XCUITest).
- `ECOSYSTEM.md` + `PAYMENT-PLAN.md` STILL uncommitted drafts (public-vs-private decision pending).

### Next milestone
Confirm v0.4.36 at source and watch for the first native `sync-peer-seen` on a real pairing.
Then the carried-over item: native verification pass of the 0.4.34 edit fix, and decide whether
to fix the "typing after a re-render" root cause properly (don't tear the edited row out of the DOM).

### Session summary — 2026-07-28 — Mac v0.4.29: Morning actually summons on wake/unlock

**The v0.4.27 "refresh Morning state on wake" summon was dead code.** It hung off
`tauri::RunEvent::Resumed`, which never fires on macOS sleep/wake (startup/mobile-lifecycle
event only). Field evidence: diag log frozen through the 9:02 unlock — no `system-resume`,
no sync polls, Morning stayed buried behind Ghostty. Fix (PR #150 → **Mac v0.4.29**):

- **Rust:** `register_wake_observers` — `NSWorkspaceDidWakeNotification` (workspace center) +
  distributed `com.apple.screenIsUnlocked`, via objc2/block2; each emits the existing
  `buddy://system-resumed` after 800ms (lets loginwindow hand focus back before the raise).
  Observer tokens deliberately leaked (`mem::forget`) — app-lifetime.
- **JS:** `resumeMorningCheck` gained a busy + 5s debounce guard — wake and unlock both fire
  within ~1s (adversarial-review catch), and it rate-limits spoofed distributed notifications.

**Verified:** live dev test — posted a fake `com.apple.screenIsUnlocked` (Swift one-liner),
Morning raised over all windows, frontmost=Buddy via `lsappinfo`, diag chain
`system-resume → morning-open` · `smokeTest()` 47/47 · v0.4.29 release assets confirmed at
source (`gh release view`). **Not yet verified: a real overnight unlock** (800ms delay is a
judgment call) — check the morning after updating to 0.4.29.

**Outstanding / notes:**
- iOS mirror: n/a — Mac-window-only affordance (RULE 8 decision, not a lapse).
- iOS `MARKETING_VERSION` still 0.4.27 — bump to match on the next iOS ship.
- `ECOSYSTEM.md` + `PAYMENT-PLAN.md` STILL uncommitted drafts (public-vs-private decision
  pending, see 07-21 notes). Now 7+ days old.
- Separate observation, unexplained: the two webviews' sync polls froze at 06:54 EDT while the
  machine later woke at 9:02 — expected while asleep, but worth watching whether polls resume
  promptly after 0.4.29's wake events (they should: `system-resume` triggers `syncNow`).

### Session summary — 2026-07-20/21 — iOS Boss Mode (mirrored + synced), RULE 8, and two iOS fixes

Shipped to **Mac v0.4.27** + **iOS TestFlight build 40 (0.4.27)** (Apple-confirmed). This batch was iOS-only feature/UI work mirroring existing Mac behaviour, plus a new process rule; each Mac release here was a no-op lockstep rebuild (no Mac code changed).

**iOS Boss Mode — mirrored the Mac, WITH cross-platform sync (0.4.26).** At 5+ done, a row offers "Move to done, and make room for more?" → sweeps finished tasks off the Today list (they stay in the Done tab, roll over, sync). `BuddyTask.clearedAt` is a computed field backed by the per-item `extras` bag (epoch-ms, matching the Mac's `item.clearedAt`), so it rides the EXISTING wire with ZERO merge/contentKey change — a sweep on either device mirrors to the other. `bossMove` v-bumps to carry the change; `clearedAt` resets on cycle/complete/restore. Adversarial review confirmed the sync solid and caught a fit-math bug (the Boss row was unbudgeted in `RowFit` → could clip the bottom row; fixed).

**RULE 8 (CLAUDE.md).** Standing directive: every feature must consider the OTHER platform and ASK the user whether to mirror it (functionality + sync) before it's called done.

**Two iOS fixes (0.4.27).** (1) Boss row message padding 20→32 to align with task rows. (2) The celebration burst never fired on a REAL completion — only the forced `.task` fixture worked. Root cause (found by on-device observation): `TimelineView(.animation)` + `Canvas` silently never starts its clock when the overlay is CREATED via an async state change (a tap callback). Fix: celebration is now ALWAYS mounted + trigger-driven (`.id(celebrationTick)`), uses `.periodic` (deterministic schedule), and gates the `TimelineView` on the populated particles so it's created in the post-`launch()` re-render — which is what makes it tick. Adversarial-reviewed after the fact: no idle battery drain, no touch-swallowing, safe on rapid completions, Mac-parity constants untouched.

**Verified:** iOS 101 unit tests · Boss row on device (lvl0 + lvl2) · clearedAt wire round-trip + merge + "per-item-v beats savedAt" tests · celebration burst confirmed full-screen + uncut on a real completion (new DEBUG `celebration-real` fixture) · `pnpm sync:unlink` two-device live · Mac v0.4.27 assets + iOS build 40 VALID (both at source).

**Outstanding / notes:**
- iOS-only features still cut a no-op Mac release for version lockstep. Weigh `[skip release]` vs lockstep per change (currently choosing lockstep).
- `ECOSYSTEM.md` + `PAYMENT-PLAN.md` are uncommitted drafts. **PAYMENT-PLAN §5 says it updated HOSTED-PLAN.md but never did** — HOSTED-PLAN still lists "Lemon Squeezy vs Paddle" (decided: Polar) + "buddy.whale.fyi" (decided: kuma.wimpdecaf.com), and frames the pass backend as "someday" vs PAYMENT-PLAN's day-one blocker. **User decision pending** before committing those drafts.
- Minor deferred: iOS morning planner shows done tasks (Mac hides them) — pre-existing parity gap, unreachable for cleared items.

### Session summary — 2026-07-19/20 — sync never deletes tasks + mutual unlink

Two features, both shipped to **Mac v0.4.25** + **iOS TestFlight build 38 (0.4.25)** (Apple-confirmed). Both are shared sync plumbing → byte-parallel Mac (`dist/index.html`) + iOS (`ios/Buddy/Sources/Sync/*`), each caught a real bug in adversarial review (RULE 6) that the happy-path tests missed.

**1. Overflow → Future (sync never silently deletes a task).** When the UNION of two devices' active tasks exceeds the 6-task cap, the over-cap tasks are now MOVED to Future (undated) instead of dropped, with a **synced, dismissible notice** ("Sync combined N tasks. M overflow tasks have been moved to the Future tab.") + a Future button. **Mac tasks (lowercase UUID ids) keep the 6 slots; iPhone tasks (uppercase ids) overflow first** — encoded in the id so both devices compute the identical result. Relocation happens inside `merge()`, reuses each item's own id, and an invariant keeps a parked id off the active list (deterministic, converges — verified by a 400k-merge fuzz + the two-device live test). New synced field: `syncNotice {combined,moved,dismissed}`, in `blobContentKey` so a dismiss propagates. Review fix: counts are truthful (only tasks ACTUALLY relocated this merge count; `keptActiveCount` read after the invariant filter).

**2. Mutual unlink (unlinking one device breaks the link for BOTH).** The unlinking device stamps the shared bucket with a synced `unlinkedAt` marker (transport-only — read RAW in `syncOnce` before any merge, NEVER merged or adopted), then clears its own syncKey so reconnect is a fresh QR pair. The peer sees the marker on its next pass, self-unlinks, keeps its own tasks, and shows "Your Mac unlinked this device. Pair again to sync." **Review caught a CRITICAL concurrent-sync race**: an in-flight pass overlapping the unlink tap CAS-conflicted and folded+repushed the marker — which on Mac LEAKED it into local state (`extras` → permanent, unrecoverable re-pair breakage) and on iOS ERASED it (peer never unlinks, user falsely told it did). Fixed at the root: `syncOnce` reads the marker in the CAS-retry loop too and BAILS; `pushUnlinkMarker` retries so it reliably lands; Mac added `unlinkedAt` to `DROP_WIRE_KEYS`; `handlePeerUnlink` guards on still-linked; iOS surfaces a failed/offline unlink honestly.

**Verified:** Mac `syncTest` 38/38 (+ overflow, Mac-priority, notice, dismiss, overlap, mutual-unlink detection, concurrent-race) · Mac `mergeTest` ok · iOS 95 unit tests (+ same coverage + Mac↔iOS contentKey byte-parity pin) · `ui:smoke` 4/4 · **`scripts/buddy-unlink-live.spec.js`** two-device LIVE mutual unlink on real Supabase · overflow banner + iOS unlink note confirmed on both platforms (lvl0/lvl1/lvl2). New `__buddy` test hooks: `syncUnlink`, `syncPeerUnlinked`. New iOS screenshot fixtures: `sync-notice`, `sync-notice-lvl0`, `peer-unlinked`.

**Outstanding / notes:**
- The **v0.4.24 Mac release run FAILED** during a 2026-07-19 GitHub API outage — harmless: **v0.4.25 supersedes it** with all the code. No v0.4.24 tag exists; don't reuse it.
- iOS `MARKETING_VERSION` is tracked to `0.4.25` (PR #143); bump it in lockstep each Mac release (RULE 5).
- `ECOSYSTEM.md` + `PAYMENT-PLAN.md` remain uncommitted drafts (parked pending a public-vs-private decision).

---


### Session summary — 2026-07-19 — wire-2 sync fix + settings redesign + holdover cleanup

Big session. All shipped to `main` (Mac auto-released to **v0.4.23**; iOS cut to **TestFlight 0.4.20 build 36**, Apple-confirmed).

**Sync — fixed the 2026-07-18 split-brain (a v0.1.0 phone silently corrupting a v0.4.15 Mac's data):**
- New **wire-2 envelope**: a cleartext, AES-GCM-AAD-authenticated header `{b,wire,crypto,minReader}` on every synced row, so any client (and the server) can triage before decrypt and **degrade instead of corrupting**. Byte-identical on Mac (`dist/index.html`) + iOS (`ios/.../Sync`), pinned by a shared vector `dwuU613APPxtAVeAdb_UI1J97z3qrFHjfMMU`.
- **Refuse-to-clobber** on both platforms; iOS shows "Update Buddy to keep syncing"; Mac shows "Update needed".
- Design + threat model in **`SYNC-COMPAT.md`**; the reproduction/guards in `__buddy.skewTest`; one-command check **`pnpm sync:validate`** (10/10, incl. Mac↔iOS envelope parity via Swift); runbook in **`VALIDATION.md`**.
- **Server wire floor** SQL (`supabase/migrations/20260719130000_buddy_wire_floor_fix.sql` + hosted-setup) — ships DISABLED.

**Other shipped:** Settings redesigned to grouped cards (Mac + iOS); sync **watchdog** GH Action (`.github/workflows/sync-watchdog.yml`, emails hi@whale.fyi on failure); pairing UX ("Waiting for iPhone…" + "Cancel"; QR 150→113px flush); cold-launch morning/drawer overlap fix; holdover cleanup (removed the fake demo-history seed for new users, removed iOS "Enter manually" pairing, gated MockData, fixed stale "prototype"/"scaffold" copy).

**New guardrails:** RULE 5 (two release rails — iOS is manual `fastlane beta`), RULE 6 (adversarial review before shipping risky work), RULE 7 (confirm at the source of truth, never a proxy exit code / Debug build). Tooling: **`pnpm ios:beta`** (fastlane + polls App Store Connect to confirm the build is really live), `scripts/buddy-asc-builds.mjs`.

**Verified:** `sync:validate` 10/10 · iOS `BuddyTests` TEST SUCCEEDED · Release-config iOS build · App Store Connect confirms build 36 v0.4.20 VALID.

**Outstanding / NOT done or NOT verified:**
- **User:** update the iPhone to 0.4.20 + re-pair (Mac Settings → Resync shows QR; phone → Scan QR). Add 4 SMTP secrets for the watchdog email.
- **Server floor:** the migrations are in the repo but NOT deployed to live Supabase, and `supabase/tests/buddy_wire_floor_test.sql` was NOT run (no local pg here). Deploy + test, THEN `select public.buddy_set_wire_floor(2)` only AFTER both devices are on wire-2.
- **Cold-launch fix:** logic sound but the native "update-pending + first launch" race was NOT observed on the real app.
- **Deferred:** the hidden web-demo fake-desktop + `#devMorning` (display:none in native, but referenced by the pin logic — needs a verified native pass, RULE 6).
- **Docs:** `ECOSYSTEM.md` is still an uncommitted draft (parked with `PAYMENT-PLAN.md`, pending a public-vs-private decision) — should hold the release-rails table.



### Session summary — 2026-07-10 (night) — celebration physics, add choreography, swipe pan, friend beta

**Shipped as Mac v0.3.34 + TestFlight (28)** (PRs #93–#96, on top of the earlier marathon):
- **Physics celebration, both platforms** (lab preset "Whale ✦ picked"; constants in dist `CELEB/QUIET` and iOS `CelebPhysics` — change together): ballistic integrator, bottom-RIGHT of the SCREEN → top-left at full lab speed (a width-scaling squeeze read as a "swirl" on the phone — removed). Emoji variety scales with intensity (parrots+thumbs → full happy spread). **celebrate = 0 → quiet pop**: one yellow hand (👍🤘💪✊🤜) floats 70px up from the completed row's ✓, in-fast/out-slow.
- **Mac full-screen overlay window** `confetti`: transparent, click-through, floating, created lazily, hidden after each burst; surface is a pure renderer (no load/sync/saves, deaf to drawer broadcasts); Rust `celebrate_fullscreen`/`confetti_ready` (boot-replay handshake)/`hide_confetti_window`. ⚠️ **The native overlay's first appearance is UNVERIFIED** — it needs a real completion (no automatable trigger); if it misbehaves, windump the live windows first.
- **Calm add (iOS)**: removed the blanket `.animation(value: items/activeCount)` wrappers that crossfaded every descendant during add (blank header/rows) — one explicit animation driver per interaction; bottom bar has its own scoped fade. Frame-analyzed before/after.
- **Swipe pan (iOS)**: translation measured in the WINDOW (self-referential measurement under-counted travel → "bounce, needs two pulls"); direction check prefers accumulated translation. ⚠️ Feel on a real 120Hz device still needs the user's thumb.
- **Synced-done morph**: a task completed on the other device now becomes a Donezo row (render sets a catch-up timer; isDonezo is time-based but only the completing device re-rendered).
- **Settings sync row (Mac)**: Unlink iPhone + Resync side by side, "Synced HH:MM · bucket" on its own line below.
- **Friend beta (user completed setup)**: external group "Friends" created, tester added, **build 27 submitted for Apple Beta App Review — still `WAITING_FOR_BETA_REVIEW` at wrap** (check with `cd ios && fastlane status`). The invite email auto-sends on approval; the friend then auto-receives newer builds (28+) pushed to the group.

**Verified at wrap:** ui:smoke 4/4 · cargo check · iOS 74 unit + 9 UI tests · Mac burst direction measured in browser (x̄ 812→701 right→left) · iOS full-screen cascade sim-recorded · sync:doctor = one bucket (0dc16090) · v0.3.34 release assets + TestFlight 28 distribution confirmed via API.

**Next session:** (1) user's on-device pass — Mac overlay burst (first native flight!), swipe feel, quiet pop on both; (2) `fastlane status` → nudge user when build 27 review clears (the session-bound watcher died with this session); (3) then the standing queue below.

---

### Session summary — 2026-07-10 (marathon) — 15 field reports fixed + shipped both platforms

**Shipped as Mac v0.3.29 + TestFlight (25)** (PRs #90, #91):
- **THE PATTERN**: every text/element follows lvl0 black → lvl1 red → lvl2 white-on-red, no done-row carve-out. Contract: `design/escalation-tokens.json`, pinned by Mac smokeTest asserts + iOS `EscalationTokenParityTests`.
- **Mac**: history is a real slide-up sheet; sheets slide (ease-out up / ease-in down, curves in `:root`); Future +/× jitter fixed; Enter commits an edit (no chain, no complete); Tab hops rows / walks the Future panel; Buddy wordmark → Today; Give-Buddy-room `reserve_trusted` + Settings hint (root cause: TCC grant dies on re-signed updates — user must remove+re-add in Accessibility); **mid-edit sync no longer truncates commits** ("Thing"→"Thi": polls skip while editing + blur v-bumps vs edit-start).
- **iOS**: ghost-sizing edit swap (0.0pt text movement, pixel-verified); keyboard lift for low rows; date header from real font metrics (cap+64, baseline 32 from bottom); Mac-identical sheet curves + card-clipped sheets (no close flash); Future scrolls (UIKit `HorizontalPanCatcher` — ANY SwiftUI drag starves the ScrollView; overlay must ride BEFORE `.offset` or tray taps are swallowed, caught + regression-tested same day); swipe tray a11y ids.
- **Sync forensics**: dev build was split-brained onto a stale syncKey bucket. `pnpm sync:doctor` (containers → buckets → backend verdict), bucket suffix in both Settings ("Synced HH:MM · 0dc160"), `sync-owner` diag event. Dev now paired to the real bucket.
- **Process**: `RELEASE-CHECKLIST.md` (pre-ship regression pass, wired into RULE 2); CLAUDE.md **RULE 4** (see it, don't infer it — simulator/video evidence for every interaction claim); fastlane `beta` now **waits for App Store processing** (a silently-swallowed upload = loud failure; build 21 vanished this way) + `fastlane status` lane; ship announcements always state version/app/what-to-check (memory: feedback-ship-announcements).

**Open:**
1. User on-device pass of v0.3.29 + build (25); Give-Buddy-room re-grant (user action).
2. Dead-code sweep (still from THE PLAN batch 5): edge-tab subsystem, `renderSkipped`, `#morningUndone`, `.todaybadge`, `--chrome-hover`, `.donezo-leaving`, iOS `TaskRowView.swift`, `EscalationTheme.focusFill`.
3. THE PLAN batch 4 burrs: weekday XSS escape + CSP, Backquote global-shortcut chord, iOS Done-tab "Today" undo no-op, updater re-check after failed install, drawer poll pause when tucked, QR-in-bug-screenshot.
4. Known minor: iOS Settings sync fields don't keyboard-avoid; reserve strip 416 vs drawer 452; reserve is main-display-only.
5. If ONE more merge-class sync bug appears: migrate the document to Automerge (agreed stance) instead of patching.

---

### Session summary — 2026-07-10 (morning) — Future rows, red-state regression, Morning launch, releases

**Shipped + verified:**
- **Mac Future rows restored to desktop behavior:** Future rows are fixed at 110px, no extra `Future` heading, and actions are Mac hover-only (vertical `+` and `×` rail). iOS remains swipe-only for Future rows.
- **Future red-state regression fixed:** at 5 active tasks (`lvl1`), Mac Future titles now turn Buddy red; at 6 active tasks (`lvl2`), Future rows are white-on-red and `+` is hidden. iOS Future sent rows now follow the same escalation colors.
- **Morning window work continued:** Morning is a separate standard macOS window labeled `morning`; drawer remains `main`. Local app confirmed two Buddy windows after tray actions: a 2px drawer sliver and a standard Morning window at visible-screen size with an 8px inset. Raised Morning via AX after launch.
- **Releases:** Mac **v0.3.27** published successfully: `https://github.com/whale/buddy/releases/tag/v0.3.27`. iOS **TestFlight build 20** uploaded successfully; Fastlane skipped waiting for App Store processing. A docs-only wrap commit then triggered a source bump to `0.3.28`; no Mac `0.3.28` release was started in this session.

**Verified this session:**
- `pnpm ui:smoke` → **4/4 passed**, including new Future escalation regression test.
- `xcodebuild test -project ios/Buddy.xcodeproj -scheme Buddy -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.5'` → **73 tests passed**, **1 UI editing test passed**, **5 live Supabase tests skipped** because local Supabase was not running.
- `cd src-tauri && cargo check` → passed.
- GitHub Actions Mac release run `29067686269` → success, assets uploaded (`Buddy_0.3.27_universal.dmg`, `Buddy.app.tar.gz`, `latest.json`).
- Local visual check: Playwright screenshot `/tmp/buddy-future-lvl1.png` confirmed Future text is red at warning state. Local `pnpm build` produced a usable `.app`; final updater signing failed locally because `TAURI_SIGNING_PRIVATE_KEY` is not present, expected because CI owns signing.

**Still open / needs human confirmation:**
- User should install/update to Mac `0.3.27` and confirm: Future hover icons, Future red state, Morning window resize/position behavior across displays, and whether the 8px visible-screen inset feels correct.
- User should wait for TestFlight build `20` to finish processing, install it, and confirm Future swipe actions plus red-state colors on device.
- Morning menu action may create/show the Morning window but not always raise it immediately in local automation. If the user still sees no Morning window, inspect existing Buddy windows before adding another geometry fix.

**Next recommended milestone:** finish the Mac Morning-window behavior as boring native macOS: visible, frontmost when requested, resizable by edges, survives display switches, and does not fight the drawer.

---

### Session summary — 2026-07-08 (evening/night) — Slice 2 shipped, field-report batch, self-diagnosis capability

Mac `0.3.18` + `0.3.19` released; iOS TestFlight builds `14` + `15`. PRs #80–#82 merged; draft #61 closed.

**Shipped + verified:**
- **Sync Slice 2 (PR #81)** — fully deterministic symmetric merge on BOTH platforms (`merge(a,b)===merge(b,a)`): savedAt = last user mutation; deferred rows carry `v`; projected-wire tiebreaks (Swift `CanonicalJSON` byte-parity-tested vs the Mac's JS); calendar-later day wins live; sent-row reconcile; unknown-field pass-through (version-skew safe); restartStash rides the wire; iOS foreground rollover; corrupt-store set-aside + .bak on iOS. **User confirmed cross-device sync feels seamless.**
- **Field-report batch (PR #82)** after live testing: banner sits on ONE PLANE (drop-shadow on the drawer column, box-shadow off `.bcard` — verified in WebKit, the native engine; the shadowed banner the user saw was 0.3.18 rendering the 0.3.19 offer); sync-liveness wedges fixed (leaked edit-guard self-heals — WebKit fires no blur on re-render removal, which silently blocked ALL adopts + rollover until relaunch; fetches abort at 10s + 60s watchdog); iOS add/edit focus no longer deletes a just-added task on silent @FocusState detach; **iOS morning view DISABLED** (gate commented in TodayView ~line 115, code kept; morningDone untouched so the Mac morning still shows); same-title dedupe for parked Future rows (field state had 'Warren Logo' ×3 — heals on next sync); lvl1/lvl2 legibility tokens (banner, sync error, tab pill, iOS Buddy! pill).
- **Self-diagnosis + self-testing (RULE 3 in CLAUDE.md):** `pnpm diag` — privacy-safe JSONL event log on both platforms (NEVER task text), Rust `append_event`, 1MB rotation — READ IT AT SESSION START. `pnpm sync:live` — two-device live harness against the real backend with a throwaway syncKey; reproduces future→today/undo/dedupe/convergence end-to-end in ~14s, no human needed.
- Tests at wrap: Mac mergeTest 27/27 · syncTest 15/15 · smokeTest 38/38 · ui:smoke · sync:live; iOS 70/70; cargo check clean.

**Open (next session):**
1. **Confirm on-device:** next update banner renders flat (first post-fix banner appears when 0.3.20 ships); diagnostics log starts populating (check `pnpm diag`).
2. **THE PLAN batch 4** (burrs): QR-in-bug-screenshot syncKey leak; weekday XSS escape + CSP; global Backquote shortcut; iOS Done-tab "Today" undo no-op; updater no-recheck-after-failed-install.
3. **THE PLAN batch 5** (hygiene): delete 9 stale docs (SYNC-HANDOFF/RELEASE-UPDATER/DATA-SAFETY leak repo-public details), README fixes, dead-code removal (edge-tab subsystem, renderSkipped, morningUndone, iOS TaskRowView…), .gitignore `*.p8`.
4. Deferred: two-window morning split; token-system PR (memory `buddy-token-system-todo`).

---

### THE PLAN — full adversarially-verified review, 2026-07-08 (evening)

Four specialist review agents (security / stability / design / docs) swept everything published
and live, then an adversarial agent re-verified every claim in code (most confirmed, 4 downgraded,
1 refuted, 4 new finds). PR #80 (Future rows read-only + one shared icon gutter) shipped from the
same session. This section replaces all older "open issues" lists.

#### 1 — 🔴 Sync Slice 2: deterministic merge (IN PROGRESS, branch `fix/sync-slice2`)
The revert + overwrite data loss. `merge(a,b)==merge(b,a)` on BOTH platforms: stop using per-pass
`savedAt` as primary; canonical order + content-based winners; tombstone every removal;
unknown-field pass-through (Swift needs an unknown-fields Codable bag). MUST also fix, same seam:
- iOS never rolls over on foreground — only in `init` (TodayView.swift:127) → yesterday-dated blob fights the Mac all morning.
- Swift merge lacks the Mac's lossless carry-history branch (BuddyMerge.swift ~69) → older device's day list dropped.
- "Already archived" rollover branch drops live items with no carry-forward (index.html ~1322 + BuddyStore ~355), both platforms.
- contentKey asymmetry: iOS hashes the full wire (incl. `pinned`, `historyDays`); Mac projects a subset (index.html ~995) → phantom pushes.
- Mac `deleteDeferred` (~2069) writes no tombstone → deleted Future rows resurrect via sync (iOS does this right).
- Sync adopt wipes `restartStash` (+`doneWordBag`) — not carried by `hydratedToWire` (~1003) / `applyHydrated` (~775) → "Restore your last list" unrecoverable.
- Verify on two real devices (human-gated; browser + unit vectors first — SAME test vectors on both platforms).

#### 2 — Data-safety batch (small fixes, big trust)
- iOS: corrupt/unreadable store file → default empty state is auto-SAVED 0.25s later, wiping the file. Set the bad file aside as `.corrupt`, add a `.bak` layer (BuddyStore ~408).
- iOS: `adopt()` runs on every 1.5s poll pass with no `editingId` guard → mid-typing clobber (SyncEngine ~98; Mac guards at index.html ~1022).
- After-merge clamp can orphan a "Sent to today!" row: if the linked today item is deduped/capped away, `sentTid` dangles (index.html ~840 vs ~1424). Reconcile sent rows after clamp.
- Mac `save_state`: fsync file + dir before/after rename (lib.rs ~599) — power cut can zero primary AND recovery.
- `fileSave()` fire-and-forgets the durable write with no `.catch` (~667); tray Quit `app.exit(0)` skips the 250ms save debounce → flush-then-quit.

#### 3 — Legibility batch (RULE 1 violations, one token-compliance PR)
- Update banner: hardcoded `text-black`/`bg-black` on `.bcard`, which turns red at lvl2 → black-on-red (index.html ~290–303).
- `#syncError` is red-on-red at lvl2 (inline `color:var(--red)` in the settings sheet, ~407). iOS SettingsView:87 same bug + wrong red (#e5474c vs token #e5484d).
- History segmented pill hardcodes `bg-white text-[#1a1a1a]` instead of `--sel-bg`/`--sel-ink` (~2083); iOS mirrors it (incl. a literal `lvl2 ? .white : .white` no-op).
- iOS morning Buddy! pill misses the lvl1 red — theme already exposes selBg/selInk (MorningView ~178).

#### 4 — Confirmed bugs & burrs (fix opportunistically)
- Mac polls Supabase every 1.5s ALL DAY while the drawer is tucked (visibilityState never trips; ~57k req/device/day) — pause when tucked (index.html ~3258).
- Bug-report screenshot captures `#drawer` including an open pairing QR = uploads the raw syncKey. Blank `#syncQR` before capture (~3115).
- iOS Done-tab "Today" undo is a NO-OP (`restoreHistoryTask(text:)` dupe-guard matches the done item itself; Mac uses `restoreItem(liveId)`) (HistoryView ~149).
- Stored-XSS hardening: history `weekday` from a synced blob hits `innerHTML` raw (~1731) + `csp:null` in tauri.conf.json. Escape it + set a real CSP. (MED: needs the victim's syncKey.)
- Global plain-Backquote shortcut steals ` system-wide in release builds (lib.rs ~746) — move to a chord.
- Updater: after a failed install the banner never re-checks that session (`if(shown) return`, ~2420).

#### 5 — Hygiene sweep (docs + dead code, one PR)
- DELETE stale docs: README-MAC.md, MORNING-REPORT.md, PLAN.md, BETA-SETUP.md, SYNC-HANDOFF.md (leaks live Supabase URL/key/org — values live in `.supabase-buddy.secret`), PARITY-PLAN.md, RELEASE.md, HANDOFF.md, DATA-SAFETY-PLAN.md (real task text), ios/_review/.
- RELEASE-UPDATER.md:142 re-publishes the Apple Key ID + Team ID its own scrub command was written to remove — placeholder them.
- README fixes: sync is live not "not wired up yet"; XcodeGen link → yonaskolb/XcodeGen; "Report a bug" opens a mail draft (endpoint never deployed — BUG_ENDPOINT is still REPLACE-AFTER-DEPLOY).
- Dead code to DELETE: edge-tab subsystem (+`renderDots`), `renderSkipped()`, `#morningUndone`+`renderMorningUndone`/`toggleUndone`, `.todaybadge`, `--chrome-hover`, `.donezo-leaving`, iOS TaskRowView.swift, EscalationTheme.focusFill.
- `.gitignore`: add `*.p8`/`AuthKey_*`; consider un-ignoring pnpm-lock.yaml (public repo).
- styleguide.html badge says v0.2.x; Proposals live only on unmerged `feat/styleguide-proposals`.
- Close draft PR #61 (superseded). Typography drift (four 14px trackings, Skip 15 vs 16) → fold into the token-system PR.

#### Consciously NOT fixing
Bug-report endpoint hardening (never deployed — harden if/when deploying); done-word cross-device
divergence (cosmetic); positional history-id collision (deterministic archival makes it moot);
"infinite CAS loop" (REFUTED — the contentKey noop guard catches it after one round).

### Session summary — 2026-07-08 — morning-window rebuild, sync convergence attempt (STILL BROKEN), many releases

Very long session, Mac `0.3.4 → 0.3.17` + iOS TestFlight `0.1.0 (12)→(13)`. Every fix was verified where possible by running the app (`pnpm tauri dev` + `screencapture`); AppleScript keystrokes/Quartz are blocked in this harness, so tiling/drag and cross-device sync need the USER to confirm.

**Shipped + verified (high confidence):**
- **Morning is a real window** (0.3.12): decorated, resizable, shadow, min-size 432×600, on the SAME transparent drawer window via objc2 (`set_morning_mode`/`morning_window_chrome`). See memory `buddy-morning-real-window`.
- **Morning goes behind other apps** (0.3.13): `setLevel(0)` for morning, `3` for drawer (`set_always_on_top(false)` doesn't reset the level).
- **Morning opens full-screen + is tileable** (0.3.17): retired the buggy geometry-memory (its save raced the native re-chrome → off-screen/tiny windows); strip `CanJoinAllSpaces|FullScreenAuxiliary` during morning so Rectangle/Magnet/green-button treat it as normal (`collectionBehavior=Default`). Verified: 3456×2174 full frame + behaviour=0.
- **App icon** = proper macOS squircle (0.3.10), regenerated from `ios/.../icon-1024.png` via `pnpm tauri icon` (may need a Finder icon-cache clear to SEE it). Memory `buddy-native-only-visual-bugs`.
- **⌘⌥⌃M** always brings morning forward (global shortcut raises the window first) (0.3.14).
- **Updater banner** now reveals the drawer so it's visible (0.3.15) — but "verified" was overstated (it was already visible with the drawer open; no manual "Check for Updates" button exists). Memory `buddy-updater-banner-in-drawer`.
- **"Sent to today!" on Mac** (0.3.11) — verified in-browser.

**🔴 STILL BROKEN — sync convergence (do FIRST next session):**
- On Mac 0.3.17 + iPhone 13 (both have the parity code), sending a Future item to today **flashes "Sent to today!" then reverts**, AND the today items already there get **OVERWRITTEN / lost — DATA LOSS.** Slice 1 (align iPhone model + order-independent content-key, 0.3.16) was INSUFFICIENT exactly as the adversarial review warned: the merge is still **non-deterministic** (always-local-primary via per-pass `savedAt`; array-order/clamp survivor divergence). **Fix = the deterministic/symmetric merge (Slice 2) on BOTH platforms + unknown-field pass-through.** Full detail in memory `buddy-sync-convergence`.

**Other open Buddy issues reported 2026-07-08:**
- **Future items editable but broken** — clicking a Future row's text makes it contentEditable but you can't edit; user wants Future rows NOT editable. Remove the `mousedown→contentEditable` + blur handler in `renderFuture` (`dist/index.html` ~1977).
- **Future tab +/× icons right-aligned wrong** — should line up with the history panel's `×` close button (top-right gutter). Fix the `pr-[72px]`/absolute-right offsets in `renderFuture`/`buildSentFutureRow`.

**Deferred (deliberate):**
- **Two-window split for morning** — the REAL architecture fix (dedicated opaque decorated window; drawer stays its own). Ends the morning-window regression treadmill + gives reliable frame memory (macOS autosave). Adversarial-reviewed, ranked plan in memory `buddy-morning-real-window` context / the review transcript.
- **Sync Slice 2** (deterministic merge + unknown-field pass-through) — also the version-skew-safety the user wants (ship Mac/iPhone on different versions).
- **iPhone drops `doneWord` + `historyDays` on sync** (pre-existing minor data loss).

**Next session:** (1) FIX sync — Slice 2 deterministic merge (the revert + overwrite/data-loss); (2) remove Future-item editability + fix +/× alignment; (3) then the two-window morning split.

---


### Session summary — 2026-07-05 — merge cap+dedupe fix, sync-UI tweak, 0.3.3 shipped via CI

- **Merge cap + dedupe fix (the known bug).** Cross-device merge unioned both devices' active lists and never re-clamped, so Mac(6)+iPhone(new) → 8 rows with same-title dupes (seen live: two "Check on Anthropic bill"). New `clampActiveItems()` runs after every same-day merge on **both** platforms (`dist/index.html` + `ios/.../BuddyMerge.swift`): keep all done items, drop same-title active dupes (newer device wins), cap active at `HARD_CAP`. Deterministic → devices converge, no ping-pong. Tests: Mac `mergeTest` **18/18** (+3), iOS `BuddyTests` **51/51** (+2).
- **Sync-settings tweak.** "Synced HH:MM" moved to the right of Unlink/Resync, one type step down (15→14px). Stays legible on the lvl2 red sheet via the existing `.lvl2 #settings [class*="text-black"]` override.
- **Shipped as Mac 0.3.3 (via CI).** `feat/ios-sync-live` (the whole iOS companion + live sync, 42 commits) merged to main (PR #62, squash) → bump bot → **`gh workflow run "Release Mac app"`** built + published v0.3.3 with DMG + `Buddy.app.tar.gz` + `latest.json`; `releases/latest` resolves to v0.3.3. **Correction to prior belief:** CI *can* cut the signed release from main via manual dispatch — local notarization only needed for code not yet on main (like 0.3.2). See memory `buddy-0-3-2-release`.
- **Still open:** iPhone TestFlight distribution to the 2 friends (public link needs Apple beta review — user will do later). Confirm 0.3.3 on-device.

---


### Session summary — 2026-07-04 — Mac⇄iOS polish, staged sync UI, adaptive row fitting

Long session refining the synced Mac + iPhone apps against live testing. Branch `feat/ios-sync-live`.

**Shipped / done + verified:**
- **Mac 0.3.2 released** (signed+notarized, local build from the branch): Done-page **jitter fix** (poll no longer re-renders on no-change), **grey day headers** (not chrome→no red at lvl1), **Skipped tab removed** (Future · Done), **staged sync UI** (setup → pairing/QR → linked with **Unlink / Resync**; Resync mints a fresh syncKey = clean bucket), **pairing-QR redraws** on every Settings open.
- **iOS through TestFlight `0.1.0 (11)`**: sync-settings + date-baseline alignment (killed a stray `+12` hack), one 32pt gutter everywhere (close ✕ / weather / row icons), Future `+`/`×` always shown, Done-tab **revert** icon, **rollover carries all 6** (was 5), Skipped removed, **tap-to-edit focus fix** (deferred focus — kept text + cursor lands), bottom bar hides while editing.
- **Adaptive row fitting — one engine both platforms** (`RowFit` iOS, `fitWrap` Mac): largest uniform font where every row's real wrapped text fits → compress padding then font → floor (Mac 15 / iOS main 16 / morning 22→16) → scroll only as last resort; clip-safe by construction. **Fixed the iOS morning scroll** (was a ScrollView + fixed 120pt rows). Verified 6 multi-line tasks fit on Mac drawer, iOS main, iOS morning.
- **Tests:** iOS **49/49**, Mac browser smoke **35/35**.

**KNOWN BUG (unfixed — do first next session):** the **sync merge can exceed the 6-task cap and creates duplicates**. The `HARD_CAP` is only enforced on manual Add; `mergeWire`/`mergeHistory` union both devices' active lists and never re-clamp, so Mac(6)+iPhone(different) → 8 rows with dup titles (seen live: two "Check on Anthropic bill"). **Fix:** after a merge, clamp active list to 6 + dedupe by title. Contained change in the merge logic (dist `mergeWire` + iOS `BuddySync`), NOT the fit code.

**Also parked:** installed-app vs dev-build **localStorage split** — pairing/config lives per-origin (`WebKit/buddy` dev vs `WebKit/fyi.whale.buddy` installed), so updating the installed app showed "Off" until re-paired (backend URL/key are in `.supabase-buddy.secret` / `SYNC-HANDOFF.md`). Not a bug, but worth a note in onboarding.

**Next session:** (1) fix the merge cap+dedupe bug; (2) cut **Mac 0.3.3** so the installed app gets adaptive fit; (3) confirm TestFlight `0.1.0 (11)` feels right on the real phone.

---

_Historical: 2026-06-30. Branch `main`. Released **`0.3.1`** — history split into three tabs (Future · Done · Skipped) + Future turned into a manual holding pen. Signed/notarized, published via a manual `Release Mac app` dispatch (the in-app updater delivers it). `AUTO_RELEASE_MAC` stays **OFF** — a manual `gh workflow run "Release Mac app"` publishes anyway (workflow_dispatch bypasses the gate); no need to flip the var. Open work: the de-inline-styles / token-system follow-up (memory `buddy-token-system-todo`)._

Buddy is a shipped, public, self-updating macOS menu-bar focus app for ADHD.
Repo: `github.com/whale/buddy`.

### Session summary — 2026-07-02 — iOS visual parity (branch `fix/ios-visual-parity`, pushed, no PR)

Rebuilt the **iPhone** app UI to match the Mac drawer's design language (it had drifted:
system font, one card, native iOS nav/list/form chrome). Bundled **Geist** (static OTFs) +
a `Font.geist()` helper; rebuilt **TodayView** as two floating Geist cards (chrome row +
numeral-left date block; Donezo-on-top / active / Add rows; clean text rows with
tap=complete, long-press=edit/sleep/remove; escalation lvl0/1/2 via theme tokens); rebuilt
**Settings** and **History** as custom Buddy sheets (no native Form/List — the 👍🏼…🦜 slider,
the [Future|Done|Skipped] segmented history); restyled **MorningView**. Added store methods
`restoreHistoryTask` / `wakeDeferredTask`. Added a DEBUG `-uiFixture` screenshot harness for
deterministic captures. **All 37 iOS unit tests pass.** Review artifact:
`ios/_review/comparison.html`. Latest commit on the branch: `62328c4`. **Not merged; no PR.**
Known deltas + follow-ups are listed in comparison.html and `ios/_review/PROGRESS.md`.
### Session summary — 2026-07-01 — done-word shuffle bag (PR #60, open, not released)

**The bug (tester report).** A tester completed several tasks and the celebration labels (Donezo!, Ticked Off!, …) came out patterned, not random — Donezo / Ticked Off / Donezo / Ticked Off.

**Root cause.** The done word was derived from a **hash of the task's `id`**. For sequential ids — history rows (`h-DATE-0, -1, -2`) and the `n1/n2` fallback — the hash marched straight down the 25-word list, so neighbouring completions got neighbouring words. (Random-UUID ids actually spread fine; the bug only bit when ids were sequential.)

**The fix (PR #60, branch `fix/done-word-shuffle`).** Replaced id-hashing with a **shuffle bag**: every word is handed out once before any repeat, then the bag refills and reshuffles. The word is picked **once at completion** and stored on the item (`it.doneWord`) → genuinely spread out AND stable across re-renders. Persist the word per-item + the bag; survives sync (items pass through `mergeItems` whole). **Backfill at boot** heals already-completed tasks so an existing list re-shuffles immediately. Legacy hash kept only as a fallback for past-day history rows with no stored word. All in `dist/index.html`.

**Verified (browser, port 8899).** `smokeTest` — all completion + done-word assertions pass; the lone failure ("hit targets") fails identically on the **unmodified baseline** (headless hover-button quirk, not this change — confirmed by stashing the edits and re-running). Shuffle bag: 55 consecutive completions → first 25 all distinct, next 25 all distinct, order scrambled. lvl2 red state screenshotted — 4 done rows, words varied and legible in light-on-red (no hardcoded-dark regression). **Not on-device-verified** (browser only).

**Not released.** `AUTO_RELEASE_MAC` stays OFF; PR #60 is open, awaiting merge into the next batched release.

### Session summary — 2026-06-30 (later) — Future/Done/Skipped tabs + Future holding pen (shipped 0.3.1)

**The problem.** The **Done** tab showed both completed *and* skipped past tasks (each past day's `done:true` *and* `done:false` items), so skipped work polluted the "done" list — no clean view of what was actually finished.

**The change (PR #58, released 0.3.1).**
- **Three history tabs** — `Future · Done · Skipped` (was `Future · Done`). `renderPast` now filters to `done:true` only; new `renderSkipped` renders past `done:false` tasks; shared `histLoadMore()` helper. Third segment added to the tab pill (`px-5`→`px-4` so three fit).
- **Future is now a manual holding pen.** Removed the `wakeDeferred()` auto-return path entirely (the call in `rolloverAndCarry` + the function). Parked tasks no longer come back on rollover — pulled in with **+**, removed with **×**, edited by clicking the text (mousedown→contenteditable, empty deletes), mirroring the live list. Flat list, newest-parked on top (dropped the now-meaningless "Tomorrow/Monday" wake-date grouping). Added `addDeferredToToday()`.
- **Cap rule everywhere:** every **+** (Future *and* Skipped) hides at `HARD_CAP` (6 active / full red), so a day can't overflow.
- Renamed the list-row **"Sleep till tomorrow" → "Move to Future"**; removed dead `EDIT_SM` icon; `deleteDeferred` now persists.

**Verified.** Browser `smokeTest` **39/39** (updated for the new model — old "rollover wakes deferred" assertion became "holding pen: parked tasks do NOT auto-return"; added Done-vs-Skipped separation + Future-`+` assertions). Full visual sweep of all three tabs at **lvl0 / lvl1 / lvl2** — all adaptive-token legible, `+` correctly hidden on full-red. Click-to-edit on Future verified (editable-on-click, save-on-blur, empty-deletes). Release **v0.3.1** published with DMG + `Buddy.app.tar.gz` + `latest.json`; workflow succeeded. **Note:** the auto-bump bot ticked `0.3.0` → **0.3.1** on merge (it always +1's the patch), so the feature shipped as 0.3.1.

**Alpha-tester onboarding (asked at end of session).** Buddy is already distributable to a tester with **zero extra setup** — signed + notarized (opens cleanly on other Macs, no Gatekeeper block) and the repo is public with a working auto-updater. To onboard one tester: (1) send the direct DMG link `https://github.com/whale/buddy/releases/download/v0.3.1/Buddy_0.3.1_universal.dmg`; (2) tell them it's a menu-bar + right-edge app (so they know where it went); (3) "just text me" is a fine feedback loop for n=1. Requirement: **macOS 13 (Ventura)+**. First run may show a one-time "downloaded from the Internet — Open?" dialog (normal; notarized, so no hard block).

### Session summary — 2026-06-30 — full-screen-Spaces fix + reliable updater (shipped 0.2.47, on-device verified)

**The bug.** User was stranded on `0.2.39` (no update banner), and on launch Buddy would "flash up
then hide behind other windows," with the tray "Show / Hide" doing nothing. They work with apps in
**native full-screen**.

**Two wrong guesses first (the lesson).** Assumed z-order / focus loss; shipped `set_focus` +
`alwaysOnTop` juggling (released as 0.2.46) — wrong premise, didn't help. Turning point: *ran the real
app and inspected the live window* (`CGWindowListCopyWindowInfo` via a throwaway Swift script) — the
window was already at floating **layer 5**, so it could never be "behind" a normal window. **Inspect
live runtime state before designing a fix.**

**Real root cause + fix (0.2.47, PR #55).** The window is `alwaysOnTop:true` by config, but a floating
window **can't draw over an app in native full-screen mode** unless its `NSWindow.collectionBehavior`
opts in. Fix: `collectionBehavior |= CanJoinAllSpaces | FullScreenAuxiliary` at launch
(`allow_over_fullscreen` in `src-tauri/src/lib.rs`, via new `objc2` / `objc2-app-kit` deps). Verified
live: behaviour == **257**. Reverted the mis-aimed `nativeFit` always-on-top block from 0.2.46.

**Second bug, exposed by the first — the updater stranding (same PR).** The in-app updater checked
**once** ~2.5s after launch and **swallowed errors silently** → one miss = stuck a full version behind
with no signal (how 0.2.39 missed 0.2.46). Now checks at launch, **every 3h, and on window focus**
(throttled 1/min, stops once a banner shows), and `trace()`s failures into the bug-report logs.

**Delivery gotcha.** The updater was itself the broken link, so it couldn't deliver its own fix — had
to install the signed build **directly** (drag the DMG) once. After 0.2.47, normal in-app updates resume.

**Verified:** full-screen behaviour confirmed by the user in their real setup; `over-fullscreen
behaviour set: NSWindowCollectionBehavior(257)` in the launch log; browser `smokeTest` **35/35**;
installed `0.2.47` is **signed + notarized** (`spctl` → "accepted, Notarized Developer ID") and running
on-device. Full writeup in `JOURNAL.md` (PR #56, `[skip release]`). **Releases 0.2.46 & 0.2.47 both
published; `AUTO_RELEASE_MAC` flipped back OFF.**

### Session summary — 2026-06-26 (evening) — data-loss fix shipped + Done-tab/UX overhaul (batched, unreleased) + token-system spec

**Released 0.2.39 (PR #44): overnight task-loss fix.** Root cause traced from the user's on-disk
state: "Restart Buddy" stashed the list in a RAM-only var → dismissing the morning / relaunching
lost it, and three backup layers all failed (recovery file overwritten because leftover tombstones
made an empty-today look "recoverable"; `.bak` only healed an *unparseable* primary, not a valid-empty
one; the empty-over-full guard lived only in the sync path). Six safety-only fixes: Restart now
persists its stash + tombstones what it clears; Rust recovery-file ratchet; `load()` heals from `.bak`
+ won't overwrite a fuller `.bak`; `.bak` added as a boot-reconcile source; the **live midnight
rollover** now carries unfinished forward + wakes deferred (shared `rolloverAndCarry()` with boot —
previously only boot did, so leaving Buddy open across midnight dropped the working set); smokeTest
cases for all of it. The user's 4 lost tasks were recovered from the `.bak`. smokeTest 24/24.

**Merged but NOT released** (all in `main`; `AUTO_RELEASE_MAC` flipped OFF to batch them):
- **#45** weather stroke 2→1.4; **Skip/Buddy! hover fixed** (an inline `style=color` was defeating the `:hover` rule; Buddy! now *darkens* on red, not lightens); RULE 2 gained an every-color+interactive-state clause.
- **#46** Done tab now shows skipped/undone past tasks with a **↩ restore-to-today** arrow; removed the side-drawer restore row (morning restore untouched).
- **#47** Done tab shows **one week + "Load more"**; dropped the vestigial `historyDays` setting.
- **#48** the "Donezo." label now **rotates through 25 phrases** (deterministic per task id; Title Case + "!").
- **#49** added **`styleguide.html`** (tokens / components / state matrix / discrepancy audit).
- **#50** interaction change: **complete via a checkmark icon** in the hover action column (was tap-to-cycle), **edit by clicking the task text** (pencil removed; goes editable on mousedown so one click works), **removed the "now"/focused state**, solid action icons, weather icon **44→50px** (Figma node 17:78).

**⚠️ Release state — READ BEFORE MERGING ANYTHING:** latest published = **0.2.39**. Everything after it
is merged into `main` (~0.2.43) but **unreleased** by design — the user wants to review the batch first.
`AUTO_RELEASE_MAC=false` is the guard (merging won't publish). To cut the single release after review:
`gh variable set AUTO_RELEASE_MAC --body true` → `gh workflow run "Release Mac app"` → confirm `gh release list`.
Gotcha: `gh pr merge --squash` drops a `[skip release]` PR-title tag (uses the commit msg), so the **var**
is the real guard, not the tag. (Memory: `buddy-release-squash-gotcha`.)

**Not built yet — the design-token system** (designer-approved; visual spec in the styleguide's
"⚐ Proposals" section on the **unmerged** `feat/styleguide-proposals` branch; full spec in memory
`buddy-token-system-todo`): OKLCH hover `--red-hover: oklch(from var(--red) calc(l-.05) calc(c+.05) h)`
(darker *and* more saturated — a black veil goes muddy), type scale 16→15 / 13→14, icon weights
≤20px→1.8 / weather→1.4, and de-inlining every render-time `style="color:…"` into utility classes.
This is the next PR.

**Verified:** every PR via `__buddy.smokeTest()` + an lvl0/lvl1/lvl2 visual sweep; the single-click
edit confirmed with a real mouse click. **NOT verified:** none of the post-0.2.39 work has been in a
**native build or on device** — only the browser preview. The lone smokeTest "hit targets" failure is a
known headless artifact (30px hover icons under a parked Playwright mouse), not a regression.

### Session summary — 2026-06-26

Shipped a **critical click-blocking fix** as **0.2.38** (PR #42, merged → auto-release).

#### The bug (regression introduced 2026-06-25 in `bef4a7d`, shipped in 0.2.37)
The Fade+Drift refactor changed the *closed* settings sheet from `translateY(100%)`
(fully off-screen) to `translateY(22px); opacity:0` (invisible, in place) but **forgot
`pointer-events:none`** — the same line it correctly added to `#drawer` and `#morning`.
Result: an invisible `z-20` `#settings` sheet blanketed the whole list panel (Card 2)
and **swallowed every click** — the Future/Done history toggle **and** task rows. So in
0.2.37 you couldn't complete tasks or switch to the Done view; the disc/gear/pin in the
header (Card 1) still worked because they sit outside the sheet. User reported it as
"my dones are gone" + "the toggle doesn't work."

#### The fix (4 lines, `dist/index.html`)
- `pointer-events:none` on `.sheet[data-open="false"]` (normal **and** reduced-motion variants).
- History toggle buttons: `min-height:38px` (inline style — was ~22px) + `px-5`,
  `grid place-items-center`. NOTE: a brand-new arbitrary Tailwind class (`min-h-[38px]`)
  does **not** work here — this dist uses a **precompiled** Tailwind stylesheet, so only
  classes present at build time exist. Use inline style or existing utilities.

#### Verified (browser, served `dist/` via Playwright real clicks)
- Real click on closed-sheet build **timed out** (blocked by `#settings`) → after fix it **lands**.
- Closed sheet computes `pointer-events:none`; toggle pill is 38px tall; realistic tap zone **15/15**.
- `smokeTest`: no new failures (the lone pre-existing hit-target flag fails identically on `main`,
  an artifact of running the audit via Playwright vs `pnpm ui:smoke`).

#### Not verified / open
- **0.2.38 release**: was `in_progress` at wrap. Confirm it **published** (DMG + tarball + latest.json)
  and that installing it actually restores clicking in the running app.
- The 0.2.37 on-device items still pending (live weather fetch, 30pt top padding, Fade+Drift feel).

### Session summary — 2026-06-25

A long build session. Shipped **6 public releases** (0.2.32 → 0.2.37). The auto-release pipeline is now fully working end to end.

#### Completed & shipped (all on `main`, released in 0.2.37)
- **Restart-to-fresh:** "Restart Buddy" stashes the current plan and shows a blank morning with a "Restore your last list" row.
- **Fade+Drift motion (app-wide):** unified show/hide style (fade + small drift + slight scale, ease-out, `--t-drift` = .48s) on the drawer, morning leave, settings/history sheets, and update banner. Micro-interactions (row add, Donezo, crossfade, confetti) left as short ease-out fades. Started as a morning→drawer handoff animation, then unified per user pick of "Fade + Drift".
- **Font → Geist** (self-hosted variable woff2, SIL OFL; Inter removed).
- **Weather date header** (per Figma): number left, weekday/month stacked, weather icon right, 32/26/32 spacing, baseline-aligned via `.tbt` (text-box-trim). Live weather: IP (ipwho.is) → Open-Meteo (no key) → 13-icon **Lucide outline** set (`WX_ICONS`/`wxKey`), day/night aware, cached 1h, fails silently. Applied to morning + drawer headers.
- **History:** store ~1 year (`pruneHistory`, RETENTION_DAYS=365), show a fixed **14-day** Done window for everyone (`HISTORY_DAYS=14`). Removed the per-user "days of history" slider.
- **Settings:** "Give Buddy room" pin label (was "Reserve space when pinned"); done-task count beside Export (`#exportCount`); Quit/Restart as matching pill buttons; removed the green auto "Update available" indicator AND the manual "Check for Updates" (the banner is the only update path); removed "Improve weather location" (see below).
- **Notch top padding:** window top inset `MENUBAR` const (currently **30pt**) so the drawer's top gap matches the bottom on notch Macs. Tuned by eye.
- **Release workflow protocol:** "ship it" → public signed release; "just land it" → `[skip release]` in the commit skips bump+release (added to `.github/workflows/version-bump.yml`).

#### Verified this session
- `pnpm ui:smoke` passes (incl. the hit-target audit, now skips `pointer-events:none`/`opacity:0`).
- **v0.2.37 published** — signed, notarized, with DMG + `Buddy.app.tar.gz` + `latest.json` (version 0.2.37). The full auto-pipeline (version-bump → release-mac) works; `AUTO_RELEASE_MAC=true` and all 9 signing secrets present.
- The in-app updater works end to end (user updated across multiple releases).
- Browser-verified: header layout/baseline, weather-icon mapping (injected codes), settings layout, drawer drift states, export count, Done 14-day window.

#### Not verified / open
- **Live weather fetch** (ipwho.is → Open-Meteo) only verified with *injected* weather codes — the real network fetch + correct local conditions need confirming in the running app. Fails silently if it doesn't work.
- **Native feel** of Fade+Drift and the **30pt top padding** are eyeball estimates — confirm on-device; both are one-token/number tweaks (`--t-drift`, `MENUBAR`).
- **Precise weather location** deferred: a Tauri/WKWebView app can't reach macOS location via `navigator.geolocation` (returns PERMISSION_DENIED with no prompt). Would need native CoreLocation (Rust) if revisited. IP-based already follows travel.

#### Gotcha worth remembering
- **Apple notarization 403 "agreement missing/expired"** blocked two release builds. Apple periodically re-issues the Developer Program agreement; the account holder must re-accept at developer.apple.com/account, then re-run `gh workflow run release-mac.yml`. Not a code/credentials problem.


### Session summary — 2026-06-23

#### Completed
- Investigated a real morning data-loss report: Buddy opened Tuesday, June 23 with an empty morning even though Monday, June 22 had six tasks.
- Confirmed the tasks were still present in `buddy-state.json` history and in `buddy-state.recovery.json`; the running old installed app was overwriting the repaired primary file with an empty same-day state.
- Repaired the user’s local Buddy data while Buddy was closed. Restored today’s list to:
  - Wimp Newsletter
  - Review icon builder
  - Experts page
  - Navigation
  - Musou Tshirts
  - Robin Site
- Updated `dist/index.html` recovery behavior:
  - different-day recovery merges preserve an older live list as history instead of dropping it
  - empty, unplanned mornings can auto-restore yesterday’s unfinished list
  - empty today views show a “Restore [weekday]’s list” row when unfinished history is available
- Fixed the red settings theme: the “Reserve space when pinned” switch now uses a deep Buddy red on the red panel instead of black.
- Removed the confusing backup app from `/Applications`: `Buddy-Old.app` was moved to Trash.
- Fixed hit targets and click alignment:
  - top chrome buttons now have 44×44 minimum hit targets
  - chrome SVGs and row action SVGs no longer steal pointer hit tests from their parent buttons
  - Skip, reserve switch, and dev restart controls now meet the same target standard
- Added a repeatable UI guardrail:
  - new script: `pnpm ui:smoke`
  - new file: `scripts/buddy-ui-smoke.spec.js`
  - Buddy’s internal `window.__buddy.smokeTest()` now includes a visible-control hit-target audit
- Added a later launch-page todo: use `https://joi.software/` as inspiration for Buddy’s launch page. Do not work on it now.
- Rebuilt and installed the local fixed app to `/Applications/Buddy.app`.

#### Verified this session
- `pnpm ui:smoke` passed. This checks Buddy’s internal smoke test plus the new hit-target audit.
- Playwright recovery/smoke test passed during the data-loss fix.
- Playwright full sync test passed after the recovery merge change.
- `pnpm build` compiled and produced:
  - `/Users/whale/Projects/buddy/src-tauri/target/release/bundle/macos/Buddy.app`
  - `/Users/whale/Projects/buddy/src-tauri/target/release/bundle/dmg/Buddy_0.2.31_aarch64.dmg`
- `pnpm build` still exits non-zero at the updater signing step because `TAURI_SIGNING_PRIVATE_KEY` is not set in this shell. The app bundle itself was produced before that failure.
- Installed local app was relaunched and verified running from `/Applications/Buddy.app/Contents/MacOS/buddy`.
- Local state file still contained all six restored tasks after relaunch.

#### Not verified / still needs release work
- Changes are not committed yet. Working tree intentionally contains edits to `dist/index.html`, `package.json`, `src-tauri/Cargo.lock`, `STATUS.md`, `HANDOFF.md`, and new `scripts/buddy-ui-smoke.spec.js`.
- No signed/notarized public release was cut. Installed local `/Applications/Buddy.app` is fixed for this machine only.
- Updater artifact signing is blocked locally by missing `TAURI_SIGNING_PRIVATE_KEY`.
- System Settings may still show a stale “Buddy-Old” Accessibility row until the user removes it with the minus button. `/Applications/Buddy-Old.app` is no longer present.

### Session summary — 2026-06-22

#### Completed
- Investigated a report that Buddy “lost” the current task list after an update/restart.
- Confirmed the user’s data was not lost:
  - primary durable file: `~/Library/Application Support/fyi.whale.buddy/buddy-state.json`
  - WebKit localStorage cache also contained the same task list.
- Found installed `/Applications/Buddy.app` was still `0.2.21` while `main` had advanced to `0.2.29`, so release/update state may have been confusing.
- Added a stronger recovery layer in PR #33:
  - native app now keeps `buddy-state.recovery.json`
  - recovery file only updates when a save contains real task/delete information
  - boot now merges browser cache + primary state file + recovery state file
  - real deletes remain respected through tombstones/`erasedAt`
- Merged PR #33 into `main` and pulled the version-bump automation commit.

#### Verified this session
- `cargo check` passed on the recovery change.
- Extracted app script passed `node --check`.
- PR #33 was mergeable and merged into `main`.
- Local `main` is clean and matches `origin/main` at `2127325`.

#### Not verified / still needs owner or release work
- The recovery behavior has not been verified in a built `.app` by simulating an accidental empty-state overwrite.
- No new signed/notarized release was cut after PR #33, so installed users do not have the recovery-file safeguard yet.
- Installed `/Applications/Buddy.app` was observed as `0.2.21`; confirm after the next release/update that it actually advances.
- GitHub Actions/version bump ran, but release artifacts were not built or published in this session.
- Automatic release workflow has been added but is gated until GitHub signing secrets and `AUTO_RELEASE_MAC=true` are configured.
