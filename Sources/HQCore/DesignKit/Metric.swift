import AppKit
import HQKit
import SwiftUI

/// Sizes.
nonisolated enum Metric {
    /// A markdown table's hairline between rows, as thick as SwiftUI's Divider at any zoom.
    static let tableRule: CGFloat = 1
    /// Status glyphs: one size and one stroke for the whole family.
    static var glyph: CGFloat { 14 * Zoom.factor }
    static var glyphSlot: CGFloat { 16 * Zoom.factor }
    static var glyphStroke: CGFloat { 1.5 * Zoom.factor }
    /// A status glyph drawn from Phosphor: its ring spans 216/256 of the box, so this box draws a `glyph`-wide ring.
    static var glyphBox: CGFloat { glyph * 256 / 216 }
    /// Icon boxes (T-869): a Phosphor glyph spans 208/256 of its box and its bold stroke is 24/256, so the box sets both.
    /// Header buttons and the modal's (a 1.5 pt stroke, as the status glyphs').
    static var icon: CGFloat { 16 * Zoom.factor }
    /// Link chips, checks, the section bar, small buttons in rows; drawn centered over a 12 pt slot.
    static var iconRow: CGFloat { 14 * Zoom.factor }
    /// A card's marks (reminder, description, filter, chevron), pill icons and kind tiles.
    static var iconMark: CGFloat { 13 * Zoom.factor }
    /// On a section's 24 pt tile.
    static var iconTile: CGFloat { 15 * Zoom.factor }
    /// The native toolbar's and Settings' tabs: they don't zoom.
    static let iconToolbar: CGFloat = 18
    /// A toolbar item's glass, as the system draws it around New and Reminders: Projects draws its own to match (T-927).
    static let toolbarGlass: CGFloat = 36
    /// An empty state's icon (`ContentUnavailableView`, `AllClear`).
    static var iconLarge: CGFloat { 36 * Zoom.factor }
    /// Beside a large field or title: Quick Open's search, Setup's rows.
    static var iconField: CGFloat { 20 * Zoom.factor }
    /// How far below an icon's middle the text's baseline sits, beside Body 13: half its capitals.
    static var iconBaseline: CGFloat { 4.5 * Zoom.factor }
    static var unreadDot: CGFloat { 8 * Zoom.factor }
    static var lineGap: CGFloat { 2 * Zoom.factor }
    /// How far a hover plate reaches outside a face or a glyph; a key's sideways and up and down.
    static var plateOutset: CGFloat { 3 * Zoom.factor }
    static var keyPlate: CGSize { CGSize(width: 4 * Zoom.factor, height: 2 * Zoom.factor) }
    static var chipHeight: CGFloat { 18 * Zoom.factor }
    /// The page: at most this wide, centered, with its side margins.
    static var pageMax: CGFloat { 1240 * Zoom.factor }
    static var pageMargin: CGFloat { 28 * Zoom.factor }
    static var pageMarginNarrow: CGFloat { 20 * Zoom.factor }
    /// Below this window width the page takes the narrow margins.
    static var narrowWindow: CGFloat { 900 * Zoom.factor }
    /// Session cards: fixed height; as many columns as cards of at least `cardMin` fit, `cardColumns` at most (T-901).
    static var card: CGFloat { 68 * Zoom.factor }
    static var cardGap: CGFloat { 12 * Zoom.factor }
    static var cardMin: CGFloat { 340 * Zoom.factor }
    static let cardColumns = 4
    /// A team on its card: the faces in its tray, the toggle after them, their state badges.
    static var faceTeam: CGFloat { 26 * Zoom.factor }
    static var teamToggle: CGFloat { 26 * Zoom.factor }
    static var teamBadge: CGFloat { 13 * Zoom.factor }
    /// A card's chips keep at least this much beside its team's faces.
    static var teamName: CGFloat { 190 * Zoom.factor }
    /// An open team's rows: their height, their face, and how far each level sits in.
    static var teamRow: CGFloat { 34 * Zoom.factor }
    static var faceTeamRow: CGFloat { 24 * Zoom.factor }
    static var teamIndent: CGFloat { 28 * Zoom.factor }
    /// A session card's state capsule.
    static var statePill: CGFloat { 22 * Zoom.factor }
    /// Card shadows: a contact shadow, and a soft far one (deeper while lifted).
    static var shadowNearRadius: CGFloat { 1 * Zoom.factor }
    static var shadowNearY: CGFloat { 1 * Zoom.factor }
    static var shadowFarRadius: CGFloat { 12 * Zoom.factor }
    static var shadowFarY: CGFloat { 4 * Zoom.factor }
    static var shadowLiftRadius: CGFloat { 20 * Zoom.factor }
    static var shadowLiftY: CGFloat { 8 * Zoom.factor }
    /// A lit card's far shadow (Settings › Appearance): wider and lower.
    static var shadowLitRadius: CGFloat { 22 * Zoom.factor }
    static var shadowLitY: CGFloat { 8 * Zoom.factor }
    /// The glow of a card that needs the user.
    static var glowRadius: CGFloat { 14 * Zoom.factor }
    /// How far below its card the glow falls while state light is on.
    static var glowFall: CGFloat { 4 * Zoom.factor }
    /// How far past its edges a card's widest shadow or glow can reach.
    static var shadowReach: CGFloat { shadowLitRadius * 3 + shadowLitY }
    /// The room over the page's first section, and the sky behind the top of the page.
    static var pageTop: CGFloat { 8 * Zoom.factor }
    static var skyHeight: CGFloat { 420 * Zoom.factor }
    /// The sky's glow at the window's foot (Settings › Appearance).
    static var groundHeight: CGFloat { 360 * Zoom.factor }
    /// Synthwave's scanlines over the sky: a beam every few points, in window points at any zoom, on the screen's pixels.
    static let scanPitch: CGFloat = 3
    /// Synthwave's film grain: a tile of this many points, a grain a point, in window points at any zoom.
    static let grainTile: CGFloat = 64
    /// A section's symbol tile beside its title.
    static var sectionTile: CGFloat { 24 * Zoom.factor }
    /// A pinned header, slimmer under the toolbar (T-644): its tile and its controls.
    static var pinnedTile: CGFloat { 18 * Zoom.factor }
    static var pinnedControl: CGFloat { 26 * Zoom.factor }
    /// An empty list's message alone in its card: on the grid, whatever its text measures.
    static var allClear: CGFloat { 96 * Zoom.factor }
    /// A PR's, a file's or an artifact's kind tile at the start of its row.
    static var kindTile: CGFloat { 20 * Zoom.factor }
    /// The rail joining a stack's kind tiles, and the room it leaves each tile.
    static var stackRail: CGFloat { 2 * Zoom.factor }
    static var stackRailGap: CGFloat { 3 * Zoom.factor }
    /// The floating section bar under the toolbar.
    static var sectionBar: CGFloat { 32 * Zoom.factor }
    /// A window at least this wide has room for the section bar in the toolbar, between New and the search.
    static var sectionBarWindow: CGFloat { 960 * Zoom.factor }
    static var sectionBarItem: CGFloat { 28 * Zoom.factor }
    /// A section bar item's count of what waits on the user (T-963).
    static var waitCount: CGFloat { 16 * Zoom.factor }
    /// The widest the Projects button's words get while it filters: a long project name is cut (T-899).
    static var projectsLabel: CGFloat { 160 * Zoom.factor }
    /// The color dot in a project's or a tag's chip.
    static var labelDot: CGFloat { 6 * Zoom.factor }
    /// Faces.
    static var faceCard: CGFloat { 44 * Zoom.factor }
    /// A face in a row, and the outline's column for faces: the face cell places itself at a card's end.
    static var faceRow: CGFloat { 22 * Zoom.factor }
    /// A face in a list window's row: Closed Sessions', a task's On it, a session's team.
    static var faceListRow: CGFloat { faceRow + Space.xs }
    /// A selected card's ring, as a session card's.
    static var selectionRing: CGFloat { 2 * Zoom.factor }
    /// A selected card the focus isn't on, among several: half the selection ring (2026-11-20, T-708).
    static var keptRing: CGFloat { 1 * Zoom.factor }
    static var faceChip: CGFloat { 16 * Zoom.factor }
    /// A face in a menu: the menu bar icon's Focus items. Menus don't zoom.
    static let faceMenu: CGFloat = 16
    static var faceModal: CGFloat { 72 * Zoom.factor }
    /// The toolbar's who waits (T-655): a face, the button around it, and how many show before "+2".
    static var faceWaiting: CGFloat { 24 * Zoom.factor }
    static var waitingButton: CGFloat { 32 * Zoom.factor }
    static let waitingShown = 3
    static var badgeRing: CGFloat { 2 * Zoom.factor }
    /// How many PRs are stacked on a base, on its kind tile's corner.
    static var stackCount: CGFloat { 12 * Zoom.factor }
    /// Pull requests: two cards side by side from this content width; fixed columns in each row.
    static var prSideBySide: CGFloat { 1100 * Zoom.factor }
    static var prRow: CGFloat { 40 * Zoom.factor }
    /// The rows of PRs, files and artifacts: one line for files and artifacts; a fixed status or date column, then the key.
    static var itemRow: CGFloat { 32 * Zoom.factor }
    static var rowStatus: CGFloat { 176 * Zoom.factor }
    /// A PR row's checks: a glyph, and how many failed (T-870).
    static var rowChecks: CGFloat { 36 * Zoom.factor }
    /// A PR row's new comments: a bubble and how many (T-893).
    static var rowNew: CGFloat { 32 * Zoom.factor }
    /// The rows' date column, before the key: "9m", "3h", "2d" (T-939).
    static var rowDate: CGFloat { 32 * Zoom.factor }
    /// The toolbar's Reminders popover (T-893): its width, and how tall its list grows before it scrolls.
    static var remindersWidth: CGFloat { 360 * Zoom.factor }
    static var remindersHeight: CGFloat { 420 * Zoom.factor }
    /// A PR group's label line in the inbox (T-868).
    static var prGroupLabel: CGFloat { 20 * Zoom.factor }
    static var rowKey: CGFloat { 52 * Zoom.factor }
    /// A card's rows that scroll inside it fade over this much at an edge where rows go on.
    static var listFade: CGFloat { 16 * Zoom.factor }
    /// Buttons, toggles, pop-ups and searches on the right of a section's title.
    static var headerControl: CGFloat { 28 * Zoom.factor }
    /// The outline: a card's first line with its padding above and below.
    static var outlineRow: CGFloat { 36 * Zoom.factor }
    /// A card's first line: the glyph, the key, the title and what's at its end.
    static var cardLine: CGFloat { 20 * Zoom.factor }
    /// A card's padding: left and right of its content, all four sides of a story's header (to its face, its end controls
    /// and a folded story's progress, T-962), above and below a top-level task's one line (2026-12-01, T-864).
    static var cardPadding: CGFloat { 12 * Zoom.factor }
    /// A subtask's card, in from its parent's (but a story's own subtasks).
    static var subtaskIndent: CGFloat { 24 * Zoom.factor }
    /// A story's tray: its padding around the header and its subtasks.
    static var storyTrayPadding: CGFloat { 10 * Zoom.factor }
    /// A dragged task over a card's top or bottom edge, this deep, goes between cards; over the rest, onto the card.
    static var dropEdge: CGFloat { 8 * Zoom.factor }
    /// The fold chevron and the face at a card's end.
    static var cardEndControl: CGFloat { 20 * Zoom.factor }
    /// A list's header row: its title line and 12 pt to its card.
    static var outlineHeader: CGFloat { 44 * Zoom.factor }
    /// A list's header alone, with no card under it.
    static var outlineHeaderBar: CGFloat { outlineHeader - Space.md }
    /// Above the Backlog's header: the space between sections.
    static var outlineQuick: CGFloat { 36 * Zoom.factor }
    /// The dashes of the new task's card edge.
    static var newCardDash: [CGFloat] { [4 * Zoom.factor, 3 * Zoom.factor] }
    static var outlineEmpty: CGFloat { 36 * Zoom.factor }
    /// A block's tray: its padding around its header and its subtasks.
    static var trayPadding: CGFloat { 8 * Zoom.factor }
    /// Between two task cards in the outline.
    static var taskGap: CGFloat { 8 * Zoom.factor }
    /// Around a story in the list: stories read apart (2026-12-01, T-864).
    static var storyGap: CGFloat { 16 * Zoom.factor }
    /// A story's progress line in its window, under its title.
    static var storyLine: CGFloat { 28 * Zoom.factor }
    /// A top-level task's header: two lines beside its face, open, folded or blocked alike (2026-12-07, Co).
    static var rootHeader: CGFloat { 58 * Zoom.factor }
    /// A top-level task's face, beside both its lines.
    static var faceRoot: CGFloat { 32 * Zoom.factor }
    /// A top-level task's progress bar on its second line, and its height.
    static var rootBar: CGFloat { 150 * Zoom.factor }
    static var rootBarHeight: CGFloat { 6 * Zoom.factor }
    /// A subtask's progress column: its bar alone.
    static var meterBar: CGFloat { 52 * Zoom.factor }
    /// Between two states' parts in a progress bar, the same on every bar.
    static var progressGap: CGFloat { 3 * Zoom.factor }
    /// The fade from a row's line to the zone's links and buttons over it.
    static var zoneFade: CGFloat { 16 * Zoom.factor }
    /// A Blocked task's reason, under its title.
    static var reasonLine: CGFloat { 18 * Zoom.factor }
    /// Hover actions in a row: a 22 pt hit area each.
    static var rowAction: CGFloat { 22 * Zoom.factor }
    static var quickOpenWidth: CGFloat { 560 * Zoom.factor }
    static var quickOpenHeight: CGFloat { 432 * Zoom.factor }
    static var quickOpenRow: CGFloat { 36 * Zoom.factor }
    static var searchWidth: CGFloat { 200 * Zoom.factor }
    /// The find bar floating at a page's foot (T-923).
    static var findBar: CGFloat { 36 * Zoom.factor }
    /// How far it floats above the page's foot, and how much of the page's foot it covers, which a match scrolls clear of.
    static var findBarInset: CGFloat { 12 * Zoom.factor }
    static var findBarClearance: CGFloat { findBar + 2 * findBarInset }
    /// A search field in a list's header or the find bar.
    static var searchField: CGFloat { 180 * Zoom.factor }
    /// The Archive's search field: Quick Open's size of field, on a card (T-471).
    static var archiveField: CGFloat { 44 * Zoom.factor }
    static var listSearchMin: CGFloat { 96 * Zoom.factor }
    /// Link…'s list in its popover.
    static var linkPicker: CGFloat { 280 * Zoom.factor }
    /// A picker's popover: When, Projects.
    static var pickerWidth: CGFloat { 300 * Zoom.factor }
    /// The Projects popover's projects, before they scroll (T-910).
    static var projectsList: CGFloat { 416 * Zoom.factor }
    /// A linked task's chip in a pull request's header, before it truncates.
    static var linkedTaskMax: CGFloat { 240 * Zoom.factor }
    /// A row's quiet detail in a window, before it truncates: a session's state under a task.
    static var rowDetailMax: CGFloat { 240 * Zoom.factor }
    /// Back's title in a window's header, before it truncates.
    static var backTitleMax: CGFloat { 220 * Zoom.factor }
    /// The field + opens after a list of tags.
    static var tagField: CGFloat { 140 * Zoom.factor }
    // Sheets and Settings grow with the zoom, as what they hold does (T-446, T-448).
    static var settingsWidth: CGFloat { 520 * Zoom.factor }
    /// Settings › Projects: a list of projects beside the selected one (T-863), wider and taller than a form.
    static var settingsProjectsWidth: CGFloat { 680 * Zoom.factor }
    static var settingsProjectsHeight: CGFloat { 560 * Zoom.factor }
    static var settingsProjectList: CGFloat { 200 * Zoom.factor }
    /// A slider's value beside it in Settings: "200%".
    static var settingsValue: CGFloat { 40 * Zoom.factor }
    /// A secret pasted in Settings, the Slack token.
    static var settingsField: CGFloat { 240 * Zoom.factor }
    static var sheetWidth: CGFloat { 480 * Zoom.factor }
    static let windowMin = CGSize(width: 720, height: 600)
    /// The modal: this share of the window's content, at least `modalMin`.
    static let modalShare: CGFloat = 0.88
    static var modalMin: CGSize { zoomed(720, 520) }
    /// What the modal may take of a window this big: all of it, `modalMin` before the window is measured (T-544).
    static func modalRoom(window: CGSize) -> CGSize {
        CGSize(width: window.width > 0 ? window.width : modalMin.width, height: window.height > 0 ? window.height : modalMin.height)
    }
    /// An item's modal in a window this big: `modalShare` of it, at least `modalMin`, never past the window.
    static func modalSize(window: CGSize) -> CGSize {
        let room = modalRoom(window: window)
        return CGSize(width: min(room.width, max(modalMin.width, (room.width * modalShare).rounded())),
                      height: min(room.height, max(modalMin.height, (room.height * modalShare).rounded())))
    }
    /// New Reminder…: what, its links, when, then its buttons.
    static var reminderSheet: CGSize { zoomed(560, 240) }
    /// New Task…: the title, a description, the list, the project and the links, then its buttons.
    static var taskSheet: CGSize { zoomed(560, 368) }
    /// New File…: its title, then its buttons.
    static var fileSheet: CGSize { zoomed(560, 160) }
    /// Import Artifact…: its link with a word on it, its title, then its buttons.
    static var importSheet: CGSize { zoomed(560, 212) }
    /// Start a Session: name, folder, role, parent, history, the first message, then its buttons.
    static var startSheet: CGSize { zoomed(720, 600) }
    private static func zoomed(_ width: CGFloat, _ height: CGFloat) -> CGSize { CGSize(width: width * Zoom.factor, height: height * Zoom.factor) }
    /// Its pop-ups, one width, so a long folder or session name never pushes the form past the sheet.
    static var startPicker: CGFloat { 260 * Zoom.factor }
    /// The Roles modal's list card, beside the role from this modal width, above it under.
    static var rolesList: CGFloat { 260 * Zoom.factor }
    static var rolesSideBySide: CGFloat { 900 * Zoom.factor }
    static var roleRow: CGFloat { 44 * Zoom.factor }
    /// A team's level in a menu: its sessions' faces step in by this.
    static let menuIndent: CGFloat = 16
    static var modalHeader: CGFloat { 52 * Zoom.factor }
    /// An answer form's body scrolls past the modal's page less this: its padding, the session's face and name, the form's
    /// title, tabs, fields and buttons.
    static var answerChrome: CGFloat { 340 * Zoom.factor }
    /// An answer form's body is never shorter than this, on the smallest window.
    static var answerBodyMin: CGFloat { 160 * Zoom.factor }
    /// A push button's height in the modal's header.
    static var modalButton: CGFloat { 24 * Zoom.factor }
    /// The header's side margin: as far as its buttons sit from the top, so they nest in the sheet's round corners.
    static var modalEdge: CGFloat { (modalHeader - modalButton) / 2 }
    /// The modal's text column, and a note's card at most (T-470): its text `noteInset` in from its sides and bottom,
    /// `Space.section` from its top, a 680 pt column, Obsidian's readable width (2026-11-16, T-523).
    static var pageWidth: CGFloat { 760 * Zoom.factor }
    static var noteInset: CGFloat { 40 * Zoom.factor }
    /// An expanded table's column at its widest before its cells wrap (T-490).
    static var expandedColumn: CGFloat { 320 * Zoom.factor }
    /// A table cut by its column fades this far into the card at the cut (T-490).
    static var cutFade: CGFloat { 24 * Zoom.factor }
    /// Labels in the task modal's property grid.
    static var propertyLabel: CGFloat { 72 * Zoom.factor }
    static var boxRow: CGFloat { 32 * Zoom.factor }
    /// A row in a list window: Closed Sessions', a session's team, the Files card's foot.
    static var listRow: CGFloat { boxRow + Space.xs }
    /// A question's header column in the answer form's summary.
    static var answerLabel: CGFloat { boxRow * 3 }
    /// A line a hairline wide: a tile's rim, a card's sheen, a dashed outline.
    static let hairline: CGFloat = 1
    /// A task's glyph beside a window's title, up to the title's size.
    static let pageGlyphScale: CGFloat = 1.25
    /// A markdown editor in a row grows with its text up to this, then scrolls.
    static var editorMaximum: CGFloat { 480 * Zoom.factor }
    static var messageEditor: CGFloat { 200 * Zoom.factor }
    /// New Task's description field: four lines, then it scrolls.
    static var noteField: CGFloat { 84 * Zoom.factor }
    /// A Mermaid diagram while it's drawn the first time.
    static var diagramPlaceholder: CGFloat { 120 * Zoom.factor }
    /// The bar beside a quote.
    static var quoteBar: CGFloat { 3 * Zoom.factor }
    /// Markdown's room (T-529): between blocks, between list items, and added between a paragraph's lines.
    static var markdownBlock: CGFloat { 16 * Zoom.factor }
    static var markdownItem: CGFloat { 6 * Zoom.factor }
    static var markdownLine: CGFloat { 2 * Zoom.factor }
    /// A chip's or count's inner padding, in SwiftUI and AppKit rows.
    static var pillPadding: CGFloat { 6 * Zoom.factor }
    static var pillIcon: CGFloat { 12 * Zoom.factor }
    /// Outline row parts that hide before the title shrinks under `titleMinimum`.
    static var titleMinimum: CGFloat { 120 * Zoom.factor }
    /// A chip's gap in flowing lists.
    static var chipGap: CGFloat { 6 * Zoom.factor }
}
