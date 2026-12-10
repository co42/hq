import AppKit
import HQKit
import SwiftUI

/// Lays out views left to right, wrapping to the next line.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = Self.lines(subviews.map { Self.size(of: $0, within: width) }, width: width, spacing: spacing)
        return CGSize(width: min(frames.map(\.maxX).max() ?? 0, width), height: frames.map(\.maxY).max() ?? 0)
    }

    /// The lines it was measured with, from the width proposed: SwiftUI rounds the bounds to the pixel, and the widest
    /// line's last chip would drop onto a line under it that its height doesn't count (T-451).
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = proposal.width ?? bounds.width
        let frames = Self.lines(subviews.map { Self.size(of: $0, within: width) }, width: width, spacing: spacing)
        // What follows it would sit over its last line.
        if let bottom = frames.map(\.maxY).max(), bottom > bounds.height + 1 {
            let line = "flow: \(frames.count) chips placed \(Int(bottom)) pt tall in \(Int(bounds.height)) pt, \(Int(width)) wide"
            MainActor.assumeIsolated { AppLog.write(line, to: "outline.log") }
        }
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    /// Its center is its first line's: what sits beside a wrapped list lines up with its first chips.
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard guide == .center else { return nil }
        let width = proposal.width ?? bounds.width
        let frames = Self.lines(subviews.map { Self.size(of: $0, within: width) }, width: width, spacing: spacing)
        guard let line = frames.filter({ $0.minY == 0 }).map(\.maxY).max() else { return nil }
        return bounds.minY + line / 2
    }

    /// Each view's frame, left to right, a new line when the next doesn't fit.
    static func lines(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return sizes.map { size in
            if x > 0 && x + size.width > width { x = 0; y += line + spacing; line = 0 }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            line = max(line, size.height)
            return frame
        }
    }

    /// A chip's own width, or the row's when it's wider: then it truncates.
    private static func size(of view: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
    }
}
