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
            .onChange(of: assistant.messages.count) { scrollToLatest(proxy) }
            .onChange(of: assistant.streamingText) { scrollToLatest(proxy) }
            .onChange(of: assistant.pendingChange) { scrollToLatest(proxy) }
            .safeAreaInset(edge: .bottom) { inputBar }
        }
    }

    /// Scrolls to the end, except after an answer with a card: a calendar can
    /// be taller than the sheet, so that shows the answer from its first line.
    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if !assistant.isResponding, let last = assistant.messages.last, !last.cards.isEmpty {
                proxy.scrollTo(last.id, anchor: .top)
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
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
            VStack(alignment: .leading, spacing: 8) {
                if isStreaming || !message.text.isEmpty {
                    answer
                }
                ForEach(Array(message.cards.enumerated()), id: \.offset) { _, card in
                    AssistantCardView(card: card)
                }
            }
        case .success, .failure, .info:
            Label(message.text, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var answer: some View {
        Group {
            if message.text.isEmpty {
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
        }
    }

    private var title: String {
        switch reason {
        case .notConfigured: "Assistant Not Set Up"
        case .attestationUnsupported, .available: "Assistant Unavailable"
        }
    }

    private var detail: String {
        switch reason {
        case .notConfigured: "This build of the app isn't set up to use the assistant."
        case .attestationUnsupported, .available: "This device can't securely connect to the assistant."
        }
    }
}

// MARK: - Entry point

/// A floating sparkles button that opens the assistant. Hidden when this
/// build or device can't reach the model, since there's nothing the user can
/// do about either.
struct AssistantButtonModifier: ViewModifier {
    @Environment(\.reduxStore) var store

    /// Height above the bottom safe area that content needs to stay clear of the
    /// floating button: its padding, the glass button itself and a small gap.
    static let clearance: CGFloat = 92

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            let assistant = store.state.assistant
            if assistant.availability == .available, !assistant.isPresented {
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

/// January 2027 as in a real schedule: work, two weeks of vacation, days off.
@MainActor
private func cardPreviewState(_ messages: (AssistantState, UpcomingShifts, ScheduleDigest, ScheduleDigest, Date, Calendar) -> AssistantState) -> AppState {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let work = Location(name: "Work", address: "1 Main St")
    func type(_ symbol: String, _ title: String, _ duration: ShiftDuration) -> ShiftType {
        ShiftType(symbol: symbol, duration: duration, title: title, description: "", location: work)
    }
    let morning = ShiftDuration.scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 15, minute: 0))
    let evening = ShiftDuration.scheduled(from: HourMinuteTime(hour: 15, minute: 0), to: HourMinuteTime(hour: 23, minute: 0))
    let holiday = type("DH", "Day Bench On Holiday", morning)
    let weekend = type("WD", "Generic Weekend Daytime Bench", morning)
    let day = type("D", "Day Shift", morning)
    let late = type("E", "Evening Shift", evening)
    let vacation = type("V", "Vacation", .allDay)
    func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }
    let plan: [(ShiftType, [Int])] = [
        (holiday, [1]), (weekend, [2, 3, 30, 31]), (day, [4, 5]), (late, [7, 8]), (vacation, Array(11...15) + Array(18...22))
    ]
    let shifts = plan.flatMap { type, days in
        days.map { ScheduledShift(eventIdentifier: "p\($0)", shiftType: type, date: date(2027, 1, $0)) }
    }
    let today = date(2026, 12, 24)
    let month = ScheduleDigest.make(shifts: shifts, range: DayRange(first: date(2027, 1, 1), last: date(2027, 1, 31)), calendar: calendar)
    let week = ScheduleDigest.make(shifts: shifts, range: DayRange(first: date(2027, 1, 3), last: date(2027, 1, 9)), calendar: calendar)
    let upcoming = UpcomingShifts.make(shifts: shifts, now: today, calendar: calendar)

    var state = AppState()
    state.assistant.availability = .available
    state.assistant = messages(state.assistant, upcoming, month, week, today, calendar)
    return state
}

#Preview("Month card") {
    let state = cardPreviewState { state, _, month, _, today, calendar in
        var state = state
        let card = ScheduleCard(month, isFiltered: false, today: today, calendar: calendar, locale: .current)
        state.append(.user, "What dates am I working in January?")
        state.append(.assistant, "You're working 9 days in January, plus 10 days of vacation.", cards: [.schedule(card)])
        return state
    }
    let store = Store(state: state, reducer: appReducer, services: ServiceContainer.createTestContainer(), middlewares: [])
    return AssistantView()
        .environment(\.reduxStore, store)
}

#Preview("Next shift and week cards") {
    let state = cardPreviewState { state, upcoming, _, week, today, calendar in
        var state = state
        let next = UpcomingCard.nextShift(upcoming, now: today, calendar: calendar, locale: .current)
        state.append(.user, "What is my next shift?")
        state.append(.assistant, "Your next shift is on New Year's Day.", cards: next.map { [.upcoming($0)] } ?? [])
        state.append(.user, "And the week of January 3?")
        state.append(.assistant, "You're working 5 days that week.",
                     cards: [.schedule(ScheduleCard(week, isFiltered: false, today: today, calendar: calendar, locale: .current))])
        return state
    }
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

#Preview("Not set up") {
    var state = AppState()
    state.assistant.availability = .notConfigured
    let store = Store(state: state, reducer: appReducer, services: ServiceContainer.createTestContainer(), middlewares: [])
    return AssistantView()
        .environment(\.reduxStore, store)
}
