import AppKit

/// Find in what a window shows (T-876, T-922): a web page or a note's text. The find bar's words, "2 of 14", and the search
/// behind them, a web page's or a note's.
@MainActor @Observable
final class PageFind {
    var shown = false { didSet { if shown != oldValue { onShown() } } }
    /// The menus follow: ⌘G and ⇧⌘G go to its matches while it shows.
    @ObservationIgnored var onShown: () -> Void = {}
    var query = ""
    /// The match shown, from 1; 0 with none.
    private(set) var index = 0
    private(set) var count = 0
    /// Bumped to give the field the keyboard again (⌘F while it shows).
    private(set) var focusAsked = 0
    /// Bumped each time a match is shown: a note scrolls to it.
    private(set) var moves = 0
    /// The window it finds in: its keys go to the bar.
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored let searcher: any PageSearcher
    @ObservationIgnored private var running: Task<Void, Never>?

    init(_ searcher: any PageSearcher) {
        self.searcher = searcher
        searcher.changed = { [weak self] in self?.pageChanged() }
    }

    /// The web page's search, in a PR's, an issue's or an artifact's window.
    var web: WebFind? { searcher as? WebFind }
    /// A note's search, in a file's window.
    var markdown: MarkdownFind? { searcher as? MarkdownFind }

    /// Matches past this aren't marked: a page's whole text in one word stays quick.
    nonisolated static let limit = 1000

    /// ⌘F: shows the bar, the field with the keyboard, the last words found again.
    func show() {
        shown = true
        focusAsked += 1
        search()
    }

    /// Escape or Done: the marks go, the page has the keyboard.
    func close() {
        shown = false
        run(.clear)
        searcher.focusPage()
    }

    /// The words changed: the first match from the top.
    func search() { run(query.isEmpty ? .clear : .search) }

    func next() { if shown, !query.isEmpty { run(.move(1)) } }

    func previous() { if shown, !query.isEmpty { run(.move(-1)) } }

    /// A new page, a frame that loaded, a note changed: its matches are found again.
    func pageChanged() { if shown, !query.isEmpty { run(.search) } }

    /// One run at a time: a run the next one replaced is skipped, or ends before the next starts, its match left where it is.
    private func run(_ op: FindOp) {
        let before = running
        before?.cancel()
        searcher.supersede()
        let query = query
        running = Task { [weak self, searcher] in
            await before?.value
            guard !Task.isCancelled else { return }
            let found = await searcher.run(op, query: query)
            guard let self, !Task.isCancelled else { return }
            (index, count) = found
            moves += 1
        }
    }

    /// Waits for the last op to end, its match brought into view: for the UI test.
    func finished() async { await running?.value }

    /// "2 of 14", "Not found", or nothing before a word is typed.
    var status: String {
        guard !query.isEmpty else { return "" }
        guard count > 0 else { return "Not found" }
        return "\(index) of \(count)\(count >= Self.limit ? "+" : "")"
    }
}

enum FindOp {
    /// Finds anew, the first match shown.
    case search
    /// Takes the marks away.
    case clear
    /// The next match (1) or the one before (-1), around.
    case move(Int)
}

/// What a find bar searches: a web page, a note.
@MainActor
protocol PageSearcher: AnyObject {
    /// What it finds changed on its own (a frame loaded): the bar searches again.
    var changed: () -> Void { get set }
    /// Does `op` for `query`: the match shown, from 1 (0 with none), and how many there are.
    func run(_ op: FindOp, query: String) async -> (index: Int, count: Int)
    /// The bar closed: the page takes the keyboard back.
    func focusPage()
    /// How many matches are marked, and how many apart as the one shown: what the user sees highlighted.
    func marks() async -> (all: Int, current: Int)
    /// A newer op is coming: a match still being brought into view stays where it is.
    func supersede()
}

extension PageSearcher {
    func supersede() {}
}

/// Where `query` is in `text`, without case, one after the other: the same matches counted and marked (T-922).
nonisolated enum FindMatches {
    static func ranges(of query: String, in text: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var found: [Range<String.Index>] = []
        var rest = text.startIndex..<text.endIndex
        while found.count < PageFind.limit, let range = text.range(of: query, options: [.caseInsensitive], range: rest) {
            found.append(range)
            rest = range.upperBound..<text.endIndex
        }
        return found
    }
}
