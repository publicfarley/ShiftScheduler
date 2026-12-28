import Foundation

/// Side effects for the assistant chat: availability checks, running the
/// model, and applying a confirmed change through the schedule feature.
func assistantMiddleware(
    state: AppState,
    action: AppAction,
    services: ServiceContainer,
    dispatch: @escaping Dispatcher<AppAction>
) async {
    guard case .assistant(let assistantAction) = action else { return }

    func send(_ action: AssistantAction) async {
        await dispatch(.assistant(action))
    }

    switch assistantAction {
    case .sheetToggled(true):
        if state.assistant.messages.isEmpty {
            // A fresh chat picks up shift types added since the last session.
            await services.assistantService.reset()
        }
        await send(.availabilityChecked(await services.assistantService.availability()))

    case .send:
        // The reducer has already run: it only starts a response when sending was allowed.
        guard state.assistant.isResponding else { return }
        guard let text = state.assistant.messages.last?.text else { return }
        let sources = AssistantSources(
            calendar: services.calendarService,
            persistence: services.persistenceService,
            isMockData: services.isUsingMockData
        )
        do {
            try await services.assistantService.respond(to: text, sources: sources) { event in
                switch event {
                case .partial(let text):
                    await dispatch(.assistant(.responseStreamed(text)))
                case .cards(let cards):
                    await dispatch(.assistant(.cardsReceived(cards)))
                case .proposed(let change):
                    await dispatch(.assistant(.changeProposed(change)))
                }
            }
            await send(.responseFinished)
        } catch {
            if case .unavailable(let availability) = error {
                await send(.availabilityChecked(availability))
            }
            await send(.responseFailed(error))
        }

    case .availabilityRequested:
        await send(.availabilityChecked(await services.assistantService.availability()))

    case .confirmChange:
        guard let change = state.assistant.applyingChange else { return }
        // Undo and redo act on the in-memory stacks, which are empty until
        // Schedule has been opened. The draft was made from the saved ones.
        switch change {
        case .undo, .redo: await dispatch(.schedule(.restoreUndoRedoStacks))
        case .add, .switchType, .delete: break
        }
        // Dispatch waits for the schedule feature to finish applying the change.
        await dispatch(.schedule(scheduleAction(applying: change)))
        // The schedule feature refreshes Schedule; Today keeps its own copy of the shifts.
        await dispatch(.today(.loadShifts))

    case .clear:
        await services.assistantService.reset()

    case .sheetToggled(false), .availabilityChecked, .responseStreamed, .cardsReceived, .changeProposed,
         .responseFinished, .responseFailed, .cancelChange:
        break
    }
}
