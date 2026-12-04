import Foundation
import HQKit

extension AgentCommands {
    static let files: [AgentCommand] = [
        AgentCommand(name: "file new", summary: "Create a note in HQ's files, named \"<today> - <title>\", linked to this session (and --task), and print its name.",
                     params: [.init(name: "title", required: true, positional: true, help: "the note's title, without a date (one in front becomes the note's date)"),
                              .init(name: "task", help: "T-12: the task it belongs to (default: this session's, when it has one)"),
                              .init(name: "body", help: "the note in markdown; - reads stdin")],
                     example: "hq file new \"Push path plan\" --task T-12 --body -", output: fileOutput) { args, model in try newFileCommand(args, model) },
        AgentCommand(name: "file show", summary: "Show a note's text, without its front matter.",
                     params: [.init(name: "file", required: true, positional: true, help: "its name as file new printed it (.md optional), its path, or its title")],
                     example: "hq file show \"2026-11-03 - Push plan\"", output: fileOutput + "; body", readOnly: true) { args, model in
            let file = try findFile(args, model)
            var json = file.agentJSON
            json["body"] = model.fileBodyNow(file.id)
            return json
        },
        AgentCommand(name: "file write", summary: "Replace a note's text, one ## section of it (--section), one exact text in it (--replace), or add to its end; its front matter stays.",
                     params: [.init(name: "file", required: true, positional: true, help: "its name as file new printed it (.md optional), its path, or its title"),
                              .init(name: "body", help: "the markdown, or with --section that section's; - reads stdin"),
                              .init(name: "append", kind: .boolean, help: "add --body to the end instead of replacing"),
                              .init(name: "section", help: "Findings: replace the text under that heading (added at the end when there's none) with --body"),
                              .init(name: "clear", kind: .boolean, help: "with --section: take that section out, its heading too; alone: empty the note"),
                              .init(name: "replace", help: "an exact text of the note, found once, to change"),
                              .init(name: "with", help: "what --replace becomes (empty removes it)")],
                     example: "hq file write \"2026-11-03 - Push plan\" --section \"Next steps\" --body -", output: fileOutput) { args, model in try writeFileCommand(args, model) },
        AgentCommand(name: "file delete", summary: "Delete a note, as Delete does in HQ: it goes to the Trash, or the command fails and the note stays.",
                     params: [.init(name: "file", required: true, positional: true, help: "its name as file new printed it (.md optional), its path, or its title")],
                     example: "hq file delete \"2026-11-03 - Push plan\" --yes", output: "{deleted: name}, or without --yes {wouldDelete: name}",
                     destructive: true) { args, model in
            let file = try findFile(args, model)
            guard args.confirmed else { return ["wouldDelete": file.id, "text": "Would delete “\(file.title)” (\(file.id)). Again with --yes to delete."] }
            if let stayed = model.deleteFile(file.id, tell: false) {
                throw AgentError.failed("Didn't delete “\(file.title)”: its note couldn't go to the Trash: \(stayed.reason)")
            }
            return ["deleted": file.id, "text": "Deleted “\(file.title)”: its note is in the Trash."]
        },
        AgentCommand(name: "artifact add", summary: "Add a claude.ai artifact HQ didn't capture, by its URL. Again with the same URL updates it.",
                     params: [.init(name: "url", required: true, positional: true, help: "https://claude.ai/artifact/…; a ?sk= share key is dropped"),
                              .init(name: "title", required: true, help: "its title"),
                              .init(name: "date", help: "when it was published, 2026-11-03 (default: now)"),
                              .init(name: "task", help: "T-12: the task it belongs to")],
                     example: "hq artifact add https://claude.ai/artifact/abc --title \"Bench speed\" --date 2026-11-03", output: "{url, title, published, tasks}") { args, model in
            let raw = try args.required("url")
            guard let url = AppModel.artifactURL(raw) else { throw AgentError.usage("not a claude.ai artifact URL: \(raw)") }
            let title = try args.required("title").trimmingCharacters(in: .whitespaces)
            let date = try args.string("date").map { text in
                guard let date = NoteDate.parse(text) else { throw AgentError.usage("--date takes 2026-11-03") }
                return date
            }
            let task = try args.string("task").map { ref in
                guard let task = model.task(TaskItem.key(ref)) else { throw AgentError.notFound("no task \(ref). Run `hq ls tasks`") }
                return task.id
            }
            return model.importArtifact(url, title: title, published: date, task: task).agentJSON
        },
    ]

