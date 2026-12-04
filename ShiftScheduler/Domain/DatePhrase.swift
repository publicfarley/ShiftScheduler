import Foundation

/// Turns the words people use for days and periods ("saturday", "December 20",
/// "next 2 weeks", "January", "Dec 1 to Dec 14") into concrete dates.
///
/// The assistant's language model copies the user's words into a tool
/// argument and this code does the calendar maths, because the small
/// on-device model reliably copies text but often gets dates wrong.
/// English only, case-insensitive, and pure: "today" is passed in.
nonisolated enum DatePhrase {
    /// The day a phrase names, at the start of that day.
    static func day(_ text: String, today now: Date, calendar: Calendar) -> Result<Date, DatePhraseError> {
        let today = calendar.startOfDay(for: now)
        do throws(DayReferenceError) {
            guard let date = try parseDay(tokens(text), today: today, calendar: calendar) else {
                return .failure(.unrecognized(text))
            }
            return .success(date)
        } catch {
            return .failure(.invalid(error))
        }
    }

    /// The days a phrase names, as an inclusive range. A phrase naming a
    /// single day is a one-day range.
    static func period(_ text: String, today now: Date, calendar: Calendar) -> Result<DayRange, DatePhraseError> {
        let today = calendar.startOfDay(for: now)
        do throws(DayReferenceError) {
            guard let range = try parsePeriod(tokens(text), today: today, calendar: calendar) else {
                return .failure(.unrecognized(text))
            }
            return .success(range)
        } catch {
            return .failure(.invalid(error))
        }
    }

    /// The period in a phrase about its weekends ("weekend shifts this month",
    /// "weekends in January"), with the weekend words taken out. Nil when the
    /// phrase names a single weekend ("this weekend") or no weekend at all.
    /// The model often passes the whole phrase, which `period` can't read.
    static func weekends(in text: String, today now: Date, calendar: Calendar) -> DayRange? {
        let words = tokens(text)
        let weekendWords: Set<String> = ["weekend", "weekends"]
        guard words.contains(where: weekendWords.contains) else { return nil }
        let rest = words.filter { !weekendWords.contains($0) }
        // "this", "next" and "last" belong to the weekend itself.
        guard !rest.allSatisfy(["this", "next", "last", "coming"].contains) else { return nil }
        return try? parsePeriod(rest, today: calendar.startOfDay(for: now), calendar: calendar)
    }

    // MARK: - Tokens

    /// Words that carry no date meaning in these phrases.
    private static let filler: Set<String> = [
        "on", "the", "for", "my", "of", "at", "in", "from", "between", "shift", "shifts", "s", "during"
    ]

    /// Words that join the two ends of a range.
    private static let separators: Set<String> = ["to", "through", "thru", "until", "till", "and", "-"]

    /// Lowercased words with punctuation, ordinal suffixes and filler removed.
    /// Hyphens inside a word are kept so ISO dates stay whole.
    static func tokens(_ text: String) -> [String] {
        let cleaned = String(text.lowercased().map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : " " })
        let words = cleaned.split(separator: " ").map { stripOrdinal(String($0)) }
        // "in" before a count marks a single day ahead ("in 3 days"), which
        // must not read as the period "3 days"; elsewhere ("in January") it's filler.
        return words.indices.compactMap { index in
            let word = words[index]
            if word == "in", index + 1 < words.count, number(words[index + 1]) != nil { return word }
            return filler.contains(word) ? nil : word
        }
    }

    /// "25th" → "25", "1st" → "1"; other words unchanged.
    private static func stripOrdinal(_ word: String) -> String {
        for suffix in ["st", "nd", "rd", "th"] where word.hasSuffix(suffix) {
            let digits = word.dropLast(2)
            if !digits.isEmpty, digits.allSatisfy(\.isNumber) { return String(digits) }
        }
        return word
    }

    // MARK: - Word classes

    private static let monthNames = [
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december"
    ]

    private static let numberWords: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "couple": 2, "three": 3, "few": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "fourteen": 14, "twenty": 20, "thirty": 30
    ]

    /// "sat", "saturday", "saturdays", "tues", "thurs", "weds".
    static func weekday(_ word: String) -> Weekday? {
        if word == "weds" { return .wednesday }
        let singular = word.count > 6 && word.hasSuffix("s") ? String(word.dropLast()) : word
        guard singular.count >= 3 else { return nil }
        return Weekday.allCases.first { $0.name.hasPrefix(singular) }
    }

    /// 1...12 for a full or abbreviated (3+ letters) month name.
    private static func month(_ word: String) -> Int? {
        guard word.count >= 3, let index = monthNames.firstIndex(where: { $0.hasPrefix(word) }) else { return nil }
        return index + 1
    }

    private static func number(_ word: String) -> Int? {
        Int(word) ?? numberWords[word]
    }

    private static func dayOfMonth(_ word: String) -> Int? {
        guard let value = Int(word), (1...31).contains(value) else { return nil }
        return value
    }

    private static func year(_ word: String) -> Int? {
        guard word.count == 4, let value = Int(word), (1900...2200).contains(value) else { return nil }
        return value
    }

    private enum Unit {
        case day, week, month, year
    }

    private static func unit(_ word: String) -> Unit? {
        switch word {
        case "day", "days": .day
        case "week", "weeks": .week
        case "month", "months": .month
        case "year", "years": .year
        default: nil
        }
    }

    private static func add(_ value: Int, _ unit: Unit, to date: Date, calendar: Calendar) throws(DayReferenceError) -> Date {
        let result: Date? = switch unit {
        case .day: calendar.date(byAdding: .day, value: value, to: date)
        case .week: calendar.date(byAdding: .day, value: value * 7, to: date)
        case .month: calendar.date(byAdding: .month, value: value, to: date)
        case .year: calendar.date(byAdding: .year, value: value, to: date)
        }
        guard let result else { throw .outOfRange }
        return result
    }

    // MARK: - Days

    private static func parseDay(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> Date? {
        switch words {
        case ["today"], ["tonight"], ["now"]:
            return today
        case ["tomorrow"], ["tmrw"], ["tmr"], ["tomorrow", "night"]:
            return try DayReference.tomorrow.resolve(today: today, calendar: calendar)
        case ["yesterday"], ["last", "night"]:
            return try DayReference.yesterday.resolve(today: today, calendar: calendar)
        case ["day", "after", "tomorrow"]:
            return try DayReference.inDays(2).resolve(today: today, calendar: calendar)
        case ["day", "before", "yesterday"]:
            return try DayReference.inDays(-2).resolve(today: today, calendar: calendar)
        default:
            break
        }
        if let date = try weekdayPhrase(words, today: today, calendar: calendar) { return date }
        if let date = try offsetPhrase(words, today: today, calendar: calendar) { return date }
        return try calendarDate(words, today: today, calendar: calendar)
    }

    /// "saturday", "this saturday", "next friday", "last monday",
    /// "friday next week", "monday this week".
    private static func weekdayPhrase(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> Date? {
        if words.count == 1, let weekday = weekday(words[0]) {
            return try DayReference.upcoming(weekday).resolve(today: today, calendar: calendar)
        }
        if words.count == 2, let weekday = weekday(words[1]) {
            switch words[0] {
            case "this", "coming", "upcoming":
                return try DayReference.upcoming(weekday).resolve(today: today, calendar: calendar)
            case "next", "following":
                // The first one after today, so "next tuesday" on a Tuesday is a week away.
                let upcoming = try DayReference.upcoming(weekday).resolve(today: today, calendar: calendar)
                guard upcoming == today else { return upcoming }
                return try add(7, .day, to: today, calendar: calendar)
            case "last", "previous", "past":
                return try DayReference.previous(weekday).resolve(today: today, calendar: calendar)
            default:
                return nil
            }
        }
        if words.count == 3, let weekday = weekday(words[0]), words[2] == "week" {
            let anchor: Date
            switch words[1] {
            case "this": anchor = today
            case "next": anchor = try add(7, .day, to: today, calendar: calendar)
            case "last": anchor = try add(-7, .day, to: today, calendar: calendar)
            default: return nil
            }
            let week = try ScheduleRange.week(containing: .today).resolve(today: anchor, calendar: calendar)
            return week.days(calendar: calendar).first { Weekday.of($0, calendar: calendar) == weekday }
        }
        return nil
    }

    /// "3 days", "in 3 days", "a week from now", "two weeks from today", "2 days ago".
    private static func offsetPhrase(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> Date? {
        let words = words.first == "in" ? Array(words.dropFirst()) : words
        guard words.count >= 2, let count = number(words[0]), let unit = unit(words[1]) else { return nil }
        switch Array(words.dropFirst(2)) {
        case [], ["now"], ["today"], ["later"]:
            return try add(count, unit, to: today, calendar: calendar)
        case ["ago"]:
            return try add(-count, unit, to: today, calendar: calendar)
        default:
            return nil
        }
    }

    /// "December 25", "dec 25 2026", "25 december", "2026-12-25", "the 25th".
    /// A month and day without a year is the occurrence nearest to today, so in
    /// December "January 5" is next month and "November 3" is last month.
    private static func calendarDate(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> Date? {
        if words.count == 1, let date = try isoDate(words[0], calendar: calendar) { return date }
        // "Thu, Dec 3, 2026" or "friday december 4": the model copies day
        // labels from the prompt and tool output, weekday first. The date
        // decides; the weekday in front is dropped.
        if words.count >= 2, weekday(words[0]) != nil,
           let date = try calendarDate(Array(words.dropFirst()), today: today, calendar: calendar) {
            return date
        }

        var monthValue: Int?
        var dayValue: Int?
        var yearValue: Int?
        switch words.count {
        case 1:
            dayValue = dayOfMonth(words[0])
        case 2:
            if let m = month(words[0]), let d = dayOfMonth(words[1]) {
                (monthValue, dayValue) = (m, d)
            } else if let d = dayOfMonth(words[0]), let m = month(words[1]) {
                (monthValue, dayValue) = (m, d)
            }
        case 3:
            if let m = month(words[0]), let d = dayOfMonth(words[1]), let y = year(words[2]) {
                (monthValue, dayValue, yearValue) = (m, d, y)
            } else if let d = dayOfMonth(words[0]), let m = month(words[1]), let y = year(words[2]) {
                (monthValue, dayValue, yearValue) = (m, d, y)
            }
        default:
            break
        }
        guard let dayValue else { return nil }

        let current = calendar.dateComponents([.year, .month], from: today)
        guard let currentYear = current.year, let currentMonth = current.month else { throw .outOfRange }

        if let monthValue, let yearValue {
            return try DayReference.date(year: yearValue, month: monthValue, day: dayValue).resolve(today: today, calendar: calendar)
        }
        // Candidate dates around today; invalid ones (Feb 30) are skipped.
        let candidates: [DateComponents]
        if let monthValue {
            candidates = (currentYear - 1...currentYear + 1).map { DateComponents(year: $0, month: monthValue, day: dayValue) }
        } else {
            candidates = (-1...1).map { offset in
                let total = currentYear * 12 + (currentMonth - 1) + offset
                return DateComponents(year: total / 12, month: total % 12 + 1, day: dayValue)
            }
        }
        let dates = candidates.compactMap { components -> Date? in
            guard components.isValidDate(in: calendar) else { return nil }
            return calendar.date(from: components)
        }
        let chosen = monthValue == nil ? soonest(dates, after: today, calendar: calendar) : nearest(dates, to: today)
        guard let chosen else {
            throw .invalidDate(year: currentYear, month: monthValue ?? currentMonth, day: dayValue)
        }
        return chosen
    }

    /// For a bare day of the month ("the 20th"): the next one from today,
    /// unless it fell within the past week, since people mostly ask ahead.
    private static func soonest(_ dates: [Date], after today: Date, calendar: Calendar) -> Date? {
        guard let weekAgo = calendar.date(byAdding: .day, value: -7, to: today) else { return nil }
        if let recent = dates.filter({ $0 < today && $0 >= weekAgo }).max() { return recent }
        return dates.filter { $0 >= today }.min()
    }

    private static func isoDate(_ word: String, calendar: Calendar) throws(DayReferenceError) -> Date? {
        let parts = word.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        return try DayReference.date(year: year, month: month, day: day).resolve(today: Date(timeIntervalSince1970: 0), calendar: calendar)
    }

    /// The date closest to `today`; on a tie, the later one.
    private static func nearest(_ dates: [Date], to today: Date) -> Date? {
        dates.min { lhs, rhs in
            let left = abs(lhs.timeIntervalSince(today))
            let right = abs(rhs.timeIntervalSince(today))
            return left == right ? lhs > rhs : left < right
        }
    }

    // MARK: - Periods

    private static func parsePeriod(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> DayRange? {
        guard !words.isEmpty else { return nil }
        if let range = try namedPeriod(words, today: today, calendar: calendar) { return range }
        if let range = try countedPeriod(words, today: today, calendar: calendar) { return range }
        if let range = try monthPeriod(words, today: today, calendar: calendar) { return range }
        if words.first == "week", words.count > 1,
           let day = try parseDay(Array(words.dropFirst()), today: today, calendar: calendar) {
            return try ScheduleRange.week(containing: .today).resolve(today: day, calendar: calendar)
        }
        if let range = try spanPeriod(words, today: today, calendar: calendar) { return range }
        if let day = try parseDay(words, today: today, calendar: calendar) {
            return DayRange(first: day, last: day)
        }
        return nil
    }

    /// Weeks, months, years and weekends named relative to today.
    private static func namedPeriod(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> DayRange? {
        func week(_ offset: Int) throws(DayReferenceError) -> DayRange {
            try ScheduleRange.week(containing: .inDays(offset * 7)).resolve(today: today, calendar: calendar)
        }
        func month(_ offset: Int) throws(DayReferenceError) -> DayRange {
            try ScheduleRange.monthOf(.today, offset: offset).resolve(today: today, calendar: calendar)
        }
        func year(_ offset: Int) throws(DayReferenceError) -> DayRange {
            guard let current = calendar.dateComponents([.year], from: today).year else { throw .outOfRange }
            let first = try DayReference.date(year: current + offset, month: 1, day: 1).resolve(today: today, calendar: calendar)
            let last = try DayReference.date(year: current + offset, month: 12, day: 31).resolve(today: today, calendar: calendar)
            return DayRange(first: first, last: last)
        }
        func weekend(_ offset: Int) throws(DayReferenceError) -> DayRange {
            // The weekend in progress, otherwise the coming one.
            let saturday: Date = switch Weekday.of(today, calendar: calendar) {
            case .sunday: try add(-1, .day, to: today, calendar: calendar)
            default: try DayReference.upcoming(.saturday).resolve(today: today, calendar: calendar)
            }
            let first = try add(offset * 7, .day, to: saturday, calendar: calendar)
            return DayRange(first: first, last: try add(1, .day, to: first, calendar: calendar))
        }
        func through(_ range: DayRange) -> DayRange {
            DayRange(first: today, last: range.last)
        }

        switch words {
        case ["week"], ["this", "week"], ["current", "week"]: return try week(0)
        case ["next", "week"], ["following", "week"]: return try week(1)
        case ["last", "week"], ["previous", "week"]: return try week(-1)
        case ["coming", "week"], ["upcoming", "week"]:
            return DayRange(first: today, last: try add(6, .day, to: today, calendar: calendar))
        case ["month"], ["this", "month"], ["current", "month"]: return try month(0)
        case ["next", "month"], ["following", "month"]: return try month(1)
        case ["last", "month"], ["previous", "month"]: return try month(-1)
        case ["year"], ["this", "year"], ["current", "year"]: return try year(0)
        case ["next", "year"]: return try year(1)
        case ["last", "year"]: return try year(-1)
        case ["weekend"], ["this", "weekend"], ["coming", "weekend"]: return try weekend(0)
        case ["next", "weekend"]: return try weekend(1)
        case ["last", "weekend"]: return try weekend(-1)
        case ["rest", "week"], ["rest", "this", "week"]: return through(try week(0))
        case ["rest", "month"], ["rest", "this", "month"]: return through(try month(0))
        // Open questions ("my next shift", "upcoming", "next day off") name no
        // days; look a month ahead, where the lookup reports the next shift
        // and day off.
        case ["next"], ["upcoming"], ["coming"], ["coming", "up"], ["soon"],
             ["next", "day", "off"], ["next", "days", "off"], ["next", "off"], ["day", "off"], ["days", "off"]:
            return DayRange(first: today, last: try add(29, .day, to: today, calendar: calendar))
        default: return nil
        }
    }

    /// "next 14 days", "2 weeks", "the coming 3 months", "past 7 days".
    /// Forward counts start today; backward counts end today.
    private static func countedPeriod(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> DayRange? {
        var rest = words[...]
        var forward = true
        if let first = rest.first {
            switch first {
            case "next", "coming", "upcoming", "following": rest = rest.dropFirst()
            case "last", "past", "previous": forward = false; rest = rest.dropFirst()
            default: break
            }
        }
        guard rest.count == 2, let first = rest.first, let last = rest.last,
              let count = number(first), let unit = unit(last) else { return nil }
        let amount = max(count, 1)
        if forward {
            let end = try add(amount, unit, to: today, calendar: calendar)
            return DayRange(first: today, last: try add(-1, .day, to: end, calendar: calendar))
        }
        let start = try add(-amount, unit, to: today, calendar: calendar)
        return DayRange(first: try add(1, .day, to: start, calendar: calendar), last: today)
    }

    /// "January", "jan 2027", "december 2026". Without a year, the
    /// occurrence nearest to this month is used.
    private static func monthPeriod(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> DayRange? {
        guard (1...2).contains(words.count), let monthValue = month(words[0]) else { return nil }
        let explicitYear: Int?
        if words.count == 2 {
            guard let value = year(words[1]) else { return nil }
            explicitYear = value
        } else {
            explicitYear = nil
        }
        let current = calendar.dateComponents([.year, .month], from: today)
        guard let currentYear = current.year, let currentMonth = current.month else { throw .outOfRange }
        let yearValue = explicitYear ?? {
            let here = currentYear * 12 + currentMonth
            return (currentYear - 1...currentYear + 1).min { lhs, rhs in
                let left = abs(lhs * 12 + monthValue - here)
                let right = abs(rhs * 12 + monthValue - here)
                return left == right ? lhs > rhs : left < right
            } ?? currentYear
        }()
        return try ScheduleRange.month(year: yearValue, month: monthValue).resolve(today: today, calendar: calendar)
    }

    /// "dec 1 to dec 14", "monday through friday", "today until saturday",
    /// "december 3 to 10".
    private static func spanPeriod(_ words: [String], today: Date, calendar: Calendar) throws(DayReferenceError) -> DayRange? {
        guard let split = words.firstIndex(where: separators.contains), split > 0, split < words.count - 1 else { return nil }
        let left = Array(words[..<split])
        var right = Array(words[(split + 1)...])
        guard let first = try parseDay(left, today: today, calendar: calendar) else { return nil }
        // "december 3 to 10": the end borrows the start's month.
        if right.count == 1, dayOfMonth(right[0]) != nil, let monthWord = left.first(where: { month($0) != nil }) {
            right = [monthWord] + right
        }
        guard var last = try parseDay(right, today: today, calendar: calendar) else { return nil }
        // "saturday to monday": a weekday end means the first one on or after the start.
        if right.count == 1, let weekday = weekday(right[0]), last < first {
            last = try DayReference.upcoming(weekday).resolve(today: first, calendar: calendar)
        }
        guard first <= last else { throw .endBeforeStart }
        return DayRange(first: first, last: last)
    }
}

nonisolated enum DatePhraseError: Error, Equatable, Sendable {
    /// The words aren't a day or period this parser knows.
    case unrecognized(String)
    /// The words name a day that doesn't exist or a backwards range.
    case invalid(DayReferenceError)
}
