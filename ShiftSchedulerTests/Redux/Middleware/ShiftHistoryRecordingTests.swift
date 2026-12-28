import Foundation
import Testing

@testable import ShiftScheduler

/// Adding, deleting and switching a shift record it in the change log and on
/// the saved undo stack, whether or not Schedule has been opened.
@MainActor
@Suite("Shift history recording")
struct ShiftHistoryRecordingTests {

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

    /// A store where nothing has loaded the saved undo stack yet.
    private static func unopenedStore(calendar: MockCalendarService, persistence: MockPersistenceService) -> Store<AppState, AppAction> {
        Store(
            state: AppState(),
            reducer: appReducer,
            services: services(calendar: calendar, persistence: persistence),
            middlewares: [scheduleMiddleware]
        )
    }

    private static func olderEntry() -> ChangeLogEntry {
        ChangeLogEntryBuilder().build()
    }

    private static func expectCreatedEntry(in persistence: MockPersistenceService, after older: ChangeLogEntry) throws {
        let entry = try #require(persistence.mockChangeLogEntries.last)
        #expect(entry.changeType == .created)
        #expect(entry.scheduledShiftDate == date(20))
        #expect(entry.newShiftSnapshot?.shiftTypeId == persistence.mockShiftTypes.first?.id)
        #expect(entry.reason == "cover")
        #expect(persistence.mockUndoStack.map(\.id) == [older.id, entry.id])
        #expect(persistence.mockRedoStack.isEmpty)
    }

    @Test("An add from Schedule is logged and last on the undo stack")
    func scheduleAddIsRecorded() async throws {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let type = ShiftTypeBuilder.nightShift()
        let older = Self.olderEntry()
        persistence.mockShiftTypes = [type]
        persistence.mockUndoStack = [older]
        persistence.mockRedoStack = [Self.olderEntry()]
        let recorder = ActionRecorder()

        await scheduleMiddleware(
            state: AppState(),
            action: .schedule(.addShift(date: Self.date(20), shiftType: type, notes: "cover")),
            services: Self.services(calendar: calendar, persistence: persistence),
            dispatch: { await recorder.record($0) }
        )

        try Self.expectCreatedEntry(in: persistence, after: older)
        let actions = await recorder.actions
        #expect(actions.contains(.schedule(.restoreUndoRedoStacks)))
        #expect(actions.contains(.changeLog(.loadChangeLogEntries)))
    }

    @Test("An add from Today is logged and last on the undo stack")
    func todayAddIsRecorded() async throws {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let type = ShiftTypeBuilder.nightShift()
        let older = Self.olderEntry()
        persistence.mockShiftTypes = [type]
        persistence.mockUndoStack = [older]
        persistence.mockRedoStack = [Self.olderEntry()]
        let recorder = ActionRecorder()

        await todayMiddleware(
            state: AppState(),
            action: .today(.addShift(date: Self.date(20), shiftType: type, notes: "cover")),
            services: Self.services(calendar: calendar, persistence: persistence),
            dispatch: { await recorder.record($0) }
        )

        try Self.expectCreatedEntry(in: persistence, after: older)
        let actions = await recorder.actions
        #expect(actions.contains(.schedule(.restoreUndoRedoStacks)))
        #expect(actions.contains(.changeLog(.loadChangeLogEntries)))
    }

    @Test("An add is still reported as added when its history can't be saved")
    func addSucceedsWhenHistoryFails() async {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        persistence.shouldThrowError = true
        persistence.throwError = PersistenceError.saveFailed("disk full")
        let store = Self.unopenedStore(calendar: calendar, persistence: persistence)

        await store.dispatch(action: .schedule(.addShift(date: Self.date(20), shiftType: ShiftTypeBuilder.nightShift(), notes: "")))

        #expect(calendar.mockShifts.count == 1)
        #expect(store.state.schedule.successMessage == "Shift added successfully")
        #expect(store.state.schedule.currentError == nil)
    }

