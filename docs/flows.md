# Buddy flows checklist

The things Whale actually does with Buddy. Run them before every PR, look at every screenshot, and
when Whale finds a bug these missed, add a step for it (named after the report) here and in
`scripts/buddy-flows.spec.js`.

```
pnpm test:flows        # browser flows; screenshots land in .screenshots/flows/
pnpm test:edit         # typing/edit edge cases (WebKit + Chromium)
pnpm sync:live         # two devices on the real backend (needs network)
```

## Browser flows (automatic, `pnpm test:flows`)

| # | Flow | Checks |
|---|---|---|
| F01 | Add: click Add, type, Enter | the task is saved with every character |
| F02 | Add: press `a` | the keyboard path opens and saves a task |
| F03 | Add: Tab past the last task | chains a new task |
| F04 | Add while editing another task | both the edit and the new task are kept |
| F05 | Add right after ticking a task off (bug 2026-12-19) | typing through the Donezo change keeps one whole task |
| F06 | Add while something re-draws the list (bug 2026-12-19) | no lost keys, trailing space or caret |
| F07 | Add with Japanese/Chinese input or dictation (bug 2026-12-19) | the input method's Enter doesn't end the edit |
| F08 | Add, then the drawer tucks away mid-typing | the text is saved |
| F09 | Add in Future | lands in Future |
| F10 | Add in the morning planner, then Buddy! | saved, day marked planned |
| F11 | Complete a task, then undo | done → Donezo → back |
| F12 | Edit a task | new text saved |
| F13 | Delete a task | gone |
| F14 | Today → Future | moves |
| F15 | Future → Today | moves |
| F16 | Reload | tasks are still there, once |
| F17 | Pointer at the right edge | drawer opens |
| F18 | 4 / 5 / 6 tasks | normal / red text / red drawer (look at all three shots) |
| F19 | Cursor leaves the edge again and again (bug 2026-12-19, "something flashes") | a tucked drawer doesn't re-size the native window |
| F20 | Japanese input while the list re-draws (bug 2026-12-19) | the converted text is kept once (Chromium only) |
| F21 | A new release while Buddy runs (bug 2026-12-19, "I shouldn't have to quit Buddy") | the update banner appears within 20 min, right after a wake, and when the panel is revealed, with no reload; Install hands over to the updater |
| F22 | Fly west: Japan → US time zone (bug 2026-12-27, "it just kept coming back") | the planner stays closed on wake, focus and close; same day, same tasks (Chromium only) |
| F23 | Close the planner with the red button (bug 2026-12-27) | it stays closed, and asks again on the next wake |
| F24 | The iPhone in Japan starts a day before the Mac in the US does | the Mac's planner waits for its own midnight, then opens once, no sleep needed |
| F25 | Planner left open across midnight, then closed | the new day's planner opens once |

## Native checks (by hand on the installed Mac app, before a release)

- [ ] Rest the pointer on the right edge for half a second: the drawer opens, also over a full-screen app.
- [ ] Move away: it tucks. Sweep the pointer past the right side of the screen a few times: nothing flashes.
- [ ] Tray icon: left click and right click open the menu; Show/Hide, Morning and Settings work.
- [ ] ⌘⌥B (if turned on) toggles the drawer.
- [ ] Morning window opens on a new day, takes typing, Buddy! closes it.
- [ ] Tick a task off, click Add, type a sentence at normal speed: one whole task is saved.
- [ ] Open at login: quit, log out and in, Buddy comes back.
- [ ] Pin open + "Give Buddy room" pushes other windows aside (Accessibility granted).
- [ ] A new release while Buddy is running: the "Buddy x.y.z is ready" banner shows on the next reveal or wake (20 min at most), Install closes Buddy, updates it and opens it again.
- [ ] After an update: tasks, Future, Done and the iPhone pairing are all still there.

## Two devices (Mac + iPhone)

- [ ] `pnpm sync:live` passes (two browser devices on the real backend).
- [ ] Add on the Mac → shows on the iPhone; add on the iPhone → shows on the Mac.
- [ ] Complete, delete, Today ↔ Future on one device → the other matches after a sync.
