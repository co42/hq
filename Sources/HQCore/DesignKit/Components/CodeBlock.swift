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
    /// Off in markdown that isn't selectable, as a task's description in the list (T-1068).
    @Environment(\.markdownSelectable) private var selectable

    var body: some View {
        Text(marked ?? AttributedString(text)).kitType(.code).textSelectable(selectable)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.sm)
            .padding(.trailing, copies ? Space.xxl : 0)
            .background(Ink.chipFill, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if copies {
                    Button("Copy", icon: .copy, size: Metric.iconRow) { Pasteboard.copy(text) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .padding(Space.xs)
                        .help("Copy this code")
                        .ownsItsClicks()
                }
            }
    }
}

extension View {
    /// Its text selectable, or not: a parent's on never reaches into text set off.
    @ViewBuilder
    func textSelectable(_ on: Bool) -> some View {
        if on { textSelection(.enabled) } else { textSelection(.disabled) }
    }
}

/// A value with a copy button, for paths, branches and ids.
struct CopyableValue: View {
    let label: String
    let value: String

    var body: some View {
        PropertyRow(label: label) {
            Text(value)
                .kitType(.key)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(value)
        } accessory: {
            Button("Copy \(label)", icon: .copy, size: Metric.iconRow) { Pasteboard.copy(value) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Copy the \(label.lowercased())")
        }
    }
}

/// A label in its column, then the value, then what acts on it at the trailing edge: a session's details.
struct PropertyRow<Value: View, Accessory: View>: View {
    let label: String
    @ViewBuilder let value: Value
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(label)
                .kitType(.callout)
                .foregroundStyle(.secondary)
                .frame(width: Metric.propertyLabel + Space.lg, alignment: .leading)
            value
            Spacer(minLength: Space.sm)
            accessory
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Metric.boxRow)
    }
}

extension PropertyRow where Accessory == EmptyView {
    init(label: String, @ViewBuilder value: () -> Value) {
        self.init(label: label, value: value, accessory: { EmptyView() })
    }
}
