import SwiftUI
import UIKit

// MARK: - TodayView
// The iPhone's main screen — a faithful port of the Mac's right-edge drawer:
// two floating rounded cards (header + list) on a neutral backdrop, set in Geist.
//   Card 1: chrome glyphs + "Buddy" · divider · big date block (numeral · weekday/month · weather)
//   Card 2: Donezo rows (top) · active task rows · Add row
// All colour comes from EscalationTheme so lvl0/lvl1/lvl2 re-theme together (RULE 1).
struct TodayView: View {

    @State private var store: BuddyStore

    // Sync (P2/P3): created once on appear; drives pull-on-foreground + debounced push.
    @State private var sync: SyncEngine?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var updates = AppUpdateChecker()   // "Update ready" when TestFlight has a newer build

    // Sheets
    @State private var showHistory  = false
    @State private var showSettings = false
    @State private var explainedTaskLimit: Int?

    // Swipe: which row's actions are currently open (only one at a time)
    @State private var openRowID: String? = nil

    // Inline editing
    @State private var editingId: String? = nil
    @State private var editText: String   = ""

    // Keyboard reveal (R2-3): the layout ignores the keyboard (a shrinking geo.size
    // made the fit font flash), so instead the whole column LIFTS just enough to keep
    // the edited row visible above the keyboard, then settles back on commit.
    @State private var keyboardTop: CGFloat = .infinity   // keyboard frame top, screen coords
    @State private var editorBottom: CGFloat = 0          // edited row's bottom, within the rows (scrolling doesn't change it)
    @State private var keyboardLift: CGFloat = 0          // current upward offset of the column
    @State private var places = Places()                  // what the lift is worked out from
    // Sizes, and one place outside the lift. Never the card's own place on screen: read while the lift
    // moves it, that gave the lift a new value, which moved it again, without end (2026-12-28).
    private final class Places {                          // a class: scrolling updates it without a redraw
        var columnBottom: CGFloat = 0                     // the column's bottom without the lift, screen coords
        var barHeight: CGFloat = 0
        var cardHeight: CGFloat = 0                       // the list card
        var rowsTop: CGFloat = 0                          // the first row's top, within the card (moves with scrolling)
        var cursorAtEnd = true                            // typing at the end of the text, not in the middle
    }
    private var cardBottom: CGFloat { places.columnBottom - places.barHeight - Self.gap }   // without the lift, screen coords
    private static let gap: CGFloat = 8                   // between the cards
    private static let cardSpace = "today-card", rowsSpace = "today-rows"

    // Adaptive row fitting (see RowFit) — recomputed when the list or its size changes.
    @State private var fit = RowFit.Result(font: 24, vpad: 16, scroll: false)

    // Celebration overlay. Bumped on each completion; the always-mounted CelebrationView keys its
    // fresh instance off this tick. A conditionally-INSERTED TimelineView(.animation) never started
    // its clock when a flag flipped outside .task, so real (async) completions produced no burst.
    @State private var celebrationTick = 0
    @State private var celebrationAnchor: CGPoint? = nil   // quiet-pop origin (completed row's ✓)
    @State private var rowFrames: [String: CGRect] = [:]   // active-row frames, global coords

    // Live weather ornament
    @State private var weather = WeatherService()

    // Morning planner (shown on a fresh/rolled day until Buddy!/Skip)
    @State private var showMorning = false

    // DEBUG override to force an escalation level in previews
    @State private var debugActiveOverride: Int? = nil
    // Screenshot harness: force the morning surface even when morningDone (so captures
    // are deterministic) and pre-fire the celebration overlay.
    private let forceMorning: Bool
    private let forceCelebration: Bool
    private let initialEditingId: String?

    init(store: BuddyStore = BuddyStore(),
         debugActiveOverride: Int? = nil,
         initialSheet: InitialSheetKind = .none,
         forceMorning: Bool = false,
         forceCelebration: Bool = false,
         initialEditingId: String? = nil) {
        _store = State(initialValue: store)
        _debugActiveOverride = State(initialValue: debugActiveOverride)
        _showHistory  = State(initialValue: initialSheet == .history)
        _showSettings = State(initialValue: initialSheet == .settings)
        _editingId = State(initialValue: initialEditingId)
        _editText = State(initialValue: store.today.items.first(where: { $0.id == initialEditingId })?.text ?? "")
        if initialEditingId != nil { store.isEditing = true }
        self.forceMorning = forceMorning
        self.forceCelebration = forceCelebration
        self.initialEditingId = initialEditingId
    }

    // MARK: Derived

