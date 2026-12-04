import AppKit
import WebKit

/// Find in a web page HQ shows (a PR, an issue, an artifact; T-876): every match marked, the one shown scrolled to.
/// Every frame is searched, the page's own and those it embeds (claude.ai draws an artifact in one), by a script in its own
/// world, so the page's scripts never see it.
@MainActor
final class WebFind: PageSearcher {
    weak var web: WKWebView?
    var changed: () -> Void = {}
    /// The page's frames that said hello, the page's own first; each document its own id.
    private var frames: [Frame] = []
    /// Matches in each frame, in `frames`' order.
    private var counts: [Int] = []
    /// The match shown, from 0 across the frames; -1 with none.
    private var position = -1
    /// Where the last match shown ended, in the page's view, and that view's size: for the UI test.
    private(set) var revealed: (box: CGRect, view: CGSize)?
    /// Whether a match is being brought into view, and how many came there: for the UI test.
    private(set) var revealing = false
    private(set) var reveals = 0

    private struct Frame {
        let id: String
        let info: WKFrameInfo
    }

    /// Puts the find script in every frame a web view will load; call before the view is made.
    func prepare(_ configuration: WKWebViewConfiguration) {
        frames = []
        counts = []
        let content = configuration.userContentController
        content.addUserScript(WKUserScript(source: Self.frameScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: Self.world))
        content.add(Hello(find: self), contentWorld: Self.world, name: "hqFind")
    }

    func focusPage() {
        if let web { web.window?.makeFirstResponder(web) }
    }

    func run(_ op: FindOp, query: String) async -> (index: Int, count: Int) {
        var shown: Int
        let total = counts.reduce(0, +)
        switch op {
        case .clear:
            for frame in frames { _ = await call(frame, "clear", query: "") }
            position = -1
            return (0, 0)
        case .search:
            let seen = frames
            var found: [Int] = []
            for frame in seen { found.append(await call(frame, "find", query: query) ?? -1) }
            keep(found, of: seen)
            shown = counts.contains { $0 > 0 } ? 0 : -1
        case .move(let step):
            guard total > 0 else { return (0, 0) }
            shown = (max(position, 0) + step + total) % total
        }
        // Each frame marks its matches; the one holding the match shown marks it apart, then shows it.
        let seen = frames
        var found: [Int] = [], start = 0
        var holder: (frame: Frame, local: Int)?
        for (frame, matches) in zip(seen, counts) {
            let local = shown >= start && shown < start + matches ? shown - start : -1
            if local >= 0 { holder = (frame, local) }
            found.append(await call(frame, "show", query: query, current: local) ?? -1)
            start += matches
        }
        keep(found, of: seen)
        if let holder, !Task.isCancelled { await reveal(holder.local, in: holder.frame) }
        let count = counts.reduce(0, +)
        position = count > 0 ? min(max(shown, 0), count - 1) : -1
        return (position + 1, count)
    }

    /// The counts of the frames searched; a frame gone (-1) is dropped, one that said hello meanwhile kept for the next search.
    private func keep(_ found: [Int], of seen: [Frame]) {
        let ids = Set(seen.map(\.id))
        let alive = found.indices.filter { found[$0] >= 0 }
        let added = frames.filter { !ids.contains($0.id) }
        frames = alive.map { seen[$0] } + added
        counts = alive.map { found[$0] } + added.map { _ in 0 }
    }

    /// Runs `op` in a frame: its count of matches, nil when the frame went or holds another document.
    private func call(_ frame: Frame, _ op: String, query: String, current: Int = -1) async -> Int? {
        let arguments: [String: Any] = ["id": frame.id, "op": op, "query": query, "current": current, "limit": PageFind.limit,
                                        "all": Ink.findMatchCSS, "shown": Ink.findCurrentCSS]
        // Its count, and the repaint flash it set (0 for none).
        let script = """
            const S = window.__hqFind;
            if (!S || S.id !== id) return null;
            const flashes = S.flashes, count = S.run(op, query, current, limit, all, shown);
            return [count, S.flashes === flashes ? 0 : S.flashes];
            """
        let answer = try? await web?.callAsyncJavaScript(script, arguments: arguments, in: frame.info, contentWorld: Self.world)
        guard let reply = (answer as? [NSNumber])?.map(\.intValue), reply.count == 2 else { return nil }
        if reply[1] > 0 { unflash(frame, reply[1]) }
        return reply[0]
    }

    /// Takes a frame's repaint flash off once WebKit has drawn it: a clock can't tell when WebKit draws, and a flash taken
    /// off before it drew repaints nothing (T-1070).
    private func unflash(_ frame: Frame, _ flash: Int) {
        let script = "window.__hqFind?.id === '\(frame.id)' && window.__hqFind.unflash(\(flash))"
        web?.afterDrawn(in: frame.info, Self.world) { [weak web] in
            web?.evaluateJavaScript(script, in: frame.info, in: Self.world, completionHandler: nil)
        }
    }

