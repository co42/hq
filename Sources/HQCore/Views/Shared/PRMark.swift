import AppKit
import HQKit
import SwiftUI

/// A PR's one glyph at the end of its chip (T-945): its checks while they run or failed, else its review as a seal
/// (waiting, orange when it waits for the user, approved, changes requested); a draft's dashed circle. Its tooltip gives both.
struct PRMark: View {
    let item: GitHubItem
    @Environment(AppModel.self) private var model

    var body: some View {
        if let mark = Self.mark(model.standing(item)) {
            let details = model.prDetails(item)
            mark.icon.image(Metric.iconRow)
                .foregroundStyle(Color(nsColor: mark.color))
                .frame(width: Metric.glyphSlot)
                .help(details)
        }
    }

    /// Its glyph and color, for SwiftUI and the cards' AppKit drawing alike. Merged, closed and issues have none.
    static func mark(_ standing: PRStanding) -> (icon: KitIcon, color: NSColor)? {
        let item = standing.item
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
        return seal(standing.seal)
    }

    /// Its review as a seal, on its chip and at the start of its row's pill (`PRStanding.seal`).
    static func seal(_ seal: PRStanding.Seal) -> (icon: KitIcon, color: NSColor) {
        switch seal {
        case .waitsForYou: (.reviewWaiting, Ink.attention.mark.ns)
        case .waiting: (.reviewWaiting, Ink.secondaryText.ns)
        case .approved: (.reviewApproved, Ink.success.mark.ns)
        case .changesRequested: (.reviewChanges, Ink.danger.mark.ns)
        }
    }
}
