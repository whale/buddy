import XCTest

// Field-report regression drives (2026-07-10 round 2). Each test MEASURES the
// behavior on a real simulator — frames, keyboard geometry, scroll movement —
// per RULE 4 (see it, don't infer it).
final class BuddyFieldReportUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(fixture: String, extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiFixture", fixture] + extraArgs
        app.launch()
        return app
    }

    /// R2-1: tapping a task to edit must keep the text exactly where it was —
    /// the editor swap may not move the first line vertically.
    func testEditSwapKeepsTextInPlace() throws {
        let app = launch(fixture: "lvl0")
        let task = app.staticTexts["Write the iOS scaffold"]
        XCTAssertTrue(task.waitForExistence(timeout: 3))
        let beforeY = task.frame.minY

        let beforeH = task.frame.height
        task.tap()
        let editor = app.descendants(matching: .any)["task-editor-m1"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        // Give any (unwanted) relayout a beat to happen, then measure.
        sleep(1)
        let afterY = editor.frame.minY
        // Tolerance is 5pt because XCUI reports the text view's ACCESSIBILITY frame,
        // whose line box is ~2.3pt taller than SwiftUI Text — the GLYPHS are pixel-
        // identical (verified by screenshot diff: 0.0pt band delta, 2026-07-10).
        // The original bug measured 15.6pt here; this still catches that class.
        XCTAssertLessThanOrEqual(abs(afterY - beforeY), 5.0,
            "Editing must not move the text (text y=\(beforeY) h=\(beforeH); editor y=\(afterY) h=\(editor.frame.height))")
    }

    /// R2-3: editing a row low in the list must reveal it ABOVE the keyboard.
    func testEditingLowRowStaysAboveKeyboard() throws {
        let app = launch(fixture: "lvl2")   // 6 active rows — the last is near the bottom
        let target = app.staticTexts["Design the settings screen"]   // lowest active row in alarmTasks
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        target.tap()

        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3), "Keyboard should rise")
        sleep(1)   // let any reveal animation settle
        let editor = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH 'task-editor'")).firstMatch
        XCTAssertTrue(editor.exists, "An inline editor should be active")
        let editorBottom = editor.frame.maxY
        let keyboardTop = keyboard.frame.minY
        XCTAssertLessThanOrEqual(editorBottom, keyboardTop + 1,
            "Edited row must be visible above the keyboard (editor bottom \(editorBottom) vs keyboard top \(keyboardTop))")
    }

    /// RULE 4 experiment: with the row swipe gesture stripped (-noSwipe), does the
    /// Future ScrollView scroll at all? Separates gesture-conflict from structure.
    func testFutureScrollsWithoutSwipeGesture() throws {
        let app = launch(fixture: "future-long", extraArgs: ["-noSwipe"])
        let first = app.staticTexts["Future item 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let beforeY = first.frame.minY
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let end = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.05, thenDragTo: end)
        sleep(1)
        let afterY = first.exists ? first.frame.minY : -9999
        XCTAssertLessThan(afterY, beforeY - 60, "no-gesture scroll also failed (structural): \(beforeY) → \(afterY)")
    }

    /// Swipe-open a Future row and TAP a tray action — the tap must FIRE, not
    /// close the row (regression 2026-07-10: the pan overlay didn't slide with
    /// the content, covered the revealed tray, and swallowed every action tap).
    func testSwipeActionButtonFires() throws {
        let app = launch(fixture: "future-long")
        let row = app.staticTexts["Future item 1"]    // oldest-parked → rendered on top (Future is oldest-first)
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        // Real horizontal swipe left on the row to reveal the tray.
        // In points, like testSlowFirstSwipeOpensTray: a share of the row's text was only 68pt here,
        // too close to the ~59pt that opens the tray, so the row sometimes sprang back.
        let screen = app.windows.firstMatch
        let start = screen.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.frame.width - 64, dy: row.frame.midY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -150, dy: 0)))
        sleep(1)
        // Tap the "plus" (send to today) action in the revealed tray.
        let plus = app.buttons.matching(NSPredicate(format: "label == 'plus' OR identifier == 'swipe-plus'")).firstMatch
        if plus.exists {
            plus.tap()
        } else {
            // Fallback: tap where the tray's first action sits (right edge of the row).
            row.coordinate(withNormalizedOffset: CGVector(dx: 1.15, dy: 0.5)).tap()
        }
        sleep(1)
        XCTAssertTrue(app.staticTexts["Sent to today!"].waitForExistence(timeout: 2),
            "Tapping the revealed + action must send the row to today (tap was swallowed)")
    }

    /// R3-1: a SLOW first swipe must open the tray in ONE pull. (The direction
    /// check used pan velocity, which is noisy on a slow pull — the recognizer
    /// bailed, the row rubber-banded, and only the second pull worked.)
    func testSlowFirstSwipeOpensTray() throws {
        let app = launch(fixture: "future-long")
        let row = app.staticTexts["Future item 1"]    // oldest-parked → rendered on top (Future is oldest-first)
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        // MODEST pull: 80pt of finger travel — comfortably past the ~59pt open
        // threshold, but NOT past it if translation is measured against the row
        // that moves with the finger (that feedback halves the effective travel:
        // the row lagged the finger and sprang back — the "bounce, works on the
        // second pull" report). Slight thumb-arc diagonal for realism.
        // In points from the right edge, where a thumb starts: the row's own frame is only
        // its text, which shrinks as the list grows, so a share of it is no fixed distance.
        let screen = app.windows.firstMatch
        let start = screen.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.frame.width - 64, dy: row.frame.midY - 10))
        let end = start.withOffset(CGVector(dx: -80, dy: 20))
        start.press(forDuration: 0.4, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        sleep(1)
        let plus = app.buttons["swipe-plus"].firstMatch
        XCTAssertTrue(plus.exists && plus.isHittable,
            "One slow pull must reveal a tappable tray (first-swipe bounce regression)")
        // The button is there behind a closed row too. Only an open tray lets the tap through.
        plus.tap()
        XCTAssertTrue(app.staticTexts["Sent to today!"].waitForExistence(timeout: 2),
            "The tray must still be open after one slow pull (first-swipe bounce regression)")
    }

    /// R2-5: the Future list must scroll when it is longer than the panel.
    func testFutureListScrolls() throws {
        let app = launch(fixture: "future-long")
        let first = app.staticTexts["Future item 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let beforeY = first.frame.minY

        // Real vertical drag on the sheet body (not on a control).
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let end = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.05, thenDragTo: end)
        sleep(1)

        let afterY = first.exists ? first.frame.minY : -9999   // scrolled offscreen also counts
        XCTAssertLessThan(afterY, beforeY - 60,
            "Future list did not scroll (row 1 y \(beforeY) → \(afterY))")
    }

    /// R3-2 evidence pass: tap the Add row while an external recording captures
    /// the insert + keyboard + focus choreography for frame analysis.
    func testAddTaskRecordingPass() throws {
        let app = launch(fixture: "lvl0")
        let add = app.staticTexts["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        sleep(2)                 // settle frames before the tap
        add.tap()
        sleep(3)                 // capture the full add + keyboard sequence
        let editor = app.textViews.matching(NSPredicate(format: "identifier BEGINSWITH 'task-editor'")).firstMatch
        XCTAssertTrue(editor.exists)
        app.typeText("Hello")
        sleep(2)
        app.keyboards.buttons["done"].firstMatch.exists ? app.keyboards.buttons["done"].tap() : app.typeText("\n")
        sleep(2)
    }

    /// R2-4/R2-6 evidence pass: open + close both sheets slowly while an external
    /// `simctl io recordVideo` captures frames for motion review. Assertions are
    /// minimal — this test exists to produce the recording deterministically.
    func testSheetOpenCloseRecordingPass() throws {
        let app = launch(fixture: "lvl0")
        let calendar = app.buttons["chrome-calendar"]
        let gear = app.buttons["chrome-settings"]
        _ = app.staticTexts["Write the iOS scaffold"].waitForExistence(timeout: 3)
        sleep(1)
        calendar.tap()                                   // open history
        sleep(2)
        app.buttons["sheet-close"].tap()                 // close (watch for the flash here)
        sleep(2)
        gear.tap()                                       // open settings
        sleep(2)
        app.buttons["sheet-close"].tap()                 // close
        sleep(2)
        XCTAssertTrue(app.staticTexts["Write the iOS scaffold"].exists)
    }
}
