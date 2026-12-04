import Foundation
import HQKit

extension AgentCommands {
    /// A URL, a session id or a file, linked to a task.
    static func linkItem(_ ref: String, to id: Int, _ model: AppModel) throws {
        let route = try item(ref, model)
        guard route != .task(id) else { throw AgentError.usage("a task can't link to itself") }
        model.link(route, to: id)
    }

    /// `T-12,https://…,Push plan`: what each piece names, a task, an artifact, any other URL, a session, a file.
    /// A piece that names nothing joins the next one, so a file name with a comma still works.
    static func links(_ list: String, _ model: AppModel) throws -> [ModalRoute] {
        var pieces = list.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        var routes: [ModalRoute] = []
        while let first = pieces.first {
            var ref = first
            var taken = 1
            var route = try? item(ref.trimmingCharacters(in: .whitespaces), model)
            while route == nil, taken < pieces.count {
                ref += "," + pieces[taken]
                taken += 1
                route = try? item(ref.trimmingCharacters(in: .whitespaces), model)
            }
            let piece = first.trimmingCharacters(in: .whitespaces)
            if let route {
                if !routes.contains(route) { routes.append(route) }
                pieces.removeFirst(taken)
            } else if piece.isEmpty {
                pieces.removeFirst()
            } else {
                _ = try item(piece, model)
            }
        }
        return routes
    }

    static func item(_ ref: String, _ model: AppModel) throws -> ModalRoute {
        if ref.uppercased().hasPrefix("T-"), let other = TaskItem.key(ref) {
            guard model.task(other) != nil else { throw AgentError.notFound("no task \(ref). Run `hq ls tasks`") }
            return .task(other)
        }
        if let artifact = model.artifacts.first(where: { $0.id.absoluteString == ref }) ?? AppModel.artifactURL(ref).flatMap({ url in
            model.artifacts.first { $0.id == url }
        }) {
            return .artifact(artifact.id)
        }
        if let url = URL(string: ref), url.scheme == "https" || url.scheme == "http" {
            return GitHubLinks.isItem(ref) ? .github(ref) : SlackLink.isLink(ref) ? .slack(ref) : .web(ref)
        }
        if let session = model.session(ref) ?? (ref.count >= 6 ? model.session(prefix: ref) : nil) { return .session(session.id) }
        if let file = file(ref, model) { return .file(file.id) }
        throw AgentError.notFound("nothing called \(ref). Use a URL, T-12, a session id, a note's name or an artifact URL; a branch or a path isn't a link: name it in the description")
    }

    /// A session that adds a task, starts it or ships it through hq shows on it; edits alone don't link it.
    static func link(_ id: Int, _ args: Args, _ model: AppModel) {
        guard let session = args.string(sessionArg), model.session(session) != nil,
              let task = model.task(id), !task.sessions.contains(session) else { return }
        model.link(task: id, session: session)
    }
}
