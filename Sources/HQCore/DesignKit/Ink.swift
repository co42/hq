import AppKit
import HQKit
import SwiftUI

// Two layers: Ink gives HQ's palette (`Palette`) a meaning; Metric, Radius and Motion are the scales.
// One hue, one meaning (T-1005): the Mac's accent for selection, links and work in motion; a role each for what waits
// on the user, what finished, what broke, marked text and merged; label hues that mean nothing; neutrals for the rest.
// Each role's wash, fill, edge and text come from its mark by one `Recipe`, in Light, Dark and Increase Contrast.

/// Meaning tokens. Parts and views read only these.
enum Ink {
    /// One meaning's color, for SwiftUI (as a style, or `color`) and AppKit (`ns`) alike.
    struct Paint: ShapeStyle, Equatable {
        let ns: NSColor
        let color: Color

        static func == (a: Paint, b: Paint) -> Bool { a.ns == b.ns }

        init(_ ns: NSColor) {
            self.ns = ns
            color = Color(nsColor: ns)
        }

        /// SwiftUI draws `color`, its own for the same meaning (the accent, white).
        init(_ ns: NSColor, color: Color) {
            self.ns = ns
            self.color = color
        }

        func resolve(in environment: EnvironmentValues) -> Color { color }
    }

    /// A meaning's colors, from its mark by the one recipe.
    struct Role {
        let mark: Paint
        let fill: Paint
        let text: Paint
        var wash: Paint { Paint(Recipe.wash(mark.ns)) }
        var edge: Paint { Paint(Recipe.edge(mark.ns)) }

        init(_ mark: NSColor) {
            self.mark = Paint(mark)
            fill = Paint(Recipe.fill(mark))
            text = Paint(Recipe.text(mark))
        }
    }

    /// The accent the person chose for their Mac: selection, links, a window's main button.
    static let accent = Paint(.controlAccentColor, color: .accentColor)
    /// The accent by the recipe: its text.
    static let accentRole = Role(.controlAccentColor)
    /// A control that is on, in gray as macOS draws the accent in a background window (T-1005, Co): a section's toggle
    /// on `on` with `onText`; a small toggle (a story's, a card's, a team's, the Projects count) on `onFill`, in primary.
    static let on = Paint(Palette.on.ns)
    static let onText = Paint(Recipe.contrasting(Palette.on.ns))
    static let onFill = Paint(Recipe.fill(Palette.gray.ns))
    /// Text and symbols on an accent fill.
    static let onAccent = Paint(.alternateSelectedControlTextColor)

