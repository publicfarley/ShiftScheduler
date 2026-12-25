import Foundation
import FoundationModels
import OSLog

private nonisolated let logger = Logger(subsystem: "com.shiftscheduler.assistant", category: "AssistantTools")

/// Everything nondeterministic the tools need, injected so tests can fix it.
nonisolated struct AssistantClock: Sendable {
    var now: @Sendable () -> Date
    var calendar: Calendar
    var locale: Locale

    static let live = AssistantClock(now: { Date() }, calendar: .current, locale: .current)
}

/// Holds the change the model drafted during the current turn, so the shell
/// can show a confirmation card once the response finishes.
actor ProposalInbox {
    private var drafted: PendingChange?

    /// Keeps the first change drafted in a turn, since the app shows a single
    /// card, unless `replacing` says this one corrects it. Repeating that change
    /// can still add a reason to it. Returns the change on the card, which is a
    /// different one when an earlier draft was kept.
    func post(_ change: PendingChange, replacing: Bool) -> PendingChange {
        var kept = change
        if let drafted, drafted.isSameChange(as: change) {
            kept = drafted.takingReason(from: change)
        } else if let drafted, !replacing {
            kept = drafted
        }
        drafted = kept
        return kept
    }

    /// The change left on the card after a draft fails. A failed correction
    /// still means the earlier draft was wrong, so that one is dropped.
    func afterFailure(replacing: Bool) -> PendingChange? {
        if replacing { drafted = nil }
        return drafted
    }

    /// Returns the drafted change, if any, and clears it.
    func take() -> PendingChange? {
        defer { drafted = nil }
        return drafted
    }
}

/// Collects the cards for the lookups made during the current turn, so the
/// shell can show them under the answer once the response finishes.
actor CardInbox {
    private var cards: [AssistantCard] = []

    /// Ignores a card already posted: the model sometimes repeats a lookup.
    func post(_ card: AssistantCard) {
        guard !cards.contains(card) else { return }
        cards.append(card)
    }

    /// Returns the posted cards in order and clears them.
    func take() -> [AssistantCard] {
        defer { cards = [] }
        return cards
    }
}

// MARK: - Day wording

/// How the tools ask the model for days, and how they explain words they
/// couldn't read as a date.
nonisolated enum DateWording {
    static let dayGuide = """
        The day in the user's own words, such as "saturday", "tomorrow", "next friday" or "December 20"
        """
    static let daysGuide = """
        The days in the user's own words, such as "saturday", "in 3 days", "this week", "next 14 days", "January" or "Dec 1 to Dec 14"
        """

    static func problem(_ error: DatePhraseError, plural: Bool) -> String {
        switch error {
        case .unrecognized(let words):
            let examples = plural ? "\"this week\", \"January\" or \"Dec 1 to Dec 14\"" : "\"Friday\" or \"December 20\""
            return "I couldn't tell which \(plural ? "days" : "day") \"\(words)\" means. Ask the user to say it like \(examples)."
        case .invalid(let reason):
            return reason.message
        }
    }
}

// MARK: - getSchedule

/// What the user wants to see, which decides the card under the answer.
@Generable
nonisolated enum ScheduleFocus {
    case schedule
    case nextShift
    case nextDayOff
    case daysOff
}

