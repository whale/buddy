import Foundation
import Observation

// MARK: - BuddyStore
// The single source of truth for the iOS app, mirroring the Mac app's state model.
// Persists to a JSON file in Application Support so the future sync layer can reuse it.
//
// Serialised shape mirrors the Mac's localStorage blob:
//   { version, savedAt, today, history, deferred, settings }
// — so a future sync layer can share the same blob format.
@Observable
final class BuddyStore {

    // MARK: - Caps (mirror Mac's SOFT_CAP / HARD_CAP)
    static let softCap = 5
    static let hardCap = 6

    // MARK: - State (mirrors Mac's `state` object)
    var today: TodayState = TodayState(date: localDate(), items: [])
    var history: [Day] = []
    var deferred: [DeferredTask] = []
    var settings: BuddySettings = .default
    // --- sync merge foundation (step 2, no network yet) ---
    var tombstones: [String: Double] = [:]  // { itemId: deletedAt } — deletes persist across a merge
    // { itemId: {v, t} } — a rollover archived this id as DONE, at that version. Absence alone
    // never wins a union-merge, so without this the peer that never saw the completion re-adds
    // its own ACTIVE copy and the task resurrects (field report 2026-08-08). Mirrors the Mac.
    var doneTombs: [String: DoneMark] = [:]
    var erasedAt: Double? = nil             // "erase all" barrier so a real wipe wins over stale pushes
    // "N tasks moved to Future on sync" banner — synced + dismissible (mirrors the Mac's
    // state.syncNotice). Set by a merge that relocated over-cap tasks; cleared on dismiss.
    var syncNotice: SyncNotice? = nil
    // Unknown top-level wire fields from a newer peer (the Mac's doneWordBag / pinned /
    // restartStash, future additions) — persisted + merged + pushed back untouched.
    var extras: [String: JSONValue] = [:]
    // "Last USER mutation" stamp (seconds) — merge() scalar conflicts key off this.
    // Bumped ONLY on a genuine local mutation (mirrors the Mac's save()); adopting a
    // pulled snapshot takes the merged max instead, so a device is never "newer" just
    // because it re-serialised (the 0.3.17 always-newer bug).
    private(set) var lastMutatedAt: Double = 0
    // True while a row edit is in flight in the UI. adopt() defers while set — a remote
    // apply mid-type would tear down the text field and could commit a half-typed task
    // (mirrors the Mac's applyWire editingId guard). The next sync pass re-merges.
    var isEditing = false
    /// A Future (History sheet) row/draft is being edited. Separate from `isEditing` so
    /// TodayView's self-heal (which clears isEditing when Today has no editor) can't drop it.
    /// adopt() and rollover defer while it's set (Mac parity); HistoryView clears it on every
    /// way an edit ends (commit / tab switch / close / disappear / background).
    var isEditingFuture = false

    // MARK: - Derived helpers
    var activeTasks: [BuddyTask] { today.items.filter { $0.isActive } }
    var doneTasks: [BuddyTask]   { today.items.filter { $0.isDone } }
    // The Today LIST hides Boss-Mode-cleared completions; the Done tab still shows them
    // (via `doneTasks`). Mirrors the Mac's renderToday filter `!(done && clearedAt)`.
    var listDoneTasks: [BuddyTask] { today.items.filter { $0.isDone && !$0.isCleared } }
    // Boss Mode offers to sweep finished rows once the visible done pile reaches BOSS_MIN.
    static let bossMin = 5
    var bossReady: Bool { listDoneTasks.count >= taskLimit - 1 }
    var taskLimit: Int { TaskLimit.normalized(extras["taskLimit"]).value }
    var freeSlots: Int { max(0, taskLimit - activeCount) }
    var activeSignature: String {
        CanonicalJSON.canonical(.array(activeTasks.map {
            .object(["id": .string($0.id), "text": .string($0.text), "state": .string($0.state.rawValue), "v": .int(Int64($0.v))])
        }))
    }
    func limitOverflow(_ limit: Int) -> [BuddyTask] {
        let active = activeTasks
        let priority = active.filter { $0.state == .focused } + active.filter { $0.state != .focused }
        let keep = Set(priority.prefix(limit).map { $0.id })
        return active.filter { !keep.contains($0.id) }
    }
    private func parkLimitOverflow(_ items: [BuddyTask]) {
        let ids = Set(items.map { $0.id })
        var have = Set(deferred.map { $0.id }), moved = 0
        for it in items where !have.contains(it.id) {
            var metadata = it.extras
            metadata["state"] = .string(it.state.rawValue)
            deferred.append(DeferredTask(id: it.id, text: it.text, wake: "", v: it.v, extras: metadata))
            have.insert(it.id); moved += 1
        }
        today.items.removeAll { ids.contains($0.id) }
        if moved > 0 { syncNotice = SyncNotice(combined: activeCount + moved, moved: moved, dismissed: false) }
    }
    @discardableResult
    func changeTaskLimit(_ value: Int, expectedSignature: String) -> Bool {
        guard (3...6).contains(value), activeCount <= value, !isEditing, activeSignature == expectedSignature else { return false }
        let current = TaskLimit.normalized(extras["taskLimit"])
        guard current.v < TaskLimit.maxRevision else { return false }
        let key = "buddy.preferenceWriter"
        var writer = UserDefaults.standard.string(forKey: key) ?? ""
        if writer.range(of: "^[a-z0-9-]{1,64}$", options: .regularExpression) == nil {
            writer = UUID().uuidString.lowercased(); UserDefaults.standard.set(writer, forKey: key)
        }
        extras["taskLimit"] = TaskLimit(value: value, v: current.v + 1, writer: writer).json
        scheduleSave(immediate: true)
        return true
    }
    var activeCount: Int         { activeTasks.count }
    var atHardCap: Bool          { activeCount >= taskLimit }

