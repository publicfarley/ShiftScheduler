import Foundation
import ArgumentParser

/// `--dry-run`, shared by every command that changes data.
struct DryRunOption: ParsableArguments {
    @Flag(
        name: .customLong("dry-run"),
        help: "Show what would change without changing anything. Runs the same checks as the real command."
    )
    var dryRun = false
}

// MARK: - Preview

/// What a write command would do, built from its plan without touching any data.
/// Encoded as the command's JSON output when `--dry-run` is given.
struct DryRunPreview: Encodable {
    /// Always true; lets a script tell a preview apart from a real result.
    let dryRun = true
    /// The command, e.g. `schedule delete`.
    let action: String
    /// One sentence starting with "Would ...".
    let summary: String
    /// Each change the real command would make, in order.
    let effects: [String]
    /// The record as it is now; absent when the command creates something.
    let before: PreviewSubject?
    /// The record as it would be; absent when the command removes something.
    let after: PreviewSubject?

    init(action: String, summary: String, effects: [String], before: PreviewSubject? = nil, after: PreviewSubject? = nil) {
        self.action = action
        self.summary = summary
        self.effects = effects
        self.before = before
        self.after = after
    }

    private enum CodingKeys: String, CodingKey {
        case dryRun, action, summary, effects, before, after
    }

    /// Human-readable form for the terminal.
    var text: String {
        var lines = ["Dry run: nothing was changed.", summary]
        lines.append(contentsOf: effects.map { "  - \($0)" })
        return lines.joined(separator: "\n")
    }
}

/// A record shown in a preview's `before`/`after`, encoded as the same DTO the
/// real command prints.
enum PreviewSubject: Encodable {
    case shift(ShiftDTO)
    case plannedShift(PlannedShiftDTO)
    case shiftType(ShiftTypeDTO)
    case location(LocationDTO)
    case profile(ProfileDTO)
    case changeLog(PurgeDTO)

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .shift(let dto): try container.encode(dto)
        case .plannedShift(let dto): try container.encode(dto)
        case .shiftType(let dto): try container.encode(dto)
        case .location(let dto): try container.encode(dto)
        case .profile(let dto): try container.encode(dto)
        case .changeLog(let dto): try container.encode(dto)
        }
    }
}

/// A shift that does not exist yet, so it has no event ID.
struct PlannedShiftDTO: Encodable {
    let date: String
    let shiftType: ShiftTypeDTO
    let notes: String?

    init(date: Date, shiftType: ShiftType, notes: String?) {
        self.date = OutputFormatter.dayString(date)
        self.shiftType = ShiftTypeDTO(shiftType)
        self.notes = notes
    }
}

/// The change log entries a purge would remove.
struct PurgeDTO: Encodable {
    let cutoff: String
    let entries: Int
}

// MARK: - Previews per command
//
// Pure: each takes a plan's values and returns the preview. No I/O.

extension DryRunPreview {
    private static func label(_ type: ShiftType?) -> String {
        type.map(label) ?? "shift"
    }

    private static func label(_ type: ShiftType) -> String {
        "\(type.symbol): \(type.title)"
    }

    private static func label(_ snapshot: ShiftSnapshot?) -> String {
        snapshot.map { "\($0.symbol): \($0.title)" } ?? "shift"
    }

    private static let recordsHistory = "Records the change in the change log and adds it to the undo stack (clears the redo stack)"

    private static func reasonEffect(_ reason: String?) -> [String] {
        guard let reason, !reason.isEmpty else { return [] }
        return ["Reason: \(reason)"]
    }

    private static func eventCascade(_ count: Int?, typesNoun: String = "this shift type") -> String {
        guard let count else {
            return "Calendar events using \(typesNoun) would not be updated (calendar access is not authorized)"
        }
        let noun = count == 1 ? "calendar event" : "calendar events"
        return "Updates \(count) \(noun) to match"
    }

    // MARK: schedule

