import SwiftUI

/// The toolbar's Reminders (DESIGN.md §3, T-893), where the bell was: an alarm; how many are due as a quiet badge, orange
/// with a prominent one while an important one is due.
struct RemindersButton: View {
    let due: Int
    let urgent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Reminders", icon: .reminder, size: Metric.iconToolbar)
                .labelStyle(.iconOnly)
                .foregroundStyle(urgent ? AnyShapeStyle(Ink.needsYou) : AnyShapeStyle(.primary))
        }
        .badge(due)
        .badgeProminence(urgent ? .increased : .decreased)
        .accessibilityLabel(due > 0 ? "Reminders, \(due) due" : "Reminders")
    }
}
