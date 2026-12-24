import Foundation

/// One line in the assistant chat.
struct AssistantMessage: Equatable, Identifiable {
    enum Role: Equatable {
        case user
        case assistant
        /// A change was applied.
        case success
        /// Something failed or was refused.
        case failure
        /// Neutral status, e.g. a cancelled change.
        case info
    }

    let id: Int
    let role: Role
    let text: String
    /// Graphics shown under an assistant answer.
    var cards: [AssistantCard] = []
}

/// State for the assistant chat sheet. The chat is not saved: it starts empty
/// on every launch.
struct AssistantState: Equatable {
    var isPresented: Bool = false
    /// `nil` until checked.
    var availability: AssistantAvailability? = nil
    var messages: [AssistantMessage] = []
    /// The answer streaming in, replaced on every snapshot.
    var streamingText: String? = nil
    /// Cards for the answer in progress, attached to it when it finishes.
    var streamingCards: [AssistantCard] = []
    var isResponding: Bool = false
    /// A drafted change awaiting the user's Confirm or Cancel.
    var pendingChange: PendingChange? = nil
    /// A confirmed change whose result hasn't come back yet.
    var applyingChange: PendingChange? = nil
    /// Next message id; ids are sequential so the reducer stays pure.
    var nextMessageId: Int = 0

    var canSend: Bool {
        availability == .available && !isResponding && applyingChange == nil
    }

    mutating func append(_ role: AssistantMessage.Role, _ text: String, cards: [AssistantCard] = []) {
        messages.append(AssistantMessage(id: nextMessageId, role: role, text: text, cards: cards))
        nextMessageId += 1
    }
}
