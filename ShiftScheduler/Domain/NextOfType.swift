import Foundation

/// The next shift, or time off, of one named type or on given weekdays: "my
/// next night shift", "my next vacation", "my next Saturday shift".
///
/// Separate from `UpcomingShifts`, which looks for work of any type on any day.
nonisolated struct NextOfType: Equatable, Sendable {
    /// The type's title as the user wrote it when creating it. Nil for work of any type.
    let title: String?
    let isTimeOff: Bool
    /// Nil when nothing of this type is coming up.
    let next: UpcomingShifts.Occurrence?
    /// The days searched. Starts after today when the user asked about later days.
    let searched: DayRange
    let isFiltered: Bool

    /// The days to search for a question about `range`: from its first day, or
    /// today if later, for at least the usual horizon. Nil when `range` is over.
    static func search(for range: DayRange, now: Date, calendar: Calendar) -> DayRange? {
        let today = calendar.startOfDay(for: now)
        guard range.last >= today else { return nil }
        let horizon = calendar.date(byAdding: .day, value: UpcomingShifts.horizonDays - 1, to: today) ?? today
        return DayRange(first: max(range.first, today), last: max(range.last, horizon))
    }

    /// Nil when no shift in `shifts` has this title. Several types can share a
    /// title, such as one per location, so all of them count.
    static func make(
        title: String,
        shifts: [ScheduledShift],
        searched: DayRange,
        weekdays: Set<Weekday>,
        now: Date,
        calendar: Calendar
    ) -> NextOfType? {
        let named = shifts.filter { $0.shiftType?.title.caseInsensitiveCompare(title) == .orderedSame }
        guard let type = named.first?.shiftType else { return nil }
        let next = first(of: named, searched: searched, weekdays: weekdays, now: now, calendar: calendar)
        return NextOfType(title: type.title, isTimeOff: type.isTimeOff, next: next, searched: searched, isFiltered: !weekdays.isEmpty)
    }

    /// The next shift of any type on the given weekdays, leaving out time off.
    static func anyWork(
        shifts: [ScheduledShift], searched: DayRange, weekdays: Set<Weekday>, now: Date, calendar: Calendar
    ) -> NextOfType {
        let worked = shifts.filter { !($0.shiftType?.isTimeOff ?? false) }
        let next = first(of: worked, searched: searched, weekdays: weekdays, now: now, calendar: calendar)
        return NextOfType(title: nil, isTimeOff: false, next: next, searched: searched, isFiltered: !weekdays.isEmpty)
    }

    private static func first(
        of shifts: [ScheduledShift], searched: DayRange, weekdays: Set<Weekday>, now: Date, calendar: Calendar
    ) -> UpcomingShifts.Occurrence? {
        shifts
            .filter { !$0.isSickDay && (weekdays.isEmpty || weekdays.contains(Weekday.of($0.date, calendar: calendar))) }
            .map { UpcomingShifts.occurrence(of: $0, calendar: calendar) }
            // A day of time off still counts on the day itself; a shift only until it starts.
            .filter { $0.start >= searched.first && ($0.entry.isTimeOff ? $0.end > now : $0.start > now) }
            .min { $0.start < $1.start }
    }

    /// "Next Night shift: Night (N) 19:00–07:00 at Work on Fri, Dec 4, 2026 (in 3 days)"
    func render(now: Date, calendar: Calendar, locale: Locale) -> String {
        func label(_ date: Date) -> String { ScheduleDigest.dayLabel(date, calendar: calendar, locale: locale) }
        let name = title.map { isTimeOff ? $0 : "\($0) shift" } ?? "shift"
        let startsToday = calendar.isDate(searched.first, inSameDayAs: now)
        let heading = (startsToday ? "Next \(name)" : "First \(name) from \(label(searched.first))")
            + (isFiltered ? " on the weekdays asked for" : "")
        guard let next else { return "\(heading): none scheduled through \(label(searched.last))" }
        return "\(heading): \(next.summary) on \(UpcomingShifts.relativeDay(next.start, now: now, calendar: calendar, locale: locale))"
    }
}
