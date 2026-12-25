import Foundation

/// A schedule change the assistant has drafted and the user has not yet
/// confirmed. Nothing has been written when one of these exists.
enum PendingChange: Equatable, Sendable {
    case add(date: Date, shiftType: ShiftType, notes: String?)
    case switchType(shift: ScheduledShift, to: ShiftType, reason: String?)
    case delete(shift: ScheduledShift, reason: String?)
    case undo(ChangeLogEntry)
    case redo(ChangeLogEntry)

    /// Whether both would do the same thing to the calendar. Unlike `==`, this
    /// ignores the reason, and the shift's `id`, which is new on every load
    /// when the calendar's event identifier isn't a UUID.
    nonisolated func isSameChange(as other: PendingChange) -> Bool {
        switch (self, other) {
        case (.add(let date, let type, _), .add(let otherDate, let otherType, _)):
            date == otherDate && type.id == otherType.id
        case (.switchType(let shift, let type, _), .switchType(let otherShift, let otherType, _)):
            shift.eventIdentifier == otherShift.eventIdentifier && type.id == otherType.id
        case (.delete(let shift, _), .delete(let otherShift, _)):
            shift.eventIdentifier == otherShift.eventIdentifier
        case (.undo(let entry), .undo(let otherEntry)), (.redo(let entry), .redo(let otherEntry)):
            entry.id == otherEntry.id
        default:
            false
        }
    }

    /// This change with the reason from `repeated`, the same change drafted
    /// again, if that one gives a reason.
    nonisolated func takingReason(from repeated: PendingChange) -> PendingChange {
        switch (self, repeated) {
        case (.add(let date, let type, let notes), .add(_, _, let newNotes)):
            .add(date: date, shiftType: type, notes: newNotes ?? notes)
        case (.switchType(let shift, let type, let reason), .switchType(_, _, let newReason)):
            .switchType(shift: shift, to: type, reason: newReason ?? reason)
        case (.delete(let shift, let reason), .delete(_, let newReason)):
            .delete(shift: shift, reason: newReason ?? reason)
        default:
            self
        }
    }
}

/// The kinds of change the assistant may propose.
nonisolated enum ChangeKind: String, CaseIterable, Sendable {
    case add
    case switchType
    case delete
    case undo
    case redo
}

/// Why a proposed change cannot be drafted. Messages are written for the
/// model to relay to the user.
nonisolated enum ProposalError: Error, Equatable, Sendable {
    case missingDay
    case missingShiftType
    case unknownShiftType(String)
    case noShift(day: String)
    /// A switch on a day with nothing to switch.
    case nothingToSwitch(day: String, title: String)
    case severalShifts(day: String, titles: [String])
    case alreadyThatType(day: String, title: String)
    case alreadyScheduled(day: String, title: String)
    case nothingToUndo
    case nothingToRedo
    /// A variable-time ("Project") shift type needs times the assistant can't set.
    case needsTimes(title: String)

    var message: String {
        switch self {
        case .missingDay:
            "Which day? Ask the user for the date."
        case .missingShiftType:
            "Which shift type? Ask the user."
        case .unknownShiftType(let name):
            "There is no shift type called \(name)."
        case .noShift(let day):
            "There is no shift on \(day)."
        case .nothingToSwitch(let day, let title):
            // "Put me on nights Friday" reads as a switch, but on an empty day it
            // means an add. "Swap Friday to nights" there may be the wrong day.
            "There is no shift on \(day) to switch. If the user asked to work \(title) that day, "
                + "call proposeChange again now with kind add and shiftType \(title); don't ask them first. "
                + "If they asked to swap or change a shift they already have, don't add one: tell them that day has no shift."
        case .severalShifts(let day, let titles):
            "There are several shifts on \(day): \(titles.joined(separator: ", ")). Ask the user which one."
        case .alreadyThatType(let day, let title):
            "The shift on \(day) is already \(title)."
        case .alreadyScheduled(let day, let title):
            "\(title) is already scheduled on \(day)."
        case .nothingToUndo:
            "There is nothing to undo."
        case .nothingToRedo:
            "There is nothing to redo."
        case .needsTimes(let title):
            "\(title) shifts need a start and end time, which can't be set here. Tell the user to add it from the Schedule tab, where they pick the times."
        }
    }
}

