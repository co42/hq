import AppKit
import HQKit

/// A theme (DESIGN.md §12, Theme): every color and face HQ draws with, by name, in one file per theme beside this one.
/// A new theme is a copy of one of them, a case in `Look.Theme` and a line in `of(_:)`.
nonisolated struct ThemeSpec: Sendable {
    /// The page under the cards, which the sky fades into.
    var canvas: Tone
    /// Every raised card, and the task list's trays.
    var card: Tone
    /// Waits on the user, and only that.
    var attention: Tone
    /// Finished well: done, checks passed, approved.
    var success: Tone
    /// Broke: failed, checks failed, changes requested; the blocked glyph.
    var danger: Tone
    /// A merged pull request.
    var merged: Tone
    /// Found or marked text, behind black text.
    var marker: Tone
    /// A control that is on; white text reads on it.
    var on: Tone
    /// Selection, links, the unread dot, a drop target: the theme's own tone, or the accent the person chose for their Mac.
    var accent: Shade
    /// Work in motion: a working session, a doing task, running checks.
    var motion: Shade
    var labels: Labels
    var sky: Sky
    var lights: Lights
    /// A lit card's far shadow in light mode.
    var litShadow: SRGB
    /// Faces' tiles and clothes, by the indices a face keeps: each keeps every skin and animal `FaceColors.reference` allows.
    var faceColors: FaceColors
    var faces: TypeFaces

    /// The label hues: a name's color, with no meaning.
    struct Labels: Sendable {
        var mint, teal, cyan, blue, indigo, purple, pink, brown, gray: Tone
    }

    /// The sky over the top of the page: three colors per mood.
    struct Sky: Sendable {
        var calm: [Shade]
        var news: [Shade]
        var needsYou: [Shade]
        /// How strong it is at its top, in light and dark mode: faint enough for text, enough for glass to catch.
        var light: Double
        var dark: Double
        /// Three blooms along the top, drawn in Core Graphics; else a mesh.
        var blooms: Bool
        /// The textures Settings offers over its light; nil for none.
        var textures: Textures?

        func colors(_ mood: SkyMood) -> [Shade] {
            switch mood {
            case .calm: calm
            case .news: news
            case .needsYou: needsYou
            }
        }
    }

    /// How far the grain strays from the light either way, and how much of it the scanlines take between beams.
    struct Textures: Sendable {
        var grain: Double
        var scanlines: Double
    }

    /// A card's light and glow in a state (Settings › Appearance).
    struct Lights: Sendable {
        var needsYou: Shade
        var failed: Shade
        var working: Shade
    }

    nonisolated static func of(_ theme: Look.Theme) -> ThemeSpec {
        switch theme {
        case .slate: .slate
        case .synthwave: .synthwave
        }
    }

    /// The theme shown, read anywhere.
    nonisolated static var current: ThemeSpec { of(ThemeChoice.theme) }
}

/// A theme's color: one of its tones, or the accent the person chose for their Mac.
nonisolated enum Shade: Sendable {
    case tone(Tone)
    /// The accent as chosen.
    case accent
    /// The accent, blue when it's graphite.
    case colorfulAccent

    var ns: NSColor {
        switch self {
        case .tone(let tone): tone.ns
        case .accent: .controlAccentColor
        case .colorfulAccent: Self.colorful
        }
    }

    private static let colorful = NSColor(name: "colorfulAccent") { appearance in
        var color = NSColor.systemBlue
        appearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)
            color = accent.map { $0.saturationComponent < 0.2 ? NSColor.systemBlue.usingColorSpace(.sRGB) ?? $0 : $0 } ?? color
        }
        return color
    }
}
