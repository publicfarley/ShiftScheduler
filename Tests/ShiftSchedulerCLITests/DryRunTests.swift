import Testing
import Foundation
@testable import ShiftSchedulerCLI

// MARK: - Previews (pure)

@Suite("Dry-run previews")
struct DryRunPreviewTests {
    let date = Fixture.day(2026, 12, 12)

    @Test("Adding a shift names the type and day, and says history is recorded")
    func addShift() {
        let preview = DryRunPreview.addShift(date: date, type: Fixture.dayShift, notes: "Covering")
        #expect(preview.action == "schedule add")
        #expect(preview.summary == "Would add D: Day Shift on 2026-12-12.")
        #expect(preview.effects.contains("Notes: Covering"))
        #expect(preview.effects.contains { $0.hasPrefix("Records the change in the change log") })
    }

    @Test("Deleting a shift names the event and the reason")
    func deleteShift() {
        let shift = Fixture.shift("evt-1", Fixture.dayShift, on: date)
        let preview = DryRunPreview.deleteShift(shift: shift, reason: "Cancelled")
        #expect(preview.summary == "Would delete D: Day Shift on 2026-12-12.")
        #expect(preview.effects.first == "Deletes calendar event evt-1")
        #expect(preview.effects.last == "Reason: Cancelled")
    }

    @Test("Switching a shift shows both types")
    func switchShift() {
        let shift = Fixture.shift("evt-1", Fixture.dayShift, on: date)
        let preview = DryRunPreview.switchShift(shift: shift, to: Fixture.nightShift, reason: nil)
        #expect(preview.summary == "Would switch D: Day Shift -> N: Night Shift on 2026-12-12.")
        #expect(!preview.effects.contains { $0.hasPrefix("Reason:") })
    }

    @Test("Clearing notes says it cannot be undone")
    func clearNotes() {
        let shift = Fixture.shift("evt-1", Fixture.dayShift, on: date, notes: "Old")
        let preview = DryRunPreview.editNotes(shift: shift, notes: "")
        #expect(preview.summary == "Would clear the notes on D: Day Shift on 2026-12-12.")
        #expect(preview.effects.contains("Not recorded in the change log and cannot be undone"))
    }

    @Test("Undoing an add previews deleting the shift it made")
    func undoCreated() {
        let shift = Fixture.shift("evt-9", Fixture.dayShift, on: date)
        let plan = HistoryStepPlan(
            direction: .undo,
            entry: Fixture.entry(.created, on: date, new: Fixture.dayShift),
            mutation: .delete(shift: shift)
        )
        let preview = DryRunPreview.historyStep(plan)
        #expect(preview.action == "undo")
        #expect(preview.summary == "Would undo 'Created' on 2026-12-12 (shift -> D: Day Shift).")
        #expect(preview.effects == [
            "Deletes calendar event evt-9 (D: Day Shift)",
            "Moves the change from the undo stack to the redo stack"
        ])
    }

    @Test("A shift type edit lists only the fields that change, then the event count")
    func editShiftType() {
        var after = Fixture.dayShift
        after.duration = .scheduled(from: HourMinuteTime(hour: 8, minute: 0), to: HourMinuteTime(hour: 16, minute: 0))
        let preview = DryRunPreview.editShiftType(before: Fixture.dayShift, after: after, affectedEvents: 4)
        #expect(preview.effects.count == 3)
        #expect(preview.effects[1].hasPrefix("Time: "))
        #expect(preview.effects[2] == "Updates 4 calendar events to match")
    }

    @Test("Without calendar access a shift type edit says events would not be updated")
    func editShiftTypeUnauthorized() {
        var after = Fixture.dayShift
        after.title = "Days"
        let preview = DryRunPreview.editShiftType(before: Fixture.dayShift, after: after, affectedEvents: nil)
        #expect(preview.effects.contains("Title: Day Shift -> Days"))
        #expect(preview.effects.last?.contains("calendar access is not authorized") == true)
    }

    @Test("A purge with nothing old enough says so")
    func emptyPurge() {
        let preview = DryRunPreview.purgeLog(olderThanDays: 30, cutoff: date, entries: 0)
        #expect(preview.summary.hasPrefix("Would delete 0 change log entries older than 30 day(s)"))
        #expect(preview.effects == ["Nothing to delete"])
    }

    @Test("A profile change lists each changed field")
    func profile() {
        let before = UserProfile(displayName: "")
        var after = before
        after.displayName = "Alex"
        let preview = DryRunPreview.setProfile(before: before, after: after)
        #expect(preview.effects == ["Display name: (not set) -> Alex"])
    }

    @Test("Text output starts by saying nothing was changed")
    func text() {
        let preview = DryRunPreview(action: "x", summary: "Would x.", effects: ["One"])
        #expect(preview.text == "Dry run: nothing was changed.\nWould x.\n  - One")
    }

    @Test("JSON marks the output as a dry run and leaves out absent sides")
    func json() throws {
        let preview = DryRunPreview.addShift(date: date, type: Fixture.dayShift, notes: nil)
        let data = try JSONEncoder().encode(preview)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["dryRun"] as? Bool == true)
        #expect(object["action"] as? String == "schedule add")
        #expect(object["before"] == nil)
        let after = try #require(object["after"] as? [String: Any])
        #expect(after["date"] as? String == "2026-12-12")
        #expect(after["eventId"] == nil)
    }
}

