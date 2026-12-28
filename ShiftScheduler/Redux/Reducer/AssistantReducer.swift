import Foundation

/// Pure reducer for the assistant chat.
func assistantReducer(state: AssistantState, action: AssistantAction) -> AssistantState {
    var state = state

    switch action {
    case .sheetToggled(let isPresented):
        state.isPresented = isPresented

    case .availabilityRequested:
        break

    case .availabilityChecked(let availability):
        state.availability = availability

    case .send(let text):
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state.canSend else { return state }
        state.append(.user, trimmed)
        state.pendingChange = nil
        state.streamingText = ""
        state.streamingCards = []
        state.isResponding = true

    case .responseStreamed(let text):
        guard state.isResponding else { return state }
        state.streamingText = text

    case .cardsReceived(let cards):
        guard state.isResponding else { return state }
        state.streamingCards = cards

    case .changeProposed(let change):
        guard state.isResponding else { return state }
        state.pendingChange = change

    case .responseFinished:
        guard state.isResponding else { return state }
        let text = state.streamingText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // A drafted change has its own card; the lookup behind it is noise.
        let cards = state.pendingChange == nil ? state.streamingCards : []
        if !text.isEmpty || !cards.isEmpty {
            state.append(.assistant, text, cards: cards)
        }
        state.streamingText = nil
        state.streamingCards = []
        state.isResponding = false

    case .responseFailed(let error):
        guard state.isResponding else { return state }
        state.streamingText = nil
        state.streamingCards = []
        state.isResponding = false
        state.pendingChange = nil
        state.append(.failure, error.message)

    case .confirmChange:
        guard let change = state.pendingChange, state.applyingChange == nil else { return state }
        state.pendingChange = nil
        state.applyingChange = change

    case .cancelChange:
        guard state.pendingChange != nil else { return state }
        state.pendingChange = nil
        state.append(.info, "Change cancelled. Nothing was changed.")

    case .clear:
        state = AssistantState(
            isPresented: state.isPresented,
            availability: state.availability,
            nextMessageId: state.nextMessageId
        )
    }

    return state
}

/// Reports the outcome of a change the user confirmed in the chat, once the
/// schedule feature finishes applying it. Ignores results the chat didn't start.
func assistantReducer(state: AssistantState, scheduleAction action: ScheduleAction) -> AssistantState {
    guard let applying = state.applyingChange else { return state }

    /// nil when the action isn't the result of the change being applied.
    let failure: String??
    switch (applying, action) {
    case (.add, .addShiftResponse(let result)):
        failure = message(result)
    case (.switchType, .shiftSwitched(let result)):
        failure = message(result)
    case (.delete, .shiftDeleted(let result)):
        failure = message(result)
    case (.undo, .undoCompleted(let result)):
        failure = message(result)
    case (.redo, .redoCompleted(let result)):
        failure = message(result)
    default:
        failure = nil
    }

    guard let failure else { return state }
    var state = state
    state.applyingChange = nil
    if let failure {
        state.append(.failure, "That change failed: \(failure)")
    } else {
        state.append(.success, AssistantChangeText.done(applying))
    }
    return state
}

/// The error's description, or nil on success.
private func message<Success, Failure: Error>(_ result: Result<Success, Failure>) -> String? {
    switch result {
    case .success: nil
    case .failure(let error): error.localizedDescription
    }
}

/// The Redux action that applies a confirmed change, reusing the schedule
/// feature's audited write path (change log, undo stack, calendar).
func scheduleAction(applying change: PendingChange) -> ScheduleAction {
    switch change {
    case .add(let date, let shiftType, let notes):
        .addShift(date: date, shiftType: shiftType, notes: notes ?? "")
    case .switchType(let shift, let shiftType, let reason):
        .performSwitchShift(shift, shiftType, reason)
    case .delete(let shift, _):
        .deleteShift(shift)
    case .undo:
        .undo
    case .redo:
        .redo
    }
}

/// Short confirmations shown after a change is applied.
enum AssistantChangeText {
    static func done(_ change: PendingChange) -> String {
        switch change {
        case .add(_, let type, _): "Added \(type.title). Ask me to undo it if you need to."
        case .switchType(_, let type, _): "Switched to \(type.title). Ask me to undo it if you need to."
        case .delete(let shift, _): "Deleted \(shift.shiftType?.title ?? "the shift"). Ask me to undo it if you need to."
        case .undo: "Undone."
        case .redo: "Redone."
        }
    }
}
