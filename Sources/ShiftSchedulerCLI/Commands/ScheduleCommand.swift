import Foundation
import ArgumentParser

struct ScheduleCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "schedule",
        abstract: "View and modify scheduled shifts in the calendar.",
        subcommands: [List.self, Add.self, Edit.self, Delete.self, Switch.self],
        defaultSubcommand: List.self
    )

    // MARK: - list

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list",
            abstract: "List scheduled shifts (defaults to the current month).",
            discussion: """
                Dates accept YYYY-MM-DD, today, tomorrow, yesterday, +3d, -1w.
                --to is inclusive.

                --weekday keeps only shifts that start on the given weekday(s), such
                as sat or saturday. Repeat the option or separate names with commas.

                EXAMPLES:
                  shift-scheduler schedule list
                  shift-scheduler schedule list --from today --to +14d
                  shift-scheduler schedule list --from 2026-07-01 --to 2026-07-31 --json
                  shift-scheduler schedule list --from today --to +60d --weekday sat --json
                """
        )

        @Option(help: "Start date of the range.")
        var from: String?

        @Option(help: "End date of the range (inclusive).")
        var to: String?

        @Option(
            name: .long,
            help: "Only shifts starting on this weekday (sat, saturday, ...). Repeat or comma-separate for several."
        )
        var weekday: [String] = []

        @OptionGroup var options: GlobalOptions

        func run() async throws {
            try await CLIRuntime.run(json: options.json) {
                let controller = options.makeController()
                let weekdays = try WeekdayFilter.parse(weekday)

                let today = controller.currentDay.getTodayDate()
                let startDate = try from.map { try DateParsing.parseDate($0) }
                    ?? controller.currentDay.getStartOfMonth(for: today)
                let endInclusive = try to.map { try DateParsing.parseDate($0) }
                    ?? controller.currentDay.getEndOfMonth(for: today)
                guard endInclusive >= startDate else {
                    throw CLIError.invalidOperation("--to (\(OutputFormatter.dayString(endInclusive))) is before --from (\(OutputFormatter.dayString(startDate)))")
                }
                try await controller.requireCalendarAuthorization()
                let endExclusive = Calendar.current.date(byAdding: .day, value: 1, to: endInclusive) ?? endInclusive

                let load = try await controller.loadShiftsResolvingTypes(from: startDate, to: endExclusive)
                let shifts = WeekdayFilter.apply(load.shifts, weekdays: weekdays)
                controller.reportNotices(for: load)
                if options.json {
                    try OutputFormatter.printJSON(shifts.map(ShiftDTO.init))
                } else if shifts.isEmpty {
                    print("No shifts between \(OutputFormatter.dayString(startDate)) and \(OutputFormatter.dayString(endInclusive)).")
                } else {
                    print(OutputFormatter.shiftTable(shifts))
                }
            }
        }
    }

    // MARK: - add

    struct Add: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "add",
            abstract: "Add a shift to the calendar and record it in the change log.",
            discussion: """
                EXAMPLES:
                  shift-scheduler schedule add --date tomorrow --type "Day Shift"
                  shift-scheduler schedule add --date 2026-07-15 --type D --notes "Covering for Sam"
                  shift-scheduler schedule add --date tomorrow --type D --dry-run
                  shift-scheduler schedule add --date friday --type Project --start 09:30 --end 14:00 --notes "Alpha"

                A shift type with times set per shift (such as Project) needs
                --start and --end. An end earlier than the start ends the next day.
                """
        )

        @Option(help: "Date of the shift (YYYY-MM-DD, today, tomorrow, +3d, ...).")
        var date: String

        @Option(help: "Shift type to schedule (UUID, title, or symbol).")
        var type: String

        @Option(help: "Optional notes to attach to the shift.")
        var notes: String?

        @Option(help: "Start time (24-hour HH:MM). Only for a shift type with times set per shift.")
        var start: String?

        @Option(help: "End time (24-hour HH:MM). Only for a shift type with times set per shift.")
        var end: String?

        @OptionGroup var preview: DryRunOption
        @OptionGroup var options: GlobalOptions

        func run() async throws {
            try await CLIRuntime.run(json: options.json) {
                let controller = options.makeController()
                let shiftDate = try DateParsing.parseDate(date)
                let plan = try await controller.planAddShift(
                    date: shiftDate,
                    typeReference: type,
                    notes: notes,
                    start: try start.map(DateParsing.parseTime),
                    end: try end.map(DateParsing.parseTime)
                )
                if preview.dryRun {
                    try DryRunPreview.addShift(date: plan.date, type: plan.shiftType, notes: plan.notes).print(json: options.json)
                    return
                }
                let shift = try await controller.addShift(plan)
                if options.json {
                    try OutputFormatter.printJSON(ShiftDTO(shift))
                } else {
                    let title = shift.shiftType.map { "\($0.symbol): \($0.title)" } ?? "shift"
                    print("Added \(title) on \(OutputFormatter.dayString(shift.date)).")
                    print("Event ID: \(shift.eventIdentifier)")
                }
            }
        }
    }

    // MARK: - edit

    struct Edit: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "edit",
            abstract: "Edit a scheduled shift's notes, or a Project shift's times.",
            discussion: """
                --notes replaces the shift's notes. Pass an empty string to clear them.
                --start and --end change the times of a shift whose type has times
                set per shift (such as Project); the change is recorded in the
                change log and can be undone. To change the shift type, use
                'schedule switch'.

                EXAMPLES:
                  shift-scheduler schedule edit --event-id <ID> --notes "Trade with Alex"
                  shift-scheduler schedule edit --event-id <ID> --notes ""
                  shift-scheduler schedule edit --event-id <ID> --notes "Trade with Alex" --dry-run
                  shift-scheduler schedule edit --event-id <ID> --start 10:00 --end 15:30
                """
        )

        @Option(name: .customLong("event-id"), help: "EventKit event identifier of the shift (see 'schedule list').")
        var eventId: String

        @Option(help: "New notes for the shift (replaces existing notes; empty string clears).")
        var notes: String?

        @Option(help: "New start time (24-hour HH:MM). Only for a shift type with times set per shift.")
        var start: String?

        @Option(help: "New end time (24-hour HH:MM). Only for a shift type with times set per shift.")
        var end: String?

        @OptionGroup var preview: DryRunOption
        @OptionGroup var options: GlobalOptions

        func validate() throws {
            if (start == nil) != (end == nil) {
                throw ValidationError("Provide both --start and --end to change times.")
            }
            if notes == nil && start == nil {
                throw ValidationError("Nothing to change. Provide --notes, or --start and --end.")
            }
            if notes != nil && start != nil {
                throw ValidationError("Change notes and times in separate commands.")
            }
        }

        func run() async throws {
            try await CLIRuntime.run(json: options.json) {
                let controller = options.makeController()
                if let start, let end {
                    let plan = try await controller.planUpdateShiftTimes(
                        eventIdentifier: eventId,
                        start: try DateParsing.parseTime(start),
                        end: try DateParsing.parseTime(end)
                    )
                    if preview.dryRun {
                        try DryRunPreview.editTimes(plan).print(json: options.json)
                        return
                    }
                    try await controller.updateShiftTimes(plan)
                    if options.json {
                        let updated = try await controller.findShift(eventIdentifier: eventId)
                        try OutputFormatter.printJSON(ShiftDTO(updated))
                    } else {
                        print("Updated times to \(plan.retimedType?.timeRangeString ?? "\(start)-\(end)").")
                    }
                    return
                }
                let newNotes = notes ?? ""
                let plan = try await controller.planUpdateShiftNotes(eventIdentifier: eventId, notes: newNotes)
                if preview.dryRun {
                    try DryRunPreview.editNotes(shift: plan.shift, notes: plan.notes).print(json: options.json)
                    return
                }
                try await controller.updateShiftNotes(plan)
                if options.json {
                    try OutputFormatter.printJSON(["eventId": eventId, "notes": newNotes])
                } else {
                    print(newNotes.isEmpty ? "Cleared notes." : "Updated notes.")
                }
            }
        }
    }

    // MARK: - delete

    struct Delete: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "delete",
            abstract: "Delete a shift from the calendar and record it in the change log.",
            discussion: """
                Prompts for confirmation; pass --force to skip (required when no
                interactive terminal is available). --dry-run shows what would be
                deleted without prompting.

                EXAMPLES:
                  shift-scheduler schedule delete --event-id <ID>
                  shift-scheduler schedule delete --event-id <ID> --force --reason "Shift cancelled"
                  shift-scheduler schedule delete --event-id <ID> --dry-run
                """
        )

        @Option(name: .customLong("event-id"), help: "EventKit event identifier of the shift (see 'schedule list').")
        var eventId: String

        @Option(help: "Optional reason recorded in the change log.")
        var reason: String?

        @Flag(help: "Skip the confirmation prompt.")
        var force = false

        @OptionGroup var preview: DryRunOption
        @OptionGroup var options: GlobalOptions

        func run() async throws {
            try await CLIRuntime.run(json: options.json) {
                let controller = options.makeController()
                let plan = try await controller.planDeleteShift(eventIdentifier: eventId, reason: reason)
                if preview.dryRun {
                    try DryRunPreview.deleteShift(shift: plan.shift, reason: plan.reason).print(json: options.json)
                    return
                }
                let title = plan.shift.shiftType.map { "\($0.symbol): \($0.title)" } ?? "shift"
                try CLIRuntime.confirm(
                    "Delete \(title) on \(OutputFormatter.dayString(plan.shift.date))?",
                    force: force
                )
                let deleted = try await controller.deleteShift(plan)
                if options.json {
                    try OutputFormatter.printJSON(ShiftDTO(deleted))
                } else {
                    print("Deleted \(title) on \(OutputFormatter.dayString(deleted.date)).")
                }
            }
        }
    }

    // MARK: - switch

    struct Switch: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "switch",
            abstract: "Switch a scheduled shift to a different shift type.",
            discussion: """
                Records the switch in the change log with before/after snapshots,
                so it can be undone with 'shift-scheduler undo'.

                EXAMPLES:
                  shift-scheduler schedule switch --event-id <ID> --to "Night Shift"
                  shift-scheduler schedule switch --event-id <ID> --to N --reason "Traded with Alex"
                  shift-scheduler schedule switch --event-id <ID> --to N --dry-run
                  shift-scheduler schedule switch --event-id <ID> --to Project --start 08:00 --end 12:00

                Switching to a shift type with times set per shift (such as
                Project) needs --start and --end.
                """
        )

        @Option(name: .customLong("event-id"), help: "EventKit event identifier of the shift (see 'schedule list').")
        var eventId: String

        @Option(help: "New shift type (UUID, title, or symbol).")
        var to: String

        @Option(help: "Optional reason recorded in the change log.")
        var reason: String?

        @Option(help: "Start time (24-hour HH:MM). Only when switching to a shift type with times set per shift.")
        var start: String?

        @Option(help: "End time (24-hour HH:MM). Only when switching to a shift type with times set per shift.")
        var end: String?

        @OptionGroup var preview: DryRunOption
        @OptionGroup var options: GlobalOptions

        func run() async throws {
            try await CLIRuntime.run(json: options.json) {
                let controller = options.makeController()
                let plan = try await controller.planSwitchShift(
                    eventIdentifier: eventId,
                    toTypeReference: to,
                    reason: reason,
                    start: try start.map(DateParsing.parseTime),
                    end: try end.map(DateParsing.parseTime)
                )
                if preview.dryRun {
                    try DryRunPreview.switchShift(shift: plan.shift, to: plan.newType, reason: plan.reason).print(json: options.json)
                    return
                }
                try await controller.switchShift(plan)
                let shift = plan.shift
                let newType = plan.newType
                if options.json {
                    let updated = try await controller.findShift(eventIdentifier: eventId)
                    try OutputFormatter.printJSON(ShiftDTO(updated))
                } else {
                    let fromTitle = shift.shiftType.map { "\($0.symbol): \($0.title)" } ?? "(unknown)"
                    print("Switched \(fromTitle) -> \(newType.symbol): \(newType.title) on \(OutputFormatter.dayString(shift.date)).")
                }
            }
        }
    }
}
