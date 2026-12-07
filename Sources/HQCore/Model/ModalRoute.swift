import AppKit
import HQKit
import SwiftUI

/// What the modal shows. Opening an item from inside the modal pushes; from the page it starts fresh.
enum ModalRoute: Hashable {
    case task(Int)
    case session(String)
    case file(String)
    case artifact(URL)
    case github(String)
    /// Any other web page linked to a task (T-299): it opens in the browser.
    case web(String)
    /// A Slack message, thread or channel linked to a task or a reminder (T-312): it opens in Slack.
    case slack(String)
    /// New Task…: a small sheet of its own (T-332), a todo or a backlog task.
    case newTask(TaskStatus)
    /// New Reminder…: a small sheet of its own.
    case newReminder
    /// New File… and Import Artifact…: small sheets of their own.
    case newFile, importArtifact
    case start
    case closedSessions
    /// The Archive (T-471): its search and stories; an archived task, read only, opens over it.
    case archive
    case archivedTask(Int)
    /// The Roles modal (T-415): the roles' list beside the one picked.
    case roles
    /// A table or a diagram expanded to the whole sheet (T-490), over the note or task it's in.
    case block(ExpandedBlock)
}

extension ModalRoute {
    /// A web page, named by its address: cut in the middle.
    var isWeb: Bool { if case .web = self { true } else { false } }
    /// A PR or an issue.
    var isGitHub: Bool { if case .github = self { true } else { false } }
}

extension AppModel {
    /// The session that made an output.
    func maker(of route: ModalRoute) -> SessionItem? {
        switch route {
        case .file(let id): session(file(id)?.sessions.last)
        case .artifact(let url): session(artifactItem(url)?.session)
        case .github(let url): githubItem(url).flatMap { sessions(onPullRequest: $0).first }
        default: nil
        }
    }

    /// An item's title, for chips, rows and the modal.
    func title(of route: ModalRoute) -> String {
        switch route {
        case .task(let id): task(id)?.title ?? "T-\(id)"
        case .session(let id): session(id)?.name ?? "Session"
        case .file(let id): file(id)?.title ?? id
        case .artifact(let url): artifactItem(url)?.title ?? url.lastPathComponent
        case .github(let url): githubItem(url).map { "#\($0.number) \($0.title)" } ?? ItemLine.github(url)?.key ?? url
        case .web(let url): Self.webName(url)
        case .slack(let url): slackMessages[url]?.title ?? (SlackLink(url)?.ts == nil ? "Slack channel" : "Slack message")
        case .start: "Start a session"
        case .closedSessions: "Closed Sessions"
        case .roles: "Roles"
        case .newTask: "New Task"
        case .newReminder: "New Reminder"
        case .newFile: "New File"
        case .importArtifact: "Import an Artifact"
        case .archive: "Archive"
        case .archivedTask(let id): archiveShown?.index.entry(id)?.title ?? "T-\(id)"
        case .block(let block): block.title
        }
    }

    /// What names a link in a few characters, for the links line at rest: T-34, #418, a file's or an artifact's first letters.
    func shortTitle(of route: ModalRoute) -> String {
        switch route {
        case .task(let id): return task(id)?.key ?? "T-\(id)"
        case .github(let url):
            if let item = githubItem(url) { return "#\(item.number)" }
            return ItemLine.github(url)?.key.split(separator: "#").last.map { "#\($0)" } ?? url
        case .web(let url): return URL(string: url)?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url
        // Where it was said: #infra, or who wrote it in a direct message.
        case .slack(let url):
            let message = slackMessages[url]
            return message?.channel.map { "#\($0)" } ?? message?.author ?? "Slack"
        case .file, .artifact:
            let title = title(of: route)
            guard title.count > Self.shortTitleLength else { return title }
            return title.prefix(Self.shortTitleLength).trimmingCharacters(in: .whitespaces) + "…"
        default: return title(of: route)
        }
    }

    static let shortTitleLength = 12

    /// A web page by its address, without the scheme or a trailing slash: "slack.com/archives/C05/p17".
    static func webName(_ url: String) -> String {
        guard let address = URL(string: url), let host = address.host() else { return url }
        let path = address.path().hasSuffix("/") ? String(address.path().dropLast()) : address.path()
        return (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + path
    }
}
