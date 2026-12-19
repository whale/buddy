// Buddy — Tauri v2 Mac shell. Shipped signed + notarized since v0.3.x.
//
// Loads the single-file web app (../dist/index.html) into a borderless, transparent,
// always-on-top webview pinned to the RIGHT EDGE of the active monitor, plus a menu-bar
// (tray) icon and a global summon shortcut.
//
// Native behaviour that Tauri v2 doesn't expose is implemented here via objc2 → AppKit:
//   • over-fullscreen collection behaviour (Buddy joins full-screen Spaces),
//   • "reserved space" that pushes other windows out of Buddy's column when pinned,
//   • the decorated / resizable Morning window (its own window, not a JS mode).
//
// RULE 4: verify native changes on the machine (`pnpm tauri dev` + screencapture) —
// window level / Spaces / reserved-space behaviour can't be exercised headlessly.

use tauri::{
    menu::{MenuBuilder, MenuItemBuilder},
    tray::TrayIconBuilder,
    AppHandle, Emitter, Manager, WebviewUrl, WebviewWindowBuilder,
};
use tauri_plugin_updater::UpdaterExt;

/// Summon Buddy from the tray icon or the global shortcut. ALWAYS raise the OS
/// window first, THEN emit the drawer intent. The raise is the important half:
/// without it, when the window is open-but-occluded — most painfully full-screen
/// morning, where the JS intent below is a deliberate no-op (`if(morningUp())
/// return`) — the user is stranded behind another app with no way back in. The
/// webview still owns its geometry via `nativeFit`; we only guarantee it's
/// visible and frontmost so the keypress can never leave Buddy hidden.
fn toggle_drawer(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.show();
        let _ = win.set_focus();
    }
    let _ = app.emit("buddy://toggle", ());
}

/// Show the morning planner (the ⌘⌥⌃M show-off shortcut). This is native now:
/// Morning is its own standard resizable window, not a JS mode of the drawer.
fn toggle_morning(app: &AppHandle) {
    let app_handle = app.clone();
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.run_on_main_thread(move || {
            let _ = open_morning_window(app_handle, None);
        });
    } else {
        let _ = open_morning_window(app.clone(), None);
    }
}

/// macOS: allow this (alwaysOnTop) window to be shown in the SAME Space as an app
/// that's in native full-screen mode. Without `FullScreenAuxiliary`, a floating
/// window lives only on the desktop Space, so when the user is in a full-screen
/// browser, Buddy's morning flashes on the desktop then "hides behind" it. Adding
/// `CanJoinAllSpaces` keeps it present as the user switches Spaces too.
#[cfg(target_os = "macos")]
fn allow_over_fullscreen(win: &tauri::WebviewWindow) {
    use objc2_app_kit::{NSWindow, NSWindowCollectionBehavior};
    let Ok(ptr) = win.ns_window() else { return };
    if ptr.is_null() {
        return;
    }
    let ns = ptr as *const NSWindow;
    unsafe {
        let Some(ns) = ns.as_ref() else { return };
        let behavior = ns.collectionBehavior()
            | NSWindowCollectionBehavior::CanJoinAllSpaces
            | NSWindowCollectionBehavior::FullScreenAuxiliary;
        ns.setCollectionBehavior(behavior);
        eprintln!("[buddy] over-fullscreen behaviour set: {:?}", ns.collectionBehavior());
    }
}

/// Diagnostic: the webview console isn't forwarded to the terminal, so JS calls
/// this to log into the same file we can read. (Temporary.)
#[tauri::command]
fn trace(msg: String) {
    eprintln!("[buddy-js] {msg}");
}

/// Quit the app (from the Settings "Quit Buddy" row).
#[tauri::command]
fn quit(app: AppHandle) {
    app.exit(0);
}

/// Morning-planner window mode. ON: drop always-on-top and become a normal Dock /
/// ⌘-Tab app (Regular) so the user can tab away to a meeting and back, and raise to
/// front — but NOT locked on top, so other apps can come forward (no takeover). OFF:
/// back to the quiet edge-drawer (always-on-top, Accessory / no Dock icon).
#[tauri::command]
fn set_morning_mode(app: AppHandle, on: bool) {
    if let Some(win) = app.get_webview_window("main") {
        // Morning is a real, resizable window (traffic-light buttons + resize edges);
        // the drawer is a frameless, fixed edge panel. Set the frame/chrome FIRST —
        // set_decorations resets the window level, so always-on-top must come AFTER it.
        let _ = win.set_decorations(on);
        let _ = win.set_resizable(on);
        // Morning can't shrink below the planner + 16px on every side (min-width 432 =
        // the 400px column + 16×2) and a comfortable min-height. Cleared for the drawer,
        // whose sliver is only ~2px wide.
        if on {
            let _ = win.set_min_size(Some(tauri::LogicalSize::new(432.0, 600.0)));
        } else {
            let _ = win.set_min_size(None::<tauri::LogicalSize<f64>>);
        }
        #[cfg(target_os = "macos")]
        morning_window_chrome(&win, on);
        let _ = win.set_always_on_top(!on);
        if on {
            let _ = win.show();
            let _ = win.set_focus();
        }
        // set_always_on_top(false) does NOT reset the level on a window created
        // alwaysOnTop, so morning stayed floating over other apps. Force it: morning is a
        // Normal-level window (goes behind when you work elsewhere); the drawer floats.
        #[cfg(target_os = "macos")]
        if let Ok(ptr) = win.ns_window() {
            if !ptr.is_null() {
                use objc2_app_kit::NSWindow;
                unsafe {
                    if let Some(ns) = (ptr as *const NSWindow).as_ref() {
                        ns.setLevel(if on { 0 } else { 3 }); // 0 = Normal, 3 = Floating (drawer)
                    }
                }
            }
        }
    }
    #[cfg(target_os = "macos")]
    {
        let policy = if on {
            tauri::ActivationPolicy::Regular
        } else {
            tauri::ActivationPolicy::Accessory
        };
        let _ = app.set_activation_policy(policy);
    }
}

/// Open Morning as its own standard macOS window. This is intentional: the
/// drawer is a frameless transparent utility window, while Morning is a normal
/// resizable document window. Mutating one native window between those roles
/// makes resize/display behavior brittle.
#[tauri::command]
fn open_morning_window(app: AppHandle, automatic: Option<bool>) -> Result<(), String> {
    // Recheck after the webview's async flush: an off switch must beat a queued open.
    let _guard = PREFERENCES_LOCK.lock().map_err(|_| "Preferences are busy.".to_string())?;
    if automatic == Some(true) && !load_preferences(app.clone())?.auto_morning {
        return Err("Automatic morning is disabled.".to_string());
    }
    use std::sync::atomic::Ordering;
    if let Some(win) = app.get_webview_window("morning") {
        #[cfg(target_os = "macos")]
        {
            let _ = app.set_activation_policy(tauri::ActivationPolicy::Regular);
            make_standard_morning_window(&win);
        }
        win.show().map_err(|e| e.to_string())?;
        MORNING_OPEN.store(true, Ordering::SeqCst);
        let _ = win.set_focus();
        #[cfg(target_os = "macos")]
        activate_and_raise_window(&win);
        // The webview keeps whatever it last showed — without this the re-shown
        // window is BLANK (the planner overlay hid itself when the day was done).
        // Opening the window is an explicit "show me the planner" intent.
        let _ = app.emit_to("morning", "buddy://morning-open", ());
        return Ok(());
    }

    let win = match WebviewWindowBuilder::new(
        &app,
        "morning",
        WebviewUrl::App("index.html".into()),
    )
    .title("Buddy")
    .inner_size(1200.0, 800.0)
    .min_inner_size(432.0, 600.0)
    .decorations(true)
    .resizable(true)
    .transparent(false)
    .always_on_top(false)
    .visible(false)
    .focused(true)
    .shadow(true)
    .build() {
        Ok(win) => win,
        Err(e) => {
            // Surface it: the caller (showMorning) must drop its "Morning is up"
            // guard, or the screen-edge stays muted with no window behind it.
            eprintln!("[buddy] open_morning_window failed: {e}");
            return Err(e.to_string());
        }
    };

    #[cfg(target_os = "macos")]
    make_standard_morning_window(&win);
    win.show().map_err(|e| e.to_string())?;
    MORNING_OPEN.store(true, Ordering::SeqCst);
    let _ = win.set_focus();

    #[cfg(target_os = "macos")]
    {
        let _ = app.set_activation_policy(tauri::ActivationPolicy::Regular);
        activate_and_raise_window(&win);
    }
    Ok(())
}

