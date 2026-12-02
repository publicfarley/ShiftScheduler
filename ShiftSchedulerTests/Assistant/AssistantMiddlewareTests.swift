import Testing
import Foundation
@testable import ShiftScheduler

/// Records every schedule action dispatched, so tests can check what a
/// confirmed change asked the schedule feature to do.
private actor ScheduleActionRecorder {
    private(set) var actions: [ScheduleAction] = []
    private(set) var todayActions: [TodayAction] = []
    func record(_ action: ScheduleAction) { actions.append(action) }
    func record(_ action: TodayAction) { todayActions.append(action) }
}

@Suite("AssistantMiddleware")
@MainActor
struct AssistantMiddlewareTests {
    private static let general = LocationBuilder(name: "General", address: "1 Main St").build()
    private static let day = ShiftTypeBuilder(symbol: "D", title: "Day", location: general).build()
    private static let night = ShiftTypeBuilder(symbol: "N", title: "Night", location: general).build()

    @MainActor
    private struct Harness {
        let store: Store<AppState, AppAction>
        let assistant: MockAssistantService
        let calendar: MockCalendarService
        let recorder: ScheduleActionRecorder
        var state: AssistantState { store.state.assistant }
    }

    private static func makeHarness(
        assistant: MockAssistantService = MockAssistantService(),
        includeScheduleMiddleware: Bool = false,
        calendarShifts: [ScheduledShift] = [],
        configure: (inout AppState) -> Void = { _ in }
    ) -> Harness {
        let calendar = MockCalendarService()
        calendar.mockShifts = calendarShifts
        let services = ServiceContainer(
            calendarService: calendar,
            persistenceService: MockPersistenceService(),
            currentDayService: CurrentDayService(),
            timeChangeService: MockTimeChangeService(),
            assistantService: assistant
        )
        let recorder = ScheduleActionRecorder()
        let recording: Middleware<AppState, AppAction> = { _, action, _, _ in
            if case .schedule(let scheduleAction) = action { await recorder.record(scheduleAction) }
            if case .today(let todayAction) = action { await recorder.record(todayAction) }
        }
        var state = AppState()
        configure(&state)
        var middlewares: [Middleware<AppState, AppAction>] = [assistantMiddleware, recording]
        if includeScheduleMiddleware { middlewares.append(scheduleMiddleware) }
        let store = Store(state: state, reducer: appReducer, services: services, middlewares: middlewares)
        return Harness(store: store, assistant: assistant, calendar: calendar, recorder: recorder)
    }

    @Test("Opening an empty chat resets the session and checks availability")
    func openSheet() async {
        let harness = Self.makeHarness(assistant: MockAssistantService(availability: .appleIntelligenceNotEnabled))
        await harness.store.dispatch(action: .assistant(.sheetToggled(true)))

        #expect(harness.state.isPresented)
        #expect(harness.state.availability == .appleIntelligenceNotEnabled)
        #expect(await harness.assistant.resetCount == 1)
    }

    @Test("Sending streams the answer into the chat")
    func sendStreams() async {
        let assistant = MockAssistantService(script: [.partial("Saturday:"), .partial("Saturday: Night shift.")])
        let harness = Self.makeHarness(assistant: assistant) { $0.assistant.availability = .available }

        await harness.store.dispatch(action: .assistant(.send("What am I working Saturday?")))

        #expect(await assistant.receivedMessages == ["What am I working Saturday?"])
        #expect(await assistant.lastSourcesWereMockData == false)
        #expect(harness.state.messages.map(\.text) == ["What am I working Saturday?", "Saturday: Night shift."])
        #expect(!harness.state.isResponding)
    }

    @Test("A drafted change waits for confirmation and nothing reaches the schedule")
    func draftWaits() async {
        let shift = ScheduledShift(eventIdentifier: "fri", shiftType: Self.night, date: Date(timeIntervalSince1970: 0))
        let change = PendingChange.switchType(shift: shift, to: Self.day, reason: nil)
        let assistant = MockAssistantService(script: [.partial("Here's the change."), .proposed(change)])
        let harness = Self.makeHarness(assistant: assistant) { $0.assistant.availability = .available }

        await harness.store.dispatch(action: .assistant(.send("switch friday to day")))

        #expect(harness.state.pendingChange == change)
        #expect(await harness.recorder.actions.isEmpty)
    }

    @Test("Confirm dispatches the schedule action; cancel dispatches nothing")
    func confirmAndCancel() async {
        let shift = ScheduledShift(eventIdentifier: "fri", shiftType: Self.night, date: Date(timeIntervalSince1970: 0))
        let change = PendingChange.switchType(shift: shift, to: Self.day, reason: "swap")
        let assistant = MockAssistantService(script: [.proposed(change)])

        let cancelled = Self.makeHarness(assistant: assistant) { $0.assistant.availability = .available }
        await cancelled.store.dispatch(action: .assistant(.send("switch friday")))
        await cancelled.store.dispatch(action: .assistant(.cancelChange))
        #expect(await cancelled.recorder.actions.isEmpty)
        #expect(await cancelled.recorder.todayActions.isEmpty)

        let confirmed = Self.makeHarness(assistant: assistant) { $0.assistant.availability = .available }
        await confirmed.store.dispatch(action: .assistant(.send("switch friday")))
        await confirmed.store.dispatch(action: .assistant(.confirmChange))
        #expect(await confirmed.recorder.actions.first == .performSwitchShift(shift, Self.day, "swap"))
        #expect(await confirmed.recorder.todayActions == [.loadShifts])
    }

    @Test("A confirmed switch goes through the schedule feature and reports success")
    func confirmedSwitchEndToEnd() async {
        let shift = ScheduledShift(eventIdentifier: "fri", shiftType: Self.night, date: Date(timeIntervalSince1970: 0))
        let change = PendingChange.switchType(shift: shift, to: Self.day, reason: nil)
        let harness = Self.makeHarness(
            assistant: MockAssistantService(script: [.proposed(change)]),
            includeScheduleMiddleware: true,
            calendarShifts: [shift]
        ) { $0.assistant.availability = .available }

        await harness.store.dispatch(action: .assistant(.send("switch friday")))
        await harness.store.dispatch(action: .assistant(.confirmChange))

        #expect(harness.calendar.updateShiftEventCallCount == 1)
        #expect(harness.state.applyingChange == nil)
        #expect(harness.state.messages.last?.role == .success)
        #expect(harness.store.state.schedule.undoStack.count == 1)
    }

    @Test("A failure becomes a chat message, and an unavailable model updates availability")
    func failureHandling() async {
        let assistant = MockAssistantService(failure: .unavailable(.modelNotReady))
        let harness = Self.makeHarness(assistant: assistant) { $0.assistant.availability = .available }

        await harness.store.dispatch(action: .assistant(.send("hi")))

        #expect(harness.state.availability == .modelNotReady)
        #expect(harness.state.messages.last?.role == .failure)
        #expect(!harness.state.isResponding)
    }

    @Test("Clear resets the model session")
    func clearResets() async {
        let harness = Self.makeHarness { $0.assistant.availability = .available }
        await harness.store.dispatch(action: .assistant(.clear))
        #expect(await harness.assistant.resetCount == 1)
    }
}