    /// A note by its name, path or title.
    private static func findFile(_ args: Args, _ model: AppModel) throws -> FileItem {
        let ref = try args.required("file")
        guard let file = file(ref, model) else { throw AgentError.notFound("no note \(ref). Run `hq ls files`") }
        return file
    }

    /// The name `file new` printed (with or without .md), a path, or a title only one note has.
    static func file(_ ref: String, _ model: AppModel) -> FileItem? {
        if let file = model.file(ref: ref) { return file }
        let titled = model.files.filter { $0.title.caseInsensitiveCompare(ref.trimmingCharacters(in: .whitespaces)) == .orderedSame }
        return titled.count == 1 ? titled[0] : nil
    }

    static func newFileCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let session = model.session(args.string(sessionArg))
        let task = try args.string("task").map { ref in
            guard let task = model.task(TaskItem.key(ref)) else { throw AgentError.notFound("no task \(ref)") }
            return task.id
        } ?? session.flatMap { model.tasks(of: $0.id).count == 1 ? model.tasks(of: $0.id)[0].id : nil }
        // "2026-11-10 - Plan" is "Plan" of that day: the name gets one date.
        var title = try args.required("title").trimmingCharacters(in: .whitespacesAndNewlines)
        var date = Date.now
        if let match = title.firstMatch(of: /^(\d{4}-\d{2}-\d{2})\s+-\s+(\S.*)$/), let day = NoteDate.parse(String(match.output.1)) {
            title = String(match.output.2)
            date = day
        }
        guard let file = model.addFile(title: title, body: args.string("body") ?? "", session: session?.id, task: task, date: date) else {
            throw AgentError.invalid("could not create the note. Check that the vault is reachable")
        }
        return file.agentJSON
    }

    static func writeFileCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let file = try findFile(args, model)
        let current = model.fileBodyNow(file.id)
        let text: String
        if let old = args.string("replace") {
            guard args.string("body") == nil, args.string("section") == nil else { throw AgentError.usage("--replace changes one text: leave out --body and --section") }
            guard let new = args.string("with") else { throw AgentError.usage("--replace needs --with: what it becomes (\"\" removes it)") }
            text = try PartialEdit.replace(old, with: new, in: current, what: file.name)
        } else if try args.bool("clear") == true {
            guard args.string("body") == nil, try args.bool("append") != true else { throw AgentError.usage("--clear empties: leave out --body and --append") }
            text = try args.string("section").map { try PartialEdit.removing($0, from: current, what: file.name) } ?? ""
        } else {
            guard let body = args.string("body") else { throw AgentError.usage("give the text with --body (- reads stdin), or change one part with --replace \"old\" --with \"new\"") }
            if let section = args.string("section") {
                text = try PartialEdit.section(section, in: current, with: body)
            } else if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw AgentError.usage("--body is empty: give the text (- reads stdin), or empty the note on purpose with --clear")
            } else if try args.bool("append") == true {
                text = current.trimmingCharacters(in: .newlines) + "\n\n" + body.trimmingCharacters(in: .newlines) + "\n"
            } else {
                text = body
            }
        }
        model.saveFileBody(file.id, text)
        if let session = args.string(sessionArg), model.session(session) != nil, !file.sessions.contains(session) {
            model.changeFile(file.id, "Link Session") { $0.sessions.append(session) }
        }
        // As the next vault scan reads it: written now.
        var json = (model.file(file.id) ?? file).agentJSON
        json["modified"] = JSON.date(.now)
        return json
    }
}
