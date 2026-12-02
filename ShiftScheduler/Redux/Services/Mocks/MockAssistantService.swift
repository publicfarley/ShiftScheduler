import Foundation

/// Scripted assistant for tests and previews: replays fixed events instead of
/// running a language model.
actor MockAssistantService: AssistantServiceProtocol {
    private var availabilityResult: AssistantAvailability
    private var script: [AssistantEvent]
    private var failure: AssistantError?

    private(set) var receivedMessages: [String] = []
    private(set) var resetCount = 0
    private(set) var lastSourcesWereMockData: Bool?

    init(
        availability: AssistantAvailability = .available,
        script: [AssistantEvent] = [],
        failure: AssistantError? = nil
    ) {
        self.availabilityResult = availability
        self.script = script
        self.failure = failure
    }

    func setScript(_ events: [AssistantEvent], failure: AssistantError? = nil) {
        script = events
        self.failure = failure
    }

    func availability() -> AssistantAvailability {
        availabilityResult
    }

    func respond(
        to text: String,
        sources: AssistantSources,
        onEvent: @escaping @Sendable (AssistantEvent) async -> Void
    ) async throws(AssistantError) {
        receivedMessages.append(text)
        lastSourcesWereMockData = sources.isMockData
        for event in script {
            await onEvent(event)
        }
        if let failure { throw failure }
    }

    func reset() {
        resetCount += 1
    }
}
