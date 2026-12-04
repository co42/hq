import Foundation
import Testing
@testable import HQKit

/// Friday 6 November 2026, 18:15 in Paris.
private let friday = paris.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 18, minute: 15))!
private let noon = paris.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 12, minute: 15))!
private let late = paris.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 23, minute: 20))!
/// The day before Paris leaves summer time, 25 October 2026.
private let clockChange = paris.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 12))!

private func when(_ date: Date?) -> String {
    guard let date else { return "nil" }
    let c = paris.dateComponents([.month, .day, .hour, .minute], from: date)
    return String(format: "%02d-%02d %02d:%02d", c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
}

@Test(arguments: [
    ("19:30", "11-06 19:30"),
    ("at 19:30", "11-06 19:30"),
    ("9:00", "11-07 09:00"),
    ("6pm", "11-07 18:00"),
    ("3 pm", "11-07 15:00"),
    ("21h", "11-06 21:00"),
    ("18h30", "11-06 18:30"),
    ("noon", "11-07 12:00"),
    ("today", "11-06 19:00"),
    ("today at 19:00", "11-06 19:00"),
    ("tonight", "11-06 20:00"),
    ("tonight at 22:00", "11-06 22:00"),
    ("tomorrow", "11-07 09:00"),
    ("tomorrow at 15:00", "11-07 15:00"),
    ("tomorrow at 3pm", "11-07 15:00"),
    ("tomorrow 14:00", "11-07 14:00"),
    ("tomorrow 9am", "11-07 09:00"),
    ("tomorrow, 9:30", "11-07 09:30"),
    ("15:00 tomorrow", "11-07 15:00"),
    ("tomorrow morning", "11-07 09:00"),
    ("tomorrow noon", "11-07 12:00"),
    ("tomorrow evening", "11-07 18:00"),
    ("monday", "11-09 09:00"),
    ("monday at 14:00", "11-09 14:00"),
    ("on monday at 2 pm", "11-09 14:00"),
    ("monday afternoon", "11-09 14:00"),
    ("friday at 3pm", "11-13 15:00"),
    ("fri 10:00", "11-13 10:00"),
    ("next week", "11-09 09:00"),
    ("next week at 10", "11-09 10:00"),
    ("2026-11-10", "11-10 09:00"),
    ("2026-11-09 9am", "11-09 09:00"),
    ("2026-11-09 at 15:00", "11-09 15:00"),
    ("2026-11-09T09:30", "11-09 09:30"),
    ("2026-11-09T09:30:00", "11-09 09:30"),
    ("2026-11-07T17:00:00Z", "11-07 18:00"),
    ("in 30 minutes", "11-06 18:45"),
    ("in half an hour", "11-06 18:45"),
    ("in an hour", "11-06 19:15"),
    ("in 1h30", "11-06 19:45"),
    ("in 1h 30m", "11-06 19:45"),
    ("in 1 hour and 30 minutes", "11-06 19:45"),
    ("in 90 min", "11-06 19:45"),
    ("in 1.5h", "11-06 19:45"),
    ("in 2h.", "11-06 20:15"),
    ("in 1d", "11-07 18:15"),
    ("in 2 weeks", "11-20 18:15"),
])
func remindReads(_ text: String, _ expected: String) {
    #expect(when(ReminderTime.parse(text, now: friday, calendar: paris)) == expected)
}

@Test(arguments: [
    // Past 18:00 a bare part of the day is the next one; "this" stays today.
    ("this evening", noon, "11-06 18:00"),
    ("evening", noon, "11-06 18:00"),
    ("this evening", friday, "11-06 18:00"),
    ("evening", friday, "11-07 18:00"),
    // Days are calendar days across a clock change.
    ("in 1d", clockChange, "10-25 12:00"),
    ("in 1w", clockChange, "10-31 12:00"),
    // Today, late: the next hour.
    ("today", late, "11-07 00:00"),
] as [(String, Date, String)])
func remindReadsAt(_ text: String, _ now: Date, _ expected: String) {
    #expect(when(ReminderTime.parse(text, now: now, calendar: paris)) == expected)
}

@Test(arguments: [
    ("tomorrow at 15:00 maybe", "maybe"),
    ("tomorrow blah", "blah"),
    ("someday", "someday"),
    ("in 2 parsecs", "parsecs"),
    ("in two hours", "two"),
    ("in 2", "2"),
    ("foo friday", "foo"),
    ("tomorrow monday", "monday"),
    ("25:00", "25:00"),
    ("", ""),
    ("at", "at"),
    ("this", "this"),
])
func remindRefuses(_ text: String, _ word: String) {
    #expect(ReminderTime.read(text, now: friday, calendar: paris) == .unread(word))
}

@Test func laterPresetsAndTheirNames() {
    #expect(when(ReminderTime.date(.hour, now: friday, calendar: paris)) == "11-06 19:15")
    #expect(when(ReminderTime.date(.tomorrow, now: friday, calendar: paris)) == "11-07 09:00")
    #expect(when(ReminderTime.date(.nextWeek, now: friday, calendar: paris)) == "11-09 09:00")
    #expect(when(ReminderTime.date(.evening, now: friday.addingTimeInterval(-6 * 3600), calendar: paris)) == "11-06 18:00")
    #expect(ReminderTime.Preset.available(now: friday, calendar: paris) == [.hour, .tomorrow, .nextWeek])
    #expect(ReminderTime.Preset.available(now: friday.addingTimeInterval(-6 * 3600), calendar: paris) == [.hour, .evening, .tomorrow, .nextWeek])
    #expect(ReminderTime.describe(ReminderTime.date(.hour, now: friday, calendar: paris), now: friday, calendar: paris) == "19:15")
    #expect(ReminderTime.describe(ReminderTime.date(.tomorrow, now: friday, calendar: paris), now: friday, calendar: paris) == "Tomorrow 9:00")
}

/// Friday 18:15 in Paris is already Saturday in Tokyo and still Friday morning in Los Angeles: each calendar names its own
/// days and months, whatever the machine's (T-1090).
@Test(arguments: [
    ("Asia/Tokyo", "Monday 2:15", "Mon 2:15", "16 Nov 2:15"),
    ("America/Los_Angeles", "Sunday 9:15", "Sun 9:15", "15 Nov 9:15"),
])
func reminderLabelsInTheCalendarGiven(_ zone: String, _ described: String, _ brief: String, _ later: String) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.locale = Locale(identifier: "en_GB")
    let inTwoDays = calendar.date(byAdding: .day, value: 2, to: friday)!
    #expect(ReminderTime.describe(inTwoDays, now: friday, calendar: calendar) == described)
    #expect(ReminderTime.brief(inTwoDays, now: friday, calendar: calendar) == brief)
    #expect(ReminderTime.describe(calendar.date(byAdding: .day, value: 9, to: friday)!, now: friday, calendar: calendar) == later)
}