#[tauri::command]
fn hide_morning_window(app: AppHandle) {
    if let Some(win) = app.get_webview_window("morning") {
        let _ = win.hide();
    }
    MORNING_OPEN.store(false, std::sync::atomic::Ordering::SeqCst);
    let _ = app.emit("buddy://morning-closed", ());
    #[cfg(target_os = "macos")]
    {
        let _ = app.set_activation_policy(tauri::ActivationPolicy::Accessory);
    }
}

// ============ Full-screen celebration overlay ============
// The burst covers the WHOLE screen (bottom-right → top-left), not just the
// 452px drawer — so it plays in its own transparent, click-through, floating
// window (same second-window pattern as Morning). Created lazily, hidden when
// the burst ends. The webview boots with surface label "confetti" and renders
// ONLY the burst.
static PENDING_CELEBRATE: std::sync::Mutex<Option<(i32, u64)>> = std::sync::Mutex::new(None);
// Burst generation: each celebrate bumps it; hide_confetti_window no-ops on a stale
// gen so burst A's end-of-life hide can never orderOut a live burst B.
static CELEB_GEN: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// Whether Morning is OPEN — shown by Buddy and not yet closed by one of Buddy's
/// own paths (`hide_morning_window`, the window's close button). Minimized or
/// ⌘H-hidden still counts as open (NSWindow.isVisible says no for both — trusting
/// it would let the drawer pop up beside a minimized Morning). The edge watcher
/// stamps every reveal with this so the webview can heal a stale guard.
static MORNING_OPEN: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

// Rust-side breadcrumb into the same diagnostics log the web layer uses — records
// the overlay lifecycle even if the overlay webview is broken/deaf (RULE 3; this
// class of bug shipped invisible for six days). Privacy rules apply: no content.
fn diag_native(app: &AppHandle, evt: &str, extra: &str) {
    let ms = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    // Same ISO-8601 UTC shape the webview's diag() writes ("2026-12-19T02:10:56.105Z").
    // Native lines used to carry raw epoch-ms strings, so `pnpm diag` printed two clock
    // formats side by side and a merged timeline couldn't be sorted.
    let t = iso_utc_ms(ms);
    let comma = if extra.is_empty() { "" } else { "," };
    let _ = append_event(app.clone(), format!("{{\"t\":\"{t}\",\"evt\":\"{evt}\"{comma}{extra}}}"));
}

/// Epoch milliseconds → "YYYY-MM-DDTHH:MM:SS.mmmZ" (UTC), no date crate needed.
/// Days → civil date is Howard Hinnant's `civil_from_days`.
fn iso_utc_ms(ms: u64) -> String {
    let secs = ms / 1000;
    let (days, sod) = ((secs / 86_400) as i64, secs % 86_400);
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    format!(
        "{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}.{:03}Z",
        sod / 3600,
        (sod % 3600) / 60,
        sod % 60,
        ms % 1000
    )
}

#[cfg(test)]
mod diag_time_tests {
    use super::iso_utc_ms;
    #[test]
    fn formats_like_js_to_iso_string() {
        assert_eq!(iso_utc_ms(0), "1970-01-01T00:00:00.000Z");
        // An edge-alive line from the 2026-12-19 field log (JS: new Date(1797645979147).toISOString()).
        assert_eq!(iso_utc_ms(1_797_645_979_147), "2026-12-19T02:06:19.147Z");
        assert_eq!(iso_utc_ms(951_782_400_000), "2000-02-29T00:00:00.000Z"); // leap day
        assert_eq!(iso_utc_ms(1_798_761_599_999), "2026-12-31T23:59:59.999Z");
    }
}

/// The OS cursor in logical points (global display coordinates, origin at the
/// top-left of the main display — the same frame as `main_display_right_edge`).
/// Every step is null-checked and returns None when the window server declines
/// (seen around lock/unlock and wake): the `mouse_position` crate this replaces
/// called `.unwrap()` on CGEventSourceCreate, and with `panic = "abort"` one NULL
/// there would have taken the whole app down. Pure CoreGraphics — safe from any
/// thread, never a round trip to the main thread.
#[cfg(target_os = "macos")]
fn cursor_position() -> Option<(f64, f64)> {
    use core_graphics::event::CGEvent;
    use core_graphics::event_source::{CGEventSource, CGEventSourceStateID};
    let src = CGEventSource::new(CGEventSourceStateID::CombinedSessionState).ok()?;
    let p = CGEvent::new(src).ok()?.location();
    Some((p.x, p.y))
}

/// Right edge of the main display (the one with the menu bar) in logical points,
/// in the cursor's own frame. Pure CoreGraphics, thread-safe — the watcher used to
/// ask Tauri's `primary_monitor()` 60×/s, a blocking round trip to the main thread
/// that a stalled main thread could wedge forever (thread alive, edge dead).
#[cfg(target_os = "macos")]
fn main_display_right_edge() -> f64 {
    let b = core_graphics::display::CGDisplay::main().bounds();
    b.origin.x + b.size.width
}

#[cfg(all(test, target_os = "macos"))]
mod cursor_tests {
    #[test]
    fn cursor_position_is_null_safe_and_finite() {
        // A headless runner may get None (the window server refused) — the point is
        // that this never panics. With a real session the point must be finite.
        if let Some((x, y)) = super::cursor_position() {
            assert!(x.is_finite() && y.is_finite(), "got {x},{y}");
        }
    }

    #[test]
    fn main_display_right_edge_is_finite() {
        let r = super::main_display_right_edge();
        assert!(r.is_finite() && r >= 0.0, "got {r}");
    }
}

#[tauri::command]
fn celebrate_fullscreen(app: AppHandle, intensity: i32) {
    let gen = CELEB_GEN.fetch_add(1, std::sync::atomic::Ordering::SeqCst) + 1;
    *PENDING_CELEBRATE.lock().unwrap() = Some((intensity, gen));
    let existing = app.get_webview_window("confetti").is_some();
    diag_native(&app, "confetti-invoke", &format!("\"gen\":{gen},\"existing\":{existing}"));
    let win = match app.get_webview_window("confetti") {
        Some(w) => w,
        None => match WebviewWindowBuilder::new(&app, "confetti", WebviewUrl::App("index.html".into()))
            .title("Buddy")
            .transparent(true)
            .decorations(false)
            .resizable(false)
            .always_on_top(true)
            .visible(false)
            .focused(false)
            .shadow(false)
            .accept_first_mouse(false)
            // Never let WebKit park the burst's animation clock for a click-through,
            // never-key overlay window.
            .background_throttling(tauri::utils::config::BackgroundThrottlingPolicy::Disabled)
            .build()
        {
            Ok(w) => w,
            Err(e) => {
                eprintln!("[buddy] confetti window failed: {e}");
                diag_native(&app, "confetti-window-failed", "");
                return;
            }
        },
    };
    // Cover the screen the drawer lives on (fall back to primary).
    let mon = app.get_webview_window("main")
        .and_then(|m| m.current_monitor().ok().flatten())
        .or_else(|| win.primary_monitor().ok().flatten());
    if let Some(mon) = mon {
        let _ = win.set_position(*mon.position());
        let _ = win.set_size(*mon.size());
    }
    let _ = win.set_ignore_cursor_events(true);   // clicks pass straight through
    #[cfg(target_os = "macos")]
    allow_over_fullscreen(&win);
    let _ = win.show();
    // Existing window (webview already booted): deliver now. A FRESH window's
    // webview isn't listening yet — it collects the pending burst via
    // confetti_ready when it boots.
    let _ = app.emit_to("confetti", "buddy://celebrate", serde_json::json!({"i": intensity, "gen": gen}));
    diag_native(&app, "confetti-shown", &format!("\"gen\":{gen},\"visible\":{}", win.is_visible().unwrap_or(false)));
}

/// Called by the confetti webview once its listener is live — replays the
/// burst that triggered the window's creation (the direct emit predates boot).
#[tauri::command]
fn confetti_ready(app: AppHandle) {
    let pending = PENDING_CELEBRATE.lock().unwrap().take();
    diag_native(&app, "confetti-ready", &format!("\"pending\":{}", pending.is_some()));
    if let Some((i, gen)) = pending {
        let _ = app.emit_to("confetti", "buddy://celebrate", serde_json::json!({"i": i, "gen": gen}));
    }
}

/// The overlay asks to be hidden when its burst ENDS. `gen` guards the backstop
/// race: if a new burst started since (gen is stale), the hide is ignored —
/// otherwise burst A's cleanup could orderOut a live burst B. (And the historic
/// bug: this used to be invoked at burst START via clearConfetti — every
/// celebration hid itself. See dist/index.html clearConfetti.)
#[tauri::command]
fn hide_confetti_window(app: AppHandle, gen: Option<u64>) {
    let current = CELEB_GEN.load(std::sync::atomic::Ordering::SeqCst);
    let stale = gen.map(|g| g < current).unwrap_or(false);
    diag_native(&app, "confetti-hide", &format!("\"gen\":{},\"stale\":{stale}", gen.unwrap_or(0)));
    if stale { return; }
    if let Some(w) = app.get_webview_window("confetti") { let _ = w.hide(); }
}