    /// Work in motion: a working session, a doing task, running checks. The accent, blue when it is graphite.
    static let motion = Role(NSColor(name: "motion") { appearance in
        var color = NSColor.systemBlue
        appearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)
            color = accent.map { $0.saturationComponent < 0.2 ? NSColor.systemBlue.usingColorSpace(.sRGB) ?? $0 : $0 } ?? color
        }
        return color
    })

    /// Waiting on the user, and only that: a session that asks, a PR waiting for their review, a due reminder.
    static let attention = Role(Palette.attention.ns)
    /// Under the toolbar's who waits (T-655), solid so its "+2" reads at 4.5:1 (T-1032).
    static let attentionSolid = Paint(Recipe.solidFill(Palette.attention.ns))
    /// Broke: a failed session, checks failed, changes requested; the Blocked glyph alone (its reason and the tasks it
    /// waits on stay quiet).
    static let danger = Role(Palette.danger.ns)
    /// Finished well: done, approved, checks passed; a state pill that says it's ready (T-868).
    static let success = Role(Palette.success.ns)
    /// A merged pull request.
    static let merged = Role(Palette.merged.ns)
    /// Found or marked text, and the warning callout.
    static let marker = Paint(Palette.marker.ns)

    /// Quiet states: idle, todo.
    static let quiet = HierarchicalShapeStyle.secondary
    /// Quieter states: ended.
    static let quieter = HierarchicalShapeStyle.tertiary

    private static func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> NSColor { NSColor(white: white, alpha: alpha) }

    /// The page under the cards: the theme's neutral, a step below the cards in both modes.
    static var content: Paint { contents[Look.shared.theme] }
    /// Raised cards: session cards, the PR, file and artifact cards, the lists: white, or an elevated gray in dark mode.
    static var card: Paint { cards[Look.shared.theme] }
    /// Nothing: a selected block header's ring is its edge alone.
    static let clear = Paint(.clear, color: .clear)
    /// A done task's card: flat, behind the open ones.
    static var doneCard: Paint { doneCards[Look.shared.theme] }

    // One paint per theme: a SwiftUI view that reads one observes the theme, and draws again when it changes.
    private static let contents = Palette.canvas.map { Paint($0.ns) }
    private static let cards = Palette.card.map { Paint($0.ns) }
    private static let doneCards = Palette.card.map { card in
        Paint(.appearances("doneCard", light: gray(1, 0.55), dark: NSColor(SRGB(hex: card.dark)).withAlphaComponent(0.5),
                           darkHigh: NSColor(SRGB(hex: card.darkHigh)).withAlphaComponent(0.5)))
    }
    /// A quiet fill on a card: a diagram's boxes, every other row of an expanded table.
    static let quietFill = Paint(.appearances("quietFill", light: gray(0, 0.035), dark: gray(1, 0.035), lightHigh: gray(0, 0.08), darkHigh: gray(1, 0.09)))
    /// A card's edge: a hairline that is a highlight in dark mode.
    static let cardHairline = Paint(.appearances("hairline", light: gray(0, 0.07), dark: gray(1, 0.08), lightHigh: gray(0, 0.32), darkHigh: gray(1, 0.36)))
    /// The edge of the card a new task is typed in: dashed, a card not made yet (2026-11-10).
    static let newCardLine = Paint(.appearances("newCardLine", light: gray(0, 0.2), dark: gray(1, 0.22), lightHigh: gray(0, 0.45), darkHigh: gray(1, 0.5)))
    /// A line between rows in a card, inset from the text.
    static let rowRule = Paint(.appearances("rowRule", light: gray(0, 0.06), dark: gray(1, 0.06), lightHigh: gray(0, 0.2), darkHigh: gray(1, 0.24)))
    /// The line joining a stack's kind tiles (T-570): the secondary label, quieter.
    static let stackRail = Paint(.appearances("stackRail", light: gray(0, 0.28), dark: gray(1, 0.3), lightHigh: gray(0, 0.5), darkHigh: gray(1, 0.55)))
    /// A card's shadow: a tight contact shadow and a soft far one.
    static let shadowNear = Paint(.appearances("shadowNear", light: gray(0, 0.06), dark: gray(0, 0.5)))
    static let shadowFar = Paint(.appearances("shadowFar", light: gray(0, 0.07), dark: gray(0, 0.32)))
    /// A card lifted under the pointer: the far shadow, deeper.
    static let shadowLifted = Paint(.appearances("shadowLifted", light: gray(0, 0.12), dark: gray(0, 0.5)))
    /// Lit cards (Settings › Appearance): the rim along a card's top edge, the light down its fill, a deeper far shadow.
    static let rim = Paint(.appearances("rim", light: gray(1, 0.95), dark: gray(1, 0.14)))
    static let fallTop = Paint(.appearances("fallTop", light: gray(1, 0), dark: gray(1, 0.05)))
    static let fallBottom = Paint(.appearances("fallBottom", light: gray(0, 0.035), dark: gray(1, 0)))
    static let shadowLit = Paint(.appearances("shadowLit", light: NSColor(srgbRed: 0.16, green: 0.08, blue: 0.32, alpha: 0.14), dark: gray(0, 0.55)))

    /// The tile behind a section's symbol: one quiet gray for every section, color staying for state (T-906).
    static let sectionTile = Paint(.tertiarySystemFill)
    /// A folded stack's count on its base's quiet tile: a step stronger than the tile.
    static let stackCount = Paint(.secondarySystemFill)

    /// A symbol on a tinted tile: a role's, a merged PR's, a due reminder's.
    static let onTile = Paint(.white, color: .white)

    /// The sky over the top of the page: three soft colors that follow the day, in the theme's.
    static func sky(_ mood: SkyMood, _ theme: Look.Theme) -> [NSColor] {
        switch (theme, mood) {
        case (.slate, .calm): [.controlAccentColor, Palette.indigo.ns, Palette.teal.ns]
        case (.slate, .news): [Palette.blue.ns, Palette.cyan.ns, Palette.indigo.ns]
        case (.slate, .needsYou): [attention.mark.ns, Palette.pink.ns, Palette.coral.ns]
        case (.synthwave, .calm), (.synthwave, .news): [Palette.neonViolet.ns, Palette.neonMagenta.ns, Palette.neonCyan.ns]
        case (.synthwave, .needsYou): [attention.mark.ns, Palette.sunPink.ns, Palette.sunGold.ns]
        }
    }

    /// How strong the sky is at its top: faint enough for text, enough for glass to catch. Synthwave's night sky is brighter.
    static func skyOpacity(_ scheme: ColorScheme, _ theme: Look.Theme) -> Double {
        switch theme {
        case .slate: scheme == .dark ? 0.3 : 0.24
        case .synthwave: scheme == .dark ? 0.42 : 0.3
        }
    }

    /// How much of a light Synthwave's textures take away at most: grain at its darkest grains, scanlines between beams.
    static let grain = 0.45
    static let scanlines = 0.6

    /// Text and marks: primary, secondary, tertiary (decoration only); links.
    static let primaryText = Paint(.labelColor)
    static let secondaryText = Paint(.secondaryLabelColor)
    static let quietMark = Paint(.tertiaryLabelColor)
    static let link = Paint(.linkColor)
    /// A hairline: between a markdown table's rows (SwiftUI's Divider color), beside a quote, around a modal's box.
    static let separator = Paint(.separatorColor)
    /// A neutral capsule or box: a project's or a tag's chip (the label's color is in its mark), the problem banner, a
    /// box in the modal (subtasks, outputs, details).
    static let neutralFill = Paint(.quaternarySystemFill)
    /// A progress bar's rest: the tasks not done, doing or blocked.
    static let track = Paint(.tertiarySystemFill)
    /// Hover on custom rows and cards (a control takes `.hoverPlate`).
    static let hover = Paint(.quaternarySystemFill)
    /// The plate under the pointer on a small control (`HoverPlate`): a step over a row's hover, deeper while pressed.
    static let plate = Paint(.tertiarySystemFill)
    static let platePressed = Paint(.secondarySystemFill)
    /// Chips and code blocks.
    static let chipFill = HierarchicalShapeStyle.quaternary
    /// A note's text, an editor's background, behind a diagram's edge labels.
    static let editor = Paint(.textBackgroundColor)

    /// A selected outline row: a tint that keeps text colors.
    static let rowSelection = Paint(NSColor.controlAccentColor.withAlphaComponent(0.2))
    /// Selection while the list isn't focused or the window is inactive.
    static let selectionInactive = Paint(.unemphasizedSelectedContentBackgroundColor)
    /// A selected task card's tint, under its accent ring.
    static let taskSelection = Paint(NSColor.controlAccentColor.withAlphaComponent(0.06))
    /// A selected session card's tint.
    static let sessionSelection = Paint(NSColor.controlAccentColor.withAlphaComponent(0.14))
    /// The section in view, in the section bar: a quiet capsule inside the glass.
    static let barSelection = Paint(.appearances("barSelection", light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.12)))
    /// A selected card the focus isn't on, among several: its ring, lighter (2026-11-20, T-708).
    static let keptRing = Paint(NSColor.controlAccentColor.withAlphaComponent(0.6))
    /// A card or a row under a dragged item.
    static let dropFill = Paint(NSColor.controlAccentColor.withAlphaComponent(0.14), color: Color.accentColor.opacity(0.14))
    /// The card a dragged task would drop onto: its surface with a touch of the accent, opaque over the tray.
    static let dropCard = Paint(NSColor(name: "dropCard") { appearance in
        var color = NSColor.clear
        appearance.performAsCurrentDrawingAppearance {
            let surface = Palette.card.ns.usingColorSpace(.sRGB)
            color = surface?.blended(withFraction: 0.14, of: NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue) ?? .clear
        }
        return color
    })
    /// A row a dragged task would drop onto.
    static let rowDrop = Paint(NSColor.controlAccentColor.withAlphaComponent(0.25))

    /// `==highlighted==` words in markdown: a soft marker behind them (T-368).
    static let highlight = Paint(Recipe.alpha(Palette.marker.ns) { _ in 0.2 })
    /// Find in a note's text (T-922): every match on the marker, stronger than a highlight and underlined a deeper
    /// yellow so it reads above one, and the one shown on the marker itself.
    static let findMatch = Paint(Recipe.alpha(Palette.marker.ns) { _ in 0.4 })
    static let findEdge = Paint(NSColor(name: "findEdge") { appearance in
        let marker = Palette.marker.ns.srgb(in: appearance)
        return NSColor(SRGB(hex: 0).under(marker, 0.7))
    })
    static let findCurrent = marker
    static let findCurrentText = Paint(.black)
    /// The same marks in a web page (T-876), in light mode's colors.
    static let findMatchCSS = "background-color: \(css(Palette.marker.light, 0.4)); color: inherit; text-decoration-line: underline; "
        + "text-decoration-color: \(css(SRGB(hex: 0).under(SRGB(hex: Palette.marker.light), 0.7).hex)); text-decoration-thickness: 1px"
    static let findCurrentCSS = "background-color: \(css(Palette.marker.light)); color: black"

    private static func css(_ hex: UInt32, _ alpha: Double = 1) -> String {
        "rgba(\(hex >> 16 & 0xFF), \(hex >> 8 & 0xFF), \(hex & 0xFF), \(alpha))"
    }
}
