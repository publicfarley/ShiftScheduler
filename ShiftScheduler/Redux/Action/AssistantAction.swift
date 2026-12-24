import Foundation

/// Actions for the assistant chat.
enum AssistantAction: Equatable {
    case sheetToggled(Bool)
    /// Re-check whether the model can run (launch, returning to the foreground).
    case availabilityRequested
    case availabilityChecked(AssistantAvailability)
    case send(String)
    case responseStreamed(String)
    case cardsReceived([AssistantCard])
    case changeProposed(PendingChange)
    case responseFinished
    case responseFailed(AssistantError)
    case confirmChange
    case cancelChange
    case clear
}
