import SwiftUI

// MARK: - Shift Details View
/// Modal sheet view displaying detailed information about a scheduled shift
/// Allows viewing shift details and performing actions (switch, edit notes, sick / not sick, delete)
/// Automatically updates when the shift data changes in Redux state
struct ShiftDetailsView: View {
    @Environment(\.reduxStore) var store

    let initialShiftId: UUID

    @State private var showingDeleteConfirmation = false
    @State private var showEditNotesSheet = false
    @State private var showMarkAsSickSheet = false
    @State private var isSaving = false
    /// Why the staged date change could not be saved (e.g. it overlaps another shift)
    @State private var moveErrorMessage: String?

    /// Unsaved notes / sick edits. Nil until the user stages an edit; written on Done, dropped on Cancel.
    @State private var draft: ShiftDraft?

    /// Computed property that always reads the latest shift data from Redux store
    private var shift: ScheduledShift? {
        store.state.schedule.selectedShiftForDetail
    }

    /// The shift's editable fields as the user currently sees them (saved values plus staged edits)
    private func currentDraft(for shift: ScheduledShift) -> ShiftDraft {
        draft ?? ShiftDraft(shift: shift)
    }

    private func stageEdit(for shift: ScheduledShift, _ edit: (inout ShiftDraft) -> Void) {
        var updated = currentDraft(for: shift)
        edit(&updated)
        draft = updated
    }

    /// Writes any staged edits to the calendar, then closes the sheet
    private func saveAndDismiss() {
        guard !isSaving else { return }
        isSaving = true
        let staged = draft
        let saved = shift
        Task {
            if let staged, let saved {
                for change in staged.changes(from: saved) {
                    switch change {
                    case .updateTimes(let start, let end):
                        await store.dispatch(action: .schedule(.updateShiftTimes(saved, start: start, end: end)))
                    case .markSick(let reason):
                        await store.dispatch(action: .schedule(.markShiftAsSick(saved, reason: reason)))
                    case .unmarkSick:
                        await store.dispatch(action: .schedule(.unmarkShiftAsSick(saved)))
                    case .updateNotes(let notes):
                        await store.dispatch(action: .schedule(.updateShiftNotes(saved, notes: notes)))
                    case .moveDate(let date):
                        await store.dispatch(action: .schedule(.moveShiftDate(saved, to: date)))
                        // Keep the sheet open so the user can pick another date
                        if let error = store.state.schedule.currentError {
                            moveErrorMessage = Self.moveFailureMessage(error)
                            isSaving = false
                            return
                        }
                    }
                }
            }
            await store.dispatch(action: .schedule(.shiftDetailDismissed))
        }
    }

    private static func moveFailureMessage(_ error: ScheduleError) -> String {
        if case .overlappingShifts(let date, let titles) = error {
            let day = date.formatted(date: .abbreviated, time: .omitted)
            let names = titles.isEmpty ? "another shift" : titles.joined(separator: ", ")
            return "It would overlap \(names) on \(day). Pick another date, or change that shift first."
        }
        return error.localizedDescription
    }

    private var shiftStatus: ShiftStatus {
        guard let shift = shift else { return .upcoming }

        let now = Date()

        // Use actual start/end date-times for multi-day shift support
        let shiftStart = shift.actualStartDateTime()
        let shiftEnd = shift.actualEndDateTime()

        // Determine status based on current time relative to shift date-time range
        if now < shiftStart {
            return .upcoming
        } else if now >= shiftStart && now <= shiftEnd {
            return .active
        } else {
            return .completed
        }
    }

    private var cardColor: Color {
        guard let shift = shift,
              let shiftType = shift.shiftType else { return .blue }
        return ShiftColorPalette.colorForShift(shiftType)
    }

    private var formattedTime: String {
        guard let shift = shift,
              let shiftType = shift.shiftType else { return "All Day" }

        // Use timeRangeString which includes +1 indicator for overnight shifts
        return shiftType.duration.timeRangeString
    }