nonisolated struct GetScheduleTool: Tool {
    let name = "getSchedule"
    let description = "Gets the user's shifts and days off for a range of days, with totals per shift type."

    @Generable
    struct Arguments {
        @Guide(description: DateWording.daysGuide)
        let days: String
        @Guide(description: "Only these weekdays; empty for all", .maximumCount(7))
        let weekdays: [WeekdayArgument]
        @Guide(description: """
            nextShift when the user asks for their next shift or next vacation, nextDayOff for their next day off, \
            daysOff when they ask which days they are off, otherwise schedule
            """)
        let focus: ScheduleFocus
        @Guide(description: "The shift type's title, only when focus is nextShift and the user names a type, like \"my next night shift\" or \"my next vacation\"")
        var nextShiftType: String?
    }

    static let maxDays = 366

    let persistence: any PersistenceServiceProtocol
    let calendarService: any CalendarServiceProtocol
    let cards: CardInbox
    let clock: AssistantClock

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        let calendar = clock.calendar
        logger.debug("getSchedule days=\(arguments.days) weekdays=\(arguments.weekdays.count)")
        let range: DayRange
        var weekdays = Set(arguments.weekdays.map(\.weekday))
        if let period = DatePhrase.weekends(in: arguments.days, today: clock.now(), calendar: calendar) {
            range = period
            weekdays = [.saturday, .sunday]
        } else {
            switch DatePhrase.period(arguments.days, today: clock.now(), calendar: calendar) {
            case .success(let resolved):
                range = resolved
            case .failure(let error):
                return DateWording.problem(error, plural: true)
            }
        }
        guard range.dayCount(calendar: calendar) <= Self.maxDays else {
            return "That range is too long. Ask about a year or less."
        }
        let shifts = try await calendarService.loadShifts(from: range.first, to: range.endExclusive(calendar: calendar))
        let digest = ScheduleDigest.make(
            shifts: shifts,
            range: range,
            weekdays: weekdays,
            calendar: calendar
        )
        // A weekday or weekend filter ("my next Saturday shift") would make the next-shift line wrong.
        var upcoming: UpcomingShifts?
        if weekdays.isEmpty {
            upcoming = try await upcomingShifts(for: range)
        }
        var named: NextOfType?
        let title = arguments.nextShiftType ?? ""
        if arguments.focus == .nextShift, !(title.isEmpty && weekdays.isEmpty),
           let search = NextOfType.search(for: range, weekdays: weekdays, now: clock.now(), calendar: calendar) {
            named = try await next(title, search: search, weekdays: weekdays)
            if named == nil {
                let titles = Set(try await persistence.loadShiftTypes().map(\.title)).sorted()
                guard let known = titles.first(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) else {
                    return Self.unknownType(title, known: titles)
                }
                named = NextOfType(title: known, isTimeOff: false, next: nil, searched: search, isFiltered: !weekdays.isEmpty)
            }
        }
        if let card = card(focus: arguments.focus, digest: digest, upcoming: upcoming, named: named) {
            await cards.post(card)
        }
        let typeLine = named?.render(now: clock.now(), calendar: calendar, locale: clock.locale)
        let upcomingLines = upcoming?.render(now: clock.now(), calendar: calendar, locale: clock.locale)
        let rendered = digest.render(calendar: calendar, locale: clock.locale)
        return [typeLine, upcomingLines, rendered, LookupHint.change].compactMap { $0 }.joined(separator: "\n")
    }

    /// The next shift with this title, or of any type when it's empty. Looks the
    /// title up in the calendar itself, so a type created or renamed during the
    /// chat is found. Nil when no shift in `search` has it.
    private func next(_ title: String, search: DayRange, weekdays: Set<Weekday>) async throws -> NextOfType? {
        let calendar = clock.calendar
        let now = clock.now()
        let shifts = try await calendarService.loadShifts(from: search.first, to: search.endExclusive(calendar: calendar))
        return title.isEmpty
            ? NextOfType.anyWork(shifts: shifts, searched: search, weekdays: weekdays, now: now, calendar: calendar)
            : NextOfType.make(title: title, shifts: shifts, searched: search, weekdays: weekdays, now: now, calendar: calendar)
    }

    private static func unknownType(_ title: String, known: [String]) -> String {
        "\(ProposalError.unknownShiftType(title).message) The types are: \(known.joined(separator: ", ")). "
            + "If the user meant one of these, call getSchedule again with that title; otherwise tell them."
    }

    /// The card for this lookup. A next-day-off question that names weekdays
    /// ("my next Saturday off") has no `upcoming`, so it lists those days.
    /// Nil when the user asked for a next shift or day off and there is none.
    private func card(focus: ScheduleFocus, digest: ScheduleDigest, upcoming: UpcomingShifts?, named: NextOfType?) -> AssistantCard? {
        let now = clock.now()
        if let named {
            return UpcomingCard.next(named, now: now, calendar: clock.calendar, locale: clock.locale).map(AssistantCard.upcoming)
        }
        switch (focus, upcoming) {
        case (.nextShift, let upcoming?):
            return UpcomingCard.nextShift(upcoming, now: now, calendar: clock.calendar, locale: clock.locale).map(AssistantCard.upcoming)
        case (.nextDayOff, let upcoming?):
            return UpcomingCard.nextDayOff(upcoming, now: now, calendar: clock.calendar, locale: clock.locale).map(AssistantCard.upcoming)
        default:
            return .schedule(ScheduleCard(
                digest,
                subject: focus == .nextDayOff || focus == .daysOff ? .daysOff : .shifts,
                today: now,
                calendar: clock.calendar,
                locale: clock.locale
            ))
        }
    }

    /// The current shift, next shift and next day off, for lookups that start
    /// today ("today", "next 30 days", "this month" on the 1st, "next shift").
    /// Worked out in code from the time now, so "When is my next shift?" never
    /// depends on the model scanning day lines or knowing whether today's
    /// shift is over.
    private func upcomingShifts(for range: DayRange) async throws -> UpcomingShifts? {
        let calendar = clock.calendar
        let now = clock.now()
        let today = calendar.startOfDay(for: now)
        guard range.first == today else { return nil }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: UpcomingShifts.horizonDays, to: today) ?? today
        let shifts = try await calendarService.loadShifts(from: yesterday, to: end)
        return UpcomingShifts.make(shifts: shifts, now: now, calendar: calendar)
    }
}