// ============ App-icon cache refresh (macOS) ============
// After an update swaps the bundle on disk, Finder / Cmd-Tab / the Dock keep
// showing the OLD app icon out of the icon-services cache. Re-registering the
// bundle with LaunchServices (plus a bundle mtime touch) makes the system
// re-read the .icns — no terminal, nothing for the user to do. Runs once per
// app version (marker file in the app data dir), off the main thread.
#[cfg(target_os = "macos")]
fn refresh_app_icon_cache(app: &AppHandle) {
    let version = env!("CARGO_PKG_VERSION");
    let Some(marker) = app.path().app_data_dir().ok().map(|d| d.join("icon-refreshed-for")) else { return };
    if std::fs::read_to_string(&marker).map(|v| v.trim() == version).unwrap_or(false) {
        return; // already refreshed for this version
    }
    let Ok(exe) = std::env::current_exe() else { return };
    // …/Buddy.app/Contents/MacOS/buddy → …/Buddy.app
    let Some(bundle) = exe.ancestors().nth(3).map(|p| p.to_path_buf()) else { return };
    if bundle.extension().and_then(|e| e.to_str()) != Some("app") {
        return; // bare dev binary, no bundle to re-register
    }
    std::thread::spawn(move || {
        let _ = std::process::Command::new("/usr/bin/touch").arg(&bundle).status();
        let _ = std::process::Command::new(
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
        )
        .arg("-f")
        .arg(&bundle)
        .status();
        let _ = std::fs::write(&marker, version);
    });
}

/// Re-fit Morning to the current macOS screen's usable area. Called when the
/// web layer notices the active monitor changed while Morning is already open.
#[tauri::command]
fn fit_morning_window(app: AppHandle) {
    #[cfg(target_os = "macos")]
    if let Some(win) = app
        .get_webview_window("morning")
        .or_else(|| app.get_webview_window("main"))
    {
        if let Ok(ptr) = win.ns_window() {
            if !ptr.is_null() {
                use objc2_app_kit::NSWindow;
                unsafe {
                    if let Some(ns) = (ptr as *const NSWindow).as_ref() {
                        fit_morning_window_to_visible_screen(ns);
                    }
                }
            }
        }
    }
}

#[cfg(target_os = "macos")]
fn make_standard_morning_window(win: &tauri::WebviewWindow) {
    if let Ok(ptr) = win.ns_window() {
        if !ptr.is_null() {
            use objc2_app_kit::NSWindow;
            unsafe {
                if let Some(ns) = (ptr as *const NSWindow).as_ref() {
                    apply_standard_morning_chrome(ns);
                    fit_morning_window_to_visible_screen(ns);
                }
            }
        }
    }
}

#[cfg(target_os = "macos")]
fn activate_and_raise_window(win: &tauri::WebviewWindow) {
    use objc2::MainThreadMarker;
    use objc2_app_kit::{NSApplication, NSWindow};

    if let Some(mtm) = MainThreadMarker::new() {
        let app = NSApplication::sharedApplication(mtm);
        app.activateIgnoringOtherApps(true);
    }

    if let Ok(ptr) = win.ns_window() {
        if !ptr.is_null() {
            unsafe {
                if let Some(ns) = (ptr as *const NSWindow).as_ref() {
                    ns.makeKeyAndOrderFront(None);
                }
            }
        }
    }
}

/// Real wake/unlock triggers. `tauri::RunEvent::Resumed` never fires on macOS
/// sleep/wake (it's a startup/mobile-lifecycle event), so the v0.4.27 wake
/// summon was dead code — nothing ran at unlock and Morning stayed buried.
/// The OS signals that actually fire are NSWorkspaceDidWakeNotification (wake
/// from sleep — screen usually still locked) and the distributed
/// "com.apple.screenIsUnlocked" (the moment the user is really back). Emit on
/// both; the JS `resumeMorningCheck` is idempotent. The short delay lets
/// loginwindow finish handing focus back so the subsequent raise sticks.
#[cfg(target_os = "macos")]
fn emit_system_resumed(app: AppHandle) {
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(800));
        let _ = app.emit("buddy://system-resumed", ());
    });
}

#[cfg(target_os = "macos")]
fn register_wake_observers(app: AppHandle) {
    use block2::RcBlock;
    use objc2_app_kit::{NSWorkspace, NSWorkspaceDidWakeNotification};
    use objc2_foundation::{NSDistributedNotificationCenter, NSNotification, NSString};
    use std::ptr::NonNull;

    unsafe {
        let wake_app = app.clone();
        let wake_block =
            RcBlock::new(move |_: NonNull<NSNotification>| emit_system_resumed(wake_app.clone()));
        let token = NSWorkspace::sharedWorkspace()
            .notificationCenter()
            .addObserverForName_object_queue_usingBlock(
                Some(NSWorkspaceDidWakeNotification),
                None,
                None,
                &wake_block,
            );
        std::mem::forget(token); // app-lifetime observer — never unregistered

        let unlock_app = app.clone();
        let unlock_block =
            RcBlock::new(move |_: NonNull<NSNotification>| emit_system_resumed(unlock_app.clone()));
        let token = NSDistributedNotificationCenter::defaultCenter()
            .addObserverForName_object_queue_usingBlock(
                Some(&NSString::from_str("com.apple.screenIsUnlocked")),
                None,
                None,
                &unlock_block,
            );
        std::mem::forget(token);
    }
}

/// macOS: Morning should behave like a normal resizable document window. The
/// drawer starts as a frameless transparent utility, so when Morning turns on we
/// explicitly restore the standard titled/resizable frame. Avoid
/// FullSizeContentView here: it looks clean, but it makes the resize hit area
/// feel non-standard when the window is fitted to the screen.
#[cfg(target_os = "macos")]
fn morning_window_chrome(win: &tauri::WebviewWindow, on: bool) {
    use objc2_app_kit::{NSColor, NSWindow, NSWindowCollectionBehavior};
    let Ok(ptr) = win.ns_window() else { return };
    if ptr.is_null() {
        return;
    }
    let ns = ptr as *const NSWindow;
    unsafe {
        let Some(ns) = ns.as_ref() else { return };
        if on {
            apply_standard_morning_chrome(ns);
        } else {
            ns.setHasShadow(false);
            ns.setOpaque(false);
            ns.setBackgroundColor(Some(&NSColor::clearColor()));
        }
        // Tiling tools (Rectangle/Magnet, the green-button tile menu) IGNORE windows flagged
        // as auxiliary panels. The drawer needs CanJoinAllSpaces|FullScreenAuxiliary to float
        // over full-screen apps, but that same flag makes morning un-tileable. Strip it during
        // morning (→ a first-class window), restore it for the drawer.
        if on {
            ns.setCollectionBehavior(NSWindowCollectionBehavior::Default);
            fit_morning_window_to_visible_screen(ns);
        } else {
            ns.setCollectionBehavior(
                ns.collectionBehavior()
                    | NSWindowCollectionBehavior::CanJoinAllSpaces
                    | NSWindowCollectionBehavior::FullScreenAuxiliary,
            );
        }
    }
}

#[cfg(target_os = "macos")]
unsafe fn apply_standard_morning_chrome(ns: &objc2_app_kit::NSWindow) {
    use objc2_app_kit::{NSColor, NSWindowStyleMask, NSWindowTitleVisibility};
    ns.setTitlebarAppearsTransparent(false);
    ns.setTitleVisibility(NSWindowTitleVisibility::Visible);
    let mut mask = ns.styleMask();
    mask |= NSWindowStyleMask::Titled
        | NSWindowStyleMask::Closable
        | NSWindowStyleMask::Miniaturizable
        | NSWindowStyleMask::Resizable;
    mask &= !NSWindowStyleMask::FullSizeContentView;
    ns.setStyleMask(mask);
    ns.setHasShadow(true);
    ns.setOpaque(true);
    ns.setBackgroundColor(Some(&NSColor::whiteColor()));
    ns.setLevel(0);
}