    static func addShift(date: Date, type: ShiftType, notes: String?) -> DryRunPreview {
        var effects = ["Creates a calendar event for \(label(type)) (\(type.timeRangeString)) at \(type.location.name)"]
        if let notes, !notes.isEmpty { effects.append("Notes: \(notes)") }
        effects.append(recordsHistory)
        return DryRunPreview(
            action: "schedule add",
            summary: "Would add \(label(type)) on \(OutputFormatter.dayString(date)).",
            effects: effects,
            after: .plannedShift(PlannedShiftDTO(date: date, shiftType: type, notes: notes))
        )
    }

    static func editNotes(shift: ScheduledShift, notes: String) -> DryRunPreview {
        let verb = notes.isEmpty ? "clear the notes on" : "replace the notes on"
        let effect = notes.isEmpty
            ? "Clears the notes on calendar event \(shift.eventIdentifier)"
            : "Sets the notes on calendar event \(shift.eventIdentifier) to: \(notes)"
        let after = ScheduledShift(
            id: shift.id,
            eventIdentifier: shift.eventIdentifier,
            shiftType: shift.shiftType,
            date: shift.date,
            endDate: shift.endDate,
            notes: notes.isEmpty ? nil : notes,
            isSickDay: shift.isSickDay,
            reason: shift.reason
        )
        return DryRunPreview(
            action: "schedule edit",
            summary: "Would \(verb) \(label(shift.shiftType)) on \(OutputFormatter.dayString(shift.date)).",
            effects: [effect, "Not recorded in the change log and cannot be undone"],
            before: .shift(ShiftDTO(shift)),
            after: .shift(ShiftDTO(after))
        )
    }

    static func deleteShift(shift: ScheduledShift, reason: String?) -> DryRunPreview {
        DryRunPreview(
            action: "schedule delete",
            summary: "Would delete \(label(shift.shiftType)) on \(OutputFormatter.dayString(shift.date)).",
            effects: ["Deletes calendar event \(shift.eventIdentifier)", recordsHistory] + reasonEffect(reason),
            before: .shift(ShiftDTO(shift))
        )
    }

    static func editTimes(_ plan: CLIController.EditTimesPlan) -> DryRunPreview {
        let shift = plan.shift
        let retimed = plan.retimedType ?? shift.shiftType
        let after = ScheduledShift(
            id: shift.id,
            eventIdentifier: shift.eventIdentifier,
            shiftType: retimed,
            date: shift.date,
            notes: shift.notes,
            isSickDay: shift.isSickDay,
            reason: shift.reason,
            hasCustomTimes: true
        )
        let from = shift.shiftType?.timeRangeString ?? "no times"
        let to = retimed?.timeRangeString ?? "no times"
        return DryRunPreview(
            action: "schedule edit",
            summary: "Would change the times of \(label(shift.shiftType)) on \(OutputFormatter.dayString(shift.date)) from \(from) to \(to).",
            effects: ["Updates the start and end of calendar event \(shift.eventIdentifier)", recordsHistory],
            before: .shift(ShiftDTO(shift)),
            after: .shift(ShiftDTO(after))
        )
    }

    static func switchShift(shift: ScheduledShift, to newType: ShiftType, reason: String?) -> DryRunPreview {
        let after = ScheduledShift(
            id: shift.id,
            eventIdentifier: shift.eventIdentifier,
            shiftType: newType,
            date: shift.date,
            notes: shift.notes,
            isSickDay: shift.isSickDay,
            reason: shift.reason
        )
        return DryRunPreview(
            action: "schedule switch",
            summary: "Would switch \(label(shift.shiftType)) -> \(label(newType)) on \(OutputFormatter.dayString(shift.date)).",
            effects: ["Updates calendar event \(shift.eventIdentifier) to \(label(newType)) (\(newType.timeRangeString)) at \(newType.location.name)", recordsHistory] + reasonEffect(reason),
            before: .shift(ShiftDTO(shift)),
            after: .shift(ShiftDTO(after))
        )
    }

    // MARK: undo / redo

