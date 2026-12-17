import Foundation

/// A compact, deterministic summary of the shifts in a range of days: one entry
/// per day (including days off) and totals per shift type.
///
/// Counting and day-off detection happen here, in code, so callers such as the
/// in-app assistant never have to ask a language model to count.
/// A shift belongs to the day it starts on.
nonisolated struct ScheduleDigest: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let title: String
        let symbol: String
        /// "07:00–19:00" or "All day".
        let hours: String
        let location: String?
        let isSickDay: Bool
    }

    struct Day: Equatable, Sendable {
        let date: Date
        let entries: [Entry]
        var isOff: Bool { entries.isEmpty }
    }

    struct Total: Equatable, Sendable {
        let title: String
        let symbol: String
        let count: Int
    }

    let range: DayRange
    let days: [Day]
    /// Highest count first, then by title.
    let totals: [Total]

    var dayOffCount: Int { days.filter(\.isOff).count }
    var shiftCount: Int { days.reduce(0) { $0 + $1.entries.count } }

    /// Builds the digest. When `weekdays` is non-empty, only those weekdays
    /// appear and count.
    static func make(
        shifts: [ScheduledShift],
        range: DayRange,
        weekdays: Set<Weekday> = [],
        calendar: Calendar
    ) -> ScheduleDigest {
        let included = range.days(calendar: calendar).filter {
            weekdays.isEmpty || weekdays.contains(Weekday.of($0, calendar: calendar))
        }
        let days = included.map { day in
            let starting = shifts
                .filter { calendar.isDate($0.date, inSameDayAs: day) }
                .sorted { $0.date < $1.date }
            return Day(date: day, entries: starting.map(entry))
        }

        var counts: [String: Total] = [:]
        for entry in days.flatMap(\.entries) {
            let key = entry.symbol + "\u{1F}" + entry.title
            let existing = counts[key]?.count ?? 0
            counts[key] = Total(title: entry.title, symbol: entry.symbol, count: existing + 1)
        }
        let totals = counts.values.sorted {
            $0.count != $1.count ? $0.count > $1.count : $0.title < $1.title
        }
        return ScheduleDigest(range: range, days: days, totals: totals)
    }

    private static func entry(for shift: ScheduledShift) -> Entry {
        guard let type = shift.shiftType else {
            return Entry(title: "Unknown shift", symbol: "?", hours: "", location: nil, isSickDay: shift.isSickDay)
        }
        return Entry(
            title: type.title,
            symbol: type.symbol,
            hours: hours(type.duration),
            location: type.location.name.isEmpty ? nil : type.location.name,
            isSickDay: shift.isSickDay
        )
    }

    static func hours(_ duration: ShiftDuration) -> String {
        switch duration {
        case .allDay:
            return "All day"
        case .variable:
            return "times not set"
        case .scheduled(let from, let to):
            return "\(clock(from))–\(clock(to))"
        }
    }

    private static func clock(_ time: HourMinuteTime) -> String {
        let hour = time.hour < 10 ? "0\(time.hour)" : "\(time.hour)"
        let minute = time.minute < 10 ? "0\(time.minute)" : "\(time.minute)"
        return "\(hour):\(minute)"
    }

    // MARK: - Rendering

    /// Plain text: the range, each shift type described once, the working
    /// days by symbol ("Thu, Dec 3 E") and the days off, each on one line,
    /// then totals, overall and per type. Describing each type once keeps a
    /// month to a few hundred tokens for the on-device model, and grouping
    /// the days in code means the model copies a list instead of picking days
    /// out of one. A symbol that stands for more than one kind of shift is
    /// spelled out on each day instead. Ranges longer than `maxDayLines` days
    /// list totals only.
    func render(calendar: Calendar, locale: Locale, maxDayLines: Int = 62) -> String {
        var lines: [String] = []
        let span = "\(Self.dayLabel(range.first, calendar: calendar, locale: locale)) to "
            + "\(Self.dayLabel(range.last, calendar: calendar, locale: locale))"
        lines.append("\(span) (\(Self.count(days.count, "day")))")

        if days.count <= maxDayLines {
            let legend = Self.legend(for: days.flatMap(\.entries))
            if !legend.isEmpty {
                lines.append("Shift types: " + legend.map { "\($0.symbol) = \($0.kind)" }.joined(separator: "; "))
            }
            let symbols = Set(legend.map(\.symbol))
            let working = days.filter { !$0.isOff }.map { day in
                let label = Self.shortDayLabel(day.date, calendar: calendar, locale: locale)
                let shifts = day.entries.map { entry in
                    let shift = symbols.contains(entry.symbol) ? entry.symbol : Self.describe(entry)
                    return entry.isSickDay ? shift + " [sick]" : shift
                }.joined(separator: " + ")
                return "\(label) \(shifts)"
            }
            let off = days.filter(\.isOff).map { Self.shortDayLabel($0.date, calendar: calendar, locale: locale) }
            lines.append("Working (\(Self.count(working.count, "day"))): \(Self.list(working))")
            lines.append("Off (\(Self.count(off.count, "day"))): \(Self.list(off))")
        } else {
            lines.append("Daily list left out for ranges over \(maxDayLines) days.")
        }

        let totals = totals.map { "\($0.title) (\($0.symbol)) \($0.count)" }
        // The overall count is worked out here too, so the model never adds up.
        let shiftsPart = totals.isEmpty
            ? "no shifts"
            : "\(Self.count(shiftCount, "shift")): " + totals.joined(separator: ", ")
        lines.append("Totals: \(shiftsPart); days off \(dayOffCount)")
        return lines.joined(separator: "\n")
    }

    /// "Night (N) 19:00–07:00 at General", with " [sick]" for a sick day.
    static func summary(of shift: ScheduledShift) -> String {
        describe(entry(for: shift))
    }

    /// "1 day", "3 days".
    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }

    /// Items separated by semicolons, since day labels contain commas.
    private static func list(_ items: [String]) -> String {
        items.isEmpty ? "none" : items.joined(separator: "; ")
    }

    /// Each symbol that stands for exactly one kind of shift, in order of
    /// first appearance, with that kind ("Day 07:00–19:00 at General").
    private static func legend(for entries: [Entry]) -> [(symbol: String, kind: String)] {
        var order: [String] = []
        var kinds: [String: Set<String>] = [:]
        for entry in entries {
            if kinds[entry.symbol] == nil { order.append(entry.symbol) }
            kinds[entry.symbol, default: []].insert(kind(entry))
        }
        return order.compactMap { symbol in
            guard let only = kinds[symbol], only.count == 1, let kind = only.first else { return nil }
            return (symbol, kind)
        }
    }

    /// "Day 07:00–19:00 at General", without the symbol or sick flag.
    private static func kind(_ entry: Entry) -> String {
        var text = entry.title
        if !entry.hours.isEmpty { text += " \(entry.hours)" }
        if let location = entry.location { text += " at \(location)" }
        return text
    }

    /// "Day (D) 07:00–19:00 at General".
    private static func describe(_ entry: Entry) -> String {
        var text = "\(entry.title) (\(entry.symbol))"
        if !entry.hours.isEmpty { text += " \(entry.hours)" }
        if let location = entry.location { text += " at \(location)" }
        return text
    }

    /// "Thu, Dec 3": the year is in the range line above.
    private static func shortDayLabel(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated)
            .month(.abbreviated)
            .day()
        return date.formatted(style)
    }

    /// "Sat, Dec 5, 2026" in the given locale.
    static func dayLabel(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated)
            .month(.abbreviated)
            .day()
            .year()
        return date.formatted(style)
    }
}