/// macOS already knows the usable screen rectangle: `visibleFrame` excludes the
/// menu bar and Dock. Use that instead of guessing pixel gaps in the web layer.
#[cfg(target_os = "macos")]
unsafe fn fit_morning_window_to_visible_screen(ns: &objc2_app_kit::NSWindow) {
    if let Some(screen) = ns.screen() {
        let mut frame = screen.visibleFrame();
        // Leave the resize border reachable. An exact visibleFrame fit puts
        // the edge on the physical screen boundary, which makes manual edge
        // resizing feel unavailable on some display setups.
        const EDGE_INSET: f64 = 8.0;
        frame.origin.x += EDGE_INSET;
        frame.origin.y += EDGE_INSET;
        frame.size.width = (frame.size.width - EDGE_INSET * 2.0).max(432.0);
        frame.size.height = (frame.size.height - EDGE_INSET * 2.0).max(600.0);
        ns.setFrame_display(frame, true);
    }
}

/// Make the morning window translucent again at the START of the leave transition, so the
/// planner fade reveals the desktop instead of a flat white window. (During morning the
/// window is opaque white to hide the un-painted titlebar strip; if we keep that through
/// the fade, morning doesn't fade away — it just abruptly shrinks. Decorations/level are
/// reverted later by set_morning_mode(false).)
#[tauri::command]
fn morning_translucent(app: AppHandle) {
    #[cfg(target_os = "macos")]
    if let Some(win) = app.get_webview_window("main") {
        if let Ok(ptr) = win.ns_window() {
            if !ptr.is_null() {
                use objc2_app_kit::{NSColor, NSWindow};
                unsafe {
                    if let Some(ns) = (ptr as *const NSWindow).as_ref() {
                        ns.setHasShadow(false);
                        ns.setOpaque(false);
                        ns.setBackgroundColor(Some(&NSColor::clearColor()));
                    }
                }
            }
        }
    }
}

/// The running version, baked in from Cargo.toml at compile time.
#[tauri::command]
fn app_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

/// True for debug (dev) builds, false for release. Drives the "Dev Buddy" header.
#[tauri::command]
fn is_dev() -> bool {
    cfg!(debug_assertions)
}

/// Percent-encode for a mailto: URL (unreserved chars pass through).
fn percent_encode(s: &str) -> String {
    s.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => (b as char).to_string(),
            _ => format!("%{:02X}", b),
        })
        .collect()
}

/// Report a bug: the webview hands us a PNG screenshot of ONLY Buddy's UI plus a
/// logs string. Preferred path — write a zip and open an Apple Mail draft with it
/// ALREADY ATTACHED (no paste). If Mail scripting isn't available (other mail app
/// or permission denied), fall back to: screenshot on the clipboard + logs in the
/// body of a default-client draft (paste with ⌘V).
#[tauri::command]
fn report_bug(screenshot: String, logs: String) -> Result<(), String> {
    use base64::{engine::general_purpose, Engine as _};
    use std::io::Write;

    let ts = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let dir = std::env::temp_dir().join(format!("buddy-bug-{ts}"));
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;

    let png = dir.join("buddy-screenshot.png");
    let txt = dir.join("buddy-logs.txt");
    let b64 = screenshot.split(',').last().unwrap_or("");
    if let Ok(bytes) = general_purpose::STANDARD.decode(b64) {
        if let Ok(mut f) = std::fs::File::create(&png) { let _ = f.write_all(&bytes); }
    }
    let _ = std::fs::write(&txt, logs.as_bytes());

    // Preferred: Apple Mail draft with the zip attached, nothing to paste.
    let zip = dir.join("buddy-bug-report.zip");
    let _ = std::process::Command::new("zip").arg("-j").arg(&zip).arg(&png).arg(&txt).output();
    let mail_script = format!(
        "tell application \"Mail\"\nset m to make new outgoing message with properties {{subject:\"Buddy bug report\", visible:true}}\ntell m\nmake new to recipient at end of to recipients with properties {{address:\"hi+buddy@whale.fyi\"}}\nset content to \"Describe what happened here — the screenshot and logs are attached. Thank you!\"\ndelay 0.5\nmake new attachment with properties {{file name:POSIX file \"{}\"}} at after the last paragraph\nend tell\nactivate\nend tell",
        zip.to_string_lossy()
    );
    let mail_ok = std::process::Command::new("osascript")
        .arg("-e").arg(&mail_script)
        .status().map(|s| s.success()).unwrap_or(false);
    if mail_ok { return Ok(()); }

    // Fallback (other mail apps): screenshot on the clipboard, logs in the body.
    let set_clip = format!(
        "set the clipboard to (read (POSIX file \"{}\") as \u{00AB}class PNGf\u{00BB})",
        png.to_string_lossy()
    );
    let _ = std::process::Command::new("osascript").arg("-e").arg(&set_clip).status();
    let diag: String = logs.chars().take(2500).collect();
    let body = format!(
        "Describe what happened:\n\n\n\n— Paste your screenshot here (\u{2318}V) —\n\n\n--- diagnostics ---\n{diag}"
    );
    let mailto = format!(
        "mailto:hi+buddy@whale.fyi?subject={}&body={}",
        percent_encode("Buddy bug report"),
        percent_encode(&body)
    );
    let _ = std::process::Command::new("open").arg(mailto).spawn();
    Ok(())
}


/// Export completed tasks from the Mac app. Browser downloads can silently fail in
/// the Tauri webview, so write the Markdown file directly to Downloads and return
/// the path for a small in-app confirmation.
#[tauri::command]
fn export_done_tasks(filename: String, markdown: String) -> Result<String, String> {
    let safe_name: String = filename
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.') { c } else { '-' })
        .collect();
    let safe_name = if safe_name.ends_with(".md") && safe_name.len() > 3 {
        safe_name
    } else {
        "buddy-done.md".to_string()
    };

    let base = std::env::var_os("HOME")
        .map(std::path::PathBuf::from)
        .map(|p| p.join("Downloads"))
        .filter(|p| p.is_dir())
        .unwrap_or_else(std::env::temp_dir);
    let mut path = base.join(&safe_name);
    if path.exists() {
        let stem = safe_name.trim_end_matches(".md");
        let ts = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        path = base.join(format!("{stem}-{ts}.md"));
    }
    std::fs::write(&path, markdown.as_bytes()).map_err(|e| e.to_string())?;
    Ok(path.to_string_lossy().to_string())
}

// ============ "Reserve space when pinned" — Accessibility window nudging ============
// When ON, a background loop watches other apps' on-screen windows and pushes any
// that intrude into Buddy's right-edge column back out (shrink if wide, else slide
// left). It's an approximation (can't touch fullscreen/non-resizable windows) and
// needs the user's Accessibility permission. Off by default.
#[cfg(target_os = "macos")]
mod reserve {
    use core_foundation::base::{CFRelease, CFTypeRef, TCFType};
    use core_foundation::boolean::CFBoolean;
    use core_foundation::dictionary::{CFDictionary, CFDictionaryRef};
    use core_foundation::string::{CFString, CFStringRef};
    use core_foundation::array::CFArrayRef;
    use core_graphics::geometry::{CGPoint, CGRect, CGSize};
    use std::os::raw::c_void;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::time::Duration;

    static ACTIVE: AtomicBool = AtomicBool::new(false);
    static STARTED: AtomicBool = AtomicBool::new(false);
    const STRIP: f64 = 416.0; // visible drawer width (incl. an ~8px gap to the card — matches Buddy's inter-card gap)
    const MIN_W: f64 = 240.0; // never shrink a window narrower than this
    const AX_POINT: u32 = 1; // kAXValueCGPointType
    const AX_SIZE: u32 = 2; // kAXValueCGSizeType
    const CF_SINT32: i32 = 3; // kCFNumberSInt32Type

    #[link(name = "ApplicationServices", kind = "framework")]
    extern "C" {
        fn AXUIElementCreateApplication(pid: i32) -> CFTypeRef;
        fn AXUIElementCopyAttributeValue(el: CFTypeRef, attr: CFStringRef, out: *mut CFTypeRef) -> i32;
        fn AXUIElementSetAttributeValue(el: CFTypeRef, attr: CFStringRef, val: CFTypeRef) -> i32;
        fn AXValueCreate(ty: u32, ptr: *const c_void) -> CFTypeRef;
        fn AXValueGetValue(val: CFTypeRef, ty: u32, ptr: *mut c_void) -> bool;
        fn AXIsProcessTrusted() -> bool;
        fn AXIsProcessTrustedWithOptions(options: CFDictionaryRef) -> bool;
    }
    #[link(name = "CoreGraphics", kind = "framework")]
    extern "C" {
        fn CGMainDisplayID() -> u32;
        fn CGDisplayBounds(display: u32) -> CGRect;
        fn CGWindowListCopyWindowInfo(option: u32, rel: u32) -> CFArrayRef;
    }
    #[link(name = "CoreFoundation", kind = "framework")]
    extern "C" {
        fn CFArrayGetCount(a: CFArrayRef) -> isize;
        fn CFArrayGetValueAtIndex(a: CFArrayRef, idx: isize) -> *const c_void;
        fn CFDictionaryGetValue(d: *const c_void, key: *const c_void) -> *const c_void;
        fn CFNumberGetValue(n: *const c_void, ty: i32, value: *mut c_void) -> bool;
        fn CFBooleanGetValue(b: CFTypeRef) -> bool;
    }

