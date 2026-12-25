import Foundation

/// A graphic shown under an assistant answer. Built in code from the same
/// data the model reads, so a card never depends on what the model writes.
/// Holds display-ready values, so the views only lay them out.
nonisolated enum AssistantCard: Equatable, Sendable {
    case upcoming(UpcomingCard)
    case schedule(ScheduleCard)
}

/// One day as a card shows it.
nonisolated struct CardDay: Equatable, Sendable, Identifiable {
    let date: Date
    /// "Thu"
    let weekday: String
    /// "Jan"
    let month: String
    /// "7"
    let number: String
    let isToday: Bool
    let kind: ScheduleDigest.Day.Kind
    let entries: [ScheduleDigest.Entry]
    /// "Thu, Jan 7, 2027: Evening Shift, 15:00–23:00, Work"
    let accessibilityLabel: String

    var id: Date { date }

    init(_ day: ScheduleDigest.Day, today: Date, calendar: Calendar, locale: Locale) {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        date = day.date
        weekday = day.date.formatted(style.weekday(.abbreviated))
        month = day.date.formatted(style.month(.abbreviated))
        number = day.date.formatted(style.day())
        isToday = calendar.isDate(day.date, inSameDayAs: today)
        kind = day.kind
        entries = day.entries
        let described = day.entries.map { entry in
            // Where time off is spent doesn't matter, so the card leaves it out too.
            let location = entry.isTimeOff ? "" : entry.location ?? ""
            let details = [entry.hours, location, entry.isSickDay ? "sick day" : ""].filter { !$0.isEmpty }
            return ([entry.title] + details).joined(separator: ", ")
        }
        accessibilityLabel = ScheduleDigest.dayLabel(day.date, calendar: calendar, locale: locale)
            + ": " + (described.isEmpty ? "Off" : described.joined(separator: "; "))
    }
}

/// The next shift or the next day off.
nonisolated struct UpcomingCard: Equatable, Sendable {
    /// "Next shift", "Next time off" or, when the search began after today, "Upcoming shift"
    let heading: String
    let day: CardDay
    /// "Evening Shift", "Vacation" or "Day off"
    let title: String
    /// "15:00–23:00 · Work"; nil for a day off.
    let detail: String?
    /// "Today", "Tomorrow" or "In 8 days"
    let countdown: String

    /// Nil when no shift is coming up.
    static func nextShift(_ upcoming: UpcomingShifts, now: Date, calendar: Calendar, locale: Locale) -> UpcomingCard? {
        upcoming.next.map { card(for: $0, heading: "Next shift", now: now, calendar: calendar, locale: locale) }
    }

    /// Nil when nothing of that type is coming up.
    static func next(_ named: NextOfType, now: Date, calendar: Calendar, locale: Locale) -> UpcomingCard? {
        let isNext = calendar.isDate(named.searched.first, inSameDayAs: now)
        let heading = (isNext ? "Next " : "Upcoming ") + (named.isTimeOff ? "time off" : "shift")
        return named.next.map { card(for: $0, heading: heading, now: now, calendar: calendar, locale: locale) }
    }

    private static func card(
        for next: UpcomingShifts.Occurrence, heading: String, now: Date, calendar: Calendar, locale: Locale
    ) -> UpcomingCard {
        let day = ScheduleDigest.Day(date: calendar.startOfDay(for: next.start), entries: [next.entry])
        return UpcomingCard(
            heading: heading,
            day: CardDay(day, today: now, calendar: calendar, locale: locale),
            title: next.entry.title,
            detail: ScheduleCard.detail(of: next.entry),
            countdown: countdown(to: day.date, from: now, calendar: calendar)
        )
    }

    /// Nil when every day searched has a shift.
    static func nextDayOff(_ upcoming: UpcomingShifts, now: Date, calendar: Calendar, locale: Locale) -> UpcomingCard? {
        guard let date = upcoming.nextDayOff else { return nil }
        return UpcomingCard(
            heading: "Next day off",
            day: CardDay(ScheduleDigest.Day(date: date, entries: []), today: now, calendar: calendar, locale: locale),
            title: upcoming.nextDayOffReason ?? "Day off",
            detail: nil,
            countdown: countdown(to: date, from: now, calendar: calendar)
        )
    }

    private static func countdown(to date: Date, from now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        return switch days {
        case 0: "Today"
        case 1: "Tomorrow"
        default: "In \(days) days"
        }
    }
}

