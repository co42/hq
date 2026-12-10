import AppKit
import HQKit
import Observation
import Synchronization

/// What Settings › Appearance turns on, and how strong (DESIGN.md §12, Look): the sky and the light of cards in a state.
/// Views read it in their body, so a change redraws them.
@Observable final class Look {
    static let shared = Look()

    /// The strengths a slider runs between, as a share of the look as first designed.
    static let strengths: ClosedRange<Double> = 0.25...2
    /// A slider moves in steps of 5% of the look as designed.
    static let step = 0.05

    /// Where the sky shows: nowhere, the top of the page, or the top and the window's foot.
    enum Sky: String, CaseIterable, Identifiable {
        case none, top, topAndBottom
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: "None"
            case .top: "Top"
            case .topAndBottom: "Top and Bottom"
            }
        }
    }

    /// Light, Dark, or as macOS is set: the whole app follows it.
    var appearance: Appearance { didSet { applyAppearance(); save(appearance, Prefs.appearance) } }
    /// HQ's colors and sky: Slate, or Synthwave's night violet and 80s sky.
    var theme: Theme {
        didSet {
            ThemeChoice.theme = theme
            KitType.resetFonts()
            save(theme, Prefs.theme)
        }
    }
    /// Synthwave's texture over the sky's lights.
    var texture: Texture { didSet { save(texture, Prefs.texture) } }
    var sky: Sky { didSet { save(sky, Prefs.sky) } }
    /// Both parts of the sky.
    var skyStrength: Double { didSet { save(skyStrength, Prefs.skyStrength) } }
    /// A card that needs the user, or failed, lights up from its face's side and glows.
    var stateLight: Bool { didSet { save(stateLight, Prefs.stateLight) } }
    var stateStrength: Double { didSet { save(stateStrength, Prefs.stateStrength) } }
    /// A card whose session or team works takes the accent from its face's side, without a glow.
    var workingLight: Bool { didSet { save(workingLight, Prefs.workingLight) } }
    var workingStrength: Double { didSet { save(workingStrength, Prefs.workingStrength) } }
    /// Cards catch light: a rim along their top edge, a faint fall of light down their fill, softer and deeper shadows.
    var litCards: Bool { didSet { save(litCards, Prefs.litCards) } }
    var litStrength: Double { didSet { save(litStrength, Prefs.litStrength) } }
    /// Cards and the outline's trays let the sky through.
    var frosted: Bool { didSet { save(frosted, Prefs.frosted) } }
    var frostStrength: Double { didSet { save(frostStrength, Prefs.frostStrength) } }
    /// Section and kind tiles with a gloss, progress bars with light, a card's face with a soft shadow.
    var richMarks: Bool { didSet { save(richMarks, Prefs.richMarks) } }
    /// Sessions' faces: animal heads (the default) or people (DESIGN.md §10).
    var faces: FaceStyle { didSet { FaceChoice.style = faces; save(faces, Prefs.faces) } }

    /// Increase Contrast keeps cards solid and unlit: their edges carry them.
    private var plain: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    /// A card's light while lit cards are on.
    var lit: Double? { litCards && !plain ? litStrength : nil }
    /// How much of a card's own color stays while frosted: 1 is solid.
    var cardOpacity: Double { frosted && !plain ? max(0.35, 1 - 0.28 * frostStrength) : 1 }

    /// Posted on any change, for the AppKit views that draw cards and bars.
    static let changed = Notification.Name("Look.changed")
    /// Counts the changes: a drawing made from the look keys on it.
    private(set) var revision = 0

    private init() {
        appearance = Prefs.appearance.value
        theme = Prefs.theme.value
        texture = Prefs.texture.value
        sky = Prefs.sky.value
        skyStrength = Self.clamped(Prefs.skyStrength.value)
        stateLight = Prefs.stateLight.value
        stateStrength = Self.clamped(Prefs.stateStrength.value)
        workingLight = Prefs.workingLight.value
        workingStrength = Self.clamped(Prefs.workingStrength.value)
        litCards = Prefs.litCards.value
        litStrength = Self.clamped(Prefs.litStrength.value)
        frosted = Prefs.frosted.value
        frostStrength = Self.clamped(Prefs.frostStrength.value)
        richMarks = Prefs.richMarks.value
        faces = Prefs.faces.value
        FaceChoice.style = faces
        ThemeChoice.theme = theme
    }

    /// Gives the app the appearance chosen, nil for the system's.
    func applyAppearance() {
        NSApp.appearance = appearance.name.flatMap(NSAppearance.init(named:))
    }

    private func save<Value>(_ value: Value, _ key: Prefs.Key<Value>) {
        key.value = value
        revision += 1
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    private static func clamped(_ value: Double) -> Double { min(max(value, strengths.lowerBound), strengths.upperBound) }
}

extension Look {
    /// Light, Dark, or the system's (DESIGN.md §12, Appearance).
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
        var name: NSAppearance.Name? {
            switch self {
            case .system: nil
            case .light: .aqua
            case .dark: .darkAqua
            }
        }
    }

    /// HQ's colors and sky (DESIGN.md §12, Theme): its neutrals and the sky's colors and shape.
    nonisolated enum Theme: String, CaseIterable, Identifiable, Sendable {
        case slate, synthwave
        var id: String { rawValue }
        var title: String {
            switch self {
            case .slate: "Slate"
            case .synthwave: "Synthwave"
            }
        }
    }

    /// Synthwave's texture over the sky's lights (DESIGN.md §12, Theme).
    enum Texture: String, CaseIterable, Identifiable {
        case none, grain, scanlines
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: "None"
            case .grain: "Film Grain"
            case .scanlines: "Scanlines"
            }
        }
    }
}

/// The theme for colors and faces resolved off the main actor (`ThemeSpec.current`): `Look.theme` sets it.
nonisolated enum ThemeChoice {
    private static let current = Mutex(Look.Theme.slate)

    static var theme: Look.Theme {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }
}

/// The faces' style for code off the main actor (`SessionItem.face`): `Look.faces` sets it.
nonisolated enum FaceChoice {
    private static let current = Mutex(FaceStyle.animals)

    static var style: FaceStyle {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }
}