    private var activeCount: Int { debugActiveOverride ?? store.activeCount }
    // Escalation follows COMMITTED actives (empties excluded) so a blank row never
    // trips the red alarm. debugActiveOverride still forces a level for screenshots.
    private var escalationCount: Int { debugActiveOverride ?? store.escalationCount }
    private var theme: EscalationTheme { EscalationTheme.from(activeCount: escalationCount, limit: store.taskLimit) }

    // MARK: Body

    var body: some View {
        ZStack {
            theme.screenBackground
                .ignoresSafeArea()
                .animation((showHistory || showSettings) ? nil : .easeInOut(duration: 0.2), value: activeCount)   // background tint only

            VStack(spacing: Self.gap) {   // gap-2 between the cards
                updateCard                // "Buddy x.y.z is ready" → TestFlight (mirror of the Mac banner)
                syncNoticeCard            // "N tasks moved to Future on sync" (synced, dismissible)
                headerCard                // date only
                // Settings/History slide up over the LIST card; the header + bottom bar stay put.
                ZStack {
                    listCard
                    // Sheets are CLIPPED to the card bounds (Mac parity: the sheet slides
                    // WITHIN card 2). Unclipped, the descending white sheet painted over
                    // the grey gap above the bottom bar for a few frames — the "flash"
                    // field report (R2-6). No shadow on sheets: they live inside the card.
                    ZStack {
                        if showHistory {
                            HistoryView(store: store, onClose: { withAnimation(BuddyAnim.sheetClose) { showHistory = false } })
                                .buddyCard(fill: theme.cardBackground, shadow: false)
                                .transition(sheetTransition)
                        }
                        if showSettings {
                            SettingsView(store: store, sync: sync, onClose: { withAnimation(BuddyAnim.sheetClose) { showSettings = false } },
                                         onExplainLimit: { explainedTaskLimit = $0 })
                                .buddyCard(fill: theme.cardBackground, shadow: false)
                                .transition(sheetTransition)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)   // fills the gap between header + bottom bar
                // No blanket .animation here — the per-action withAnimation curves drive the
                // slide (open .easeOut 0.42, close .easeIn 0.32) so direction stays distinct.
                // Keep the bottom bar mounted while editing. Removing it changes the list height
                // at the same moment the keyboard tries to appear, which can make SwiftUI drop and
                // reacquire focus on real devices (visible cursor flicker, keyboard not lifting).
                bottomBar                 // chrome icons + "Buddy" — bleeds off the bottom edge
                    .opacity(editingId == nil ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: editingId == nil)   // its own small fade, nothing else rides along
                    .allowsHitTesting(editingId == nil)
                    .background(GeometryReader { g in
                        Color.clear
                            .onAppear { places.barHeight = g.size.height }
                            .onChange(of: g.size.height) { _, v in places.barHeight = v; updateKeyboardLift() }
                    })
            }
            .allowsHitTesting(explainedTaskLimit == nil)
            .accessibilityHidden(explainedTaskLimit != nil)
            .padding(.horizontal, 8)     // even side gutter
            .padding(.top, 8)            // small gutter below the status-bar safe area (no more)
            .offset(y: -keyboardLift)    // lift the column so the edited row clears the keyboard
            .background(GeometryReader { g in   // an offset doesn't change the frame: this is the place without the lift
                Color.clear
                    .onAppear { places.columnBottom = g.frame(in: .global).maxY }
                    .onChange(of: g.frame(in: .global).maxY) { _, v in places.columnBottom = v; updateKeyboardLift() }
            })
            // The bottom bar runs off the bottom edge, and the keyboard must NOT shrink the layout: a
            // rising keyboard changed geo.size, retriggered recomputeFit mid-add and made the whole
            // list's font flash. ONE modifier for both: as two (.container, then .keyboard) the column
            // still lost the home bar's 34pt while the keyboard was up, and every row moved up.
            .ignoresSafeArea(.all, edges: .bottom)
            // NO whole-column animation on activeCount: it crossfaded EVERY descendant
            // (header text went blank, rows flickered) exactly while the add row was
            // inserting + the keyboard was rising — the "shaky add" (field report
            // 2026-07-10, frame a0590). Escalation colors SNAP, like the Mac.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                    keyboardTop = frame.minY
                    updateKeyboardLift()
                }
            }
            .onChange(of: editorBottom) { _, _ in updateKeyboardLift() }
            .onChange(of: editingId) { _, _ in updateKeyboardLift() }

            // ALWAYS mounted (never behind an `if`) — trigger-driven so a real completion's async
            // toggle reliably fires the burst. See CelebrationView for why.
            CelebrationView(trigger: celebrationTick, intensity: store.settings.celebrate, anchor: celebrationAnchor)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .overlay {
            if let limit = explainedTaskLimit {
                TaskLimitExplanation(activeCount: store.activeCount, limit: limit, theme: theme) {
                    explainedTaskLimit = nil
                }
            }
        }
        .fullScreenCover(isPresented: $showMorning) {
            MorningView(store: store, onDone: { showMorning = false })
        }
        .task {
            // iOS MORNING VIEW DISABLED (2026-07-08, user decision): the morning is a
            // Mac ritual for now — on the phone its text fields fought the 1.5s sync
            // adopt (tap → cursor jitter → focus lost). The phone just shows the list;
            // morningDone stays untouched so the MAC's morning still appears (it would
            // OR-merge across sync). Re-enable by restoring the gate below.
            // showMorning = forceMorning || store.needsMorning
            showMorning = forceMorning
            if forceCelebration { celebrationTick += 1 }
            #if DEBUG
            // Exercise the REAL completion path (anchor from the row frame, withAnimation) so a
            // screenshot captures what a genuine celebration looks like — not the forced shortcut.
            if ScreenshotHarness.activeFixture == "celebration-real", let first = store.activeTasks.first {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { handleComplete(task: first) }
            }
            #endif
            #if DEBUG
            if ScreenshotHarness.activeFixture == nil { weather.refresh() }   // no network under a fixture (deterministic shots)
            #else
            weather.refresh()
            #endif
            // Bring up the sync engine (inert until the user pairs) and pull once on launch.
            if sync == nil { sync = SyncEngine(store: store) }
            #if DEBUG
            if ScreenshotHarness.activeFixture == "peer-unlinked" { sync?.peerUnlinked = true }
            #endif
            sync?.syncOnForeground()
            #if DEBUG
            if ScreenshotHarness.activeFixture == nil { await updates.check() }   // no network under a fixture
            #else
            await updates.check()
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Roll the day over BEFORE syncing — a phone suspended overnight must not
                // push a yesterday-dated blob and drag the other device back a day.
                // Heal a wedged edit guard FIRST. store.isEditing is set by this view and cleared
                // in exactly one place (commitEdit). If an editor is ever torn down without that
                // running — a sheet presented over it, a scene teardown — it stays true for the
                // session and silently disables sync-adopt, rollover AND the sweep below, which
                // brings this very bug back. editingId is the view's own source of truth for
                // whether a field is actually up, so it is what can say so. (The Mac has the same
                // hazard and heals it via editingActive(); this is the iOS equivalent.)
                if editingId == nil && store.isEditing { store.isEditing = false }
                if !showHistory && store.isEditingFuture { store.isEditingFuture = false }   // same heal for a Future edit
                store.performRolloverIfNeeded()
                store.sweepStrandedBlanks()                     // an untitled row left by an interrupted add must not hold a cap slot
                sync?.syncOnForeground()                        // pull + go live on foreground
                #if DEBUG
                if ScreenshotHarness.activeFixture == nil { Task { await updates.check() } }
                #else
                Task { await updates.check() }                  // a new TestFlight build shows on the next open
                #endif
            }
            else {
                // TRUE backgrounding (not a transient .inactive from Control Center, the
                // app switcher, Face ID, or a permission alert) flushes an in-flight edit,
                // so a just-added, untitled row can't persist and later trip the red alarm
                // on a phantom count (2026-07-28). Gating to .background is load-bearing:
                // committing on .inactive would discard the blank row and kick the user
                // out of editing on a passing interruption (skeptic). .inactive still
                // pauses sync exactly as before.
                if phase == .background, let editing = editingId { commitEdit(id: editing) }
                sync?.pauseSync()                               // stop polling in the background
                BackgroundSync.schedule()                       // ask iOS for a refresh slot while closed
            }
        }
    }

