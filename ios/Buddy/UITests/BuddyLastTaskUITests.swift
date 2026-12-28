import XCTest

// Today's last task, two lines long in a nearly full list: readable whole and tappable, with the
// bottom bar and with the keyboard on screen (2026-12-28: it was squeezed into one line and cut off).
final class BuddyLastTaskUITests: XCTestCase {
    private let first = "Water the plants"                          // one line on every iPhone
    private let last = "Pick up the parcel from the post office"    // two lines on every iPhone

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ fixture: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiFixture", fixture] + extra
        app.launch()
        return app
    }

    /// Drag the list up, on the rows themselves (never on the keyboard).
    private func scrollUp(_ app: XCUIApplication, from row: XCUIElement) {
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 200, dy: row.frame.midY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -300)))
        sleep(1)
    }

    /// Both lines are there, and nothing covers them.
    private func assertWhole(_ app: XCUIApplication, above limit: CGFloat, _ when: String) {
        let one = app.staticTexts[first], two = app.staticTexts[last]
        XCTAssertGreaterThan(two.frame.height, one.frame.height * 1.8,
            "\(when): the last task needs two lines, has \(two.frame.height)pt; one line is \(one.frame.height)pt")
        XCTAssertLessThanOrEqual(two.frame.maxY, limit, "\(when): something covers the last task")
    }

    /// The lift for the keyboard once fed on itself: the list went up and down without end.
    private func assertStandsStill(_ element: XCUIElement) {
        let places = (1...12).map { _ in element.frame.minY }
        XCTAssertLessThanOrEqual(places.max()! - places.min()!, 1, "The list must stand still, it was at \(places)")
    }

    /// Tap the last task: its editor shows the whole text, inside the screen and above the keyboard.
    private func assertOpens(_ app: XCUIApplication) {
        let lineH = app.staticTexts[first].frame.height, textH = app.staticTexts[last].frame.height
        app.staticTexts[last].tap()
        let editor = app.textViews["task-editor-lt-last"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3), "Tapping the last task must open it")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertEqual(editor.value as? String, last)
        assertStandsStill(editor)
        XCTAssertGreaterThan(editor.frame.height, lineH * 1.8, "The editor must show both lines")
        XCTAssertEqual(editor.frame.height, textH, accuracy: 4, "The lines must stay where they were")
        XCTAssertGreaterThanOrEqual(editor.frame.minX, 0)
        XCTAssertLessThanOrEqual(editor.frame.maxX, app.windows.firstMatch.frame.maxX, "The text must wrap, not run off the screen")
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY + 1, "The editor must stay above the keyboard")
    }

    private func checkLastTask(_ fixture: String, _ extra: [String] = []) {
        let app = launch(fixture, extra)
        XCTAssertTrue(app.staticTexts[last].waitForExistence(timeout: 5))
        let bar = app.buttons["chrome-calendar"].frame.minY
        if app.staticTexts[last].frame.maxY > bar { scrollUp(app, from: app.staticTexts[first]) }   // a small iPhone may need it
        assertWhole(app, above: bar, fixture)
        assertOpens(app)
    }

    func testLastTaskIsWholeAndOpens() { checkLastTask("last-task") }

    func testLastTaskOfAFullListIsWholeAndOpens() { checkLastTask("last-task-full") }

    func testLastTaskIsWholeAtLargestTextSize() {
        checkLastTask("last-task", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    /// Open for typing from the first moment, while the app is still starting and the keyboard comes up.
    func testLastTaskStaysAboveTheKeyboardFromTheStart() {
        let app = launch("last-task-editing")
        let editor = app.textViews["task-editor-lt-last"].firstMatch
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5) && keyboard.waitForExistence(timeout: 5))
        sleep(2)
        assertStandsStill(editor)
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY + 1, "The last task must not be behind the keyboard")
        XCTAssertGreaterThanOrEqual(editor.frame.minY, 0)
    }

    /// While another task is being typed in, the list scrolls far enough to read and open the last one.
    func testLastTaskIsReachableWithTheKeyboardUp() {
        let app = launch("last-task")
        let one = app.staticTexts[first]
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        one.tap()
        let editor = app.textViews["task-editor-lt0"].firstMatch
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && keyboard.waitForExistence(timeout: 3))
        editor.typeText(" today")
        sleep(1)
        let lineH = editor.frame.height
        scrollUp(app, from: editor)
        let two = app.staticTexts[last]
        XCTAssertTrue(keyboard.exists, "Scrolling must not put the keyboard away")
        XCTAssertLessThanOrEqual(two.frame.maxY, keyboard.frame.minY + 1, "The last task must scroll clear of the keyboard")
        XCTAssertGreaterThan(two.frame.height, lineH * 1.6, "Both lines must show")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Last task with the keyboard up"
        shot.lifetime = .keepAlways
        add(shot)

        two.tap()
        let next = app.textViews["task-editor-lt-last"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 3), "Tapping the last task must open it")
        sleep(1)
        XCTAssertEqual(next.value as? String, last, "The last task must open with its own text")
        assertStandsStill(next)
        XCTAssertLessThanOrEqual(next.frame.maxY, keyboard.frame.minY + 1, "The editor must stay above the keyboard")
        XCTAssertTrue(app.staticTexts["Water the plants today"].exists, "What was typed in the first task is kept")

        app.typeText("\n")
        sleep(1)
        XCTAssertFalse(keyboard.exists)
        XCTAssertTrue(app.staticTexts[last].exists, "Closing it must not change the last task")
        XCTAssertLessThanOrEqual(app.staticTexts[last].frame.maxY, app.buttons["chrome-calendar"].frame.minY)
        XCTAssertTrue(app.staticTexts["Water the plants today"].isHittable, "The list is back where it was")
    }

    /// A list much taller than the card, scrolled to its end: a task that is already clear of the keyboard
    /// stays where it is when it opens (a lift that ignored the scrolling pushed it off the top).
    func testTappingATaskInAScrolledListKeepsItInPlace() {
        let app = launch("last-task-long-list")
        let tasks = (1...6).map { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Errand \($0):")).firstMatch }
        XCTAssertTrue(tasks[0].waitForExistence(timeout: 5))
        let list = app.scrollViews.firstMatch
        for _ in 1...3 { scrollUp(app, from: list) }
        XCTAssertLessThanOrEqual(tasks[5].frame.maxY, list.frame.maxY + 1, "The list must be scrolled to its end")
        guard let n = tasks.firstIndex(where: { $0.frame.minY >= list.frame.minY }) else { return XCTFail("No whole task in the card") }
        let before = tasks[n].frame
        tasks[n].tap()
        let editor = app.textViews["task-editor-ll\(n + 1)"].firstMatch
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && keyboard.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertLessThan(before.maxY, keyboard.frame.minY - 30, "This test needs a task that is clear of the keyboard")
        assertStandsStill(editor)
        XCTAssertLessThanOrEqual(abs(editor.frame.minY - before.minY), 5, "Opening task \(n + 1) moved it from \(before.minY) to \(editor.frame.minY)")
    }

    /// Typing makes the last task longer than the card has room for: its end stays in view.
    func testTypingALongLastTaskKeepsItsEndInView() {
        let app = launch("last-task")
        XCTAssertTrue(app.staticTexts[last].waitForExistence(timeout: 5))
        app.staticTexts[last].tap()
        let editor = app.textViews["task-editor-lt-last"].firstMatch
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3) && keyboard.waitForExistence(timeout: 3))
        let before = editor.frame.height
        let more = " and bring it to the neighbours before the shop closes, then ask them for the spare key and the ladder"
        editor.typeText(more)
        sleep(1)
        assertStandsStill(editor)
        XCTAssertGreaterThan(editor.frame.height, before * 2, "The editor must grow with the text")
        XCTAssertLessThanOrEqual(editor.frame.maxY, app.scrollViews.firstMatch.frame.maxY + 1, "The end must not be below the card's edge")
        XCTAssertLessThanOrEqual(editor.frame.maxY, keyboard.frame.minY + 1, "The end must stay above the keyboard")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "A long last task being typed"
        shot.lifetime = .keepAlways
        add(shot)
        app.typeText("\n")
        // Not app.staticTexts[...]: that takes 128 characters at most.
        let whole = app.staticTexts.matching(NSPredicate(format: "label == %@", last + more)).firstMatch
        XCTAssertTrue(whole.waitForExistence(timeout: 3), "Every character is kept")
    }

    /// The "moved to Future" card takes room from the list: tapping a task still must not move its text.
    func testTappingATaskKeepsItInPlaceWithTheCard() {
        let app = launch("sync-notice-lvl0")
        let task = app.staticTexts["Write the iOS scaffold"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        let before = task.frame.minY
        task.tap()
        let editor = app.textViews["task-editor-m1"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        sleep(1)
        XCTAssertLessThanOrEqual(abs(editor.frame.minY - before), 5, "Editing moved the text from \(before) to \(editor.frame.minY)")
    }
}