    var body: some View {
        NavigationStack {
            Group {
                if let currentShift = shift {
                    shiftContentView(for: currentShift)
                } else {
                    // Fallback if shift data is unavailable
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 48))
                            .foregroundColor(.orange)
                        Text("Shift Not Found")
                            .font(.headline)
                        Text("The shift data could not be loaded.")
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    // Discards any staged notes / sick edits
                    Button("Cancel") {
                        Task {
                            await store.dispatch(action: .schedule(.shiftDetailDismissed))
                        }
                    }
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        saveAndDismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .principal) {
                    Text("Shift Details")
                        .font(.headline)
                }
            }
        }
        .sheet(isPresented: .constant(store.state.schedule.showSwitchShiftSheet), onDismiss: {
            Task {
                await store.dispatch(action: .schedule(.switchShiftSheetToggled(false)))
            }
        }) {
            if let currentShift = shift {
                ShiftChangeSheet(currentShift: currentShift, feature: .schedule)
                    .environment(\.reduxStore, store)
            }
        }
        .sheet(isPresented: $showEditNotesSheet) {
            if let currentShift = shift {
                EditNotesSheetView(
                    isPresented: $showEditNotesSheet,
                    shift: currentShift,
                    initialNotes: currentDraft(for: currentShift).notes,
                    onSave: { newNotes in stageEdit(for: currentShift) { $0.notes = newNotes } }
                )
                    .environment(\.reduxStore, store)
            }
        }
        .sheet(isPresented: $showMarkAsSickSheet) {
            if let currentShift = shift {
                MarkAsSickSheet(shift: currentShift, onConfirm: { reason in
                    stageEdit(for: currentShift) {
                        $0.isSickDay = true
                        $0.sickReason = reason
                    }
                })
                    .environment(\.reduxStore, store)
            }
        }
        .alert("Delete Shift?", isPresented: $showingDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                if let currentShift = shift {
                    Task {
                        await store.dispatch(action: .schedule(.deleteShift(currentShift)))
                        await store.dispatch(action: .schedule(.shiftDetailDismissed))
                    }
                }
            }
        } message: {
            Text("This shift will be permanently deleted. This action cannot be undone.")
        }
        .alert(
            "Can't Move Shift",
            isPresented: Binding(get: { moveErrorMessage != nil }, set: { if !$0 { moveErrorMessage = nil } })
        ) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(moveErrorMessage ?? "")
        }
    }

    // MARK: - Content Views

    private func shiftContentView(for currentShift: ScheduledShift) -> some View {
        let edited = currentDraft(for: currentShift)
        let isSick = edited.isSickDay
        let sickReason = edited.sickReason
        let notesText = edited.notes
        return ScrollView {
            VStack(spacing: 24) {
                // Header with shift symbol and status
                VStack(spacing: 16) {
                    HStack {
                        StatusBadge(status: shiftStatus)
                        Spacer()
                    }

                    HStack(spacing: 16) {
                        // Shift symbol
                        if let shiftType = currentShift.shiftType {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [cardColor.opacity(0.2), cardColor.opacity(0.1)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )

                                Text(shiftType.symbol)
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundColor(cardColor)
                            }
                            .frame(width: 80, height: 80)

                            VStack(alignment: .leading, spacing: 8) {
                                Text(shiftType.title)
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundColor(.primary)

                                Text(edited.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.white)
                        .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                )

                // Sick day status section (if applicable)
                if isSick {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            Image(systemName: "thermometer.medium")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(.orange)
                                .frame(width: 50, height: 50)
                                .background(
                                    Circle()
                                        .fill(Color.orange.opacity(0.15))
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Out Sick")
                                    .font(.headline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.orange)

                                Text(currentShift.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()
                        }

                        // Sick day REASON (primary info)
                        if let reason = sickReason, !reason.isEmpty {
                            Divider()
                                .padding(.vertical, 4)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "heart.text.square")
                                        .font(.caption)
                                        .foregroundColor(.orange)

                                    Text("Reason")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .textCase(.uppercase)
                                        .foregroundColor(.orange)
                                }

                                Text(reason)
                                    .font(.body)
                                    .foregroundColor(.primary)
                                    .lineLimit(nil)
                            }
                        }

                        // Additional user notes (secondary info)
                        if !notesText.isEmpty {
                            Divider()
                                .padding(.vertical, 4)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "note.text")
                                        .font(.caption)
                                        .foregroundColor(.orange)

                                    Text("Additional Notes")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .textCase(.uppercase)
                                        .foregroundColor(.orange)
                                }

                                Text(notesText)
                                    .font(.body)
                                    .foregroundColor(.secondary)
                                    .lineLimit(nil)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(.white)
                            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                    )
                }

                // Project shift: its own start and end time, staged until Done
                if currentShift.canEditTimes {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.fill")
                                .font(.body)
                                .foregroundColor(cardColor)

                            Text("Times")
                                .font(.headline)
                                .foregroundColor(.primary)
                        }

                        ShiftTimesPicker(
                            start: Binding(
                                get: { currentDraft(for: currentShift).startTime },
                                set: { newValue in stageEdit(for: currentShift) { $0.startTime = newValue } }
                            ),
                            end: Binding(
                                get: { currentDraft(for: currentShift).endTime },
                                set: { newValue in stageEdit(for: currentShift) { $0.endTime = newValue } }
                            ),
                            accent: cardColor
                        )

                        Text("Change the times if the work runs shorter or longer than planned. Saved when you tap Done.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(.white)
                            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                    )
                }

                // Details section
                VStack(spacing: 16) {
                    if !currentShift.canEditTimes {
                        DetailRow(
                            icon: "clock.fill",
                            label: "Time",
                            value: formattedTime,
                            color: cardColor
                        )

                        Divider()
                    }

                    if let location = currentShift.shiftType?.location {
                        DetailRow(
                            icon: "mappin.circle.fill",
                            label: "Location",
                            value: location.name,
                            color: cardColor
                        )

                        Divider()
                    }

                    // Date: staged like the other edits and saved on Done
                    HStack(spacing: 12) {
                        Image(systemName: "calendar")
                            .font(.body)
                            .foregroundColor(cardColor)
                            .frame(width: 24)

                        Text("Date")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .textCase(.uppercase)

                        Spacer()

                        DatePicker(
                            "Date",
                            selection: Binding(
                                get: { currentDraft(for: currentShift).date },
                                set: { newValue in stageEdit(for: currentShift) { $0.date = newValue } }
                            ),
                            displayedComponents: .date
                        )
                        .labelsHidden()
                        .tint(cardColor)
                        .disabled(isSaving)
                        .accessibilityLabel("Shift date")
                        .accessibilityHint("Moves the shift to another day when you tap Done")
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.white)
                        .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                )

                // Description if available
                if let shiftType = currentShift.shiftType,
                   !shiftType.shiftDescription.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Description")
                            .font(.headline)
                            .foregroundColor(.primary)

                        Text(shiftType.shiftDescription)
                            .font(.body)
                            .foregroundColor(.secondary)
                            .lineLimit(nil)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(.white)
                            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                    )
                }

                // Notes section for regular shifts (not sick days - they show notes in the sick status section)
                if !isSick,
                   !notesText.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "note.text")
                                .font(.body)
                                .foregroundColor(cardColor)

                            Text("Notes")
                                .font(.headline)
                                .foregroundColor(.primary)
                        }

                        Text(notesText)
                            .font(.body)
                            .foregroundColor(.secondary)
                            .lineLimit(nil)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(.white)
                            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                    )
                }

                // Action buttons
                VStack(spacing: 12) {
                    Button(action: {
                        Task {
                            await store.dispatch(action: .schedule(.switchShiftTapped(currentShift)))
                        }
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.body)
                            Text("Switch Shift")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .background(
                            LinearGradient(
                                colors: [cardColor, cardColor.opacity(0.8)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .foregroundColor(.white)
                        .cornerRadius(10)
                    }

                    // Edit Notes and Sick / Not Sick (same actions as Today's Quick Actions)
                    HStack(spacing: 12) {
                        Button(action: { showEditNotesSheet = true }) {
                            HStack(spacing: 8) {
                                Image(systemName: "note.text")
                                    .font(.body)
                                Text("Notes")
                                    .fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(12)
                            .background(Color.green.opacity(0.12))
                            .foregroundColor(.green)
                            .cornerRadius(10)
                        }
                        .accessibilityLabel("Edit notes")

                        if isSick {
                            Button(action: {
                                stageEdit(for: currentShift) {
                                    $0.isSickDay = false
                                    $0.sickReason = nil
                                }
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "arrow.uturn.backward")
                                        .font(.body)
                                    Text("Not Sick")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(12)
                                .background(Color.indigo.opacity(0.12))
                                .foregroundColor(.indigo)
                                .cornerRadius(10)
                            }
                            .accessibilityLabel("Not sick")
                            .accessibilityHint("Cancels the sick day and restores your scheduled shift when you tap Done")
                        } else {
                            Button(action: { showMarkAsSickSheet = true }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "thermometer.medium")
                                        .font(.body)
                                    Text("Sick")
                                        .fontWeight(.semibold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(12)
                                .background(Color.orange.opacity(0.12))
                                .foregroundColor(.orange)
                                .cornerRadius(10)
                            }
                            .accessibilityLabel("Mark as sick")
                        }
                    }

                    Button(action: { showingDeleteConfirmation = true }) {
                        HStack(spacing: 8) {
                            Image(systemName: "trash")
                                .font(.body)
                            Text("Delete Shift")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .background(Color.red.opacity(0.1))
                        .foregroundColor(.red)
                        .cornerRadius(10)
                    }
                }

                Spacer()
            }
            .padding(16)
        }
        .background(Color(.systemGray6))
    }
}

// MARK: - Detail Row Component
/// Reusable component for displaying key-value pairs in shift details
struct DetailRow: View {
    let icon: String
    let label: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundColor(color)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)

                Text(value)
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
            }

            Spacer()
        }
    }
}

