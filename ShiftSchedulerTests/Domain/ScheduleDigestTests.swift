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

    private static let vacation = ShiftTypeBuilder(symbol: "V", duration: .specified(.allDay), title: "Vacation", location: general).build()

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
            .init(title: "Day", symbol: "D", count: 1)
        ])
        #expect(digest.timeOffTotals == [.init(title: "Training", symbol: "T", count: 1)])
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

    @Test("Render describes each shift type once, then lists working days by symbol, days off and totals")
    func render() throws {
        let shifts = [
            try Self.shift(Self.day, 12, 1, sick: true),
            try Self.shift(Self.training, 12, 2),
            try Self.shift(Self.night, 12, 3, hour: 19),
            try Self.shift(nil, 12, 4),
            try Self.shift(Self.day, 12, 6),
            try Self.shift(Self.night, 12, 6, hour: 19)
        ]
        let range = DayRange(first: try Self.date(12, 1), last: try Self.date(12, 6))
        let text = ScheduleDigest.make(shifts: shifts, range: range, calendar: Self.calendar)
            .render(calendar: Self.calendar, locale: Self.locale)

        #expect(text == """
        Tue, Dec 1, 2026 to Sun, Dec 6, 2026 (6 days)
        Shift types: D = Day 07:00–19:00 at General; T = Training All day; N = Night 19:00–07:30 at General; ? = Unknown shift
        Working (4 days): Tue, Dec 1 D [sick]; Thu, Dec 3 N; Fri, Dec 4 ?; Sun, Dec 6 D + N
        Time off, not working (1 day): Wed, Dec 2 T
        Off (1 day): Sat, Dec 5
        Totals: 5 shifts: Day (D) 2, Night (N) 2, Unknown shift (?) 1; time off 1: Training (T) 1; days off 1
        """)
    }

    @Test("All-day types are time off: not counted as shifts, working days or unscheduled days")
    func timeOff() throws {
        let shifts = [
            try Self.shift(Self.day, 12, 1),
            try Self.shift(Self.vacation, 12, 2),
            try Self.shift(Self.vacation, 12, 3)
        ]
        let digest = ScheduleDigest.make(shifts: shifts, range: try Self.week(), calendar: Self.calendar)

        #expect(digest.days.prefix(4).map(\.kind) == [.working, .timeOff, .timeOff, .off])
        #expect(digest.shiftCount == 1)
        #expect(digest.workingDayCount == 1)
        #expect(digest.timeOffDayCount == 2)
        #expect(digest.dayOffCount == 4)
        #expect(digest.totals == [.init(title: "Day", symbol: "D", count: 1)])
        #expect(digest.timeOffTotals == [.init(title: "Vacation", symbol: "V", count: 2)])
    }

    @Test("A day with both time off and a shift is a working day")
    func shiftDuringTimeOff() throws {
        let shifts = [try Self.shift(Self.vacation, 12, 1), try Self.shift(Self.night, 12, 1, hour: 19)]
        let digest = ScheduleDigest.make(shifts: shifts, range: try Self.week(), calendar: Self.calendar)
        #expect(digest.days.first?.kind == .working)
        #expect(digest.shiftCount == 1)
        #expect(digest.timeOffDayCount == 0)
    }

    @Test("Render spells out shifts whose symbol stands for more than one kind of shift")
    func renderSharedSymbol() throws {
        let lateDay = ShiftTypeBuilder(
            symbol: "D",
            duration: .specified(.scheduled(from: HourMinuteTime(hour: 9, minute: 0), to: HourMinuteTime(hour: 21, minute: 0))),
            title: "Day",
            location: Self.general
        ).build()
        let shifts = [
            try Self.shift(Self.day, 12, 1),
            try Self.shift(lateDay, 12, 2),
            try Self.shift(Self.night, 12, 3, hour: 19)
        ]
        let range = DayRange(first: try Self.date(12, 1), last: try Self.date(12, 3))
        let text = ScheduleDigest.make(shifts: shifts, range: range, calendar: Self.calendar)
            .render(calendar: Self.calendar, locale: Self.locale)

        #expect(text == """
        Tue, Dec 1, 2026 to Thu, Dec 3, 2026 (3 days)
        Shift types: N = Night 19:00–07:30 at General
        Working (3 days): Tue, Dec 1 Day (D) 07:00–19:00 at General; Wed, Dec 2 Day (D) 09:00–21:00 at General; Thu, Dec 3 N
        Off (0 days): none
        Totals: 3 shifts: Day (D) 2, Night (N) 1; days off 0
        """)
    }

    @Test("Render leaves out the shift types line when every day is off")
    func renderAllOff() throws {
        let range = DayRange(first: try Self.date(12, 1), last: try Self.date(12, 2))
        let text = ScheduleDigest.make(shifts: [], range: range, calendar: Self.calendar)
            .render(calendar: Self.calendar, locale: Self.locale)

        #expect(text == """
        Tue, Dec 1, 2026 to Wed, Dec 2, 2026 (2 days)
        Working (0 days): none
        Off (2 days): Tue, Dec 1; Wed, Dec 2
        Totals: no shifts; days off 2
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
        Totals: 1 shift: Day (D) 1; days off 30
        """)
    }
}