    static func historyStep(_ plan: HistoryStepPlan) -> DryRunPreview {
        let verb = plan.direction == .undo ? "undo" : "redo"
        let day = OutputFormatter.dayString(plan.entry.scheduledShiftDate)
        let effect: String
        var before: PreviewSubject?
        var after: PreviewSubject?
        switch plan.mutation {
        case .create(let date, let type):
            effect = "Creates a calendar event for \(label(type)) on \(OutputFormatter.dayString(date))"
            after = .plannedShift(PlannedShiftDTO(date: date, shiftType: type, notes: nil))
        case .update(let shift, let type):
            effect = "Updates calendar event \(shift.eventIdentifier) from \(label(shift.shiftType)) to \(label(type))"
            before = .shift(ShiftDTO(shift))
            after = .shift(ShiftDTO(ScheduledShift(
                id: shift.id,
                eventIdentifier: shift.eventIdentifier,
                shiftType: type,
                date: shift.date,
                notes: shift.notes,
                isSickDay: shift.isSickDay,
                reason: shift.reason
            )))
        case .retime(let shift, let start, let end):
            let retimed = shift.shiftType?.withTimes(from: start, to: end)
            effect = "Changes the times of calendar event \(shift.eventIdentifier) from \(shift.shiftType?.timeRangeString ?? "no times") to \(retimed?.timeRangeString ?? "no times")"
            before = .shift(ShiftDTO(shift))
            after = .shift(ShiftDTO(ScheduledShift(
                id: shift.id,
                eventIdentifier: shift.eventIdentifier,
                shiftType: retimed,
                date: shift.date,
                notes: shift.notes,
                isSickDay: shift.isSickDay,
                reason: shift.reason,
                hasCustomTimes: true
            )))
        case .delete(let shift):
            effect = "Deletes calendar event \(shift.eventIdentifier) (\(label(shift.shiftType)))"
            before = .shift(ShiftDTO(shift))
        case .move(let shift, let date):
            effect = "Moves calendar event \(shift.eventIdentifier) (\(label(shift.shiftType))) from \(OutputFormatter.dayString(shift.date)) to \(OutputFormatter.dayString(date))"
            before = .shift(ShiftDTO(shift))
            if case .success(let moved) = ShiftMove.plan(shift, to: date, among: [shift]) {
                after = .shift(ShiftDTO(moved))
            }
        }
        let stackMove = plan.direction == .undo
            ? "Moves the change from the undo stack to the redo stack"
            : "Moves the change from the redo stack to the undo stack"
        return DryRunPreview(
            action: verb,
            summary: "Would \(verb) '\(plan.entry.changeType.rawValue)' on \(day) (\(label(plan.entry.oldShiftSnapshot)) -> \(label(plan.entry.newShiftSnapshot))).",
            effects: [effect, stackMove],
            before: before,
            after: after
        )
    }

    // MARK: types

    static func addShiftType(_ type: ShiftType) -> DryRunPreview {
        DryRunPreview(
            action: "types add",
            summary: "Would add shift type '\(label(type))' (\(type.timeRangeString)) at \(type.location.name).",
            effects: ["Saves the new shift type"],
            after: .shiftType(ShiftTypeDTO(type))
        )
    }

    static func editShiftType(before: ShiftType, after: ShiftType, affectedEvents: Int?) -> DryRunPreview {
        DryRunPreview(
            action: "types edit",
            summary: "Would update shift type '\(label(before))'.",
            effects: ["Saves the shift type"] + changedFields(before, after) + [eventCascade(affectedEvents)],
            before: .shiftType(ShiftTypeDTO(before)),
            after: .shiftType(ShiftTypeDTO(after))
        )
    }

    static func deleteShiftType(_ type: ShiftType, referencingEvents: Int?) -> DryRunPreview {
        var effects = ["Deletes the shift type"]
        if let count = referencingEvents {
            if count > 0 {
                let noun = count == 1 ? "calendar event uses" : "calendar events use"
                effects.append("\(count) \(noun) this type; they stay in the calendar but would show as '(unknown type)'")
            }
        } else {
            effects.append("Calendar events using this type stay in the calendar but would show as '(unknown type)'")
        }
        return DryRunPreview(
            action: "types delete",
            summary: "Would delete shift type '\(label(type))'.",
            effects: effects,
            before: .shiftType(ShiftTypeDTO(type))
        )
    }