    /// Brings a frame's match into the middle of what shows, clear of the find bar: the frame scrolls it into its own
    /// view, then each frame that holds it scrolls that part of the frame into its own, up to the page's.
    private func reveal(_ match: Int, in frame: Frame) async {
        let foot = Double(Metric.findBarClearance)
        var holder = frame
        revealed = nil
        revealing = true
        var box = await reply(holder, "return window.__hqFind?.id === id ? window.__hqFind.reveal(current, foot) : null",
                              ["current": match, "foot": foot])
        defer {
            revealing = false
            if holder.info.isMainFrame, let box, box.count == 6 {
                revealed = (CGRect(x: box[2], y: box[0], width: box[3] - box[2], height: box[1] - box[0]), CGSize(width: box[4], height: box[5]))
                reveals += 1
            }
        }
        // A frame's size finds it in the one that holds it; a few levels at most.
        for _ in 0..<4 {
            guard let shown = box, shown.count == 6, !holder.info.isMainFrame, !Task.isCancelled else { return }
            var outer: (Frame, [Double])?
            for other in frames where other.id != holder.id {
                let script = "return window.__hqFind?.id === id ? window.__hqFind.host(box, width, height, foot) : null"
                if let placed = await reply(other, script, ["box": Array(shown[0..<4]), "width": shown[4], "height": shown[5], "foot": foot]) {
                    outer = (other, placed)
                    break
                }
            }
            guard let outer else { return }
            (holder, box) = outer
        }
    }

    /// Every frame stops bringing its match into view, at once: a reveal still running waits on no answer.
    func supersede() {
        for frame in frames {
            web?.evaluateJavaScript("window.__hqFind?.supersede()", in: frame.info, in: Self.world, completionHandler: nil)
        }
    }

    /// Runs `script` in a frame: the box it answers (top, bottom, left, right, then its view's width and height), nil when
    /// it answers none.
    private func reply(_ frame: Frame, _ script: String, _ arguments: [String: Any]) async -> [Double]? {
        var arguments = arguments
        arguments["id"] = frame.id
        let answer = try? await web?.callAsyncJavaScript(script, arguments: arguments, in: frame.info, contentWorld: Self.world)
        return (answer as? [NSNumber])?.map(\.doubleValue)
    }

    /// A frame's document loaded: it joins, the page's own first, and the bar searches again.
    fileprivate func hello(_ id: String, _ info: WKFrameInfo) {
        let frame = Frame(id: id, info: info)
        if info.isMainFrame {
            frames.insert(frame, at: 0)
            counts.insert(0, at: 0)
        } else {
            frames.append(frame)
            counts.append(0)
        }
        changed()
    }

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

    /// Whether a frame still holds its repaint flash: for the UI test.
    func flashing() async -> Bool {
        let script = "const S = window.__hqFind; return S && S.id === id && S.flash ? S.flash.cssRules.length : 0"
        for frame in frames {
            let answer = try? await web?.callAsyncJavaScript(script, arguments: ["id": frame.id], in: frame.info, contentWorld: Self.world)
            if ((answer as? NSNumber)?.intValue ?? 0) > 0 { return true }
        }
        return false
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

    /// In each frame, find.js from the app's resources: its visible text, joined across elements, matched without case; each
    /// match a range, marked with the CSS Custom Highlight API, the one shown selected when the frame can't mark.
    private static let frameScript: String = {
        guard let url = Bundle.main.url(forResource: "find", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else { // io: ok the app's own 7 KB script, read once
            AppLog.write("find: no find.js in \(Bundle.main.bundlePath); pages can't be searched", to: "web.log")
            return ""
        }
        return script
    }()
}

extension WKWebView {
    /// Calls `then` once WebKit has drawn what the page holds now: two animation frames in `frame`, which wait while the
    /// page draws nothing, then the view's next presentation; never when the page goes first.
    func afterDrawn(in frame: WKFrameInfo? = nil, _ world: WKContentWorld = .page, then: @escaping @MainActor () -> Void) {
        let framed = "await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))); return 1"
        callAsyncJavaScript(framed, arguments: [:], in: frame, in: world) { [weak self] result in
            guard case .success = result, let self else { return }
            let presented = Selector(("_doAfterNextPresentationUpdate:"))
            guard responds(to: presented) else { return then() }
            let done: @MainActor @convention(block) () -> Void = { then() }
            perform(presented, with: unsafeBitCast(done, to: AnyObject.self))
        }
    }
}
