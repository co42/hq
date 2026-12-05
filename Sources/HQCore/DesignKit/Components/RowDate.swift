import HQKit
import SwiftUI

/// A row's date in its column (T-939): "9m", "3h", "2d", right-aligned; the full date and what it is in its tooltip.
/// PR, file and artifact rows show it in the same place, so their cards line up.
struct RowDate: View {
    /// What the date is: "Review asked", "Updated", "Published".
    let what: String
    let date: Date
    let now: Date
    /// In a byline, not its column: a narrow PR row's (T-961).
    var inline = false

    var body: some View {
        Text(Elapsed.short(from: date, to: now))
            .kitType(.meta)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .frame(width: inline ? nil : Metric.rowDate, alignment: .trailing)
            .help(Self.help(what, date, now: now))
    }

    /// "Review asked Mon 30 Nov at 14:02", with the year when it isn't this one.
    static func help(_ what: String, _ date: Date, now: Date) -> String {
        "\(what) \(day(date, now: now)) at \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// "Mon 30 Nov", with the year when it isn't this one.
    static func day(_ date: Date, now: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
        return sameYear ? date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}
