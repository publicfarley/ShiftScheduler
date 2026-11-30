import Foundation
import Testing

@testable import ShiftScheduler

// MARK: - Schedule Shift Editing Tests

/// Tests for editing a shift's notes and sick status from the Schedule tab
@MainActor
@Suite("Schedule Shift Editing")
struct ScheduleShiftEditingTests {

    // MARK: - Reducer

    @Test("updateShiftNotes starts loading")
    func updateShiftNotesStartsLoading() {
        let shift = ScheduledShiftBuilder().build()

        let newState = scheduleReducer(state: ScheduleState(), action: .updateShiftNotes(shift, notes: "Bring badge"))

        #expect(newState.isLoading == true)
    }

    @Test("shiftNotesUpdated success stops loading and shows toast")
    func shiftNotesUpdatedSuccessShowsToast() {
        var state = ScheduleState()
        state.isLoading = true

        let newState = scheduleReducer(state: state, action: .shiftNotesUpdated(.success(())))

        #expect(newState.isLoading == false)
        #expect(newState.showSuccessToast == true)
        #expect(newState.successMessage == "Notes updated")
    }

    @Test("shiftNotesUpdated failure stops loading and sets error")
    func shiftNotesUpdatedFailureSetsError() {
        var state = ScheduleState()
        state.isLoading = true

        let error = NSError(domain: "Test", code: -1)
        let newState = scheduleReducer(state: state, action: .shiftNotesUpdated(.failure(error)))

        #expect(newState.isLoading == false)
        #expect(newState.currentError != nil)
    }

    @Test("shiftsLoadedAroundMonth refreshes the shift shown in Shift Details")
    func shiftsLoadedAroundMonthRefreshesSelectedShift() {
        let shiftId = UUID()
        let original = ScheduledShiftBuilder(id: shiftId, notes: nil).build()
        let updated = ScheduledShiftBuilder(id: shiftId, notes: "Updated notes", isSickDay: true).build()

        var state = ScheduleState()
        state.selectedShiftId = shiftId
        state.selectedShiftForDetail = original

        let rangeStart = Date(timeIntervalSince1970: 1_790_000_000)
        let rangeEnd = Date(timeIntervalSince1970: 1_800_000_000)
        let newState = scheduleReducer(
            state: state,
            action: .shiftsLoadedAroundMonth(.success((shifts: [updated], rangeStart: rangeStart, rangeEnd: rangeEnd)))
        )

        #expect(newState.selectedShiftForDetail?.notes == "Updated notes")
        #expect(newState.selectedShiftForDetail?.isSickDay == true)
    }

    // MARK: - Middleware

    @Test("updateShiftNotes saves notes to the calendar and reloads Schedule and Today")
    func updateShiftNotesPersistsAndReloads() async {
        let mockCalendarService = MockCalendarService()
        let services = makeServices(calendarService: mockCalendarService)

        let shift = ScheduledShift(
            id: UUID(), eventIdentifier: "event1", shiftType: ShiftTypeBuilder.nightShift(),
            date: Date(timeIntervalSince1970: 1_795_000_000), notes: nil
        )
        mockCalendarService.mockShifts = [shift]

        let capture = expectAnyDispatch()
        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(.updateShiftNotes(shift, notes: "Bring badge")),
            services: services,
            dispatch: capture.dispatch
        )

        #expect(mockCalendarService.updateShiftNotesCallCount == 1)
        #expect(mockCalendarService.lastUpdateShiftNotesData?.eventId == "event1")
        #expect(mockCalendarService.lastUpdateShiftNotesData?.notes == "Bring badge")

        let actions = capture.getActions()
        #expect(actions.contains { if case .schedule(.loadShiftsAroundMonth) = $0 { return true }; return false })
        #expect(actions.contains { if case .today(.loadShifts) = $0 { return true }; return false })
        #expect(actions.contains { if case .schedule(.shiftNotesUpdated(.success)) = $0 { return true }; return false })
    }

    @Test("updateShiftNotes dispatches failure when the calendar update fails")
    func updateShiftNotesDispatchesFailure() async {
        let mockCalendarService = MockCalendarService()
        mockCalendarService.shouldThrowError = true
        mockCalendarService.throwError = CalendarServiceError.notAuthorized
        let services = makeServices(calendarService: mockCalendarService)

        let shift = ScheduledShiftBuilder().build()

        let capture = expectAnyDispatch()
        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(.updateShiftNotes(shift, notes: "Bring badge")),
            services: services,
            dispatch: capture.dispatch
        )

        let actions = capture.getActions()
        #expect(actions.contains { if case .schedule(.shiftNotesUpdated(.failure)) = $0 { return true }; return false })
        #expect(!actions.contains { if case .schedule(.loadShiftsAroundMonth) = $0 { return true }; return false })
    }

    @Test("markShiftAsSick from Schedule also reloads Today")
    func markShiftAsSickReloadsToday() async {
        let mockCalendarService = MockCalendarService()
        let services = makeServices(calendarService: mockCalendarService)

        let shift = ScheduledShift(
            id: UUID(), eventIdentifier: "event1", shiftType: ShiftTypeBuilder.nightShift(),
            date: Date(timeIntervalSince1970: 1_795_000_000), notes: nil
        )
        mockCalendarService.mockShifts = [shift]

        let capture = expectAnyDispatch()
        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(.markShiftAsSick(shift, reason: "Flu")),
            services: services,
            dispatch: capture.dispatch
        )

        let actions = capture.getActions()
        #expect(actions.contains { if case .today(.loadShifts) = $0 { return true }; return false })
        #expect(actions.contains { if case .schedule(.shiftMarkedAsSick(.success)) = $0 { return true }; return false })
    }

    // MARK: - Helpers

    private func makeServices(calendarService: MockCalendarService) -> ServiceContainer {
        ServiceContainer(
            calendarService: calendarService,
            persistenceService: MockPersistenceService(),
            currentDayService: MockCurrentDayService(),
            timeChangeService: MockTimeChangeService()
        )
    }

    private func expectAnyDispatch() -> (getActions: () -> [AppAction], dispatch: @Sendable (AppAction) async -> Void) {
        final class ActionCapture: @unchecked Sendable {
            var actions: [AppAction] = []
            let lock = NSLock()

            func append(_ action: AppAction) {
                lock.lock()
                defer { lock.unlock() }
                actions.append(action)
            }

            func getActions() -> [AppAction] {
                lock.lock()
                defer { lock.unlock() }
                return actions
            }
        }

        let capture = ActionCapture()
        let dispatch: @Sendable (AppAction) async -> Void = { action in
            capture.append(action)
        }
        return (capture.getActions, dispatch)
    }
}
