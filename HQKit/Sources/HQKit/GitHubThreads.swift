import Foundation

/// GitHub's unread notifications for threads the user takes part in (T-893): one read there is read in HQ, and a mention
/// or a reply outside the inbox shows in its Replies group.
public enum GitHubThreads {
    public struct Thread: Sendable, Hashable, Codable {
        public var reason: String
        /// The PR's or issue's page.
        public var url: String
        public var title: String
        public var updatedAt: Date
        /// The API URL of the comment that made it unread.
        public var latestComment: String?
        /// That comment, once read: an issue's only news, which the PR query doesn't ask.
        public var latest: GitHubItem.Activity?

        public init(reason: String, url: String, title: String, updatedAt: Date, latestComment: String? = nil, latest: GitHubItem.Activity? = nil) {
            self.reason = reason
            self.url = url
            self.title = title
            self.updatedAt = updatedAt
            self.latestComment = latestComment
            self.latest = latest
        }

        /// A mention or a reply: worth a row in Replies when it's outside the inbox.
        public var asksTheUser: Bool { ["mention", "team_mention", "comment"].contains(reason) }
    }

    /// Every unread thread about a PR or an issue, whatever its reason.
    public static func parse(_ data: Data) -> [Thread] {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let reason = entry["reason"] as? String, entry["unread"] as? Bool != false,
                  let subject = entry["subject"] as? [String: Any], let api = subject["url"] as? String,
                  let url = page(api), let updated = GitHubQuery.date(entry["updated_at"]) else { return nil }
            return Thread(reason: reason, url: url, title: subject["title"] as? String ?? "", updatedAt: updated,
                          latestComment: subject["latest_comment_url"] as? String)
        }
    }

    /// Threads gone from GitHub's unread list since `before`, changed after `floor`: read on github.com.
    public static func read(before: [Thread], now: [Thread], floor: Date) -> [String] {
        let unread = Set(now.map(\.url))
        return before.filter { !unread.contains($0.url) && $0.updatedAt > floor }.map(\.url)
    }

    /// A comment's author, whether a bot wrote it, and its first line.
    public static func comment(_ data: Data) -> (author: String, bot: Bool, text: String?, url: String?)? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let user = json["user"] as? [String: Any], let login = user["login"] as? String else { return nil }
        let line = (json["body"] as? String)?.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) }
        return (login, user["type"] as? String == "Bot" || login.hasSuffix("[bot]"), line?.isEmpty == false ? line : nil, json["html_url"] as? String)
    }

    /// `https://api.github.com/repos/acme/registry/pulls/418` → `https://github.com/acme/registry/pull/418`.
    public static func page(_ api: String) -> String? {
        guard let range = api.range(of: "https://api.github.com/repos/") else { return nil }
        let parts = api[range.upperBound...].split(separator: "/")
        guard parts.count == 4, ["pulls", "issues"].contains(parts[2]) else { return nil }
        return "https://github.com/\(parts[0])/\(parts[1])/\(parts[2] == "pulls" ? "pull" : "issues")/\(parts[3])"
    }

    /// "registry #418" from its page.
    public static func reference(_ url: String) -> String? {
        let parts = url.split(separator: "/")
        guard parts.count >= 6, let number = Int(parts[5]) else { return nil }
        return "\(parts[3]) #\(number)"
    }
}
