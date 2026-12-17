import Foundation

/// Pure, compact text forms of app data for the assistant's tool output and
/// confirmation messages. Short lines keep the on-device model's 4096-token
/// context free for the conversation.
nonisolated enum AssistantFormatting {
    /// "Night (N) 19:00–07:00 at General", one per line.
    static func shiftTypes(_ types: [ShiftType]) -> String {
        guard !types.isEmpty else { return "No shift types are set up yet." }
        return types
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { type in
                var line = "\(type.title) (\(type.symbol)) \(ScheduleDigest.hours(type.duration))"
                if !type.location.name.isEmpty { line += " at \(type.location.name)" }
                return line
            }
            .joined(separator: "\n")
    }

    /// Newest first: "Fri, Dec 4, 2026: Switched Night → Day by Farley (swapped with Sam)".
    static func changeLog(_ entries: [ChangeLogEntry], limit: Int, calendar: Calendar, locale: Locale) -> String {
        let newest = entries.sorted { $0.timestamp > $1.timestamp }.prefix(max(0, limit))
        guard !newest.isEmpty else { return "The change log is empty." }
        return newest.map { entry in
            let day = ScheduleDigest.dayLabel(entry.scheduledShiftDate, calendar: calendar, locale: locale)
            var line = "\(day): \(entry.changeType.rawValue) \(shiftChange(entry))"
            if !entry.userDisplayName.isEmpty { line += " by \(entry.userDisplayName)" }
            if let reason = entry.reason, !reason.isEmpty { line += " (\(reason))" }
            return line
        }
        .joined(separator: "\n")
    }

    /// "Night → Day", or for a time change "Project 09:00–17:00 → 10:00–18:00".
    private static func shiftChange(_ entry: ChangeLogEntry) -> String {
        if case .timesChanged = entry.changeType, let old = entry.oldShiftSnapshot, let new = entry.newShiftSnapshot {
            return "\(new.title) \(ScheduleDigest.hours(old.duration)) → \(ScheduleDigest.hours(new.duration))"
        }
        return shiftChange(old: entry.oldShiftSnapshot?.title, new: entry.newShiftSnapshot?.title)
    }

    private static func shiftChange(old: String?, new: String?) -> String {
        switch (old, new) {
        case let (old?, new?): "\(old) → \(new)"
        case let (old?, nil): old
        case let (nil, new?): new
        case (nil, nil): "shift"
        }
    }

    /// One sentence describing a pending change, for the model and the
    /// confirmation card's accessibility label.
    static func describe(_ change: PendingChange, calendar: Calendar, locale: Locale) -> String {
        let day = { (date: Date) in ScheduleDigest.dayLabel(date, calendar: calendar, locale: locale) }
        switch change {
        case .add(let date, let type, _):
            return "Add \(type.title) on \(day(date))"
        case .switchType(let shift, let type, _):
            return "Switch \(day(shift.date)) from \(shift.shiftType?.title ?? "Unknown shift") to \(type.title)"
        case .delete(let shift, _):
            return "Delete \(shift.shiftType?.title ?? "the shift") on \(day(shift.date))"
        case .undo(let entry):
            return "Undo: \(entry.changeType.rawValue) \(shiftChange(entry)) on \(day(entry.scheduledShiftDate))"
        case .redo(let entry):
            return "Redo: \(entry.changeType.rawValue) \(shiftChange(entry)) on \(day(entry.scheduledShiftDate))"
        }
    }
}

/// What the confirmation card shows for a pending change. Pure, so the view
/// only lays it out.
struct PendingChangeSummary: Equatable {
    struct Side: Equatable {
        let symbol: String
        let title: String
    }

    let heading: String
    let dayLabel: String
    let from: Side?
    let to: Side?
    let reason: String?
    let isDestructive: Bool

    init(_ change: PendingChange, calendar: Calendar, locale: Locale) {
        func day(_ date: Date) -> String { ScheduleDigest.dayLabel(date, calendar: calendar, locale: locale) }
        func side(_ type: ShiftType?) -> Side? { type.map { Side(symbol: $0.symbol, title: $0.title) } }
        func side(_ snapshot: ShiftSnapshot?) -> Side? { snapshot.map { Side(symbol: $0.symbol, title: $0.title) } }

        switch change {
        case .add(let date, let type, let notes):
            self.init(heading: "Add shift", dayLabel: day(date), from: nil, to: side(type), reason: notes, isDestructive: false)
        case .switchType(let shift, let type, let reason):
            self.init(heading: "Switch shift", dayLabel: day(shift.date), from: side(shift.shiftType), to: side(type), reason: reason, isDestructive: false)
        case .delete(let shift, let reason):
            self.init(heading: "Delete shift", dayLabel: day(shift.date), from: side(shift.shiftType), to: nil, reason: reason, isDestructive: true)
        case .undo(let entry):
            self.init(heading: "Undo \(entry.changeType.rawValue.lowercased())", dayLabel: day(entry.scheduledShiftDate),
                      from: side(entry.newShiftSnapshot), to: side(entry.oldShiftSnapshot), reason: nil, isDestructive: false)
        case .redo(let entry):
            self.init(heading: "Redo \(entry.changeType.rawValue.lowercased())", dayLabel: day(entry.scheduledShiftDate),
                      from: side(entry.oldShiftSnapshot), to: side(entry.newShiftSnapshot), reason: nil, isDestructive: false)
        }
    }

    init(heading: String, dayLabel: String, from: Side?, to: Side?, reason: String?, isDestructive: Bool) {
        self.heading = heading
        self.dayLabel = dayLabel
        self.from = from
        self.to = to
        self.reason = reason.flatMap { $0.isEmpty ? nil : $0 }
        self.isDestructive = isDestructive
    }
}
