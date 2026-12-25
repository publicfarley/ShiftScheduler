import Foundation

/// A day named the way people talk about it ("today", "Saturday", "in 3 days",
/// "December 5"), resolved to a concrete date by pure code rather than by a
/// language model or the user doing date arithmetic.
nonisolated enum DayReference: Equatable, Hashable, Sendable {
    case today
    case tomorrow
    case yesterday
    /// Today when today is that weekday, otherwise the next one (0–6 days ahead).
    case upcoming(Weekday)
    /// The most recent one before today (1–7 days back).
    case previous(Weekday)
    /// Days from today; negative values count back.
    case inDays(Int)
    case date(year: Int, month: Int, day: Int)

    /// The start of the referenced day.
    func resolve(today now: Date, calendar: Calendar) throws(DayReferenceError) -> Date {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .today:
            return today
        case .tomorrow:
            return try Self.add(days: 1, to: today, calendar: calendar)
        case .yesterday:
            return try Self.add(days: -1, to: today, calendar: calendar)
        case .inDays(let offset):
            return try Self.add(days: offset, to: today, calendar: calendar)
        case .upcoming(let weekday):
            let current = Weekday.of(today, calendar: calendar).rawValue
            let ahead = (weekday.rawValue - current + 7) % 7
            return try Self.add(days: ahead, to: today, calendar: calendar)
        case .previous(let weekday):
            let current = Weekday.of(today, calendar: calendar).rawValue
            let back = (current - weekday.rawValue + 7) % 7
            return try Self.add(days: -(back == 0 ? 7 : back), to: today, calendar: calendar)
        case .date(let year, let month, let day):
            let components = DateComponents(year: year, month: month, day: day)
            guard components.isValidDate(in: calendar),
                  let date = calendar.date(from: components) else {
                throw .invalidDate(year: year, month: month, day: day)
            }
            return calendar.startOfDay(for: date)
        }
    }

    private static func add(days: Int, to date: Date, calendar: Calendar) throws(DayReferenceError) -> Date {
        guard let result = calendar.date(byAdding: .day, value: days, to: date) else {
            throw .outOfRange
        }
        return result
    }
}

nonisolated enum DayReferenceError: Error, Equatable, Sendable {
    case invalidDate(year: Int, month: Int, day: Int)
    case endBeforeStart
    case outOfRange

    var message: String {
        switch self {
        case .invalidDate(let year, let month, let day):
            "\(year)-\(month)-\(day) is not a real date"
        case .endBeforeStart:
            "The end of the range is before its start"
        case .outOfRange:
            "That date is out of range"
        }
    }
}

/// An inclusive run of whole days, from the start of `first` to the end of `last`.
nonisolated struct DayRange: Equatable, Sendable {
    /// Start of the first day.
    let first: Date
    /// Start of the last day (inclusive).
    let last: Date

    /// The start of every day in the range, in order.
    func days(calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var day = first
        while day <= last {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            // Where clocks change at midnight, a day can start at 01:00. Without
            // this, every later day would too, and the last would be missed.
            day = calendar.startOfDay(for: next)
        }
        return result
    }

    /// Number of days in the range. Counted from noon to noon, since days don't
    /// all start at the same time where clocks change at midnight.
    func dayCount(calendar: Calendar) -> Int {
        func noon(_ day: Date) -> Date {
            calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
        }
        return (calendar.dateComponents([.day], from: noon(first), to: noon(last)).day ?? 0) + 1
    }

    /// Exclusive end instant: the start of the day after `last`.
    func endExclusive(calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: 1, to: last).map(calendar.startOfDay) ?? last
    }
}

/// A span of days described the way people ask about schedules.
nonisolated enum ScheduleRange: Equatable, Sendable {
    case day(DayReference)
    case between(DayReference, DayReference)
    /// The calendar week (per `calendar.firstWeekday`) that contains the day.
    case week(containing: DayReference)
    case month(year: Int, month: Int)
    /// The calendar month that contains the day, moved by `offset` months
    /// (0 = that month, 1 = the month after).
    case monthOf(DayReference, offset: Int)

    func resolve(today: Date, calendar: Calendar) throws(DayReferenceError) -> DayRange {
        switch self {
        case .day(let reference):
            let day = try reference.resolve(today: today, calendar: calendar)
            return DayRange(first: day, last: day)
        case .between(let start, let end):
            let first = try start.resolve(today: today, calendar: calendar)
            let last = try end.resolve(today: today, calendar: calendar)
            guard first <= last else { throw .endBeforeStart }
            return DayRange(first: first, last: last)
        case .week(let reference):
            let day = try reference.resolve(today: today, calendar: calendar)
            guard let interval = calendar.dateInterval(of: .weekOfYear, for: day),
                  let last = calendar.date(byAdding: .day, value: 6, to: interval.start) else {
                throw .outOfRange
            }
            return DayRange(first: interval.start, last: last)
        case .month(let year, let month):
            let components = DateComponents(year: year, month: month, day: 1)
            guard components.isValidDate(in: calendar),
                  let start = calendar.date(from: components),
                  let range = Self.monthRange(containing: start, calendar: calendar) else {
                throw .invalidDate(year: year, month: month, day: 1)
            }
            return range
        case .monthOf(let reference, let offset):
            let day = try reference.resolve(today: today, calendar: calendar)
            guard let start = calendar.dateInterval(of: .month, for: day)?.start,
                  let shifted = calendar.date(byAdding: .month, value: offset, to: start),
                  let range = Self.monthRange(containing: shifted, calendar: calendar) else {
                throw .outOfRange
            }
            return range
        }
    }

    private static func monthRange(containing date: Date, calendar: Calendar) -> DayRange? {
        guard let interval = calendar.dateInterval(of: .month, for: date),
              let last = calendar.date(byAdding: .day, value: -1, to: interval.end) else {
            return nil
        }
        return DayRange(first: calendar.startOfDay(for: interval.start), last: calendar.startOfDay(for: last))
    }
}