    @Test("Undo after a delete restores the deleted shift, with Schedule never opened")
    func undoAfterDeleteRestoresShift() async throws {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let type = ShiftTypeBuilder.nightShift()
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: type, date: Self.date(20))
        let older = Self.olderEntry()
        calendar.mockShifts = [shift]
        persistence.mockShiftTypes = [type]
        persistence.mockUndoStack = [older]
        let store = Self.unopenedStore(calendar: calendar, persistence: persistence)

        await store.dispatch(action: .schedule(.deleteShift(shift)))

        let entry = try #require(persistence.mockChangeLogEntries.last)
        #expect(persistence.mockUndoStack.map(\.id) == [older.id, entry.id])
        #expect(store.state.schedule.undoStack.map(\.id) == [older.id, entry.id])

        await store.dispatch(action: .schedule(.undo))

        #expect(calendar.mockShifts.map(\.date) == [Self.date(20)])
        #expect(calendar.mockShifts.first?.shiftType?.id == type.id)
        #expect(persistence.mockUndoStack.map(\.id) == [older.id])
        #expect(persistence.mockRedoStack.map(\.id) == [entry.id])
    }

    @Test("A switch keeps the saved history, with Schedule never opened")
    func switchKeepsSavedHistory() async throws {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: ShiftTypeBuilder.nightShift(), date: Self.date(20))
        let older = Self.olderEntry()
        calendar.mockShifts = [shift]
        persistence.mockUndoStack = [older]
        let store = Self.unopenedStore(calendar: calendar, persistence: persistence)

        await store.dispatch(action: .schedule(.performSwitchShift(shift, ShiftTypeBuilder.morningShift(), nil)))

        let entry = try #require(persistence.mockChangeLogEntries.last)
        #expect(persistence.mockUndoStack.map(\.id) == [older.id, entry.id])
        #expect(store.state.schedule.undoStack.map(\.id) == [older.id, entry.id])
    }

    @Test("Undo after a delete from Today restores the deleted shift")
    func undoAfterTodayDeleteRestoresShift() async throws {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let type = ShiftTypeBuilder.nightShift()
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: type, date: Self.date(20))
        let older = Self.olderEntry()
        calendar.mockShifts = [shift]
        persistence.mockShiftTypes = [type]
        persistence.mockUndoStack = [older]
        var state = AppState()
        state.today.deleteShiftConfirmationShift = shift
        let store = Store(
            state: state,
            reducer: appReducer,
            services: Self.services(calendar: calendar, persistence: persistence),
            middlewares: [todayMiddleware, scheduleMiddleware]
        )

        await store.dispatch(action: .today(.deleteShiftConfirmed))

        let entry = try #require(persistence.mockChangeLogEntries.last)
        #expect(entry.changeType == .deleted)
        #expect(persistence.mockUndoStack.map(\.id) == [older.id, entry.id])
        #expect(store.state.schedule.undoStack.map(\.id) == [older.id, entry.id])

        await store.dispatch(action: .schedule(.undo))

        #expect(calendar.mockShifts.map(\.date) == [Self.date(20)])
        #expect(persistence.mockUndoStack.map(\.id) == [older.id])
    }

    @Test("A switch from Today is logged and last on the undo stack")
    func todaySwitchIsRecorded() async throws {
        let calendar = MockCalendarService()
        let persistence = MockPersistenceService()
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: ShiftTypeBuilder.nightShift(), date: Self.date(20))
        let older = Self.olderEntry()
        calendar.mockShifts = [shift]
        persistence.mockUndoStack = [older]
        persistence.mockRedoStack = [Self.olderEntry()]
        let recorder = ActionRecorder()

        await todayMiddleware(
            state: AppState(),
            action: .today(.performSwitchShift(shift, ShiftTypeBuilder.morningShift(), nil)),
            services: Self.services(calendar: calendar, persistence: persistence),
            dispatch: { await recorder.record($0) }
        )

        let entry = try #require(persistence.mockChangeLogEntries.last)
        #expect(entry.changeType == .switched)
        #expect(persistence.mockUndoStack.map(\.id) == [older.id, entry.id])
        #expect(persistence.mockRedoStack.isEmpty)
        let actions = await recorder.actions
        #expect(actions.contains(.schedule(.restoreUndoRedoStacks)))
    }
}
