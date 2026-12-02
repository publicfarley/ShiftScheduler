import Testing
import Foundation
@testable import ShiftScheduler

@Suite("AssistantReducer")
@MainActor
struct AssistantReducerTests {
    private static let day = ShiftTypeBuilder(symbol: "D", title: "Day").build()
    private static let night = ShiftTypeBuilder(symbol: "N", title: "Night").build()
    private static let shift = ScheduledShift(eventIdentifier: "fri", shiftType: night, date: Date(timeIntervalSince1970: 0))
    private static let change = PendingChange.switchType(shift: shift, to: day, reason: nil)

    private static func ready() -> AssistantState {
        var state = AssistantState()
        state.availability = .available
        return state
    }

    private static func reduce(_ state: AssistantState, _ actions: AssistantAction...) -> AssistantState {
        actions.reduce(state) { assistantReducer(state: $0, action: $1) }
    }

    @Test("Sending adds the trimmed message and starts a response")
    func send() {
        let state = Self.reduce(Self.ready(), .send("  What am I working Saturday?  "))
        #expect(state.messages == [AssistantMessage(id: 0, role: .user, text: "What am I working Saturday?")])
        #expect(state.isResponding)
        #expect(state.streamingText == "")
        #expect(!state.canSend)
    }

    @Test("Blank messages, an unavailable model, or a response in progress block sending")
    func sendBlocked() {
        #expect(Self.reduce(Self.ready(), .send("   ")).messages.isEmpty)
        #expect(Self.reduce(AssistantState(), .send("hi")).messages.isEmpty)
        let busy = Self.reduce(Self.ready(), .send("one"), .send("two"))
        #expect(busy.messages.map(\.text) == ["one"])
    }

    @Test("Streamed snapshots replace each other, and finishing keeps the last one")
    func streaming() {
        let state = Self.reduce(Self.ready(), .send("hi"), .responseStreamed("Satur"), .responseStreamed("Saturday: Night"), .responseFinished)
        #expect(state.messages.last == AssistantMessage(id: 1, role: .assistant, text: "Saturday: Night"))
        #expect(state.streamingText == nil)
        #expect(!state.isResponding)
        #expect(state.canSend)
    }

    @Test("A failure ends the response with a message and drops any draft")
    func failure() {
        let state = Self.reduce(Self.ready(), .send("hi"), .changeProposed(Self.change), .responseFailed(.blocked))
        #expect(state.messages.last == AssistantMessage(id: 1, role: .failure, text: AssistantError.blocked.message))
        #expect(state.pendingChange == nil)
        #expect(!state.isResponding)
    }

    @Test("Late events after the response ended are ignored")
    func lateEvents() {
        let finished = Self.reduce(Self.ready(), .send("hi"), .responseFinished)
        let after = Self.reduce(finished, .responseStreamed("late"), .changeProposed(Self.change))
        #expect(after == finished)
    }

    @Test("Confirm moves the draft to applying; cancel discards it with a note")
    func confirmAndCancel() {
        let drafted = Self.reduce(Self.ready(), .send("switch friday"), .changeProposed(Self.change), .responseFinished)
        #expect(drafted.pendingChange == Self.change)

        let confirmed = Self.reduce(drafted, .confirmChange)
        #expect(confirmed.pendingChange == nil)
        #expect(confirmed.applyingChange == Self.change)
        #expect(!confirmed.canSend)

        let cancelled = Self.reduce(drafted, .cancelChange)
        #expect(cancelled.pendingChange == nil)
        #expect(cancelled.applyingChange == nil)
        #expect(cancelled.messages.last?.role == .info)
    }

    @Test("A new message drops an unconfirmed draft")
    func newMessageDropsDraft() {
        let drafted = Self.reduce(Self.ready(), .send("switch friday"), .changeProposed(Self.change), .responseFinished)
        #expect(Self.reduce(drafted, .send("never mind")).pendingChange == nil)
    }

    @Test("Clear empties the chat but keeps availability and message ids moving forward")
    func clear() {
        let state = Self.reduce(Self.ready(), .sheetToggled(true), .send("hi"), .responseFinished, .clear)
        #expect(state.messages.isEmpty)
        #expect(state.isPresented)
        #expect(state.availability == .available)
        #expect(state.nextMessageId == 1)
    }

    // MARK: - Schedule results

    @Test("The matching schedule result reports success and frees the chat")
    func scheduleSuccess() {
        let applying = Self.reduce(Self.ready(), .send("x"), .changeProposed(Self.change), .responseFinished, .confirmChange)
        let entry = ChangeLogEntry(timestamp: Date(timeIntervalSince1970: 0), userId: UUID(), userDisplayName: "", changeType: .switched, scheduledShiftDate: Date(timeIntervalSince1970: 0))
        let state = assistantReducer(state: applying, scheduleAction: .shiftSwitched(.success(entry)))
        #expect(state.applyingChange == nil)
        #expect(state.messages.last?.role == .success)
        #expect(state.messages.last?.text == "Switched to Day. You can undo it from Schedule.")
    }

    @Test("A failed schedule result is reported as a failure")
    func scheduleFailure() {
        let applying = Self.reduce(Self.ready(), .send("x"), .changeProposed(Self.change), .responseFinished, .confirmChange)
        let state = assistantReducer(state: applying, scheduleAction: .shiftSwitched(.failure(.calendarAccessDenied)))
        #expect(state.applyingChange == nil)
        #expect(state.messages.last?.role == .failure)
    }

    @Test("Unrelated schedule actions, or results when nothing is applying, change nothing")
    func scheduleUnrelated() {
        let applying = Self.reduce(Self.ready(), .send("x"), .changeProposed(Self.change), .responseFinished, .confirmChange)
        #expect(assistantReducer(state: applying, scheduleAction: .shiftDeleted(.success(()))) == applying)
        #expect(assistantReducer(state: applying, scheduleAction: .loadShifts) == applying)
        #expect(assistantReducer(state: Self.ready(), scheduleAction: .undoCompleted(.success(()))) == Self.ready())
    }

    @Test("Each confirmed change maps to the schedule feature's existing action")
    func mapping() {
        let date = Date(timeIntervalSince1970: 0)
        let entry = ChangeLogEntry(timestamp: date, userId: UUID(), userDisplayName: "", changeType: .created, scheduledShiftDate: date)
        #expect(scheduleAction(applying: .add(date: date, shiftType: Self.day, notes: nil)) == .addShift(date: date, shiftType: Self.day, notes: ""))
        #expect(scheduleAction(applying: Self.change) == .performSwitchShift(Self.shift, Self.day, nil))
        #expect(scheduleAction(applying: .delete(shift: Self.shift, reason: "sick")) == .deleteShift(Self.shift))
        #expect(scheduleAction(applying: .undo(entry)) == .undo)
        #expect(scheduleAction(applying: .redo(entry)) == .redo)
    }
}