// MARK: - getShiftTypes

nonisolated struct GetShiftTypesTool: Tool {
    let name = "getShiftTypes"
    let description = "Lists the user's shift types with their symbol, hours and location."

    @Generable
    struct Arguments {}

    let persistence: any PersistenceServiceProtocol

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        AssistantFormatting.shiftTypes(try await persistence.loadShiftTypes())
    }
}

// MARK: - getChangeLog

nonisolated struct GetChangeLogTool: Tool {
    let name = "getChangeLog"
    let description = """
        Lists the most recent changes made to the user's schedule, newest first, to answer what changed. \
        Not for undo or redo: proposeUndo finds the change itself.
        """

    @Generable
    struct Arguments {
        @Guide(.range(1...10))
        let limit: Int
    }

    let persistence: any PersistenceServiceProtocol
    let clock: AssistantClock

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        AssistantFormatting.changeLog(
            try await persistence.loadChangeLogEntries(),
            limit: arguments.limit,
            calendar: clock.calendar,
            locale: clock.locale
        ) + "\n" + LookupHint.undo
    }
}

/// Appended to lookup results. After a lookup the small model tends to ask
/// "Do you confirm?" in chat instead of drafting, which leaves no card to
/// tap, so each lookup reminds it which tool drafts the change.
nonisolated enum LookupHint {
    static let change = "(If the user asked to add, switch or delete a shift, call proposeChange now; don't ask them in chat.)"
    static let undo = "(If the user asked to undo, redo or take something back, call proposeUndo now; don't ask them in chat.)"
}

// MARK: - Drafting changes

nonisolated enum DraftWording {
    static let replacesGuide = """
        true only to correct a draft you got wrong in this same message; \
        never for a second change the user asked for
        """
}

/// Shared tail of both drafting tools: post the draft or explain the failure.
/// The wording matters: the model must not tell the user a change is ready
/// unless it was actually drafted.
nonisolated private func report(
    _ result: Result<PendingChange, ProposalError>,
    replacing: Bool,
    inbox: ProposalInbox,
    clock: AssistantClock
) async -> String {
    switch result {
    case .success(let change):
        let onCard = await inbox.post(change, replacing: replacing)
        let summary = AssistantFormatting.describe(onCard, calendar: clock.calendar, locale: clock.locale)
        guard onCard.isSameChange(as: change) else {
            return "NOTHING was drafted for this one. Only one change can be drafted at a time. "
                + "The only card is: \(summary). If that draft was your mistake and this one corrects it, "
                + "call the tool again with replacesDraft true. Otherwise tell the user that is the only change "
                + "on the card, and to ask for the next one after confirming or cancelling it."
        }
        return "Drafted: \(summary). Not applied yet. Tell the user to tap Confirm on the card to apply it."
    case .failure(let error):
        return await reportFailure(error.message, replacing: replacing, inbox: inbox, clock: clock)
    }
}

/// Says that nothing was drafted, and what is on the card if an earlier draft is.
nonisolated private func reportFailure(
    _ message: String,
    replacing: Bool,
    inbox: ProposalInbox,
    clock: AssistantClock
) async -> String {
    guard let onCard = await inbox.afterFailure(replacing: replacing) else {
        return "NOTHING was drafted and there is no card to confirm. \(message)"
    }
    let summary = AssistantFormatting.describe(onCard, calendar: clock.calendar, locale: clock.locale)
    return "NOTHING was drafted for this one. \(message) The only card is: \(summary)."
}

