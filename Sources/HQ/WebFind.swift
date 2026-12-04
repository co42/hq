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

    /// In each frame: its visible text, joined across elements, matched without case; each match a range, marked with the
    /// CSS Custom Highlight API, the one shown selected when the frame can't mark.
    private static let frameScript = """
        (() => {
          // `gen` counts the ops: a reveal stops when a newer one comes.
          const S = window.__hqFind = { id: Math.random().toString(36).slice(2) + Date.now().toString(36), ranges: [], query: "", gen: 0, flashes: 0 };
          S.supersede = () => { S.gen++; };
          const unmark = () => { try { CSS.highlights.delete("hq-find"); CSS.highlights.delete("hq-find-current"); } catch (e) {} };
          // Repaints the whole view: WebKit leaves the edges of a removed mark painted where text sits between pixels. The
          // page's background, nudged by an alpha no eye sees, until WebKit has drawn it.
          const repaint = () => {
            const root = document.documentElement, own = getComputedStyle(root);
            const html = own.backgroundColor !== "rgba(0, 0, 0, 0)" || own.backgroundImage !== "none" || !document.body;
            const color = html ? own.backgroundColor : getComputedStyle(document.body).backgroundColor;
            if (!/^rgba?\\(/.test(color)) return;
            const [r, g, b, a = 1] = color.match(/[\\d.]+/g).map(Number);
            try {
              if (!S.flash) { S.flash = new CSSStyleSheet(); document.adoptedStyleSheets = [...document.adoptedStyleSheets, S.flash]; }
              ++S.flashes;
              S.flash.replaceSync(`${html ? "html" : "body"} { background-color: rgba(${r}, ${g}, ${b}, ${a > 0.5 ? a - 0.002 : a + 0.002}) !important }`);
            } catch (e) {}
          };
          // Off once WebKit has drawn it: HQ calls it after the view's next presentation.
          S.unflash = flash => { if (S.flashes === flash && S.flash) S.flash.replaceSync(""); };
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
            S.gen++;
            const marked = S.marked;
            unmark();
            S.marked = false;
            if (op === "clear") { S.ranges = []; S.query = ""; if (marked) repaint(); return 0; }
            if (!S.sheet) {
              try {
                S.sheet = new CSSStyleSheet();
                S.sheet.replaceSync(`::highlight(hq-find) { ${all} } ::highlight(hq-find-current) { ${shown} }`);
                document.adoptedStyleSheets = [...document.adoptedStyleSheets, S.sheet];
              } catch (e) {}
            }
            if (op === "find" || query !== S.query || S.ranges.some(r => !r.startContainer.isConnected)) find(query, limit);
            const range = S.ranges[current];
            if (S.ranges.length) {
              try {
                CSS.highlights.set("hq-find", new Highlight(...S.ranges));
                if (range) CSS.highlights.set("hq-find-current", new Highlight(range));
                S.marked = true;
              } catch (e) {
                if (range) { const selection = getSelection(); selection.removeAllRanges(); selection.addRange(range); }
              }
            }
            if (marked) repaint();
            return S.ranges.length;
          };
          // After the page draws again, or 100 ms in a window that doesn't draw.
          const later = () => new Promise(done => { requestAnimationFrame(() => requestAnimationFrame(done)); setTimeout(done, 100); });
          const clips = el => /(auto|scroll|hidden|clip|overlay)/.test(getComputedStyle(el).overflow);
          // What shows of the page, clear of the find bar.
          const view = foot => new DOMRect(0, 0, innerWidth, Math.max(innerHeight - foot, 0));
          const inside = (box, area) => box.top >= area.top && box.bottom <= area.bottom && box.left >= area.left && box.right <= area.right;
          // `box` shows: in the page's view and every scroller's around `element`, not under another element (a sticky header).
          const shows = (box, element, foot) => {
            if (!(box.width || box.height) || !inside(box, view(foot))) return false;
            for (let el = element.parentElement; el && el !== document.body && el !== document.documentElement; el = el.parentElement) {
              if (clips(el) && !inside(box, el.getBoundingClientRect())) return false;
            }
            const hit = document.elementFromPoint((box.left + box.right) / 2, (box.top + box.bottom) / 2);
            return !hit || hit === element || element.contains(hit) || hit.contains(element);
          };
          // Scrolls each scroller around `element`, inner first, so `measure()` shows in it, then the page, so it sits in the middle (a
          // sticky header may cover it where it is); whether any moved.
          const center = (element, measure, foot) => {
            let moved = false;
            for (let el = element.parentElement; ; el = el.parentElement) {
              const page = !el || el === document.body || el === document.documentElement;
              if (!page && !(clips(el) && (el.scrollHeight > el.clientHeight || el.scrollWidth > el.clientWidth))) continue;
              const own = page ? view(foot) : el.getBoundingClientRect();
              const shown = page ? own : new DOMRect(own.left, Math.max(own.top, 0), own.width, Math.max(Math.min(own.bottom, view(foot).bottom) - Math.max(own.top, 0), 0));
              const area = shown.height > 0 ? shown : own;
              const box = measure();
              const x = box.left < area.left || box.right > area.right ? (box.left + box.right - area.left - area.right) / 2 : 0;
              const y = page || box.top < area.top || box.bottom > area.bottom ? (box.top + box.bottom - area.top - area.bottom) / 2 : 0;
              const scroller = page ? document.scrollingElement || document.documentElement : el;
              const before = scroller.scrollTop + scroller.scrollLeft;
              if (x || y) (page ? window : el).scrollBy({ left: x, top: y, behavior: "instant" });
              moved ||= scroller.scrollTop + scroller.scrollLeft !== before;
              if (page) return moved;
            }
          };
          // The match's box; in content not laid out yet (content-visibility), its nearest ancestor's that is.
          const measure = range => {
            const box = range.getBoundingClientRect();
            if (box.width || box.height) return box;
            for (let el = range.startContainer.parentElement; el; el = el.parentElement) {
              const outer = el.getBoundingClientRect();
              if (outer.width || outer.height) return outer;
            }
            return box;
          };
          const answer = (box) => [box.top, box.bottom, box.left, box.right, innerWidth, innerHeight];
          // The match shown in the middle of this frame, unless it shows; again once the content around it is laid out.
          S.reveal = async (current, foot) => {
            const range = S.ranges[current], element = range?.startContainer.parentElement;
            if (!element) return null;
            const gen = S.gen;
            for (let round = 0; round < 6 && !shows(range.getBoundingClientRect(), element, foot); round++) {
              const laid = range.getBoundingClientRect();
              if (!center(element, () => measure(range), foot) && (laid.width || laid.height)) break;
              await later();
              if (S.gen !== gen) return null;
            }
            return answer(measure(range));
          };
          // A child frame's match: `box` in the frame this document holds that is `width` by `height`, scrolled into the
          // middle of this one; null when it holds no such frame.
          S.host = async (box, width, height, foot) => {
            const frame = [...document.querySelectorAll("iframe, frame")]
              .find(f => Math.abs(f.clientWidth - width) < 2 && Math.abs(f.clientHeight - height) < 2);
            if (!frame) return null;
            const place = () => {
              const outer = frame.getBoundingClientRect(), style = getComputedStyle(frame);
              const x = outer.left + frame.clientLeft + parseFloat(style.paddingLeft), y = outer.top + frame.clientTop + parseFloat(style.paddingTop);
              return new DOMRect(x + box[2], y + box[0], box[3] - box[2], box[1] - box[0]);
            };
            const gen = S.gen;
            for (let round = 0; round < 3 && !shows(place(), frame, foot); round++) {
              if (!center(frame, place, foot)) break;
              await later();
              if (S.gen !== gen) return null;
            }
            return answer(place());
          };
          window.webkit.messageHandlers.hqFind.postMessage(S.id);
        })();
        """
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
