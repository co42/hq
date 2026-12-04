import AppKit
import HQKit
import SwiftUI

// Two layers: Ink gives HQ's palette (`Palette`) a meaning; Metric, Radius and Motion are the scales.
// One hue, one meaning (T-1005): the Mac's accent for selection, links and work in motion; a role each for what waits
// on the user, what finished, what broke, marked text and merged; label hues that mean nothing; neutrals for the rest.
// Each role's wash, fill, edge and text come from its mark by one `Recipe`, in Light, Dark and Increase Contrast.

/// Meaning tokens. Parts and views read only these.
enum Ink {
    /// A meaning's colors, from its mark by the one recipe.
    struct Role {
        let markNS: NSColor
        let fillNS: NSColor
        let textNS: NSColor
        var mark: Color { Color(nsColor: markNS) }
        var fill: Color { Color(nsColor: fillNS) }
        var text: Color { Color(nsColor: textNS) }
        var washNS: NSColor { Recipe.wash(markNS) }
        var edgeNS: NSColor { Recipe.edge(markNS) }

        init(_ mark: NSColor) {
            markNS = mark
            fillNS = Recipe.fill(mark)
            textNS = Recipe.text(mark)
        }
    }

    /// The accent the person chose for their Mac: selection, links, a window's main button.
    static let accent = Color.accentColor
    /// The accent by the recipe: its text.
    static let accentTint = Role(.controlAccentColor)
    static let accentText = accentTint.text
    /// A control that is on, in gray as macOS draws the accent in a background window (T-1005, Co): a section's toggle
    /// on `on` with `onText`; a small toggle (a story's, a card's, a team's, the Projects count) on `onFill`, in primary.
    static let onNS = Palette.on.ns
    static let on = Color(nsColor: onNS)
    static let onText = Color(nsColor: Recipe.contrasting(onNS))
    static let onFillNS = Recipe.fill(Palette.gray.ns)
    static let onFill = Color(nsColor: onFillNS)
    /// Text and symbols on an accent fill.
    static let onAccent = Color(nsColor: onAccentNS)
    static let onAccentNS = NSColor.alternateSelectedControlTextColor