/// Pure rules that turn what the model asked for into a `PendingChange`.
nonisolated enum ChangeProposal {
    struct Request: Sendable {
        let kind: ChangeKind
        /// Start of the target day, already resolved.
        let day: Date?
        /// For add and switchType, the new type. For delete, which shift to remove
        /// when the day has several.
        let shiftTypeName: String?
        let reason: String?
    }

    /// - Parameters:
    ///   - shiftsOnDay: shifts starting on `request.day`.
    ///   - dayLabel: how to name the day in error messages.
    static func draft(
        _ request: Request,
        shiftsOnDay: [ScheduledShift],
        shiftTypes: [ShiftType],
        undoStack: [ChangeLogEntry],
        redoStack: [ChangeLogEntry],
        dayLabel: String
    ) -> Result<PendingChange, ProposalError> {
        let reason = request.reason.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }

        switch request.kind {
        case .undo:
            guard let entry = undoStack.last else { return .failure(.nothingToUndo) }
            return .success(.undo(entry))

        case .redo:
            guard let entry = redoStack.last else { return .failure(.nothingToRedo) }
            return .success(.redo(entry))

        case .add:
            guard let day = request.day else { return .failure(.missingDay) }
            let type: ShiftType
            switch resolveType(request.shiftTypeName, in: shiftTypes) {
            case .success(let resolved): type = resolved
            case .failure(let error): return .failure(error)
            }
            if type.hasVariableTimes {
                return .failure(.needsTimes(title: type.title))
            }
            if shiftsOnDay.contains(where: { $0.shiftType?.id == type.id }) {
                return .failure(.alreadyScheduled(day: dayLabel, title: type.title))
            }
            return .success(.add(date: day, shiftType: type, notes: reason))

        case .switchType:
            guard request.day != nil else { return .failure(.missingDay) }
            let type: ShiftType
            switch resolveType(request.shiftTypeName, in: shiftTypes) {
            case .success(let resolved): type = resolved
            case .failure(let error): return .failure(error)
            }
            if type.hasVariableTimes {
                return .failure(.needsTimes(title: type.title))
            }
            if shiftsOnDay.isEmpty {
                return .failure(.nothingToSwitch(day: dayLabel, title: type.title))
            }
            let shift: ScheduledShift
            switch single(shiftsOnDay, dayLabel: dayLabel) {
            case .success(let found): shift = found
            case .failure(let error): return .failure(error)
            }
            if shift.shiftType?.id == type.id {
                return .failure(.alreadyThatType(day: dayLabel, title: type.title))
            }
            return .success(.switchType(shift: shift, to: type, reason: reason))

        case .delete:
            guard request.day != nil else { return .failure(.missingDay) }
            var candidates = shiftsOnDay
            if shiftsOnDay.count > 1, let name = request.shiftTypeName {
                candidates = shiftsOnDay.filter { $0.shiftType?.title.caseInsensitiveCompare(name) == .orderedSame }
            }
            switch single(candidates.isEmpty ? shiftsOnDay : candidates, dayLabel: dayLabel) {
            case .success(let shift): return .success(.delete(shift: shift, reason: reason))
            case .failure(let error): return .failure(error)
            }
        }
    }

    private static func resolveType(_ name: String?, in types: [ShiftType]) -> Result<ShiftType, ProposalError> {
        guard let name, !name.isEmpty else { return .failure(.missingShiftType) }
        switch ReferenceResolver.shiftType(name, in: types) {
        case .success(let type): return .success(type)
        case .failure: return .failure(.unknownShiftType(name))
        }
    }

    private static func single(_ shifts: [ScheduledShift], dayLabel: String) -> Result<ScheduledShift, ProposalError> {
        guard let first = shifts.first else { return .failure(.noShift(day: dayLabel)) }
        guard shifts.count == 1 else {
            return .failure(.severalShifts(day: dayLabel, titles: shifts.map { $0.shiftType?.title ?? "Unknown shift" }))
        }
        return .success(first)
    }
}
