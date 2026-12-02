import Foundation

/// Parses CLI date and time arguments.
enum DateParsing {
    /// Accepted formats: YYYY-MM-DD, today, tomorrow, yesterday,
    /// and relative offsets like +3d, -1w (days/weeks from today).
    /// Returns the date normalized to the start of day.
    static func parseDate(_ input: String, calendar: Calendar = .current, now: Date = Date()) throws -> Date {
        let trimmed = input.trimmingCharacters(in: .whitespaces).lowercased()
        let today = calendar.startOfDay(for: now)

        if let reference = dayReference(trimmed) {
            do {
                return try reference.resolve(today: today, calendar: calendar)
            } catch {
                throw CLIError.invalidDate(input)
            }
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        if let date = formatter.date(from: trimmed) {
            return calendar.startOfDay(for: date)
        }

        // Plain-English days: "saturday", "next friday", "december 25", "in 3 days".
        if case .success(let date) = DatePhrase.day(input, today: today, calendar: calendar) {
            return date
        }

        throw CLIError.invalidDate(input)
    }

    /// Parses a 24-hour HH:MM time argument.
    static func parseTime(_ input: String) throws -> HourMinuteTime {
        let parts = input.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]), (0...23).contains(hour),
              let minute = Int(parts[1]), (0...59).contains(minute) else {
            throw CLIError.invalidTime(input)
        }
        return HourMinuteTime(hour: hour, minute: minute)
    }

    /// Maps today/tomorrow/yesterday and +Nd/-Nd/+Nw/-Nw offsets to a DayReference.
    private static func dayReference(_ input: String) -> DayReference? {
        switch input {
        case "today": return .today
        case "tomorrow": return .tomorrow
        case "yesterday": return .yesterday
        default: break
        }
        guard input.count >= 3 else { return nil }
        let sign: Int
        switch input.first {
        case "+": sign = 1
        case "-": sign = -1
        default: return nil
        }
        guard let amount = Int(input.dropFirst().dropLast()), amount >= 0 else { return nil }
        switch input.last {
        case "d": return .inDays(sign * amount)
        case "w": return .inDays(sign * amount * 7)
        default: return nil
        }
    }
}