    fn cfs(v: &str) -> CFString { CFString::new(v) }

    fn prompt_trust() -> bool {
        unsafe {
            let dict = CFDictionary::from_CFType_pairs(&[(
                cfs("AXTrustedCheckOptionPrompt").as_CFType(),
                CFBoolean::true_value().as_CFType(),
            )]);
            AXIsProcessTrustedWithOptions(dict.as_concrete_TypeRef())
        }
    }

    unsafe fn copy_attr(el: CFTypeRef, attr: &str) -> Option<CFTypeRef> {
        let mut out: CFTypeRef = std::ptr::null();
        if AXUIElementCopyAttributeValue(el, cfs(attr).as_concrete_TypeRef(), &mut out) == 0 && !out.is_null() {
            Some(out)
        } else {
            None
        }
    }
    unsafe fn ax_point(win: CFTypeRef, attr: &str) -> Option<CGPoint> {
        let v = copy_attr(win, attr)?;
        let mut p = CGPoint { x: 0.0, y: 0.0 };
        let ok = AXValueGetValue(v, AX_POINT, &mut p as *mut _ as *mut c_void);
        CFRelease(v);
        if ok { Some(p) } else { None }
    }
    unsafe fn ax_size(win: CFTypeRef, attr: &str) -> Option<CGSize> {
        let v = copy_attr(win, attr)?;
        let mut sz = CGSize { width: 0.0, height: 0.0 };
        let ok = AXValueGetValue(v, AX_SIZE, &mut sz as *mut _ as *mut c_void);
        CFRelease(v);
        if ok { Some(sz) } else { None }
    }
    unsafe fn ax_set(win: CFTypeRef, attr: &str, ty: u32, ptr: *const c_void) {
        let v = AXValueCreate(ty, ptr);
        if !v.is_null() {
            AXUIElementSetAttributeValue(win, cfs(attr).as_concrete_TypeRef(), v);
            CFRelease(v);
        }
    }
    unsafe fn ax_string(win: CFTypeRef, attr: &str) -> Option<String> {
        let v = copy_attr(win, attr)?;
        Some(CFString::wrap_under_create_rule(v as CFStringRef).to_string())
    }
    unsafe fn ax_is_true(win: CFTypeRef, attr: &str) -> bool {
        if let Some(v) = copy_attr(win, attr) { let b = CFBooleanGetValue(v); CFRelease(v); b } else { false }
    }

    // Pids of apps that own a NORMAL window (window layer 0). Layer 0 = ordinary
    // app windows; the volume/brightness HUD, menu bar, Dock, notifications,
    // Control Center, Spotlight, etc. all live on higher layers, so they're
    // skipped here and never touched.
    unsafe fn owner_pids(own: i32) -> Vec<i32> {
        let arr = CGWindowListCopyWindowInfo(1 /* onScreenOnly */, 0);
        if arr.is_null() { return vec![]; }
        let pid_key = cfs("kCGWindowOwnerPID");
        let pid_ref = pid_key.as_concrete_TypeRef() as *const c_void;
        let layer_key = cfs("kCGWindowLayer");
        let layer_ref = layer_key.as_concrete_TypeRef() as *const c_void;
        let mut pids: Vec<i32> = vec![];
        let n = CFArrayGetCount(arr);
        for i in 0..n {
            let dict = CFArrayGetValueAtIndex(arr, i);
            if dict.is_null() { continue; }
            // Only normal-layer windows.
            let lval = CFDictionaryGetValue(dict, layer_ref);
            let mut layer: i32 = -1;
            if !lval.is_null() { CFNumberGetValue(lval, CF_SINT32, &mut layer as *mut _ as *mut c_void); }
            if layer != 0 { continue; }
            let val = CFDictionaryGetValue(dict, pid_ref);
            if val.is_null() { continue; }
            let mut pid: i32 = 0;
            if CFNumberGetValue(val, CF_SINT32, &mut pid as *mut _ as *mut c_void)
                && pid > 0 && pid != own && !pids.contains(&pid)
            {
                pids.push(pid);
            }
        }
        CFRelease(arr as CFTypeRef);
        pids
    }

    unsafe fn nudge(strip_left: f64) {
        let own = std::process::id() as i32;
        for pid in owner_pids(own) {
            let app = AXUIElementCreateApplication(pid);
            if app.is_null() { continue; }
            if let Some(wins) = copy_attr(app, "AXWindows") {
                let warr = wins as CFArrayRef;
                let wc = CFArrayGetCount(warr);
                for j in 0..wc {
                    let win = CFArrayGetValueAtIndex(warr, j) as CFTypeRef;
                    if win.is_null() { continue; }
                    // Only real document windows — skip dialogs, sheets, popovers,
                    // panels (non-AXStandardWindow) and minimized windows.
                    if ax_string(win, "AXSubrole").as_deref() != Some("AXStandardWindow") { continue; }
                    if ax_is_true(win, "AXMinimized") { continue; }
                    if let (Some(pos), Some(sz)) = (ax_point(win, "AXPosition"), ax_size(win, "AXSize")) {
                        if pos.x + sz.width > strip_left + 1.0 {
                            if pos.x < strip_left - MIN_W {
                                let ns = CGSize { width: strip_left - pos.x, height: sz.height };
                                ax_set(win, "AXSize", AX_SIZE, &ns as *const _ as *const c_void);
                            } else {
                                let np = CGPoint { x: (strip_left - sz.width).max(0.0), y: pos.y };
                                ax_set(win, "AXPosition", AX_POINT, &np as *const _ as *const c_void);
                            }
                        }
                    }
                }
                CFRelease(wins);
            }
            CFRelease(app);
        }
    }

    /// Is Buddy's CURRENT binary trusted for Accessibility? Auto-updates can
    /// re-sign the app, and macOS keys the TCC grant to the binary — an old,
    /// stale "Buddy" row in System Settings then reads as NOT trusted here,
    /// and the nudge loop silently no-ops. Surfaced to Settings so the outage
    /// is visible instead of silent.
    pub fn trusted() -> bool {
        unsafe { AXIsProcessTrusted() }
    }

    pub fn set(on: bool) {
        ACTIVE.store(on, Ordering::SeqCst);
        if on {
            prompt_trust(); // shows the one-time Accessibility prompt if not yet granted
            if !STARTED.swap(true, Ordering::SeqCst) {
                std::thread::spawn(|| loop {
                    std::thread::sleep(Duration::from_millis(700));
                    if !ACTIVE.load(Ordering::SeqCst) { continue; }
                    unsafe {
                        if !AXIsProcessTrusted() { continue; }
                        let b = CGDisplayBounds(CGMainDisplayID());
                        nudge(b.origin.x + b.size.width - STRIP);
                    }
                });
            }
        }
    }
}

/// Toggle "reserve space when pinned" (JS calls this when pin/setting changes).
#[tauri::command]
fn set_reserve(on: bool) {
    #[cfg(target_os = "macos")]
    reserve::set(on);
    #[cfg(not(target_os = "macos"))]
    let _ = on;
}

/// Whether the Accessibility permission is granted to THIS binary — the
/// "Give Buddy room" feature is a silent no-op without it. JS shows a
/// re-grant hint in Settings when this is false.
#[tauri::command]
fn reserve_trusted() -> bool {
    #[cfg(target_os = "macos")]
    return reserve::trusted();
    #[cfg(not(target_os = "macos"))]
    false
}

// ============ Durable state file — the origin-independent source of truth ============
// localStorage is bound to the webview ORIGIN, so a dev-port change / dev→prod / a
// Tauri config change opens a different (often empty) store and strands the old data.
// We mirror every save to a plain JSON file in the app-data dir, which is
// origin-independent and survives a localStorage clear. Written atomically (temp file
// + rename) so a crash mid-write can never truncate the good copy.
fn state_file(app: &AppHandle) -> Option<std::path::PathBuf> {
    app.path().app_data_dir().ok().map(|d| d.join("buddy-state.json"))
}

// Presentation preferences are local to this Mac, never part of task sync/recovery.
#[derive(Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase", default)]
struct LocalPreferences {
    auto_morning: bool,
    shortcut_enabled: bool,
}
impl Default for LocalPreferences {
    fn default() -> Self { Self { auto_morning: true, shortcut_enabled: false } }
}
const INVALID_PREFERENCES: &str = "Buddy preferences contain invalid data.";
static PREFERENCES_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

