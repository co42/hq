import AppKit
import WebKit

/// Find in a web page HQ shows (a PR, an issue, an artifact; T-876): every match marked, the one shown scrolled to, "2 of 14".
/// Every frame is searched, the page's own and those it embeds (claude.ai draws an artifact in one), by a script in its own
/// world, so the page's scripts never see it.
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
    /// The page's frames that said hello, the page's own first; each document its own id.
    @ObservationIgnored private var frames: [Frame] = []
    /// Matches in each frame, in `frames`' order.
    @ObservationIgnored private var counts: [Int] = []

    private struct Frame {
        let id: String
        let info: WKFrameInfo
    }

    /// Matches past this aren't marked: a page's whole text in one word stays quick.
    static let limit = 1000

    /// Puts the find script in every frame a web view will load; call before the view is made.
    func prepare(_ configuration: WKWebViewConfiguration) {
        frames = []
        counts = []
        let content = configuration.userContentController
        content.addUserScript(WKUserScript(source: Self.frameScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: Self.world))
        content.add(Hello(find: self), contentWorld: Self.world, name: "hqFind")
    }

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
        if let web { web.window?.makeFirstResponder(web) }
    }

    /// The words changed: the first match from the top.
    func search() { run(query.isEmpty ? .clear : .search) }

    func next() { if shown, !query.isEmpty { run(.move(1)) } }

    func previous() { if shown, !query.isEmpty { run(.move(-1)) } }

    /// A new page, a frame that loaded, or the same page again: its matches are found again.
    func pageChanged() { if shown, !query.isEmpty { run(.search) } }

    private enum Op {
        case search, clear
        case move(Int)
    }

    private func run(_ op: Op) {
        guard web != nil else { return }
        running?.cancel()
        running = Task { [weak self] in await self?.perform(op) }
    }

    private func perform(_ op: Op) async {
        var position: Int
        switch op {
        case .clear:
            for frame in frames { _ = await call(frame, "clear") }
            guard !Task.isCancelled else { return }
            (index, count) = (0, 0)
            return
        case .search:
            var found: [Int] = []
            for frame in frames { found.append(await call(frame, "find") ?? -1) }
            guard !Task.isCancelled else { return }
            keep(found)
            position = counts.contains { $0 > 0 } ? 0 : -1
        case .move(let step):
            guard count > 0 else { return }
            position = (index - 1 + step + count) % count
        }
        // Each frame marks its matches; the one holding the match shown marks it apart and scrolls to it.
        var found: [Int] = [], start = 0
        for (frame, matches) in zip(frames, counts) {
            let local = position >= start && position < start + matches ? position - start : -1
            found.append(await call(frame, "show", current: local) ?? -1)
            start += matches
        }
        guard !Task.isCancelled else { return }
        keep(found)
        count = counts.reduce(0, +)
        index = count > 0 ? min(max(position, 0), count - 1) + 1 : 0
    }

    /// The frames' counts; a frame gone (-1) is dropped.
    private func keep(_ found: [Int]) {
        let alive = found.indices.filter { found[$0] >= 0 }
        frames = alive.map { frames[$0] }
        counts = alive.map { found[$0] }
    }

    /// Runs `op` in a frame: its count of matches, nil when the frame went or holds another document.
    private func call(_ frame: Frame, _ op: String, current: Int = -1) async -> Int? {
        let arguments: [String: Any] = ["id": frame.id, "op": op, "query": query, "current": current, "limit": Self.limit,
                                        "all": Ink.findMatchCSS, "shown": Ink.findCurrentCSS]
        let script = "const S = window.__hqFind; return S && S.id === id ? S.run(op, query, current, limit, all, shown) : null"
        let answer = try? await web?.callAsyncJavaScript(script, arguments: arguments, in: frame.info, contentWorld: Self.world)
        return (answer as? NSNumber)?.intValue
    }

    /// A frame's document loaded: it joins, the page's own first.
    fileprivate func hello(_ id: String, _ info: WKFrameInfo) {
        let frame = Frame(id: id, info: info)
        if info.isMainFrame {
            frames.insert(frame, at: 0)
            counts.insert(0, at: 0)
        } else {
            frames.append(frame)
            counts.append(0)
        }
        pageChanged()
    }

    /// How many matches the page marks, and how many are marked apart as the one shown: what the user sees highlighted.
    func marks() async -> (all: Int, current: Int) {
        let script = """
            const S = window.__hqFind;
            if (!S || S.id !== id) return null;
            return [CSS.highlights.get('hq-find')?.size ?? 0, CSS.highlights.get('hq-find-current')?.size ?? 0];
            """
        var all = 0, current = 0
        for frame in frames {
            let answer = try? await web?.callAsyncJavaScript(script, arguments: ["id": frame.id], in: frame.info, contentWorld: Self.world)
            let sizes = (answer as? [NSNumber])?.map(\.intValue) ?? []
            all += sizes.first ?? 0
            current += sizes.last ?? 0
        }
        return (all, current)
    }

    /// "2 of 14", "Not found", or nothing before a word is typed.
    var status: String {
        guard !query.isEmpty else { return "" }
        guard count > 0 else { return "Not found" }
        return "\(index) of \(count)\(count >= Self.limit ? "+" : "")"
    }

    private static let world = WKContentWorld.world(name: "hq-find")

    /// A frame's document says hello with its id.
    private final class Hello: NSObject, WKScriptMessageHandler {
        weak var find: WebFind?

        init(find: WebFind) { self.find = find }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let id = message.body as? String else { return }
            find?.hello(id, message.frameInfo)
        }
    }

    /// In each frame: its visible text, joined across elements, matched without case; each match a range, marked with the
    /// CSS Custom Highlight API, the one shown selected when the frame can't mark.
    private static let frameScript = """
        (() => {
          const S = window.__hqFind = { id: Math.random().toString(36).slice(2) + Date.now().toString(36), ranges: [], query: "" };
          const unmark = () => { try { CSS.highlights.delete("hq-find"); CSS.highlights.delete("hq-find-current"); } catch (e) {} };
          const find = (query, limit) => {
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
          };
          S.run = (op, query, current, limit, all, shown) => {
            unmark();
            if (op === "clear") { S.ranges = []; S.query = ""; return 0; }
            if (!S.sheet) {
              try {
                S.sheet = new CSSStyleSheet();
                S.sheet.replaceSync(`::highlight(hq-find) { ${all} } ::highlight(hq-find-current) { ${shown} }`);
                document.adoptedStyleSheets = [...document.adoptedStyleSheets, S.sheet];
              } catch (e) {}
            }
            if (op === "find" || query !== S.query || S.ranges.some(r => !r.startContainer.isConnected)) find(query, limit);
            if (!S.ranges.length) return 0;
            const range = S.ranges[current];
            try {
              CSS.highlights.set("hq-find", new Highlight(...S.ranges));
              if (range) CSS.highlights.set("hq-find-current", new Highlight(range));
            } catch (e) {
              if (range) { const selection = getSelection(); selection.removeAllRanges(); selection.addRange(range); }
            }
            if (range) {
              const box = range.getBoundingClientRect();
              if (box.top < 0 || box.bottom > innerHeight || box.left < 0 || box.right > innerWidth) {
                const element = range.startContainer.parentElement;
                if (element) element.scrollIntoView({ block: "center", inline: "nearest" });
              }
            }
            return S.ranges.length;
          };
          window.webkit.messageHandlers.hqFind.postMessage(S.id);
        })();
        """
}
