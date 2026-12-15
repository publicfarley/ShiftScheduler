import SwiftUI

/// The assistant chat. Presented through `.inspector`, so it is a sheet in
/// compact width (iPhone) and a side column beside the content on iPad.
struct AssistantView: View {
    @Environment(\.reduxStore) var store
    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    private var assistant: AssistantState { store.state.assistant }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Assistant")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Clear", systemImage: "arrow.counterclockwise") {
                            dispatch(.clear)
                        }
                        .disabled(assistant.messages.isEmpty || assistant.isResponding)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dispatch(.sheetToggled(false))
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .inspectorColumnWidth(min: 320, ideal: 380, max: 480)
    }

    @ViewBuilder
    private var content: some View {
        switch assistant.availability {
        case nil:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .available?:
            chat
        case let reason?:
            AssistantUnavailableView(reason: reason)
        }
    }

    // MARK: - Chat

    private var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if assistant.messages.isEmpty && !assistant.isResponding {
                        emptyState
                    }
                    ForEach(assistant.messages) { message in
                        ChatBubble(message: message)
                            .id(message.id)
                    }
                    if let streaming = assistant.streamingText {
                        ChatBubble(message: AssistantMessage(id: -1, role: .assistant, text: streaming), isStreaming: true)
                    }
                    if let change = assistant.pendingChange {
                        PendingChangeCard(
                            summary: PendingChangeSummary(change, calendar: .current, locale: .current),
                            onConfirm: { dispatch(.confirmChange) },
                            onCancel: { dispatch(.cancelChange) }
                        )
                    }
                    if assistant.applyingChange != nil {
                        Label("Applying…", systemImage: "hourglass")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            .dismissKeyboardOnTap()
            .onChange(of: assistant.messages.count) { scrollToBottom(proxy) }
            .onChange(of: assistant.streamingText) { scrollToBottom(proxy) }
            .onChange(of: assistant.pendingChange) { scrollToBottom(proxy) }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Ask about your shifts, or ask for a change. Changes need your OK before they happen.", systemImage: "sparkles")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            FlowSuggestions(suggestions: Self.suggestions) { suggestion in
                dispatch(.send(suggestion))
            }
        }
        .padding(.bottom, 8)
    }

    static let suggestions = [
        "What am I working this week?",
        "When is my next day off?",
        "How many nights this month?",
        "Undo my last change"
    ]

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask about your shifts", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($inputFocused)
                .submitLabel(.send)
                // A multi-line field inserts a newline on Return instead of submitting,
                // so treat a typed newline as Send.
                .onChange(of: draft) { _, text in
                    guard text.contains("\n") else { return }
                    draft = text.replacingOccurrences(of: "\n", with: " ")
                    sendDraft()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))

            Button(action: sendDraft) {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .disabled(!canSendDraft)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var canSendDraft: Bool {
        assistant.canSend && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendDraft() {
        guard canSendDraft else { return }
        let text = draft
        draft = ""
        dispatch(.send(text))
    }

    private func dispatch(_ action: AssistantAction) {
        Task { await store.dispatch(action: .assistant(action)) }
    }
}

// MARK: - Bubble

struct ChatBubble: View {
    let message: AssistantMessage
    var isStreaming = false

    var body: some View {
        switch message.role {
        case .user:
            Text(message.text)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .foregroundStyle(.white)
                .background(Color.accentColor, in: .rect(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 40)
        case .assistant:
            Group {
                if isStreaming && message.text.isEmpty {
                    ProgressView()
                        .accessibilityLabel("Thinking")
                } else {
                    Text(message.text)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 18))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 40)
        case .success, .failure, .info:
            Label(message.text, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var icon: String {
        switch message.role {
        case .success: "checkmark.circle.fill"
        case .failure: "exclamationmark.triangle.fill"
        default: "info.circle"
        }
    }

    private var tint: Color {
        switch message.role {
        case .success: .green
        case .failure: .orange
        default: .secondary
        }
    }
}

// MARK: - Confirmation card

struct PendingChangeCard: View {
    let summary: PendingChangeSummary
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Proposed change · \(summary.heading)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text(summary.dayLabel)
                    .font(.subheadline.weight(.semibold))
                if let from = summary.from {
                    ShiftChip(side: from, struck: summary.to != nil || summary.isDestructive)
                }
                if summary.from != nil && summary.to != nil {
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("to")
                }
                if let to = summary.to {
                    ShiftChip(side: to, struck: false)
                }
            }

            if let reason = summary.reason {
                Text("Reason: \(reason)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button(role: .cancel, action: onCancel) {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button(role: summary.isDestructive ? .destructive : nil, action: onConfirm) {
                    Text(summary.isDestructive ? "Delete" : "Confirm").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(summary.isDestructive ? .red : .blue)
            }
            .controlSize(.large)
        }
        .padding(14)
        .background(Color(.secondarySystemBackground).opacity(0.6), in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(.separator)))
        .accessibilityElement(children: .contain)
    }
}

private struct ShiftChip: View {
    let side: PendingChangeSummary.Side
    let struck: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text(side.symbol)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.15), in: .rect(cornerRadius: 5))
            Text(side.title)
                .font(.subheadline)
                .strikethrough(struck)
                .foregroundStyle(struck ? .secondary : .primary)
        }
    }
}

