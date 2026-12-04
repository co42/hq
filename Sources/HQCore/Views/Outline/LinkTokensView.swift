import AppKit
import HQKit
import SwiftUI

/// A task's links at its card's line end, in one family (2026-11-10): a PR or an issue its state's icon, its number and,
/// for a PR, where it stands as a symbol (approved, changes requested, a draft); files, artifacts, Slack messages and web pages an icon
/// each, with a count when several. Same size, same weight, secondary: only a PR's or an issue's state colors it.
final class LinkTokensView: NSView, NSViewToolTipOwner {
    struct Token: Equatable {
        var routes: [ModalRoute]
        var icon: KitIcon?
        var tint: NSColor
        var text: String
        /// A PR's status as a symbol after its number, in its color (2026-11-10): dropped when the line is short.
        var mark: KitIcon?
        var markColor: NSColor?
        /// A line per link, whole.
        var help: String
        /// A PR's checks and review, under its title in the tooltip (T-945).
        var detail: String? = nil
        /// "+3": a click shows the menu to pick from, even for one (T-888).
        var picks = false

        /// Its tooltip, in lines read at a glance (T-429): one link's whole text wrapped, several links a cut line each.
        var tip: String {
            let lines = help.split(separator: "\n").map(String.init)
            guard lines.count > 1 else { return LineCut.wrap(help) + (detail.map { "\n" + $0 } ?? "") }
            return lines.map { LineCut.line($0, middle: routes.allSatisfy(\.isWeb)) }.joined(separator: "\n")
        }
    }

    /// A PR or an issue each, two of them, then "+3"; then a token per kind.
    static func tokens(_ routes: [ModalRoute], model: AppModel) -> [Token] {
        var tokens: [Token] = []
        let github = routes.filter { if case .github = $0 { true } else { false } }
        for route in github.prefix(2) {
            guard case .github(let url) = route else { continue }
            let item = model.githubItem(url)
            let mark = item.flatMap { PRMark.mark($0, waits: model.waitsForReview($0)) }
            tokens.append(Token(routes: [route], icon: GitHubStateIcon.icon(url, item),
                                tint: item.map(GitHubStateIcon.nsColor) ?? Ink.secondaryText.ns, text: model.shortTitle(of: route),
                                mark: mark?.icon, markColor: mark?.color,
                                help: model.title(of: route), detail: item.map(model.prDetails)))
        }
        if github.count > 2 {
            let rest = Array(github.dropFirst(2))
            tokens.append(Token(routes: rest, icon: nil, tint: Ink.secondaryText.ns, text: "+\(rest.count)",
                                help: rest.map(model.title(of:)).joined(separator: "\n"), picks: true))
        }
        let kinds: [(KitIcon, String, (ModalRoute) -> Bool)] = [
            (.file, "File", { if case .file = $0 { true } else { false } }),
            (.artifact, "Artifact", { if case .artifact = $0 { true } else { false } }),
            (.slack, "Slack", { if case .slack = $0 { true } else { false } }),
            (.link, "Web page", { if case .web = $0 { true } else { false } }),
        ]
        for (icon, kind, matches) in kinds {
            let group = routes.filter(matches)
            guard !group.isEmpty else { continue }
            tokens.append(Token(routes: group, icon: icon, tint: Ink.secondaryText.ns, text: group.count > 1 ? "\(group.count)" : "",
                                help: group.map { "\(kind): \(model.title(of: $0))" }.joined(separator: "\n")))
        }
        return tokens
    }

    private(set) var tokens: [Token] = []
    /// Without the PRs' status: the line is short.
    var compact = false { didSet { if compact != oldValue { needsDisplay = true; refreshHints() } } }
    private var frames: [NSRect] = []

    nonisolated override var isFlipped: Bool { true }

    func show(_ tokens: [Token]) {
        guard tokens != self.tokens else { return }
        self.tokens = tokens
        needsDisplay = true
        refreshHints()
    }

    private var font: NSFont { KitType.meta.nsFont }
    private var iconSide: CGFloat { Metric.glyphSlot - Space.xs }

    private func parts(_ token: Token, compact: Bool) -> (text: String, mark: KitIcon?) {
        (token.text, compact ? nil : token.mark)
    }

    private func width(_ token: Token, compact: Bool) -> CGFloat {
        let (text, mark) = parts(token, compact: compact)
        var width: CGFloat = token.icon == nil ? 0 : iconSide
        if !text.isEmpty { width += (token.icon == nil ? 0 : Space.xs) + ceil((text as NSString).size(withAttributes: [.font: font]).width) }
        if mark != nil { width += Space.xs + iconSide }
        return width
    }

    /// The tokens' width, side by side.
    func width(compact: Bool) -> CGFloat {
        guard !tokens.isEmpty else { return 0 }
        return tokens.map { width($0, compact: compact) }.reduce(0, +) + Space.md * CGFloat(tokens.count - 1)
    }

    private func layoutFrames() -> [NSRect] {
        var x: CGFloat = 0
        return tokens.map { token in
            let width = width(token, compact: compact)
            defer { x += width + Space.md }
            return NSRect(x: x, y: 0, width: width, height: bounds.height)
        }
    }

    /// The middle of the token that holds a link, in window coordinates, for the UI test.
    func windowPoint(of route: ModalRoute) -> NSPoint? {
        for (frame, token) in zip(layoutFrames(), tokens) where token.routes.contains(route) {
            return convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        }
        return nil
    }

    /// Each token as its click takes it, in this view's coordinates: their hover plates.
    var tokenFrames: [NSRect] { layoutFrames().map { $0.insetBy(dx: -Space.xs / 2, dy: 0) } }

    /// The token under a point in this view.
    func token(at point: NSPoint) -> Token? {
        for (frame, token) in zip(layoutFrames(), tokens) where frame.insetBy(dx: -Space.xs / 2, dy: 0).contains(point) { return token }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        for (frame, token) in zip(layoutFrames(), tokens) {
            var x = frame.minX
            if let icon = token.icon, let image = icon.nsImage(.row) {
                // Its box centered on its slot, in its tint.
                image.tinted(token.tint).drawCentered(in: NSRect(x: x, y: 0, width: iconSide, height: bounds.height))
                x += iconSide + Space.xs
            }
            let (text, mark) = parts(token, compact: compact)
            if !text.isEmpty {
                let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Ink.secondaryText.ns])
                let size = string.size()
                string.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
                x += ceil(size.width) + Space.xs
            }
            if let mark, let image = mark.nsImage(.row) {
                image.tinted(token.markColor ?? Ink.secondaryText.ns).drawCentered(in: NSRect(x: x - 1, y: 0, width: iconSide, height: bounds.height))
            }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshHints()
    }

    /// A tooltip over each token.
    private func refreshHints() {
        removeAllToolTips()
        frames = layoutFrames()
        for frame in frames { addToolTip(frame, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        for (frame, token) in zip(frames, tokens) where frame.contains(point) {
            return token.tip + (token.routes.count > 1 || token.picks ? "\nClick to pick one" : "\nClick to open")
        }
        return ""
    }

}
