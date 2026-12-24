import Foundation

/// The user's current shift, next shift and next day off, worked out in code
/// from the time right now.
///
/// The on-device model answered "When is my next shift?" by scanning a month
/// of day lines and picked the wrong one, and it has no idea whether today's
/// shift is already over. Schedule lookups that start today lead with these
/// lines, so the answer is one line the model only has to repeat.
nonisolated struct UpcomingShifts: Equatable, Sendable {
    /// Holds the shift's id and summary rather than the `ScheduledShift`
    /// itself: that model is main-actor isolated, so its `==` can't be used
    /// from this nonisolated value.
    struct Occurrence: Equatable, Sendable {
        let shiftID: UUID
        let entry: ScheduleDigest.Entry
        var summary: String { ScheduleDigest.describe(entry) }
        let start: Date
        let end: Date
    }

    /// A shift that has started and not yet ended.
    let current: Occurrence?
    /// The first shift that starts after now.
    let next: Occurrence?
    /// The first day, from today on, with no shifts to work.
    let nextDayOff: Date?
    /// The time off on that day ("Vacation"), or nil when nothing is scheduled.
    let nextDayOffReason: String?
    /// The last day searched.
    let horizon: Date

    /// How far ahead to search.
    static let horizonDays = 90

    /// - Parameter shifts: shifts from the day before today through `horizon`;
    ///   the day before catches an overnight shift still in progress.
    static func make(shifts: [ScheduledShift], now: Date, calendar: Calendar, horizonDays: Int = Self.horizonDays) -> UpcomingShifts {
        let today = calendar.startOfDay(for: now)
        let horizon = calendar.date(byAdding: .day, value: max(horizonDays - 1, 0), to: today) ?? today

        // Sick days and time off aren't worked, so they're neither current nor next.
        let worked = shifts
            .filter { !$0.isSickDay && !isTimeOff($0) }
            .map { occurrence(of: $0, calendar: calendar) }
            .filter { $0.end > now && calendar.startOfDay(for: $0.start) <= horizon }
            .sorted { $0.start < $1.start }
        let current = worked.first { $0.start <= now }
        let next = worked.first { $0.start > now }

        let busyDays = Set(shifts.filter { !isTimeOff($0) }.map { calendar.startOfDay(for: $0.date) })
        var nextDayOff: Date?
        var day = today
        while day <= horizon {
            if !busyDays.contains(day) {
                nextDayOff = day
                break
            }
            guard let following = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = following
        }
        let reason = nextDayOff.flatMap { dayOff in
            shifts.first { calendar.isDate($0.date, inSameDayAs: dayOff) }?.shiftType?.title
        }
        return UpcomingShifts(current: current, next: next, nextDayOff: nextDayOff, nextDayOffReason: reason, horizon: horizon)
    }

    private static func isTimeOff(_ shift: ScheduledShift) -> Bool {
        shift.shiftType?.isTimeOff ?? false
    }

    /// When a shift actually runs: its type's hours on the day it starts.
    /// An overnight shift ends the next day; an all-day or unknown shift
    /// takes the whole day.
    static func occurrence(of shift: ScheduledShift, calendar: Calendar) -> Occurrence {
        let day = calendar.startOfDay(for: shift.date)
        let entry = ScheduleDigest.entry(for: shift)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        guard case .scheduled(let from, let to)? = shift.shiftType?.duration else {
            return Occurrence(shiftID: shift.id, entry: entry, start: day, end: nextDay)
        }
        func at(_ time: HourMinuteTime, on base: Date) -> Date {
            calendar.date(byAdding: DateComponents(hour: time.hour, minute: time.minute), to: base) ?? base
        }
        let start = at(from, on: day)
        var end = at(to, on: day)
        if end <= start { end = at(to, on: nextDay) }
        return Occurrence(shiftID: shift.id, entry: entry, start: start, end: end)
    }

    // MARK: - Rendering

    /// "Next shift: Day (D) 07:00–15:00 at Work on Fri, Dec 4, 2026 (tomorrow)"
    /// and "Next day off: Thu, Dec 3, 2026 (today)", plus a line for a shift
    /// in progress.
    func render(now: Date, calendar: Calendar, locale: Locale) -> String {
        let horizonLabel = ScheduleDigest.dayLabel(horizon, calendar: calendar, locale: locale)
        func day(_ date: Date) -> String {
            Self.relativeDay(date, now: now, calendar: calendar, locale: locale)
        }
        var lines: [String] = []
        if let current {
            lines.append("Current shift: \(current.summary), in progress until "
                + "\(Self.time(current.end, calendar: calendar)) on \(day(current.end))")
        }
        lines.append(renderNext(label: "Next shift", now: now, calendar: calendar, locale: locale))
        if let nextDayOff {
            lines.append("Next day off: \(day(nextDayOff))" + (nextDayOffReason.map { ", \($0)" } ?? ""))
        } else {
            lines.append("Next day off: none through \(horizonLabel)")
        }
        return lines.joined(separator: "\n")
    }

    /// The next-shift line alone, under a label such as "Next Night shift".
    func renderNext(label: String, now: Date, calendar: Calendar, locale: Locale) -> String {
        guard let next else {
            return "\(label): none scheduled through \(ScheduleDigest.dayLabel(horizon, calendar: calendar, locale: locale))"
        }
        return "\(label): \(next.summary) on \(Self.relativeDay(next.start, now: now, calendar: calendar, locale: locale))"
    }

    /// "Fri, Dec 4, 2026 (tomorrow)"
    private static func relativeDay(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        let label = ScheduleDigest.dayLabel(date, calendar: calendar, locale: locale)
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        return switch days {
        case 0: "\(label) (today)"
        case 1: "\(label) (tomorrow)"
        case 2...: "\(label) (in \(days) days)"
        default: label
        }
    }

    private static func time(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        return (hour < 10 ? "0\(hour)" : "\(hour)") + ":" + (minute < 10 ? "0\(minute)" : "\(minute)")
    }
}