    /// Drop untitled rows that nobody is editing.
    /// A blank row still counts toward the hard cap (deliberately — it is a slot you are using),
    /// so one that gets STRANDED silently costs the user a task slot: five visible tasks, and the
    /// Add row gone with no explanation (field report 2026-08-09, reported on the Mac; the phone
    /// can reach the same state because an edit interrupted by backgrounding is committed but a
    /// blank one leaves the row behind). `isEditing` is the guard — the row being typed into is
    /// blank for a moment too and must never be swept out from under the user. Mirrors the Mac's
    /// pruneStrandedBlanks().
    func sweepStrandedBlanks() {
        guard !isEditing else { return }
        let keep = today.items.filter { !($0.isActive && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
        guard keep.count != today.items.count else { return }
        today.items = keep
        // saveToDisk(), NOT scheduleSave(): the latter stamps lastMutatedAt, which is the
        // "last USER mutation" clock merge uses as its scalar tiebreak. Sweeping a ghost on
        // foreground is not a user edit — stamping it would let simply unlocking the phone win
        // morningDone/settings/syncNotice against a Mac that genuinely edited later.
        saveToDisk()
    }
    // Actives with COMMITTED text — drives escalation only. A blank, untitled row
    // (just added, not yet typed) must never push the red alarm; counting one once
    // flipped the whole drawer to lvl2 on a phantom 6th task (2026-07-28). Mirrors
    // Mac's escalationCount(). The hard-cap gate keeps using activeCount.
    var escalationCount: Int     { today.items.filter { $0.isActive && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count }

    // MARK: - Save debounce
    private var saveWorkItem: DispatchWorkItem?

    // MARK: - Sync hooks (P1.5/P2)
    // The sync engine sets onLocalChange to schedule a debounced push. While `applyingRemote`
    // is true (inside adopt), local mutations are the RESULT of a pull — they must NOT re-trigger
    // a push (that ping-pongs versions). adopt() persists directly and never fires onLocalChange.
    var onLocalChange: (() -> Void)?
    private var applyingRemote = false

    // MARK: - Init
    init() {
        loadFromDisk()
        performRolloverIfNeeded()
        parkLimitOverflow(limitOverflow(taskLimit))
        // NO auto-wake: Future is a MANUAL holding pen on the Mac (no auto-return). The old
        // wakeDeferred() moved parked items into today on every launch (new id, no tombstone),
        // which the Mac never does — injecting a sync divergence that ping-ponged forever.
        scheduleSave()
    }

    // MARK: - Merge helpers (sync step 2)
    // A delete records a tombstone instead of dropping silently, so a later stale push
    // from another device can't resurrect the deleted task. Mirrors Mac's tombstone().
    private func tombstone(_ id: String) {
        tombstones[id] = Date().timeIntervalSince1970
    }

    /// Mark an id as "archived done by a rollover" at the version it held. Merge then drops any
    /// copy at v <= the mark, so the peer's stale ACTIVE copy loses — while an undo (which bumps
    /// v past the mark) still wins. `t` is MILLISECONDS here (see DoneMark). Mirrors Mac markDone.
    private func markDone(_ id: String, _ v: Int, _ date: String) {
        guard !id.isEmpty else { return }
        let n = Swift.max(1, v)
        if let prev = doneTombs[id], prev.v > n { return }
        // Stamped from the ARCHIVED DAY, never the local clock — merge() emits these too, and a
        // clock read there makes two devices produce different maps from identical inputs.
        doneTombs[id] = DoneMark(v: n, t: BuddyMerge.dayStamp(date))
    }

    // MARK: - Task mutations

    /// Tap cycle: neutral → focused → done → neutral (restore).
    /// Mirrors Mac's `cycle(it)` function.
    func cycle(_ task: BuddyTask) -> Bool {
        guard let idx = today.items.firstIndex(where: { $0.id == task.id }) else { return false }
        var t = today.items[idx]
        let wasDone = t.state == .done
        switch t.state {
        case .neutral:
            // Clear any existing focused task first, then focus this one.
            for i in today.items.indices where today.items[i].state == .focused {
                today.items[i].state = .neutral
                today.items[i].v += 1
            }
            t.state = .focused
        case .focused:
            t.state = .done
            t.doneAt = Date()
            t.clearedAt = nil          // a fresh completion is visible on the list, not swept
        case .done:
            guard activeCount < taskLimit else { return false }
            t.state = .neutral
            t.doneAt = nil
            t.clearedAt = nil          // un-done → no longer swept off the list (Mac parity)
        }
        t.v += 1                       // any state change bumps the merge version
        today.items[idx] = t
        scheduleSave()
        // Return true if we just completed (transitioned into done) — caller fires celebration
        return !wasDone && today.items[idx].state == .done
    }

    /// Direct complete (the check-off circle): marks done from any state. Returns true on a
    /// transition INTO done so the caller fires the celebration. Mirrors a row landing on done.
    @discardableResult
    func complete(_ task: BuddyTask) -> Bool {
        guard let idx = today.items.firstIndex(where: { $0.id == task.id }) else { return false }
        let wasDone = today.items[idx].state == .done
        today.items[idx].state = .done
        today.items[idx].doneAt = Date()
        today.items[idx].clearedAt = nil          // a fresh completion is visible, not swept
        today.items[idx].v += 1
        scheduleSave()
        return !wasDone
    }

    /// Add a new blank task. Returns the new task's id so the caller can auto-focus the text field.
    func addTask() -> String? {
        guard activeCount < taskLimit else { return nil }
        let newTask = BuddyTask(id: newId(), text: "", state: .neutral)
        today.items.append(newTask)
        scheduleSave()
        return newTask.id
    }

    /// Commit edited text for a task. If text is empty, remove the task.
    func commitEdit(id: String, text: String) {
        guard let idx = today.items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            tombstone(today.items[idx].id)
            today.items.remove(at: idx)
        } else if today.items[idx].text != trimmed {
            today.items[idx].text = trimmed
            today.items[idx].v += 1            // a committed text change bumps the merge version
        }
        scheduleSave()
    }

    /// Delete a task by id.
    func deleteTask(id: String) {
        tombstone(id)                          // record the delete so a stale push can't resurrect it
        today.items.removeAll { $0.id == id }
        scheduleSave()
    }

    /// Restore a done task back to active (capped at hardCap).
    /// Mirrors Mac's `restoreItem(id)`.
    func restoreTask(id: String) {
        guard let idx = today.items.firstIndex(where: { $0.id == id }) else { return }
        guard activeCount < taskLimit else { return }
        today.items[idx].state = .neutral
        today.items[idx].doneAt = nil
        today.items[idx].clearedAt = nil          // un-done → no longer swept off the list
        today.items[idx].v += 1
        scheduleSave()
    }

    /// Boss Mode (Mac parity): sweep every visible finished row off the Today LIST — set
    /// `clearedAt` (+ v-bump so the change propagates over sync) on each. They stay in state,
    /// so the Done tab, rollover, and the other device all still see them. An action here on
    /// EITHER platform mirrors to the other (clearedAt rides the per-item wire).
    func bossMove() {
        let now = Date()
        var moved = 0
        for i in today.items.indices where today.items[i].isDone && !today.items[i].isCleared {
            today.items[i].clearedAt = now
            today.items[i].v += 1
            moved += 1
        }
        guard moved > 0 else { return }
        BuddyDiag.log("boss-move", ["n": moved])
        scheduleSave()
    }

    /// Bring a PAST (skipped) task back into today by text — fresh id, capped, no dupes.
    /// Mirrors Mac's `restoreHistoryTask(text)`.
    func restoreHistoryTask(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, activeCount < taskLimit else { return }
        guard !today.items.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == t }) else { return }
        today.items.append(BuddyTask(id: newId(), text: t, state: .neutral))
        scheduleSave()
    }

