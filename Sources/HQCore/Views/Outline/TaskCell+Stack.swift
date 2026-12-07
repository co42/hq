import AppKit
import HQKit

/// A card's sizes and what it stacks under its first line, which its height follows.
extension TaskCell {
    /// The face's slot at the line's start, every card's (2026-11-10), a top-level task's face larger.
    static func faceSlot(_ size: Size) -> CGFloat { face(size) + Space.sm }
    static func face(_ size: Size) -> CGFloat { size == .root ? Metric.faceRoot : Metric.faceRow }
    /// Where the lines under the first start: after the face and the status glyph.
    static func titleX(_ size: Size) -> CGFloat { faceSlot(size) + Metric.glyphSlot + Space.sm }

    /// A card's size: a subtask's line, or a top-level task's two-line header (2026-12-07, Co).
    enum Size { case line, root }

    /// Where a card's first line sits, from the card's top: a header's two lines centered on it.
    static func lineTop(_ size: Size) -> CGFloat {
        switch size {
        case .line: (Metric.outlineRow - Metric.cardLine) / 2
        case .root: (Metric.rootHeader - Metric.cardLine - Space.xs - Metric.chipHeight) / 2
        }
    }

    /// A header's second line, from the card's top.
    static var secondLineTop: CGFloat { lineTop(.root) + Metric.cardLine + Space.xs }

    /// What a card shows, top to bottom.
    struct Stack: Equatable {
        var size = Size.line
        /// A subtask's Blocked reason, under its title; a header's is on its second line.
        var reason = false
        var description = false

        /// The card's height, its description left out.
        var height: CGFloat { descriptionTop + bottom }

        /// Where the description starts, under the rest.
        var descriptionTop: CGFloat {
            if size == .root { return Metric.rootHeader }
            return TaskCell.lineTop(size) + Metric.cardLine + (reason ? Metric.reasonLine : 0)
        }

        /// Under the rest: a header's padding under its description, else as much as above its line.
        var bottom: CGFloat { size == .root ? (description ? Metric.cardPadding : 0) : TaskCell.lineTop(size) }
    }

    static func stack(_ model: AppModel, _ id: Int, size: Size, description: Bool) -> Stack {
        Stack(size: size, reason: size == .line && reason(model, id) != nil, description: description)
    }

    /// A Blocked task's reason; "Blocked" when no one said why.
    static func reason(_ model: AppModel, _ id: Int) -> String? {
        guard let task = model.task(id), task.blocked, task.status != .done else { return nil }
        let reason = task.blockedReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return reason.isEmpty ? "Blocked" : reason
    }

    /// The columns at a line's end its siblings share, so they line up: a progress column when one has subtasks, a blocked
    /// column when one has a blocked task under it or is blocked by another.
    struct Columns: Equatable {
        var meter = false
        var blocked = false
    }
}
