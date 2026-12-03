import Foundation
import FoundationModels
import OSLog

private nonisolated let logger = Logger(subsystem: "com.shiftscheduler.assistant", category: "AssistantService")

/// Whether the on-device model can be used right now.
nonisolated enum AssistantAvailability: Equatable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case unsupportedLanguage
}

/// What went wrong with a request, phrased for the user.
nonisolated enum AssistantError: Error, Equatable, Sendable {
    case unavailable(AssistantAvailability)
    case contextFull
    case blocked
    case rateLimited
    case unsupportedLanguage
    case timeout
    case toolFailed(String)
    case other(String)

    var message: String {
        switch self {
        case .unavailable:
            "The assistant isn't available right now."
        case .contextFull:
            "This conversation got too long. Clear the chat and ask again."
        case .blocked:
            "Sorry, I can't help with that. Try asking about your shifts."
        case .rateLimited:
            "Too many requests. Try again in a moment."
        case .unsupportedLanguage:
            "The assistant doesn't support this language yet."
        case .timeout:
            "That took too long. Try again."
        case .toolFailed(let detail):
            "I couldn't read your schedule: \(detail)"
        case .other(let detail):
            "Something went wrong: \(detail)"
        }
    }
}

/// Events streamed back while the model answers.
enum AssistantEvent: Equatable, Sendable {
    /// The whole answer so far (each snapshot replaces the last).
    case partial(String)
    /// A change the model drafted for the user to confirm.
    case proposed(PendingChange)
}

/// The services the assistant's tools read from. Swapped when Mock Data Mode
/// changes, which starts a fresh session.
nonisolated struct AssistantSources: Sendable {
    let calendar: any CalendarServiceProtocol
    let persistence: any PersistenceServiceProtocol
    let isMockData: Bool
}

protocol AssistantServiceProtocol: Sendable {
    func availability() async -> AssistantAvailability

    /// Answers one user message, streaming events through `onEvent`.
    func respond(
        to text: String,
        sources: AssistantSources,
        onEvent: @escaping @Sendable (AssistantEvent) async -> Void
    ) async throws(AssistantError)

    /// Drops the conversation so the next message starts a new session.
    func reset() async
}

