import AppKit
import HQKit
import SwiftUI

/// Where each task's card sits: a block's tray when its subtasks show, a story's folded or not, and the space above
/// each card: from the card before, the trays that close above it, and its own tray's padding. A subtask's card sits a
/// level in from its parent's, a story's own too (2026-12-03, T-991).
struct OutlinePlan: Equatable {
    /// A card's or a tray's edges: in from the outline's left, and in from the cards' right.
    struct Edges: Equatable {
        var left: CGFloat = 0
        var right: CGFloat = 0
    }

    var gaps: [Int: CGFloat] = [:]
    /// 0 for a top-level task.
    var depth: [Int: Int] = [:]
    /// Tasks whose subtasks show, and stories folded: each heads a tray, its header bare on it (a folded story's alone, T-991).
    var blocks: Set<Int> = []
    /// Stories, their header big on their tray; the list's other top-level tasks are one-line cards.
    var big: Set<Int> = []
    var cards: [Int: Edges] = [:]
    var trays: [Int: Edges] = [:]
    /// After the list's last task, the trays that close.
    var trailing: CGFloat = 0

    init() {}

    init(_ snapshot: OutlineSnapshot) {
        // A task's window: its subtasks at the top, as subtask cards; else the list's tasks, as stories.
        func tasks(_ kinds: [OutlineNode.Kind]) -> [Int] { kinds.compactMap { kind -> Int? in if case .task(let id) = kind { id } else { nil } } }
        let scoped = tasks(snapshot.children(of: nil))
        let scopes: [(tops: [Int], depth: Int)] = scoped.isEmpty ? [(tasks(snapshot.children(of: .header)), 0)] : [(scoped, 1)]
        big = snapshot.stories
        for (tops, top) in scopes {
            var pending: CGFloat = 0
            var first = true
            var lastBig = false
            func visit(_ id: Int, depth: Int, slot: Edges) {
                let kids = snapshot.children(of: .task(id)).compactMap { kind -> Int? in if case .task(let kid) = kind { kid } else { nil } }
                let block = !kids.isEmpty || (depth == 0 && big.contains(id))
                let pad = depth == 0 ? Metric.storyTrayPadding : Metric.trayPadding
                // Stories stand apart; one-line top-level cards follow each other as cards do (2026-12-01, T-864).
                let story = depth == 0 && (big.contains(id) || lastBig)
                if depth == 0 { lastBig = big.contains(id) }
                var gap = first ? 0 : story ? Metric.storyGap : Metric.taskGap
                first = false
                gap += pending
                pending = 0
                // A header sits on its tray, its own padding the card's: its content 12 pt in, as every card's (T-991).
                gaps[id] = gap
                self.depth[id] = depth
                guard block else {
                    cards[id] = slot
                    return
                }
                blocks.insert(id)
                trays[id] = slot
                cards[id] = slot
                for kid in kids { visit(kid, depth: depth + 1, slot: Edges(left: slot.left + pad + Metric.subtaskIndent, right: slot.right + pad)) }
                // Under its last subtask, its tray's padding; a folded story's tray ends with its header.
                if !kids.isEmpty { pending += pad }
            }
            for id in tops { visit(id, depth: top, slot: Edges()) }
            trailing = pending
        }
    }

    /// A task's card edges.
    func card(of id: Int) -> Edges { cards[id] ?? Edges() }

    /// A block's tray edges.
    func tray(of id: Int) -> Edges { trays[id] ?? Edges() }
}
