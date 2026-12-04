import AppKit
import WebKit

/// Find in a web page (T-876): ⌘F opens the bar with the keyboard in it, typing marks every match and counts them, ⌘G and
/// ⇧⌘G move, Return moves on, Escape closes the bar and keeps the window. A PR's page has it too.
extension UITest {
    static func webFind(_ model: AppModel, _ ui: Driver) async {
        guard let artifact = model.artifacts.first else { return await check("an artifact to open", false) }
        model.open(.artifact(artifact.id))
        await ui.until(5) { model.pageFind?.web?.web.map { !$0.isLoading && $0.url != nil } == true }
        guard let find = model.pageFind else { return await check("the artifact's page takes Find", false) }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping }
        await check("⌘F opens the find bar over the page, the keyboard in its field", find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping,
                    "\(find.shown) \(ui.sheetResponder)")
        await check("the bar floats centered at the foot of the page", floatsAtFoot(ui, page: nil), floatPlace(ui, page: nil))
        // The stand-in says "upload" twice, in a frame of its own as claude.ai shows an artifact: "Upload p99", "Retries per upload".
        await ui.type("upload")
        await ui.until(2) { find.count >= 2 && find.index == 1 }
        let count = find.count
        await check("typing finds every match, the first shown: 1 of n", find.query == "upload" && find.index == 1 && count >= 2 && find.status == "1 of \(count)",
                    "\(find.query): \(find.status)")
        let marks = await find.searcher.marks()
        await check("every match is marked in the page, the one shown apart", marks.all == count && marks.current == 1, "\(marks)")
        await ui.key("g", .command, code: 5)
        await ui.until(2) { find.index == 2 }
        await check("⌘G goes to the next match", find.index == 2, find.status)
        await ui.key("g", [.command, .shift], code: 5)
        await ui.until(2) { find.index == 1 }
        await check("⇧⌘G goes back", find.index == 1, find.status)
        await ui.key(.return)
        await ui.until(2) { find.index == 2 }
        await check("Return in the field goes to the next one", find.index == 2, find.status)
        await ui.type("zqx")
        await ui.until(2) { find.count == 0 }
        await check("words the page doesn't hold: Not found", find.status == "Not found", find.status)
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        let left = await find.searcher.marks()
        await check("Escape closes the bar, its marks go, the window stays", !find.shown && ui.anchor("find-bar") == nil && left.all == 0
                    && model.modal == .artifact(artifact.id), "\(find.shown) \(left) \(String(describing: model.modal))")
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.sheetIsTyping }
        await check("⌘F again brings it back with the words typed", find.shown && find.query == "zqx" && ui.sheetIsTyping, find.query)
        if let web = require("the find bar's web view", find.web?.web) { web.window?.makeFirstResponder(web) }
        await ui.settle(0.2)
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        await check("Escape with the page's keyboard closes the bar too, the window stays", !find.shown && model.modal == .artifact(artifact.id),
                    "\(find.shown) \(String(describing: model.modal))")
        await revealsMatches(ui, find, page: tallFramePage, kind: "an artifact in a frame as tall as its content", underHeader: false)

        guard let pr = (model.github?.items ?? []).first(where: { $0.kind == .pullRequest }) else { return await check("a PR to open", false) }
        model.open(.github(pr.url))
        await ui.until(5) { model.pageFind !== find && model.pageFind?.web?.web.map { !$0.isLoading && $0.url != nil } == true }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { model.pageFind?.shown == true }
        await check("a PR's page has the same find bar", model.pageFind !== find && model.pageFind?.shown == true && ui.anchor("find-bar") != nil)
        if let prFind = require("the PR page's find bar", model.pageFind) {
            await revealsMatches(ui, prFind, page: gitHubLikePage, kind: "a PR's page, its blocks drawn as they near", underHeader: true)
            await supersedesReveal(ui, prFind)
            await flashWaitsForDraw(ui, prFind)
            await leavesNoOldMarks(ui, prFind)
        }
        await ui.key(.escape)
        await ui.until(2) { model.pageFind?.shown == false }
        model.closeModal()
        await ui.settle(0.5)
    }

    /// Find in a file's window (T-922): the same bar and keys over the note as it shows; every match marked in its text,
    /// table cells and code included; the one shown scrolled to.
    static func fileFind(_ model: AppModel, _ ui: Driver) async {
        model.closeModal()
        let filler = String(repeating: "Words to scroll past, nothing to find here.\n\n", count: 60)
        let body = "# Find in a note\n\nThe first needle is here.\n\n" + filler + "A paragraph near the end holds a needle.\n\n"
            + "| Part | Notes |\n|---|---|\n| one | a needle in a cell |\n\n```\nlet needle = 1\n```\n\n- an item with a Needle\n"
        guard let file = model.addFile(title: "Find in a note", body: body) else { return await check("a note to search", false) }
        model.open(.file(file.id))
        await ui.until(3) { ui.anchor("file-text") != nil }
        guard let find = model.pageFind, find.markdown != nil else { return await check("a file's window takes Find", false) }
        await ui.key("f", .command, code: 3)
        await ui.until(2) { find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping }
        await check("⌘F in a file's window opens the find bar, the keyboard in its field", find.shown && ui.anchor("find-bar") != nil && ui.sheetIsTyping,
                    "\(find.shown) \(ui.sheetResponder)")
        await check("the bar floats centered at the foot, the page running on under it", floatsAtFoot(ui, page: "file-page"), floatPlace(ui, page: "file-page"))
        await ui.type("needle")
        await ui.until(2) { find.count == 5 && find.index == 1 }
        let marks = await find.searcher.marks()
        await check("every match in the note is found, in a paragraph, a table cell, code and a list item, without case: 1 of 5",
                    find.status == "1 of 5" && marks.all == 5 && marks.current == 1, "\(find.status) \(marks)")
        await check("the match shown is marked where it shows, in view", currentInView(), "\(String(describing: find.markdown?.current))")
        let top = model.pageOffsets[.file(file.id)] ?? 0
        await ui.key("g", .command, code: 5)
        await ui.until(2) { find.index == 2 && (model.pageOffsets[.file(file.id)] ?? 0) > top + 100 && currentInView() }
        await check("⌘G goes to the next match, far down, and the page scrolls to it", find.index == 2 && (model.pageOffsets[.file(file.id)] ?? 0) > top + 100 && currentInView(),
                    "\(find.status) at \(model.pageOffsets[.file(file.id)] ?? -1)")
        await ui.key("g", .command, code: 5)
        await ui.until(2) { find.index == 3 && find.markdown?.current?.unit.hasSuffix(".1.1") == true && currentInView() }
        await check("then the one in the table's cell, in view", find.index == 3 && find.markdown?.current?.unit.hasSuffix(".1.1") == true && currentInView(),
                    "\(String(describing: find.markdown?.current))")
        await ui.key("g", [.command, .shift], code: 5)
        await ui.until(2) { find.index == 2 }
        await check("⇧⌘G goes back", find.index == 2, find.status)
        await ui.key(.return)
        await ui.key(.return)
        await ui.key(.return)
        await ui.key(.return)
        await ui.until(2) { find.index == 1 && currentInView() }
        await check("Return goes on, around to the first, back up the page", find.index == 1 && currentInView(), "\(find.status) at \(model.pageOffsets[.file(file.id)] ?? -1)")
        find.query = ""
        await ui.type("near the end")
        await ui.until(2) { find.status == "1 of 1" && (model.pageOffsets[.file(file.id)] ?? 0) > top + 100 && currentInView() }
        await check("words found only far down: typing them scrolls the page there (T-994)",
                    find.status == "1 of 1" && (model.pageOffsets[.file(file.id)] ?? 0) > top + 100 && currentInView(),
                    "\(find.status) at \(model.pageOffsets[.file(file.id)] ?? -1)")
        await ui.key(.escape)
        await ui.until(2) { !find.shown }
        let left = await find.searcher.marks()
        await check("Escape closes the bar, its marks go, the note stays", !find.shown && ui.anchor("find-bar") == nil && left.all == 0 && model.modal == .file(file.id),
                    "\(find.shown) \(left) \(String(describing: model.modal))")
        model.closeModal()
        await ui.settle(0.5)

        /// The text holding the match shown is drawn and shows in the page.
        func currentInView() -> Bool {
            UITest.anchors["find-current", default: []].compactMap(\.view).contains { $0.window != nil && !$0.visibleRect.isEmpty }
        }
    }

    /// A long page in the window's web view, three needles in it: the first shows where it is; Return brings the second, far
    /// below the fold, to the middle of the view, clear of the find bar; ⇧Return the first again, with `underHeader` from
    /// under the page's sticky header (T-994).
    private static func revealsMatches(_ ui: Driver, _ find: PageFind, page: String, kind: String, underHeader: Bool) async {
        guard let searcher = find.web, let web = searcher.web else { return await check("\(kind): a web page", false) }
        web.loadHTMLString(page, baseURL: nil)
        await ui.until(5) { !web.isLoading }
        await ui.settle(0.5)
        if !find.shown {
            await ui.key("f", .command, code: 3)
            await ui.until(2) { find.shown && ui.sheetIsTyping }
        }
        find.query = ""
        await ui.type("needle")
        func shows() -> Bool {
            guard let (box, view) = searcher.revealed else { return false }
            return box.height > 0 && box.minY >= 0 && box.maxY <= view.height - Metric.findBarClearance && box.minX >= 0 && box.maxX <= view.width
        }
        func place() -> String { "\(find.status), match at \(String(describing: searcher.revealed))" }
        await ui.until(3) { find.index == 1 && find.count == 3 && shows() }
        let top = await scrolled(web)
        await check("\(kind): typing shows the first match where it is", find.index == 1 && find.count == 3 && shows() && top == 0, "\(place()), scrolled \(top)")
        await ui.key(.return)
        await ui.until(3) { find.index == 2 && shows() }
        let far = await scrolled(web)
        let middle = searcher.revealed.map { abs($0.box.midY - ($0.view.height - Metric.findBarClearance) / 2) < 40 } ?? false
        await check("\(kind): Return scrolls to the match far below, in the middle of the page, clear of the find bar",
                    find.index == 2 && shows() && far > 1000 && middle, "\(place()), scrolled \(far)")
        if underHeader {
            _ = try? await web.callAsyncJavaScript("document.getElementById('first').scrollIntoView({ block: 'start', behavior: 'instant' })", arguments: [:], in: nil, contentWorld: .page)
        }
        await ui.key(.return, .shift)
        await ui.until(3) { find.index == 1 && shows() && (searcher.revealed?.box.minY ?? 0) >= 60 }
        await check("\(kind): ⇧Return brings the first back into view\(underHeader ? ", out from under the page's sticky header" : "")",
                    find.index == 1 && shows() && (searcher.revealed?.box.minY ?? 0) >= 60, place())
    }

    /// A newer key supersedes a reveal still running (T-994): ⇧Return while Return brings the needle far down into view
    /// (its block drawn only as it nears, so it takes rounds) shows the first one, and the far one never arrives.
    private static func supersedesReveal(_ ui: Driver, _ find: PageFind) async {
        guard let searcher = find.web, let web = searcher.web else { return await check("a superseded reveal: a web page", false) }
        web.loadHTMLString(gitHubLikePage, baseURL: nil)
        await ui.until(5) { !web.isLoading }
        await ui.settle(0.5)
        find.query = ""
        await ui.type("needle")
        await ui.until(3) { find.index == 1 && find.count == 3 }
        await find.finished()
        await ui.key("\r", settles: false)
        let deadline = Date.now.addingTimeInterval(2)
        while !searcher.revealing, Date.now < deadline { try? await Task.sleep(for: .milliseconds(1)) }
        let running = searcher.revealing, arrived = searcher.reveals
        await ui.key("\r", .shift, settles: false)
        await find.finished()
        func shows() -> Bool { (searcher.revealed?.box.minY ?? -1) >= 0 && (searcher.revealed?.box.maxY ?? .infinity) <= (searcher.revealed?.view.height ?? 0) }
        await check("⇧Return while Return's match comes into view: the first match shows, the far one never arrives",
                    running && find.index == 1 && shows() && searcher.reveals == arrived + 1,
                    "\(find.status), reveal running \(running), \(searcher.reveals - arrived) arrived after ⇧Return, match at \(String(describing: searcher.revealed))")
    }

    /// A mark removed while the page draws nothing keeps the page's repaint until WebKit has drawn it, then lets it go
    /// (T-1070): a clock can't tell when WebKit draws.
    private static func flashWaitsForDraw(_ ui: Driver, _ find: PageFind) async {
        guard let searcher = find.web, let web = searcher.web else { return fail("the repaint: a web page") }
        let name = "a mark removed while the page draws nothing repaints the page once it draws (T-1070)"
        guard !UITest.skipHidden(name) else { return }
        web.loadHTMLString(markedPage, baseURL: nil)
        await ui.until(5) { !web.isLoading }
        find.query = ""
        await ui.type("cloud")
        await find.finished()
        let marked = await searcher.marks().all
        web.isHidden = true
        defer { web.isHidden = false }
        await ui.type("s")
        await find.finished()
        // Past the second WebKit aligns a hidden page's timers to.
        await ui.wait(1.5)
        let held = await searcher.flashing()
        web.isHidden = false
        guard !UITest.skipHidden(name) else { return }
        var cleared = false
        await check(name, "\(marked) marked, the repaint held while hidden \(held), gone once shown \(cleared)") {
            cleared = await !searcher.flashing()
            return marked > 0 && held && cleared
        }
    }

    /// Words typed letter by letter, Return between them, leave no mark of the words before painted (T-994): what shows
    /// of the page is what a full repaint draws. Its text sits between pixels (page zooms of 1.15 and 1.25), where WebKit
    /// repaints less than a removed mark painted.
    private static func leavesNoOldMarks(_ ui: Driver, _ find: PageFind) async {
        guard let searcher = find.web, let web = searcher.web, let sheet = ui.window.attachedSheet else { return await check("old marks: a web page", false) }
        let name = "typing word after word leaves no old mark painted: the page shows what a full repaint draws"
        guard !UITest.skipHidden(name) else { return }
        // Behind the user's windows WebKit draws nothing: the page is drawn as if it showed.
        let drawsHidden = web.responds(to: Selector(("_setWindowOcclusionDetectionEnabled:")))
        if drawsHidden { web.setValue(false, forKey: "windowOcclusionDetectionEnabled") }
        await ui.settle(0.5)
        web.loadHTMLString(markedPage, baseURL: nil)
        await ui.until(5) { !web.isLoading }
        // Captures until two in a row hold as many marks, the page where it is at each: under load WebKit draws late, and
        // the window may move. `seen`: each capture's marks, -1 for one that failed.
        var seen: [Int] = []
        var lastCapture: CGImage?
        var locked = false
        func steady() async -> (pixels: FindPixels, marks: [CGPoint])? {
            var last: Int?
            let deadline = Date.now.addingTimeInterval(10 * Driver.slowdown)
            while Date.now < deadline {
                locked = locked || Snapshot.screenHidden
                guard let image = await Snapshot.grab(ui.window) else {
                    seen.append(-1)
                    await ui.wait(0.2)
                    continue
                }
                let window = ui.window.frame, page = sheet.convertToScreen(web.convert(web.bounds, to: nil))
                let scale = CGFloat(image.width) / window.width
                let area = CGRect(x: (page.minX - window.minX) * scale, y: (window.maxY - page.maxY) * scale,
                                  width: page.width * scale, height: page.height * scale).integral
                lastCapture = image
                let pixels = FindPixels(image), marks = pixels.marks(in: area)
                seen.append(marks.count)
                if !marks.isEmpty, marks.count == last { return (pixels, marks) }
                last = marks.count
                await ui.wait(0.2)
            }
            return nil
        }
        var stale: [CGPoint] = [], marked: [Int] = []
        var lost = ""
        for (pass, zoom) in [1.15, 1.25].enumerated() {
            web.pageZoom = zoom
            await ui.settle(0.5)
            for word in ["instance", "region", "cloud", "acce", "vendor"] {
                find.query = ""
                for letter in word {
                    await ui.key(String(letter), settles: false)
                    await find.finished()
                }
                for _ in 0..<3 {
                    await ui.key(.return)
                    await find.finished()
                }
            }
            await ui.settle(0.3)
            guard let shown = await steady() else {
                lost = await lostMarks(web, sheet, lastCapture, pass: pass)
                break
            }
            // The page's own background on its root, then off again: either repaints all that shows.
            _ = await self.page(web, "document.documentElement.style.backgroundColor = \(pass == 0 ? "getComputedStyle(document.body).backgroundColor" : "''"); return 0")
            guard let repainted = await steady() else {
                lost = await lostMarks(web, sheet, lastCapture, pass: pass)
                break
            }
            marked.append(shown.marks.count)
            stale += shown.marks.filter { !repainted.pixels.marked(near: $0) }
        }
        let answers = await self.page(web, "return 1") == 1
        let page = "\(find.status), page \(answers ? "answering" : "not answering"), \(searcher.web === web ? "the same" : "replaced") \(web.window == nil ? "out of its window" : "in its window") at "
            + "\(web.convert(web.bounds, to: nil)), \(web.url?.absoluteString ?? "no url")\(web.isLoading ? " loading" : "")"
        web.pageZoom = 1
        if drawsHidden { web.setValue(true, forKey: "windowOcclusionDetectionEnabled") }
        guard !UITest.skipHidden(name, wasHidden: locked) else { return }
        // WebKit hid the page itself (on a screen it judges hidden): it paints nothing, so no mark is left to judge (T-1041).
        if lost.contains(#""visibility":"hidden""#) { return skip(name, because: "WebKit hid the page and paints nothing: \(lost)") }
        await check(name,
                    marked.count == 2 && marked.allSatisfy { $0 > 100 } && stale.isEmpty,
                    "\(stale.count) pixels of old marks, first at \(stale.prefix(3)); marked \(marked); captures held \(seen); \(lost)\(page); \(Snapshot.whyNoCapture(ui.window))")
    }

    /// What the page was when its marks didn't show: its state as its script sees it, the web view's, and its last capture
    /// saved beside the run's store.
    private static func lostMarks(_ web: WKWebView, _ sheet: NSWindow, _ capture: CGImage?, pass: Int) async -> String {
        let script = "return JSON.stringify({ visibility: document.visibilityState, y: Math.round(scrollY), view: innerWidth + '×' + innerHeight,"
            + " ratio: devicePixelRatio, highlights: CSS.highlights.size, drawn: [...document.querySelectorAll('.lazy')]"
            + ".filter(e => e.checkVisibility({ contentVisibilityAuto: true })).length, height: document.documentElement.scrollHeight })"
        let state = (try? await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)) as? String ?? "no answer"
        let path = (ProcessInfo.processInfo.environment["APP_STORE"] ?? "/tmp/HQ-ui") + "-old-marks-\(pass).png"
        let saved = capture.map { Snapshot.encode($0, to: path) } == true ? path : "not saved"
        return "pass \(pass + 1) lost its marks: \(state), web view \(web.frame) hidden \(web.isHiddenOrHasHiddenAncestor) alpha \(web.alphaValue)"
            + " in \(web.window === sheet ? "its sheet" : String(describing: web.window)), sheet \(sheet.frame), capture \(saved); "
    }

    /// A capture's pixels: where find's yellow shows.
    private struct FindPixels {
        let width: Int, height: Int
        let data: [UInt8]

        init(_ image: CGImage) {
            let (w, h) = (image.width, image.height)
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            pixels.withUnsafeMutableBytes { bytes in
                let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            (width, height, data) = (w, h, pixels)
        }

        /// The mark's yellow, the one shown or the others over a dark page.
        func marked(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < width, y < height else { return false }
            let i = (y * width + x) * 4
            let (r, g, b) = (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]))
            return r > 80 && g > 70 && b < 40 && r > b + 50
        }

        func marked(near point: CGPoint) -> Bool {
            (-1...1).contains { dy in (-1...1).contains { dx in marked(Int(point.x) + dx, Int(point.y) + dy) } }
        }

        func marks(in area: CGRect) -> [CGPoint] {
            var found: [CGPoint] = []
            for y in Int(area.minY)..<Int(area.maxY) { for x in Int(area.minX)..<Int(area.maxX) where marked(x, y) { found.append(CGPoint(x: x, y: y)) } }
            return found
        }
    }

    /// As a PR's description in GitHub's dark look: code spans in the text, blocks drawn as they near.
    private static let markedPage: String = {
        let text = "<p><code>create_inference_endpoint</code> takes <code>accelerator</code>, <code>instance_type</code>, <code>instance_size</code> and an"
            + " optional region. The platform picks a cloud provider and cloud region there that offers the instance.</p><p>Optional and deprecated:"
            + " <code>vendor</code> with a cloud region (<code>vendor=\"aws\", region=\"us-east-1\"</code>) gives a <code>FutureWarning</code>."
            + " <code>vendor</code> without a cloud region, or a cloud region without vendor, fails.</p><p>Docstrings show the new way first, and"
            + " endpoint URL examples use the <code>xxx.endpoints.huggingface.cloud</code> form.</p>"
        return "<!doctype html><meta charset='utf-8'><style>body { margin: 0; background: #0d1117; color: #e6edf3; font: 16px/1.5 -apple-system, sans-serif }"
            + " header { position: sticky; top: 0; height: 60px; background: #010409; z-index: 1 } main { width: 600px; padding: 16px 32px }"
            + " code { font: 85% ui-monospace, monospace; padding: .2em .4em; background: rgba(101, 108, 118, .2); border-radius: 6px }"
            + " .lazy { content-visibility: auto; contain-intrinsic-height: auto 500px }</style><header></header><main>"
            + String(repeating: "<div class='lazy'>\(text)\(text)</div>", count: 8) + "</main>"
    }()

    /// A number the page's own script answers.
    private static func page(_ web: WKWebView, _ script: String) async -> Double {
        ((try? await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)) as? NSNumber)?.doubleValue ?? -1
    }

    /// How far the page has scrolled: the window's, or its farthest scroller's.
    private static func scrolled(_ web: WKWebView) async -> Double {
        let script = "return Math.max(scrollY, ...[...document.querySelectorAll('*')].map(e => e.scrollTop))"
        return ((try? await web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)) as? NSNumber)?.doubleValue ?? -1
    }

    /// As GitHub's pages: a sticky header, then blocks drawn only as they near the view (content-visibility), a needle in one.
    private static let gitHubLikePage: String = {
        var blocks = ""
        for block in 1...40 {
            blocks += "<div class='lazy'>" + (1...15).map { line in block == 30 && line == 8 ? "<p>a needle in a block not drawn yet</p>" : "<p>block \(block), line \(line)</p>" }.joined() + "</div>"
        }
        return "<!doctype html><meta charset='utf-8'><style>body { margin: 0; font: 14px sans-serif } header { position: sticky; top: 0; height: 60px;"
            + " background: #888; z-index: 1 } .lazy { content-visibility: auto; contain-intrinsic-height: auto 1200px } .lazy p { margin: 0; height: 20px }</style>"
            + "<header>Header</header><p id='first' style='margin: 200px 0 0'>the first needle</p>\(blocks)<p>the last needle</p>"
    }()

    /// As claude.ai shows an artifact: a frame of another origin, as tall as its content, in a scroller of the page's.
    private static let tallFramePage = "<!doctype html><meta charset='utf-8'><style>html, body { margin: 0; height: 100% } #scroller { height: 100%; overflow: auto }"
        + " iframe { display: block; width: 100%; height: 4000px; border: 0 }</style><div id='scroller'><iframe sandbox='allow-scripts' srcdoc=\""
        + "<body style='margin: 0; font: 15px sans-serif'><p id='first' style='margin: 100px 0 0'>the first needle</p><div style='height: 2600px'></div>"
        + "<p>a needle far down</p><p>the last needle</p></body>\"></iframe></div>"

    /// The find bar floats centered over the window, `Metric.findBarInset` above its foot (T-923); with `page`, that page
    /// runs on under it.
    private static func floatsAtFoot(_ ui: Driver, page: String?) -> Bool {
        guard let bar = ui.anchorFrame("find-bar"), let content = ui.window.attachedSheet?.contentView?.bounds else { return false }
        let centered = abs(bar.midX - content.midX) < 2
        let atFoot = abs(bar.minY - Metric.findBarInset) < 2
        guard let page else { return centered && atFoot }
        return centered && atFoot && (ui.anchorFrame(page).map { $0.minY < bar.minY } ?? false)
    }

    private static func floatPlace(_ ui: Driver, page: String?) -> String {
        "bar \(String(describing: ui.anchorFrame("find-bar"))) in \(String(describing: ui.window.attachedSheet?.contentView?.bounds)), page \(page.map { String(describing: ui.anchorFrame($0)) } ?? "-")"
    }
}
