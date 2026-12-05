import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Markdown style

    /// A description's first line, the editor's styling against the viewer, highlights.
    static func markdownStyleChecks(_ model: AppModel) {
        check("a description's first line drops markdown marks",
              Markdown.firstLine("\n# Retry **budget**\nMore") == "Retry budget" && Markdown.firstLine("```\ncode\n```") == "code"
                && Markdown.firstLine("- [ ] Ship [it](https://x.y) in `cli`") == "Ship it in cli", Markdown.firstLine("- [ ] Ship [it](https://x.y) in `cli`"))
        // The editor styles the whole note on every keystroke (T-368): a long one stays quick, in instructions: the gate's other runs only delay it (T-993).
        let longNote = String(repeating: "## Part\n\nSome **bold**, _italic_, `code` and [a link](https://x.y).\n\n- [ ] an item\n- [x] done\n\n```\nlet x = 1\n```\n\n", count: 300)
        let styled = NSTextStorage(string: longNote)
        let styleWork = (0..<5).map { _ in ThreadWork.millions { MarkdownStyle.apply(to: styled) } }.sorted()
        print("  perf: styling a 3,600-line note \(styleWork)M instructions")
        check("the editor styles a 3,600-line note in under 700 million instructions, the median of five", ThreadWork.counted && Double(styleWork[2]) < Stall.work(700),
              "median \(styleWork[2])M instructions")
        // The editor draws the text where the viewer does (T-368): the same height for the same markdown at the same width.
        let samples = [
            "One line.",
            "A first paragraph long enough to wrap onto a second line at four hundred points wide, and some more words to be sure it does.\n\nSecond.",
            "# Title\n\nText under it.\n\n## Section\n\nMore text.\n\n### Small\n\nEnd.",
            "Intro.\n\n- one\n- two\n- three\n\nAfter.",
            "## Done when\n- [x] At most 3 attempts\n- [ ] The canary stays green\n\n## Status\nMerged in **#418**, `canary` green.",
            "- a\n  - nested\n- b\n\n1. first\n2. second",
            "> A quote\n> on two lines.\n\nText.",
            "A line\nright under it, then a third long enough to wrap at four hundred points wide with more words to be sure.\n\n> One\n>\n> Two.",
            "- an item long enough to wrap at four hundred points wide, with more words to be sure it does wrap\n- b\n\nAfter.",
            "Text.\n\n```\nlet x = 1\nlet y = 2\n```\n\nAfter the code.",
            "#### Four\n\nText under it.\n\n##### Five\n\n###### Six\n\nEnd.",
        ]
        // A note's leading `# Title` in Title 1, 12 pt more below it (T-470).
        let titled = [
            "# Retry budget plan\n\nThe registry retries.\n\n## Why\n\nText.",
            "# Title, then a list\n- one\n- two",
            "# Title on a long line that wraps at four hundred points wide, with words enough to wrap\nText right under it.",
        ]
        var offsets: [String] = []
        for (sample, title) in samples.map({ ($0, false) }) + titled.map({ ($0, true) }) {
            let width: CGFloat = 400
            let rendered = NSHostingView(rootView: MarkdownView(ViewerBlock.prepared(sample), title: title).environment(model).frame(width: width).fixedSize(horizontal: false, vertical: true))
            let renderedHeight = rendered.fittingSize.height
            let storage = NSTextStorage(string: sample)
            MarkdownStyle.apply(to: storage, title: title)
            let layout = NSLayoutManager()
            storage.addLayoutManager(layout)
            let container = NSTextContainer(size: NSSize(width: width, height: 100_000))
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            layout.ensureLayout(for: container)
            let edited = layout.usedRect(for: container).height
            if abs(edited - renderedHeight) > 1 { offsets.append("\(sample.prefix(16).debugDescription): \(renderedHeight) rendered, \(edited) edited") }
        }
        check("the editor draws markdown as tall as the viewer, so switching moves nothing", offsets.isEmpty, offsets.joined(separator: "; "))
        // Every blank line shows in the editor (T-550): the first between blocks is their gap, the others and those at the start or end a whole line.
        let blanks = NSTextStorage(string: "\n\nOne.\n\n\n\nTwo.\n\n")
        MarkdownStyle.apply(to: blanks)
        let blankHeights = [0, 1, 7, 8, 9, 15].map { (blanks.attribute(.paragraphStyle, at: $0, effectiveRange: nil) as? NSParagraphStyle)?.minimumLineHeight ?? 0 }
        let line = MarkdownStyle.lineHeight(.body)
        check("each blank line in the editor shows: the first between blocks their gap, the others and those at the start and end a whole line",
              blankHeights == [line, line, Metric.markdownBlock - Metric.markdownLine, line, line, line], "\(blankHeights)")
        let titledNote = NSTextStorage(string: titled[0])
        MarkdownStyle.apply(to: titledNote, title: true)
        func size(_ needle: String) -> CGFloat? { (titledNote.attribute(.font, at: (titledNote.string as NSString).range(of: needle).location, effectiveRange: nil) as? NSFont)?.pointSize }
        // What the viewer draws since T-368 item 7: highlights; HQKit's tests hold callouts and pictures.
        if case .block(.paragraph(let marked))? = ViewerBlock.prepare(Markdown.blocks("Never ==retry a 4xx== and `==code==`"), style: .current).first {
            let lit = marked.runs.filter { $0.backgroundColor != nil }.map { String(marked[$0.range].characters) }
            check("`==words==` are highlighted, their marks gone, never in code", String(marked.characters) == "Never retry a 4xx and ==code==" && lit == ["retry a 4xx"],
                  "\(String(marked.characters)) \(lit)")
        } else {
            check("a highlighted paragraph", false)
        }
        if case .table(let table)? = ViewerBlock.prepare(Markdown.blocks("| Rule |\n|---|\n| ==no 4xx== retries |\n"), style: .current).first,
           let cell = table.cells.last?.first {
            let lit = cell.attribute(.backgroundColor, at: 0, effectiveRange: nil) != nil
            check("`==words==` in a table cell are highlighted too, their marks gone (T-1068)", cell.string == "no 4xx retries" && lit, "\(cell.string) lit \(lit)")
        } else {
            check("a table with a highlight", false)
        }
        check("a note's leading # Title is in Title 1 in the editor, its other headings at theirs",
              size("Retry") == KitType.pageTitle.nsFont.pointSize && size("Why") == KitType.heading2.nsFont.pointSize, "\(size("Retry") ?? 0) \(size("Why") ?? 0)")
    }

    /// A missing `![[picture]]` is looked for across the vault once a minute, not at every appearance (T-1068).
    static func missingImageChecks() async {
        let vault = URL(filePath: NSTemporaryDirectory()).appending(path: "missing-images-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault); MarkdownImages.missingLasts = 60 }
        guard let url = require("an embed's address", URL(string: "\(Markdown.noteScheme):not-there-\(UUID().uuidString).png")) else { return }
        let reads = MarkdownImages.reads
        let first = await MarkdownImages.load(url, vault: vault), second = await MarkdownImages.load(url, vault: vault)
        check("a missing image embed is looked for once, then remembered", first == nil && second == nil && MarkdownImages.reads == reads + 1,
              "\(MarkdownImages.reads - reads) reads")
        MarkdownImages.missingLasts = 0
        _ = await MarkdownImages.load(url, vault: vault)
        check("and looked for again once that time is up", MarkdownImages.reads == reads + 2, "\(MarkdownImages.reads - reads) reads")
    }
}
