import Foundation
import OSLog

private nonisolated let logger = Logger(subsystem: "com.shiftscheduler.redux.middleware", category: "AppStartupMiddleware")

/// Middleware for handling app startup and calendar authorization verification
/// Ensures the user has granted calendar access before the app proceeds
let appStartupMiddleware: Middleware<AppState, AppAction> = { state, action, services, dispatch in
    // Only handle app lifecycle actions
    guard case .appLifecycle(let lifecycleAction) = action else {
        return
    }

    switch lifecycleAction {
    case .onAppAppear:
        // Load user profile on app startup
        do {
            let profile = try await services.persistenceService.loadUserProfile()
            // Update app state with loaded profile
            await dispatch(.appLifecycle(.userProfileUpdated(profile)))
            logger.debug("Loaded user profile: \(profile.displayName)")
        } catch {
            logger.error("Failed to load user profile on startup: \(error.localizedDescription)")
            // Continue with default profile (empty displayName triggers onboarding)
        }

        // Mark profile as loaded (prevents onboarding modal flash)
        await dispatch(.appLifecycle(.profileLoaded))

        // When app appears, verify calendar access if not already verified
        if !state.isCalendarAuthorizationVerified {
            await dispatch(.appLifecycle(.verifyCalendarAccessOnStartup))
        }

    case .verifyCalendarAccessOnStartup:
        // Check current authorization status
        do {
            let isAuthorized = try await services.calendarService.isCalendarAuthorized()
            logger.debug("Calendar authorization status: \(isAuthorized)")

            if isAuthorized {
                // User has already granted access
                await dispatch(.appLifecycle(.calendarAccessVerified(true)))
            } else {
                // User hasn't granted access, request it
                await dispatch(.appLifecycle(.requestCalendarAccess))
            }
        } catch {
            logger.error("Failed to check calendar authorization: \(error.localizedDescription)")
            // If we can't check status, assume not authorized and request access
            await dispatch(.appLifecycle(.requestCalendarAccess))
        }

    case .requestCalendarAccess:
        // Request calendar access from the user
        do {
            let hasAccess = try await services.calendarService.requestCalendarAccess()
            logger.debug("Calendar access request result: \(hasAccess)")
            await dispatch(.appLifecycle(.calendarAccessRequested(.success(hasAccess))))
        } catch {
            logger.error("Failed to request calendar access: \(error.localizedDescription)")
            await dispatch(.appLifecycle(.calendarAccessRequested(.failure(error))))
        }

    case .calendarAccessRequested(.success(true)):
        // On first launch, loadInitialData runs while the permission prompt is still
        // on screen, so its recovery attempt cannot read the calendar yet. Retry now
        // that access is granted, otherwise the schedule stays blank until relaunch.
        do {
            let shiftTypes = try await services.persistenceService.loadShiftTypes()
            guard shiftTypes.isEmpty, await recoverFromCalendarEvents(services: services) else { break }

            let locations = try await services.persistenceService.loadLocations()
            let recoveredShiftTypes = try await services.persistenceService.loadShiftTypes()
            await dispatch(.locations(.locationsLoaded(.success(locations))))
            await dispatch(.shiftTypes(.shiftTypesLoaded(.success(recoveredShiftTypes))))
        } catch {
            logger.error("Failed to recover shift types after calendar access granted: \(error.localizedDescription)")
        }

    case .calendarAccessVerified, .calendarAccessRequested:
        // State updates handled by reducer, no middleware action needed
        break

    case .loadInitialData:
        // Load locations and shift types from persistent storage
        do {
            var locations = try await services.persistenceService.loadLocations()
            var shiftTypes = try await services.persistenceService.loadShiftTypes()
            logger.debug("Loaded \(locations.count) locations and \(shiftTypes.count) shift types")

            // Recovery: if the local cache is empty but the calendar still holds
            // shift events, those events are orphaned (they reference shift-type
            // UUIDs that no longer resolve) and every schedule view shows blank.
            // Reconstruct the templates from the events themselves so they re-link.
            if shiftTypes.isEmpty {
                logger.warning("No shift types in local cache - attempting recovery from calendar events")
                if await recoverFromCalendarEvents(services: services) {
                    locations = try await services.persistenceService.loadLocations()
                    shiftTypes = try await services.persistenceService.loadShiftTypes()
                    logger.debug("Recovery restored \(shiftTypes.count) shift types and \(locations.count) locations from calendar")
                } else {
                    logger.warning("Calendar recovery produced no shift types")
                }
            }

            await dispatch(.locations(.locationsLoaded(.success(locations))))
            await dispatch(.shiftTypes(.shiftTypesLoaded(.success(shiftTypes))))

            // Mark initialization as complete
            await dispatch(.appLifecycle(.initializationComplete(.success(()))))
        } catch {
            logger.error("Failed to load initial data: \(error.localizedDescription)")
            // Still mark as complete so app shows content (empty state is ok)
            await dispatch(.appLifecycle(.initializationComplete(.failure(error))))
        }

    case .initializationComplete:
        // State updates handled by reducer, no middleware action needed
        break

    case .displayNameChanged:
        // Persist user profile immediately when name is changed (e.g., during onboarding)
        // This ensures the name is saved even if user never navigates to Settings
        logger.debug("Display name changed - persisting user profile")
        do {
            try await services.persistenceService.saveUserProfile(state.userProfile)
            logger.debug("User profile persisted successfully with name: \(state.userProfile.displayName)")
        } catch {
            logger.error("Failed to persist user profile after name change: \(error.localizedDescription)")
        }

    case .tabSelected, .userProfileUpdated, .profileLoaded, .significantTimeChange, .mockDataModeToggled:
        // Not handled by this middleware
        break
    }
}

/// Rebuilds shift types and locations from the events already in the calendar and
/// saves them. Returns true only if at least one shift type was recovered.
/// Fails quietly (returns false) when the calendar cannot be read, for example
/// before the user has granted access.
private func recoverFromCalendarEvents(services: ServiceContainer) async -> Bool {
    guard let recovery = try? await services.calendarService.recoverShiftTypeData(),
          !recovery.shiftTypes.isEmpty else {
        return false
    }
    for location in recovery.locations {
        try? await services.persistenceService.saveLocation(location)
    }
    for shiftType in recovery.shiftTypes {
        try? await services.persistenceService.saveShiftType(shiftType)
    }
    return true
}
