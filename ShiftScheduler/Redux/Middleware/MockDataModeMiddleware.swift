import Foundation
import OSLog

private nonisolated let logger = Logger(subsystem: "com.shiftscheduler.redux.middleware", category: "MockDataModeMiddleware")

/// Switches the service container between the user's real data and the canned
/// mock data set, then reloads every feature from the newly selected source.
let mockDataModeMiddleware: Middleware<AppState, AppAction> = { state, action, services, dispatch in
    guard case .appLifecycle(.mockDataModeToggled(let isEnabled)) = action else { return }

    if isEnabled {
        let dataSet = await MockDataSet.make(referenceDate: services.currentDayService.getCurrentDate())
        await services.useMockData(dataSet, userProfile: state.userProfile)
        logger.debug("Mock Data Mode on: \(dataSet.scheduledShifts.count) shifts, \(dataSet.shiftTypes.count) shift types")
    } else {
        await services.useLiveData()
        logger.debug("Mock Data Mode off: using real data")
    }

    do {
        let isAuthorized = try await services.calendarService.isCalendarAuthorized()
        await dispatch(.appLifecycle(.calendarAccessVerified(isAuthorized)))
    } catch {
        logger.error("Failed to check calendar authorization after data mode change: \(error.localizedDescription)")
        await dispatch(.appLifecycle(.calendarAccessVerified(false)))
    }

    await dispatch(.locations(.loadLocations))
    await dispatch(.shiftTypes(.loadShiftTypes))
    await dispatch(.today(.loadShifts))
    await dispatch(.schedule(.initializeAndLoadScheduleData))
    await dispatch(.changeLog(.loadChangeLogEntries))
    await dispatch(.settings(.loadPurgeStatistics))
}
