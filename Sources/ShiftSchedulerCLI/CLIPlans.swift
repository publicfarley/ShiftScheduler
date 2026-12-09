import Foundation

// Values the controller's `plan…` functions return: what a write command found
// and would change. Plain data, so --dry-run can show them and the real command
// can apply them.

/// A single calendar change, worked out before it is made.
enum CalendarMutation: Sendable {
    case create(date: Date, shiftType: ShiftType)
    case update(shift: ScheduledShift, to: ShiftType)
    case delete(shift: ScheduledShift)
}

/// One undo or redo step: the change log entry and the calendar change that
/// carries it out.
struct HistoryStepPlan: Sendable {
    enum Direction: Sendable {
        case undo
        case redo
    }

    let direction: Direction
    let entry: ChangeLogEntry
    let mutation: CalendarMutation
}

struct EditLocationPlan: Sendable {
    let before: Location
    let after: Location
    /// Shift types that use the location and would be updated with it.
    let dependentTypes: [ShiftType]
    /// Calendar events using those types, or nil when the calendar is not authorized.
    let affectedEvents: Int?
}

enum ChangeLogPurge {
    /// Entries a purge removes: those strictly older than the cutoff.
    static func count(in entries: [ChangeLogEntry], olderThan cutoff: Date) -> Int {
        entries.count { $0.timestamp < cutoff }
    }
}

enum ShiftCascade {
    /// Shifts whose type is one of `typeIds`: the events a shift type edit updates.
    static func affectedEventCount(in shifts: [ScheduledShift], typeIds: Set<UUID>) -> Int {
        shifts.count { shift in shift.shiftType.map { typeIds.contains($0.id) } ?? false }
    }
}
