import Foundation

/// Which projects the page shows (DESIGN.md §3, T-863): every one, all but a few, or only a few. Projects go by key (the
/// app's `projectKey`); Default, what matches no project, by `ProjectFilter.defaultKey`.
public enum ProjectFilter: Codable, Equatable, Sendable {
    case all
    /// New projects show.
    case hiding(Set<String>)
    /// New projects stay hidden.
    case only(Set<String>)

    /// Default's key: no project's name gives an empty key.
    public static let defaultKey = ""

    public func shows(_ key: String) -> Bool {
        switch self {
        case .all: true
        case .hiding(let keys): !keys.contains(key)
        case .only(let keys): keys.contains(key)
        }
    }

    public var isFiltering: Bool { self != .all }

    /// A click on a project in the menu: shown, it hides; hidden, it shows. In Only, it joins or leaves the set.
    public func toggled(_ key: String, among keys: [String]) -> ProjectFilter {
        switch self {
        case .all:
            return ProjectFilter.hiding([key]).normalized(among: keys)
        case .hiding(var hidden):
            if hidden.remove(key) == nil { hidden.insert(key) }
            return ProjectFilter.hiding(hidden).normalized(among: keys)
        case .only(var shown):
            if shown.remove(key) == nil { shown.insert(key) }
            return ProjectFilter.only(shown).normalized(among: keys)
        }
    }

    /// Hiding nothing, or only every project, is All; keys of projects gone leave the set.
    public func normalized(among keys: [String]) -> ProjectFilter {
        let known = Set(keys)
        switch self {
        case .all: return .all
        case .hiding(let hidden):
            let kept = hidden.intersection(known)
            return kept.isEmpty ? .all : .hiding(kept)
        case .only(let shown):
            let kept = shown.intersection(known)
            return known.isSubset(of: kept) ? .all : .only(kept)
        }
    }

    /// The same filter with a project's key changed (a rename): it keeps its place.
    public func renamed(_ old: String, to new: String) -> ProjectFilter {
        switch self {
        case .all: .all
        case .hiding(let keys): .hiding(keys.contains(old) ? keys.subtracting([old]).union([new]) : keys)
        case .only(let keys): .only(keys.contains(old) ? keys.subtracting([old]).union([new]) : keys)
        }
    }

    public func shownCount(among keys: [String]) -> Int { keys.count { shows($0) } }
}

/// Where a project lives, for matching a session's folder or a PR's repository to it.
public struct ProjectPlace: Equatable, Sendable {
    public var key: String
    /// Absolute folders, without a trailing slash.
    public var folders: [String]
    /// `owner/name`.
    public var repos: [String]

    public init(key: String, folders: [String], repos: [String]) {
        self.key = key
        self.folders = folders
        self.repos = repos
    }

    /// The project whose folder holds `path`, the longest folder first; a tie goes to the first project given.
    public static func project(holding path: String, in places: [ProjectPlace]) -> String? {
        var best: (key: String, length: Int)?
        for place in places {
            for folder in place.folders where !folder.isEmpty && (path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")) {
                if folder.count > best?.length ?? -1 { best = (place.key, folder.count) }
            }
        }
        return best?.key
    }

    /// The project with the repository `owner/name`, case ignored.
    public static func project(ofRepo repo: String, in places: [ProjectPlace]) -> String? {
        guard !repo.isEmpty else { return nil }
        return places.first { $0.repos.contains { $0.caseInsensitiveCompare(repo) == .orderedSame } }?.key
    }
}