// MARK: - Counts (pure)

@Suite("Dry-run counts")
struct DryRunCountTests {
    @Test("A purge counts only entries strictly older than the cutoff")
    func purgeCount() {
        let cutoff = Fixture.day(2026, 11, 1)
        let entries = [
            Fixture.entry(.created, on: cutoff, at: Fixture.day(2026, 10, 1)),
            Fixture.entry(.created, on: cutoff, at: cutoff),
            Fixture.entry(.created, on: cutoff, at: Fixture.day(2026, 11, 2))
        ]
        #expect(ChangeLogPurge.count(in: entries, olderThan: cutoff) == 1)
    }

    @Test("Only shifts of the given types count as affected")
    func affectedEvents() {
        let date = Fixture.day(2026, 12, 1)
        let shifts = [
            Fixture.shift("a", Fixture.dayShift, on: date),
            Fixture.shift("b", Fixture.nightShift, on: date),
            Fixture.shift("c", Fixture.dayShift, on: date),
            ScheduledShift(eventIdentifier: "d", shiftType: nil, date: date)
        ]
        #expect(ShiftCascade.affectedEventCount(in: shifts, typeIds: [Fixture.dayShift.id]) == 2)
    }
}

// MARK: - Planning writes nothing

@Suite("Dry-run planning")
struct DryRunPlanningTests {
    let date = Fixture.day(2026, 12, 12)

    private func controller(
        calendar: FakeCalendar,
        persistence: FakePersistence
    ) -> CLIController {
        CLIController(
            persistence: persistence,
            calendar: calendar,
            currentDay: CurrentDayService(),
            now: { Fixture.day(2026, 12, 8) }
        )
    }

    @Test("Planning an add resolves the type by symbol and writes nothing")
    func planAdd() async throws {
        let calendar = FakeCalendar()
        let persistence = FakePersistence(shiftTypes: [Fixture.dayShift])
        let plan = try await controller(calendar: calendar, persistence: persistence)
            .planAddShift(date: date, typeReference: "D", notes: nil)
        #expect(plan.shiftType.id == Fixture.dayShift.id)
        #expect(await calendar.writes.isEmpty)
        #expect(await persistence.writes.isEmpty)
    }

