import Foundation

/// A single calendar change, worked out before it is made: what carries out
/// one undo or redo step.
enum CalendarMutation: Sendable, Equatable {
    case create(date: Date, shiftType: ShiftType)
    case update(shift: ScheduledShift, to: ShiftType)
    /// Gives a variable-time ("Project") shift new times, keeping its notes.
    case retime(shift: ScheduledShift, from: HourMinuteTime, to: HourMinuteTime)
    case delete(shift: ScheduledShift)
    /// Moves a shift to another date, keeping everything else about it.
    case move(shift: ScheduledShift, to: Date)
}

/// Pure rules that turn a change log entry into the calendar change that
/// undoes or redoes it. Shared by the app and the CLI.
///
/// Change log entries do not store event identifiers, so the affected shift
/// is found by the day it starts on and its shift type.
enum ShiftHistory {
    enum Direction: Sendable, Equatable {
        case undo
        case redo
    }

    enum PlanError: Error, Equatable, Sendable {
        case missingSnapshot
        case noMatchingShift(day: Date)
        case notReversible(ChangeType)

        var message: String {
            switch self {
            case .missingSnapshot:
                "Change entry is missing shift snapshots"
            case .noMatchingShift(let day):
                "No shift of the expected type found on \(day.formatted(date: .abbreviated, time: .omitted))"
            case .notReversible(let type):
                "Cannot undo or redo a '\(type.rawValue)' operation"
            }
        }
    }

    /// The calendar change that undoes (or redoes) `entry`.
    /// - Parameters:
    ///   - shifts: shifts loaded around `entry.scheduledShiftDate`.
    ///   - shiftTypes: the current shift types, preferred over snapshots.
    static func mutation(
        for entry: ChangeLogEntry,
        direction: Direction,
        shifts: [ScheduledShift],
        shiftTypes: [ShiftType],
        calendar: Calendar = .current
    ) -> Result<CalendarMutation, PlanError> {
        let day = entry.scheduledShiftDate
        let old = entry.oldShiftSnapshot
        let new = entry.newShiftSnapshot

        func find(_ snapshot: ShiftSnapshot, on day: Date = day) -> Result<ScheduledShift, PlanError> {
            let candidates = shifts.filter {
                calendar.isDate($0.date, inSameDayAs: day) && $0.shiftType?.id == snapshot.shiftTypeId
            }
            // Prefer the shift whose times match, in case a day holds two of the type
            if let exact = candidates.first(where: { $0.shiftType?.duration == snapshot.duration }) {
                return .success(exact)
            }
            guard let first = candidates.first else { return .failure(.noMatchingShift(day: day)) }
            return .success(first)
        }

        switch (entry.changeType, direction) {
        case (.switched, _):
            guard let old, let new else { return .failure(.missingSnapshot) }
            let (current, target) = direction == .undo ? (new, old) : (old, new)
            return find(current).map { CalendarMutation.update(shift: $0, to: shiftType(from: target, in: shiftTypes)) }

        case (.created, .undo), (.deleted, .redo):
            guard let snapshot = entry.changeType == .created ? new : old else { return .failure(.missingSnapshot) }
            return find(snapshot).map { CalendarMutation.delete(shift: $0) }

        case (.created, .redo), (.deleted, .undo):
            guard let snapshot = entry.changeType == .created ? new : old else { return .failure(.missingSnapshot) }
            return .success(.create(date: day, shiftType: shiftType(from: snapshot, in: shiftTypes)))

        case (.timesChanged, _):
            guard let old, let new else { return .failure(.missingSnapshot) }
            let (current, target) = direction == .undo ? (new, old) : (old, new)
            guard let times = target.duration.times else { return .failure(.missingSnapshot) }
            return find(current).map { CalendarMutation.retime(shift: $0, from: times.from, to: times.to) }

        case (.dateChanged, _):
            guard let snapshot = new ?? old, let newDay = entry.newScheduledShiftDate else { return .failure(.missingSnapshot) }
            let (from, to) = direction == .undo ? (newDay, day) : (day, newDay)
            return find(snapshot, on: from).map { CalendarMutation.move(shift: $0, to: to) }

        default:
            return .failure(.notReversible(entry.changeType))
        }
    }

    /// The shift type a snapshot stands for: the current type with that id
    /// when it still exists, else one rebuilt from the snapshot. A variable-time
    /// type gets the times the snapshot recorded.
    static func shiftType(from snapshot: ShiftSnapshot, in types: [ShiftType]) -> ShiftType {
        if let match = types.first(where: { $0.id == snapshot.shiftTypeId }) {
            if match.hasVariableTimes, let times = snapshot.duration.times {
                return match.withTimes(from: times.from, to: times.to)
            }
            return match
        }
        return ShiftType(
            id: snapshot.shiftTypeId,
            symbol: snapshot.symbol,
            duration: snapshot.duration,
            title: snapshot.title,
            description: snapshot.shiftDescription,
            location: Location(
                name: snapshot.locationName ?? "Unknown Location",
                address: snapshot.locationAddress ?? ""
            )
        )
    }
}
