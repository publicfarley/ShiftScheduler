import Foundation
import Testing

@testable import ShiftScheduler

/// The Schedule middleware moving a shift to another date and recording the
/// move for the change log and undo.
@MainActor
@Suite("Shift date move middleware")
struct ShiftDateMoveMiddlewareTests {

    private actor ActionRecorder {
        private(set) var actions: [AppAction] = []
        func record(_ action: AppAction) { actions.append(action) }
    }

    private static func date(_ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    private static func services(calendar: MockCalendarService, persistence: MockPersistenceService) -> ServiceContainer {
        ServiceContainer(
            calendarService: calendar,
            persistenceService: persistence,
            currentDayService: MockCurrentDayService(),
            timeChangeService: MockTimeChangeService()
        )
    }

    @Test("A successful move is saved to the calendar, logged and added to the undo stack")
    func moveIsLoggedWithUndo() async throws {
        // Given
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: ShiftTypeBuilder.nightShift(), date: Self.date(20))
        calendar.mockShifts = [shift]
        let recorder = ActionRecorder()

        // When
        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(.moveShiftDate(shift, to: Self.date(22))),
            services: Self.services(calendar: calendar, persistence: persistence),
            dispatch: { await recorder.record($0) }
        )

        // Then
        #expect(calendar.moveShiftCallCount == 1)
        #expect(calendar.lastMoveShiftData?.eventIdentifier == "e1")
        #expect(calendar.lastMoveShiftData?.date == Self.date(22))

        let entry = try #require(persistence.mockChangeLogEntries.last)
        #expect(entry.changeType == .dateChanged)
        #expect(entry.scheduledShiftDate == Self.date(20))
        #expect(entry.newScheduledShiftDate == Self.date(22))
        #expect(persistence.mockUndoStack.last?.id == entry.id)

        let actions = await recorder.actions
        #expect(actions.contains { if case .schedule(.shiftDateMoved(.success)) = $0 { return true }; return false })
    }

    @Test("A failed move logs nothing and reports the error")
    func failedMoveLogsNothing() async {
        // Given
        let calendar = MockCalendarService()
        calendar.shouldThrowError = true
        calendar.throwError = ScheduleError.overlappingShifts(date: Self.date(22), existingShifts: ["Day Shift"])
        let persistence = MockPersistenceService()
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: ShiftTypeBuilder.nightShift(), date: Self.date(20))
        calendar.mockShifts = [shift]
        let recorder = ActionRecorder()

        // When
        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(.moveShiftDate(shift, to: Self.date(22))),
            services: Self.services(calendar: calendar, persistence: persistence),
            dispatch: { await recorder.record($0) }
        )

        // Then
        #expect(persistence.mockChangeLogEntries.isEmpty)
        #expect(persistence.mockUndoStack.isEmpty)

        let actions = await recorder.actions
        #expect(actions.contains { if case .schedule(.shiftDateMoved(.failure)) = $0 { return true }; return false })

        // And the reducer surfaces the error
        let state = scheduleReducer(
            state: ScheduleState(),
            action: .shiftDateMoved(.failure(ScheduleError.overlappingShifts(date: Self.date(22), existingShifts: ["Day Shift"])))
        )
        #expect(state.currentError != nil)
    }
}
