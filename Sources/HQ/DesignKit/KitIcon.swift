import AppKit
import HQKit
import SwiftUI

/// Every icon HQ draws, named once: a Phosphor icon in its bold weight, `-fill` its fill weight (T-869). Their SVGs are
/// in `PhosphorIcons`, made by `tools/vendor-phosphor.sh`; the self-test checks each case has one.
enum KitIcon: String, CaseIterable {
    // Toolbar and page
    case new = "plus"
    case remove = "minus"
    case addTask = "plus-circle"
    case markRead = "check-circle"
    case bell = "bell"
    case bellFill = "bell-fill"
    case reminder = "alarm"
    case later = "clock"
    case markUnread = "envelope-simple"
    case edit = "pencil-simple"
    case more = "dots-three"
    case important = "flag"
    case importantOn = "flag-fill"
    case pickDate = "calendar-blank"
    case search = "magnifying-glass"
    case closedSessions = "clock-counter-clockwise"
    /// The Archive (T-471): its button, an archived task's mark, Unarchive.
    case archive = "archive"
    case unarchive = "tray-arrow-up"
    /// Roles, on the Sessions header and in a role chip: playing a role.
    case roles = "mask-happy"
    case role = "mask-happy-fill"
    case disclosure = "caret-right"
    case disclosed = "caret-down"
    case caretUp = "caret-up"
    /// A story's filter on (2026-11-12); off, it's `filter`.
    case storyFilterOn = "funnel-simple-fill"
    /// A task no session works on: the plain avatar in its face slot.
    case noSession = "user-fill"
    // Section tiles
    case sessions = "sparkle"
    case files = "files"
    case tasks = "list-checks"
    // Rows
    case description = "text-align-left"
    case trash = "trash"
    case project = "package"
    case tag = "tag"
    case pin = "push-pin"
    case pinned = "push-pin-fill"
    // Outputs
    case file = "file-text"
    case artifact = "globe-simple"
    case pullRequest = "git-pull-request"
    case merged = "git-merge"
    case closedPR = "x-circle"
    case issue = "record"
    case checkPassed = "check-circle-fill"
    case checkFailed = "x-circle-fill"
    /// What people wrote on a PR since the user last looked (T-893).
    case newComments = "chat-circle-fill"
    /// A PR's review on its chip (T-945): waiting for a review, approved, changes requested.
    case reviewWaiting = "seal-question"
    /// Approved, and the empty inbox's all reviewed.
    case reviewApproved = "seal-check-fill"
    case reviewChanges = "seal-warning-fill"
    // Actions
    case copy = "copy"
    /// A table or a diagram to the whole sheet, and an expanded diagram's zoom (T-490).
    case expand = "arrows-out-simple"
    /// A note's card to the sheet's width, and back (T-523).
    case widen = "arrows-horizontal"
    case narrow = "arrows-in-line-horizontal"
    case zoomIn = "magnifying-glass-plus"
    case zoomOut = "magnifying-glass-minus"
    /// Markdown callouts' kinds (T-368).
    case calloutNote = "info"
    case calloutTip = "lightbulb"
    case calloutWarning = "warning"
    case calloutDanger = "warning-octagon"
    case calloutQuestion = "question"
    case calloutQuote = "quotes"
    case openExternal = "arrow-square-out"
    case close = "x"
    case back = "caret-left"
    case reload = "arrow-clockwise"
    /// Blocked, and what a task is blocked by.
    case blocked = "minus-circle"
    case blockedOn = "minus-circle-fill"
    /// One task after another.
    case after = "arrow-down"
    case link = "link-simple"
    case slack = "slack-logo"
    case copied = "check"
    case randomize = "dice-five"
    case filter = "funnel-simple"
    case importItem = "download-simple"
    // Health and Settings
    case problem = "warning-fill"
    case pending = "circle-dashed"
    case plugin = "puzzle-piece"
    case vault = "books"
    case general = "gear-six"
    case appearance = "palette"
    case keyboard = "keyboard"
    case ghostty = "terminal-window"
    case checked = "check-square-fill"
    case unchecked = "square"
    // Status glyphs (Glyphs.swift)
    case ring = "circle"
    case halfRing = "circle-half-fill"
    case workingRing = "circle-notch"
    case permission = "warning-circle-fill"
    case question = "question-fill"

    var name: String { rawValue }

    /// A file's kind tile, a story's filter: the same icon as another case.
    static let fileTile = KitIcon.file
    static let storyFilter = KitIcon.filter
    /// The find bar: the match above and below (T-876, T-923).
    static let findPrevious = KitIcon.caretUp
    static let findNext = KitIcon.disclosed
    /// Tasks' toggles (T-471): the backlog glyph's dashed ring, the done glyph's check.
    static let showBacklog = KitIcon.pending
    static let showDone = KitIcon.markRead

    /// The icon in a SwiftUI view, `box` points square (the header's size unless asked): it takes the foreground style.
    func image(_ box: CGFloat = Metric.icon) -> Image {
        guard let image = nsImage(box: box) else { return Image(nsImage: NSImage()) }
        return Image(nsImage: image).renderingMode(.template)
    }

    var image: Image { image() }

    /// A template image `box` points square, made once per size.
    func nsImage(box: CGFloat) -> NSImage? {
        let key = "\(rawValue) \(box)"
        if let image = Self.images[key] { return image }
        let image = PhosphorIcons.svg[rawValue].flatMap { NSImage(data: Data($0.utf8)) }
        image?.size = NSSize(width: box, height: box)
        image?.isTemplate = true
        Self.images[key] = image
        return image
    }

    /// At the header's size: whether it has its SVG, for the self-test.
    var nsImage: NSImage? { nsImage(box: Metric.icon) }

    /// Sizes in AppKit rows: `.row` for link chips and checks, `.mark` for a card's marks and pill icons.
    enum RowSize { case row, mark }

    func nsImage(_ size: RowSize) -> NSImage? {
        nsImage(box: size == .row ? Metric.iconRow : Metric.iconMark)
    }

    private static var images: [String: NSImage?] = [:]

    static func github(_ item: GitHubItem) -> KitIcon {
        if item.kind == .issue { return .issue }
        switch item.state {
        case .open, .draft: return .pullRequest
        case .merged: return .merged
        case .closed: return .closedPR
        }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: String, icon: KitIcon, size: CGFloat = Metric.icon) {
        self.init { Text(title) } icon: { icon.image(size) }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, icon: KitIcon, size: CGFloat = Metric.icon, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label(title, icon: icon, size: size) }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ title: String, icon: KitIcon) {
        self.init(label: { SwiftUI.Label { Text(title) } icon: { icon.image(Metric.iconLarge) } },
                  description: { nil as Text? }, actions: { EmptyView() })
    }
}


extension NSImage {
    /// The symbol in a color, resolved for the appearance it draws in; only its own pixels take the color.
    func tinted(_ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
            return true
        }
    }

    /// Drawn at its own size, centered on `slot`'s center: an icon's box may be larger than the slot it sits in.
    func drawCentered(in slot: NSRect) {
        draw(in: NSRect(x: slot.midX - size.width / 2, y: slot.midY - size.height / 2, width: size.width, height: size.height),
             from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

extension View {
    /// An icon in a row aligned on its text's first baseline: its middle on the middle of the text's capitals, as a symbol sits.
    func iconBaseline() -> some View {
        alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Metric.iconBaseline }
    }
}
