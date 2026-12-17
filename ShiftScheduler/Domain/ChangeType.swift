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

    var displayName: String {
        rawValue
    }
}