// MARK: - Suggestions

private struct FlowSuggestions: View {
    let suggestions: [String]
    let onTap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button(suggestion) { onTap(suggestion) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .font(.subheadline)
            }
        }
    }
}

// MARK: - Unavailable

struct AssistantUnavailableView: View {
    let reason: AssistantAvailability

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "sparkles")
        } description: {
            Text(detail)
        } actions: {
            if reason == .appleIntelligenceNotEnabled {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var title: String {
        switch reason {
        case .appleIntelligenceNotEnabled: "Turn On Apple Intelligence"
        case .modelNotReady: "Getting Ready"
        case .unsupportedLanguage: "Language Not Supported"
        case .deviceNotEligible, .available: "Assistant Unavailable"
        }
    }

    private var detail: String {
        switch reason {
        case .appleIntelligenceNotEnabled: "The assistant runs on Apple Intelligence. Turn it on in Settings to use it."
        case .modelNotReady: "The on-device model is still downloading. Try again shortly."
        case .unsupportedLanguage: "The assistant doesn't support your device's language yet."
        case .deviceNotEligible, .available: "This device can't run the on-device assistant."
        }
    }
}

// MARK: - Entry point

/// A floating sparkles button that opens the assistant. Hidden when the
/// device can't run the model.
struct AssistantButtonModifier: ViewModifier {
    @Environment(\.reduxStore) var store

    /// Height above the bottom safe area that content needs to stay clear of the
    /// floating button: its padding, the glass button itself and a small gap.
    static let clearance: CGFloat = 92

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            let assistant = store.state.assistant
            if let availability = assistant.availability, availability != .deviceNotEligible, !assistant.isPresented {
                Button {
                    Task { await store.dispatch(action: .assistant(.sheetToggled(true))) }
                } label: {
                    Image(systemName: "sparkles")
                        .font(.title3.weight(.semibold))
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .padding(.trailing, 20)
                .padding(.bottom, 16)
                .accessibilityLabel("Ask the assistant")
                .transition(.scale.combined(with: .opacity))
            }
        }
    }
}

extension View {
    func assistantButton() -> some View {
        modifier(AssistantButtonModifier())
    }
}

// MARK: - Previews

#Preview("Conversation with a proposed change") {
    let location = Location(name: "General", address: "1 Main St")
    let night = ShiftType(symbol: "N", duration: .scheduled(from: HourMinuteTime(hour: 19, minute: 0), to: HourMinuteTime(hour: 7, minute: 0)), title: "Night", description: "", location: location)
    let day = ShiftType(symbol: "D", duration: .scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 19, minute: 0)), title: "Day", description: "", location: location)
    let friday = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: Date())) ?? Date()
    let shift = ScheduledShift(eventIdentifier: "preview", shiftType: night, date: friday)

    var state = AppState()
    state.assistant.availability = .available
    state.assistant.isPresented = true
    state.assistant.append(.user, "What am I working Saturday?")
    state.assistant.append(.assistant, "Saturday, Dec 5: Night shift, 19:00–07:00 at General.")
    state.assistant.append(.user, "Switch Friday to a day shift, I swapped with Sam")
    state.assistant.append(.assistant, "Here's the change. Tap Confirm to apply it.")
    state.assistant.pendingChange = .switchType(shift: shift, to: day, reason: "swapped with Sam")

    let store = Store(state: state, reducer: appReducer, services: ServiceContainer.createTestContainer(), middlewares: [])
    return AssistantView()
        .environment(\.reduxStore, store)
}

#Preview("Empty chat") {
    var state = AppState()
    state.assistant.availability = .available
    let store = Store(state: state, reducer: appReducer, services: ServiceContainer.createTestContainer(), middlewares: [])
    return AssistantView()
        .environment(\.reduxStore, store)
}

#Preview("Apple Intelligence off") {
    var state = AppState()
    state.assistant.availability = .appleIntelligenceNotEnabled
    let store = Store(state: state, reducer: appReducer, services: ServiceContainer.createTestContainer(), middlewares: [])
    return AssistantView()
        .environment(\.reduxStore, store)
}
