import Foundation

/// Central service container providing all Redux middleware dependencies
/// Implements factory pattern for service creation and management
/// NO SINGLETONS - All services are injected via this container
public final class ServiceContainer {
    // MARK: - Stored Properties (Lazy Initialized Services)

    private lazy var _calendarService: CalendarServiceProtocol = CalendarService()
    private lazy var _persistenceService: PersistenceServiceProtocol = PersistenceService()
    private lazy var _currentDayService: CurrentDayServiceProtocol = CurrentDayService()
    private lazy var _timeChangeService: TimeChangeServiceProtocol = TimeChangeService()
    private lazy var _assistantService: AssistantServiceProtocol = AssistantService()

    // MARK: - Public Service Accessors

    /// In-memory services with canned data, set while Mock Data Mode is on.
    /// `nil` means the app reads and writes the user's real calendar and files.
    private var mockDataServices: (calendar: CalendarServiceProtocol, persistence: PersistenceServiceProtocol)?

    /// Whether calendar and persistence calls currently go to the mock data services.
    var isUsingMockData: Bool {
        mockDataServices != nil
    }

    /// Get the calendar service instance (the mock data one while Mock Data Mode is on)
    var calendarService: CalendarServiceProtocol {
        mockDataServices?.calendar ?? _calendarService
    }

    /// Get the persistence service instance (the mock data one while Mock Data Mode is on)
    var persistenceService: PersistenceServiceProtocol {
        mockDataServices?.persistence ?? _persistenceService
    }

    /// Routes calendar and persistence calls to fresh in-memory services seeded with
    /// `dataSet`, so nothing reaches the user's real calendar, files or CloudKit.
    func useMockData(_ dataSet: MockDataSet, userProfile: UserProfile) {
        mockDataServices = (
            calendar: MockDataCalendarService(dataSet: dataSet),
            persistence: MockDataPersistenceService(dataSet: dataSet, userProfile: userProfile)
        )
    }

    /// Routes calendar and persistence calls back to the real services, discarding mock data edits.
    func useLiveData() {
        mockDataServices = nil
    }

    /// Get the current day service instance
    var currentDayService: CurrentDayServiceProtocol {
        _currentDayService
    }

    /// Get the time change service instance
    var timeChangeService: TimeChangeServiceProtocol {
        _timeChangeService
    }

    /// Get the on-device assistant service instance
    var assistantService: AssistantServiceProtocol {
        _assistantService
    }

    // MARK: - Initialization

    /// Create a new service container with production services
    init() {}

    /// Create a service container with custom services (for testing)
    init(
        calendarService: CalendarServiceProtocol,
        persistenceService: PersistenceServiceProtocol,
        currentDayService: CurrentDayServiceProtocol,
        timeChangeService: TimeChangeServiceProtocol,
        assistantService: AssistantServiceProtocol = MockAssistantService()) {
        self._calendarService = calendarService
        self._persistenceService = persistenceService
        self._currentDayService = currentDayService
        self._timeChangeService = timeChangeService
        self._assistantService = assistantService
    }

    // MARK: - Test Helpers

    /// Create a test service container with mock services
    static func createTestContainer() -> ServiceContainer {
        let calendarService = MockCalendarService()
        let persistenceService = MockPersistenceService()
        let currentDayService = MockCurrentDayService()
        let timeChangeService = MockTimeChangeService()

        return ServiceContainer(
            calendarService: calendarService,
            persistenceService: persistenceService,
            currentDayService: currentDayService,
            timeChangeService: timeChangeService
        )
    }

    /// Create a service container with partially mocked services
    /// Used for integration testing where some services should be real
    static func createPartialMockContainer(
        mockCalendar: Bool = false,
        mockPersistence: Bool = false,
        mockCurrentDay: Bool = false,
        mockShiftSwitch: Bool = false,
        mockTimeChange: Bool = false
    ) -> ServiceContainer {
        let calendarService: CalendarServiceProtocol = mockCalendar ? MockCalendarService() : CalendarService()
        let persistenceService: PersistenceServiceProtocol = mockPersistence ? MockPersistenceService() : PersistenceService()
        let currentDayService: CurrentDayServiceProtocol = mockCurrentDay ? MockCurrentDayService() : CurrentDayService()
        let timeChangeService: TimeChangeServiceProtocol = mockTimeChange ? MockTimeChangeService() : TimeChangeService()

        return ServiceContainer(
            calendarService: calendarService,
            persistenceService: persistenceService,
            currentDayService: currentDayService,
            timeChangeService: timeChangeService
        )
    }
}