    /// One line per field that differs, e.g. `Title: Day Shift -> Days`.
    static func changedFields(_ before: ShiftType, _ after: ShiftType) -> [String] {
        var lines: [String] = []
        if before.title != after.title { lines.append("Title: \(before.title) -> \(after.title)") }
        if before.symbol != after.symbol { lines.append("Symbol: \(before.symbol) -> \(after.symbol)") }
        if before.shiftDescription != after.shiftDescription {
            lines.append("Description: \(before.shiftDescription) -> \(after.shiftDescription)")
        }
        if before.duration != after.duration {
            lines.append("Time: \(before.timeRangeString) -> \(after.timeRangeString)")
        }
        if before.location.id != after.location.id {
            lines.append("Location: \(before.location.name) -> \(after.location.name)")
        }
        return lines
    }

    // MARK: locations

    static func addLocation(_ location: Location) -> DryRunPreview {
        DryRunPreview(
            action: "locations add",
            summary: "Would add location '\(location.name)'.",
            effects: ["Saves the new location"],
            after: .location(LocationDTO(location))
        )
    }

    static func editLocation(_ plan: EditLocationPlan) -> DryRunPreview {
        var effects = ["Saves the location"]
        if plan.before.name != plan.after.name { effects.append("Name: \(plan.before.name) -> \(plan.after.name)") }
        if plan.before.address != plan.after.address { effects.append("Address: \(plan.before.address) -> \(plan.after.address)") }
        if !plan.dependentTypes.isEmpty {
            let noun = plan.dependentTypes.count == 1 ? "shift type" : "shift types"
            effects.append("Updates \(plan.dependentTypes.count) \(noun) that use it: \(plan.dependentTypes.map(\.title).joined(separator: ", "))")
            effects.append(eventCascade(plan.affectedEvents, typesNoun: "those shift types"))
        }
        return DryRunPreview(
            action: "locations edit",
            summary: "Would update location '\(plan.before.name)'.",
            effects: effects,
            before: .location(LocationDTO(plan.before)),
            after: .location(LocationDTO(plan.after))
        )
    }

    static func deleteLocation(_ location: Location) -> DryRunPreview {
        DryRunPreview(
            action: "locations delete",
            summary: "Would delete location '\(location.name)'.",
            effects: ["Deletes the location (no shift type uses it)"],
            before: .location(LocationDTO(location))
        )
    }

    // MARK: log / profile

    static func purgeLog(olderThanDays days: Int, cutoff: Date, entries: Int) -> DryRunPreview {
        let noun = entries == 1 ? "entry" : "entries"
        return DryRunPreview(
            action: "log purge",
            summary: "Would delete \(entries) change log \(noun) older than \(days) day(s) (before \(OutputFormatter.iso8601String(cutoff))).",
            effects: entries == 0 ? ["Nothing to delete"] : ["Deletes \(entries) change log \(noun)"],
            before: .changeLog(PurgeDTO(cutoff: OutputFormatter.iso8601String(cutoff), entries: entries))
        )
    }

    static func setProfile(before: UserProfile, after: UserProfile) -> DryRunPreview {
        var effects: [String] = []
        if before.displayName != after.displayName {
            effects.append("Display name: \(before.displayName.isEmpty ? "(not set)" : before.displayName) -> \(after.displayName)")
        }
        if before.retentionPolicy != after.retentionPolicy {
            effects.append("Retention policy: \(before.retentionPolicy.rawValue) -> \(after.retentionPolicy.rawValue)")
        }
        if before.autoPurgeEnabled != after.autoPurgeEnabled {
            effects.append("Auto-purge: \(before.autoPurgeEnabled ? "enabled" : "disabled") -> \(after.autoPurgeEnabled ? "enabled" : "disabled")")
        }
        if effects.isEmpty { effects = ["No fields change"] }
        return DryRunPreview(
            action: "profile set",
            summary: "Would update the profile.",
            effects: effects,
            before: .profile(ProfileDTO(before)),
            after: .profile(ProfileDTO(after))
        )
    }
}

// MARK: - Printing

extension DryRunPreview {
    func print(json: Bool) throws {
        if json {
            try OutputFormatter.printJSON(self)
        } else {
            Swift.print(text)
        }
    }
}
