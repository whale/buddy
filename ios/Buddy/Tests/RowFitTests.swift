import XCTest
@testable import Buddy

final class RowFitTests: XCTestCase {
    func testTightDonezoListShrinksAddRowInsteadOfKeepingFullSize() {
        let fit = RowFit.compute(active: [], done: Array(repeating: "Finished item", count: 5),
                                 height: 190, width: 400,
                                 includesAdd: true)
        XCTAssertLessThan(fit.font, 24)
        XCTAssertEqual(fit.vpad, RowFit.padMin)
    }

    func testHardCapDoesNotReserveMissingAddRow() {
        let withAdd = RowFit.compute(active: Array(repeating: "Task", count: 6), done: [],
                                     height: 260, width: 400,
                                     includesAdd: true)
        let withoutAdd = RowFit.compute(active: Array(repeating: "Task", count: 6), done: [],
                                        height: 260, width: 400,
                                        includesAdd: false)
        XCTAssertGreaterThanOrEqual(withoutAdd.font, withAdd.font)
    }

    // MARK: rowHeights — sharing the height (2026-12-28: a last task of two lines was cut off)

    func testRowsShareTheHeightThatIsLeft() {
        // one done row, two tasks, Add
        XCTAssertEqual(RowFit.rowHeights(natural: [44, 60, 60, 68], grows: [false, true, true, true], height: 344),
                       [44, 100, 100, 100])
    }

    func testATaskOfTwoLinesKeepsBothInANearlyFullList() {
        // 82 for everyone would cut the 90 the last task needs.
        let heights = RowFit.rowHeights(natural: [47, 47, 47, 60, 60, 60, 90, 68],
                                        grows: [false, false, false, true, true, true, true, true], height: 551)
        XCTAssertEqual(heights, [47, 47, 47, 80, 80, 80, 90, 80])
        XCTAssertEqual(heights.reduce(0, +), 551, "the rows still fill the card exactly")
    }

    func testRowsKeepTheirOwnHeightWhenTheyDoNotFit() {
        let natural: [CGFloat] = [40, 60, 90, 60]   // small iPhone: taller than the card, so it scrolls
        XCTAssertEqual(RowFit.rowHeights(natural: natural, grows: [false, true, true, true], height: 200), natural)
    }

    func testNoRowIsEverShorterThanItsText() {
        let natural: [CGFloat] = [44, 60, 120, 90, 60, 150, 68]
        let grows = [false, true, true, true, true, true, true]
        for height in stride(from: CGFloat(0), through: 1200, by: 7) {
            let heights = RowFit.rowHeights(natural: natural, grows: grows, height: height)
            for (h, need) in zip(heights, natural) { XCTAssertGreaterThanOrEqual(h, need) }
            XCTAssertEqual(heights.reduce(0, +), max(height, natural.reduce(0, +)), accuracy: 0.01)
        }
    }

    func testNothingGrows() {
        XCTAssertEqual(RowFit.rowHeights(natural: [44, 44], grows: [false, false], height: 500), [44, 44])
        XCTAssertEqual(RowFit.rowHeights(natural: [], grows: [], height: 500), [])
    }
}
