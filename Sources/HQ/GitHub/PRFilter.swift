import Foundation

/// The Backlog's filter bar.
/// What the Pull Requests' inbox lists (DESIGN.md §6, T-868): what's active, or all of it.
enum PRFilter: String, CaseIterable, Identifiable {
    case active, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .active: "Active"
        case .all: "All"
        }
    }
}
