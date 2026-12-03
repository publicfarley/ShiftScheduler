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

    /// Plain text, one line per day, then totals. Ranges longer than
    /// `maxDayLines` days list totals only, to keep the text short.
    func render(calendar: Calendar, locale: Locale, maxDayLines: Int = 62) -> String {
        var lines: [String] = []
        let span = "\(Self.dayLabel(range.first, calendar: calendar, locale: locale)) to "
            + "\(Self.dayLabel(range.last, calendar: calendar, locale: locale))"
        lines.append("\(span) (\(days.count) day\(days.count == 1 ? "" : "s"))")

        if days.count <= maxDayLines {
            for day in days {
                let label = Self.dayLabel(day.date, calendar: calendar, locale: locale)
                let detail = day.isOff ? "off" : day.entries.map(Self.describe).joined(separator: "; ")
                lines.append("\(label): \(detail)")
            }
        } else {
            lines.append("Daily list left out for ranges over \(maxDayLines) days.")
        }

        let totals = totals.map { "\($0.title) (\($0.symbol)) \($0.count)" }
        let shiftsPart = totals.isEmpty ? "no shifts" : totals.joined(separator: ", ")
        lines.append("Totals: \(shiftsPart); days off \(dayOffCount)")
        return lines.joined(separator: "\n")
    }

    /// "Night (N) 19:00–07:00 at General", with " [sick]" for a sick day.
    static func summary(of shift: ScheduledShift) -> String {
        describe(entry(for: shift))
    }

    private static func describe(_ entry: Entry) -> String {
        var text = "\(entry.title) (\(entry.symbol))"
        if !entry.hours.isEmpty { text += " \(entry.hours)" }
        if let location = entry.location { text += " at \(location)" }
        if entry.isSickDay { text += " [sick]" }
        return text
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
