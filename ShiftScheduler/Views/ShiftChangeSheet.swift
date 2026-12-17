import SwiftUI

// MARK: - Shift Display Card Component
/// Display-only shift card for ShiftChangeSheet - based on EnhancedShiftCard layout
/// Shows all shift information without interactive elements
struct ShiftDisplayCard: View {
    let shiftType: ShiftType
    let date: Date
    let label: String?
    let showBadge: Bool

    init(
        shiftType: ShiftType,
        date: Date,
        label: String? = nil,
        showBadge: Bool = false
    ) {
        self.shiftType = shiftType
        self.date = date
        self.label = label
        self.showBadge = showBadge
    }

    private var shiftStatus: ShiftStatus {
        let now = Date()

        // Create a temporary ScheduledShift to use actualStartDateTime/actualEndDateTime helpers
        let tempShift = ScheduledShift(
            eventIdentifier: "",
            shiftType: shiftType,
            date: date
        )

        let shiftStart = tempShift.actualStartDateTime()
        let shiftEnd = tempShift.actualEndDateTime()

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
        ShiftColorPalette.colorForShift(shiftType)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Main card content
            VStack(spacing: 12) {
                // Header section with optional label badge and status
                HStack {
                    if let label = label, showBadge {
                        HStack(spacing: 6) {
                            Image(systemName: labelIcon)
                                .font(.caption2)
                                .foregroundStyle(.white)

                            Text(label)
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [cardColor, cardColor.opacity(0.7)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .shadow(color: cardColor.opacity(0.3), radius: 4, x: 0, y: 2)
                        )
                    } else {
                        StatusBadge(status: shiftStatus)
                    }

                    Spacer()
                }

                // Main content section
                HStack(spacing: 12) {
                    // Shift symbol with gradient background
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [cardColor.opacity(0.2), cardColor.opacity(0.1)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 44, height: 44)

                        Text(shiftType.symbol)
                            .font(.title3)
                            .fontWeight(.bold)
                            .foregroundColor(cardColor)
                    }

                    // Shift details
                    VStack(alignment: .leading, spacing: 6) {
                        // Title
                        Text(shiftType.title)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                            .lineLimit(1)

                        // Time range with enhanced styling
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.caption2)
                                .foregroundColor(cardColor)

                            Text(shiftType.timeRangeString)
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundColor(cardColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(cardColor.opacity(0.1))
                                .overlay(
                                    Capsule()
                                        .stroke(cardColor.opacity(0.3), lineWidth: 1)
                                )
                        )

                        // Location with icon
                        HStack(spacing: 4) {
                            Image(systemName: "location.fill")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            
                            Text(shiftType.location.name)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        
                        if !shiftType.location.address.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                
                                Text(shiftType.location.address)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        // Shift description
                        if !shiftType.shiftDescription.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "text.alignleft")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)

                                Text(shiftType.shiftDescription)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }

                    Spacer()
                }
            }
            .padding(14)

            // Optional gradient footer for active shifts
            if shiftStatus == .active {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [cardColor.opacity(0.3), cardColor.opacity(0.1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 4)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(cardColor.opacity(0.2), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
        )
    }

    private var labelIcon: String {
        guard let label = label else { return "circle.fill" }
        switch label.lowercased() {
        case "current": return "circle.fill"
        case "new": return "sparkles"
        default: return "circle.fill"
        }
    }
}

struct ShiftChangeSheet: View {
    @Environment(\.reduxStore) var store

    let currentShift: ScheduledShift
    let feature: ShiftSwitchFeature  // 'today' or 'schedule'

    @State private var selectedShiftType: ShiftType?
    @State private var reason: String = ""
    /// Times for a Project shift type being switched to. Blank until picked.
    @State private var projectStart: HourMinuteTime?
    @State private var projectEnd: HourMinuteTime?
    @State private var showConfirmation = false
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var showSuccess = false

    // Animation states for staggered entrance
    @State private var showCurrentShift = false
    @State private var showTransitionIndicator = false
    @State private var showNewShiftSection = false
    @State private var showReasonField = false
    @State private var showActionButtons = false
    @FocusState private var isReasonFocused: Bool

