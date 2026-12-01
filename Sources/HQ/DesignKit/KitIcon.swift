import AppKit
import HQKit
import SwiftUI

/// Every SF Symbol HQ uses, named once. The self-test checks that each exists.
enum KitIcon: String, CaseIterable {
    // Toolbar and page
    case new = "plus"
    case remove = "minus"
    case addTask = "plus.circle.fill"
    case markRead = "checkmark.circle"
    case bell = "bell"
    case bellFill = "bell.fill"
    case reminder = "alarm"
    case later = "clock"
    case newReminder = "alarm.waves.left.and.right"
    case markUnread = "envelope.badge"
    case edit = "pencil"
    case more = "ellipsis"
    case important = "flag"
    case importantOn = "flag.fill"
    case pickDate = "calendar"
    case search = "magnifyingglass"
    case closedSessions = "clock.arrow.circlepath"
    /// The Archive (T-471): its button, an archived task's mark, Unarchive.
    case archive = "archivebox"
    case unarchive = "tray.and.arrow.up"
    /// Roles, on the Sessions header and in a role chip: playing a role.
    case roles = "theatermasks"
    case role = "theatermasks.fill"
    case disclosure = "chevron.right"
    case disclosed = "chevron.down"
    /// A story's filter, off and on: only its Blocked and doing tasks (2026-11-12).
    case storyFilter = "line.3.horizontal.decrease.circle"
    case storyFilterOn = "line.3.horizontal.decrease.circle.fill"
    /// A task no session works on: the plain avatar in its face slot.
    case noSession = "person.fill"
    // Section tiles
    case sessions = "sparkles"
    case files = "doc.on.doc.fill"
    case tasks = "checklist"
    // Rows
    case startSession = "apple.terminal"
    case description = "text.alignleft"
    case toBacklog = "tray.and.arrow.down"
    case trash = "trash"
    case project = "shippingbox"
    case tag = "tag"
    case pin = "pin"
    case pinned = "pin.fill"
    // Outputs
    case file = "doc.text"
    case fileTile = "doc.text.fill"
    case artifact = "globe"
    case pullRequest = "arrow.triangle.pull"
    case merged = "arrow.triangle.merge"
    case closedPR = "xmark.circle"
    case issue = "smallcircle.filled.circle"
    case checkPassed = "checkmark.circle.fill"
    case checkFailed = "xmark.circle.fill"
    case checkRunning = "circle.dotted"
    case allReviewed = "checkmark.seal.fill"
    // Actions
    case copy = "document.on.document"
    /// A table or a diagram to the whole sheet, and an expanded diagram's zoom (T-490).
    case expand = "arrow.up.left.and.arrow.down.right"
    /// A note's card to the sheet's width, and back (T-523).
    case widen = "arrow.left.and.right"
    case narrow = "arrow.right.and.line.vertical.and.arrow.left"
    case zoomIn = "plus.magnifyingglass"
    case zoomOut = "minus.magnifyingglass"
    /// Markdown callouts' kinds (T-368).
    case calloutNote = "info.circle"
    case calloutTip = "lightbulb"
    case calloutWarning = "exclamationmark.triangle"
    case calloutDanger = "xmark.octagon"
    case calloutQuestion = "questionmark.circle"
    case calloutQuote = "quote.opening"
    case openExternal = "arrow.up.right.square"
    case close = "xmark"
    case back = "chevron.backward"
    case reload = "arrow.clockwise"
    case unlink = "minus.circle.fill"
    /// Blocked, and what a task is blocked by.
    case blocked = "minus.circle"
    /// One task after another.
    case after = "arrow.down"
    case link = "link"
    case slack = "text.bubble"
    case copied = "checkmark"
    case randomize = "dice"
    case filter = "line.3.horizontal.decrease"
    case importItem = "square.and.arrow.down"
    // Health and Settings
    case problem = "exclamationmark.triangle.fill"
    case pending = "circle.dashed"
    case plugin = "puzzlepiece.extension"
    case vault = "books.vertical"
    case general = "gearshape"
    case appearance = "paintpalette"
    case keyboard = "keyboard"
    case ghostty = "terminal"
    case checked = "checkmark.square.fill"
    case unchecked = "square"

    var name: String { rawValue }

    /// Drawn by HQ, not an SF Symbol: the pull request glyph (T-868, Co).
    var isDrawn: Bool { self == .pullRequest }

    var image: Image { isDrawn ? Image(nsImage: PullRequestGlyph.image(12)) : Image(systemName: rawValue) }

    var nsImage: NSImage? {
        isDrawn ? PullRequestGlyph.image(13) : NSImage(systemSymbolName: rawValue, accessibilityDescription: nil)
    }

    /// Symbol sizes in AppKit rows: `.row` for row actions and type icons, `.mark` for the open arrow and pill icons.
    enum RowSize { case row, mark }

    /// Made once per size and weight: rows ask on every update.
    func nsImage(_ size: RowSize, weight: NSFont.Weight = .regular) -> NSImage? {
        if isDrawn { return PullRequestGlyph.image(size == .row ? 12 : 11) }
        let key = "\(rawValue) \(size) \(weight.rawValue)"
        if let image = Self.rowImages[key] { return image }
        let image = nsImage?.withSymbolConfiguration(.init(pointSize: size == .row ? 11 : 10, weight: weight))
        Self.rowImages[key] = image
        return image
    }

    private static var rowImages: [String: NSImage?] = [:]

    /// Tasks' toggles (T-471): the backlog glyph's dashed ring, the done glyph's check.
    static let showBacklog = KitIcon.pending
    static let showDone = KitIcon.markRead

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
    init(_ title: String, icon: KitIcon) {
        self.init(title, systemImage: icon.rawValue)
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, icon: KitIcon, action: @escaping () -> Void) {
        self.init(title, systemImage: icon.rawValue, action: action)
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ title: String, icon: KitIcon) {
        self.init(title, systemImage: icon.rawValue)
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
}
