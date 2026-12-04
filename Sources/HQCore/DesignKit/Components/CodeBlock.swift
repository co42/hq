import AppKit
import HQKit
import SwiftUI

/// Monospaced text on a quiet block: tool input, commands, code in markdown. With `copies`,
/// a Copy button sits in its top trailing corner.
struct CodeBlock: View {
    let text: String
    /// The text with find's matches marked (T-922).
    var marked: AttributedString?
    var copies = false

    var body: some View {
        Text(marked ?? AttributedString(text))
            .kitType(.code)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.sm)
            .padding(.trailing, copies ? Space.xxl : 0)
            .background(Ink.chipFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if copies {
                    Button("Copy", icon: .copy, size: Metric.iconRow) { Pasteboard.copy(text) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .padding(Space.xs)
                        .help("Copy this code")
                        .ownsItsClicks()
                }
            }
    }
}

/// A value with a copy button, for paths, branches and ids.
struct CopyableValue: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(label)
                .kitType(.callout)
                .foregroundStyle(.secondary)
                .frame(width: Metric.propertyLabel + Space.lg, alignment: .leading)
            Text(value)
                .kitType(.key)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(value)
            Spacer(minLength: Space.sm)
            Button("Copy \(label)", icon: .copy, size: Metric.iconRow) { Pasteboard.copy(value) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Copy the \(label.lowercased())")
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Metric.boxRow)
    }
}

/// A detail whose value acts, in the label column of `CopyableValue`: a session's role, who started it.
struct DetailRow<Value: View>: View {
    let label: String
    @ViewBuilder let value: Value

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(label)
                .kitType(.callout)
                .foregroundStyle(.secondary)
                .frame(width: Metric.propertyLabel + Space.lg, alignment: .leading)
            value
            Spacer(minLength: Space.sm)
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Metric.boxRow)
    }
}
