import SwiftUI

/// Quick Actions section for managing a shift
/// Displays action buttons: Switch Shift, Delete Shift, Edit Notes, and Sick / Not Sick
/// Used for today's and tomorrow's shifts on the Today tab, and the selected date's shifts on the Schedule tab.
struct QuickActionsView: View {
    @Environment(\.reduxStore) var store

    let shift: ScheduledShift
    /// Which feature's actions the buttons dispatch
    var feature: ShiftChangeSheet.ShiftSwitchFeature = .today
    /// Hide the "Quick Actions" title when the caller already labels the actions,
    /// as the Today tab's Actions button does.
    var showsTitle: Bool = true

    @State private var showDeleteConfirmation = false
    @State private var showEditNotesSheet = false
    @State private var showMarkAsSickSheet = false
    @State private var showEditTimesSheet = false
    /// Schedule tab only: the Today tab presents its own switch sheet from TodayView
    @State private var showScheduleSwitchSheet = false

    var body: some View {
        VStack(spacing: 12) {
            // Section Title
            if showsTitle {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.callout)
                            .foregroundColor(.purple)
                            .frame(width: 24, height: 24)
                            .background(
                                Circle()
                                    .fill(Color.purple.opacity(0.1))
                            )

                        Text("Quick Actions")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                    }

                    Spacer()
                }
                .padding(.horizontal, 4)
            }

            // Three action buttons in a row
            HStack(spacing: 12) {
                // Switch Shift Button
                Button(action: {
                    switch feature {
                    case .today:
                        Task {
                            await store.dispatch(action: .today(.switchShiftTapped(shift)))
                        }
                    case .schedule:
                        showScheduleSwitchSheet = true
                        Task {
                            await store.dispatch(action: .schedule(.switchShiftTapped(shift)))
                        }
                    }
                }) {
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Switch")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        LinearGradient(
                            colors: [Color.blue.opacity(0.8), Color.blue.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }

                // Delete Shift Button
                Button(action: {
                    if feature == .today {
                        Task {
                            await store.dispatch(action: .today(.deleteShiftRequested(shift)))
                        }
                    }
                    showDeleteConfirmation = true
                }) {
                    VStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Delete")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        LinearGradient(
                            colors: [Color.red.opacity(0.8), Color.red.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }

                // Edit Notes Button
                Button(action: {
                    showEditNotesSheet = true
                }) {
                    VStack(spacing: 4) {
                        Image(systemName: "note.text")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Notes")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        LinearGradient(
                            colors: [Color.green.opacity(0.8), Color.green.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }

                // Edit Times Button: only for a Project shift, whose times are its own
                if shift.canEditTimes {
                    Button(action: {
                        showEditTimesSheet = true
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Times")
                                .font(.caption)
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            LinearGradient(
                                colors: [Color.teal.opacity(0.8), Color.teal.opacity(0.6)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                    .accessibilityLabel("Edit times")
                }

                // Mark as Sick / Not Sick Button
                // When the day is marked sick, this button reverts it back to the
                // originally scheduled shift (the shift type is kept on the event,
                // only the sick flag and reason are removed).
                if shift.isSickDay {
                    Button(action: {
                        Task {
                            switch feature {
                            case .today:
                                await store.dispatch(action: .today(.unmarkShiftAsSick(shift)))
                            case .schedule:
                                await store.dispatch(action: .schedule(.unmarkShiftAsSick(shift)))
                            }
                        }
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Not Sick")
                                .font(.caption)
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            LinearGradient(
                                colors: [Color.blue.opacity(0.8), Color.indigo.opacity(0.6)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                    .accessibilityLabel("Not sick")
                    .accessibilityHint("Cancels the sick day and restores your scheduled shift")
                } else {
                    Button(action: {
                        showMarkAsSickSheet = true
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "thermometer.medium")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Sick")
                                .font(.caption)
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            LinearGradient(
                                colors: [Color.orange.opacity(0.8), Color.red.opacity(0.6)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }
                }
            }
            .frame(height: 45)
        }
        .alert("Delete Shift", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) {
                if feature == .today {
                    Task {
                        await store.dispatch(action: .today(.deleteShiftCancelled))
                    }
                }
            }
            Button("Delete", role: .destructive) {
                Task {
                    switch feature {
                    case .today:
                        await store.dispatch(action: .today(.deleteShiftConfirmed))
                    case .schedule:
                        await store.dispatch(action: .schedule(.deleteShift(shift)))
                    }
                }
                showDeleteConfirmation = false
            }
        } message: {
            Text("Are you sure you want to delete this shift? This action cannot be undone.")
        }
        .sheet(isPresented: $showEditNotesSheet) {
            EditNotesSheetView(isPresented: $showEditNotesSheet, shift: shift) { notes in
                saveNotes(notes)
            }
        }
        .sheet(isPresented: $showEditTimesSheet) {
            EditShiftTimesSheet(shift: shift)
        }
        .sheet(isPresented: $showMarkAsSickSheet) {
            switch feature {
            case .today:
                MarkAsSickSheet(shift: shift)
            case .schedule:
                MarkAsSickSheet(shift: shift) { reason in
                    Task {
                        await store.dispatch(action: .schedule(.markShiftAsSick(shift, reason: reason)))
                    }
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: { showScheduleSwitchSheet && store.state.schedule.showSwitchShiftSheet },
                set: { isPresented in
                    guard !isPresented else { return }
                    showScheduleSwitchSheet = false
                    Task {
                        await store.dispatch(action: .schedule(.switchShiftSheetToggled(false)))
                    }
                }
            ),
            onDismiss: { showScheduleSwitchSheet = false }
        ) {
            ShiftChangeSheet(currentShift: shift, feature: .schedule)
        }
        .transition(.opacity.combined(with: .scale))
    }

    /// Saves notes against this card's shift (not whichever shift is "today")
    private func saveNotes(_ notes: String) {
        Task {
            switch feature {
            case .today:
                await store.dispatch(action: .today(.updateShiftNotes(shift, notes: notes)))
            case .schedule:
                await store.dispatch(action: .schedule(.updateShiftNotes(shift, notes: notes)))
            }
        }
    }
}

// MARK: - Edit Notes Sheet View

/// Sheet view for editing shift notes.
/// Shared by the Today tab (Quick Actions) and the Schedule tab (Shift Details).
/// With `onSave`, the edited notes are handed back to the caller to stage instead of being saved here.
struct EditNotesSheetView: View {
    @Environment(\.reduxStore) var store
    @Binding var isPresented: Bool

    let shift: ScheduledShift
    let onSave: (@MainActor (String) -> Void)?

    @State private var notes: String

    init(
        isPresented: Binding<Bool>,
        shift: ScheduledShift,
        initialNotes: String? = nil,
        onSave: (@MainActor (String) -> Void)? = nil
    ) {
        self._isPresented = isPresented
        self.shift = shift
        self.onSave = onSave
        self._notes = State(initialValue: initialNotes ?? shift.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Notes Editor
                VStack(alignment: .leading, spacing: 8) {
                    Text("Shift Notes")
                        .font(.headline)
                        .foregroundColor(.primary)

                    TextEditor(text: $notes)
                    .font(.body)
                    .lineSpacing(2)
                    .frame(minHeight: 120)
                    .padding(12)
                    .background(Color(.systemGray6))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.systemGray4), lineWidth: 1)
                    )
                }
                .padding(16)

                Spacer()
            }
            .navigationTitle("Edit Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        save()
                        isPresented = false
                    }
                }
            }
            .dismissKeyboardOnTap()
        }
    }

    private func save() {
        let updatedNotes = notes
        if let onSave {
            onSave(updatedNotes)
            return
        }
        Task {
            // Today middleware persists quickActionsNotes when the sheet closes
            await store.dispatch(action: .today(.quickActionsNotesChanged(updatedNotes)))
            await store.dispatch(action: .today(.editNotesSheetToggled(false)))
        }
    }
}

// MARK: - Quick Actions Toggle Button

/// The "Actions" pill above a shift card on the Today and Schedule tabs.
/// Shows or hides that card's Quick Actions, the same way the Notes row on a shift card does.
struct QuickActionsToggleButton: View {
    @Binding var isExpanded: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    /// Blue pulled toward the text color, so the label stays readable on the
    /// tinted fill in both light and dark mode.
    private var openColor: Color {
        Color.blue.mix(with: .primary, by: 0.25)
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if reduceMotion {
                isExpanded.toggle()
            } else {
                withAnimation(.spring(response: 0.3)) {
                    isExpanded.toggle()
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.caption)

                Text("Actions")
                    .font(.footnote)
                    .fontWeight(.semibold)

                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .foregroundStyle(isExpanded ? openColor : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                Capsule()
                    .fill(Color(.tertiarySystemBackground))
                    .shadow(color: .black.opacity(0.1), radius: 4, x: 0, y: 2)
                Capsule()
                    .fill(Color.blue.opacity(isExpanded ? 0.1 : 0))
                Capsule()
                    .strokeBorder(isExpanded ? Color.blue : Color(.systemGray4), lineWidth: 1)
            }
            // Grow the tap target to about 44pt without making the header taller.
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .padding(.vertical, -6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Quick actions")
        .accessibilityValue(isExpanded ? "Shown" : "Hidden")
        .accessibilityHint(isExpanded ? "Hides switch, delete, notes and sick" : "Shows switch, delete, notes and sick")
    }
}

#Preview {
    let testShift = ScheduledShift(
        id: UUID(),
        eventIdentifier: "test-event",
        shiftType: ShiftType(
            id: UUID(),
            symbol: "sun.max.fill",
            duration: .scheduled(
                from: HourMinuteTime(hour: 6, minute: 0),
                to: HourMinuteTime(hour: 14, minute: 0)
            ),
            title: "Morning Shift",
            description: "Morning shift at main office",
            location: Location(id: UUID(), name: "Main Office", address: "123 Main St")
        ),
        date: Date(),
        notes: "Remember to bring extra coffee"
    )

    let mockState = AppState(
        today: TodayState(
            scheduledShifts: [testShift],
            todayShift: testShift
        )
    )

    let mockStore = Store(
        state: mockState,
        reducer: appReducer,
        services: ServiceContainer(),
        middlewares: []
    )

    QuickActionsView(shift: testShift)
        .environment(\.reduxStore, mockStore)
}
