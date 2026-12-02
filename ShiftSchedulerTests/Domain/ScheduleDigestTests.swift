import Testing
import Foundation
@testable import ShiftScheduler

@Suite("ScheduleDigest")
@MainActor
struct ScheduleDigestTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
    private static let locale = Locale(identifier: "en_US_POSIX")

    private static let general = LocationBuilder(name: "General", address: "1 Main St").build()
    private static let day = ShiftTypeBuilder(
        symbol: "D",
        duration: .specified(.scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 19, minute: 0))),
        title: "Day",
        location: general
    ).build()
    private static let night = ShiftTypeBuilder(
        symbol: "N",
        duration: .specified(.scheduled(from: HourMinuteTime(hour: 19, minute: 0), to: HourMinuteTime(hour: 7, minute: 30))),
        title: "Night",
        location: general
    ).build()
    private static let training = ShiftTypeBuilder(
        symbol: "T",
        duration: .specified(.allDay),
        title: "Training",
        location: LocationBuilder(name: "", address: "").build()
    ).build()

    private static func date(_ month: Int, _ day: Int, hour: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    private static func shift(_ type: ShiftType?, _ month: Int, _ day: Int, hour: Int = 7, sick: Bool = false) throws -> ScheduledShift {
        ScheduledShift(eventIdentifier: "e\(month)-\(day)-\(hour)", shiftType: type, date: try date(month, day, hour: hour), isSickDay: sick)
    }

    /// Tue Dec 1 – Mon Dec 7, 2026.
    private static func week() throws -> DayRange {
        DayRange(first: try date(12, 1), last: try date(12, 7))
    }

    @Test("Each day gets its shifts, and days without one are off")
    func daysAndDaysOff() throws {
        let shifts = [
            try Self.shift(Self.day, 12, 1),
            try Self.shift(Self.night, 12, 4, hour: 19),
            try Self.shift(Self.night, 12, 5, hour: 19)
        ]
        let digest = ScheduleDigest.make(shifts: shifts, range: try Self.week(), calendar: Self.calendar)

        #expect(digest.days.count == 7)
        #expect(digest.days.map(\.isOff) == [false, true, true, false, false, true, true])
        #expect(digest.dayOffCount == 4)
        #expect(digest.shiftCount == 3)
    }

    @Test("Totals count by type, highest first, then by title")
    func totals() throws {
        let shifts = [
            try Self.shift(Self.day, 12, 1),
            try Self.shift(Self.night, 12, 2, hour: 19),
            try Self.shift(Self.night, 12, 3, hour: 19),
            try Self.shift(Self.training, 12, 6)
        ]
        let digest = ScheduleDigest.make(shifts: shifts, range: try Self.week(), calendar: Self.calendar)
        #expect(digest.totals == [
            .init(title: "Night", symbol: "N", count: 2),
            .init(title: "Day", symbol: "D", count: 1),
            .init(title: "Training", symbol: "T", count: 1)
        ])
    }

    @Test("Shifts outside the range are ignored")
    func outsideRange() throws {
        let shifts = [try Self.shift(Self.day, 11, 30), try Self.shift(Self.day, 12, 8)]
        let digest = ScheduleDigest.make(shifts: shifts, range: try Self.week(), calendar: Self.calendar)
        #expect(digest.shiftCount == 0)
        #expect(digest.totals.isEmpty)
    }

    @Test("A weekday filter keeps only those days, in days and totals")
    func weekdayFilter() throws {
        let shifts = [try Self.shift(Self.day, 12, 1), try Self.shift(Self.night, 12, 5, hour: 19)]
        let digest = ScheduleDigest.make(shifts: shifts, range: try Self.week(), weekdays: [.saturday, .sunday], calendar: Self.calendar)
        #expect(digest.days.map(\.date) == [try Self.date(12, 5), try Self.date(12, 6)])
        #expect(digest.totals == [.init(title: "Night", symbol: "N", count: 1)])
        #expect(digest.dayOffCount == 1)
    }

    @Test("Render lists each day, hours, location, sick flag and totals")
    func render() throws {
        let shifts = [
            try Self.shift(Self.day, 12, 1, sick: true),
            try Self.shift(Self.training, 12, 2),
            try Self.shift(Self.night, 12, 3, hour: 19),
            try Self.shift(nil, 12, 4)
        ]
        let range = DayRange(first: try Self.date(12, 1), last: try Self.date(12, 5))
        let text = ScheduleDigest.make(shifts: shifts, range: range, calendar: Self.calendar)
            .render(calendar: Self.calendar, locale: Self.locale)

        #expect(text == """
        Tue, Dec 1, 2026 to Sat, Dec 5, 2026 (5 days)
        Tue, Dec 1, 2026: Day (D) 07:00–19:00 at General [sick]
        Wed, Dec 2, 2026: Training (T) All day
        Thu, Dec 3, 2026: Night (N) 19:00–07:30 at General
        Fri, Dec 4, 2026: Unknown shift (?)
        Sat, Dec 5, 2026: off
        Totals: Day (D) 1, Night (N) 1, Training (T) 1, Unknown shift (?) 1; days off 1
        """)
    }

    @Test("Long ranges keep the totals but leave out the daily list")
    func renderLongRange() throws {
        let range = DayRange(first: try Self.date(12, 1), last: try Self.date(12, 31))
        let text = ScheduleDigest.make(shifts: [try Self.shift(Self.day, 12, 10)], range: range, calendar: Self.calendar)
            .render(calendar: Self.calendar, locale: Self.locale, maxDayLines: 14)

        #expect(text == """
        Tue, Dec 1, 2026 to Thu, Dec 31, 2026 (31 days)
        Daily list left out for ranges over 14 days.
        Totals: Day (D) 1; days off 30
        """)
    }
}
