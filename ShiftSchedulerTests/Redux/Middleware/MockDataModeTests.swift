import Testing
import Foundation
@testable import ShiftScheduler

@Suite("Mock Data Mode")
@MainActor
struct MockDataModeTests {

    private func makeServices(liveCalendar: MockCalendarService = MockCalendarService()) -> ServiceContainer {
        ServiceContainer(
            calendarService: liveCalendar,
            persistenceService: MockPersistenceService(),
            currentDayService: MockCurrentDayService(),
            timeChangeService: MockTimeChangeService()
        )
    }

    // MARK: - Reducer

    @Test("Turning the mode on sets the flag and clears data loaded from the previous source")
    func reducerEnablesAndClears() {
        var state = AppState()
        state.today.scheduledShifts = [ScheduledShiftBuilder().build()]
        state.schedule.scheduledShifts = [ScheduledShiftBuilder().build()]
        state.shiftTypes.shiftTypes = [ShiftTypeBuilder().build()]
        state.locations.locations = [LocationBuilder().build()]

        let newState = appReducer(state: state, action: .appLifecycle(.mockDataModeToggled(true)))

        #expect(newState.isMockDataModeEnabled)
        #expect(newState.today.scheduledShifts.isEmpty)
        #expect(newState.schedule.scheduledShifts.isEmpty)
        #expect(newState.shiftTypes.shiftTypes.isEmpty)
        #expect(newState.locations.locations.isEmpty)
    }

    @Test("Switching data source keeps the calendar on the date the user was viewing")
    func reducerKeepsCalendarPosition() {
        var state = AppState()
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        state.schedule.selectedDate = date
        state.schedule.displayedMonth = date

        let newState = appReducer(state: state, action: .appLifecycle(.mockDataModeToggled(true)))

        #expect(newState.schedule.selectedDate == date)
        #expect(newState.schedule.displayedMonth == date)
    }

    @Test("Toggling to the current value leaves state untouched")
    func reducerIgnoresNoOpToggle() {
        var state = AppState()
        state.shiftTypes.shiftTypes = [ShiftTypeBuilder().build()]

        let newState = appReducer(state: state, action: .appLifecycle(.mockDataModeToggled(false)))

        #expect(newState == state)
    }

    // MARK: - Middleware

    @Test("Turning the mode on routes services to mock data and reloads every feature")
    func middlewareEnables() async throws {
        let services = makeServices()
        var dispatched: [AppAction] = []
        let dispatch: @MainActor (AppAction) async -> Void = { dispatched.append($0) }

        await mockDataModeMiddleware(AppState(), .appLifecycle(.mockDataModeToggled(true)), services, dispatch)

        #expect(services.isUsingMockData)
        let shiftTypes = try await services.persistenceService.loadShiftTypes()
        #expect(!shiftTypes.isEmpty)
        #expect(dispatched.contains(.appLifecycle(.calendarAccessVerified(true))))
        #expect(dispatched.contains(.locations(.loadLocations)))
        #expect(dispatched.contains(.shiftTypes(.loadShiftTypes)))
        #expect(dispatched.contains(.today(.loadShifts)))
        #expect(dispatched.contains(.schedule(.initializeAndLoadScheduleData)))
        #expect(dispatched.contains(.changeLog(.loadChangeLogEntries)))
    }

    @Test("Turning the mode off routes services back to the real data")
    func middlewareDisables() async {
        let liveCalendar = MockCalendarService()
        liveCalendar.mockIsAuthorized = false
        let services = makeServices(liveCalendar: liveCalendar)
        services.useMockData(MockDataSet.make(referenceDate: Date()), userProfile: AppState().userProfile)
        var dispatched: [AppAction] = []
        let dispatch: @MainActor (AppAction) async -> Void = { dispatched.append($0) }

        await mockDataModeMiddleware(AppState(), .appLifecycle(.mockDataModeToggled(false)), services, dispatch)

        #expect(!services.isUsingMockData)
        #expect(liveCalendar.isCalendarAuthorizedCallCount == 1)
        #expect(dispatched.contains(.appLifecycle(.calendarAccessVerified(false))))
        #expect(dispatched.contains(.today(.loadShifts)))
    }

    @Test("Mock data writes never reach the real services")
    func mockWritesStayInMemory() async throws {
        let liveCalendar = MockCalendarService()
        let services = makeServices(liveCalendar: liveCalendar)
        services.useMockData(MockDataSet.make(referenceDate: Date()), userProfile: AppState().userProfile)

        // Two years out, past the end of the canned schedule, so it can't overlap.
        let date = Date(timeIntervalSinceNow: 2 * 365 * 24 * 60 * 60)
        let shiftType = ShiftTypeBuilder().build()
        _ = try await services.calendarService.createShiftEvent(date: date, shiftType: shiftType, notes: nil)

        #expect(liveCalendar.createShiftEventCallCount == 0)
    }

    @Test("Other actions are ignored")
    func middlewareIgnoresOtherActions() async {
        let services = makeServices()
        var dispatched: [AppAction] = []
        let dispatch: @MainActor (AppAction) async -> Void = { dispatched.append($0) }

        await mockDataModeMiddleware(AppState(), .appLifecycle(.onAppAppear), services, dispatch)

        #expect(!services.isUsingMockData)
        #expect(dispatched.isEmpty)
    }
}
