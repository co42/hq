import HQKit
import SwiftUI

/// What people wrote on a PR or an issue since the user last looked (T-893): a speech bubble and how many, in the
/// accent; nothing when there's nothing new. Its tooltip says who wrote what, newest first.
struct NewCommentsMark: View {
    let url: String
    /// Newest last.
    let new: [GitHubItem.Activity]
    let now: Date

    /// Lines the tooltip shows, then "and 3 more".
    static let listed = 5

    var body: some View {
        HStack(spacing: Space.xs) {
            if !new.isEmpty {
                KitIcon.newComments.image(Metric.iconRow).foregroundStyle(Ink.accent)
                Text("\(new.count)").monospacedDigit().foregroundStyle(Ink.accentText).fixedSize()
            }
        }
        .kitType(.meta)
        .frame(height: Metric.glyphSlot)
        .help(new.isEmpty ? "" : Self.help(new, now: now))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(new.isEmpty ? "" : "\(new.count) new")
        .uiTestAnchor("new:\(url)")
    }

    /// "3 new", then each one newest first: "theo asked for changes 9m ago: “Split the GC job”".
    static func help(_ new: [GitHubItem.Activity], now: Date) -> String {
        let lines = new.reversed().prefix(listed).map { line($0, now: now) }
        let more = new.count - lines.count
        return (["\(new.count) new"] + lines + (more > 0 ? ["and \(more) more"] : [])).joined(separator: "\n")
    }

    static func line(_ activity: GitHubItem.Activity, now: Date) -> String {
        let what = switch activity.kind {
        case .approved: "approved"
        case .changesRequested: "asked for changes"
        case .reviewed: "reviewed"
        case .commented: "commented"
        }
        let when = now.timeIntervalSince(activity.at) < 60 ? "just now" : "\(Elapsed.short(from: activity.at, to: now)) ago"
        return LineCut.line("\(activity.author) \(what) \(when)" + (activity.text.map { ": “\($0)”" } ?? ""))
    }
}
