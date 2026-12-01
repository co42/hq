import AppKit
import WebKit

/// Find in a web page HQ shows (a PR, an issue, an artifact; T-876): every match marked, the one shown scrolled to, "2 of 14".
/// The page's text is searched by a script in its own world, so the page's scripts never see it.
@MainActor @Observable
final class WebFind {
    var shown = false { didSet { if shown != oldValue { onShown() } } }
    /// The menus follow: ⌘G and ⇧⌘G go to its matches while it shows.
    @ObservationIgnored var onShown: () -> Void = {}
    var query = ""
    /// The match shown, from 1; 0 with none.
    private(set) var index = 0
    private(set) var count = 0
    /// Bumped to give the field the keyboard again (⌘F while it shows).
    private(set) var focusAsked = 0
    @ObservationIgnored weak var web: WKWebView?
    @ObservationIgnored private var running: Task<Void, Never>?

    /// Matches past this aren't marked: a page's whole text in one word stays quick.
    static let limit = 1000

    /// ⌘F: shows the bar, the field with the keyboard, the last words found again.
    func show() {
        shown = true
        focusAsked += 1
        search()
    }

    /// Escape or Done: the marks go, the page has the keyboard.
    func close() {
        shown = false
        run(step: nil)
        if let web { web.window?.makeFirstResponder(web) }
    }

    /// The words changed: the first match from the top.
    func search() { run(step: query.isEmpty ? nil : 0) }

    func next() { if shown, !query.isEmpty { run(step: 1) } }

    func previous() { if shown, !query.isEmpty { run(step: -1) } }

    /// A new page, or the same one loaded again: its matches are found again.
    func pageChanged() { if shown, !query.isEmpty { run(step: 0) } }

    /// `step`: 0 searches anew, 1 or -1 moves, nil clears.
    private func run(step: Int?) {
        guard let web else { return }
        running?.cancel()
        let arguments: [String: Any] = ["query": query, "step": step ?? 0, "clear": step == nil, "limit": Self.limit,
                                        "all": Ink.findMatchCSS, "current": Ink.findCurrentCSS]
        running = Task { [weak self] in
            let answer = try? await web.callAsyncJavaScript(Self.script, arguments: arguments, contentWorld: Self.world)
            guard let self, !Task.isCancelled else { return }
            let found = answer as? [String: Any]
            index = (found?["index"] as? NSNumber)?.intValue ?? 0
            count = (found?["count"] as? NSNumber)?.intValue ?? 0
        }
    }

    /// How many matches the page marks, and whether the one shown is marked apart: what the user sees highlighted.
    func marks() async -> (all: Int, current: Int) {
        let script = "return [CSS.highlights.get('hq-find')?.size ?? 0, CSS.highlights.get('hq-find-current')?.size ?? 0]"
        let answer = try? await web?.callAsyncJavaScript(script, arguments: [:], contentWorld: Self.world)
        let sizes = (answer as? [NSNumber])?.map(\.intValue) ?? []
        return (sizes.first ?? 0, sizes.last ?? 0)
    }

    /// "2 of 14", "Not found", or nothing before a word is typed.
    var status: String {
        guard !query.isEmpty else { return "" }
        guard count > 0 else { return "Not found" }
        return "\(index) of \(count)\(count >= Self.limit ? "+" : "")"
    }

    private static let world = WKContentWorld.world(name: "hq-find")

    /// Visible text, joined across elements, matched without case; each match a range, marked with the CSS Custom
    /// Highlight API, the one shown selected when the page can't mark.
    private static let script = """
        const S = window.__hqFind || (window.__hqFind = { ranges: [], index: -1, query: "" });
        const unmark = () => { try { CSS.highlights.delete("hq-find"); CSS.highlights.delete("hq-find-current"); } catch (e) {} };
        if (clear) { unmark(); S.ranges = []; S.index = -1; S.query = ""; return { index: 0, count: 0 }; }
        if (!S.sheet) {
          try {
            S.sheet = new CSSStyleSheet();
            S.sheet.replaceSync(`::highlight(hq-find) { ${all} } ::highlight(hq-find-current) { ${current} }`);
            document.adoptedStyleSheets = [...document.adoptedStyleSheets, S.sheet];
          } catch (e) {}
        }
        const stale = S.ranges.some(r => !r.startContainer.isConnected);
        if (step === 0 || query !== S.query || stale) {
          const shown = new Map();
          const visible = el => {
            if (!shown.has(el)) shown.set(el, !/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(el.tagName)
              && (!el.checkVisibility || el.checkVisibility({ visibilityProperty: true })));
            return shown.get(el);
          };
          const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT,
            { acceptNode: n => n.parentElement && visible(n.parentElement) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT });
          const nodes = [], starts = [];
          let text = "";
          while (walker.nextNode()) { nodes.push(walker.currentNode); starts.push(text.length); text += walker.currentNode.data; }
          const at = offset => {
            let low = 0, high = nodes.length - 1;
            while (low < high) { const mid = (low + high + 1) >> 1; if (starts[mid] <= offset) low = mid; else high = mid - 1; }
            return [nodes[low], offset - starts[low]];
          };
          const hay = text.toLowerCase(), needle = query.toLowerCase();
          const ranges = [];
          for (let from = hay.indexOf(needle); needle && from >= 0 && ranges.length < limit; from = hay.indexOf(needle, from + needle.length)) {
            const range = new Range();
            range.setStart(...at(from));
            const [node, offset] = at(from + needle.length - 1);
            range.setEnd(node, offset + 1);
            ranges.push(range);
          }
          S.ranges = ranges;
          S.query = query;
          S.index = ranges.length ? 0 : -1;
        } else if (S.ranges.length) {
          S.index = (S.index + step + S.ranges.length) % S.ranges.length;
        }
        unmark();
        if (S.index < 0) return { index: 0, count: 0 };
        const shownRange = S.ranges[S.index];
        try {
          CSS.highlights.set("hq-find", new Highlight(...S.ranges));
          CSS.highlights.set("hq-find-current", new Highlight(shownRange));
        } catch (e) {
          const selection = getSelection();
          selection.removeAllRanges();
          selection.addRange(shownRange);
        }
        const box = shownRange.getBoundingClientRect();
        if (box.top < 0 || box.bottom > innerHeight || box.left < 0 || box.right > innerWidth) {
          const element = shownRange.startContainer.parentElement;
          if (element) element.scrollIntoView({ block: "center", inline: "nearest" });
        }
        return { index: S.index + 1, count: S.ranges.length };
        """
}
