import Foundation

/// Pure rules for moving a scheduled shift to another date. Shared by the app and the CLI.
enum ShiftMove {
    enum Failure: Error, Equatable, Sendable {
        /// The moved shift would overlap these shifts on `date`
        case overlapping(date: Date, existingShifts: [String])
    }

    /// The shift as it would be on `newDate`: same event, type, notes and sick status,
    /// starting on `newDate` and spanning as many days as before.
    /// - Parameter existing: shifts around `newDate`; the shift itself is ignored.
    static func plan(
        _ shift: ScheduledShift,
        to newDate: Date,
        among existing: [ScheduledShift],
        calendar: Calendar = .current
    ) -> Result<ScheduledShift, Failure> {
        let oldStart = calendar.startOfDay(for: shift.date)
        let newStart = calendar.startOfDay(for: newDate)
        let span = calendar.dateComponents([.day], from: oldStart, to: calendar.startOfDay(for: shift.endDate)).day ?? 0
        let newEnd = calendar.date(byAdding: .day, value: span, to: newStart) ?? newStart

        let moved = ScheduledShift(
            id: shift.id,
            eventIdentifier: shift.eventIdentifier,
            shiftType: shift.shiftType,
            date: newStart,
            endDate: newEnd,
            notes: shift.notes,
            isSickDay: shift.isSickDay,
            reason: shift.reason,
            hasCustomTimes: shift.hasCustomTimes
        )

        let others = existing.filter { $0.eventIdentifier != shift.eventIdentifier }
        if let overlapping = moved.findOverlap(in: others) {
            return .failure(.overlapping(date: newStart, existingShifts: [overlapping.shiftType?.title].compactMap { $0 }))
        }
        return .success(moved)
    }
}
