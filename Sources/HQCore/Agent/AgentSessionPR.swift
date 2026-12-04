import Foundation
import HQKit

// A session linked to a PR from the shell (T-951): `session link`, `session unlink`, `session new --pr`.
extension AgentCommands {
    static func linkSessionCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        let url = try pullRequest(args.required("url"), option: "<url>")
        let session = try sessionForPR(args, model, "link")
        let short = session.id.prefix(8)
        var json = session.agentJSON(model)
        if session.links.contains(url) {
            json["note"] = "Nothing changed: “\(session.name)” (\(short)) is linked to \(url) already"
            return .session(json)
        }
        model.link(pullRequest: url, session: session.id)
        if model.githubItem(url) == nil { model.pollGitHubSoon() }
        json = model.session(session.id)?.agentJSON(model) ?? json
        json["note"] = "Linked “\(session.name)” (\(short)) to \(url): its face shows on the PR's row"
        return .session(json)
    }

    static func unlinkSessionCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        let url = try pullRequest(args.required("url"), option: "<url>")
        let session = try sessionForPR(args, model, "unlink")
        let short = session.id.prefix(8)
        guard session.links.contains(url) else {
            let branch = model.githubItem(url).map { GitHubLinks.matches($0, branch: session.branch, origin: session.origin) } == true
            throw AgentError.notFound("“\(session.name)” (\(short)) isn't linked to \(url)"
                                      + (branch ? ": HQ shows it on that PR from its branch, which no link holds" : ". `hq session show \(short)` lists its links"))
        }
        model.unlink(pullRequest: url, session: session.id)
        var json = model.session(session.id)?.agentJSON(model) ?? session.agentJSON(model)
        json["note"] = "Unlinked “\(session.name)” (\(short)) from \(url)"
        return .session(json)
    }

    /// A PR's address from what the user or a session gave; an issue, another site or a typo is refused, saying why.
    static func pullRequest(_ raw: String, option: String) throws -> String {
        if let url = GitHubLinks.pullRequestURL(raw) { return url }
        let why = GitHubLinks.urls(in: raw).first?.contains("/issues/") == true ? "that is an issue, not a pull request" : "not a GitHub pull request address"
        throw AgentError.invalid("\(option) \(raw): \(why). A PR is https://github.com/<owner>/<repo>/pull/<number>")
    }

    /// This session, or --session: one it started or one of theirs, as close and clear decide.
    private static func sessionForPR(_ args: Args, _ model: AppModel, _ verb: String) throws -> SessionItem {
        if args.string("session") != nil { return try sessionUnderCaller(args, model, verb, allowingSelf: true) }
        guard let caller = args.caller(model) else {
            throw AgentError.usage("hq session \(verb) acts on this session: run it from a Claude session, or give --session")
        }
        return caller
    }
}
