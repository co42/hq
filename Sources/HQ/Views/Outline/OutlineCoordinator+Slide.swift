import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    /// The window shows on screen: a locked screen or a covered window runs no AppKit animation, which would leave the rows
    /// off their place (T-534), so its rows change at once.
    var onScreen: Bool { outline?.window?.occlusionState.contains(.visible) == true }

    /// A row change AppKit animates. The rows are watched until they land: AppKit's completion handlers don't wait for a
    /// table's rows, and on a slow main thread its slide lasts longer than `rowsSeconds` (T-514).
    func slide() {
        sliding += 1
        guard landingWatch == nil else { return }
        landingWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Motion.rowsSeconds))
            var last: [NSRect] = []
            var looked = Date.now
            var stalled: TimeInterval = 0
            let deadline = Date.now.addingTimeInterval(2)
            // Landed: every row view on its row, or holding still off it between two looks AppKit had its turn between:
            // a stalled main thread or a window off screen holds its slide too (T-954).
            while let outline = self?.outline, Date.now < deadline, !outline.rowsInPlace {
                let frames = outline.rowViewFrames
                let gap = Date.now.timeIntervalSince(looked)
                if frames == last, gap < 0.1, self?.onScreen == true { break }
                stalled = max(stalled, gap)
                last = frames
                looked = .now
                try? await Task.sleep(for: .milliseconds(50))
            }
            self?.slideLanded(stalled: stalled)
        }
    }

    /// Once the rows land, the cards are placed again and each must be on its row. Rows off it get another look before
    /// anything changes them, then are put back; logged with what moved them (T-503, T-954).
    private func slideLanded(stalled: TimeInterval) {
        guard let outline else { return endSlide() }
        // Cells placed while their rows slid sit where those rows were then: they take their places again.
        outline.placeCards()
        let broken = outline.brokenRows()
        guard !broken.isEmpty else { return endSlide() }
        let context = "after \(slideChanges.joined(separator: ", ")); stalled \(Int(stalled * 1000)) ms\(onScreen ? "" : ", off screen")"
        landingWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            self?.relook(broken, context)
        }
    }

    /// Rows found off their place, looked at again: landed late, or put back.
    private func relook(_ broken: [String], _ context: String) {
        guard let outline else { return endSlide() }
        var outcome = "landed late"
        if !outline.brokenRows().isEmpty {
            let selection = captureSelection()
            Motion.appKit(still: true) { outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows)) }
            outline.placeCards()
            outcome = "put back"
            if !outline.brokenRows().isEmpty {
                outline.reloadData()
                expandAll()
                if let selection { restore(selection) }
                outline.placeCards()
                outcome = outline.brokenRows().isEmpty ? "reloaded" : "still off"
            }
        }
        AppLog.write("outline: rows off their place \(context): \(broken.prefix(2).joined(separator: "; ")); \(outcome)", to: "outline.log")
        endSlide()
    }

    /// The rows hold still: what changed meanwhile comes in now.
    private func endSlide() {
        landingWatch = nil
        sliding = 0
        outline?.dropUntrackedRows()
        slideChanges = []
        if refreshAfterSlide {
            refreshAfterSlide = false
            refresh()
        }
    }

    /// Rows in and out by key, for that log: "rows +T-943 −T-12", "rows moved".
    static func rowChange(added: Set<OutlineNode.Kind>, gone: Set<OutlineNode.Kind>) -> String {
        func keys(_ kinds: Set<OutlineNode.Kind>, _ sign: String) -> [String] {
            kinds.compactMap { kind -> Int? in if case .task(let id) = kind { id } else { nil } }.sorted().prefix(3).map { "\(sign)T-\($0)" }
        }
        let keys = keys(added, "+") + keys(gone, "−")
        return keys.isEmpty ? "rows moved" : "rows " + keys.joined(separator: " ")
    }

    func noteSlideChange(_ change: String) {
        guard slideChanges.last != change, slideChanges.count < 6 else { return }
        slideChanges.append(change)
    }
}
