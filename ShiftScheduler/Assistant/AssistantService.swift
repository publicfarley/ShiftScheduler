import Foundation
import FoundationModels
import ClaudeForFoundationModels
import OSLog

private nonisolated let logger = Logger(subsystem: "com.shiftscheduler.assistant", category: "AssistantService")

/// Whether the assistant can reach Claude from this build and device.
nonisolated enum AssistantAvailability: Equatable, Sendable {
    case available
    /// No credential: the App Attest client ID isn't set, or a Simulator run
    /// has no `ANTHROPIC_API_KEY`.
    case notConfigured
    /// The device has no Secure Enclave, so it can't use App Attest.
    case attestationUnsupported
}

/// What went wrong with a request, phrased for the user.
nonisolated enum AssistantError: Error, Equatable, Sendable {
    case unavailable(AssistantAvailability)
    case contextFull
    case blocked
    case rateLimited
    case unsupportedLanguage
    case timeout
    case offline
    case attestationFailed
    /// The Claude API turned the request down for a reason the user can't
    /// fix: no credit, a spend limit, a server error. The detail is for logs.
    case serviceUnavailable(String)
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
        case .offline:
            "You're offline. Connect to the internet and try again."
        case .attestationFailed:
            "The assistant couldn't verify this copy of the app. Try again later."
        case .serviceUnavailable:
            "The assistant is temporarily unavailable. Try again later."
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
    /// Graphics for the schedule lookups behind the answer.
    case cards([AssistantCard])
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

/// Owns the `LanguageModelSession`, which runs on Claude Haiku 5.5 through
/// the Claude for Foundation Models package. An actor because the session
/// and its bookkeeping are shared mutable state touched from several tasks.
actor AssistantService: AssistantServiceProtocol {
    /// The model behind the assistant.
    nonisolated static let model = ClaudeModel.haiku5_5

    private let clock: AssistantClock
    private let environment: AssistantEnvironment
    private let inbox = ProposalInbox()
    private let cards = CardInbox()
    private var session: LanguageModelSession?
    private var sessionIsMockData: Bool?

    init(clock: AssistantClock = .live, environment: AssistantEnvironment = .live) {
        self.clock = clock
        self.environment = environment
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
        If they name a type, like "my next night shift" or "my next vacation", use focus nextShift, give it as nextShiftType and answer from that type's line. \
        If they name a weekday, like "my next Saturday shift", use focus nextShift, give the weekday in weekdays and \
        answer from the "Next shift on the weekdays asked for" line. \
        Vacation, Leave and other time off are not work: never count or list them as shifts or working days. \
        Use getShiftTypes for shift types and their hours. Use getChangeLog only when the user asks what changed.
        To add, switch, cancel or delete a shift, call proposeChange; picking up a shift means add, \
        cancelling means delete. \
        To undo or redo, call proposeUndo; it finds the last change itself, so never read the change log first. \
        Call them straight away: don't ask the user to confirm \
        in chat, because the app shows them a card to confirm. You never apply changes yourself. \
        You can draft only one change per message. If the user asks for several, draft the first one only, \
        name it, and tell them to ask for the next after confirming it. \
        If you drafted the wrong change, draft the right one with replacesDraft true. \
        Only say a change is ready when the tool replies "Drafted". Never say a change was made.
        If the user just says thanks, says hello, or writes something that isn't about their schedule, \
        reply without using tools.
        Only state shifts that a tool returned. If a tool reports a problem, tell the user plainly.
        The app shows what getSchedule found as a card under your answer, so answer schedule questions in one \
        short sentence and never list the days or shifts one by one. \
        The exception is a message that also asks for a change: the app then shows only the card to confirm, so write out \
        the shifts and days the user asked about as well as what you drafted. \
        getShiftTypes and getChangeLog have no card, so give every shift type or change the user asked about in your answer.
        """

    // MARK: - Availability

    func availability() -> AssistantAvailability {
        AssistantAuth.availability(environment)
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
        _ = await cards.take()
        do {
            let session = try await currentSession(for: sources)
            let prompt = Self.prompt(for: text, clock: clock, isFollowUp: Self.hasEarlierTurns(session.transcript))
            for try await snapshot in session.streamResponse(to: prompt) {
                await onEvent(.partial(snapshot.content))
            }
            let lookups = await cards.take()
            if !lookups.isEmpty {
                await onEvent(.cards(lookups))
            }
            if let change = await inbox.take() {
                await onEvent(.proposed(change))
            }
        } catch let error as LanguageModelSession.ToolCallError {
            logger.error("Tool \(error.tool.name) failed: \(error.underlyingError.localizedDescription)")
            throw .toolFailed(error.underlyingError.localizedDescription)
        } catch {
            let mapped = Self.map(error)
            if case .serviceUnavailable(let detail) = mapped {
                // API error text carries no user data, and is what's needed to
                // tell "out of credit" from "spend limit" in a TestFlight log.
                logger.error("Claude API refused the request: \(detail, privacy: .public)")
            } else {
                logger.error("Assistant request failed: \(error.localizedDescription)")
            }
            throw mapped
        }
    }

    private func currentSession(for sources: AssistantSources) async throws -> LanguageModelSession {
        if let session, sessionIsMockData == sources.isMockData {
            return session
        }
        guard let auth = AssistantAuth.resolve(environment) else {
            throw AssistantError.unavailable(.notConfigured)
        }
        let shiftTypes = (try? await sources.persistence.loadShiftTypes()) ?? []
        let tools = try Self.tools(sources: sources, shiftTypes: shiftTypes, inbox: inbox, cards: cards, clock: clock)
        let model = ClaudeLanguageModel(name: Self.model, auth: auth.mode)
        let created = LanguageModelSession(model: model, tools: tools, instructions: Self.instructions)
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
        cards: CardInbox,
        clock: AssistantClock
    ) throws -> [any Tool] {
        [
            GetScheduleTool(persistence: sources.persistence, calendarService: sources.calendar, cards: cards, clock: clock),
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

    /// Turns whatever a request threw into something the user can act on.
    nonisolated static func map(_ error: any Error) -> AssistantError {
        switch error {
        case let error as AssistantError:
            error
        case let error as ClaudeError:
            switch error {
            case .missingCredential: .unavailable(.notConfigured)
            case .attestationUnsupported: .unavailable(.attestationUnsupported)
            case .attestationFailed: .attestationFailed
            }
        case let error as LanguageModelError:
            switch error {
            case .contextSizeExceeded: .contextFull
            case .guardrailViolation, .refusal: .blocked
            case .rateLimited: .rateLimited
            case .unsupportedLanguageOrLocale: .unsupportedLanguage
            case .timeout: .timeout
            default: .other(error.localizedDescription)
            }
        case let error as URLError where offlineCodes.contains(error.code):
            .offline
        case is CancellationError:
            .other("Cancelled")
        default:
            isAPIError(error.localizedDescription)
                ? .serviceUnavailable(error.localizedDescription)
                : .other(error.localizedDescription)
        }
    }

    /// Errors the Claude package doesn't map itself reach the app only as
    /// text in the API's "<error type>: <message>" form.
    private nonisolated static func isAPIError(_ description: String) -> Bool {
        apiErrorTypes.contains { description.hasPrefix("\($0): ") }
    }

    private nonisolated static let apiErrorTypes = [
        "invalid_request_error", "permission_error", "not_found_error", "api_error"
    ]

    private nonisolated static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed
    ]
}
