import AppKit
import HQKit
import SwiftUI

/// A PR's checks as one glyph (T-870): a green check disc once passed, a red x disc and how many failed, an accent ring
/// that turns while they run. Its tooltip counts them and names each failing one's CI and job.
struct ChecksGlyph: View {
    let item: GitHubItem
    /// Its failing checks, once read.
    var failing: [GitHubItem.Check]?
    /// Its tooltip, when it says more than its checks: a PR row's gives its review too (T-945).
    var help: String? = nil

    /// Failing checks the tooltip names, then "and 3 more".
    static let named = 12

    var body: some View {
        HStack(spacing: Space.xs) {
            switch item.checks {
            case .passed: KitIcon.checkPassed.image(Metric.iconRow).foregroundStyle(Ink.success.mark).frame(width: Metric.glyphSlot)
            case .failed:
                KitIcon.checkFailed.image(Metric.iconRow).foregroundStyle(Ink.danger.mark).frame(width: Metric.glyphSlot)
                if let count = item.checkCount?.failed, count > 0 {
                    Text(verbatim: "\(count)").kitType(.meta).foregroundStyle(Ink.danger.text).fixedSize()
                }
            case .running: SpinningIcon(icon: .workingRing, color: Ink.motion.mark.ns).frame(width: Metric.glyphSlot)
            case .none: EmptyView()
            }
        }
        .kitType(.meta)
        .frame(height: Metric.glyphSlot)
        // On a title line, centered on its text.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Space.xs }
        .help(help ?? Self.help(item, failing: failing))
        .uiTestAnchor("checks:\(item.url)")
    }

    /// "Checks failed: 3 of 92", "Checks running: 4 of 92", "Checks passed: 92".
    static func summary(_ item: GitHubItem) -> String {
        let count = item.checkCount
        switch item.checks {
        case .passed: return count.map { "Checks passed: \($0.total)" } ?? "Checks passed"
        case .failed: return count.map { "Checks failed: \($0.failed) of \($0.total)" } ?? "Checks failed"
        case .running: return count.map { "Checks running: \($0.running) of \($0.total)" } ?? "Checks running"
        case .none: return "No checks"
        }
    }

    /// The summary, then each failing check's CI and job, a line each.
    static func help(_ item: GitHubItem, failing: [GitHubItem.Check]?) -> String {
        guard item.checks == .failed, let failing, !failing.isEmpty else { return summary(item) }
        let lines = failing.prefix(named).map { check in LineCut.line(check.workflow.map { "\($0) · \(check.name)" } ?? check.name) }
        // Past the named ones, and past the first 100 checks GitHub sends.
        let more = max(failing.count, item.checkCount?.failed ?? 0) - lines.count
        return ([summary(item)] + lines + (more > 0 ? ["and \(more) more"] : [])).joined(separator: "\n")
    }
}
