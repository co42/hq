import AppKit
import HQKit

/// A card's sizes and what it stacks under its first line, which its height follows.
extension TaskCell {
    /// The face's slot at the line's start, every card's (2026-11-10).
    static var faceSlot: CGFloat { Metric.faceRow + Space.sm }
    /// Where the lines under the first start: after the face and the status glyph.
    static var titleX: CGFloat { faceSlot + Metric.glyphSlot + Space.sm }

    /// A card's size: a subtask's line, a top-level task's taller line, a story's header.
    enum Size { case line, root, big }

    /// Where a card's first line sits, from the card's top.
    static func lineTop(_ size: Size) -> CGFloat {
        switch size {
        case .line: (Metric.outlineRow - Metric.cardLine) / 2
        case .root: Metric.cardPadding
        // Its padding to the face, which stands out of the line by a point above and below.
        case .big: Metric.cardPadding + (Metric.faceRow - Metric.cardLine) / 2
        }
    }

    /// What a card shows, top to bottom.
    struct Stack: Equatable {
        var size = Size.line
        var reason = false
        var story = false
        var description = false

        var big: Bool { size == .big }

        /// The card's height, its description left out.
        var height: CGFloat { descriptionTop + bottom }

        /// Where the description starts, under the rest.
        var descriptionTop: CGFloat {
            var top = TaskCell.lineTop(size) + Metric.cardLine
            if reason { top += Metric.reasonLine }
            if story { top += TaskCell.progressGap + Metric.storyProgress }
            return top
        }

        /// Under the rest: a story header's padding under what's under its line, else as much as above its line.
        var bottom: CGFloat { big && (story || reason || description) ? Metric.cardPadding : TaskCell.lineTop(size) }
    }

    /// From the line to a folded story's progress: its padding, under the face that stands out of the line.
    static var progressGap: CGFloat { lineTop(.big) }

    /// `folded`: a story whose subtasks hide, or its filter on: its progress shows under its line (T-962).
    static func stack(_ model: AppModel, _ id: Int, size: Size, description: Bool, folded: Bool) -> Stack {
        Stack(size: size, reason: reason(model, id) != nil,
              story: size == .big && folded && !model.taskTree.children(of: id).isEmpty, description: description)
    }

    /// A Blocked task's reason, shown under its title; "Blocked" when no one said why.
    static func reason(_ model: AppModel, _ id: Int) -> String? {
        guard let task = model.task(id), task.blocked, task.status != .done else { return nil }
        let reason = task.blockedReason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return reason.isEmpty ? "Blocked" : reason
    }
}