    /// Work in motion: a working session, a doing task, running checks. The accent, blue when it is graphite.
    static let motion = Role(NSColor(name: "motion") { appearance in
        var color = NSColor.systemBlue
        appearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)
            color = accent.map { $0.saturationComponent < 0.2 ? NSColor.systemBlue.usingColorSpace(.sRGB) ?? $0 : $0 } ?? color
        }
        return color
    })
    static let motionNS = motion.markNS

    /// Waiting on the user, and only that: a session that asks, a PR waiting for their review, a due reminder.
    static let attention = Role(Palette.attention.ns)
    static let needsYou = attention.mark
    static let needsYouNS = attention.markNS
    static let needsYouText = attention.text
    /// A tinted box or tag that needs the user.
    static let needsYouFill = attention.fill
    /// Under the toolbar's who waits (T-655), solid so its "+2" reads at 4.5:1 (T-1032).
    static let needsYouSolid = Color(nsColor: Recipe.solidFill(attention.markNS))
    /// Broke: a failed session, checks failed, changes requested.
    static let danger = Role(Palette.danger.ns)
    static let failed = danger.mark
    static let failedNS = danger.markNS
    static let failedTextNS = danger.textNS
    static let failedText = danger.text
    static let failedFill = danger.fill
    /// Blocked: it can't be done now. Its glyph alone is red; its reason and the tasks it waits on stay quiet.
    static let blocked = danger.mark
    static let blockedNS = danger.markNS
    static let blockedTextNS = NSColor.secondaryLabelColor
    static let blockedText = Color(nsColor: blockedTextNS)
    /// Task in progress: work in motion.
    static let doing = motion.mark
    static let doingNS = motion.markNS
    /// Finished well: done, approved, checks passed.
    static let success = Role(Palette.success.ns)
    static let done = success.mark
    static let doneNS = success.markNS
    /// A state pill that says it's ready: approved, ready to merge (T-868).
    static let doneFill = success.fill
    static let doneText = success.text
    /// A merged pull request.
    static let merged = Role(Palette.merged.ns)
    /// Found or marked text, and the warning callout.
    static let markerNS = Palette.marker.ns
    static let marker = Color(nsColor: markerNS)

    /// Quiet states: idle, todo.
    static let quiet = HierarchicalShapeStyle.secondary
    /// Quieter states: ended.
    static let quieter = HierarchicalShapeStyle.tertiary

    /// One color per appearance: light, dark, and their Increase Contrast variants.
    static func dynamic(_ name: String, light: NSColor, dark: NSColor, lightHigh: NSColor? = nil, darkHigh: NSColor? = nil) -> NSColor {
        NSColor(name: NSColor.Name(name)) { appearance in
            switch Look.Mode(appearance) {
            case .light: light
            case .dark: dark
            case .lightHigh: lightHigh ?? light
            case .darkHigh: darkHigh ?? dark
            }
        }
    }

    private static func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> NSColor { NSColor(white: white, alpha: alpha) }

    /// The page under the cards: Slate's cool neutral, a step below the cards in both modes.
    static let contentNS = Palette.canvas.ns
    static let content = Color(nsColor: contentNS)
    /// A note's text.
    static let text = Color(nsColor: .textBackgroundColor)
    /// Raised cards: session cards, the PR, file and artifact cards, the lists: white, or an elevated gray in dark mode.
    static let surfaceNS = Palette.card.ns
    static let card = Color(nsColor: surfaceNS)
    /// A done task's card: flat, behind the open ones.
    static let doneCardNS = dynamic("doneCard", light: gray(1, 0.55), dark: NSColor(SRGB(hex: Palette.card.dark)).withAlphaComponent(0.5),
                                    darkHigh: NSColor(SRGB(hex: Palette.card.darkHigh)).withAlphaComponent(0.5))
    /// A block's tray: a task with subtasks, a shade under its cards.
    static let trayNS = dynamic("tray", light: gray(0, 0.035), dark: gray(1, 0.035), lightHigh: gray(0, 0.08), darkHigh: gray(1, 0.09))
    /// A card's edge: a hairline that is a highlight in dark mode.
    static let cardHairlineNS = dynamic("hairline", light: gray(0, 0.07), dark: gray(1, 0.08), lightHigh: gray(0, 0.32), darkHigh: gray(1, 0.36))
    static let cardHairline = Color(nsColor: cardHairlineNS)
    /// The edge of the card a new task is typed in: dashed, a card not made yet (2026-11-10).
    static let newCardLineNS = dynamic("newCardLine", light: gray(0, 0.2), dark: gray(1, 0.22), lightHigh: gray(0, 0.45), darkHigh: gray(1, 0.5))
    static let newCardLine = Color(nsColor: newCardLineNS)
    /// A line between rows in a card, inset from the text.
    static let rowRuleNS = dynamic("rowRule", light: gray(0, 0.06), dark: gray(1, 0.06), lightHigh: gray(0, 0.2), darkHigh: gray(1, 0.24))
    static let rowRule = Color(nsColor: rowRuleNS)
    /// The line joining a stack's kind tiles (T-570): the secondary label, quieter.
    static let stackRail = Color(nsColor: dynamic("stackRail", light: gray(0, 0.28), dark: gray(1, 0.3), lightHigh: gray(0, 0.5), darkHigh: gray(1, 0.55)))
    /// A card's shadow: a tight contact shadow and a soft far one.
    static let shadowNearNS = dynamic("shadowNear", light: gray(0, 0.06), dark: gray(0, 0.5))
    static let shadowNear = Color(nsColor: shadowNearNS)
    static let shadowFarNS = dynamic("shadowFar", light: gray(0, 0.07), dark: gray(0, 0.32))
    static let shadowFar = Color(nsColor: shadowFarNS)
    /// A card lifted under the pointer: the far shadow, deeper.
    static let shadowLifted = Color(nsColor: dynamic("shadowLifted", light: gray(0, 0.12), dark: gray(0, 0.5)))
    /// Lit cards (Settings › Appearance): the rim along a card's top edge, the light down its fill, a deeper far shadow.
    static let rimNS = dynamic("rim", light: gray(1, 0.95), dark: gray(1, 0.14))
    static let rim = Color(nsColor: rimNS)
    static let fallTopNS = dynamic("fallTop", light: gray(1, 0), dark: gray(1, 0.05))
    static let fallTop = Color(nsColor: fallTopNS)
    static let fallBottomNS = dynamic("fallBottom", light: gray(0, 0.035), dark: gray(1, 0))
    static let fallBottom = Color(nsColor: fallBottomNS)
    static let shadowLitNS = dynamic("shadowLit", light: NSColor(srgbRed: 0.16, green: 0.08, blue: 0.32, alpha: 0.14), dark: gray(0, 0.55))
    static let shadowLit = Color(nsColor: shadowLitNS)
    /// A frosted block's tray: a thin sheet over the sky.
    static let trayFrostedNS = dynamic("trayFrosted", light: gray(1, 0.36), dark: gray(1, 0.05))

    /// The tile behind a section's symbol: one quiet gray for every section, color staying for state (T-906).
    static let sectionTile = Color(nsColor: .tertiarySystemFill)

    /// A symbol on a tinted tile: a role's, a merged PR's, a due reminder's.
    static let onTile = Color.white

    /// The sky over the top of the page: three soft colors that follow the day.
    static func sky(_ mood: SkyMood) -> [Color] {
        switch mood {
        case .calm: [Color.accentColor, Color(nsColor: Palette.indigo.ns), Color(nsColor: Palette.teal.ns)]
        case .news: [Color(nsColor: Palette.blue.ns), Color(nsColor: Palette.cyan.ns), Color(nsColor: Palette.indigo.ns)]
        case .needsYou: [needsYou, Color(nsColor: Palette.pink.ns), Color(nsColor: Palette.coral.ns)]
        }
    }

    /// How strong the sky is at its top: faint enough for text, enough for glass to catch.
    static func skyOpacity(_ scheme: ColorScheme) -> Double { scheme == .dark ? 0.3 : 0.24 }
    /// A card or a row under a dragged item.
    static let dropFill = Color.accentColor.opacity(0.14)
    /// A selected outline row: a tint that keeps text colors, gray when the outline isn't focused.
    /// Text and marks in AppKit rows: primary, secondary, tertiary (decoration only), and the accent.
    static let textNS = NSColor.labelColor
    static let secondaryTextNS = NSColor.secondaryLabelColor
    static let quietMarkNS = NSColor.tertiaryLabelColor
    static let quietMark = Color(nsColor: quietMarkNS)
    static let accentNS = NSColor.controlAccentColor
    /// A markdown table's hairline between rows: SwiftUI's Divider color.
    static let separatorNS = NSColor.separatorColor
    static let rowSelectionNS = NSColor.controlAccentColor.withAlphaComponent(0.2)
    static let rowSelection = Color(nsColor: rowSelectionNS)
    /// A project's or a tag's chip: neutral; the label's color is in its mark.
    static let labelFillNS = NSColor.quaternarySystemFill
    static let labelFill = Color(nsColor: labelFillNS)
    static let cardSelection = Color(nsColor: NSColor.controlAccentColor.withAlphaComponent(0.14))
    /// The section in view, in the section bar: a quiet capsule inside the glass.
    static let barSelection = Color(nsColor: dynamic("barSelection", light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.12)))
    static let rowSelectionInactiveNS = NSColor.unemphasizedSelectedContentBackgroundColor
    /// A selected task card's tint, under its accent ring.
    static let cardSelectionNS = NSColor.controlAccentColor.withAlphaComponent(0.06)
    /// A selected card the focus isn't on, among several: its ring, lighter (2026-11-20, T-708).
    static let keptRingNS = NSColor.controlAccentColor.withAlphaComponent(0.6)
    /// The card a dragged task would drop onto: its surface with a touch of the accent, opaque over the tray.
    static let dropCardNS = NSColor(name: "dropCard") { appearance in
        var color = surfaceNS
        appearance.performAsCurrentDrawingAppearance { color = surfaceNS.usingColorSpace(.sRGB)?.blended(withFraction: 0.14, of: NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue) ?? surfaceNS }
        return color
    }
    /// `==highlighted==` words in markdown: a soft marker behind them (T-368).
    static let highlightNS = Recipe.alpha(markerNS) { _ in 0.2 }
    /// A row a dragged task would drop onto.
    static let rowDropNS = NSColor.controlAccentColor.withAlphaComponent(0.25)
    /// Hover on custom rows and cards.
    static let hoverFill = Color(nsColor: .quaternarySystemFill)
    static let hoverFillNS = NSColor.quaternarySystemFill
    /// The plate under the pointer on a small control (`HoverPlate`): a step over a row's hover, deeper while pressed.
    static let plateNS = NSColor.tertiarySystemFill
    static let platePressedNS = NSColor.secondarySystemFill
    /// Selection while the list isn't focused or the window is inactive.
    static let selectionInactive = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    /// Chips and code blocks.
    static let chipFill = HierarchicalShapeStyle.quaternary
    /// The problem banner.
    static let bannerFill = Color(nsColor: .quaternarySystemFill)
    /// A box in the modal (subtasks, outputs, details), and its frame.
    static let boxFill = Color(nsColor: .quaternarySystemFill)
    static let boxFrame = Color(nsColor: .separatorColor)
    /// An editor's background, and behind a diagram's edge labels.
    static let editor = Color(nsColor: .textBackgroundColor)
    static let editorNS = NSColor.textBackgroundColor
    /// Find in a note's text (T-922): every match on the marker, stronger than a highlight and underlined a deeper
    /// yellow so it reads above one, and the one shown on the marker itself.
    static let findMatchNS = Recipe.alpha(markerNS) { _ in 0.4 }
    static let findEdgeNS = NSColor(name: "findEdge") { appearance in
        let marker = markerNS.srgb(in: appearance)
        return NSColor(SRGB(hex: 0).under(marker, 0.7))
    }
    static let findCurrentNS = markerNS
    static let findCurrentTextNS = NSColor.black
    static let findMatch = Color(nsColor: findMatchNS)
    static let findCurrent = Color(nsColor: findCurrentNS)
    static let findCurrentText = Color(nsColor: findCurrentTextNS)
    static let findEdge = Color(nsColor: findEdgeNS)
    /// The same marks in a web page (T-876), in light mode's colors.
    static let findMatchCSS = "background-color: \(css(Palette.marker.light, 0.4)); color: inherit; text-decoration-line: underline; "
        + "text-decoration-color: \(css(SRGB(hex: 0).under(SRGB(hex: Palette.marker.light), 0.7).hex)); text-decoration-thickness: 1px"
    static let findCurrentCSS = "background-color: \(css(Palette.marker.light)); color: black"

    private static func css(_ hex: UInt32, _ alpha: Double = 1) -> String {
        "rgba(\(hex >> 16 & 0xFF), \(hex >> 8 & 0xFF), \(hex & 0xFF), \(alpha))"
    }
    /// The bar beside a markdown quote.
    static let quoteBar = Color(nsColor: .separatorColor)

    static let syntaxCodeNS = NSColor.secondaryLabelColor
    static let syntaxLinkNS = NSColor.linkColor
    static let syntaxQuietNS = NSColor.tertiaryLabelColor
}
