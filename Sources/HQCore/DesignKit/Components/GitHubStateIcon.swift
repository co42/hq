import AppKit
import HQKit
import SwiftUI

/// A PR's or an issue's state: its symbol, quiet but violet once merged; its kind until GitHub brings it.
struct GitHubStateIcon: View {
    let url: String
    let item: GitHubItem?

    init(item: GitHubItem) {
        self.init(url: item.url, item: item)
    }

    init(url: String, item: GitHubItem?) {
        self.url = url
        self.item = item
    }

    var body: some View {
        Self.icon(url, item).image
            .foregroundStyle(item.map(Self.color) ?? AnyShapeStyle(.secondary))
            .frame(width: Metric.glyphSlot, height: Metric.glyphSlot)
    }

    /// Its kind tile: the state's symbol, on violet once merged.
    static func tile(_ item: GitHubItem) -> some View {
        tile(url: item.url, item: item)
    }

    static func tile(url: String, item: GitHubItem?) -> some View {
        KindTile(icon: icon(url, item), tint: item.flatMap(tint))
    }

    /// Its state's symbol, or its kind's from the address before GitHub brings it.
    static func icon(_ url: String, _ item: GitHubItem?) -> KitIcon {
        item.map(KitIcon.github) ?? (isIssue(url, item) ? .issue : .pullRequest)
    }

    static func isIssue(_ url: String, _ item: GitHubItem?) -> Bool {
        item.map { $0.kind == .issue } ?? (ItemLine.github(url)?.kind == "Issue")
    }

    /// Its tile's color: merged alone has one; open, draft and closed are neutral (T-1005).
    static func tint(_ item: GitHubItem) -> Color? {
        item.state == .merged ? Ink.merged.mark : nil
    }

    static func color(_ item: GitHubItem) -> AnyShapeStyle {
        switch item.state {
        case .open, .draft, .closed: AnyShapeStyle(.secondary)
        case .merged: AnyShapeStyle(Ink.merged.mark)
        }
    }

    /// Its state's color, for AppKit drawings.
    static func nsColor(_ item: GitHubItem) -> NSColor {
        switch item.state {
        case .open, .draft, .closed: Ink.secondaryTextNS
        case .merged: Ink.merged.markNS
        }
    }

    /// Where a PR stands, in a word or two and its color, so a task's card says it (T-393): merged, closed, a draft,
    /// checks failed, changes requested, approved, or in review. An issue only once closed.
    static func status(_ item: GitHubItem) -> (word: String, color: NSColor)? {
        switch item.state {
        case .merged: return ("Merged", Ink.merged.textNS)
        case .closed: return ("Closed", Ink.secondaryTextNS)
        case .draft: return item.kind == .pullRequest ? ("Draft", Ink.secondaryTextNS) : nil
        case .open:
            guard item.kind == .pullRequest else { return nil }
            if item.checks == .failed { return ("Checks failed", Ink.failedTextNS) }
            switch item.review {
            case .changesRequested: return ("Changes requested", Ink.failedTextNS)
            case .approved: return ("Approved", Ink.textNS)
            default: return ("In review", Ink.secondaryTextNS)
            }
        }
    }
}
