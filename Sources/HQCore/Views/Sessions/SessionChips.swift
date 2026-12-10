import HQKit
import SwiftUI

/// A session's state and how long it has lasted, in one capsule (T-964): its glyph, then "Asks · 11m"; orange (red when
/// failed) and semibold when it needs the user. Cards, team rows and the session's window draw it; the full sentence and
/// since when are in its tooltip.
struct SessionStatePill: View {
    let session: SessionItem
    let now: Date
    /// In the session window's header: a step taller, its type and fill beside the model pill.
    var tall = false
    /// With how long it has lasted: false where the name would be cut, the time then in its tooltip only.
    var timed = true
    /// On a card or a team's row: a click opens its session's window, so it shows a plate under the pointer.
    var opens = false
    /// A narrow team row (T-1228): the glyph alone, its word (and, timed, the time) left for the tooltip only.
    var wordless = false

    private var needsYou: Bool { Self.needsYou(session) }
    private var tone: StatePill.Tone { Self.tone(session) }

    /// What it shows needs the user: its state, its trouble starting, or the Pinged it says; a working one with a ping keeps Working.
    static func needsYou(_ session: SessionItem) -> Bool {
        (session.isRunning && session.status.needsYou) || session.showsPinged || session.startTrouble != nil
    }

    static func tone(_ session: SessionItem) -> StatePill.Tone {
        if needsYou(session) { return session.status.state == .failed || session.startTrouble != nil ? .failed : .needsYou }
        if session.status.isNew { return .plain }
        if session.status.state == .working || session.status.state == .compacting { return .motion }
        return .quiet
    }

    /// In the window's header, a neutral capsule takes the label fill.
    private var fill: AnyShapeStyle { tall && tone.isNeutral ? AnyShapeStyle(Ink.neutralFill.color) : tone.fill }

    /// "Asks · 11m", or "Asks" untimed; just "11m" wordless, or nil wordless and untimed (the glyph alone).
    static func words(_ session: SessionItem, now: Date, timed: Bool = true, wordless: Bool = false) -> String? {
        let elapsed = Elapsed.short(from: session.stateSince, to: now)
        if wordless { return timed ? elapsed : nil }
        return timed ? "\(session.stateShort) · \(elapsed)" : session.stateShort
    }

    /// "Wants to run Bash", then "Since Wed 2 Dec at 18:20".
    static func help(_ session: SessionItem, now: Date) -> String {
        "\(session.waitReason ?? session.stateWords)\n\(RowDate.help("Since", session.stateSince, now: now))"
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            SessionGlyph(kind: session.startTrouble != nil ? .failed : session.showsPinged ? .ping : session.isRunning ? SessionGlyphKind(session.status) : .ended)
            if let words = Self.words(session, now: now, timed: timed, wordless: wordless) {
                Text(numbers: words, in: tall ? .callout : .secondary)
                    .fontWeight(needsYou ? .semibold : .medium)
                    .foregroundStyle(tone.text)
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
        }
        .padding(.leading, Space.xs)
        .padding(.trailing, wordless && !timed ? Space.xs : Space.sm)
        .frame(height: tall ? Metric.statePill + Space.xs : Metric.statePill)
        .background(fill, in: Capsule())
        .hoverPlate(.capsule, over: true, shown: opens)
        .fixedSize()
        .help(Self.help(session, now: now) + (opens ? "\nClick to open its window" : ""))
    }
}

/// A running session's model, effort and context on a pill, "Opus VH · 442k", the whole of it on hover (T-446, T-475).
struct ModelChip: View {
    let session: SessionItem
    /// Beside the session window's state pill: its height and type.
    var tall = false
    /// Absent where a card is drawn alone (a drag's image): no version line there.
    @Environment(AppModel.self) private var model: AppModel?

    var body: some View {
        if session.isRunning, let line = session.modelLine {
            let help = [session.modelHelp ?? line, session.claudeVersionLine(installed: model?.runtime.installedClaude)].compactMap(\.self).joined(separator: "\n")
            Group {
                if tall {
                    Text(numbers: line, in: .callout)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, Space.sm)
                        .frame(height: Metric.statePill + Space.xs)
                        .background(Ink.neutralFill, in: Capsule())
                } else {
                    FactChip(text: line)
                }
            }
            .fixedSize()
            .help(help)
        }
    }
}