#[tauri::command]
fn load_preferences(app: AppHandle) -> Result<LocalPreferences, String> {
    let path = app.path().app_data_dir().map_err(|e| e.to_string())?.join("buddy-preferences.json");
    match std::fs::read(path) {
        Ok(bytes) => serde_json::from_slice(&bytes).map_err(|_| INVALID_PREFERENCES.to_string()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(LocalPreferences::default()),
        Err(_) => Err("Could not read Buddy's local preferences.".to_string()),
    }
}

fn apply_drawer_shortcut(app: &AppHandle, enabled: bool) -> Result<(), String> {
    #[cfg(desktop)] {
        use tauri_plugin_global_shortcut::GlobalShortcutExt;
        let shortcut = app.global_shortcut();
        let registered = shortcut.is_registered("Super+Alt+KeyB");
        if enabled && !registered {
            shortcut.register("Super+Alt+KeyB").map_err(|_| "Could not enable ⌘⌥B. Another app may be using it.".to_string())?;
        } else if !enabled && registered {
            shortcut.unregister("Super+Alt+KeyB").map_err(|_| "Could not disable the shortcut. Please restart Buddy.".to_string())?;
        }
    }
    Ok(())
}

#[tauri::command]
fn drawer_shortcut_registered(app: AppHandle) -> bool {
    #[cfg(desktop)] {
        use tauri_plugin_global_shortcut::GlobalShortcutExt;
        return app.global_shortcut().is_registered("Super+Alt+KeyB");
    }
    #[cfg(not(desktop))] { false }
}

#[tauri::command]
fn set_preference(app: AppHandle, key: String, enabled: bool) -> Result<LocalPreferences, String> {
    let _guard = PREFERENCES_LOCK.lock().map_err(|_| "Preferences are busy.".to_string())?;
    let old = match load_preferences(app.clone()) {
        Ok(p) => p,
        Err(e) if e == INVALID_PREFERENCES => {
            let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
            let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_nanos();
            std::fs::copy(dir.join("buddy-preferences.json"), dir.join(format!("buddy-preferences.invalid-{stamp}.json")))
                .map_err(|_| "Could not preserve invalid preferences. No changes were made.".to_string())?;
            LocalPreferences { auto_morning: false, shortcut_enabled: false }
        }
        Err(e) => return Err(e),
    };
    let mut next = old.clone();
    match key.as_str() {
        "autoMorning" => next.auto_morning = enabled,
        "shortcutEnabled" => next.shortcut_enabled = enabled,
        _ => return Err("Unknown preference.".to_string()),
    }
    if key == "shortcutEnabled" { apply_drawer_shortcut(&app, next.shortcut_enabled)?; }
    let result = (|| -> Result<(), String> {
        let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
        std::fs::create_dir_all(&dir).map_err(|_| "Could not save preferences.".to_string())?;
        let tmp = dir.join("buddy-preferences.tmp");
        std::fs::write(&tmp, serde_json::to_vec(&next).map_err(|e| e.to_string())?)
            .map_err(|_| "Could not save preferences.".to_string())?;
        std::fs::rename(tmp, dir.join("buddy-preferences.json"))
            .map_err(|_| "Could not save preferences.".to_string())
    })();
    if let Err(error) = result {
        if key == "shortcutEnabled" { let _ = apply_drawer_shortcut(&app, old.shortcut_enabled); }
        return Err(error);
    }
    let _ = app.emit("buddy://preferences", &next);
    Ok(next)
}

// Last state that looked recoverable. This is deliberately separate from the
// primary file: if a bad launch writes an empty same-day state, the recovery file
// keeps the last real task list instead of being overwritten by that empty save.
fn recovery_state_file(app: &AppHandle) -> Option<std::path::PathBuf> {
    app.path().app_data_dir().ok().map(|d| d.join("buddy-state.recovery.json"))
}

// ============ Diagnostics event log (privacy-safe JSONL) ============
// trace() only hits stderr, which evaporates for the installed app — so field
// incidents were undiagnosable after the fact. The webview batches structured
// events (NO task text, ever — names/counts/versions/timings only) and appends
// them here. Rotates at ~1 MB: current → .1, old .1 dropped. Read it with
// `scripts/buddy-diag.sh` or directly at
// ~/Library/Application Support/fyi.whale.buddy/buddy-events.jsonl
fn events_file(app: &AppHandle) -> Option<std::path::PathBuf> {
    app.path().app_data_dir().ok().map(|d| d.join("buddy-events.jsonl"))
}

#[tauri::command]
fn append_event(app: AppHandle, lines: String) -> Result<(), String> {
    use std::io::Write;
    let path = events_file(&app).ok_or("no app data dir")?;
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    // Rotate before writing so the current file stays bounded.
    if let Ok(meta) = std::fs::metadata(&path) {
        if meta.len() > 1_000_000 {
            let _ = std::fs::rename(&path, path.with_extension("jsonl.1"));
        }
    }
    let mut f = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&path)
        .map_err(|e| e.to_string())?;
    // One write(2) per append: `writeln!` issues two (payload, then "\n"), and the
    // edge watcher now appends from its own thread while the webview's diagFlush
    // appends from another — two O_APPEND writers × two syscalls can interleave
    // into `{…}{…}` and break `pnpm diag` parsing.
    f.write_all(format!("{lines}\n").as_bytes()).map_err(|e| e.to_string())
}

fn state_has_array_items(v: &serde_json::Value, path: &[&str]) -> bool {
    let mut cur = v;
    for key in path {
        cur = match cur.get(*key) {
            Some(next) => next,
            None => return false,
        };
    }
    cur.as_array().map(|a| !a.is_empty()).unwrap_or(false)
}

fn state_has_object_items(v: &serde_json::Value, key: &str) -> bool {
    v.get(key)
        .and_then(|x| x.as_object())
        .map(|o| !o.is_empty())
        .unwrap_or(false)
}

fn is_recoverable_state(blob: &str) -> bool {
    let Ok(v) = serde_json::from_str::<serde_json::Value>(blob) else {
        return false;
    };
    state_has_array_items(&v, &["today", "items"])
        || state_has_array_items(&v, &["deferred"])
        || state_has_object_items(&v, "tombstones")
        || !v.get("erasedAt").unwrap_or(&serde_json::Value::Null).is_null()
}

fn today_items_len(v: &serde_json::Value) -> usize {
    v.pointer("/today/items")
        .and_then(|x| x.as_array())
        .map(|a| a.len())
        .unwrap_or(0)
}

// DURABILITY RATCHET: the recovery file exists to survive an accidental empty save, so
// it must NEVER be overwritten by a blob that has FEWER today-items than what it already
// holds for the same (or older) day — unless a real "erase all" (a newer erasedAt)
// explains the drop. Without this, a normal day's leftover tombstones made an empty-today
// save look "recoverable" and it clobbered the last real task list (the original data-loss
// bug). Returns true when we should KEEP the existing recovery file and skip the write.
fn recovery_should_keep_existing(new_blob: &str, existing: &str) -> bool {
    let (Ok(n), Ok(e)) = (
        serde_json::from_str::<serde_json::Value>(new_blob),
        serde_json::from_str::<serde_json::Value>(existing),
    ) else {
        return false; // can't compare → don't block the write
    };
    let n_erased = n.get("erasedAt").and_then(|x| x.as_i64());
    let e_erased = e.get("erasedAt").and_then(|x| x.as_i64()).unwrap_or(0);
    if n_erased.unwrap_or(0) > e_erased {
        return false; // a real erase-all explains the empty → allow overwrite
    }
    let n_date = n.pointer("/today/date").and_then(|x| x.as_str());
    let e_date = e.pointer("/today/date").and_then(|x| x.as_str());
    if let (Some(nd), Some(ed)) = (n_date, e_date) {
        if nd > ed {
            return false; // genuinely a newer day → ok for it to start empty
        }
    }
    today_items_len(&n) < today_items_len(&e) // same/older day with fewer items → keep existing
}

#[tauri::command]
fn load_state(app: AppHandle) -> Option<String> {
    let p = state_file(&app)?;
    std::fs::read_to_string(p).ok()
}

#[tauri::command]
fn load_recovery_state(app: AppHandle) -> Option<String> {
    let p = recovery_state_file(&app)?;
    std::fs::read_to_string(p).ok()
}

