import Testing
import Foundation
@testable import ShiftSchedulerCLI

/// The CLI side of Project shifts: types whose times are picked per shift.
@Suite("Project shifts in the CLI")
struct ProjectShiftCLITests {
    let date = Fixture.day(2026, 12, 18)

    private func time(_ hour: Int, _ minute: Int = 0) -> HourMinuteTime {
        HourMinuteTime(hour: hour, minute: minute)
    }

    private func controller(calendar: FakeCalendar, persistence: FakePersistence) -> CLIController {
        CLIController(
            persistence: persistence,
            calendar: calendar,
            currentDay: CurrentDayService(),
            now: { Fixture.day(2026, 12, 17) }
        )
    }

    @Test("Adding a Project shift needs --start and --end, and gives the shift those times")
    func addProject() async throws {
        let cli = controller(calendar: FakeCalendar(), persistence: FakePersistence(shiftTypes: [Fixture.project]))

        await #expect(throws: CLIError.self) {
            try await cli.planAddShift(date: date, typeReference: "Project", notes: nil)
        }

        let plan = try await cli.planAddShift(date: date, typeReference: "Project", notes: "Alpha", start: time(22), end: time(2))
        #expect(plan.shiftType.duration == .scheduled(from: time(22), to: time(2)))
        #expect(plan.shiftType.id == Fixture.project.id)
    }

    @Test("A fixed-time type refuses --start and --end")
    func fixedTypeRefusesTimes() async {
        let cli = controller(calendar: FakeCalendar(), persistence: FakePersistence(shiftTypes: [Fixture.dayShift]))
        await #expect(throws: CLIError.self) {
            try await cli.planAddShift(date: date, typeReference: "D", notes: nil, start: time(8), end: time(9))
        }
    }

    @Test("Changing a Project shift's times records a Times Changed entry for undo")
    func editTimes() async throws {
        let shift = ScheduledShift(
            eventIdentifier: "evt-p",
            shiftType: Fixture.project.withTimes(from: time(9), to: time(12)),
            date: date,
            notes: "Alpha",
            hasCustomTimes: true
        )
        let calendar = FakeCalendar(shifts: [shift])
        let persistence = FakePersistence(shiftTypes: [Fixture.project])
        let cli = controller(calendar: calendar, persistence: persistence)

        let plan = try await cli.planUpdateShiftTimes(eventIdentifier: "evt-p", start: time(9), end: time(15))
        #expect(await calendar.writes.isEmpty)
        #expect(DryRunPreview.editTimes(plan).effects.contains { $0.hasPrefix("Records the change in the change log") })

        try await cli.updateShiftTimes(plan)

        #expect(await calendar.writes == ["updateShiftTimes evt-p"])
        let entry = try #require(await persistence.undoStack.last)
        #expect(entry.changeType == .timesChanged)
        #expect(entry.oldShiftSnapshot?.duration == .scheduled(from: time(9), to: time(12)))
        #expect(entry.newShiftSnapshot?.duration == .scheduled(from: time(9), to: time(15)))
    }

    @Test("Only a Project shift's times can be changed")
    func editTimesFixedShift() async {
        let calendar = FakeCalendar(shifts: [Fixture.shift("evt-d", Fixture.dayShift, on: date)])
        let cli = controller(calendar: calendar, persistence: FakePersistence(shiftTypes: [Fixture.dayShift]))
        await #expect(throws: CLIError.self) {
            try await cli.planUpdateShiftTimes(eventIdentifier: "evt-d", start: time(8), end: time(9))
        }
    }

    @Test("Undoing a time change puts the old times back")
    func undoTimesChange() async throws {
        let after = Fixture.project.withTimes(from: time(9), to: time(15))
        let shift = ScheduledShift(eventIdentifier: "evt-p", shiftType: after, date: date, hasCustomTimes: true)
        let entry = ChangeLogEntry(
            timestamp: date,
            userId: UUID(),
            userDisplayName: "Tester",
            changeType: .timesChanged,
            scheduledShiftDate: date,
            oldShiftSnapshot: ShiftSnapshot(from: Fixture.project.withTimes(from: time(9), to: time(12))),
            newShiftSnapshot: ShiftSnapshot(from: after)
        )
        let calendar = FakeCalendar(shifts: [shift])
        let persistence = FakePersistence(shiftTypes: [Fixture.project], undoStack: [entry])
        let cli = controller(calendar: calendar, persistence: persistence)

        let plan = try await cli.planUndo()
        guard case .retime(let target, let start, let end) = plan.mutation else {
            Issue.record("Expected a retime, got \(plan.mutation)")
            return
        }
        #expect(target.eventIdentifier == "evt-p")
        #expect(start == time(9))
        #expect(end == time(12))

        _ = try await cli.perform(plan)
        #expect(await calendar.writes == ["updateShiftTimes evt-p"])
        #expect(await persistence.redoStack.last?.id == entry.id)
    }

    @Test("types list JSON marks a Project type")
    func dtoMarksProject() {
        #expect(ShiftTypeDTO(Fixture.project).timesSetPerShift)
        #expect(!ShiftTypeDTO(Fixture.dayShift).timesSetPerShift)
    }
}