@Test func remindWordierEnglishOnTheRealClock() {
    // macOS reads wordier English on the real clock: the expected morning comes from the clock on either side of the parse.
    let calendar = Calendar.current
    let before = Date.now
    let after = ReminderTime.parse("the day after tomorrow", now: before, calendar: calendar)
    let mornings = [before, Date.now].compactMap { now in
        calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now))
            .flatMap { calendar.date(bySettingHour: ReminderTime.morning, minute: 0, second: 0, of: $0) }
    }
    #expect(after.map(mornings.contains) == true)
    let next = ReminderTime.parse("next friday at 3pm")
    #expect(next.map { calendar.dateComponents([.weekday, .hour], from: $0) } == DateComponents(hour: 15, weekday: 6))
    // Only when all of it is read.
    #expect(ReminderTime.parse("the day after tomorrow, or so") == nil)
}

@Test func remindWordierEnglishFromTheClockItIsGiven() {
    // macOS has only the real clock: on another day the words are read right, or not at all.
    #expect(["11-08 09:00", "nil"].contains(when(ReminderTime.parse("the day after tomorrow", now: friday, calendar: paris))))
    #expect(["11-13 15:00", "nil"].contains(when(ReminderTime.parse("next friday at 3pm", now: friday, calendar: paris))))
}
