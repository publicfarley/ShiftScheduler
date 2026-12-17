import Foundation

/// Types of changes that can be logged
enum ChangeType: String, Codable, Sendable, CaseIterable {
    case switched = "Switched"
    case deleted = "Deleted"
    case created = "Created"
    case undo = "Undo"
    case redo = "Redo"
    case markedAsSick = "Marked as Sick"
    case unmarkedAsSick = "Unmarked as Sick"
    /// A variable-time ("Project") shift's start or end time changed.
    /// Both snapshots are the same shift type, with the old and new times.
    case timesChanged = "Times Changed"
    /// A shift moved to another date. The entry's `scheduledShiftDate` is the old
    /// date and `newScheduledShiftDate` the new one; both snapshots are the same type.
    case dateChanged = "Date Changed"

    var displayName: String {
        rawValue
    }
}
