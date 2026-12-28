import Foundation
import Testing

@testable import ShiftScheduler

/// The shift details sheet and overlap resolution act through the Schedule
/// feature, including when opened from Today, so Today's own list has to reload.
@MainActor
@Suite("Today refresh after Schedule changes")
struct TodayRefreshMiddlewareTests {

    private actor ActionRecorder {
        private(set) var actions: [AppAction] = []
        func record(_ action: AppAction) { actions.append(action) }
    }

    private static func shift(_ eventIdentifier: String = "e1") -> ScheduledShift {
        ScheduledShift(
            eventIdentifier: eventIdentifier,
            shiftType: ShiftTypeBuilder.nightShift(),
            date: Date(timeIntervalSince1970: 0)
        )
    }

    /// What the Schedule middleware dispatches for `action`, with `shifts` in the calendar.
    private static func dispatched(by action: ScheduleAction, shifts: [ScheduledShift]) async -> [AppAction] {
        let calendar = MockCalendarService()
        calendar.mockShifts = shifts
        let recorder = ActionRecorder()
        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(action),
            services: ServiceContainer(
                calendarService: calendar,
                persistenceService: MockPersistenceService(),
                currentDayService: MockCurrentDayService(),
                timeChangeService: MockTimeChangeService()
            ),
            dispatch: { await recorder.record($0) }
        )
        return await recorder.actions
    }

    @Test("A delete from the details sheet reloads Today")
    func deleteReloadsToday() async {
        let shift = Self.shift()

        let actions = await Self.dispatched(by: .deleteShift(shift), shifts: [shift])

        #expect(actions.contains(.today(.loadShifts)))
    }

    @Test("A switch from the details sheet reloads Today")
    func switchReloadsToday() async {
        let shift = Self.shift()

        let actions = await Self.dispatched(
            by: .performSwitchShift(shift, ShiftTypeBuilder.morningShift(), nil),
            shifts: [shift]
        )

        #expect(actions.contains(.today(.loadShifts)))
    }

    @Test("Resolving an overlap reloads Today")
    func overlapResolutionReloadsToday() async {
        let kept = Self.shift("keep")
        let removed = Self.shift("remove")

        let actions = await Self.dispatched(
            by: .resolveOverlap(keepShift: kept, deleteShifts: [removed]),
            shifts: [kept, removed]
        )

        #expect(actions.contains(.today(.loadShifts)))
    }
}
