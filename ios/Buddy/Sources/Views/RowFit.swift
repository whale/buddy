import SwiftUI
import UIKit

// MARK: - Adaptive row fitting (matches the Mac's fitWrap engine)
// Fit up to 6 (possibly multi-line) active rows in the fixed list column with NO scroll.
// ONE uniform font for the whole list — the largest at which every row's REAL wrapped
// text fits. Two stages: compress vertical padding first (barely noticeable), THEN shrink
// font, down to a legibility floor. Scroll only as a last resort when even floor + min
// padding overflows — never clip, never illegible.
//
// Clip-safety: we pick the largest (font, pad) whose NATURAL wrapped height ≤ available
// height, then flex-fill the rows. Filled rows are always ≥ natural, so text never clips.
enum RowFit {
    struct Result: Equatable { var font: CGFloat; var vpad: CGFloat; var scroll: Bool }

    static let padMax: CGFloat = 16, padMin: CGFloat = 8
    static let addBottomExtra: CGFloat = 8

    static func doneFont(for font: CGFloat) -> CGFloat {
        max(11, min(15, font - 9))
    }

    static func donePad(for vpad: CGFloat) -> CGFloat {
        max(6, min(16, vpad - 2))
    }

    /// - active: the active task texts (the big, possibly multi-line rows).
    /// - done: compact Donezo texts sitting above. They still participate in the fit
    ///   so a done-heavy list shrinks as one visual system instead of staying fixed.
    /// - height/width: the list card's available size. width is the card width (gutters removed inside).
    /// - ceil/floor: font ceiling & legibility floor (main view 24, morning 22).
    static func compute(active: [String], done: [String] = [], height H: CGFloat, width cardW: CGFloat,
                        includesAdd: Bool = true, boss: Bool = false,
                        ceil: CGFloat = 24, floor: CGFloat = 16) -> Result {
        guard H > 0, cardW > 0 else { return Result(font: ceil, vpad: padMax, scroll: false) }
        let innerW = max(40, cardW - 64)                 // 32pt gutter each side
        let avail = H
        let n = CGFloat(active.count)
        let doneN = CGFloat(done.count)

        func naturalTotal(_ f: CGFloat, _ p: CGFloat) -> CGFloat {
            guard let uf = UIFont(name: "Geist-Medium", size: f) else { return .greatestFiniteMagnitude }
            let para = NSMutableParagraphStyle(); para.lineSpacing = 2
            var sum: CGFloat = 0
            let doneF = doneFont(for: f)
            let doneP = donePad(for: p)
            let doneUF = UIFont(name: "Geist-Regular", size: doneF) ?? .systemFont(ofSize: doneF)
            let doneWordUF = UIFont(name: "Geist-SemiBold", size: doneF) ?? .boldSystemFont(ofSize: doneF)
            for t in done {
                let labelW: CGFloat = 74
                let textW = max(40, innerW - labelW - 30)
                let s = t.isEmpty ? "Untitled" : t
                let r = NSAttributedString(string: s, attributes: [.font: doneUF])
                    .boundingRect(with: CGSize(width: textW, height: .greatestFiniteMagnitude),
                                  options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                let wordH = doneWordUF.lineHeight
                sum += max(r.height.rounded(.up), wordH) + 2 * doneP
            }
            for t in active {
                let s = t.isEmpty ? "Untitled" : t
                let r = NSAttributedString(string: s, attributes: [.font: uf, .paragraphStyle: para])
                    .boundingRect(with: CGSize(width: innerW, height: .greatestFiniteMagnitude),
                                  options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                sum += r.height.rounded(.up) + 2 * p
            }
            if includesAdd {
                sum += uf.lineHeight + 2 * p + addBottomExtra  // the "Add +" row (one line) with extra bottom air
            }
            if boss {
                // Fixed-height Boss Mode row: a 15pt title + a 14pt subtitle (budget 2 lines — it
                // wraps on narrow widths) + 12pt padding top/bottom. Doesn't shrink with the fit.
                let titleUF = UIFont(name: "Geist-Medium", size: 15) ?? .systemFont(ofSize: 15)
                let subUF = UIFont(name: "Geist-Regular", size: 14) ?? .systemFont(ofSize: 14)
                sum += titleUF.lineHeight + 2 + subUF.lineHeight * 2 + 24
            }
            let visibleRows = doneN + n + (includesAdd ? 1 : 0) + (boss ? 1 : 0)
            sum += max(0, visibleRows - 1) * 1   // hairline dividers between visible rows
            return sum + 4                      // safety epsilon vs SwiftUI's own line metrics
        }

        if naturalTotal(ceil, padMax) <= avail { return Result(font: ceil, vpad: padMax, scroll: false) }
        var p = padMax
        while p > padMin { p -= 1; if naturalTotal(ceil, p) <= avail { return Result(font: ceil, vpad: p, scroll: false) } }
        var f = ceil
        while f > floor { f -= 0.5; if naturalTotal(f, padMin) <= avail { return Result(font: f, vpad: padMin, scroll: false) } }
        return Result(font: floor, vpad: padMin, scroll: true)   // last resort
    }
}

// MARK: - Sharing the height (the Mac's `flex: 1 1 0`)
extension RowFit {
    /// Rows that grow (active tasks, Add) share what the others leave, equally. One whose own text needs
    /// more than its share keeps what it needs, and the rest share again. When even that doesn't fit,
    /// every row keeps its own height and the list is taller than `height`: it scrolls.
    static func rowHeights(natural: [CGFloat], grows: [Bool], height: CGFloat) -> [CGFloat] {
        var heights = natural
        var sharing = natural.indices.filter { grows[$0] }
        while !sharing.isEmpty {
            let taken: CGFloat = natural.indices.filter { !sharing.contains($0) }.reduce(0) { $0 + natural[$1] }
            let share = (height - taken) / CGFloat(sharing.count)
            let fitting = sharing.filter { natural[$0] <= share }
            if fitting.count == sharing.count {
                for i in sharing { heights[i] = share }
                break
            }
            sharing = fitting
        }
        return heights
    }
}

/// Today's rows, top to bottom, at least `height` tall. A VStack can't do this: it offers every growing
/// row the same height, and a Text that is offered too little cuts its last lines off instead of asking
/// for more (the last task was cut off, 2026-12-28).
struct RowColumn: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: heights(subviews, width: width).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (row, h) in zip(subviews, heights(subviews, width: bounds.width)) {
            row.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                      proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h
        }
    }

    private func heights(_ rows: Subviews, width: CGFloat) -> [CGFloat] {
        RowFit.rowHeights(natural: rows.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height },
                          grows: rows.map { $0[GrowsKey.self] }, height: height)
    }

    fileprivate struct GrowsKey: LayoutValueKey { static let defaultValue = false }
}

extension View {
    /// In a RowColumn: this row shares the height that is left.
    func growsInColumn(_ grows: Bool = true) -> some View { layoutValue(key: RowColumn.GrowsKey.self, value: grows) }
}