/// Owns the `LanguageModelSession`. An actor because the session and its
/// bookkeeping are shared mutable state touched from several tasks.
actor AssistantService: AssistantServiceProtocol {
    private let clock: AssistantClock
    private let inbox = ProposalInbox()
    private var session: LanguageModelSession?
    private var sessionIsMockData: Bool?

    init(clock: AssistantClock = .live) {
        self.clock = clock
    }

    nonisolated static let instructions = """
        You are the scheduling assistant inside Shift Scheduler, an app where the user keeps \
        their work shifts. You can look up and change the user's own schedule with your tools.
        When a tool asks for a day or days, copy the user's own words, like "saturday", \
        "December 20", "this week" or "January". Never work out dates yourself.
        Use getSchedule for questions about shifts, days off, what the user is doing on a day, \
        or how many shifts there are. \
        For open questions like the next shift or the next day off, look at "next 30 days" and answer \
        from its "Next shift" or "Next day off" line, which already accounts for the time now. \
        Use getShiftTypes for shift types and their hours. Use getChangeLog only when the user asks what changed.
        To add, switch, cancel or delete a shift, call proposeChange; picking up a shift means add, \
        cancelling means delete. \
        To undo or redo, call proposeUndo; it finds the last change itself, so never read the change log first. \
        Call them straight away: don't ask the user to confirm \
        in chat, because the app shows them a card to confirm. You never apply changes yourself. \
        Only say a change is ready when the tool replies "Drafted". Never say a change was made.
        If the user just says thanks, says hello, or writes something that isn't about their schedule, \
        reply without using tools.
        Only state shifts that a tool returned. If a tool reports a problem, tell the user plainly.
        Answer in one or two short sentences.
        """

    // MARK: - Availability

    func availability() -> AssistantAvailability {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(clock.locale) ? .available : .unsupportedLanguage
        case .unavailable(.deviceNotEligible):
            return .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceNotEnabled
        case .unavailable:
            return .modelNotReady
        }
    }

    func reset() {
        session = nil
        sessionIsMockData = nil
    }

    // MARK: - Responding

    func respond(
        to text: String,
        sources: AssistantSources,
        onEvent: @escaping @Sendable (AssistantEvent) async -> Void
    ) async throws(AssistantError) {
        let available = availability()
        guard available == .available else { throw .unavailable(available) }

        do {
            try await stream(text, sources: sources, onEvent: onEvent)
        } catch .contextFull {
            // Start over once with an empty transcript, then give up.
            logger.info("Context full; retrying in a new session")
            reset()
            try await stream(text, sources: sources, onEvent: onEvent)
        }
    }

    private func stream(
        _ text: String,
        sources: AssistantSources,
        onEvent: @escaping @Sendable (AssistantEvent) async -> Void
    ) async throws(AssistantError) {
        _ = await inbox.take()
        do {
            let session = try await currentSession(for: sources)
            let prompt = Self.prompt(for: text, clock: clock, isFollowUp: Self.hasEarlierTurns(session.transcript))
            for try await snapshot in session.streamResponse(to: prompt) {
                await onEvent(.partial(snapshot.content))
            }
            if let change = await inbox.take() {
                await onEvent(.proposed(change))
            }
        } catch let error as AssistantError {
            throw error
        } catch let error as LanguageModelError {
            throw Self.map(error)
        } catch let error as LanguageModelSession.ToolCallError {
            logger.error("Tool \(error.tool.name) failed: \(error.underlyingError.localizedDescription)")
            throw .toolFailed(error.underlyingError.localizedDescription)
        } catch is CancellationError {
            throw .other("Cancelled")
        } catch {
            throw .other(error.localizedDescription)
        }
    }

    private func currentSession(for sources: AssistantSources) async throws -> LanguageModelSession {
        if let session, sessionIsMockData == sources.isMockData {
            return session
        }
        let shiftTypes = (try? await sources.persistence.loadShiftTypes()) ?? []
        let tools = try Self.tools(sources: sources, shiftTypes: shiftTypes, inbox: inbox, clock: clock)
        let created = LanguageModelSession(tools: tools, instructions: Self.instructions)
        session = created
        sessionIsMockData = sources.isMockData
        return created
    }

    /// The assistant's tools. Shared with the evaluation suite so it scores
    /// exactly what the app ships.
    nonisolated static func tools(
        sources: AssistantSources,
        shiftTypes: [ShiftType],
        inbox: ProposalInbox,
        clock: AssistantClock
    ) throws -> [any Tool] {
        [
            GetScheduleTool(calendarService: sources.calendar, clock: clock),
            GetShiftTypesTool(persistence: sources.persistence),
            GetChangeLogTool(persistence: sources.persistence, clock: clock),
            try ProposeChangeTool(
                shiftTypes: shiftTypes,
                calendarService: sources.calendar,
                inbox: inbox,
                clock: clock
            ),
            ProposeUndoTool(persistence: sources.persistence, inbox: inbox, clock: clock)
        ]
    }

    /// The prompt sent for a user message: today's date, then their words.
    /// Later in a chat the model tends to reuse an earlier lookup's days (a
    /// "next 30 days" lookup answering "this month"), so follow-ups remind it
    /// to look again. The first message goes without, because there the
    /// reminder makes it look things up for "thanks" or "undo that".
    nonisolated static func prompt(for text: String, clock: AssistantClock, isFollowUp: Bool = false) -> String {
        let today = ScheduleDigest.dayLabel(clock.now(), calendar: clock.calendar, locale: clock.locale)
        guard isFollowUp else { return "Today is \(today).\n\(text)" }
        return """
            Today is \(today). If this message asks about the schedule, look it up again, copying the \
            days from this message only, never from earlier messages or answers.
            \(text)
            """
    }

    /// Whether the user has already sent a message in this session.
    nonisolated static func hasEarlierTurns(_ transcript: Transcript) -> Bool {
        transcript.contains { entry in
            if case .prompt = entry { true } else { false }
        }
    }

    private nonisolated static func map(_ error: LanguageModelError) -> AssistantError {
        switch error {
        case .contextSizeExceeded: .contextFull
        case .guardrailViolation, .refusal: .blocked
        case .rateLimited: .rateLimited
        case .unsupportedLanguageOrLocale: .unsupportedLanguage
        case .timeout: .timeout
        default: .other(error.localizedDescription)
        }
    }
}
