import Testing
import Foundation
@testable import ShiftScheduler

@Suite("DayReference and ScheduleRange")
struct DayReferenceTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 1
        return calendar
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    /// Tuesday, December 1, 2026, mid-afternoon.
    private static func now() throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15, minute: 30)))
    }

    private static func resolve(_ reference: DayReference) throws -> Date {
        try reference.resolve(today: now(), calendar: calendar)
    }

    // MARK: - Weekday

    @Test("Weekday parses full and short names, ignoring case and spaces")
    func weekdayNames() {
        #expect(Weekday(name: "Saturday") == .saturday)
        #expect(Weekday(name: " sat ") == .saturday)
        #expect(Weekday(name: "THU") == .thursday)
        #expect(Weekday(name: "someday") == nil)
        #expect(Weekday(name: "") == nil)
    }

    // MARK: - DayReference

    @Test("today, tomorrow and yesterday resolve to the start of the day")
    func relativeDays() throws {
        #expect(try Self.resolve(.today) == Self.day(2026, 12, 1))
        #expect(try Self.resolve(.tomorrow) == Self.day(2026, 12, 2))
        #expect(try Self.resolve(.yesterday) == Self.day(2026, 11, 30))
    }

    @Test("inDays counts forward and back across month and year ends")
    func inDays() throws {
        #expect(try Self.resolve(.inDays(30)) == Self.day(2026, 12, 31))
        #expect(try Self.resolve(.inDays(31)) == Self.day(2027, 1, 1))
        #expect(try Self.resolve(.inDays(-1)) == Self.day(2026, 11, 30))
        #expect(try Self.resolve(.inDays(0)) == Self.day(2026, 12, 1))
    }

    @Test("upcoming is today when it matches, otherwise the next one")
    func upcoming() throws {
        #expect(try Self.resolve(.upcoming(.tuesday)) == Self.day(2026, 12, 1))
        #expect(try Self.resolve(.upcoming(.saturday)) == Self.day(2026, 12, 5))
        #expect(try Self.resolve(.upcoming(.monday)) == Self.day(2026, 12, 7))
    }

    @Test("previous is the most recent one before today")
    func previous() throws {
        #expect(try Self.resolve(.previous(.tuesday)) == Self.day(2026, 11, 24))
        #expect(try Self.resolve(.previous(.monday)) == Self.day(2026, 11, 30))
        #expect(try Self.resolve(.previous(.saturday)) == Self.day(2026, 11, 28))
    }

    @Test("date resolves real dates, including leap days")
    func explicitDate() throws {
        #expect(try Self.resolve(.date(year: 2026, month: 12, day: 25)) == Self.day(2026, 12, 25))
        #expect(try Self.resolve(.date(year: 2028, month: 2, day: 29)) == Self.day(2028, 2, 29))
    }

    @Test("date throws for days that do not exist")
    func invalidDate() throws {
        #expect(throws: DayReferenceError.invalidDate(year: 2026, month: 2, day: 30)) {
            try Self.resolve(.date(year: 2026, month: 2, day: 30))
        }
        #expect(throws: DayReferenceError.invalidDate(year: 2026, month: 13, day: 1)) {
            try Self.resolve(.date(year: 2026, month: 13, day: 1))
        }
    }

    // MARK: - ScheduleRange

    @Test("A single day is a one-day range")
    func singleDay() throws {
        let range = try ScheduleRange.day(.upcoming(.saturday)).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(range == DayRange(first: try Self.day(2026, 12, 5), last: try Self.day(2026, 12, 5)))
        #expect(range.dayCount(calendar: Self.calendar) == 1)
    }

    @Test("between is inclusive and rejects an end before the start")
    func between() throws {
        let range = try ScheduleRange.between(.today, .inDays(6)).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(range.dayCount(calendar: Self.calendar) == 7)
        #expect(range.days(calendar: Self.calendar).last == (try Self.day(2026, 12, 7)))
        #expect(range.endExclusive(calendar: Self.calendar) == (try Self.day(2026, 12, 8)))

        #expect(throws: DayReferenceError.endBeforeStart) {
            try ScheduleRange.between(.tomorrow, .today).resolve(today: Self.now(), calendar: Self.calendar)
        }
    }

    @Test("week covers the calendar week holding the day")
    func week() throws {
        let range = try ScheduleRange.week(containing: .today).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(range == DayRange(first: try Self.day(2026, 11, 29), last: try Self.day(2026, 12, 5)))
    }

    @Test("monthOf covers the month holding a day, or a later one, across year ends")
    func monthOf() throws {
        let this = try ScheduleRange.monthOf(.today, offset: 0).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(this == DayRange(first: try Self.day(2026, 12, 1), last: try Self.day(2026, 12, 31)))

        let next = try ScheduleRange.monthOf(.today, offset: 1).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(next == DayRange(first: try Self.day(2027, 1, 1), last: try Self.day(2027, 1, 31)))

        // From January 31, the next month is February, not March.
        let fromJan31 = try ScheduleRange.monthOf(.date(year: 2027, month: 1, day: 31), offset: 1)
            .resolve(today: Self.now(), calendar: Self.calendar)
        #expect(fromJan31 == DayRange(first: try Self.day(2027, 2, 1), last: try Self.day(2027, 2, 28)))
    }

    @Test("month covers every day of the month, including February in leap years")
    func month() throws {
        let december = try ScheduleRange.month(year: 2026, month: 12).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(december == DayRange(first: try Self.day(2026, 12, 1), last: try Self.day(2026, 12, 31)))

        let february = try ScheduleRange.month(year: 2028, month: 2).resolve(today: Self.now(), calendar: Self.calendar)
        #expect(february.dayCount(calendar: Self.calendar) == 29)

        #expect(throws: DayReferenceError.invalidDate(year: 2026, month: 0, day: 1)) {
            try ScheduleRange.month(year: 2026, month: 0).resolve(today: Self.now(), calendar: Self.calendar)
        }
    }
}