#[tauri::command]
fn save_state(app: AppHandle, blob: String) -> Result<(), String> {
    let p = state_file(&app).ok_or("no app data dir")?;
    if let Some(dir) = p.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let tmp = p.with_extension("json.tmp");
    std::fs::write(&tmp, blob.as_bytes()).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, &p).map_err(|e| e.to_string())?;

    if is_recoverable_state(&blob) {
        if let Some(rp) = recovery_state_file(&app) {
            // Ratchet: don't let an emptier same/older-day blob overwrite a fuller recovery.
            let keep_existing = std::fs::read_to_string(&rp)
                .ok()
                .map(|existing| recovery_should_keep_existing(&blob, &existing))
                .unwrap_or(false);
            if !keep_existing {
                let rtmp = rp.with_extension("json.tmp");
                if std::fs::write(&rtmp, blob.as_bytes()).is_ok() {
                    let _ = std::fs::rename(&rtmp, &rp);
                }
            }
        }
    }

    Ok(())
}

/// Auto-updater: ask GitHub Releases whether a newer signed build exists.
/// Returns Some(version) if an update is available, None if we're current.
#[tauri::command]
async fn check_for_update(app: AppHandle) -> Result<Option<String>, String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    match updater.check().await {
        Ok(Some(update)) => Ok(Some(update.version)),
        Ok(None) => Ok(None),
        Err(e) => Err(e.to_string()),
    }
}