    /// Send a parked (Future) task to today — mirrors Mac's `addDeferredToToday`. The row
    /// STAYS in Future flipped to "Sent to today!" (no delete, no tombstone); `sentTid` links
    /// the Today copy for undo. Identical model on both platforms so sync converges.
    func wakeDeferredTask(id: String) {
        guard let idx = deferred.firstIndex(where: { $0.id == id }) else { return }
        guard !(deferred[idx].sent ?? false) else { return }
        guard activeCount < taskLimit else { return }
        let newTid = newId()
        today.items.append(BuddyTask(id: newTid, text: deferred[idx].text, state: .neutral))
        deferred[idx].sent = true
        deferred[idx].sentTid = newTid
        deferred[idx].v += 1               // send bumps the row's merge version (beats a stale peer copy)
        scheduleSave()
    }

    /// Undo a "Sent to today!" row — remove the Today copy and return a plain, sendable row.
    /// Mirrors Mac's `unsendDeferred`.
    func unsendDeferred(id: String) {
        guard let idx = deferred.firstIndex(where: { $0.id == id }) else { return }
        guard deferred[idx].sent == true else { return }
        if let tid = deferred[idx].sentTid {
            tombstone(tid)
            today.items.removeAll { $0.id == tid }
        }
        deferred[idx].sent = nil           // cleared, not false — the wire omits an unset sent
        deferred[idx].sentTid = nil
        deferred[idx].v += 1               // unsend also bumps — undo must beat the peer's sent copy
        scheduleSave()
    }

