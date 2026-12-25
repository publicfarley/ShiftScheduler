import Testing
import Foundation
import FoundationModels
@testable import ShiftScheduler

/// Calls each tool directly against mock services with a fixed clock.
/// No language model is involved.
@Suite("Assistant tools")
@MainActor
struct AssistantToolsTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 1
        return calendar
    }

    private static func date(_ month: Int, _ day: Int, hour: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    /// Tuesday, December 1, 2026 at 15:00 UTC.
    private static func clock() throws -> AssistantClock {
        let now = try date(12, 1, hour: 15)
        return AssistantClock(now: { now }, calendar: calendar, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static let general = LocationBuilder(name: "General", address: "1 Main St").build()
    private static let day = ShiftTypeBuilder(
        symbol: "D",
        duration: .specified(.scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 19, minute: 0))),
        title: "Day",
        location: general
    ).build()
    private static let night = ShiftTypeBuilder(
        symbol: "N",
        duration: .specified(.scheduled(from: HourMinuteTime(hour: 19, minute: 0), to: HourMinuteTime(hour: 7, minute: 0))),
        title: "Night",
        location: general
    ).build()

    private static func shift(_ type: ShiftType, _ month: Int, _ day: Int, id: String) throws -> ScheduledShift {
        ScheduledShift(eventIdentifier: id, shiftType: type, date: try date(month, day))
    }

    private static func calendarService(_ shifts: [ScheduledShift]) -> MockCalendarService {
        let service = MockCalendarService()
        service.mockShifts = shifts
        return service
    }

    private static func persistence(types: [ShiftType] = [day, night]) -> MockPersistenceService {
        let service = MockPersistenceService()
        service.mockShiftTypes = types
        return service
    }

    // MARK: - getSchedule

    @Test("getSchedule resolves the upcoming Saturday and reports its shift")
    func scheduleForSaturday() async throws {
        let tool = GetScheduleTool(
            persistence: Self.persistence(),
            calendarService: Self.calendarService([try Self.shift(Self.night, 12, 5, id: "sat")]),
            cards: CardInbox(),
            clock: try Self.clock()
        )
        let output = try await tool.call(arguments: .init(days: "saturday", weekdays: [], focus: .schedule))
        #expect(output == """
        Sat, Dec 5, 2026 to Sat, Dec 5, 2026 (1 day)
        Shift types: N = Night 19:00–07:00 at General
        Working (1 day): Sat, Dec 5 N
        Off (0 days): none
        Totals: 1 shift: Night (N) 1; days off 0
        \(LookupHint.change)
        """)
    }

    @Test("getSchedule reads weekends in a period as that period's Saturdays and Sundays")
    func scheduleForWeekendsInMonth() async throws {
        let shifts = try [4, 5, 13].map { try Self.shift(Self.night, 12, $0, id: "n\($0)") }
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService(shifts), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "weekend shifts this month", weekdays: [], focus: .schedule))
        #expect(output.hasPrefix("Tue, Dec 1, 2026 to Thu, Dec 31, 2026"))
        #expect(output.contains("Working (2 days): Sat, Dec 5 N; Sun, Dec 13 N\n"))
        #expect(output.contains("Totals: 2 shifts: Night (N) 2; days off 6"))
    }

    @Test("getSchedule counts a whole month in code")
    func scheduleForMonth() async throws {
        let shifts = try [4, 5, 12].map { try Self.shift(Self.night, 12, $0, id: "n\($0)") }
            + [try Self.shift(Self.day, 12, 31, id: "d31"), try Self.shift(Self.day, 1, 1, id: "jan")]
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService(shifts), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "December", weekdays: [], focus: .schedule))
        #expect(output.hasSuffix("Totals: 4 shifts: Night (N) 3, Day (D) 1; days off 27\n\(LookupHint.change)"))
    }

    @Test("getSchedule leads with the next shift and day off for lookups starting today")
    func scheduleNextShift() async throws {
        let shifts = [try Self.shift(Self.day, 12, 11, id: "d11"), try Self.shift(Self.night, 12, 4, id: "n4")]
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService(shifts), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "next shift", weekdays: [], focus: .schedule))
        #expect(output.hasPrefix("""
            Next shift: Night (N) 19:00–07:00 at General on Fri, Dec 4, 2026 (in 3 days)
            Next day off: Tue, Dec 1, 2026 (today)
            Tue, Dec 1, 2026 to Wed, Dec 30, 2026 (30 days)
            """))
    }

    @Test("getSchedule reads a day label copied from the prompt")
    func scheduleDayLabel() async throws {
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService([try Self.shift(Self.day, 12, 3, id: "d3")]), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "Thu, Dec 3, 2026", weekdays: [], focus: .schedule))
        #expect(output.hasPrefix("Thu, Dec 3, 2026 to Thu, Dec 3, 2026 (1 day)\n"))
        #expect(output.contains("Working (1 day): Thu, Dec 3 D\n"))
    }

    @Test("getSchedule turns an impossible date into a message instead of throwing")
    func scheduleBadDate() async throws {
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService([]), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "February 30 2026", weekdays: [], focus: .schedule))
        #expect(output == "2026-2-30 is not a real date")
    }

    @Test("getSchedule asks for other wording when it can't read the days")
    func scheduleUnreadable() async throws {
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService([]), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "whenever", weekdays: [], focus: .schedule))
        #expect(output == "I couldn't tell which days \"whenever\" means. Ask the user to say it like \"this week\", \"January\" or \"Dec 1 to Dec 14\".")
    }

    @Test("getSchedule refuses ranges over a year")
    func scheduleTooLong() async throws {
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService([]), cards: CardInbox(), clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "next 400 days", weekdays: [], focus: .schedule))
        #expect(output == "That range is too long. Ask about a year or less.")
    }

    // MARK: - Cards

    /// The cards posted by one getSchedule lookup.
    private static func cards(
        days: String,
        weekdays: [WeekdayArgument] = [],
        focus: ScheduleFocus,
        nextShiftType: String? = nil,
        shifts: [ScheduledShift]
    ) async throws -> [AssistantCard] {
        let inbox = CardInbox()
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: calendarService(shifts), cards: inbox, clock: try clock())
        _ = try await tool.call(arguments: .init(days: days, weekdays: weekdays, focus: focus, nextShiftType: nextShiftType))
        return await inbox.take()
    }

    @Test("A schedule lookup posts a schedule card")
    func scheduleCard() async throws {
        let cards = try await Self.cards(days: "December", focus: .schedule, shifts: [try Self.shift(Self.night, 12, 4, id: "n4")])
        guard case .schedule(let card)? = cards.first else { Issue.record("Expected a schedule card, got \(cards)"); return }
        #expect(cards.count == 1)
        #expect(card.title == "December 2026")
        #expect(card.shiftCount == 1)
    }

    @Test("A next-shift lookup posts only the next shift, not the month searched")
    func nextShiftCard() async throws {
        let cards = try await Self.cards(days: "next 30 days", focus: .nextShift, shifts: [try Self.shift(Self.night, 12, 4, id: "n4")])
        guard case .upcoming(let card)? = cards.first else { Issue.record("Expected an upcoming card, got \(cards)"); return }
        #expect(card.title == "Night")
        #expect(card.countdown == "In 3 days")
    }

    @Test("A next-day-off lookup posts the day off")
    func nextDayOffCard() async throws {
        let cards = try await Self.cards(days: "next 30 days", focus: .nextDayOff, shifts: [try Self.shift(Self.day, 12, 1, id: "d1")])
        guard case .upcoming(let card)? = cards.first else { Issue.record("Expected an upcoming card, got \(cards)"); return }
        #expect(card.heading == "Next day off")
        #expect(card.countdown == "Tomorrow")
    }

    @Test("The next shift on a given weekday skips other days, time off and one already started")
    func nextTuesday() async throws {
        // It is 15:00 on Tuesday, December 1, and that day's shift began at 07:00.
        let shifts = [
            try Self.shift(Self.day, 12, 1, id: "d1"), try Self.shift(Self.night, 12, 3, id: "n3"),
            try Self.shift(Self.vacation, 12, 8, id: "v8"), try Self.shift(Self.day, 12, 15, id: "d15")
        ]
        let result = try await Self.next(nil, weekdays: [.tuesday], shifts: shifts)
        #expect(result.output.hasPrefix("Next shift on the weekdays asked for: Day (D) 07:00–19:00 at General on Tue, Dec 15, 2026 (in 14 days)\n"))
        #expect(result.card?.heading == "Next shift")
        #expect(result.card?.day.date == (try Self.date(12, 15)))
    }

    @Test("No card when the weekday asked for has no shift coming up")
    func nextTuesdayMissing() async throws {
        let shifts = [try Self.shift(Self.day, 12, 1, id: "d1"), try Self.shift(Self.night, 12, 3, id: "n3")]
        let inbox = CardInbox()
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService(shifts), cards: inbox, clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "next 30 days", weekdays: [.tuesday], focus: .nextShift))
        #expect(output.hasPrefix("Next shift on the weekdays asked for: none scheduled through Sun, Feb 28, 2027\n"))
        #expect(await inbox.take().isEmpty)
    }

    @Test("Asking for the next shift of a type skips earlier shifts of other types")
    func nextShiftOfType() async throws {
        let shifts = [try Self.shift(Self.day, 12, 3, id: "d3"), try Self.shift(Self.night, 12, 8, id: "n8")]
        let inbox = CardInbox()
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService(shifts), cards: inbox, clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "next 30 days", weekdays: [], focus: .nextShift, nextShiftType: "night"))
        #expect(output.hasPrefix("Next Night shift: Night (N) 19:00–07:00 at General on Tue, Dec 8, 2026 (in 7 days)\nNext shift: Day (D)"))
        guard case .upcoming(let card)? = await inbox.take().first else { Issue.record("Expected an upcoming card"); return }
        #expect(card.title == "Night")
        #expect(card.countdown == "In 7 days")
    }

    @Test("No card for another type when the type asked for has no shift coming up")
    func nextShiftOfTypeMissing() async throws {
        let shifts = [try Self.shift(Self.day, 12, 3, id: "d3")]
        #expect(try await Self.cards(days: "next 30 days", focus: .nextShift, nextShiftType: "Night", shifts: shifts).isEmpty)
    }

    @Test("An unknown type for the next shift names the real ones and shows no card")
    func nextShiftOfUnknownType() async throws {
        let inbox = CardInbox()
        let shifts = [try Self.shift(Self.day, 12, 3, id: "d3")]
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService(shifts), cards: inbox, clock: try Self.clock())
        let output = try await tool.call(arguments: .init(days: "next 30 days", weekdays: [], focus: .nextShift, nextShiftType: "Twilight"))
        #expect(output.hasPrefix("There is no shift type called Twilight. The types are: Day, Night."))
        #expect(await inbox.take().isEmpty)
    }

    private static let vacation = ShiftTypeBuilder(symbol: "V", duration: .specified(.allDay), title: "Vacation", location: general).build()

    /// The output and card of a next-shift lookup, naming a type if given.
    private static func next(
        _ type: String?, days: String = "next 30 days", weekdays: [WeekdayArgument] = [], shifts: [ScheduledShift]
    ) async throws -> (output: String, card: UpcomingCard?) {
        let inbox = CardInbox()
        let tool = GetScheduleTool(persistence: persistence(), calendarService: calendarService(shifts), cards: inbox, clock: try clock())
        let output = try await tool.call(arguments: .init(days: days, weekdays: weekdays, focus: .nextShift, nextShiftType: type))
        guard case .upcoming(let card)? = await inbox.take().first else { return (output, nil) }
        return (output, card)
    }

    @Test("The next vacation is found, though it isn't work")
    func nextVacation() async throws {
        let shifts = [try Self.shift(Self.day, 12, 3, id: "d3"), try Self.shift(Self.vacation, 12, 14, id: "v14")]
        let result = try await Self.next("vacation", shifts: shifts)
        #expect(result.output.hasPrefix("Next Vacation: Vacation (V) All day at General on Mon, Dec 14, 2026 (in 13 days)\n"))
        #expect(result.card?.heading == "Next time off")
        #expect(result.card?.title == "Vacation")
    }

    @Test("A type created during the chat is found from the calendar")
    func nextShiftOfNewType() async throws {
        let twilight = ShiftTypeBuilder(symbol: "T", duration: .specified(.scheduled(from: HourMinuteTime(hour: 17, minute: 0), to: HourMinuteTime(hour: 23, minute: 0))), title: "Twilight", location: Self.general).build()
        let result = try await Self.next("Twilight", shifts: [try Self.shift(twilight, 12, 9, id: "t9")])
        #expect(result.output.hasPrefix("Next Twilight shift: "))
        #expect(result.card?.title == "Twilight")
    }

    @Test("The next Saturday night shift skips Saturdays of another type and nights on other days")
    func nextSaturdayNight() async throws {
        let shifts = [
            try Self.shift(Self.night, 12, 3, id: "n3"), try Self.shift(Self.day, 12, 5, id: "d5"), try Self.shift(Self.night, 12, 12, id: "n12")
        ]
        let result = try await Self.next("Night", weekdays: [.saturday], shifts: shifts)
        #expect(result.output.hasPrefix("Next Night shift on the weekdays asked for: Night (N) 19:00–07:00 at General on Sat, Dec 12, 2026 (in 11 days)\n"))
        #expect(result.card?.day.date == (try Self.date(12, 12)))
    }

    @Test("The first shift of a type in a later period isn't called the next one")
    func firstNightInJanuary() async throws {
        let january = try #require(Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 5)))
        let shifts = [try Self.shift(Self.night, 12, 3, id: "n3"), ScheduledShift(eventIdentifier: "j5", shiftType: Self.night, date: january)]
        let result = try await Self.next("Night", days: "January", shifts: shifts)
        #expect(result.output.hasPrefix("First Night shift from Fri, Jan 1, 2027: Night (N) 19:00–07:00 at General on Tue, Jan 5, 2027 (in 35 days)\n"))
        #expect(result.card?.heading == "Upcoming shift")
    }

    @Test("The first shift in a later period is never one from after it", arguments: [nil, "Night"] as [String?])
    func nothingInJanuary(type: String?) async throws {
        let february = try #require(Self.calendar.date(from: DateComponents(year: 2027, month: 2, day: 13)))
        let shifts = [ScheduledShift(eventIdentifier: "f13", shiftType: Self.night, date: february)]
        let result = try await Self.next(type, days: "January", weekdays: [.saturday], shifts: shifts)
        let name = type.map { "\($0) shift" } ?? "shift"
        #expect(result.output.hasPrefix(
            "First \(name) from Fri, Jan 1, 2027 on the weekdays asked for: none scheduled through Sun, Jan 31, 2027\n"))
        #expect(result.card == nil)
    }

    @Test("Naming the weekday as the day still finds a shift later today, or weeks away", arguments: ["next tuesday", "tuesday"])
    func weekdayAsDay(days: String) async throws {
        // It is 15:00 on Tuesday, December 1.
        let tonight = try await Self.next(nil, days: days, weekdays: [.tuesday], shifts: [try Self.shift(Self.night, 12, 1, id: "n1")])
        #expect(tonight.output.hasPrefix("Next shift on the weekdays asked for: Night (N) 19:00–07:00 at General on Tue, Dec 1, 2026 (today)\n"))
        #expect(tonight.card?.countdown == "Today")
        let later = try await Self.next(nil, days: days, weekdays: [.tuesday], shifts: [try Self.shift(Self.night, 12, 22, id: "n22")])
        #expect(later.card?.countdown == "In 21 days")
    }

    @Test("Asking which Saturdays are off lists those, not the worked ones")
    func saturdaysOffCard() async throws {
        let cards = try await Self.cards(days: "December", weekdays: [.saturday], focus: .daysOff, shifts: [try Self.shift(Self.night, 12, 5, id: "s5")])
        guard case .schedule(let card)? = cards.first, case .list(let days) = card.layout else {
            Issue.record("Expected a schedule list, got \(cards)"); return
        }
        #expect(days.map(\.date) == [try Self.date(12, 12), try Self.date(12, 19), try Self.date(12, 26)])
    }

    @Test("The next Saturday off lists the Saturdays off, not the worked ones")
    func nextSaturdayOffCard() async throws {
        let shifts = [try Self.shift(Self.night, 12, 5, id: "s5"), try Self.shift(Self.night, 12, 12, id: "s12")]
        let cards = try await Self.cards(days: "next 30 days", weekdays: [.saturday], focus: .nextDayOff, shifts: shifts)
        guard case .schedule(let card)? = cards.first, case .list(let days) = card.layout else {
            Issue.record("Expected a schedule list, got \(cards)"); return
        }
        #expect(days.map(\.date) == [try Self.date(12, 19), try Self.date(12, 26)])
    }

    @Test("No card when there is no next shift, or the days can't be read")
    func noCard() async throws {
        #expect(try await Self.cards(days: "next 30 days", focus: .nextShift, shifts: []).isEmpty)
        #expect(try await Self.cards(days: "whenever", focus: .schedule, shifts: []).isEmpty)
    }

    @Test("A repeated lookup shows its card once, and taking the cards clears them")
    func cardInbox() async throws {
        let inbox = CardInbox()
        let tool = GetScheduleTool(persistence: Self.persistence(), calendarService: Self.calendarService([]), cards: inbox, clock: try Self.clock())
        for days in ["December", "December", "January"] {
            _ = try await tool.call(arguments: .init(days: days, weekdays: [], focus: .schedule))
        }
        #expect(await inbox.take().count == 2)
        #expect(await inbox.take().isEmpty)
    }

    // MARK: - getShiftTypes / getChangeLog

    @Test("getShiftTypes lists each type on one line, sorted by title")
    func shiftTypes() async throws {
        let output = try await GetShiftTypesTool(persistence: Self.persistence(types: [Self.night, Self.day])).call(arguments: .init())
        #expect(output == "Day (D) 07:00–19:00 at General\nNight (N) 19:00–07:00 at General")
    }

    @Test("getChangeLog returns the newest entries first, up to the limit")
    func changeLog() async throws {
        let persistence = Self.persistence()
        persistence.mockChangeLogEntries = [
            ChangeLogEntry(timestamp: try Self.date(11, 30), userId: UUID(), userDisplayName: "Sam", changeType: .created,
                           scheduledShiftDate: try Self.date(12, 3), newShiftSnapshot: ShiftSnapshot(from: Self.day)),
            ChangeLogEntry(timestamp: try Self.date(12, 1), userId: UUID(), userDisplayName: "Sam", changeType: .switched,
                           scheduledShiftDate: try Self.date(12, 4), oldShiftSnapshot: ShiftSnapshot(from: Self.night),
                           newShiftSnapshot: ShiftSnapshot(from: Self.day), reason: "swap")
        ]
        let tool = GetChangeLogTool(persistence: persistence, clock: try Self.clock())
        #expect(try await tool.call(arguments: .init(limit: 1)) == "Fri, Dec 4, 2026: Switched Night → Day by Sam (swap)\n\(LookupHint.undo)")
    }

    // MARK: - proposeChange

    private static func propose(
        _ properties: KeyValuePairs<String, any ConvertibleToGeneratedContent>,
        shifts: [ScheduledShift] = []
    ) async throws -> (output: String, drafted: PendingChange?, calendar: MockCalendarService) {
        let calendarService = Self.calendarService(shifts)
        let inbox = ProposalInbox()
        let tool = try ProposeChangeTool(
            shiftTypes: [Self.day, Self.night],
            calendarService: calendarService,
            inbox: inbox,
            clock: try Self.clock()
        )
        let output = try await tool.call(arguments: GeneratedContent(properties: properties))
        return (output, await inbox.take(), calendarService)
    }

    @Test("proposeChange drafts a switch on the upcoming Friday and writes nothing")
    func proposeSwitch() async throws {
        let friday = try Self.shift(Self.night, 12, 4, id: "fri")
        let result = try await Self.propose(
            ["kind": "switchType", "day": "friday", "shiftType": "Day", "reason": "swapped with Sam"],
            shifts: [friday]
        )
        #expect(result.drafted == .switchType(shift: friday, to: Self.day, reason: "swapped with Sam"))
        #expect(result.output == "Drafted: Switch Fri, Dec 4, 2026 from Night to Day. Not applied yet. Tell the user to tap Confirm on the card to apply it.")
        #expect(result.calendar.updateShiftEventCallCount == 0)
        #expect(result.calendar.createShiftEventCallCount == 0)
        #expect(result.calendar.deleteShiftEventCallCount == 0)
    }

    @Test("proposeChange only looks at shifts starting on the target day")
    func proposeIgnoresNeighbours() async throws {
        let saturday = try Self.shift(Self.night, 12, 5, id: "sat")
        let result = try await Self.propose(
            ["kind": "delete", "day": "friday", "shiftType": "Night"],
            shifts: [saturday]
        )
        #expect(result.drafted == nil)
        #expect(result.output == "NOTHING was drafted and there is no card to confirm. There is no shift on Fri, Dec 4, 2026.")
    }

    @Test("proposeChange drafts nothing when it can't read the day")
    func proposeUnreadableDay() async throws {
        let result = try await Self.propose(["kind": "add", "day": "someday soon", "shiftType": "Day"])
        #expect(result.drafted == nil)
        #expect(result.output == "NOTHING was drafted and there is no card to confirm. I couldn't tell which day \"someday soon\" means. Ask the user to say it like \"Friday\" or \"December 20\".")
    }

    @Test("proposeChange drafts an add on a date written out in words")
    func proposeAddOnDate() async throws {
        let result = try await Self.propose(["kind": "add", "day": "December 20", "shiftType": "Night"])
        #expect(result.drafted == .add(date: try Self.date(12, 20), shiftType: Self.night, notes: nil))
    }

    @Test("Only the first change in a message is drafted, and the refusal names the one on the card")
    func oneDraftPerMessage() async throws {
        let friday = try Self.shift(Self.night, 12, 4, id: "fri")
        let saturday = try Self.shift(Self.night, 12, 5, id: "sat")
        let inbox = ProposalInbox()
        let tool = try ProposeChangeTool(
            shiftTypes: [Self.day, Self.night],
            calendarService: Self.calendarService([friday, saturday]),
            inbox: inbox,
            clock: try Self.clock()
        )
        func delete(_ day: String) async throws -> String {
            try await tool.call(arguments: GeneratedContent(properties: ["kind": "delete", "day": day, "shiftType": "Night"]))
        }

        #expect(try await delete("friday").hasPrefix("Drafted: Delete Night on Fri, Dec 4, 2026."))
        let second = try await delete("saturday")
        #expect(second.hasPrefix("NOTHING was drafted for this one."))
        #expect(second.contains("The only card is: Delete Night on Fri, Dec 4, 2026."))
        // Repeating the same draft isn't a second change.
        #expect(try await delete("friday").hasPrefix("Drafted:"))
        #expect(await inbox.take() == .delete(shift: friday, reason: nil))

        // The next message starts afresh.
        #expect(try await delete("saturday").hasPrefix("Drafted:"))
    }

    /// Drafts against a calendar that gives every shift a new `id` on each load,
    /// as the real one does.
    private static func draft(
        _ inbox: ProposalInbox,
        kind: String,
        day: String,
        type: String = "Night",
        reason: String? = nil,
        replacesDraft: Bool? = nil
    ) async throws -> String {
        let shifts = [try shift(night, 12, 4, id: "fri"), try shift(night, 12, 5, id: "sat")]
        let tool = try ProposeChangeTool(
            shiftTypes: [Self.day, night], calendarService: calendarService(shifts), inbox: inbox, clock: try clock()
        )
        var json = ["\"kind\": \"\(kind)\"", "\"day\": \"\(day)\"", "\"shiftType\": \"\(type)\""]
        if let reason { json.append("\"reason\": \"\(reason)\"") }
        if let replacesDraft { json.append("\"replacesDraft\": \(replacesDraft)") }
        return try await tool.call(arguments: GeneratedContent(json: "{\(json.joined(separator: ", "))}"))
    }

    @Test("Repeating a draft is not refused when the calendar reloads the shift with a new id", arguments: [
        ("delete", "Night"), ("switchType", "Day"), ("add", "Day")
    ])
    func repeatedDraft(kind: String, type: String) async throws {
        let inbox = ProposalInbox()
        #expect(try await Self.draft(inbox, kind: kind, day: "friday", type: type).hasPrefix("Drafted:"))
        #expect(try await Self.draft(inbox, kind: kind, day: "friday", type: type, reason: "sick").hasPrefix("Drafted:"))
        // The reason counts whichever draft gave it, even a repeat marked as a correction.
        #expect(try await Self.draft(inbox, kind: kind, day: "friday", type: type, replacesDraft: true).hasPrefix("Drafted:"))
        #expect(try await Self.draft(inbox, kind: kind, day: "friday", type: type).hasPrefix("Drafted:"))
        let reason: String? = switch await inbox.take() {
        case .add(_, _, let notes): notes
        case .switchType(_, _, let reason), .delete(_, let reason): reason
        default: nil
        }
        #expect(reason == "sick")
    }

    @Test("A correction replaces the draft on the card")
    func correctedDraft() async throws {
        let inbox = ProposalInbox()
        _ = try await Self.draft(inbox, kind: "delete", day: "friday")
        let refused = try await Self.draft(inbox, kind: "delete", day: "saturday")
        #expect(refused.contains("replacesDraft true"))
        let corrected = try await Self.draft(inbox, kind: "delete", day: "saturday", replacesDraft: true)
        #expect(corrected.hasPrefix("Drafted: Delete Night on Sat, Dec 5, 2026."))
        guard case .delete(let shift, _)? = await inbox.take() else { Issue.record("Expected a delete"); return }
        #expect(shift.eventIdentifier == "sat")
    }

    @Test("A correction that can't be drafted takes the wrong draft off the card")
    func failedCorrection() async throws {
        let inbox = ProposalInbox()
        _ = try await Self.draft(inbox, kind: "delete", day: "friday")
        let output = try await Self.draft(inbox, kind: "delete", day: "sunday", replacesDraft: true)
        #expect(output == "NOTHING was drafted and there is no card to confirm. There is no shift on Sun, Dec 6, 2026.")
        #expect(await inbox.take() == nil)
    }

    @Test("A failed second change says the first is still on the card")
    func failedSecondChange() async throws {
        let inbox = ProposalInbox()
        _ = try await Self.draft(inbox, kind: "delete", day: "friday")
        let output = try await Self.draft(inbox, kind: "delete", day: "sunday")
        #expect(output == "NOTHING was drafted for this one. There is no shift on Sun, Dec 6, 2026. "
            + "The only card is: Delete Night on Fri, Dec 4, 2026.")
        #expect(await inbox.take() != nil)
    }

    @Test("An undo can replace a wrong draft")
    func undoReplacesDraft() async throws {
        let persistence = Self.persistence()
        let entry = ChangeLogEntry(timestamp: try Self.date(12, 1), userId: UUID(), userDisplayName: "Sam", changeType: .created,
                                   scheduledShiftDate: try Self.date(12, 3), newShiftSnapshot: ShiftSnapshot(from: Self.day))
        persistence.mockUndoStack = [entry]
        let inbox = ProposalInbox()
        _ = try await Self.draft(inbox, kind: "delete", day: "friday")
        let tool = ProposeUndoTool(persistence: persistence, inbox: inbox, clock: try Self.clock())
        _ = try await tool.call(arguments: .init(direction: .undo, replacesDraft: true))
        #expect(await inbox.take() == .undo(entry))
    }

    @Test("Switching an empty day drafts nothing, but says to add when the user wants to work that day")
    func switchOnEmptyDay() async throws {
        // "Put me on nights December 20", which the model reads as a switch.
        let result = try await Self.propose(["kind": "switchType", "day": "December 20", "shiftType": "Night"])
        #expect(result.drafted == nil)
        #expect(result.output.hasPrefix("NOTHING was drafted and there is no card to confirm. There is no shift on Sun, Dec 20, 2026 to switch."))
        #expect(result.output.contains("call proposeChange again now with kind add and shiftType Night"))
        #expect(result.output.contains("don't add one"))
    }

    @Test("proposeChange refuses undo, which has its own tool")
    func proposeChangeRejectsUndo() async throws {
        let result = try await Self.propose(["kind": "undo", "day": "today", "shiftType": "Day"])
        #expect(result.drafted == nil)
        #expect(result.output.hasPrefix("NOTHING was drafted."))
    }

    @Test("proposeUndo drafts an undo from the persisted undo stack, and reports an empty redo stack")
    func proposeUndo() async throws {
        let persistence = Self.persistence()
        let entry = ChangeLogEntry(timestamp: try Self.date(12, 1), userId: UUID(), userDisplayName: "Sam", changeType: .created,
                                   scheduledShiftDate: try Self.date(12, 3), newShiftSnapshot: ShiftSnapshot(from: Self.day))
        persistence.mockUndoStack = [entry]
        let inbox = ProposalInbox()
        let tool = ProposeUndoTool(persistence: persistence, inbox: inbox, clock: try Self.clock())

        let undo = try await tool.call(arguments: .init(direction: .undo))
        #expect(await inbox.take() == .undo(entry))
        #expect(undo.hasPrefix("Drafted: Undo: Created Day on Thu, Dec 3, 2026."))

        let redo = try await tool.call(arguments: .init(direction: .redo))
        #expect(await inbox.take() == nil)
        #expect(redo == "NOTHING was drafted and there is no card to confirm. There is nothing to redo.")
    }

    @Test("The shiftType argument is limited to the user's shift type titles")
    func schemaListsTitles() throws {
        let schema = try ProposeChangeTool.schema(titles: ["Night", "Day", "Night"])
        let description = schema.debugDescription
        #expect(description.contains("Day"))
        #expect(description.contains("Night"))
        #expect(description.contains("switchType"))
    }

    @Test("With no shift types the schema still builds")
    func schemaWithoutTypes() throws {
        _ = try ProposeChangeTool.schema(titles: [])
    }

    // MARK: - Prompt

    @Test("The first message of a chat is today's date and the user's words")
    func firstMessagePrompt() throws {
        let prompt = AssistantService.prompt(for: "how many shifts this month", clock: try Self.clock())
        #expect(prompt == "Today is Tue, Dec 1, 2026.\nhow many shifts this month")
    }

    @Test("A follow-up reminds the model to look the days up again from this message")
    func followUpPrompt() throws {
        let prompt = AssistantService.prompt(for: "how many shifts this month", clock: try Self.clock(), isFollowUp: true)
        #expect(prompt == """
            Today is Tue, Dec 1, 2026. If this message asks about the schedule, look it up again, copying the \
            days from this message only, never from earlier messages or answers.
            how many shifts this month
            """)
    }

    @Test("A chat has earlier turns once the user has sent a message")
    func earlierTurns() {
        let instructions = Transcript.Entry.instructions(Transcript.Instructions(
            segments: [.text(Transcript.TextSegment(content: "You are an assistant."))],
            toolDefinitions: []
        ))
        let prompt = Transcript.Entry.prompt(Transcript.Prompt(
            segments: [.text(Transcript.TextSegment(content: "When is my next day off?"))]
        ))
        #expect(!AssistantService.hasEarlierTurns(Transcript(entries: [instructions])))
        #expect(AssistantService.hasEarlierTurns(Transcript(entries: [instructions, prompt])))
    }
}