/// Auto-updater: download + install the available update, then relaunch into it.
#[tauri::command]
async fn install_update(app: AppHandle) -> Result<(), String> {
    let updater = app.updater().map_err(|e| e.to_string())?;
    let update = updater
        .check()
        .await
        .map_err(|e| e.to_string())?
        .ok_or_else(|| "No update available".to_string())?;
    update
        .download_and_install(|_chunk, _total| {}, || {})
        .await
        .map_err(|e| e.to_string())?;
    app.restart();
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let mut builder = tauri::Builder::default();

    // Single-instance guard MUST be the first plugin registered (Tauri requirement).
    // If Buddy is already running, a second launch just focuses the existing window —
    // two webviews must never fight over the same state file.
    #[cfg(desktop)]
    {
        builder = builder.plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(win) = app.get_webview_window("main") {
                let _ = win.show();
                let _ = win.set_focus();
            }
        }));
    }

    // Global shortcut plugin — desktop only, explicit modified chords only.
    #[cfg(desktop)]
    {
        use tauri_plugin_global_shortcut::{Builder as GsBuilder, ShortcutState};

        builder = builder.plugin(
            GsBuilder::new()
                .with_handler(|app, shortcut, event| {
                    use tauri_plugin_global_shortcut::{Code, Modifiers};
                    use std::sync::atomic::{AtomicBool, Ordering};
                    static DRAWER_DOWN: AtomicBool = AtomicBool::new(false);
                    static MORNING_DOWN: AtomicBool = AtomicBool::new(false);
                    let morning = shortcut.matches(Modifiers::SUPER | Modifiers::ALT | Modifiers::CONTROL, Code::KeyM);
                    let drawer = shortcut.matches(Modifiers::SUPER | Modifiers::ALT, Code::KeyB);
                    if !morning && !drawer { return; }
                    let held = if morning { &MORNING_DOWN } else { &DRAWER_DOWN };
                    if event.state == ShortcutState::Released { held.store(false, Ordering::SeqCst); return; }
                    if held.swap(true, Ordering::SeqCst) { return; }
                    diag_native(app, "shortcut-summon", if morning { "\"target\":\"morning\"" } else { "\"target\":\"drawer\"" });
                    if morning { toggle_morning(app); } else { toggle_drawer(app); }

                })
                .build(),
        );
    }

    builder
        .plugin(tauri_plugin_updater::Builder::new().build())
        // "Open at login" — LaunchAgent (modern macOS login item, no deprecated APIs).
        .plugin(tauri_plugin_autostart::Builder::new().app_name("Buddy").build())
        .invoke_handler(tauri::generate_handler![trace, quit, load_preferences, set_preference, drawer_shortcut_registered, app_version, is_dev, report_bug, export_done_tasks, set_reserve, reserve_trusted, set_morning_mode, open_morning_window, hide_morning_window, fit_morning_window, morning_translucent, celebrate_fullscreen, confetti_ready, hide_confetti_window, check_for_update, install_update, load_state, load_recovery_state, save_state, append_event])
        .setup(|app| {
            // Own the handle (clone) so it doesn't hold an immutable borrow of `app`
            // across the later `set_activation_policy` call (which needs `&mut app`).
            let handle = app.handle().clone();

            // Nudge the macOS icon-services cache once per version so updates
            // show the current app icon without any user action.
            #[cfg(target_os = "macos")]
            refresh_app_icon_cache(&handle);

            // Wake + screen-unlock → bring an unplanned Morning forward.
            #[cfg(target_os = "macos")]
            register_wake_observers(handle.clone());

            // DEV ONLY: auto-fire a celebration a few seconds after launch so the
            // overlay pipeline can be verified without clicking tasks.
            #[cfg(debug_assertions)]
            {
                let h2 = handle.clone();
                std::thread::spawn(move || {
                    std::thread::sleep(std::time::Duration::from_secs(4));
                    let h3 = h2.clone();
                    let _ = h2.run_on_main_thread(move || celebrate_fullscreen(h3, 100));
                });
            }

            // --- Menu-bar (tray) icon + menu ---
            let toggle_item = MenuItemBuilder::with_id("toggle", "Show / Hide Buddy").build(app)?;
            let morning_item = MenuItemBuilder::with_id("morning", "Morning…").build(app)?;
            let settings_item = MenuItemBuilder::with_id("settings", "Settings…").build(app)?;
            let report_item = MenuItemBuilder::with_id("report", "Report a bug…").build(app)?;
            let quit_item = MenuItemBuilder::with_id("quit", "Quit Buddy").build(app)?;
            let menu = MenuBuilder::new(app)
                .items(&[&toggle_item, &morning_item, &settings_item, &report_item])
                .separator()
                .items(&[&quit_item])
                .build()?;

            // Dev builds use a RED, non-template tray icon so a running dev instance is
            // unmistakable next to the installed (black, templated) release app.
            let dev = cfg!(debug_assertions);
            let tray_icon = if dev {
                tauri::image::Image::from_bytes(include_bytes!("../icons/tray-dev.png")).expect("tray icon")
            } else {
                tauri::image::Image::from_bytes(include_bytes!("../icons/tray.png")).expect("tray icon")
            };
            // Release icon is black-on-transparent → templated so macOS tints it for
            // light/dark menu bars. The dev (red) icon must NOT be templated, or the
            // red would be flattened to monochrome. (`icon_templated` replaces the
            // `icon(..).icon_as_template(bool)` pair, deprecated in Tauri 2.13.)
            let tray = TrayIconBuilder::with_id("buddy-tray");
            let tray = if dev { tray.icon(tray_icon) } else { tray.icon_templated(tray_icon) };
            let _tray = tray
                .tooltip(if dev { "Dev Buddy" } else { "Buddy" })
                .menu(&menu)
                // A normal (left) click opens the menu. Buddy itself is summoned by
                // the right screen-edge, the global shortcut, or the menu's Show/Hide.
                .show_menu_on_left_click(true)
                .on_menu_event(|app, event| match event.id().as_ref() {
                    "toggle" => toggle_drawer(app),
                    "morning" => toggle_morning(app),
                    "settings" => { let _ = app.emit("buddy://settings", ()); }
                    "report" => { let _ = app.emit("buddy://report-bug", ()); }
                    "quit" => app.exit(0),
                    _ => {}
                })
                .build(app)?;

            // --- Optional modified shortcut; ordinary typing keys are never global ---
            #[cfg(desktop)]
            {
                use tauri_plugin_global_shortcut::GlobalShortcutExt;
                if let Ok(prefs) = load_preferences(handle.clone()) {
                    if let Err(e) = apply_drawer_shortcut(&handle, prefs.shortcut_enabled) {
                        eprintln!("[buddy] {e}");
                    }
                }
                // Show-off shortcut: ⌘⌥⌃M toggles the morning planner from anywhere
                // (raises the window first — see `toggle_morning`).
                if let Err(e) = handle.global_shortcut().register("Super+Alt+Control+KeyM") {
                    eprintln!("[buddy] could not register the morning (⌘⌥⌃M) shortcut: {e}");
                }
            }

            // Reveal on launch WITHOUT positioning — the web layer (nativeFit) owns
            // sizing/position so the full-screen morning isn't snapped back to the strip.
            if let Some(win) = handle.get_webview_window("main") {
                // Let Buddy appear OVER apps in native full-screen mode. The window is
                // already alwaysOnTop, but a floating window can't draw over a
                // full-screen Space unless its collection behaviour opts in — without
                // this, morning "flashes then hides behind" a full-screen browser.
                #[cfg(target_os = "macos")]
                allow_over_fullscreen(&win);
                let _ = win.show();
            }

            // No Dock icon: behave like a menu-bar utility (macOS "Accessory").
            #[cfg(target_os = "macos")]
            {
                let _ = app.set_activation_policy(tauri::ActivationPolicy::Accessory);
            }

            // --- Global cursor monitor: owns BOTH reveal and hide --------------
            // A webview can only sense the mouse inside its own window, and its
            // mouse-leave fires unreliably the instant the cursor crosses the
            // (transparent, non-focused) window border — that was the finicky
            // "won't tuck back" bug. So one poll of the REAL OS cursor drives
            // everything. We classify the cursor into three zones and act only on
            // the transition INTO a zone (not 60×/sec):
            //   zone 2 = touching the right screen edge → reveal
            //   zone 1 = over the open drawer            → stay
            //   zone 0 = left of the drawer              → hide
            // Same poll, both directions → rock-solid, no web mouse-leave needed.
            //
            // This loop makes no blocking channel round trip to the main thread: cursor
            // and display bounds come straight from CoreGraphics, "is Morning open" is
            // an atomic, and set_focus is a fire-and-forget message. (emit/get_window
            // still take Tauri's short webview mutex, and a breadcrumb is one bounded
            // file append.) A stalled main thread must not be able to wedge this
            // thread (thread alive, edge dead — the 2026-09-07 symptom).
            // The CGEventSource is deliberately rebuilt per tick, as the old crate did:
            // a cached source could go stale across lock/unlock without ever failing.
            #[cfg(target_os = "macos")]
            {
                let h = handle.clone();
                std::thread::spawn(move || {
                    use std::sync::atomic::Ordering;
                    use std::time::{Duration, Instant};
                    const DRAWER_W: f64 = 416.0; // the visible drawer's left edge (the window is wider for the shadow); hide when the cursor passes it
                    const TICK_MS: u64 = 16;
                    const OUTAGE_TICK_MS: u64 = 250; // back off while the OS refuses cursor reads
                    // Dwell times: the cursor must REST at the edge before revealing
                    // (so a quick brush-past doesn't pop it), and rest off the drawer
                    // a moment before hiding (so a small drift doesn't snap it shut).
                    // Measured on the CLOCK, never in ticks: macOS App Nap throttles this
                    // background thread's 16ms sleep to ~70-130ms, which stretched a
                    // 31-tick "500ms" into 2-4 seconds of holding still (2026-10-21 report:
                    // the edge "stopped working" — heartbeats showed 7-14 ticks/s, not 60).
                    const REVEAL_DWELL: Duration = Duration::from_millis(500);
                    const HIDE_GRACE: Duration = Duration::from_millis(160);
                    // Breadcrumbs (RULE 3), all privacy-safe counts/flags: a heartbeat every
                    // 5 min (so silence is evidence the thread is gone), reveals at most once
                    // per minute with a count, and one line per cursor-read outage. The
                    // 2026-09-07 report was untraceable without them.
                    const HEARTBEAT_EVERY: Duration = Duration::from_secs(300);
                    const REVEAL_LOG_EVERY: Duration = Duration::from_secs(60);
                    const OUTAGE_LOG_AFTER: u32 = 500 / TICK_MS as u32; // ~0.5s of refusals
                    let mut edge_since: Option<Instant> = None; // when this edge visit began
                    let mut away_since: Option<Instant> = None; // when this away visit began
                    let mut edge_fired = false; // revealed during this edge visit
                    let mut away_fired = false; // hidden during this away visit
                    let mut last_beat = Instant::now();
                    let (mut beat_ticks, mut beat_reveals, mut beat_hides, mut beat_unavailable) = (0u64, 0u32, 0u32, 0u32);
                    let mut last_reveal_log: Option<Instant> = None;
                    let mut reveals_since_log = 0u32;
                    let mut unavailable_ticks = 0u32; // consecutive ticks the OS refused a cursor read
                    let mut unavailable_since: Option<Instant> = None;
                    let mut outage_logged = false;
                    loop {
                        let tick = if unavailable_ticks >= OUTAGE_LOG_AFTER { OUTAGE_TICK_MS } else { TICK_MS };
                        std::thread::sleep(Duration::from_millis(tick));
                        beat_ticks += 1;
                        if last_beat.elapsed() >= HEARTBEAT_EVERY {
                            last_beat = Instant::now();
                            diag_native(
                                &h,
                                "edge-alive",
                                &format!("\"ticks\":{beat_ticks},\"reveals\":{beat_reveals},\"hides\":{beat_hides},\"unavailable\":{beat_unavailable}"),
                            );
                            beat_ticks = 0;
                            beat_reveals = 0;
                            beat_hides = 0;
                            beat_unavailable = 0;
                        }

                        let Some((x, _)) = cursor_position() else {
                            unavailable_ticks += 1;
                            beat_unavailable += 1;
                            if unavailable_ticks == 1 {
                                unavailable_since = Some(Instant::now());
                            }
                            if unavailable_ticks == OUTAGE_LOG_AFTER {
                                outage_logged = true;
                                diag_native(&h, "edge-cursor-unavailable", "");
                            }
                            continue;
                        };
                        if outage_logged {
                            let ms = unavailable_since.map(|t| t.elapsed().as_millis()).unwrap_or(0);
                            diag_native(&h, "edge-cursor-recovered", &format!("\"ms\":{ms}"));
                        }
                        unavailable_ticks = 0;
                        unavailable_since = None;
                        outage_logged = false;

                        // Right edge of the main display, in the cursor's own frame.
                        let right = main_display_right_edge();

                        if x >= right - 2.0 {
                            // At the edge → count toward reveal.
                            away_since = None;
                            away_fired = false;
                            let since = *edge_since.get_or_insert_with(Instant::now);
                            if since.elapsed() >= REVEAL_DWELL && !edge_fired {
                                edge_fired = true;
                                beat_reveals += 1;
                                reveals_since_log += 1;
                                // Stamp the reveal with whether Morning is OPEN (Buddy's own
                                // open/close paths maintain MORNING_OPEN). The webview ignores
                                // the edge while it believes Morning is up, and that belief is
                                // only cleared by a broadcast it can miss — this lets it heal a
                                // stale flag from the source of truth.
                                let morning_open = MORNING_OPEN.load(Ordering::SeqCst);
                                let _ = h.emit(
                                    "buddy://reveal",
                                    serde_json::json!({ "morningOpen": morning_open }),
                                );
                                // Passive reveal must not interrupt typing in another app.
                                // An explicit click/tray/shortcut owns keyboard activation.
                                let focus_sent = false;
                                if last_reveal_log.map_or(true, |t| t.elapsed() >= REVEAL_LOG_EVERY) {
                                    last_reveal_log = Some(Instant::now());
                                    diag_native(
                                        &h,
                                        "edge-reveal",
                                        &format!("\"morningOpen\":{morning_open},\"focus_sent\":{focus_sent},\"n\":{reveals_since_log}"),
                                    );
                                    reveals_since_log = 0;
                                }
                            }
                        } else if x < right - DRAWER_W {
                            // Off the drawer entirely → count toward hide.
                            edge_since = None;
                            edge_fired = false;
                            let since = *away_since.get_or_insert_with(Instant::now);
                            if since.elapsed() >= HIDE_GRACE && !away_fired {
                                away_fired = true;
                                beat_hides += 1;
                                let _ = h.emit("buddy://hide", ());
                            }
                        } else {
                            // Over the open drawer → neutral; reset both dwells.
                            edge_since = None;
                            away_since = None;
                            edge_fired = false;
                            away_fired = false;
                        }
                    }
                });
            }

            Ok(())
        })
        .on_window_event(|window, event| {
            match event {
                tauri::WindowEvent::Resized(sz) => eprintln!("[buddy-win] Resized {}x{}", sz.width, sz.height),
                tauri::WindowEvent::Moved(p) => eprintln!("[buddy-win] Moved {},{}", p.x, p.y),
                tauri::WindowEvent::Focused(f) => eprintln!("[buddy-win] Focused {}", f),
                // Closing (e.g. Cmd+W) just hides — Buddy lives in the menu bar.
                tauri::WindowEvent::CloseRequested { api, .. } => {
                    api.prevent_close();
                    let _ = window.hide();
                    if window.label() == "morning" {
                        // (the hide above already ran — the flag follows the window)
                        MORNING_OPEN.store(false, std::sync::atomic::Ordering::SeqCst);
                        let _ = window.app_handle().emit("buddy://morning-closed", ());
                    }
                }
                _ => {}
            }
        })
        .build(tauri::generate_context!())
        .expect("error while building Buddy")
        .run(|app_handle, event| {
            if let tauri::RunEvent::Resumed = event {
                let _ = app_handle.emit("buddy://system-resumed", ());
            }
        });
}
