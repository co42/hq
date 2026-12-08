import SwiftUI

/// A session's role: a label chip, the masks in the role's color (DESIGN.md §7). Its line in the tooltip.
struct RoleChip: View {
    let role: RoleItem
    /// A narrow team row (T-1228): its first letter alone, the whole name still in the tooltip.
    var initial = false

    var body: some View {
        LabelChip(text: initial ? String(role.name.prefix(1)) : role.name, color: role.color, icon: .role)
            .help(role.line.isEmpty ? "Role: \(role.name)" : "Role: \(role.name). \(role.line)")
    }
}
