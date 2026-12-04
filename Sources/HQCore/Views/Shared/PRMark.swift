import AppKit
import HQKit
import SwiftUI

/// A PR's one glyph at the end of its chip (T-945): its checks while they run or failed, else its review as a seal
/// (waiting, orange when it waits for the user, approved, changes requested); a draft's dashed circle. Its tooltip gives both.
struct PRMark: View {
    let item: GitHubItem
    @Environment(AppModel.self) private var model

    var body: some View {
        if let mark = Self.mark(item, waits: model.waitsForReview(item)) {
            let details = model.prDetails(item)
            mark.icon.image(Metric.iconRow)
                .foregroundStyle(Color(nsColor: mark.color))
                .frame(width: Metric.glyphSlot)
                .help(details)
        }
    }

    /// Its glyph and color, for SwiftUI and the cards' AppKit drawing alike. Merged, closed and issues have none.
    static func mark(_ item: GitHubItem, waits: Bool) -> (icon: KitIcon, color: NSColor)? {
        guard item.kind == .pullRequest else { return nil }
        switch item.state {
        case .merged, .closed: return nil
        case .draft: return (.pending, Ink.secondaryText.ns)
        case .open: break
        }
        switch item.checks {
        case .running: return (.workingRing, Ink.motion.mark.ns)
        case .failed: return (.checkFailed, Ink.danger.mark.ns)
        case .passed, .none: break
        }
        return seal(item, waits: waits)
    }

    /// Its review as a seal, on its chip and at the start of its row's pill: orange while it waits for the user; on one
    /// they review, as its pill says it (approved, they asked for changes, reviewed).
    static func seal(_ item: GitHubItem, waits: Bool) -> (icon: KitIcon, color: NSColor) {
        if waits { return (.reviewWaiting, Ink.attention.mark.ns) }
        if item.reviewRequested || item.reviewedByMe {
            if item.myReview == .approved || item.review == .approved { return (.reviewApproved, Ink.success.mark.ns) }
            if item.myReview == .changesRequested { return (.reviewChanges, Ink.danger.mark.ns) }
            return (.reviewWaiting, Ink.secondaryText.ns)
        }
        switch item.review {
        case .changesRequested: return (.reviewChanges, Ink.danger.mark.ns)
        case .approved: return (.reviewApproved, Ink.success.mark.ns)
        case .required, .none: return (.reviewWaiting, Ink.secondaryText.ns)
        }
    }
}