    @Test("Planning an add still fails when the calendar is not authorized")
    func planAddUnauthorized() async {
        let cli = controller(calendar: FakeCalendar(authorized: false), persistence: FakePersistence(shiftTypes: [Fixture.dayShift]))
        await #expect(throws: CLIError.self) {
            try await cli.planAddShift(date: date, typeReference: "D", notes: nil)
        }
    }

    @Test("Planning a delete of an unknown event fails and writes nothing")
    func planDeleteUnknown() async {
        let calendar = FakeCalendar(shifts: [Fixture.shift("evt-1", Fixture.dayShift, on: date)])
        let cli = controller(calendar: calendar, persistence: FakePersistence())
        await #expect(throws: CLIError.self) {
            try await cli.planDeleteShift(eventIdentifier: "missing", reason: nil)
        }
        #expect(await calendar.writes.isEmpty)
    }

    @Test("Planning a switch to the same type fails")
    func planSwitchSameType() async {
        let calendar = FakeCalendar(shifts: [Fixture.shift("evt-1", Fixture.dayShift, on: date)])
        let cli = controller(calendar: calendar, persistence: FakePersistence(shiftTypes: [Fixture.dayShift]))
        await #expect(throws: CLIError.self) {
            try await cli.planSwitchShift(eventIdentifier: "evt-1", toTypeReference: "D", reason: nil)
        }
    }

    @Test("Planning an undo of an add finds the shift to delete and writes nothing")
    func planUndo() async throws {
        let shift = Fixture.shift("evt-1", Fixture.dayShift, on: date)
        let calendar = FakeCalendar(shifts: [shift])
        let persistence = FakePersistence(
            shiftTypes: [Fixture.dayShift],
            undoStack: [Fixture.entry(.created, on: date, new: Fixture.dayShift)]
        )
        let plan = try await controller(calendar: calendar, persistence: persistence).planUndo()
        guard case .delete(let target) = plan.mutation else {
            Issue.record("Expected a delete, got \(plan.mutation)")
            return
        }
        #expect(target.eventIdentifier == "evt-1")
        #expect(await calendar.writes.isEmpty)
        #expect(await persistence.writes.isEmpty)
    }

    @Test("Planning an undo with an empty stack fails")
    func planUndoEmpty() async {
        let cli = controller(calendar: FakeCalendar(), persistence: FakePersistence())
        await #expect(throws: CLIError.self) { try await cli.planUndo() }
    }

    @Test("Planning a delete of a location in use fails")
    func planDeleteLocationInUse() async {
        let persistence = FakePersistence(shiftTypes: [Fixture.dayShift], locations: [Fixture.hospital])
        let cli = controller(calendar: FakeCalendar(), persistence: persistence)
        await #expect(throws: CLIError.self) { try await cli.planDeleteLocation("Work") }
        #expect(await persistence.writes.isEmpty)
    }

    @Test("Planning a location edit counts dependent types and their events, and writes nothing")
    func planEditLocation() async throws {
        let calendar = FakeCalendar(shifts: [
            Fixture.shift("a", Fixture.dayShift, on: date),
            Fixture.shift("b", Fixture.nightShift, on: date)
        ])
        let persistence = FakePersistence(shiftTypes: [Fixture.dayShift, Fixture.nightShift], locations: [Fixture.hospital, Fixture.clinic])
        let plan = try await controller(calendar: calendar, persistence: persistence)
            .planEditLocation("Work", name: "General", address: nil)
        #expect(plan.after.name == "General")
        #expect(plan.after.address == Fixture.hospital.address)
        #expect(plan.dependentTypes.count == 2)
        #expect(plan.affectedEvents == 2)
        #expect(await calendar.writes.isEmpty)
        #expect(await persistence.writes.isEmpty)
    }

    @Test("Without calendar access the event count is unknown rather than zero")
    func eventCountUnauthorized() async {
        let cli = controller(calendar: FakeCalendar(authorized: false), persistence: FakePersistence())
        #expect(await cli.eventCount(usingTypes: [Fixture.dayShift.id]) == nil)
    }

    // The real path still writes once the plan is applied.

    @Test("Applying an add plan creates the event and records it for undo")
    func applyAdd() async throws {
        let calendar = FakeCalendar()
        let persistence = FakePersistence(shiftTypes: [Fixture.dayShift])
        let cli = controller(calendar: calendar, persistence: persistence)
        let plan = try await cli.planAddShift(date: date, typeReference: "D", notes: nil)
        _ = try await cli.addShift(plan)
        #expect(await calendar.writes == ["createShiftEvent"])
        #expect(await persistence.writes == ["addChangeLogEntry", "saveUndoRedoStacks"])
        #expect(await persistence.undoStack.last?.timestamp == Fixture.day(2026, 12, 8))
    }

    @Test("Applying an undo plan refuses when the stack changed after planning")
    func applyUndoStale() async throws {
        let shift = Fixture.shift("evt-1", Fixture.dayShift, on: date)
        let persistence = FakePersistence(
            shiftTypes: [Fixture.dayShift],
            undoStack: [Fixture.entry(.created, on: date, new: Fixture.dayShift)]
        )
        let calendar = FakeCalendar(shifts: [shift])
        let cli = controller(calendar: calendar, persistence: persistence)
        let plan = try await cli.planUndo()
        try await persistence.saveUndoRedoStacks(undo: [], redo: [])
        await #expect(throws: CLIError.self) { try await cli.perform(plan) }
        #expect(await calendar.writes.isEmpty)
    }
}
