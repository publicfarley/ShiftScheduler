import SwiftUI

/// Quick Actions section for managing today's shift
/// Displays action buttons: Switch Shift, Delete Shift, Edit Notes, and Sick / Not Sick
struct QuickActionsView: View {
    @Environment(\.reduxStore) var store

    let shift: ScheduledShift

    @State private var showDeleteConfirmation = false
    @State private var showEditNotesSheet = false
    @State private var showMarkAsSickSheet = false

    var body: some View {
        VStack(spacing: 12) {
            // Section Title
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

            // Three action buttons in a row
            HStack(spacing: 12) {
                // Switch Shift Button
                Button(action: {
                    Task {
                        await store.dispatch(action: .today(.switchShiftTapped(shift)))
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
                    Task {
                        await store.dispatch(action: .today(.deleteShiftRequested(shift)))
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
                    // Initialize notes with existing shift notes
                    Task {
                        await store.dispatch(action: .today(.quickActionsNotesChanged(shift.notes ?? "")))
                        await store.dispatch(action: .today(.editNotesSheetToggled(true)))
                    }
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

                // Mark as Sick / Not Sick Button
                // When the day is marked sick, this button reverts it back to the
                // originally scheduled shift (the shift type is kept on the event,
                // only the sick flag and reason are removed).
                if shift.isSickDay {
                    Button(action: {
                        Task {
                            await store.dispatch(action: .today(.unmarkShiftAsSick(shift)))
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
                Task {
                    await store.dispatch(action: .today(.deleteShiftCancelled))
                }
            }
            Button("Delete", role: .destructive) {
                Task {
                    await store.dispatch(action: .today(.deleteShiftConfirmed))
                }
                showDeleteConfirmation = false
            }
        } message: {
            Text("Are you sure you want to delete this shift? This action cannot be undone.")
        }
        .sheet(isPresented: $showEditNotesSheet) {
            EditNotesSheetView(isPresented: $showEditNotesSheet, shift: shift)
        }
        .sheet(isPresented: $showMarkAsSickSheet) {
            MarkAsSickSheet(shift: shift)
        }
        .transition(.opacity.combined(with: .scale))
    }
}

// MARK: - Edit Notes Sheet View

/// Sheet view for editing shift notes.
/// Shared by the Today tab (Quick Actions) and the Schedule tab (Shift Details).
struct EditNotesSheetView: View {
    @Environment(\.reduxStore) var store
    @Binding var isPresented: Bool

    let shift: ScheduledShift
    let feature: ShiftEditFeature

    @State private var notes: String

    init(isPresented: Binding<Bool>, shift: ScheduledShift, feature: ShiftEditFeature = .today) {
        self._isPresented = isPresented
        self.shift = shift
        self.feature = feature
        self._notes = State(initialValue: shift.notes ?? "")
    }

    var body: some View {
        NavigationView {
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
        let feature = feature
        let shift = shift
        Task {
            switch feature {
            case .today:
                // Today middleware persists quickActionsNotes when the sheet closes
                await store.dispatch(action: .today(.quickActionsNotesChanged(updatedNotes)))
                await store.dispatch(action: .today(.editNotesSheetToggled(false)))
            case .schedule:
                guard updatedNotes != (shift.notes ?? "") else { return }
                await store.dispatch(action: .schedule(.updateShiftNotes(shift, notes: updatedNotes)))
            }
        }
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
