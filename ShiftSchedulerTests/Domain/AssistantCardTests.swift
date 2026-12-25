import Testing
import Foundation
@testable import ShiftScheduler

/// Today is Thursday, December 24, 2026 (UTC); weeks start on Sunday.
@Suite("AssistantCard")
@MainActor
struct AssistantCardTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 1
        return calendar
    }
    private static let locale = Locale(identifier: "en_US_POSIX")
    private static let work = LocationBuilder(name: "Work", address: "1 Main St").build()

    private static func type(_ symbol: String, _ title: String, _ from: Int, _ to: Int) -> ShiftType {
        ShiftTypeBuilder(
            symbol: symbol,
            duration: .specified(.scheduled(from: HourMinuteTime(hour: from, minute: 0), to: HourMinuteTime(hour: to, minute: 0))),
            title: title,
            location: work
        ).build()
    }
    private static let day = type("D", "Day Shift", 7, 15)
    private static let evening = type("E", "Evening Shift", 15, 23)
    private static let vacation = ShiftTypeBuilder(symbol: "V", duration: .specified(.allDay), title: "Vacation", location: work).build()

    private static func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    private static func january(_ type: ShiftType, _ days: [Int]) throws -> [ScheduledShift] {
        try days.map { ScheduledShift(eventIdentifier: "\(type.symbol)\($0)", shiftType: type, date: try date(2027, 1, $0)) }
    }

    /// The reported month: 9 days worked, 10 of vacation, 12 off.
    private static func reportedMonth() throws -> [ScheduledShift] {
        try january(day, [1, 2, 3, 4, 5, 30, 31]) + january(evening, [7, 8]) + january(vacation, Array(11...15) + Array(18...22))
    }

    private static func card(
        _ shifts: [ScheduledShift], from first: Date, to last: Date, weekdays: Set<Weekday> = [],
        subject: ScheduleCard.Subject = .shifts
    ) throws -> ScheduleCard {
        let digest = ScheduleDigest.make(shifts: shifts, range: DayRange(first: first, last: last), weekdays: weekdays, calendar: calendar)
        return ScheduleCard(digest, subject: subject, today: try date(2026, 12, 24), calendar: calendar, locale: locale)
    }

    @Test("A month is a calendar that keeps vacation apart from work")
    func month() throws {
        let card = try Self.card(try Self.reportedMonth(), from: try Self.date(2027, 1, 1), to: try Self.date(2027, 1, 31))
        #expect(card.title == "January 2027")
        #expect(card.shiftCount == 9)
        #expect(card.timeOffDayCount == 10)
        #expect(card.dayOffCount == 12)
        #expect(card.types == [
            .init(symbol: "D", title: "Day Shift", detail: "07:00–15:00 · Work", count: 7, isTimeOff: false),
            .init(symbol: "E", title: "Evening Shift", detail: "15:00–23:00 · Work", count: 2, isTimeOff: false),
            .init(symbol: "V", title: "Vacation", detail: nil, count: 10, isTimeOff: true)
        ])

        guard case .calendar(let symbols, let weeks) = card.layout else { Issue.record("Expected a calendar"); return }
        #expect(symbols == ["S", "M", "T", "W", "T", "F", "S"])
        // January 1, 2027 is a Friday, and the 31st a Sunday.
        #expect(weeks.count == 6)
        #expect(weeks.allSatisfy { $0.count == 7 })
        #expect(weeks.first?.map { $0?.number } == [nil, nil, nil, nil, nil, "1", "2"])
        #expect(weeks.last?.map { $0?.number } == ["31", nil, nil, nil, nil, nil, nil])
        #expect(weeks[2].map { $0?.kind } == [.off, .timeOff, .timeOff, .timeOff, .timeOff, .timeOff, .off])
    }

    @Test("The calendar starts on the user's first weekday")
    func mondayFirst() throws {
        var calendar = Self.calendar
        calendar.firstWeekday = 2
        let range = DayRange(first: try Self.date(2027, 1, 1), last: try Self.date(2027, 1, 31))
        let digest = ScheduleDigest.make(shifts: [], range: range, calendar: calendar)
        let card = ScheduleCard(digest, today: range.first, calendar: calendar, locale: Self.locale)
        guard case .calendar(let symbols, let weeks) = card.layout else { Issue.record("Expected a calendar"); return }
        #expect(symbols == ["M", "T", "W", "T", "F", "S", "S"])
        #expect(weeks.first?.map { $0?.number } == [nil, nil, nil, nil, "1", "2", "3"])
    }

    @Test("A month keeps every day where the clocks change at midnight", arguments: [1, 5])
    func midnightClockChange(firstDay: Int) throws {
        // In Chile, September 5, 2027 starts at 01:00.
        var calendar = Self.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        func september(_ day: Int) throws -> Date {
            calendar.startOfDay(for: try #require(calendar.date(from: DateComponents(year: 2027, month: 9, day: day, hour: 12))))
        }
        let range = DayRange(first: try september(firstDay), last: try september(30))
        #expect(range.dayCount(calendar: calendar) == 31 - firstDay)
        #expect(range.days(calendar: calendar) == (try (firstDay...30).map(september)))
        #expect(try DayRange(first: september(1), last: september(5)).endExclusive(calendar: calendar) == september(6))

        let digest = ScheduleDigest.make(shifts: [], range: range, calendar: calendar)
        let card = ScheduleCard(digest, today: range.first, calendar: calendar, locale: Self.locale)
        #expect(!card.title.contains("days"))
        guard case .calendar = card.layout else { Issue.record("Expected a calendar, got \(card.layout)"); return }
    }

    @Test("A week is a list of every day, days off included")
    func week() throws {
        let card = try Self.card(try Self.reportedMonth(), from: try Self.date(2027, 1, 3), to: try Self.date(2027, 1, 9))
        guard case .list(let days) = card.layout else { Issue.record("Expected a list"); return }
        #expect(card.title == "Jan 3 – Jan 9, 2027")
        #expect(days.map(\.kind) == [.working, .working, .working, .off, .working, .working, .off])
        #expect(days[4].weekday == "Thu")
        #expect(days[4].accessibilityLabel == "Thu, Jan 7, 2027: Evening Shift, 15:00–23:00, Work")
        #expect(days[3].accessibilityLabel == "Wed, Jan 6, 2027: Off")
    }

    @Test("A range title names the year unless it is all this year")
    func titleYears() throws {
        func title(_ first: Date, _ last: Date) throws -> String { try Self.card([], from: first, to: last).title }
        #expect(try title(Self.date(2026, 12, 6), Self.date(2026, 12, 12)) == "Dec 6 – Dec 12")
        #expect(try title(Self.date(2026, 12, 24), Self.date(2027, 12, 23)) == "Dec 24, 2026 – Dec 23, 2027")
        #expect(try title(Self.date(2025, 11, 3), Self.date(2025, 11, 9)) == "Nov 3 – Nov 9, 2025")
    }

    @Test("A weekday filter over a long range lists only the scheduled days")
    func filtered() throws {
        let card = try Self.card(try Self.reportedMonth(), from: try Self.date(2027, 1, 1), to: try Self.date(2027, 1, 31),
                                 weekdays: [.saturday, .sunday])
        guard case .list(let days) = card.layout else { Issue.record("Expected a list"); return }
        #expect(days.map(\.number) == ["2", "3", "30", "31"])
    }

    @Test("Too many filtered days for a list are given as dates by month")
    func filteredLongRange() throws {
        let first = try Self.date(2027, 1, 1), last = try Self.date(2027, 5, 31)
        let saturdays = DayRange(first: first, last: last).days(calendar: Self.calendar)
            .filter { Weekday.of($0, calendar: Self.calendar) == .saturday }
        let shifts = saturdays.dropLast().enumerated().map { ScheduledShift(eventIdentifier: "s\($0)", shiftType: Self.day, date: $1) }
        let card = try Self.card(shifts, from: first, to: last, weekdays: [.saturday])
        guard case .months(let months) = card.layout else { Issue.record("Expected months, got \(card.layout)"); return }
        #expect(months.count == 5)
        #expect(months.first == .init(title: "January 2027", days: "2, 9, 16, 23, 30", timeOff: nil))
        #expect(months.last == .init(title: "May 2027", days: "1, 8, 15, 22", timeOff: nil))
    }

    @Test("Dates by month keep time off apart from the days worked or off", arguments: [ScheduleCard.Subject.shifts, .daysOff])
    func monthsWithTimeOff(subject: ScheduleCard.Subject) throws {
        // Every Saturday through May: vacation on January 9 and all of February,
        // and otherwise worked, or off when days off were asked for.
        let first = try Self.date(2027, 1, 1), last = try Self.date(2027, 5, 31)
        let shifts = DayRange(first: first, last: last).days(calendar: Self.calendar).compactMap { date -> ScheduledShift? in
            let parts = Self.calendar.dateComponents([.month, .day], from: date)
            let isVacation = parts.month == 2 || (parts.month == 1 && parts.day == 9)
            guard isVacation || subject == .shifts else { return nil }
            return ScheduledShift(eventIdentifier: "\(date)", shiftType: isVacation ? Self.vacation : Self.day, date: date)
        }
        let card = try Self.card(shifts, from: first, to: last, weekdays: [.saturday], subject: subject)
        guard case .months(let months) = card.layout else { Issue.record("Expected months, got \(card.layout)"); return }
        #expect(months.first == .init(title: "January 2027", days: "2, 16, 23, 30", timeOff: "9"))
        #expect(months.dropFirst().first == .init(title: "February 2027", days: nil, timeOff: "6, 13, 20, 27"))
        #expect(months.last == .init(title: "May 2027", days: "1, 8, 15, 22, 29", timeOff: nil))
    }

    @Test("A title names the weekdays asked for, unless they are the whole range")
    func filteredTitles() throws {
        func title(_ first: Date, _ last: Date, _ weekdays: Set<Weekday>) throws -> String {
            try Self.card([], from: first, to: last, weekdays: weekdays).title
        }
        let start = try Self.date(2026, 12, 1), end = try Self.date(2026, 12, 31)
        #expect(try title(start, end, [.saturday]) == "Saturdays, December 2026")
        #expect(try title(start, end, [.saturday, .sunday]) == "Weekends, December 2026")
        #expect(try title(start, end, [.friday, .monday, .wednesday]) == "Mondays, Wednesdays and Fridays, December 2026")
        #expect(try title(start, end, [.monday, .tuesday, .wednesday, .thursday, .friday]) == "Weekdays, December 2026")
        #expect(try title(start, end, Set(Weekday.allCases)) == "December 2026")
        // One matching day is named itself; a weekend is already only its two days.
        #expect(try title(Self.date(2026, 12, 6), Self.date(2026, 12, 12), [.saturday]) == "Sat, Dec 12, 2026")
        #expect(try title(Self.date(2026, 12, 5), Self.date(2026, 12, 6), [.saturday, .sunday]) == "Dec 5 – Dec 6")
        // No Saturday in the range at all.
        #expect(try title(Self.date(2026, 12, 7), Self.date(2026, 12, 9), [.saturday]) == "Dec 7 – Dec 9")
    }

    @Test("Ranges too long to draw keep only the totals")
    func longRange() throws {
        let card = try Self.card(try Self.reportedMonth(), from: try Self.date(2027, 1, 1), to: try Self.date(2027, 6, 30))
        #expect(card.layout == .totals)
        #expect(card.types.count == 3)
    }

    @Test("A type with different hours on different days says its times vary")
    func varyingTimes() throws {
        let start = HourMinuteTime(hour: 9, minute: 0)
        let long = Self.day.withTimes(from: start, to: HourMinuteTime(hour: 17, minute: 0))
        let card = try Self.card(try Self.january(Self.day, [4]) + Self.january(long, [5]),
                                 from: try Self.date(2027, 1, 1), to: try Self.date(2027, 1, 31))
        #expect(card.types.map(\.detail) == ["Times vary"])
    }

    @Test("The next shift card shows the shift, its day and how far off it is")
    func nextShift() throws {
        let now = try Self.date(2026, 12, 24)
        let upcoming = UpcomingShifts.make(shifts: try Self.reportedMonth(), now: now, calendar: Self.calendar)
        let card = try #require(UpcomingCard.nextShift(upcoming, now: now, calendar: Self.calendar, locale: Self.locale))
        #expect(card.title == "Day Shift")
        #expect(card.detail == "07:00–15:00 · Work")
        #expect(card.countdown == "In 8 days")
        #expect([card.day.weekday, card.day.month, card.day.number] == ["Fri", "Jan", "1"])
    }

    @Test("The next day off card names the time off")
    func nextDayOff() throws {
        let now = try Self.date(2027, 1, 8)
        let shifts = try Self.january(Self.evening, [8, 9, 10]) + Self.january(Self.vacation, [11])
        let upcoming = UpcomingShifts.make(shifts: shifts, now: now, calendar: Self.calendar)
        let card = try #require(UpcomingCard.nextDayOff(upcoming, now: now, calendar: Self.calendar, locale: Self.locale))
        #expect(card.title == "Vacation")
        #expect(card.countdown == "In 3 days")
    }
}
