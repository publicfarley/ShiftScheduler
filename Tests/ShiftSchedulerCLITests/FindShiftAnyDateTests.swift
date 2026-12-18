import Testing
import Foundation
@testable import ShiftSchedulerCLI

// Commands that act on one shift used to search only the six months either side
// of today, so older shifts could not be switched, edited or deleted, and the
// type delete preview undercounted. Today is 2026-12-08 in these tests.

@Suite("Finding shifts of any date")
struct FindShiftAnyDateTests {
    let today = Fixture.day(2026, 12, 8)
    let oldShift = Fixture.shift("evt-old", Fixture.dayShift, on: Fixture.day(2026, 1, 25))
    let recentShift = Fixture.shift("evt-recent", Fixture.dayShift, on: Fixture.day(2026, 12, 15))

    /// A calendar whose six-month window leaves out `oldShift`.
    private func calendar() -> FakeCalendar {
        FakeCalendar(
            shifts: [oldShift, recentShift],
            extendedRange: Fixture.day(2026, 6, 8)..<Fixture.day(2027, 6, 8)
        )
    }

    private func controller(_ calendar: FakeCalendar) -> CLIController {
        CLIController(
            persistence: FakePersistence(shiftTypes: [Fixture.dayShift, Fixture.nightShift]),
            calendar: calendar,
            currentDay: CurrentDayService(),
            now: { [today] in today }
        )
    }

    @Test("A switch finds a shift outside the six-month window")
    func switchFindsOldShift() async throws {
        let plan = try await controller(calendar())
            .planSwitchShift(eventIdentifier: "evt-old", toTypeReference: "N", reason: nil)

        #expect(plan.shift.eventIdentifier == "evt-old")
    }

    @Test("A delete finds a shift outside the six-month window")
    func deleteFindsOldShift() async throws {
        let plan = try await controller(calendar())
            .planDeleteShift(eventIdentifier: "evt-old", reason: nil)

        #expect(plan.shift.eventIdentifier == "evt-old")
    }

    @Test("An unknown event ID still fails")
    func unknownIdFails() async {
        await #expect {
            _ = try await controller(calendar())
                .planSwitchShift(eventIdentifier: "evt-missing", toTypeReference: "N", reason: nil)
        } throws: { error in
            (error as? CLIError)?.message == "No scheduled shift found with event ID 'evt-missing'"
        }
    }

    @Test("The type delete preview counts shifts across the whole history")
    func deletePreviewCountsAllHistory() async throws {
        let plan = try await controller(calendar()).planDeleteShiftType("D")

        #expect(plan.type.id == Fixture.dayShift.id)
        #expect(plan.referencingEvents == 2)
    }

    @Test("A shift on the boundary between two yearly searches is counted once")
    func boundaryShiftCountedOnce() async throws {
        // Today at 10:00, so the yearly search windows meet at 10:00 on 2025-12-08,
        // part way through that day's all-day shift
        let now = Fixture.day(2026, 12, 8).addingTimeInterval(10 * 3600)
        let calendar = FakeCalendar(
            shifts: [Fixture.shift("evt-boundary", Fixture.dayShift, on: Fixture.day(2025, 12, 8))],
            matchesAllDayByOverlap: true
        )
        let controller = CLIController(
            persistence: FakePersistence(shiftTypes: [Fixture.dayShift]),
            calendar: calendar,
            currentDay: CurrentDayService(),
            now: { now }
        )

        let plan = try await controller.planDeleteShiftType("D")

        #expect(plan.referencingEvents == 1)
    }

    @Test("The type edit preview still counts only the window an edit updates")
    func editPreviewCountsWindow() async {
        let count = await controller(calendar()).eventCount(usingTypes: [Fixture.dayShift.id])

        #expect(count == 1)
    }
}