/// The shifts in a range of days: a list for a few days, a calendar for
/// weeks or months, and totals alone for anything longer.
nonisolated struct ScheduleCard: Equatable, Sendable {
    enum Layout: Equatable, Sendable {
        case list([CardDay])
        /// Rows of seven, padded with nil before the first and after the last day.
        case calendar(weekdaySymbols: [String], weeks: [[CardDay?]])
        /// The dates of a long weekday-filtered range, one row per month.
        case months([MonthRow])
        case totals
    }

    struct MonthRow: Equatable, Sendable {
        /// "January 2027"
        let title: String
        /// "2, 9, 16": the days worked, or the days off when those were asked for.
        /// Nil when the month has only time off.
        let days: String?
        /// "23, 30": days of vacation, leave and the like, kept apart from the rest.
        let timeOff: String?
    }

    struct TypeRow: Equatable, Sendable {
        let symbol: String
        let title: String
        /// "07:00–15:00 · Work"
        let detail: String?
        let count: Int
        let isTimeOff: Bool
    }

    /// "January 2027", "Sat, Dec 5, 2026" or "Dec 24, 2026 – Jan 22, 2027", with
    /// any weekdays asked for: "Saturdays, January 2027"
    let title: String
    let shiftCount: Int
    let timeOffDayCount: Int
    let dayOffCount: Int
    let layout: Layout
    /// Shifts first, then time off, each highest count first.
    let types: [TypeRow]

    /// Which days the user asked about, for a list that can't show them all.
    enum Subject: Equatable, Sendable {
        case shifts
        case daysOff
    }

    /// The longest range listed day by day.
    static let maxListDays = 7
    /// The most rows a weekday-filtered list shows ("Saturdays this year").
    static let maxFilteredRows = 14
    /// The longest range drawn as a calendar.
    static let maxCalendarDays = 62

    /// - Parameters:
    ///   - subject: which days to list when the digest covers only some weekdays
    ///     of a long range.
    init(_ digest: ScheduleDigest, subject: Subject = .shifts, today: Date, calendar: Calendar, locale: Locale) {
        title = Self.title(digest, today: today, calendar: calendar, locale: locale)
        shiftCount = digest.shiftCount
        timeOffDayCount = digest.timeOffDayCount
        dayOffCount = digest.dayOffCount

        let days = digest.days.map { CardDay($0, today: today, calendar: calendar, locale: locale) }
        // Counted from the range, not the filtered days: "my next Saturday shift"
        // looks at a month, where the Saturdays off would only be noise. "My next
        // Saturday off" is the reverse.
        let spansDays = digest.range.dayCount(calendar: calendar)
        // Only some weekdays: a calendar would wrongly show the others as gaps.
        let isFiltered = days.count < spansDays
        if spansDays <= Self.maxListDays {
            layout = .list(days)
        } else if isFiltered {
            let listed = days.filter { subject == .daysOff ? $0.kind != .working : $0.kind != .off }
            layout = listed.count <= Self.maxFilteredRows ? .list(listed) : Self.monthsLayout(listed, calendar: calendar, locale: locale)
        } else if spansDays <= Self.maxCalendarDays {
            layout = Self.calendarLayout(days, calendar: calendar, locale: locale)
        } else {
            layout = .totals
        }

        let entries = digest.days.flatMap(\.entries)
        func rows(_ totals: [ScheduleDigest.Total], isTimeOff: Bool) -> [TypeRow] {
            totals.map { total in
                let details = Set(entries.filter { $0.symbol == total.symbol && $0.title == total.title }.map(Self.detail))
                return TypeRow(
                    symbol: total.symbol,
                    title: total.title,
                    // A type whose times are set per shift has no single detail.
                    detail: details.count == 1 ? details.first ?? nil : "Times vary",
                    count: total.count,
                    isTimeOff: isTimeOff
                )
            }
        }
        types = rows(digest.totals, isTimeOff: false) + rows(digest.timeOffTotals, isTimeOff: true)
    }

    /// "15:00–23:00 · Work", or nil when there is nothing to say. Time off
    /// needs neither: it has no hours, and where it's spent doesn't matter.
    static func detail(of entry: ScheduleDigest.Entry) -> String? {
        guard !entry.isTimeOff else { return nil }
        let parts = [entry.hours, entry.location ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func monthsLayout(_ days: [CardDay], calendar: Calendar, locale: Locale) -> Layout {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let months = Dictionary(grouping: days) { calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        return .months(months.sorted { $0.key < $1.key }.map { month, days in
            func numbers(_ days: [CardDay]) -> String? {
                days.isEmpty ? nil : days.map(\.number).joined(separator: ", ")
            }
            return MonthRow(
                title: month.formatted(style.month(.wide).year()),
                days: numbers(days.filter { $0.kind != .timeOff }),
                timeOff: numbers(days.filter { $0.kind == .timeOff })
            )
        })
    }

    private static func calendarLayout(_ days: [CardDay], calendar: Calendar, locale: Locale) -> Layout {
        var localized = calendar
        localized.locale = locale
        let names = localized.veryShortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        let symbols = Array(names[offset...] + names[..<offset])

        let leading = days.first.map { (calendar.component(.weekday, from: $0.date) - calendar.firstWeekday + 7) % 7 } ?? 0
        var cells: [CardDay?] = Array(repeating: nil, count: leading) + days
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
        return .calendar(weekdaySymbols: symbols, weeks: weeks)
    }

    /// Names the weekdays when the digest covers only some of the range, so
    /// the counts don't read as totals for all of it.
    private static func title(_ digest: ScheduleDigest, today: Date, calendar: Calendar, locale: Locale) -> String {
        let range = title(digest.range, today: today, calendar: calendar, locale: locale)
        guard let first = digest.days.first, digest.days.count < digest.range.dayCount(calendar: calendar) else { return range }
        if digest.days.count == 1 {
            return ScheduleDigest.dayLabel(first.date, calendar: calendar, locale: locale)
        }
        return "\(names(of: Set(digest.days.map { Weekday.of($0.date, calendar: calendar) }))), \(range)"
    }

    /// "Saturdays", "Mondays, Wednesdays and Fridays", "Weekends" or "Weekdays"
    private static func names(of weekdays: Set<Weekday>) -> String {
        let weekend: Set<Weekday> = [.saturday, .sunday]
        if weekdays == weekend { return "Weekends" }
        if weekdays == Set(Weekday.allCases).subtracting(weekend) { return "Weekdays" }
        let names = Weekday.allCases.filter(weekdays.contains).map { "\($0.name.capitalized)s" }
        guard names.count > 1, let last = names.last else { return names.joined() }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    private static func title(_ range: DayRange, today: Date, calendar: Calendar, locale: Locale) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if range.first == range.last {
            return ScheduleDigest.dayLabel(range.first, calendar: calendar, locale: locale)
        }
        let month = calendar.dateInterval(of: .month, for: range.first)
        if month?.start == range.first, month?.end == range.endExclusive(calendar: calendar) {
            return range.first.formatted(style.month(.wide).year())
        }
        let day = style.month(.abbreviated).day()
        // The year is left out only when the whole range is this year.
        let isOneYear = calendar.isDate(range.first, equalTo: range.last, toGranularity: .year)
        let isThisYear = isOneYear && calendar.isDate(range.first, equalTo: today, toGranularity: .year)
        let first = range.first.formatted(isOneYear ? day : day.year())
        let last = range.last.formatted(isThisYear ? day : day.year())
        return "\(first) – \(last)"
    }
}
