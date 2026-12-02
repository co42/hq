import SwiftUI

/// The toolbar's Reminders (DESIGN.md §3, T-893), where the bell was: an alarm; how many are due as a quiet badge, orange
/// with a prominent one while one is due (every due reminder needs the user: T-921).
struct RemindersButton: View {
    let due: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Reminders", icon: .reminder, size: Metric.iconToolbar)
                .labelStyle(.iconOnly)
                .foregroundStyle(due > 0 ? AnyShapeStyle(Ink.needsYou) : AnyShapeStyle(.primary))
        }
        .badge(due)
        .badgeProminence(due > 0 ? .increased : .decreased)
        .accessibilityLabel(due > 0 ? "Reminders, \(due) due" : "Reminders")
    }
}
