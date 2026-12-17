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
    /// A Project shift's own times. Nil when not set (or the shift has fixed times).
    var startTime: HourMinuteTime?
    var endTime: HourMinuteTime?
    /// The day the shift starts on. Only the day counts; the time of day is ignored.
    var date: Date

    init(shift: ScheduledShift) {
        date = shift.date
        notes = shift.notes ?? ""
        isSickDay = shift.isSickDay
        sickReason = shift.reason
        let times = shift.hasCustomTimes ? shift.shiftType?.duration.times : nil
        startTime = times?.from
        endTime = times?.to
    }

    /// A single write needed to bring a saved shift in line with the draft
    enum Change: Equatable, Sendable {
        case updateTimes(start: HourMinuteTime, end: HourMinuteTime)
        case markSick(reason: String?)
        case unmarkSick
        case updateNotes(String)
        case moveDate(to: Date)
    }

    /// The writes needed to turn `shift` into this draft, in the order they must run.
    /// Empty when the draft matches the saved shift.
    func changes(from shift: ScheduledShift) -> [Change] {
        var result: [Change] = []

        // Times change only once both are picked, and only on a Project shift
        if shift.canEditTimes, let startTime, let endTime, startTime != endTime {
            let saved = shift.hasCustomTimes ? shift.shiftType?.duration.times : nil
            if saved?.from != startTime || saved?.to != endTime {
                result.append(.updateTimes(start: startTime, end: endTime))
            }
        }

        if isSickDay != shift.isSickDay {
            result.append(isSickDay ? .markSick(reason: sickReason) : .unmarkSick)
        }

        if notes != (shift.notes ?? "") {
            result.append(.updateNotes(notes))
        }

        // Last, so the edits above are written to the shift before it moves
        if !Calendar.current.isDate(date, inSameDayAs: shift.date) {
            result.append(.moveDate(to: Calendar.current.startOfDay(for: date)))
        }

        return result
    }

    func hasChanges(from shift: ScheduledShift) -> Bool {
        !changes(from: shift).isEmpty
    }
}
