import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Labels

    /// Title words, completions, colors, the Story status and a description's first line.
    static func labelChecks(_ model: AppModel) {
        guard let task = model.addTask(status: .todo, title: "Labels") else { return check("a task for labels", false) }
        let long = model.files.first { $0.title.count > AppModel.shortTitleLength }
        let pr = model.github?.items.first
        check("a link at rest reads T-34, #418 or a file's first letters", model.shortTitle(of: .task(task.id)) == task.key
              && pr.map { model.shortTitle(of: .github($0.url)) == "#\($0.number)" } ?? true
              && long.map { model.shortTitle(of: .file($0.id)).hasSuffix("…") && model.shortTitle(of: .file($0.id)).count <= AppModel.shortTitleLength + 1 } ?? true,
              "\(model.shortTitle(of: .task(task.id))) \(pr.map { model.shortTitle(of: .github($0.url)) } ?? "-") \(long.map { model.shortTitle(of: .file($0.id)) } ?? "-")")
        let untyped = agent("task add", ["title": "No type yet", "status": "backlog"])
        check("a task has no type", untyped["type"] == nil && untyped["id"] != nil, "\(untyped)")
        if let key = require("the untyped task's key", untyped["id"] as? String), let id = require("its id", TaskItem.key(key)) {
            agent("task edit", ["task": key, "title": "Typed now #infra #bug"])
            check("task edit --title applies its #words; #bug is a tag (T-220)", model.task(id)?.tags == ["infra", "bug"]
                  && model.task(id)?.title == "Typed now", "\(String(describing: model.task(id)))")
            let sub = agent("task add", ["title": "Its first part", "parent": key])
            let moved = agent("task move", ["task": key, "status": "doing"])
            check("a backlog task turned doing is doing, in its place", model.task(id)?.status == .doing)
            check("task move doing names the subtasks still todo", (moved["next"] as? String)?.contains("\(sub["id"] as? String ?? "?") Its first part") == true,
                  "\(moved["next"] ?? "none")")
            if let artifact = require("an artifact", model.artifacts.first) {
                agent("task link", ["task": key, "item": artifact.id.absoluteString])
                check("task link with an artifact's URL links the artifact", model.outputs(ofTask: id).contains(.artifact(artifact.id))
                      && model.task(id)?.links.isEmpty == true)
            }
            let unknown = URL(string: "https://claude.ai/artifact/selftest-unknown")!
            agent("task link", ["task": key, "item": unknown.absoluteString + "?sk=share"])
            check("task link with an artifact HQ doesn't know records it as an artifact (T-1029)",
                  model.artifacts.contains { $0.id == unknown && $0.tasks == [id] } && model.outputs(ofTask: id).contains(.artifact(unknown))
                  && model.task(id)?.links.isEmpty == true, "\(model.task(id)?.links ?? [])")
            model.artifacts.removeAll { $0.id == unknown }
            let doing = agent("task add", ["title": "Start now #doing"])
            check("#doing in a new task's title makes it doing; a task has no list", doing["list"] == nil && doing["status"] as? String == "doing", "\(doing)")
            // A subtask turning doing takes its backlog story to todo (T-471).
            let later = agent("task add", ["title": "A story for later", "status": "backlog"])
            if let story = (later["id"] as? String).flatMap(TaskItem.key) {
                let step = agent("task add", ["title": "Its first step", "parent": "T-\(story)"])
                agent("task move", ["task": step["id"] as? String ?? "", "status": "doing"])
                check("a subtask turning doing takes its backlog story to todo", model.task(story)?.status == .todo, "\(String(describing: model.task(story)?.status))")
                model.deleteTasks([story])
            }
            if let other = (doing["id"] as? String).flatMap(TaskItem.key) { model.deleteTasks([other]) }
            model.deleteTasks([id])
        }
        model.setProject(task.id, "Machine Identities")
        model.setTitle(task.id, "Rotate keys #doing #machine-identities #infra")
        let renamed = model.task(task.id)
        check("#status, #project and #tag in a title set the status, the project and a tag",
              renamed?.title == "Rotate keys" && renamed?.status == .doing && renamed?.project == "Machine Identities" && renamed?.tags.contains("infra") == true,
              "\(String(describing: renamed))")
        model.setTitle(task.id, "Rotate keys #story")
        check("#story is a tag, not a type: the status stays (T-220)", model.task(task.id)?.tags.contains("story") == true && model.task(task.id)?.status == .doing
              && TaskStatus(parsing: "story") == nil, "\(String(describing: model.task(task.id)))")
        let legacy = FileManager.default.temporaryDirectory.appending(path: "T-9001.md")
        try? "---\ntitle: Old idea\nstatus: story\n---\n".write(to: legacy, atomically: true, encoding: .utf8)
        let read = Vault.task(at: legacy, modified: .now)
        check("a note still on the story status reads as todo", read?.status == .todo, "\(String(describing: read))")
        try? FileManager.default.removeItem(at: legacy)
        // A subtask's note read empty (downloading, mid-write) keeps its last read and its parent, then reads again.
        let notes = FileManager.default.temporaryDirectory.appending(path: "HQ-selftest-vault-\(UUID().uuidString)")
        let taskNotes = notes.appending(path: "hq/tasks")
        try? FileManager.default.createDirectory(at: taskNotes, withIntermediateDirectories: true)
        let child = taskNotes.appending(path: "T-2.md")
        try? "---\ntitle: Parent\nlist: overview\n---\n".write(to: taskNotes.appending(path: "T-1.md"), atomically: true, encoding: .utf8)
        try? "---\ntitle: Child\nparent: T-1\n---\n".write(to: child, atomically: true, encoding: .utf8)
        let vault = Vault(vault: notes)
        let first = try? vault.scan(Vault.Cache())
        try? "".write(to: child, atomically: false, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(5)], ofItemAtPath: child.path)
        let early = try? vault.scan(first?.cache ?? Vault.Cache())
        check("a subtask's note read empty keeps its parent and says so", early?.tasks.first { $0.id == 2 }?.parent == 1
              && early?.unreadable == ["T-2.md"], "\(early?.unreadable ?? []) \(String(describing: early?.tasks.first { $0.id == 2 }))")
        // HQ never writes over a note it couldn't read: it would take it for an empty one.
        if let read = early?.tasks.first(where: { $0.id == 2 }) {
            var renamed = read
            renamed.title = "Saved over"
            check("a save over a task note read empty writes nothing", (try? vault.save(renamed)) == nil
                  && (try? String(contentsOf: child, encoding: .utf8)) == "")
        } else {
            check("the subtask's last read", false)
        }
        try? "---\ntitle: Child, renamed\nparent: T-1\n---\n".write(to: child, atomically: true, encoding: .utf8)
        let again = try? vault.scan(early?.cache ?? Vault.Cache())
        check("and is read again once it's whole", again?.tasks.first { $0.id == 2 }?.title == "Child, renamed" && again?.unreadable.isEmpty == true)
        check("a vault that isn't there can't be scanned: it isn't an empty one", (try? Vault(vault: notes.appending(path: "gone")).scan(Vault.Cache())) == nil)
        try? FileManager.default.removeItem(at: notes)
        let completions = model.titleCompletions("do")
        check("completions after # list statuses first, then projects and tags", completions.first == "doing", "\(completions)")
        check("completions find projects by their dashed name", model.titleCompletions("mach").contains("Machine-Identities"), "\(model.titleCompletions("mach"))")
        let automatic = model.labelColor(.tag, "infra")
        check("a tag's color follows its name until picked", automatic == LabelColor.automatic("infra") && model.labelColor(.tag, "Infra") == automatic)
        let picked: LabelColor = automatic == .mint ? .pink : .mint
        model.setLabelColor(picked, .tag, "infra")
        check("a picked color sticks", model.labelColor(.tag, "infra") == picked)
        model.setLabelColor(nil, .tag, "infra")
        check("Automatic goes back to the name's color", model.labelColor(.tag, "infra") == automatic)
        // Labels gave up the status hues (T-1005): a stored one reads, then is stored, as the nearest hue left.
        let colors = model.labelColors
        model.labelColors = colors.merging(["tag:old-red": "red", "tag:old-orange": "orange", "project:old-yellow": "yellow",
                                            "project:old-green": "green", "tag:kept": "teal"]) { $1 }
        check("a retired label hue reads as its nearest", model.labelColor(.tag, "old-red") == .pink && model.labelColor(.tag, "old-orange") == .brown
              && model.labelColor(.project, "old-yellow") == .brown && model.labelColor(.project, "old-green") == .mint)
        AppLog.expected.append("moved to the nearest label hue")
        model.migrateLabelColors()
        let stored = (Prefs.defaults.dictionary(forKey: "labels.colors") as? [String: String]) ?? [:]
        check("and is stored again as it, the others kept", stored["tag:old-red"] == "pink" && stored["tag:old-orange"] == "brown"
              && stored["project:old-yellow"] == "brown" && stored["project:old-green"] == "mint" && stored["tag:kept"] == "teal", "\(stored)")
        model.labelColors = colors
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
            let rendered = NSHostingView(rootView: MarkdownView(sample, title: title).environment(model).frame(width: width).fixedSize(horizontal: false, vertical: true))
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
        // What the viewer draws since T-368 item 7: callouts, highlights.
        let callout = ViewerBlock.prepare(Markdown.blocks("> [!warning]- Before the release\n> Ship after the canary.\n>\n> - one"), style: .current)
        if case .callout(let kind, let title, let fold, let inside)? = callout.first {
            check("a `> [!kind]` quote is a callout: its kind, title, fold and blocks", kind == "warning" && title == "Before the release" && fold == "-" && inside.count == 2,
                  "\(kind) \(title) \(fold) \(inside.count)")
        } else {
            check("a `> [!kind]` quote is a callout", false, "\(callout)")
        }
        if case .block(.paragraph(let marked))? = ViewerBlock.prepare(Markdown.blocks("Never ==retry a 4xx== and `==code==`"), style: .current).first {
            let lit = marked.runs.filter { $0.backgroundColor != nil }.map { String(marked[$0.range].characters) }
            check("`==words==` are highlighted, their marks gone, never in code", String(marked.characters) == "Never retry a 4xx and ==code==" && lit == ["retry a 4xx"],
                  "\(String(marked.characters)) \(lit)")
        } else {
            check("a highlighted paragraph", false)
        }
        if case .block(.paragraph(let linked))? = ViewerBlock.prepare(Markdown.blocks("Fixed in acme/registry#43, not `acme/registry#44`"), style: .current).first {
            let links = linked.runs.compactMap { $0.link?.absoluteString }
            check("`owner/repo#43` is a link to its issue or PR on GitHub, never in code (T-987)",
                  links == ["https://github.com/acme/registry/issues/43"] && String(linked.characters).contains("acme/registry#43"), "\(links)")
        } else {
            check("a paragraph with a GitHub reference", false)
        }
        let pictures = ["![A chart](https://example.com/chart.png)", "![[diagram.png]]", "![[Retry budget plan]]"]
            .map { ViewerBlock.prepare(Markdown.blocks($0), style: .current).first }
        let kinds = pictures.map { block -> String in
            switch block {
            case .image(let url, let alt): "image \(url.absoluteString) \(alt)"
            case .embed(let name): "embed \(name)"
            default: "other"
            }
        }
        check("an image alone is drawn, `![[picture.png]]` too; `![[Note]]` is a card that opens it",
              kinds == ["image https://example.com/chart.png A chart", "image hq-note:diagram.png diagram.png", "embed Retry budget plan"], "\(kinds)")
        // A task key and an HQ file's [[link]] open over what's open, Back returning (T-368 item 6).
        if let note = require("two tasks and a note to link", model.tasks.count >= 2 ? model.files.first ?? model.addFile(title: "Linked note") : nil) {
            let (first, second) = (model.tasks[0].id, model.tasks[1].id)
            model.open(.task(first))
            let key = model.openMarkdownLink(URL(string: "\(Markdown.taskScheme):\(second)")!)
            let opened = model.modal == .task(second) && model.modalStack == [.task(first)]
            let name = note.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? note.title
            let link = model.openMarkdownLink(URL(string: "\(Markdown.noteScheme):\(name)")!)
            check("a task key in text opens the task over what's open, an HQ file's [[link]] the note, Back returning",
                  key && opened && link && model.modal == .file(note.id) && model.modalStack == [.task(first), .task(second)],
                  "\(String(describing: model.modal)) \(model.modalStack)")
            model.closeModal()
        }
        check("a note's leading # Title is in Title 1 in the editor, its other headings at theirs",
              size("Retry") == KitType.pageTitle.nsFont.pointSize && size("Why") == KitType.heading2.nsFont.pointSize, "\(size("Retry") ?? 0) \(size("Why") ?? 0)")
        // Links between tasks, one way; pins and labels on files.
        guard let other = model.addTask(status: .todo, title: "Linked") else { return check("a task to link", false) }
        let linked = agent("task link", ["task": task.key, "item": other.key])
        check("task link T-a T-b shows T-b under T-a, not T-a under T-b",
              (linked["related"] as? [String]) == [other.key] && model.outputs(ofTask: task.id).contains(.task(other.id))
                && !model.outputs(ofTask: other.id).contains(.task(task.id)) && model.tasksWithOutputs.contains(task.id), "\(linked)")
        check("a task can't link to itself", (agent("task link", ["task": task.key, "item": task.key])["error"] as? JSONObject) != nil)
        model.link(.task(task.id), to: other.id)
        model.unlink(.task(other.id), from: task.id)
        check("Unlink removes the link from that task only",
              !model.outputs(ofTask: task.id).contains(.task(other.id)) && model.outputs(ofTask: other.id).contains(.task(task.id)))
        model.unlink(.task(task.id), from: other.id)
        // Blocked, blocked by and after: in the note, through hq, read back as written.
        let blocked = agent("task block", ["task": other.key, "reason": "Waiting on a decision"])
        _ = agent("task link", ["task": task.key, "blocked-by": other.key])
        let afterLinked = agent("task link", ["task": other.key, "after": task.key])
        check("a link that would go in a circle is refused", (afterLinked["error"] as? JSONObject) != nil, "\(afterLinked)")
        model.flushNoteWrites()
        let note = model.task(task.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
        let blockedNote = model.task(other.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
        check("Blocked and blocked by go to the notes' front matter", (blocked["blocked"] as? Bool) == true
              && blockedNote.contains("blocked: true") && blockedNote.contains("blocked_reason: Waiting on a decision")
              && note.contains("blocked_by: [\(other.key)]"), note + blockedNote)
        if let path = require("the task's note", model.task(task.id)?.path), let read = require("the task read back", Vault.task(at: URL(fileURLWithPath: path), modified: .now)),
           let path2 = require("the other task's note", model.task(other.id)?.path), let read2 = require("the other task read back", Vault.task(at: URL(fileURLWithPath: path2), modified: .now)) {
            check("the notes read back as written", read.blockedBy == [other.id] && read2.blocked && read2.blockedReason == "Waiting on a decision")
        }
        check("a task blocked by a Blocked one is held, and says so", model.taskFlow.state(task.id) == .blockedBy
              && model.flowText(task.id) == "blocked by \(other.key)" && model.flowText(other.id) == "Blocked: Waiting on a decision")
        // A reason takes no line break (T-780): one typed or sent through hq folds to a space.
        model.setBlockedReason(other.id, "Waiting on\na decision")
        let edited = model.task(other.id)?.blockedReason
        _ = agent("task block", ["task": other.key, "reason": "Waiting on\r\na decision"])
        check("a Block reason with a line break keeps one line, edited or through hq (T-780)",
              edited == "Waiting on a decision" && model.task(other.id)?.blockedReason == "Waiting on a decision",
              "\(edited ?? "none") / \(model.task(other.id)?.blockedReason ?? "none")")
        model.setStatus(other.id, .done)
        check("done lets both go: Blocked clears, the link holds nothing", model.task(other.id)?.blocked == false && model.taskFlow.state(task.id) != .blockedBy)
        _ = agent("task unlink", ["task": task.key, "blocked-by": other.key])
        check("task unlink --blocked-by takes the link off", model.task(task.id)?.blockedBy.isEmpty == true)
        model.setStatus(other.id, .todo)
        if let old = require("a note titled Older note", model.addFile(title: "Older note")), let pinned = require("a note titled Pinned note", model.addFile(title: "Pinned note")) {
            model.setFileLabels(pinned.id, project: .some("Registry"), tags: ["#perf", "perf"])
            model.setFileLabels(pinned.id, pinned: true)
            model.flushNoteWrites()
            let saved = model.file(pinned.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            check("a file's project, tags and pin go to its front matter", saved.contains("pinned: true") && saved.contains("project: Registry") && saved.contains("perf")
                  && model.file(pinned.id)?.tags == ["perf"], saved)
            check("pinned files come first", model.listedFiles.first?.id == pinned.id)
            model.pinnedOnly = true
            check("Pinned Only shows pinned files only", model.listedFiles.allSatisfy(\.pinned) && model.listedFiles.contains { $0.id == pinned.id }
                  && !model.listedFiles.contains { $0.id == old.id }, model.listedFiles.map { "\($0.title) pinned \($0.pinned)" }.joined(separator: ", "))
            model.pinnedOnly = false
        }
        let imported = agent("artifact add", ["url": "https://claude.ai/artifact/AbC123?sk=secret", "title": "Bench", "date": "2026-11-03", "task": task.key])
        agent("artifact add", ["url": "https://claude.ai/artifact/AbC123", "title": "Bench speed"])
        let artifacts = model.artifacts.filter { $0.id.absoluteString == "https://claude.ai/artifact/AbC123" }
        check("artifact add imports an artifact once, without its share key, with its date and task",
              imported["url"] as? String == "https://claude.ai/artifact/AbC123" && artifacts.count == 1 && artifacts.first?.title == "Bench speed"
                && artifacts.first?.tasks == [task.id] && artifacts.first.map { NoteDate.day($0.published) } == "2026-11-03", "\(imported)")
        // Projects: a folder and repositories, where sessions on their tasks and PRs start.
        let folder = FileManager.default.temporaryDirectory.path
        let projectLinked = agent("project edit", ["project": "Registry", "folder": folder, "repo": "https://github.com/acme/registry.git, acme/image-sync"])
        check("project edit sets a project's folder and repositories", projectLinked["folder"] as? String == (folder as NSString).abbreviatingWithTildeInPath
              && (projectLinked["repos"] as? [String]) == ["acme/registry", "acme/image-sync"], "\(projectLinked)")
        check("ls projects lists it", ((agent("ls", ["kind": "projects"])["projects"] as? [JSONObject]) ?? []).contains { $0["name"] as? String == "Registry" })
        model.setProject(task.id, "Registry")
        if let sub = require("a task titled Part", model.addSubtask(to: task.id, title: "Part")) {
            model.beginStart(task: sub.id)
            check("Start Session on a subtask starts in its parent's project's folder",
                  model.startDraft?.folder == (folder as NSString).abbreviatingWithTildeInPath || model.startDraft?.folder == folder, model.startDraft?.folder ?? "-")
            model.closeModal()
            model.deleteTasks([sub.id])
        }
        check("a PR's repository finds its project", model.project(ofRepo: "Acme/image-sync") == "Registry")
        model.setLinks("Registry", folder: .some(nil), repos: [])
        // task show: the tasks it's part of, its subtasks and what's linked, in JSON and as text.
        if let middle = require("a task titled Middle", model.addSubtask(to: task.id, title: "Middle")), let leaf = require("a task titled Leaf", model.addSubtask(to: middle.id, title: "Leaf")) {
            model.link(task: middle.id, url: URL(string: "https://github.com/acme/registry/pull/9")!)
            let shown = agent("task show", ["task": middle.key])
            let parents = (shown["parents"] as? [JSONObject])?.compactMap { $0["id"] as? String }
            let subtasks = (shown["subtasks"] as? [JSONObject])?.compactMap { $0["id"] as? String }
            let linked = (shown["linked"] as? [JSONObject])?.compactMap { $0["url"] as? String }
            check("task show carries its parents, subtasks and links", parents == [task.key] && subtasks == [leaf.key]
                  && linked == ["https://github.com/acme/registry/pull/9"], "\(shown)")
            let text = AgentCLI.human(shown)
            check("and prints them", text.contains("\nPart of: \(task.key) [") && text.contains("Subtasks (") && text.contains("\n  \(leaf.key) [")
                  && text.contains("Linked:\n  ") && text.contains("pull/9"), text)
            model.deleteTasks([middle.id])
        }
        // A deleted task's id isn't given again while a file still names it: a new task inherits nothing.
        if let gone = require("a task titled Gone soon", model.addTask(status: .todo, title: "Gone soon")), let file = require("a note titled Notes on what went", model.addFile(title: "Notes on what went", task: gone.id)) {
            model.deleteTasks([gone.id])
            let named = model.files.first { $0.id == file.id }?.tasks ?? []
            let expected = model.nextTaskID
            let next = model.addTask(status: .todo, title: "Comes after")
            check("a new task never takes the id of a deleted one a file still names", next.map { $0.id != gone.id && model.outputs(ofTask: $0.id).isEmpty } == true,
                  "gone \(gone.id), new \(String(describing: next?.id)), the file names \(named) (\(file.tasks)), next was \(expected), files \(model.files.count)")
            if let next { model.deleteTasks([next.id]) }
            model.deleteFile(file.id)
        }
        // The inbox (T-868): Active is what needs the user, Review, Fix and Merge, and Waiting for review; All adds Waiting on
        // others, which Active folds into the card's foot line (T-961).
        let github = model.github
        let filter = model.prFilter
        if model.github == nil { model.github = GitHubService.fixture() }
        model.prFilter = .active
        let active = model.reviewRequests
        let inbox = model.prInbox
        let activeListed = AppModel.prListed(inbox, under: .active), allListed = AppModel.prListed(inbox, under: .all)
        check("the section's count is what the card lists, each PR once", model.search.isEmpty && model.prListedCount == activeListed.count
              && Set(allListed.map(\.item.url)).count == allListed.count,
              "\(model.prListedCount) counted, \(activeListed.count) listed")
        model.prFilter = .all
        let all = model.reviewRequests
        check("under All the section counts Waiting on others too", model.prListedCount == allListed.count, "\(model.prListedCount) of \(allListed.count)")
        // T-941: a review approved by someone else that still asks for the user's stays in Review under Active; T-946: its pill
        // says "Waiting for you", its tooltip who approved it.
        let approvedWaiting = (inbox[.review] ?? []).joined().filter { $0.review == .approved && model.waitsForReview($0) }
        check("Active shows a review someone else approved that waits for the user, in Review, \"Waiting for you\", approved by noor in its tooltip",
              active.map(\.url) == all.map(\.url) && approvedWaiting.map(\.number) == [436]
              && model.reviewText(approvedWaiting[0]) == "Waiting for you"
              && model.reviewHelp(approvedWaiting[0]) == "Approved by noor; your review is still asked",
              "\(active.count) of \(all.count), approved and waiting in Review: \(approvedWaiting.map { "#\($0.number) \(model.reviewText($0)) (\(model.reviewHelp($0)))" })")
        // T-945: every pill's words fit whole beside its seal in the 176 pt column, at any window width; who asked for
        // changes is in the tooltip.
        let font = NSFont.systemFont(ofSize: KitType.secondary.nsFont.pointSize, weight: .semibold)
        let pills = (model.github?.items ?? []).map { model.reviewText($0) }
            + ["Waiting for you", "You asked for changes", "Approved by you", "Changes requested", "Review required", "Dismissed"]
        let room = Metric.rowStatus - 2 * Space.sm - Metric.iconMark - Space.xs
        let wide = pills.filter { ($0 as NSString).size(withAttributes: [.font: font]).width > room }
        let changes = (model.github?.items ?? []).first { $0.mine && $0.review == .changesRequested }
        check("every PR pill's words fit beside its seal; changes requested names who in its tooltip",
              wide.isEmpty && changes.map { model.reviewText($0) == "Changes requested" && model.reviewHelp($0) == "Changes requested by theo" } == true,
              "too wide for \(room) pt: \(wide); \(changes.map { "\(model.reviewText($0)) / \(model.reviewHelp($0))" } ?? "no PR with changes requested")")
        let listedGroups = { (listed: [(item: GitHubItem, group: PRGroupKind)]) in Set(listed.map(\.group)) }
        check("Active leaves out Waiting on others, All lists it; the other groups are the same under both",
              !listedGroups(activeListed).contains(.waiting) && listedGroups(allListed).contains(.waiting)
              && activeListed.map(\.item.url) == allListed.filter { !AppModel.prOnlyUnderAll.contains($0.group) }.map(\.item.url),
              PRGroupKind.allCases.map { kind in "\(kind): \(activeListed.filter { $0.group == kind }.count)/\(allListed.filter { $0.group == kind }.count)" }.joined(separator: ", "))
        // T-936: the user's PRs that wait for a reviewer are Waiting for review, under Active and All (T-961); Waiting on
        // others holds the reviews they gave; what they dismissed is Dismissed (T-1039).
        let forReview = (inbox[.waitingReview] ?? []).joined()
        let others = (inbox[.waiting] ?? []).joined()
        check("the user's PRs waiting for a review are Waiting for review under both filters; Waiting on others is the reviews given (T-1039)",
              !forReview.isEmpty && !others.isEmpty
              && forReview.allSatisfy { $0.mine && !$0.reviewRequested && $0.review != .approved && $0.state == .open }
              && others.allSatisfy { !model.dismissed($0) && (!$0.mine || $0.reviewRequested) },
              "for review \(forReview.map(\.number)), waiting on others \(others.map(\.number))")
        // T-959: one of the user's, approved, stays in Merge while its checks run.
        let onChecks = (model.github?.items ?? []).filter { $0.mine && !$0.reviewRequested && $0.state == .open && $0.review == .approved && $0.checks == .running }
        check("the user's approved PR stays in Merge while its checks run",
              !onChecks.isEmpty && onChecks.allSatisfy { item in (inbox[.merge] ?? []).joined().contains(item) },
              onChecks.map { "#\($0.number): \(model.prGroup($0))" }.joined(separator: ", "))
        let grouped = { (kind: PRGroupKind) in inbox[kind]?.map { $0[0] } ?? [] }
        check("the inbox groups by what to do: Review what waits, Fix changes requested or failed checks, Merge what's approved",
              !grouped(.review).isEmpty && grouped(.review).allSatisfy(model.waitsForReview)
              && grouped(.fix).allSatisfy { $0.mine && ($0.review == .changesRequested || $0.checks == .failed) }
              && grouped(.merge).allSatisfy { $0.mine && $0.review == .approved && $0.checks != .failed }
              && !grouped(.waiting).isEmpty, PRGroupKind.allCases.map { "\($0): \(grouped($0).map(\.number))" }.joined(separator: ", "))
        check("each group lists the latest first", PRGroupKind.allCases.allSatisfy { kind in
            let dates = grouped(kind).map { $0.mine && !$0.reviewRequested ? $0.updatedAt : $0.reviewAskedAt }
            return dates == dates.sorted(by: >)
        })
        check("reviews come the latest asked first", all.map(\.reviewAskedAt) == all.map(\.reviewAskedAt).sorted(by: >),
              all.map { "\($0.number)" }.joined(separator: " "))
        let mine = model.ownPullRequests
        check("the user's own come the latest updated first", mine.count > 1 && mine.map(\.updatedAt) == mine.map(\.updatedAt).sorted(by: >),
              mine.map { "\($0.number)" }.joined(separator: " "))
        check("a chip's selection key names its link", ModalRoute(selectionKey: ModalRoute.github("https://github.com/a/b/pull/1").chipKey(task: 12))
              == .github("https://github.com/a/b/pull/1") && ModalRoute(selectionKey: "task:12") == nil)
        // hq ls prs: as on the page, by group, each with its status.
        let listed = (agent("ls", ["kind": "prs"])["prs"] as? [JSONObject]) ?? []
        let groups = listed.compactMap { ($0["group"] as? String).flatMap(PRGroupKind.init(rawValue:)) }
        let order = groups.compactMap { PRGroupKind.allCases.firstIndex(of: $0) }
        check("hq ls prs lists by group, Review first, as on the page", !groups.isEmpty && order == order.sorted() && groups.first == .review
              && (listed.first?["status"] as? String)?.lowercased().hasSuffix("waiting for you") == true, groups.map(\.rawValue).joined(separator: " "))
        let everyGroup = ((agent("ls", ["kind": "prs", "all": "true"])["prs"] as? [JSONObject]) ?? []).compactMap { $0["group"] as? String }
        check("hq ls prs lists Waiting for review and not Waiting on others, as Active does; --all, both",
              !groups.contains(.waiting) && !groups.contains(.dismissed) && groups.contains(.waitingReview)
              && everyGroup.contains(PRGroupKind.waiting.rawValue) && everyGroup.contains(PRGroupKind.waitingReview.rawValue),
              "\(groups.map(\.rawValue).joined(separator: " ")); --all: \(everyGroup.joined(separator: " "))")
        // T-939: a PR row's date column says what its date is.
        let dated = PRGroupKind.allCases.flatMap { (inbox[$0] ?? []).joined() }
        let wrong = dated.filter { item in
            let date = model.prDate(item)
            let expected: (String, Date) = item.mine ? ("Updated", item.updatedAt)
                : item.reviewRequestedAt.map { ("Review asked", $0) } ?? item.myReviewAt.map { ("Reviewed", $0) } ?? ("Updated", item.updatedAt)
            return date != expected
        }
        let help = RowDate.help("Review asked", .now.addingTimeInterval(-3600), now: .now)
        check("each PR row's date says what it is, Review asked, Reviewed or Updated, its full date in the tooltip",
              !dated.isEmpty && wrong.isEmpty && help.hasPrefix("Review asked ") && help.contains(" at "),
              "\(wrong.map { "#\($0.number) \(model.prDate($0).what)" }) · \(help)")
        // T-941: hq ls prs lists what the page lists, group by group, under each filter: the folded stacks' PRs too (T-961).
        for (pageFilter, args) in [(PRFilter.active, ["kind": "prs"]), (.all, ["kind": "prs", "all": "true"])] {
            model.prFilter = pageFilter
            let page = AppModel.prListed(model.prInbox, under: pageFilter).map { "\($0.group.rawValue) #\($0.item.number)" }
            let cli = ((agent("ls", args)["prs"] as? [JSONObject]) ?? []).compactMap { pr in
                (pr["group"] as? String).map { "\($0) #\(pr["number"] as? Int ?? 0)" }
            }
            check("hq ls prs lists what the page lists under \(pageFilter.title), stacked PRs folded on the page too", !page.isEmpty && cli == page
                  && (81...84).allSatisfy { number in cli.contains { $0.hasSuffix(" #\(number)") } },
                  "page: \(page.joined(separator: ", "))\ncli: \(cli.joined(separator: ", "))")
        }
        stackFoldChecks(model)
        model.prFilter = filter
        model.github = github
        check("the PR section says when GitHub last answered", PullRequestsSection.updated(.now, now: .now) == "Updated just now"
              && PullRequestsSection.updated(.now.addingTimeInterval(-180), now: .now).hasPrefix("Updated 3 min"),
              PullRequestsSection.updated(.now.addingTimeInterval(-180), now: .now))

        // Linking by hand: a file, an artifact, a PR and a task; Link… offers what isn't linked yet; each unlinks.
        if let target = require("a link target task", model.addTask(status: .todo, title: "Link target")), let other = require("another task", model.addTask(status: .todo, title: "Other")),
           let file = require("a file note to link", model.addFile(title: "Link me", body: "# Link me\n", session: nil, task: nil)) {
            let artifact = model.importArtifact(URL(string: "https://claude.ai/artifact/selftest-link")!, title: "Linked page")
            let pr = ModalRoute.github("https://github.com/acme/registry/pull/77")
            let routes: [ModalRoute] = [.file(file.id), .artifact(artifact.id), pr, .task(other.id)]
            check("Link… offers files and artifacts not linked yet", LinkPicker.matches(model, task: target.id, query: "Link").contains(.file(file.id))
                  && LinkPicker.matches(model, task: target.id, query: "Linked page") == [.artifact(artifact.id)])
            // T-298: a task by its key or words, a pasted address first; T-299: any web page links and shows.
            let page = "https://www.example.com/docs/page/"
            check("Link… finds a task by its key, and puts a pasted address first", LinkPicker.matches(model, task: target.id, query: other.key).first == .task(other.id)
                  && LinkPicker.matches(model, task: target.id, query: "Oth").contains(.task(other.id))
                  && LinkPicker.matches(model, task: target.id, query: page).first == .web(page)
                  && LinkPicker.matches(model, task: target.id, query: "https://github.com/acme/registry/pull/77").first == pr
                  && !LinkPicker.matches(model, task: target.id, query: target.key).contains(.task(target.id)))
            let viaCLI = agent("task link", ["task": target.key, "item": page])
            check("a web page links to a task and shows under it, named by its address", viaCLI["error"] == nil
                  && model.outputs(ofTask: target.id).contains(.web(page)) && model.title(of: .web(page)) == "example.com/docs/page"
                  && model.shortTitle(of: .web(page)) == "example.com" && ModalRoute(itemKey: ModalRoute.web(page).selectionKey) == .web(page),
                  "\(model.outputs(ofTask: target.id))")
            model.unlink(.web(page), from: target.id)
            check("and unlinks", !model.isLinked(.web(page), to: target.id))
            for route in routes { model.link(route, to: target.id) }
            check("a file, an artifact, a PR and a task link to a task by hand", routes.allSatisfy { model.isLinked($0, to: target.id) }
                  && Set(routes).isSubset(of: Set(model.outputs(ofTask: target.id))), "\(model.outputs(ofTask: target.id))")
            check("and Link… no longer offers them", !LinkPicker.matches(model, task: target.id, query: "").contains(.file(file.id)))
            let unlinked = agent("task unlink", ["task": target.key, "item": other.key])
            check("task unlink unlinks a task", !model.isLinked(.task(other.id), to: target.id) && unlinked["error"] == nil, "\(unlinked)")
            check("and says when there's nothing to unlink", agent("task unlink", ["task": target.key, "item": other.key])["error"] != nil)
            for route in routes { model.unlink(route, from: target.id) }
            check("each unlinks", routes.allSatisfy { !model.isLinked($0, to: target.id) })
            check("a dragged item's key names it again", routes.allSatisfy { ModalRoute(itemKey: $0.selectionKey) == $0 })
            // A file's checkbox ticks from its view, one Undo step.
            model.editFileBody(file.id, "# Link me\n\n- [ ] one\n- [ ] two\n")
            model.toggleFileCheckbox(file.id, at: 1)
            check("a click on a file's checkbox ticks it in the note, one Undo step", (model.fileBody(file.id) ?? "").contains("- [ ] one\n- [x] two")
                  && model.undoManager?.undoActionName == "Tick Checkbox", model.fileBody(file.id) ?? "")
            model.deleteTasks([target.id, other.id])
            model.deleteFile(file.id)
            model.artifacts.removeAll { $0.id == artifact.id }
        }
        // The terminal the user looks at: its done session is read; one that waits for an answer stays.
        var done = SessionItem(id: "look-done", status: SessionStatus(state: .done, unread: true, since: .now), cwd: "/tmp", repo: "", branch: "",
                               origin: nil, started: .now, order: 900)
        done.tty = "/dev/ttys901"
        var asks = SessionItem(id: "look-asks", status: SessionStatus(state: .waiting(.question), unread: true, since: .now), cwd: "/tmp", repo: "", branch: "",
                               origin: nil, started: .now, order: 901)
        asks.tty = "/dev/ttys902"
        model.put(done)
        model.put(asks)
        check("a card blinks while its session asks; one done unread doesn't", !model.blinks(done) && model.blinks(asks))
        model.lookedAt(tty: "/dev/ttys902")
        model.lookedAt(tty: "/dev/ttys901")
        check("looking at a done session's terminal reads it; a question waits", model.session("look-done")?.status.unread == false
              && model.session("look-asks")?.status.needsYou == true)
        check("and neither blinks", model.session("look-asks").map(model.blinks) == false && model.session("look-done").map(model.blinks) == false)
        // A ping is read once its session's terminal is focused, its face gone from who waits; another's stays (T-697).
        var pinging = SessionItem(id: "look-ping", status: SessionStatus(state: .idle, since: .now), cwd: "/tmp", repo: "", branch: "",
                                  origin: nil, started: .now, order: 902)
        pinging.tty = "/dev/ttys903"
        var neighbor = pinging
        neighbor.id = "look-other"
        neighbor.tty = "/dev/ttys904"
        model.put(pinging)
        model.put(neighbor)
        let ping = model.ping("Canary green, merge?", source: pinging.id)
        let otherPing = model.ping("Need a look", source: neighbor.id)
        model.lookedAt(tty: "/dev/ttys901")
        check("a session's unread ping makes its terminal worth watching", model.terminalLookMatters
              && model.waitingItems.contains { $0.session?.id == pinging.id })
        model.lookedAt(tty: "/dev/ttys903")
        check("focusing a session's terminal reads its pings, and its face leaves who waits",
              model.notices.first { $0.id == ping.id }?.readAt != nil && !model.waitingItems.contains { $0.session?.id == pinging.id })
        check("another session's ping stays", model.notices.first { $0.id == otherPing.id }?.readAt == nil
              && model.waitingItems.contains { $0.session?.id == neighbor.id })
        model.notices.removeAll { $0.id == ping.id || $0.id == otherPing.id }
        model.sessions.removeAll { $0.id.hasPrefix("look-") }
        // A task added below one with a project takes it; a first child has it from its parent.
        if let above = require("a task titled Above", model.addTask(status: .todo, title: "Above")) {
            model.setProject(above.id, "Registry")
            let below = model.addTask(after: above.id)
            check("a task added below one with a project takes its project", below?.project == "Registry", "\(String(describing: below?.project))")
            let child = model.addSubtask(to: above.id)
            check("a subtask takes its parent's project", child?.project == "Registry")
            if let child, let first = model.addTask(after: above.id) {
                // N on a task open with subtasks: its new first child, with the project too.
                check("a new first child takes the project in effect", first.project == "Registry" && model.taskTree.parent(of: first.id) == above.id,
                      "\(String(describing: first.project)) under \(String(describing: model.taskTree.parent(of: first.id)))")
                _ = child
            }
            model.deleteTasks([above.id] + (below.map { [$0.id] } ?? []))
        }
        // View › Zoom scales every size and font, and Actual Size brings them back.
        let row = Metric.outlineRow
        let text = KitType.title.nsFont.pointSize
        model.zoom(by: 2)
        let zoomed = model.zoom
        check("Zoom In scales rows, spacing and text", zoomed == 1.3 && Metric.outlineRow == row * 1.3 && Space.md == 12 * 1.3
              && abs(KitType.title.nsFont.pointSize - text * 1.3) < 0.01, "zoom \(zoomed), row \(Metric.outlineRow), text \(KitType.title.nsFont.pointSize)")
        model.zoom = 1
        check("Actual Size puts them back", Metric.outlineRow == row && KitType.title.nsFont.pointSize == text)
        // Remove from HQ takes an artifact off the list; the page stays on claude.ai.
        let elsewhere = ArtifactItem(id: URL(string: "https://claude.ai/artifact/selftest-v3")!, title: "Pitch visuals", session: "s-2",
                                     published: .now, tasks: [])
        model.artifacts.append(elsewhere)
        model.removeArtifact(elsewhere.id)
        check("Remove from HQ takes an artifact off the list", !model.artifacts.contains { $0.id == elsewhere.id })
        // Link to Task…'s finder: a number finds its task first, words find titles.
        if let found = require("a task titled Findable widget", model.addTask(status: .todo, title: "Findable widget")) {
            check("the task finder finds a task by its number and by its title",
                  TaskFinder.matches(model, query: "\(found.id)").first?.id == found.id
                  && TaskFinder.matches(model, query: "findable").contains { $0.id == found.id })
            model.deleteTasks([found.id])
        }
        // A search shows the tasks whose title has it, and their parents: not their siblings.
        if let parent = require("a task titled Searchable parent", model.addTask(status: .todo, title: "Searchable parent")), let hit = require("a task titled Needle here", model.addSubtask(to: parent.id, title: "Needle here")),
           require("a task titled Hay", model.addSubtask(to: parent.id, title: "Hay")) != nil {
            model.taskSearch = "needle"
            let snapshot = OutlineSnapshot.make(model)
            check("a search shows the tasks that match and their parents, not their siblings",
                  snapshot.children(of: .header).contains(.task(parent.id)) && snapshot.children(of: .task(parent.id)) == [.task(hit.id)],
                  "\(snapshot.children(of: .task(parent.id)))")
            // It finds backlog and done tasks while they're hidden, and a project or a tag by its name (T-471).
            model.setStatus(parent.id, .backlog)
            model.setStatus(hit.id, .done)
            check("a search finds hidden backlog and done tasks", OutlineSnapshot.make(model).children(of: .task(parent.id)) == [.task(hit.id)])
            model.setProject(parent.id, "Needlework")
            model.setStatus(hit.id, .todo)
            model.taskSearch = "needlework"
            check("a search finds a project by its name", OutlineSnapshot.make(model).children(of: .header).contains(.task(parent.id)))
            model.taskSearch = ""
            model.deleteTasks([parent.id])
        }
        // The Backlog and Done toggles (T-471): each hides its tasks at every level, a backlog one with all under it; a done
        // task with an open one under it stays.
        if let open = require("a task titled Open now", model.addTask(status: .todo, title: "Open now")), let openDone = require("a task titled Done here", model.addSubtask(to: open.id, title: "Done here")),
           let openLater = require("a task titled Later here", model.addSubtask(to: open.id, title: "Later here")),
           let later = require("a task titled A story for later", model.addTask(status: .backlog, title: "A story for later")), let laterStep = require("a task titled Its step", model.addSubtask(to: later.id, title: "Its step")),
           let finished = require("a task titled Finished, but not all", model.addTask(status: .todo, title: "Finished, but not all")), let leftover = require("a task titled Left over", model.addSubtask(to: finished.id, title: "Left over")) {
            model.setStatus(openDone.id, .done)
            model.setStatus(openLater.id, .backlog)
            model.setStatus(finished.id, .done)
            let saved = (model.showBacklog, model.showDone)
            (model.showBacklog, model.showDone) = (false, false)
            var snapshot = OutlineSnapshot.make(model)
            let tops = snapshot.children(of: .header)
            check("at rest: no backlog or done task at any level, a backlog story with its steps",
                  tops.contains(.task(open.id)) && !tops.contains(.task(later.id)) && snapshot.children(of: .task(open.id)).isEmpty
                  && OutlineSnapshot.matches(model).contains(open.id), "\(snapshot.children(of: .task(open.id)))")
            check("a done task with an open one under it stays, so no open task hides",
                  tops.contains(.task(finished.id)) && snapshot.children(of: .task(finished.id)) == [.task(leftover.id)])
            model.showBacklog = true
            snapshot = OutlineSnapshot.make(model)
            check("Backlog shows them where they sit, steps too", snapshot.children(of: .header).contains(.task(later.id))
                  && snapshot.children(of: .task(later.id)) == [.task(laterStep.id)] && snapshot.children(of: .task(open.id)) == [.task(openLater.id)])
            (model.showBacklog, model.showDone) = (false, true)
            snapshot = OutlineSnapshot.make(model)
            check("Done shows done tasks where they sit", snapshot.children(of: .task(open.id)) == [.task(openDone.id)])
            (model.showBacklog, model.showDone) = saved
            model.deleteTasks([open.id, later.id, finished.id])
        }
        // --parent moves a task under another, or out to the top.
        if let child = require("a task titled Child", model.addTask(status: .todo, title: "Child")) {
            let moved = agent("task edit", ["task": child.key, "parent": task.key])
            check("task edit --parent makes it the last subtask", model.taskTree.parent(of: child.id) == task.id && model.taskTree.children(of: task.id).last == child.id,
                  "\(moved)")
            let refused = agent("task edit", ["task": task.key, "parent": child.key])
            check("and refuses a parent inside its own subtree", refused["error"] != nil && model.taskTree.parent(of: task.id) == nil, "\(refused)")
            _ = agent("task edit", ["task": child.key, "parent": "none"])
            check("--parent none makes it top level", model.taskTree.parent(of: child.id) == nil)
            model.deleteTasks([child.id])
        }
        check("Import Artifact takes only claude.ai artifact links",
              AppModel.artifactURL(" https://claude.ai/artifact/x?sk=k#top\n")?.absoluteString == "https://claude.ai/artifact/x"
                && AppModel.artifactURL("https://claude.ai/chat/x") == nil && AppModel.artifactURL("http://claude.ai/artifact/x") == nil
                && AppModel.artifactURL("not a link") == nil)
        model.deleteTasks([task.id, other.id])
    }
}