//#Preview {
//    let sampleLocation = Location(id: UUID(), name: "Main Office", address: "123 Main St")
//    let sampleShiftType = ShiftType(
//        id: UUID(),
//        symbol: "🌅",
//        duration: .scheduled(
//            from: HourMinuteTime(hour: 9, minute: 0),
//            to: HourMinuteTime(hour: 17, minute: 0)
//        ),
//        title: "Morning Shift",
//        description: "Regular morning shift with breaks",
//        location: sampleLocation
//    )
//    let sampleShift = ScheduledShift(
//        id: UUID(),
//        eventIdentifier: UUID().uuidString,
//        shiftType: sampleShiftType,
//        date: Date()
//    )
//
//    let store = shiftDetailsPreviewStore
//    // Configure preview store with sample shift
//    var previewState = store.state
//    previewState.schedule.selectedShiftId = sampleShift.id
//    previewState.schedule.selectedShiftForDetail = sampleShift
//    previewState.schedule.showShiftDetail = true
//
//    return ShiftDetailsView(initialShiftId: sampleShift.id)
//        .environment(\.reduxStore, store)
//}
//
//private let shiftDetailsPreviewStore: Store = {
//    let store = Store(
//        state: AppState(),
//        reducer: appReducer,
//        services: ServiceContainer(),
//        middlewares: [
//            scheduleMiddleware,
//            todayMiddleware,
//            locationsMiddleware,
//            shiftTypesMiddleware,
//            changeLogMiddleware,
//            settingsMiddleware,
//            loggingMiddleware
//        ]
//    )
//    return store
//}()
