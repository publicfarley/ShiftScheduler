import Foundation

/// A day of the week, numbered like `Calendar`'s `.weekday` component
/// (1 = Sunday ... 7 = Saturday).
nonisolated enum Weekday: Int, CaseIterable, Equatable, Hashable, Sendable {
    case sunday = 1
    case monday
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday

    /// Parses a full or three-letter English weekday name, ignoring case and
    /// surrounding whitespace. Returns nil for anything else.
    init?(name: String) {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard let match = Weekday.allCases.first(where: { $0.name == key || $0.shortName == key }) else {
            return nil
        }
        self = match
    }

    /// Lowercase full English name, e.g. "saturday".
    var name: String {
        switch self {
        case .sunday: "sunday"
        case .monday: "monday"
        case .tuesday: "tuesday"
        case .wednesday: "wednesday"
        case .thursday: "thursday"
        case .friday: "friday"
        case .saturday: "saturday"
        }
    }

    /// Lowercase three-letter English name, e.g. "sat".
    var shortName: String {
        String(name.prefix(3))
    }

    /// The weekday a date falls on in the given calendar.
    static func of(_ date: Date, calendar: Calendar) -> Weekday {
        Weekday(rawValue: calendar.component(.weekday, from: date)) ?? .sunday
    }
}