    /// "Sent to today!" rows are a momentary confirmation: they live only while the Future
    /// screen is open, then leave for good when it closes, the app backgrounds, or the day
    /// rolls over. Mirrors Mac's `clearSentFuture()`. Each removal is TOMBSTONED, not just
    /// filtered — absence never wins the union, so a plain filter let the peer's copy re-add
    /// the rows on the next sync and they stuck around for days (field report 2026-11-30).
    /// Returns true if anything was removed.
    ///
    /// Only rows this device actually SHOWED are cleared on close (`sentSeen`) — a row just sent
    /// from the Mac must not vanish because the phone backgrounded; rollover clears all.
    /// Each removal writes a done-mark at v+1 (not a tombstone) so an undo the peer made before
    /// hearing of the clear still wins — see BuddyMerge.mergeDeferred.
    @discardableResult
    func clearSentFuture(all: Bool = false, save: Bool = true) -> Bool {
        let gone = deferred.filter { $0.sent == true && (all || sentSeen.contains($0.id)) }
        guard !gone.isEmpty else { return false }
        let ids = Set(gone.map(\.id))
        for d in gone { markDone(d.id, Swift.max(1, d.v) + 1, Self.localDate()); sentSeen.remove(d.id) }
        deferred.removeAll { ids.contains($0.id) }
        if save { scheduleSave() }
        return true
    }

    /// Ids shown as "Sent to today!" rows on this device (transient, not persisted or synced).
    @ObservationIgnored private(set) var sentSeen = Set<String>()
    func markSentSeen(_ id: String) { sentSeen.insert(id) }

    /// Most recent archived day's unfinished tasks — for the morning "Restore your last list".
    /// Mirrors the Mac's mostRecentRestorableRecord + restorableTexts.
    func lastListForRestore() -> [String] {
        for d in history.sorted(by: { $0.date > $1.date }) {
            let texts = d.items.filter { restorableRow($0) }.map { $0.text }
            if !texts.isEmpty { return Array(texts.prefix(taskLimit)) }
        }
        return []
    }

    /// Is this archived row still offerable? A row whose id was deleted or archived-as-done is
    /// NOT — restoreLastList mints a fresh item from the TEXT alone, so without this gate a
    /// completed task walks back in under a brand-new id (a second resurrection route alongside
    /// the rollover one). Legacy positional ids never match a marker, so this only guards rows
    /// archived by a build that keeps real ids. Mirrors the Mac's restorableRow.
    private func restorableRow(_ it: DayItem) -> Bool {
        if it.done || it.text.isEmpty { return false }
        if it.id.isEmpty { return true }
        if tombstones[it.id] != nil { return false }
        if doneTombs[it.id] != nil { return false }
        return true
    }

    /// Pull that list into today (capped, no dupes). Mirrors the Mac's restoreLastList().
    func restoreLastList() {
        for t in lastListForRestore() where activeCount < taskLimit {
            if !today.items.contains(where: { $0.text == t }) {
                today.items.append(BuddyTask(id: newId(), text: t, state: .neutral))
            }
        }
        scheduleSave()
    }