    /// Which feature is triggering the shift switch
    enum ShiftSwitchFeature {
        case today
        case schedule
    }

    /// Get available shift types excluding current shift
    private var availableShiftTypes: [ShiftType] {
        store.state.shiftTypes.shiftTypes.filter { $0.id != currentShift.shiftType?.id }
    }

    /// The shift type to switch to: a Project type with the picked times applied.
    /// Nil until a type is chosen and, for a Project type, both times are picked.
    private var shiftTypeToSwitchTo: ShiftType? {
        guard let selectedShiftType else { return nil }
        guard selectedShiftType.hasVariableTimes else { return selectedShiftType }
        guard ShiftTimesSummary.isComplete(start: projectStart, end: projectEnd),
              let projectStart, let projectEnd else { return nil }
        return selectedShiftType.withTimes(from: projectStart, to: projectEnd)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    // Shift date header
                    shiftDateHeader
                        .offset(y: showCurrentShift ? 0 : 30)
                        .opacity(showCurrentShift ? 1 : 0)

                    // Current shift preview with entrance animation
                    currentShiftSection
                        .offset(y: showCurrentShift ? 0 : 30)
                        .opacity(showCurrentShift ? 1 : 0)

                    // Transition indicator between shifts
                    if currentShift.shiftType != nil && selectedShiftType != nil {
                        ShiftTransitionIndicator(
                            fromShift: currentShift.shiftType,
                            toShift: selectedShiftType
                        )
                        .offset(y: showTransitionIndicator ? 0 : 20)
                        .opacity(showTransitionIndicator ? 1 : 0)
                    }

                    // New shift picker with entrance animation
                    newShiftSection
                        .offset(y: showNewShiftSection ? 0 : 30)
                        .opacity(showNewShiftSection ? 1 : 0)

                    // Optional reason field with entrance animation
                    reasonSection
                        .offset(y: showReasonField ? 0 : 20)
                        .opacity(showReasonField ? 1 : 0)

                    // Action buttons with entrance animation
                    actionButtons
                        .offset(y: showActionButtons ? 0 : 20)
                        .opacity(showActionButtons ? 1 : 0)
                }
                .padding(20)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .dismissKeyboardOnTap()
            .navigationTitle("Switch Shift")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(false)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        handleDismiss()
                    }
                }
            }
            .alert("Switch Shift?", isPresented: $showConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Switch") {
                    Task {
                        await performSwitch()
                    }
                }
            } message: {
                if let newType = selectedShiftType {
                    Text("Are you sure you want to switch this shift to \(newType.symbol) \(newType.title)?")
                }
            }
            .alert("Error", isPresented: .constant(errorMessage != nil)) {
                Button("OK") {
                    errorMessage = nil
                }
            } message: {
                if let error = errorMessage {
                    Text(error)
                }
            }
            .overlay {
                if showSuccess {
                    successToast
                }
            }
        }
        .onAppear {
            selectedShiftType = availableShiftTypes.first

            // Staggered entrance animations
            withAnimation(AnimationPresets.accessible(AnimationPresets.standardSpring).delay(0.1)) {
                showCurrentShift = true
            }
            withAnimation(AnimationPresets.accessible(AnimationPresets.standardSpring).delay(0.2)) {
                showTransitionIndicator = true
            }
            withAnimation(AnimationPresets.accessible(AnimationPresets.standardSpring).delay(0.3)) {
                showNewShiftSection = true
            }
            withAnimation(AnimationPresets.accessible(AnimationPresets.standardSpring).delay(0.4)) {
                showReasonField = true
            }
            withAnimation(AnimationPresets.accessible(AnimationPresets.standardSpring).delay(0.5)) {
                showActionButtons = true
            }
        }
    }

    // MARK: - View Components

    private var shiftDateHeader: some View {
        VStack(spacing: 8) {
            Text(currentShift.date.formatted(date: .complete, time: .omitted))
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            ShiftColorPalette.colorForShift(currentShift.shiftType),
                            ShiftColorPalette.colorForShift(currentShift.shiftType).opacity(0.7)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            ShiftColorPalette.colorForShift(currentShift.shiftType).opacity(0.2),
                            lineWidth: 1
                        )
                }
        }
    }

    private var currentShiftSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Current Shift")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if let shiftType = currentShift.shiftType {
                ShiftDisplayCard(
                    shiftType: shiftType,
                    date: currentShift.date,
                    label: "Current",
                    showBadge: true
                )
            }
        }
    }

    private var newShiftSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("New Shift Type")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if availableShiftTypes.isEmpty {
                Text("No other shift types available")
                    .foregroundColor(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color(.systemGray6))
                    .cornerRadius(14)
            } else {
                // Enhanced picker with gradient styling
                Picker("Select Shift Type", selection: $selectedShiftType) {
                    Text("Select a shift type")
                        .tag(nil as ShiftType?)

                    ForEach(availableShiftTypes) { type in
                        HStack {
                            Text(type.symbol)
                            Text(type.title)
                        }
                        .tag(Optional(type))
                    }
                }
                .pickerStyle(.menu)
                .padding()
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            ShiftColorPalette.colorForShift(selectedShiftType).opacity(0.3),
                                            .clear
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1
                                )
                        }
                }

                // A Project shift type needs its times picked for this day
                if let selected = selectedShiftType, selected.hasVariableTimes {
                    ShiftTimesPicker(
                        start: $projectStart,
                        end: $projectEnd,
                        accent: ShiftColorPalette.colorForShift(selected)
                    )
                    .padding(16)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.ultraThinMaterial)
                    }
                }

                // Enhanced preview card for selected shift
                if let selected = shiftTypeToSwitchTo ?? selectedShiftType {
                    ShiftDisplayCard(
                        shiftType: selected,
                        date: currentShift.date,
                        label: "New",
                        showBadge: true
                    )
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.9).combined(with: .opacity),
                            removal: .scale(scale: 0.95).combined(with: .opacity)
                        )
                    )
                }
            }
        }
        .animation(AnimationPresets.accessible(AnimationPresets.standardSpring), value: selectedShiftType)
    }

    private var reasonSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Reason (Optional)")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            TextField("Why are you switching this shift?", text: $reason, axis: .vertical)
                .focused($isReasonFocused)
                .lineLimit(3...5)
                .padding(16)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(
                                    isReasonFocused
                                        ? ShiftColorPalette.colorForShift(selectedShiftType).opacity(0.5)
                                        : Color.clear,
                                    lineWidth: 2
                                )
                        }
                        .shadow(
                            color: isReasonFocused
                                ? ShiftColorPalette.glowColorForShift(selectedShiftType).opacity(0.2)
                                : .clear,
                            radius: 8,
                            x: 0,
                            y: 4
                        )
                }
                .animation(AnimationPresets.quickSpring, value: isReasonFocused)
        }
    }

    private var actionButtons: some View {
        GradientActionButton(
            title: "Switch Shift",
            icon: "arrow.triangle.2.circlepath",
            shiftType: selectedShiftType,
            isEnabled: shiftTypeToSwitchTo != nil && !isProcessing,
            isLoading: isProcessing,
            action: {
                showConfirmation = true
            }
        )
    }

    private var successToast: some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                ShiftColorPalette.colorForShift(selectedShiftType),
                                ShiftColorPalette.colorForShift(selectedShiftType).opacity(0.7)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text("Shift switched successfully")
                    .font(.headline)
                    .fontWeight(.semibold)
            }
            .padding(20)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                ShiftColorPalette.colorForShift(selectedShiftType).opacity(0.3),
                                lineWidth: 1.5
                            )
                    }
                    .shadow(
                        color: ShiftColorPalette.glowColorForShift(selectedShiftType).opacity(0.3),
                        radius: 12,
                        x: 0,
                        y: 6
                    )
            }
            .padding(24)
        }
        .transition(
            .asymmetric(
                insertion: .move(edge: .bottom).combined(with: .scale(scale: 0.9)).combined(with: .opacity),
                removal: .move(edge: .bottom).combined(with: .opacity)
            )
        )
        .animation(AnimationPresets.accessible(AnimationPresets.standardSpring), value: showSuccess)
    }

    // MARK: - Actions

    private func performSwitch() async {
        guard let newShiftType = shiftTypeToSwitchTo else { return }

        isProcessing = true
        errorMessage = nil

        let reasonText = reason.isEmpty ? nil : reason

        // Dispatch shift switch action based on feature
        switch feature {
        case .today:
            await store.dispatch(action: .today(.performSwitchShift(currentShift, newShiftType, reasonText)))
        case .schedule:
            await store.dispatch(action: .schedule(.performSwitchShift(currentShift, newShiftType, reasonText)))
        }

        // Wait a tiny bit for the middleware to complete and reducer to update state
        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

        // Check for errors in Redux state
        let hasError: Bool
        let errorText: String?

        switch feature {
        case .today:
            // Check toast message for errors
            if let toastMessage = store.state.today.toastMessage {
                hasError = true
                errorText = toastMessage.message
            } else if let error = store.state.today.currentError {
                hasError = true
                errorText = error.localizedDescription
            } else {
                hasError = false
                errorText = nil
            }
            
        case .schedule:
            // Check current error
            if let error = store.state.schedule.currentError {
                hasError = true
                errorText = error.localizedDescription
            } else {
                hasError = false
                errorText = nil
            }
        }

        await MainActor.run {
            isProcessing = false

            if hasError {
                // Show error - keep sheet open so user sees it
                errorMessage = errorText ?? "Failed to switch shift"
            } else {
                // Show success feedback and dismiss
                showSuccess = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()

                // Dismiss after showing success
                Task {
                    try? await Task.sleep(seconds: 1.5)
                    await MainActor.run {
                        handleDismiss()
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func handleDismiss() {
        switch feature {
        case .today:
            Task {
                await store.dispatch(action: .today(.switchShiftSheetDismissed))
            }
        case .schedule:
            Task {
                await store.dispatch(action: .schedule(.switchShiftSheetToggled(false)))
            }
        }
    }
}

#Preview("Shift Change Sheet") {
    // Sample location and shift types
    let location = Location(id: UUID(), name: "Preview HQ", address: "123 Main St")
    let morning = ShiftType(
        id: UUID(),
        symbol: "☀️",
        duration: .scheduled(
            from: HourMinuteTime(hour: 7, minute: 0),
            to: HourMinuteTime(hour: 15, minute: 0)
        ),
        title: "Morning",
        description: "Morning shift",
        location: location
    )
    let evening = ShiftType(
        id: UUID(),
        symbol: "🌙",
        duration: .scheduled(
            from: HourMinuteTime(hour: 15, minute: 0),
            to: HourMinuteTime(hour: 23, minute: 0)
        ),
        title: "Evening",
        description: "Evening shift",
        location: location
    )
    let scheduledShift = ScheduledShift(
        id: UUID(),
        eventIdentifier: UUID().uuidString,
        shiftType: morning,
        date: Date()
    )
    // Build preview store
    let previewStore: Store = {
        var state = AppState()
        state.today.scheduledShifts = [scheduledShift]
        state.today.isLoading = false
        state.isCalendarAuthorized = true
        state.isCalendarAuthorizationVerified = true
        state.locations.locations = [location]
        state.shiftTypes.shiftTypes = [morning, evening]
        return Store(
            state: state,
            reducer: appReducer,
            services: ServiceContainer(),
            middlewares: [
                scheduleMiddleware,
                todayMiddleware,
                locationsMiddleware,
                shiftTypesMiddleware,
                changeLogMiddleware,
                settingsMiddleware,
                loggingMiddleware
            ]
        )
    }()
    ShiftChangeSheet(
        currentShift: scheduledShift,
        feature: .today
    )
    .environment(\.reduxStore, previewStore)
    .padding()
}