    // Sheet in/out: a vertical slide over the list card (the card stays put).
    // Open animates BuddyAnim.sheetOpen (fast → slow at the top), close .sheetClose.
    private var sheetTransition: AnyTransition {
        .move(edge: .bottom)
    }

    // Keyboard avoidance: from where the row is WITHOUT the lift (see Places), so the lift can't feed on
    // itself, and as if the list isn't scrolled: scrolled, the row is only higher. Never more than the
    // card needs: what is below the card's edge has to be scrolled to (see listCard).
    private func updateKeyboardLift() {
        let target: CGFloat
        if editingId == nil || keyboardTop == .infinity {
            target = 0
        } else if editorBottom == 0 {
            return                                        // the editor isn't on screen yet
        } else {
            let below = max(0, places.cardHeight - editorBottom)   // what is under the row, in the card
            target = max(0, cardBottom - below + 12 - keyboardTop)
        }
        guard abs(target - keyboardLift) > 0.5 else { return }
        withAnimation(.easeOut(duration: 0.25)) { keyboardLift = target }
    }

    // MARK: - Card 1 — date block (numeral · weekday/month · weather)

    // Baseline-aligned like the Mac (text-box-trim + items-end): the 62pt numeral's
    // baseline sits on the month line's baseline; the weather icon's bottom rests on it too.
    // VERTICAL geometry is derived from real font metrics — the Mac trims the numeral's
    // box to cap-height/baseline, so its card = capHeight + 32pt above and below. SwiftUI
    // keeps the full line box, so we reproduce the same visual: bottom padding places the
    // BASELINE exactly 32pt above the card bottom; height = capHeight + 64 places the cap
    // exactly 32pt below the card top. (A fixed 114pt + line-box padding sat the whole
    // group visibly too high — field report R2-2.)
    private var numeralFont: UIFont {
        UIFont(name: "Geist-Medium", size: 62) ?? .systemFont(ofSize: 62, weight: .medium)
    }
    // "Update ready" — mirror of the Mac's #updateBanner (dist/index.html): 34pt round icon in the
    // CTA colours with the download glyph, 15pt semibold title + 14pt dim line, an Update pill,
    // 24pt card. Same tokens (ink / ink-dim / sel-bg / sel-ink) so it follows lvl0/1/2. iOS can't
    // install itself, so the button says "Update" (Apple's own word in TestFlight and the App Store) and opens Buddy in TestFlight.
    @ViewBuilder private var updateCard: some View {
        if let m = updates.available {
            HStack(alignment: .center, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.selInk)
                        .frame(width: 34, height: 34)
                        .background(theme.selBg, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(AppUpdate.title(for: m, installedVersion: AppUpdate.installedVersion))
                            .font(.geist(15, .semibold)).tracking(-0.3)
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text("A new version is available")
                            .font(.geist(14, .regular)).tracking(-0.26)
                            .foregroundStyle(theme.inkDim)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    BuddyDiag.log("update-install", ["build": m.build])
                    openURL(AppUpdate.testFlightURL)
                } label: {
                    Text("Update")
                        .font(.geist(14, .medium)).tracking(-0.28)
                        .foregroundStyle(theme.selInk)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(theme.selBg, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("update-install")
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .buddyCard(fill: theme.cardBackground, shadow: theme.level != .lvl2)
            .accessibilityIdentifier("update-banner")
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // "N tasks moved to Future on sync" — a synced, dismissible banner (Mac parity). Almost
    // always shows at lvl2 (6 active → red), so every colour rides the escalation theme.
    @ViewBuilder private var syncNoticeCard: some View {
        if let n = SyncNotice.sanitized(store.syncNotice), !n.dismissed {
            HStack(alignment: .center, spacing: 10) {
                Text(syncNoticeText(n))
                    .font(.geist(14, .regular)).tracking(-0.26)
                    .foregroundStyle(theme.escalationText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    withAnimation(BuddyAnim.sheetOpen) { showSettings = false; showHistory = true }
                } label: {
                    Text("Future")
                        .font(.geist(14, .medium)).tracking(-0.28)
                        .foregroundStyle(theme.selInk)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(theme.selBg, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sync-notice-future")
                Button {
                    store.dismissSyncNotice()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.escalationText)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sync-notice-dismiss")
            }
            .padding(.leading, 24).padding(.trailing, 14).padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .buddyCard(fill: theme.cardBackground, shadow: theme.level != .lvl2)
            .accessibilityIdentifier("sync-notice")
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
    // Mirrors the Mac's copy exactly (grammar adapts on the counts).
    private func syncNoticeText(_ n: SyncNotice) -> String {
        let combinedWord = n.combined == 1 ? "task" : "tasks"
        let movedPart = n.moved == 1 ? "1 overflow task has" : "\(n.moved) overflow tasks have"
        return "Sync combined \(n.combined) \(combinedWord). \(movedPart) been moved to the Future tab."
    }

    private var headerCard: some View {
        HStack(alignment: .lastTextBaseline) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text(dayNumber)
                    .font(.geist(62, .medium)).tracking(-1.24)
                    .foregroundStyle(theme.escalationText)
                    .lineLimit(1)
                    .fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    Text(weekday)
                        .font(.geist(24, .medium)).tracking(-0.48)
                        .foregroundStyle(theme.escalationText)
                        .lineLimit(1)
                    Text(month)
                        .font(.geist(18, .regular)).tracking(-0.36)
                        .foregroundStyle(theme.chromeMuted)
                        .lineLimit(1)
                }
                .fixedSize()
            }
            Spacer()
            WeatherIcon(key: weather.iconKey, size: 50)
                .foregroundStyle(theme.escalationText)
                .frame(width: 50, height: 50)
                .alignmentGuide(.lastTextBaseline) { d in d[.bottom] }   // icon bottom on the text baseline
        }
        .padding(.leading, 32)
        .padding(.trailing, 26)
        .padding(.bottom, 32 - abs(numeralFont.descender))          // baseline = 32pt above the card bottom
        .frame(height: ceil(numeralFont.capHeight) + 64, alignment: .bottom)   // cap = 32pt below the card top
        .frame(maxWidth: .infinity)
        .buddyCard(fill: theme.cardBackground, shadow: theme.level != .lvl2)
    }

    // MARK: - Bottom bar (Figma 41:306) — pin/calendar/gear + "Buddy".
    // Top corners rounded only; runs off the bottom edge (bleeds past the home indicator).
    private var bottomBar: some View {
        HStack(alignment: .center) {
            HStack(spacing: 30) {    // Figma gap-35 between the 20px icons
                // (Figma shows a pin here too, but it has no iPhone function — omitted for now.)
                bottomChrome("calendar", selected: showHistory) {
                    if showHistory { withAnimation(BuddyAnim.sheetClose) { showHistory = false } }
                    else { withAnimation(BuddyAnim.sheetOpen) { showHistory = true; showSettings = false } }
                }
                bottomChrome("settings", selected: showSettings) {
                    if showSettings { withAnimation(BuddyAnim.sheetClose) { showSettings = false } }
                    else { withAnimation(BuddyAnim.sheetOpen) { showSettings = true; showHistory = false } }
                }
            }
            Spacer()
            Button {
                withAnimation(BuddyAnim.sheetClose) {
                    showHistory = false
                    showSettings = false
                }
            } label: {
                Text("Buddy")
                    .font(.geist(18, .regular)).tracking(-0.36)
                    .foregroundStyle(theme.chromeMuted)
                    .frame(minWidth: 80, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 32)
        .padding(.top, 26)
        .padding(.bottom, 36)        // extends past the home-indicator area → bleed (−8pt shorter)
        .frame(maxWidth: .infinity)
        .background(
            theme.cardBackground,
            in: UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0,
                                       bottomTrailingRadius: 0, topTrailingRadius: 24, style: .continuous)
        )
        .shadow(color: theme.level != .lvl2 ? .black.opacity(0.06) : .clear, radius: 8, y: -2)
    }

    private func bottomChrome(_ icon: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LucideIcon(icon, size: 20)
                .foregroundStyle(selected ? theme.selInk : theme.chromeInk)
                .frame(width: 34, height: 34, alignment: .center)
                .background(selected ? theme.selBg : .clear, in: Circle())   // filled circle when active
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chrome-\(icon)")   // UI tests drive the chrome by id
    }

    // MARK: - Card 2 — task list

    // One typed row for the Today list: a task, or the Boss Mode sweep row.
    private enum ListRow: Identifiable {
        case task(BuddyTask)
        case boss
        var id: String { switch self { case .task(let t): return t.id; case .boss: return "boss-row" } }
        var grows: Bool { if case .task(let t) = self { return !t.isDone } else { return false } }   // active rows share the height
    }
    private var listRows: [ListRow] {
        var rows = store.listDoneTasks.map { ListRow.task($0) }   // visible done (cleared hidden), first
        if store.bossReady { rows.append(.boss) }
        rows += store.activeTasks.map { ListRow.task($0) }        // then active
        return rows
    }

    // Boss Mode (Mac parity): at 5+ done, offer to sweep the finished rows off the list. They stay
    // in the Done tab; `store.bossMove()` sets clearedAt + v-bump, which syncs to the other device.
    private var bossRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(store.listDoneTasks.count) done today.")
                    .font(.geist(15, .medium)).tracking(-0.30)
                    .foregroundStyle(theme.escalationText)
                Text("Move to done, and make room for more?")
                    .font(.geist(14, .regular)).tracking(-0.20)
                    .foregroundStyle(theme.inkDim)
                    .fixedSize(horizontal: false, vertical: true)   // wrap, don't truncate (Mac shows it in full)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            Button { withAnimation(.easeOut(duration: 0.25)) { store.bossMove() } } label: {
                Text("move")
                    .font(.geist(14, .semibold)).tracking(-0.20)
                    .foregroundStyle(theme.escalationText)
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(theme.escalationText.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("boss-move")
        }
        .padding(.horizontal, 32).padding(.vertical, 12)   // match the task rows' 32pt gutter (was 20 → too far left)
        .frame(maxWidth: .infinity)
    }

    private var listCard: some View {
        GeometryReader { geo in
            // Visible done rows (cleared/swept ones are hidden — they stay in the Done tab), then
            // the Boss Mode row (at 5+ done), then active rows. Modeled as one typed list so the
            // between-row dividers stay a simple `i > 0` check.
            let rows = listRows
            // How much of the card the keyboard covers (and the lift's 12pt of air): that much room
            // under the last row, so every task can be scrolled clear of it, read and tapped while
            // another one is being typed in.
            let covered: CGFloat = editingId == nil || !keyboardTop.isFinite ? 0
                : max(0, cardBottom + 12 - keyboardLift - keyboardTop)
            // The rows share the card's height (RowColumn). Only when they need more than that is
            // there anything to scroll. One view tree for both: switching mid-edit drops the focus.
            ScrollViewReader { list in
                ScrollView {
                    VStack(spacing: 0) {
                        RowColumn(height: geo.size.height) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                                if i > 0 { rowDivider }
                                Group {
                                    switch row {
                                    case .task(let task):
                                        if task.isDone { doneRowView(task: task) } else { activeRowView(task: task) }
                                    case .boss:
                                        bossRow
                                    }
                                }
                                .id("row-\(row.id)")   // for scrollTo: the row without its divider
                                .transition(.opacity)
                                .growsInColumn(row.grows)
                            }
                            if !store.atHardCap {
                                if !rows.isEmpty { rowDivider }
                                addRow.growsInColumn()
                            }
                        }
                        .coordinateSpace(name: Self.rowsSpace)
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { places.rowsTop = g.frame(in: .named(Self.cardSpace)).minY }
                                .onChange(of: g.frame(in: .named(Self.cardSpace)).minY) { _, v in places.rowsTop = v }
                        })
                        Color.clear.frame(height: covered)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.never)
                .coordinateSpace(name: Self.cardSpace)
                // Typing can make the rows taller than the card: keep the end of the text in view.
                .onChange(of: editorBottom) { _, bottom in
                    guard let editingId, places.cursorAtEnd, places.rowsTop + bottom > geo.size.height + 0.5 else { return }
                    list.scrollTo("row-\(editingId)", anchor: .bottom)
                }
            }
            // No blanket .animation(value: items): it re-animated EVERY subtree change
            // (row heights, text reflow, colors) on every mutation — including sync
            // adopts and the add path, where it stacked on the keyboard + lift and
            // read as shaking. Motion comes ONLY from the mutation sites' explicit
            // withAnimation, so each interaction has exactly one driver.
            .onAppear { places.cardHeight = geo.size.height; recomputeFit(geo.size) }
            .onChange(of: store.today.items) { _, _ in recomputeFit(geo.size) }
            .onChange(of: geo.size) { _, size in
                places.cardHeight = size.height
                recomputeFit(size)
                updateKeyboardLift()     // a card above the list came or went
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .buddyCard(fill: theme.cardBackground, shadow: theme.level != .lvl2)
    }

    private func recomputeFit(_ size: CGSize) {
        let active = store.activeTasks.map(\.text)
        let done = store.listDoneTasks.map(\.text)   // cleared (swept) rows aren't shown → don't size for them
        let next = RowFit.compute(active: active, done: done,
                                  height: size.height, width: size.width,
                                  includesAdd: !store.atHardCap, boss: store.bossReady)
        guard next != fit else { return }   // no-op when nothing changed — no redundant re-render
        // Apply fit WITHOUT animation: the uniform font/vpad must snap, never ping-pong.
        // (Row insert/remove keeps its own transition; only the fit values are exempt.)
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { fit = next }
    }

    private var rowDivider: some View {
        Rectangle().fill(theme.line).frame(height: 1)
    }

    // MARK: - Active row — tap the text to edit (Mac idiom); swipe for Complete / Sleep / Delete.
    @ViewBuilder
    private func activeRowView(task: BuddyTask) -> some View {
        if editingId == task.id {
            // Ghost-sizing swap: an INVISIBLE Text with the display row's exact
            // modifiers does the layout, and the UITextView is overlaid onto its
            // bounds — the swap cannot move the text by construction (R2-1: a
            // UITextView's own line box is ~2pt taller than SwiftUI Text, which
            // made the row jump on every metric-matching attempt). Those 2pt are
            // below the letters, so the tops line up.
            Text(editText.isEmpty ? " " : editText)
                .font(.geist(fit.font, .medium)).tracking(-0.48).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)   // the editor gets the row's width, so it wraps like the text did
                .opacity(0)
                .overlay(alignment: .topLeading) {
                    InlineTaskEditor(
                        text: editorText(for: task.id),
                        fontSize: fit.font,
                        textColor: UIColor(theme.escalationText),
                        accessibilityIdentifier: "task-editor-\(task.id)",
                        wrapsToProposedWidth: true,
                        cursorAtEnd: { places.cursorAtEnd = $0 },
                        onCommit: { commitEdit(id: task.id) }
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 32).padding(.vertical, fit.vpad)
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { editorBottom = g.frame(in: .named(Self.rowsSpace)).maxY }
                        .onChange(of: g.frame(in: .named(Self.rowsSpace)).maxY) { _, v in editorBottom = v }
                })
        } else {
            SwipeableRow(
                rowID: task.id,
                openRowID: $openRowID,
                theme: theme,
                onComplete: { handleComplete(task: task) },
                onSleep:    { withAnimation { store.deferToTomorrow(id: task.id) } },
                onDelete:   { withAnimation { store.deleteTask(id: task.id) } },
                onTap:      { startEdit(task: task) }
            ) {
                Text(task.text.isEmpty ? "Untitled" : task.text)
                    .font(.geist(fit.font, .medium)).tracking(-0.48).lineSpacing(2)
                    .foregroundStyle(task.text.isEmpty ? theme.inkDim : theme.escalationText)
                    .fixedSize(horizontal: false, vertical: true)   // every line, always (never cut off)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, 32).padding(.vertical, fit.vpad)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Track the row's frame so the quiet pop can rise from where the ✓ was.
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { rowFrames[task.id] = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { _, v in rowFrames[task.id] = v }
            })
        }
    }

    // MARK: - Done (Donezo) row — ink / inkDim, so it follows THE PATTERN (red at lvl1 too).
    @ViewBuilder
    private func doneRowView(task: BuddyTask) -> some View {
        // Compact done row with a STABLE revert icon on the right (no swipe). Its right edge
        // sits at the row's 32pt trailing gutter — same as the weather icon's right edge.
        let doneFont = RowFit.doneFont(for: fit.font)
        let doneTracking = -0.02 * doneFont
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(DoneWords.word(for: task.id))
                .font(.geist(doneFont, .semibold))
                .tracking(doneTracking)
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: true, vertical: false)
            Text(task.text)
                .font(.geist(doneFont, .regular))
                .tracking(doneTracking)
                .strikethrough(true, color: theme.inkDim)
                .foregroundStyle(theme.inkDim)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button { withAnimation(.easeOut(duration: 0.3)) { store.restoreTask(id: task.id) } } label: {
                LucideIcon("undo", size: 18)
                    .foregroundStyle(theme.inkDim)
                    .frame(width: 22, height: 22, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, RowFit.donePad(for: fit.vpad))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Add row
    private var addRow: some View {
        HStack(spacing: 18) {
            Text("Add")
            Text("+")
        }
        .font(.geist(fit.font, .medium))
        .tracking(-0.48)
        .foregroundStyle(theme.addInk)
        .padding(.horizontal, 32)
        .padding(.top, fit.vpad)
        .padding(.bottom, fit.vpad + RowFit.addBottomExtra)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)   // grows like the active rows
        .contentShape(Rectangle())
        .onTapGesture { addTask() }
    }

    // MARK: - Interactions

    private func handleComplete(task: BuddyTask) {
        // Anchor BEFORE the mutation — the row re-sorts into the Donezo group.
        if let f = rowFrames[task.id] {
            celebrationAnchor = CGPoint(x: f.maxX - 40, y: f.midY)   // the swipe-✓ area
        } else {
            celebrationAnchor = nil
        }
        let didComplete = withAnimation(.easeOut(duration: 0.3)) { store.complete(task) }
        // celebrate == 0 is the QUIET POP, not silence — never gate it off here.
        // Present the overlay OUTSIDE the completion's animation transaction: coalescing the
        // insert into the list's re-layout animation swallowed the burst entirely (it never
        // rendered on a real completion — only the forced fixture, which sets it plainly, did).
        if didComplete {
            celebrationTick += 1
        }
    }

    /// What the open editor writes. An editor that goes away reports its text once more, and that must
    /// never land in the task that is opened next.
    private func editorText(for id: String) -> Binding<String> {
        Binding(get: { editText }, set: { if editingId == id { editText = $0 } })
    }

    /// Going from one task straight to the next keeps what was typed (Mac parity, flow F04).
    private func commitOpenEdit(sweep: Bool = true) {
        if let current = editingId { commitEdit(id: current, sweep: sweep) }
    }

    private func addTask() {
        commitOpenEdit()
        // Calm add: the list re-lays-out INSTANTLY (rows snap to their new share,
        // like the Mac render), and only the new row fades in via its .transition.
        // The keyboard + scoped lift are then the only things in motion.
        var tx = Transaction(animation: .easeOut(duration: 0.16))
        tx.disablesAnimations = false
        let newId = withTransaction(tx) { store.addTask() }
        if let newId {
            editText = ""
            editingId = newId
            store.isEditing = true          // sync adopt() defers while a row edit is in flight
        }
    }

    private func startEdit(task: BuddyTask) {
        commitOpenEdit(sweep: false)    // the tapped row may be an untitled one: it must still be there
        editText = task.text            // keep the existing text (don't blank the row)
        editingId = task.id
        store.isEditing = true          // sync adopt() defers while a row edit is in flight
    }

    private func commitEdit(id: String, sweep: Bool = true) {
        guard editingId == id else { return }
        let text = editText
        editingId = nil
        editorBottom = 0
        places.cursorAtEnd = true
        store.isEditing = false         // edit committed — the next sync pass may adopt again
        store.commitEdit(id: id, text: text)
        if sweep { store.sweepStrandedBlanks() }   // and clear any earlier untitled row still holding a slot
    }

    // MARK: - Date + weather helpers

    private var weekday: String   { Self.df("EEEE") }
    private var month: String     { Self.df("MMMM") }
    private var dayNumber: String { Self.df("d") }

    private static func df(_ fmt: String) -> String {
        let f = DateFormatter(); f.dateFormat = fmt; return f.string(from: Date())
    }

}

// Kept in this file so the app target sees it even in release (harness uses a DEBUG-gated variant).
enum InitialSheetKind { case none, history, settings }

// MARK: - UIKit-backed inline editor
// SwiftUI FocusState was unstable here on device: the row could flicker between focused
// and unfocused while the keyboard was trying to rise. This tiny UIKit bridge gives the
// task editor one native first-responder owner, so the keyboard has a stable anchor.
struct InlineTaskEditor: UIViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let textColor: UIColor
    let accessibilityIdentifier: String
    var wrapsToProposedWidth = false   // opt-in (Future rows): wrap at the offered width instead of one long line
    var cursorAtEnd: (Bool) -> Void = { _ in }   // on every change, before `text` is set
    let onCommit: () -> Void

    // Without this a non-scrolling UITextView reports its one-line natural width, so long
    // text overflows the row. Opt-in so Today's tuned editor metrics stay untouched.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard wrapsToProposedWidth, let w = proposal.width, w.isFinite, w > 0 else { return nil }
        let fit = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(fit.height))   // own height → the row grows with the text
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        context.coordinator.textView = view
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .done
        view.autocorrectionType = .default
        view.autocapitalizationType = .sentences
        view.accessibilityIdentifier = accessibilityIdentifier

        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.accessibilityIdentifier = accessibilityIdentifier
        // Match the Text row's metrics EXACTLY (font + kern −0.48 + lineSpacing 2),
        // so the editor swap is pixel-stable (R2-1). A UITextView also puts the font's own
        // leading (2.4pt at 24pt) under each line, which Text doesn't: it counts toward the 2.
        let font = UIFont(name: "Geist-Medium", size: fontSize) ?? .systemFont(ofSize: fontSize, weight: .medium)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = max(0, 2 - font.leading)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: textColor, .kern: -0.48, .paragraphStyle: para,
        ]
        view.font = font
        view.textColor = textColor
        view.typingAttributes = attrs
        if !view.isFirstResponder && view.text != text {
            view.attributedText = NSAttributedString(string: text, attributes: attrs)
        }
        if !view.isFirstResponder {
            DispatchQueue.main.async {
                view.becomeFirstResponder()
                view.selectedRange = NSRange(location: view.text.utf16.count, length: 0)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: InlineTaskEditor
        weak var textView: UITextView?
        private var hasCommitted = false

        init(parent: InlineTaskEditor) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.cursorAtEnd(textView.selectedRange.upperBound >= textView.text.utf16.count)
            parent.text = textView.text
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            commitCurrentText(textView)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            if replacement == "\n" {
                commitCurrentText(textView)
                textView.resignFirstResponder()
                return false
            }
            return true
        }

        private func commitCurrentText(_ textView: UITextView) {
            guard !hasCommitted else { return }
            hasCommitted = true
            parent.text = textView.text
            parent.onCommit()
        }
    }
}

// MARK: - Previews (DEBUG only — they reference the #if DEBUG-gated MockData, so they
// must be gated too or the Release build can't find MockData).
#if DEBUG
#Preview("lvl0")  { TodayView(store: seeded(MockData.normalTasks)) }
#Preview("lvl1")  { TodayView(store: seeded(MockData.warningTasks)) }
#Preview("lvl2")  { TodayView(store: seeded(MockData.alarmTasks)) }
#Preview("empty") { TodayView(store: seeded([])) }

private func seeded(_ tasks: [BuddyTask]) -> BuddyStore {
    let s = BuddyStore()
    s.seedForScreenshot(tasks: tasks)
    return s
}
#endif
