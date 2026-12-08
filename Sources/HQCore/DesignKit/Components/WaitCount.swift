import SwiftUI

/// How many things wait on the user in a section, after its name on the section bar (DESIGN.md §3, T-963): white digits on
/// the needs-you orange, as the Reminders button's due badge. Shown only when something waits.
struct WaitCount: View {
    let count: Int

    var body: some View {
        Text(verbatim: "\(count)")
            .kitType(.count)
            .foregroundStyle(Ink.onTile)
            .contentTransition(.numericText())
            .padding(.horizontal, Space.xs)
            .frame(minWidth: Metric.waitCount, minHeight: Metric.waitCount)
            .background(Capsule().fill(Ink.attention.mark))
    }
}
