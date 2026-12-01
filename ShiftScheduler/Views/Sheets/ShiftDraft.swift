import Foundation

/// Unsaved edits to a shift made inside the Schedule tab's Shift Details sheet.
///
/// Edits are staged here and only written to the calendar when the user taps Done.
/// Cancel simply drops the draft. This type is pure: it decides *what* must be saved,
/// and the view dispatches the resulting changes.
struct ShiftDraft: Equatable, Sendable {
    var notes: String
    var isSickDay: Bool
    var sickReason: String?

    init(shift: ScheduledShift) {
        notes = shift.notes ?? ""
        isSickDay = shift.isSickDay
        sickReason = shift.reason
    }

    /// A single write needed to bring a saved shift in line with the draft
    enum Change: Equatable, Sendable {
        case markSick(reason: String?)
        case unmarkSick
        case updateNotes(String)
    }

    /// The writes needed to turn `shift` into this draft, in the order they must run.
    /// Empty when the draft matches the saved shift.
    func changes(from shift: ScheduledShift) -> [Change] {
        var result: [Change] = []

        if isSickDay != shift.isSickDay {
            result.append(isSickDay ? .markSick(reason: sickReason) : .unmarkSick)
        }

        if notes != (shift.notes ?? "") {
            result.append(.updateNotes(notes))
        }

        return result
    }

    func hasChanges(from shift: ScheduledShift) -> Bool {
        !changes(from: shift).isEmpty
    }
}
