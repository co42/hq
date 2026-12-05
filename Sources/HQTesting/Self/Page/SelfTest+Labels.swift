import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension SelfTest {
    // MARK: Labels

    /// Short titles, title words, completions, label colors, the Story status, and a file's labels and pin.
    static func labelChecks(_ model: AppModel) {
        guard let task = model.addTask(status: .todo, title: "Labels") else { return check("a task for labels", false) }
        let long = model.files.first { $0.title.count > AppModel.shortTitleLength }
        let pr = model.github?.items.first
        check("a link at rest reads T-34, #418 or a file's first letters", model.shortTitle(of: .task(task.id)) == task.key
              && pr.map { model.shortTitle(of: .github($0.url)) == "#\($0.number)" } ?? true
              && long.map { model.shortTitle(of: .file($0.id)).hasSuffix("…") && model.shortTitle(of: .file($0.id)).count <= AppModel.shortTitleLength + 1 } ?? true,
              "\(model.shortTitle(of: .task(task.id))) \(pr.map { model.shortTitle(of: .github($0.url)) } ?? "-") \(long.map { model.shortTitle(of: .file($0.id)) } ?? "-")")
        let past = model.now.addingTimeInterval(-20 * 60), said = RelativeDateTimeFormatter()
        said.dateTimeStyle = .named
        check("a time 20 minutes before the model's clock reads as past (T-1167)",
              model.ago(past) == said.localizedString(for: past, relativeTo: model.now), "\(model.ago(past))")
        model.setProject(task.id, "Machine Identities")
        model.setTitle(task.id, "Rotate keys #doing #machine-identities #infra")
        let renamed = model.task(task.id)
        check("#status, #project and #tag in a title set the status, the project and a tag",
              renamed?.title == "Rotate keys" && renamed?.status == .doing && renamed?.project == "Machine Identities" && renamed?.tags.contains("infra") == true,
              "\(String(describing: renamed))")
        model.setTitle(task.id, "Rotate keys #story")
        check("#story is a tag, not a type: the status stays (T-220)", model.task(task.id)?.tags.contains("story") == true && model.task(task.id)?.status == .doing
              && TaskStatus(parsing: "story") == nil, "\(String(describing: model.task(task.id)))")
        // A status typed in a title follows the menus' rules (T-1059).
        model.block(task.id, reason: "Waits on infra")
        model.setTitle(task.id, "Rotate keys #done")
        check("#done in a title unblocks the task, as Mark Done does",
              model.task(task.id).map { $0.status == .done && $0.done != nil && !$0.blocked && $0.blockedReason == nil } == true,
              "\(String(describing: model.task(task.id)))")
        if let later = model.addTask(status: .backlog, title: "Later story"), let step = model.addSubtask(to: later.id, title: "Later step") {
            model.setTitle(step.id, "Later step #doing")
            check("#doing in a title takes its backlog parent to todo, as Move to Doing does",
                  model.task(step.id)?.status == .doing && model.task(step.id)?.doing != nil && model.task(later.id)?.status == .todo,
                  "\(String(describing: model.task(later.id)?.status))")
            model.setStatus(later.id, .backlog)
            let typed = model.addSubtask(to: later.id, title: "Now step #doing")
            check("a new subtask typed #doing takes its backlog parent to todo", typed?.status == .doing && model.task(later.id)?.status == .todo,
                  "\(String(describing: model.task(later.id)?.status))")
            model.deleteTasks([later.id])
        } else {
            check("a backlog story with a step for the title checks", false)
        }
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
        let colors = model.settings.labelColors
        model.settings.labelColors = colors.merging(["tag:old-red": "red", "tag:old-orange": "orange", "project:old-yellow": "yellow",
                                                     "project:old-green": "green", "tag:kept": "teal"]) { $1 }
        check("a retired label hue reads as its nearest", model.labelColor(.tag, "old-red") == .pink && model.labelColor(.tag, "old-orange") == .brown
              && model.labelColor(.project, "old-yellow") == .brown && model.labelColor(.project, "old-green") == .mint)
        AppLog.expected.append("moved to the nearest label hue")
        model.migrateLabelColors()
        let stored = Prefs.settings.value?.labelColors ?? [:]
        check("and is stored again as it, the others kept", stored["tag:old-red"] == "pink" && stored["tag:old-orange"] == "brown"
              && stored["project:old-yellow"] == "brown" && stored["project:old-green"] == "mint" && stored["tag:kept"] == "teal", "\(stored)")
        model.settings.labelColors = colors
        // Pins and labels on files.
        if let old = require("a note titled Older note", model.addFile(title: "Older note")), let pinned = require("a note titled Pinned note", model.addFile(title: "Pinned note")) {
            model.setFileLabels(pinned.id, project: .some("Registry"), tags: ["#perf", "perf"])
            model.setFileLabels(pinned.id, pinned: true)
            model.flushNoteWrites()
            let saved = model.file(pinned.id).flatMap(\.path).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
            check("a file's project, tags and pin go to its front matter", saved.contains("pinned: true") && saved.contains("project: Registry") && saved.contains("perf")
                  && model.file(pinned.id)?.tags == ["perf"], saved)
            check("pinned files come first", model.listedFiles.first?.id == pinned.id)
            model.settings.pinnedOnly = true
            check("Pinned Only shows pinned files only", model.listedFiles.allSatisfy(\.pinned) && model.listedFiles.contains { $0.id == pinned.id }
                  && !model.listedFiles.contains { $0.id == old.id }, model.listedFiles.map { "\($0.title) pinned \($0.pinned)" }.joined(separator: ", "))
            model.settings.pinnedOnly = false
        }
        // An artifact found by its address follows every change to the list: an insert before it, a label, its removal.
        let url = URL(string: "https://claude.ai/artifact/selftest-index")!
        model.importArtifact(url, title: "Indexed page")
        model.artifacts.insert(ArtifactItem(id: URL(string: "https://claude.ai/artifact/selftest-first")!, title: "First", published: .now), at: 0)
        model.setTags(of: .artifact(url), ["indexed"])
        let found = model.artifactItem(url)
        model.removeArtifact(url)
        model.artifacts.removeAll { $0.id.absoluteString.hasSuffix("selftest-first") }
        check("an artifact's lookup follows the list: moved, labeled, removed", found?.title == "Indexed page" && found?.tags == ["indexed"]
              && model.artifactItem(url) == nil, "\(String(describing: found))")
        model.deleteTasks([task.id])
    }
}