/// Drafts an add, switch or delete for the user to confirm. It never writes:
/// the draft goes to the `ProposalInbox`, and the app applies it only after
/// the user taps Confirm.
nonisolated struct ProposeChangeTool: Tool {
    let name = "proposeChange"
    let description = """
        Drafts adding, switching or deleting a shift on one day, only when the user asks for that change \
        or tells you about one, like "I picked up a night shift on Friday" (add). \
        Never use it to answer a question. The user must confirm it before anything changes.
        """

    let parameters: GenerationSchema

    let calendarService: any CalendarServiceProtocol
    let inbox: ProposalInbox
    let clock: AssistantClock
    let shiftTypes: [ShiftType]

    /// `shiftTypes` restricts the `shiftType` argument to these titles.
    init(
        shiftTypes: [ShiftType],
        calendarService: any CalendarServiceProtocol,
        inbox: ProposalInbox,
        clock: AssistantClock
    ) throws {
        self.shiftTypes = shiftTypes
        self.calendarService = calendarService
        self.inbox = inbox
        self.clock = clock
        self.parameters = try Self.schema(titles: shiftTypes.map(\.title))
    }

    /// Kinds this tool drafts; undo and redo have their own tool.
    static let kinds: [ChangeKind] = [.add, .switchType, .delete]

    /// `day` and `shiftType` are required: the on-device model tends to leave
    /// out optional properties, which made it draft nothing.
    static func schema(titles: [String]) throws -> GenerationSchema {
        let uniqueTitles = Array(Set(titles)).sorted()
        let properties = [
            DynamicGenerationSchema.Property(
                name: "kind",
                schema: DynamicGenerationSchema(name: "ChangeKind", anyOf: kinds.map(\.rawValue))
            ),
            DynamicGenerationSchema.Property(
                name: "day",
                description: DateWording.dayGuide,
                schema: DynamicGenerationSchema(type: String.self)
            ),
            DynamicGenerationSchema.Property(
                name: "shiftType",
                description: "The new type for add or switchType; the shift to remove for delete",
                schema: uniqueTitles.isEmpty
                    ? DynamicGenerationSchema(type: String.self)
                    : DynamicGenerationSchema(name: "ShiftTypeTitle", anyOf: uniqueTitles)
            ),
            DynamicGenerationSchema.Property(
                name: "reason",
                description: "The user's reason, if they gave one",
                schema: DynamicGenerationSchema(type: String.self),
                isOptional: true
            ),
            DynamicGenerationSchema.Property(
                name: "replacesDraft",
                description: DraftWording.replacesGuide,
                schema: DynamicGenerationSchema(type: Bool.self),
                isOptional: true
            )
        ]
        return try GenerationSchema(
            root: DynamicGenerationSchema(name: "ProposeChangeArguments", properties: properties),
            dependencies: []
        )
    }

    @concurrent
    func call(arguments: GeneratedContent) async throws -> String {
        logger.debug("proposeChange arguments=\(arguments.jsonString)")
        let rawKind = try arguments.value(String.self, forProperty: "kind")
        guard let kind = ChangeKind(rawValue: rawKind), Self.kinds.contains(kind) else {
            return "NOTHING was drafted. Unknown change kind \(rawKind)."
        }
        let dayWords = try arguments.value(String.self, forProperty: "day")
        let shiftTypeName = try arguments.value(String.self, forProperty: "shiftType")
        let reason = try arguments.value(String?.self, forProperty: "reason")
        let replacing = try arguments.value(Bool?.self, forProperty: "replacesDraft") ?? false

        let calendar = clock.calendar
        let day: Date
        switch DatePhrase.day(dayWords, today: clock.now(), calendar: calendar) {
        case .success(let resolved):
            day = resolved
        case .failure(let error):
            return await reportFailure(DateWording.problem(error, plural: false), replacing: replacing, inbox: inbox, clock: clock)
        }
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let shiftsOnDay = try await calendarService.loadShifts(from: day, to: end)
            .filter { calendar.isDate($0.date, inSameDayAs: day) }

        let result = ChangeProposal.draft(
            ChangeProposal.Request(kind: kind, day: day, shiftTypeName: shiftTypeName, reason: reason),
            shiftsOnDay: shiftsOnDay,
            shiftTypes: shiftTypes,
            undoStack: [],
            redoStack: [],
            dayLabel: ScheduleDigest.dayLabel(day, calendar: calendar, locale: clock.locale)
        )
        return await report(result, replacing: replacing, inbox: inbox, clock: clock)
    }
}

/// Drafts undoing or redoing the most recent change, for the user to confirm.
nonisolated struct ProposeUndoTool: Tool {
    let name = "proposeUndo"
    let description = """
        Drafts undoing or redoing the user's most recent schedule change, when they say undo, redo, \
        revert or take it back. It finds that change itself, so call it right away without looking \
        anything up first. The user must confirm it.
        """

    @Generable
    enum Direction {
        case undo
        case redo
    }

    @Generable
    struct Arguments {
        let direction: Direction
        @Guide(description: DraftWording.replacesGuide)
        var replacesDraft: Bool?
    }

    let persistence: any PersistenceServiceProtocol
    let inbox: ProposalInbox
    let clock: AssistantClock

    @concurrent
    func call(arguments: Arguments) async throws -> String {
        let (undoStack, redoStack) = try await persistence.loadUndoRedoStacks()
        let kind: ChangeKind = arguments.direction == .undo ? .undo : .redo
        let result = ChangeProposal.draft(
            ChangeProposal.Request(kind: kind, day: nil, shiftTypeName: nil, reason: nil),
            shiftsOnDay: [],
            shiftTypes: [],
            undoStack: undoStack,
            redoStack: redoStack,
            dayLabel: ""
        )
        return await report(result, replacing: arguments.replacesDraft ?? false, inbox: inbox, clock: clock)
    }
}
