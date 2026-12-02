import Foundation
import FoundationModels

// Arguments the model generates when it calls a tool. Days and periods are
// not modelled here: the model copies the user's words into a string and
// `DatePhrase` does the date maths, because the on-device model picked the
// wrong case of a structured day enum about half the time.

@Generable
nonisolated enum WeekdayArgument {
    case sunday
    case monday
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday

    var weekday: Weekday {
        switch self {
        case .sunday: .sunday
        case .monday: .monday
        case .tuesday: .tuesday
        case .wednesday: .wednesday
        case .thursday: .thursday
        case .friday: .friday
        case .saturday: .saturday
        }
    }
}