    /// True if any archived day is older than `days` back — drives History "Load more".
    func hasHistoryBefore(days: Int) -> Bool {
        guard let boundary = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return false }
        let ds = Self.localDate(boundary)
        return history.contains { $0.date < ds }
    }

    /// Remove a parked (Future) task for good. Mirrors the Mac Future-tab × button.
    /// Tombstone the id so a stale push from the other device can't resurrect it.
    func deleteDeferred(id: String, immediate: Bool = false) {
        tombstone(id)
        deferred.removeAll { $0.id == id }
        scheduleSave(immediate: immediate)
    }

    /// Future text normalisation — Mac parity `text.replace(/\s+/g,' ').trim()`: every run of
    /// whitespace (incl. pasted newlines) becomes one space, then trim.
    static func normalizeFutureText(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    /// Same-title key the sync merge collapses plain Future rows on (trim + lowercase),
    /// applied to normalised text so "Call mom" == "  call   MOM ".
    static func futureTitleKey(_ text: String) -> String {
        normalizeFutureText(text).lowercased()
    }
    /// A plain (un-sent) Future row with this title key, other than `excluding`.
    private func plainDeferredIndex(key: String, excluding id: String? = nil) -> Int? {
        guard !key.isEmpty else { return nil }
        return deferred.firstIndex { $0.id != id && $0.sent != true && Self.futureTitleKey($0.text) == key }
    }

    enum DeferredAddResult: Equatable {
        case added(String)       // new row id
        case duplicate(String)   // an existing plain row already has this title — nothing added
    }

    /// Add a task straight to Future (History → Future → Add). Takes the FINISHED text — the
    /// view keeps the in-progress draft locally, so a blank row is never written here (it would
    /// sync to the Mac as an empty task). Blank / whitespace-only text is rejected (nil).
    /// Appends (store order = oldest first), so the new row lands right above the Add row.
    /// Same title as an existing plain row → NOT added (sync's same-title dedupe would make one
    /// of them vanish on the next pass); returns .duplicate(existing id) for the view to point at.
    /// `immediate` writes to disk now (the backgrounding path — the app may be killed next).
    @discardableResult
    func addDeferred(text: String, immediate: Bool = false) -> DeferredAddResult? {
        let clean = Self.normalizeFutureText(text)
        guard !clean.isEmpty else { return nil }
        if let dup = plainDeferredIndex(key: clean.lowercased()) { return .duplicate(deferred[dup].id) }
        let id = newId()                   // iPhone-minted → UPPERCASE UUID
        deferred.append(DeferredTask(id: id, text: clean, wake: "", v: 1))
        scheduleSave(immediate: immediate)
        return .added(id)
    }

    /// Edit a parked (Future) row's text. Empty → delete via the × path (tombstoned).
    /// A real change bumps the row's v so the edit beats the peer's stale copy in merge
    /// (Mac parity: `d.v=(d.v|0)+1`). Sent rows aren't editable.
    /// `original` = the text when editing began: if the user didn't change it, this is a no-op —
    /// otherwise a sync that updated the row mid-edit would be reverted by the stale copy with v+1.
    /// Renaming onto ANOTHER plain row's title keeps the edited row (v bump) and deletes the
    /// other one (tombstoned) — exactly what the sync merge's same-title dedupe would produce.
    func editDeferred(id: String, text: String, original: String? = nil, immediate: Bool = false) {
        guard let idx = deferred.firstIndex(where: { $0.id == id }) else { return }
        guard deferred[idx].sent != true else { return }
        let clean = Self.normalizeFutureText(text)
        if let original, clean == Self.normalizeFutureText(original) { return }
        if clean.isEmpty {
            deleteDeferred(id: id, immediate: immediate)
            return
        }
        guard deferred[idx].text != clean else { return }
        deferred[idx].text = clean
        deferred[idx].v += 1
        while let other = plainDeferredIndex(key: clean.lowercased(), excluding: id) {
            tombstone(deferred[other].id)
            deferred.remove(at: other)
        }
        scheduleSave(immediate: immediate)
    }

    /// Every completed task text (today + history), newest first — for the Settings export.
    var doneExport: [String] {
        var out = store_todayDone()
        for d in history { out += d.items.filter { $0.done }.map { $0.text } }
        return out
    }
    private func store_todayDone() -> [String] { doneTasks.map { $0.text } }

    /// Push a task to tomorrow's deferred list. Mirrors Mac's `sleepItem(id)`.
    func deferToTomorrow(id: String) {
        guard let idx = today.items.firstIndex(where: { $0.id == id }) else { return }
        let task = today.items[idx]
        let wake = tomorrowDateString()
        deferred.append(DeferredTask(id: newId(), text: task.text, wake: wake))
        tombstone(id)                          // it leaves today under a new deferred id → tombstone the old one
        today.items.remove(at: idx)
        scheduleSave()
    }

    /// Erase everything and stamp erasedAt so the wipe wins over any later stale push.
    /// Mirrors Mac's `eraseAll()`. No Settings button yet — foundation for the merge.
    func eraseAll() {
        today = TodayState(date: Self.localDate(), items: [])
        history = []
        deferred = []
        tombstones = [:]
        doneTombs = [:]
        erasedAt = Date().timeIntervalSince1970
        scheduleSave(immediate: true)
    }

    #if DEBUG
    // Screenshot/preview seed: replace state directly so a fixture renders exactly as
    // given. Rollover already ran in init() but is a no-op for today's date, and this
    // overwrites its result anyway. Not persisted — purely for deterministic captures.
    func seedForScreenshot(tasks: [BuddyTask], history: [Day] = [], morningDone: Bool = true, settings: BuddySettings = .default) {
        saveWorkItem?.cancel()
        today = TodayState(date: Self.localDate(), items: tasks, morningDone: morningDone)
        self.history = history
        deferred = []
        tombstones = [:]
        doneTombs = [:]
        erasedAt = nil
        self.settings = settings
    }

    // Dev-only: wipe to a clean first-run state so the morning planner shows again.
    func resetForDev() {
        today = TodayState(date: Self.localDate(), items: [], morningDone: false)
        history = []
        deferred = []
        tombstones = [:]
        doneTombs = [:]
        erasedAt = nil
        scheduleSave(immediate: true)
    }
    #endif

    // MARK: - Sync bridge (P1.5)

    /// Build the mergeable snapshot the sync loop pushes. savedAt is the LAST USER
    /// MUTATION stamp — NEVER Date() — so an idle snapshot doesn't claim "newer" and
    /// steamroll the other device's scalar fields (mirrors the Mac's serialize()).
    func snapshot() -> SyncSnapshot {
        SyncSnapshot(today: today, history: history, deferred: deferred, settings: settings,
                     tombstones: tombstones, doneTombs: doneTombs, erasedAt: erasedAt, savedAt: lastMutatedAt,
                     syncNotice: SyncNotice.sanitized(syncNotice), extras: extras)
    }

    /// Dismiss the "moved to Future" banner. A user mutation → bumps lastMutatedAt so the
    /// dismissed flag wins the merge and clears on the other device too (mirrors the Mac).
    func dismissSyncNotice() {
        guard var n = SyncNotice.sanitized(syncNotice) else { return }
        n.dismissed = true
        syncNotice = n
        scheduleSave(immediate: true)
    }

    /// Replace local state from a merged snapshot (the result of a pull+merge). Persists directly
    /// and NEVER fires onLocalChange — adopting remote truth must not schedule another push. Must
    /// be called on the main actor (mutates @Observable state the UI reads). Fires no celebration.
    /// Deferred while a row edit is in flight (isEditing) — the next pass re-merges.
    func adopt(_ merged: SyncSnapshot) {
        guard !isEditing else { BuddyDiag.log("adopt-deferred-editing"); return }   // never clobber an in-progress edit (Mac applyWire parity)
        guard !isEditingFuture else { BuddyDiag.log("adopt-deferred-editing-future"); return }   // the next poll re-merges once the Future edit ends
        applyingRemote = true
        defer { applyingRemote = false }
        if let t = merged.today { today = t }
        history    = merged.history
        deferred   = merged.deferred
        if let s = merged.settings { settings = s }
        tombstones = merged.tombstones
        doneTombs  = merged.doneTombs
        erasedAt   = merged.erasedAt
        syncNotice = SyncNotice.sanitized(merged.syncNotice)
        extras     = merged.extras
        lastMutatedAt = merged.savedAt       // adopt the merged max — adopting must NOT claim newer
        saveToDisk()                         // persist without going through scheduleSave/dirty
    }

    // MARK: - Morning planner
    // Mirrors the Mac: on a fresh/rolled day the morning planner shows until the user
    // presses Buddy! (or Skip) — both just mark the day planned. Yesterday's unfinished
    // tasks are already carried into `today.items` by the rollover, so the planner shows
    // them automatically before the day "starts".
    var needsMorning: Bool { !today.morningDone }

    /// Buddy! — finish planning, keep the chosen tasks.
    func completeMorning() {
        today.morningDone = true
        scheduleSave(immediate: true)
    }

    /// Skip — same effect (the day is marked planned); mirrors the Mac's skip().
    func skipMorning() {
        today.morningDone = true
        scheduleSave(immediate: true)
    }

    // MARK: - Rollover
    // Mirrors the Mac's `maybeRollover()` + `rolloverAndCarry()` (dist/index.html).
    @discardableResult
    func performRolloverIfNeeded() -> Bool {
        guard !isEditing, !isEditingFuture else { return false }   // never roll over mid-edit (Mac parity)
        let cur = Self.localDate()
        let stored = today.date
        guard stored != cur else { return false }          // same day → restore verbatim
        guard !stored.isEmpty else { today.date = cur; return false }
        // The clock went BACK (flew west, or the Mac is further east) → keep the later day.
        // Rolling back fights merge(), which always keeps the calendar-later day (2026-12-27).
        guard !listIsAhead else { return false }

        // Capture the live list BEFORE it is cleared. Carry-forward used to read the freshly
        // archived HISTORY record instead — which throws identity away (history rows keep only
        // text), so every task was re-minted with a new id and v:1 each morning. Two devices then
        // minted two DIFFERENT ids for the same task, and a union-merge cannot tell a re-minted
        // carry-over from a task you just typed (field report 2026-08-08). Mirrors the Mac.
        let prevItems = today.items
        let hadLive = !today.items.isEmpty

        if hadLive && !history.contains(where: { $0.date == stored }) {
            // Archive today's list — stable per-day ids (h-<date>-<i>) match the Mac so
            // cross-device history merges by id.
            if let record = BuddyMerge.todayToHistoryRecord(today) {
                history.insert(record, at: 0)
            }
            today = TodayState(date: cur, items: [])
        } else if hadLive {
            // Day already archived (the other device rolled first, or a clock rewind) —
            // MERGE the live items into the existing record instead of dropping them
            // (done-wins, same positional ids as the peer's archive so the union dedupes).
            if let idx = history.firstIndex(where: { $0.date == stored }),
               let live = BuddyMerge.todayToHistoryRecord(today) {
                let m = BuddyMerge.mergeHistRecord(history[idx], live)
                history[idx].items = m.items
                history[idx].weekday = m.weekday
            }
            today = TodayState(date: cur, items: [])
        } else {
            // Empty/skipped day → advance the date AND reset morningDone (archive nothing).
            today = TodayState(date: cur, items: [])
        }

        // A new day: "Sent to today!" rows have served their purpose — clear them
        // (matches rolloverAndCarry's `deferred.filter(d=>!d.sent)` + sentTid wipe).
        clearSentFuture(all: true, save: false)   // marked — see clearSentFuture
        for i in deferred.indices { deferred[i].sentTid = nil }

        // A completed row leaves Today for good. Say so on the wire: absence alone never wins a
        // union, so without this mark the peer that never saw the completion just re-adds its own
        // ACTIVE copy on the next merge and the task comes back from the dead.
        for it in prevItems where it.isDone && !it.id.isEmpty {
            markDone(it.id, it.v, stored)
            // Paired plain tombstone — an un-updated peer understands only this one, and without
            // it the two builds disagree forever about whether the task is live, pushing at each
            // other every 1.5s with the row visibly flickering. See BuddyMerge.rollbackEscapes.
            tombstones[it.id] = BuddyMerge.dayStamp(stored)
        }
        // Unfinished rows carry forward AS THEMSELVES — same id, same v, same state. Both devices
        // therefore carry the SAME ids into the new day, so the union is idempotent instead of
        // doubling up. (state rides through untouched rather than being reset: it is non-done by
        // construction, and normalising it here would fight the Mac.)
        for it in prevItems.filter({ !$0.isDone && !$0.id.isEmpty }) {
            if today.items.contains(where: { $0.id == it.id }) { continue }
            var carried = it
            carried.doneAt = nil
            // Normalise to .neutral: the Mac's hydrate() forces every non-done state to 'neutral'
            // on EVERY load, and `state` is inside contentKey — so a carried .focused would lose
            // and re-win against the Mac forever. (The earlier comment here had this backwards.)
            carried.state = .neutral
            today.items.append(carried)
        }

        parkLimitOverflow(limitOverflow(taskLimit))
        scheduleSave(immediate: true)
        return true                                        // → caller shows morning
    }

    // (Removed auto-wakeDeferred: Future is a manual holding pen on both platforms now.)

    // MARK: - Persistence

    private static var storeDir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let buddyDir = dir.appendingPathComponent("Buddy", isDirectory: true)
        try? FileManager.default.createDirectory(at: buddyDir, withIntermediateDirectories: true)
        return buddyDir
    }
    static var storeURL: URL   { storeDir.appendingPathComponent("buddy.v1.json") }
    static var backupURL: URL  { storeDir.appendingPathComponent("buddy.v1.bak.json") }
    /// An unreadable primary is MOVED here (kept for forensics) before anything can overwrite it.
    static var corruptURL: URL { storeDir.appendingPathComponent("buddy.v1.corrupt.json") }

    private func scheduleSave(immediate: Bool = false) {
        // A local mutation → stamp "last user mutation" (merge scalars key off it) and
        // signal the sync engine to schedule a debounced push. Both suppressed while
        // adopting a remote snapshot (that write is the RESULT of a pull, not a new edit).
        if !applyingRemote {
            lastMutatedAt = Date().timeIntervalSince1970
            onLocalChange?()
        }
        saveWorkItem?.cancel()
        if immediate {
            saveToDisk()
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.saveToDisk() }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func saveToDisk() {
        let blob = PersistedBlob(
            version: 1,
            savedAt: lastMutatedAt,   // last USER mutation — a re-save must not claim "newer"
            today: today,
            history: history,
            deferred: deferred,
            settings: settings,
            tombstones: tombstones,
            doneTombs: doneTombs,
            erasedAt: erasedAt,
            syncNotice: SyncNotice.sanitized(syncNotice),
            extras: extras
        )
        do {
            let data = try JSONEncoder().encode(blob)
            try data.write(to: Self.storeURL, options: .atomic)
        } catch {
            print("[BuddyStore] save failed: \(error)")
        }
    }

    /// Corruption guard: an unreadable primary is SET ASIDE (buddy.v1.corrupt.json) before
    /// anything can overwrite it, then the backup is tried, then we fall back to a fresh
    /// state. Every successful primary load refreshes the backup copy.
    private func loadFromDisk() {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: Self.storeURL) else { return }   // first run — nothing on disk
        if applyPersistedData(data) {
            // Good primary → refresh the backup so a future corruption is recoverable.
            try? fm.removeItem(at: Self.backupURL)
            try? fm.copyItem(at: Self.storeURL, to: Self.backupURL)
            return
        }
        // Primary is unreadable. Move it aside FIRST — init()'s scheduleSave would
        // otherwise overwrite the only copy of whatever it still contains.
        print("[BuddyStore] primary store unreadable — setting it aside at \(Self.corruptURL.lastPathComponent)")
        try? fm.removeItem(at: Self.corruptURL)
        try? fm.moveItem(at: Self.storeURL, to: Self.corruptURL)
        if let bak = try? Data(contentsOf: Self.backupURL), applyPersistedData(bak) {
            print("[BuddyStore] recovered from backup \(Self.backupURL.lastPathComponent)")
            return
        }
        print("[BuddyStore] no recoverable backup — starting fresh (original kept for forensics)")
    }

    /// Decode + apply one persisted blob. Returns false (leaving state untouched) on failure.
    private func applyPersistedData(_ data: Data) -> Bool {
        guard let blob = try? JSONDecoder().decode(PersistedBlob.self, from: data) else { return false }
        today    = blob.today ?? TodayState(date: Self.localDate(), items: [])
        // A blank active row must not survive a cold load: the merge filter only runs on
        // sync, so on a solo (never-paired) device an empty persisted before commit
        // (force-quit / OOM mid-add) would hold a cap slot forever behind a calm drawer
        // (skeptic 2026-07-28). No edit is in flight at load, so this is always safe.
        today.items.removeAll { !$0.isDone && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        history  = (blob.history ?? []).map { var d = $0; d.backfillItemIds(); return d }   // legacy records get stable ids
        deferred = blob.deferred ?? []
        settings = blob.settings ?? .default
        tombstones = blob.tombstones ?? [:]
        doneTombs  = blob.doneTombs ?? [:]
        erasedAt   = blob.erasedAt
        syncNotice = SyncNotice.sanitized(blob.syncNotice)
        extras     = blob.extras ?? [:]
        lastMutatedAt = blob.savedAt          // restore the "last user mutation" stamp
        return true
    }

    // MARK: - ID generation (mirrors Mac's nid())
    // Globally-unique IDs (UUID), NOT a per-device counter — two devices both
    // minting n1,n2,… would collide on sync and corrupt a cross-device merge.
    private func newId() -> String { UUID().uuidString }

    // MARK: - Date helpers (mirrors Mac's localDate())
    // Pinned to the Gregorian calendar: these strings are COMPARED (here, in merge() and with the
    // Mac's), and an iPhone set to the Japanese calendar would otherwise write year 0008.
    static func localDate(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// The list is dated AHEAD of this phone's calendar (planned in Tokyo, now in New York).
    /// Mirrors the Mac's listIsAhead(), but only within the two days time zones can explain:
    /// older builds wrote dates in the phone's own calendar and digits (Thai: 2569), which also
    /// sort later. Those must roll once onto today's Gregorian date, not stick forever.
    var listIsAhead: Bool {
        let limit = Self.localDate(Date().addingTimeInterval(2 * 86400))
        return today.date > Self.localDate() && today.date <= limit
    }

    /// The day Buddy is on: the list's own date while it is ahead, else the local date (Mac buddyDay()).
    var buddyDay: String { listIsAhead ? today.date : Self.localDate() }

    private func tomorrowDateString() -> String {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        return Self.localDate(tomorrow)
    }
}

// MARK: - Serialised blob
// Mirrors the Mac's localStorage blob: { version, savedAt, today, history, deferred, settings }
// All fields optional so partial/corrupted data doesn't crash load.
private struct PersistedBlob: Codable {
    var version: Int
    var savedAt: Double          // last USER mutation (seconds) — restored into lastMutatedAt
    var today: TodayState?
    var history: [Day]?
    var deferred: [DeferredTask]?
    var settings: BuddySettings?
    var tombstones: [String: Double]?
    var doneTombs: [String: DoneMark]?
    var erasedAt: Double?
    var syncNotice: SyncNotice?
    // Unknown top-level wire fields (version-skew pass-through). Local-only file, so a
    // plain nested key is fine here — the wire spreads them at the top level instead.
    var extras: [String: JSONValue]?
}
