import AppKit
import HQKit
import SwiftUI

/// Corner radii. Nested corners are concentric.
nonisolated enum Radius {
    static var chip: CGFloat { 6 * Zoom.factor }
    static var control: CGFloat { 8 * Zoom.factor }
    static var row: CGFloat { 8 * Zoom.factor }
    /// A team's tray around its rows, a step rounder than a row.
    static var tray: CGFloat { row + 2 }
    /// A story's card in the outline, two steps rounder than a row.
    static var storyCard: CGFloat { row + 4 }
    /// Raised cards; rows inside them sit `Space.sm` in, so their 8 is concentric.
    static var card: CGFloat { 16 * Zoom.factor }
    /// A section's symbol tile; a row's kind tile takes `chip`.
    static var tile: CGFloat { 7 * Zoom.factor }
    static var quickOpen: CGFloat { 26 * Zoom.factor }
}

/// The spacing scale. Every padding, spacing, and size sits on a 4 pt grid.
///   APP_GRID=1 HQ     draw the grid, margins, and probes over the window
/// Snapshot mode also writes <page>-<mode>-layout.json, which tools/shots.sh layout checks.
/// View › Zoom: every size scales with it (text, rows, faces, spacing). 1 is HQ as designed.
nonisolated enum Zoom {
    /// Set by the app on the main thread before views read it.
    nonisolated(unsafe) static var factor: CGFloat = 1
    static let steps: [CGFloat] = [0.85, 1, 1.15, 1.3, 1.5]

    /// Native controls follow the zoom a size at a time.
    static func controlSize(_ zoom: CGFloat) -> ControlSize { zoom >= 1.3 ? .large : zoom < 1 ? .small : .regular }
}

nonisolated enum Space {
    static var xs: CGFloat { 4 * Zoom.factor }
    static var sm: CGFloat { 8 * Zoom.factor }
    static var md: CGFloat { 12 * Zoom.factor }
    static var lg: CGFloat { 16 * Zoom.factor }
    static var xl: CGFloat { 20 * Zoom.factor }
    static var xxl: CGFloat { 24 * Zoom.factor }
    static var section: CGFloat { 32 * Zoom.factor }
}
