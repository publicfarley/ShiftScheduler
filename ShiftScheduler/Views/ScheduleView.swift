import SwiftUI
import OSLog

private let logger = Logger(subsystem: "com.shiftscheduler.views", category: "Schedule")

struct ScheduleView: View {
    @Environment(\.reduxStore) var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var listOpacity: Double = 1
    @State private var showBulkDeleteConfirmation = false
    /// Cards whose Quick Actions are revealed. Keyed by event identifier because
    /// a shift's `id` can change every time the calendar is reloaded.
    @State private var shiftsShowingQuickActions: Set<String> = []
    @State private var scrollPosition = ScrollPosition()
    // The values below are only read from event handlers, never from `body`,
    // so updating them while scrolling doesn't redraw the screen.
    @State private var scrollOffset: CGFloat = 0
    /// Bottom edge of the area above the tab bar, in global coordinates.
    @State private var safeAreaBottom: CGFloat = 0
    /// List position from before each card's actions were revealed.
    @State private var offsetsBeforeReveal: [String: CGFloat] = [:]
    /// The card whose actions were just opened and may need scrolling into view.
    @State private var shiftAwaitingReveal: String?
    /// Widest the stacked calendar + shift list grows before centering, so wide
    /// iPad windows keep the same calendar-above-shifts layout as portrait.
    private let maxContentWidth: CGFloat = 820

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Title
                Text("Schedule")
                    .fontWeight(.bold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 6)

                if !store.state.schedule.isCalendarAuthorized {
                    authorizationRequiredView
                } else {
                    scheduleContentView
                }
            }

            // Success Toast - Centered overlay
            if store.state.schedule.showSuccessToast, let message = store.state.schedule.successMessage {
                VStack {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.headline)
                                .foregroundColor(.green)

                            Text(message)
                                .font(.body)
                                .fontWeight(.medium)
                                .foregroundColor(.primary)

                            Spacer()

                            Button(action: {
                                Task {
                                    await store.dispatch(action: .schedule(.dismissSuccessToast))
                                }
                            }) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.green.opacity(0.9))
                    .border(Color.green, width: 1)
                    .cornerRadius(12)
                    .padding(16)
                    .frame(maxWidth: 400)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: 80)
                .transition(.asymmetric(insertion: .scale.combined(with: .opacity),
                                       removal: .scale.combined(with: .opacity)))
                .task {
                    // Auto-dismiss after 3 seconds
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    await store.dispatch(action: .schedule(.dismissSuccessToast))
                }
            }

            // Loading Overlay
            if store.state.schedule.isLoading || store.state.schedule.isRestoringStacks {
                LoadingOverlayView(message: nil)
            } else if store.state.schedule.isLoadingAdditionalShifts {
                LoadingOverlayView(message: "Loading additional shifts...")
            }
        }
        .assistantButton()
        .sheet(
            isPresented: Binding(
                get: { store.state.schedule.showAddShiftSheet },
                set: { _ in
                    // Binding is read-only - reducer controls sheet presentation
                    // Sheet only closes via Cancel button or successful save
                }
            ),
            onDismiss: {
                Task {
                    await store.dispatch(action: .schedule(.addShiftSheetDismissed))
                }
            }
        ) {
            AddShiftModalView(
                isPresented: Binding(
                    get: { store.state.schedule.showAddShiftSheet },
                    set: { _ in
                        // Binding is read-only - reducer controls sheet state
                        // based on .addShiftResponse success/failure
                    }
                ),
                availableShiftTypes: store.state.shiftTypes.shiftTypes,
                // With no day selected, start the add flow on the month being viewed
                preselectedDate: store.state.schedule.isDateSelected
                    ? store.state.schedule.selectedDate
                    : store.state.schedule.displayedMonth,
                currentError: store.state.schedule.currentError,
                onAddShift: { date, shiftType, notes in
                    await store.dispatch(action: .schedule(.addShift(date: date, shiftType: shiftType, notes: notes)))
                },
                onDismissError: {
                    await store.dispatch(action: .schedule(.dismissError))
                },
                onCancel: {
                    Task {
                        await store.dispatch(action: .schedule(.addShiftSheetDismissed))
                    }
                }
            )
        }
        .sheet(
            isPresented: .constant(store.state.schedule.showFilterSheet),
            onDismiss: {
                Task {
                    await store.dispatch(action: .schedule(.filterSheetToggled(false)))
                }
            }
        ) {
            ScheduleFilterSheetView()
        }
        .sheet(
            isPresented: .constant(store.state.schedule.showShiftDetail),
            onDismiss: {
                Task {
                    await store.dispatch(action: .schedule(.shiftDetailDismissed))
                }
            }
        ) {
            if let shiftId = store.state.schedule.selectedShiftId {
                ShiftDetailsView(initialShiftId: shiftId)
                    .environment(\.reduxStore, store)
            }
        }
        .sheet(
            isPresented: .constant(store.state.schedule.showOverlapResolution),
            onDismiss: {
                Task {
                    await store.dispatch(action: .schedule(.overlapResolutionDismissed))
                }
            }
        ) {
            if let date = store.state.schedule.overlapDate,
               !store.state.schedule.overlappingShifts.isEmpty {
                OverlapResolutionSheet(
                    date: date,
                    overlappingShifts: store.state.schedule.overlappingShifts
                )
                .environment(\.reduxStore, store)
            }
        }
        .sheet(
            isPresented: .constant(store.state.schedule.showBulkAddSheet),
            onDismiss: {
                Task {
                    await store.dispatch(action: .schedule(.clearSelectedDates))
                }
            }
        ) {
            DateShiftAssignmentView()
        }
        .onAppear {
            logger.debug("ScheduleView appeared - selectedDate: \(store.state.schedule.selectedDate.formatted()), shifts count: \(store.state.schedule.scheduledShifts.count), filtered: \(store.state.schedule.filteredShifts.count)")
            Task {
                await store.dispatch(action: .schedule(.initializeAndLoadScheduleData))
            }
        }
        .onChange(of: store.state.schedule.scheduledShifts) { _, shifts in
            logger.debug("Shifts loaded - count: \(shifts.count), selectedDate: \(store.state.schedule.selectedDate.formatted()), filtered: \(store.state.schedule.filteredShifts.count)")
        }
        .dismissKeyboardOnTap()
        .bulkDeleteConfirmationAlert(
            isPresented: $showBulkDeleteConfirmation,
            count: store.state.schedule.selectionCount,
            onConfirm: {
                Task {
                    await store.dispatch(action: .schedule(.bulkDeleteConfirmed(Array(store.state.schedule.selectedShiftIds))))
                }
            },
            onCancel: {}
        )
    }

    // MARK: - Computed Properties

    private var formattedSelectedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        return formatter.string(from: store.state.schedule.selectedDate)
    }

    private var scheduledShiftsByDate: [Date: [ScheduledShift]] {
        var shiftsByDate: [Date: [ScheduledShift]] = [:]
        let calendar = Calendar.current

        for shift in store.state.schedule.scheduledShifts {
            let dateKey = calendar.startOfDay(for: shift.date)
            shiftsByDate[dateKey, default: []].append(shift)
        }
        return shiftsByDate
    }



    // MARK: - View Components

    private var authorizationRequiredView: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 48))
                .foregroundColor(.red)
            Text("Calendar Access Required")
                .font(.headline)
            Text("ShiftScheduler needs calendar access to view your schedule.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .font(.body)
            Button("Open Settings") {
                if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settingsUrl)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private var scheduleContentView: some View {
        VStack(spacing: 0) {
            // TOOLBAR - Always visible at top
            if store.state.schedule.isInSelectionMode {
                SelectionToolbarView(
                    selectionCount: store.state.schedule.selectionCount,
                    canDelete: store.state.schedule.canDeleteSelectedShifts,
                    isDeleting: store.state.schedule.isDeletingShift,
                    selectionMode: store.state.schedule.selectionMode,
                    onDelete: {
                        // Show confirmation dialog before deleting
                        showBulkDeleteConfirmation = true
                    },
                    onAdd: {
                        // Dispatch bulk add request to show the assignment flow
                        Task {
                            await store.dispatch(action: .schedule(.bulkAddRequested))
                        }
                    },
                    onClear: {
                        Task {
                            await store.dispatch(action: .schedule(.clearSelection))
                        }
                    },
                    onExit: {
                        Task {
                            await store.dispatch(action: .schedule(.exitSelectionMode))
                        }
                    }
                )
            } else {
                // Normal header buttons
                HStack(spacing: 16) {
                    // Menu with add and bulk add options
                    Menu {
                        Button(action: {
                            Task {
                                await store.dispatch(action: .schedule(.addShiftButtonTapped))
                            }
                        }) {
                            Label("Add Single Shift", systemImage: "plus.circle")
                        }

                        Button(action: {
                            Task {
                                await store.dispatch(action: .schedule(.enterSelectionMode(mode: .add, firstId: UUID())))
                            }
                        }) {
                            Label("Add Multiple Shifts", systemImage: "plus.circle.fill")
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus.circle")
                                .font(.title2)
                                .foregroundColor(.primary)
                            Text("Add")
                                .font(.caption2)
                                .fontWeight(.medium)
                                .foregroundColor(.primary)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Spacer()
                    todayButton
                    filterButton
                }
                .readableContentWidth(560)
                .padding(.horizontal, 20)
                .padding(.vertical, 6)
                .background(
                    Color(.systemBackground)
                        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
                )
            }

            // CONTENT - the selected day's shifts always sit under the current month,
            // centered at a capped width in wide windows.
            ScrollView {
                VStack(spacing: 0) {
                    calendarSection
                    shiftsSection
                }
                .padding(.vertical, 4)
                .readableContentWidth(maxContentWidth)
            }
            // Room to scroll the last items above the floating assistant button.
            .contentMargins(.bottom, AssistantButtonModifier.clearance, for: .scrollContent)
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                scrollOffset = offset
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .global).maxY
        } action: { bottom in
            safeAreaBottom = bottom
        }
        .onChange(of: offersQuickActions) { _, offered in
            if !offered {
                hideAllQuickActions()
            }
        }
        .onChange(of: store.state.schedule.selectedDate) { _, _ in
            hideAllQuickActions()
            resetListAnimation()
        }
    }

    /// Horizontal inset for shift cards; matches the calendar's peek width.
    private let cardHorizontalPadding: CGFloat = 40

    private var calendarSection: some View {
        VStack(spacing: 0) {
            // Horizontally scrollable month views
            ScrollableMonthView(
                selectedDate: Binding(
                    get: { store.state.schedule.selectedDate },
                    set: { date in
                        Task {
                            await store.dispatch(action: .schedule(.selectedDateChanged(date)))
                        }
                    }
                ),
                displayedMonth: Binding(
                    get: { store.state.schedule.displayedMonth },
                    set: { month in
                        Task {
                            // Normalize month to first day at start-of-day
                            let calendar = Calendar.current
                            let components = calendar.dateComponents([.year, .month], from: month)
                            let normalizedMonth = calendar.date(from: components) ?? month
                            await store.dispatch(action: .schedule(.displayedMonthChanged(normalizedMonth)))
                        }
                    }
                ),
                scrollToDateTrigger: Binding(
                    get: { store.state.schedule.scrollToDateTrigger },
                    set: { _ in
                        // Binding is read-only - reducer controls scroll trigger
                    }
                ),
                scheduledShiftsByDate: scheduledShiftsByDate,
                selectionMode: store.state.schedule.selectionMode,
                selectedDates: store.state.schedule.selectedDates,
                isDateSelected: store.state.schedule.isDateSelected
            )

            // Selected date display - fixed position at bottom
            if store.state.schedule.isDateSelected {
                Text(formattedSelectedDate)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(selectionTransition)
            }
        }
        .animation(selectionAnimation, value: store.state.schedule.isDateSelected)
    }

    /// Whether the area under the calendar has anything to show: a selected day's shifts,
    /// or a date-range filter's results (which don't depend on a selected day).
    private var showsShiftsSection: Bool {
        store.state.schedule.isDateSelected
            || (store.state.schedule.filterDateRangeStart != nil && store.state.schedule.filterDateRangeEnd != nil)
    }

    /// How the selected day's label and shifts leave when the selection is cleared:
    /// they dissolve where they are rather than sliding away.
    private var selectionTransition: DematerializeTransition {
        DematerializeTransition(blurs: !reduceMotion)
    }

    private var selectionAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.3)
    }

    private var shiftsSection: some View {
        VStack(spacing: 12) {
            // Shifts list or empty state
            if showsShiftsSection {
                Group {
                    if store.state.schedule.filteredShifts.isEmpty {
                        emptyStateView
                    } else {
                        shiftsContentView
                    }
                }
                .opacity(listOpacity)
                .transition(selectionTransition)
            }
        }
        .padding(.bottom, 20)
        .animation(selectionAnimation, value: showsShiftsSection)
    }

    private var shiftsContentView: some View {
        VStack(spacing: 12) {
            // Active filters indicator
            if store.state.schedule.hasActiveFilters {
                activeFiltersIndicator
            }

            // Shift count
            HStack {
                if store.state.schedule.hasActiveFilters {
                    Button(action: clearAllFilters) {
                        Text("Clear filters")
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }
                Spacer()
            }
            .padding(.horizontal)

            // Shifts
            VStack(spacing: 20) {
                ForEach(store.state.schedule.filteredShifts, id: \.id) { shift in
                    VStack(spacing: 8) {
                        if offersQuickActions {
                            HStack {
                                Spacer()
                                QuickActionsToggleButton(isExpanded: quickActionsExpanded(for: shift))
                            }
                            .padding(.horizontal, cardHorizontalPadding)
                        }

                        shiftCard(for: shift)

                        if offersQuickActions && shiftsShowingQuickActions.contains(shift.eventIdentifier) {
                            QuickActionsView(shift: shift, feature: .schedule, showsTitle: false)
                                .padding(.horizontal, cardHorizontalPadding)
                                .onGeometryChange(for: CGFloat.self) { proxy in
                                    proxy.frame(in: .global).maxY
                                } action: { bottom in
                                    revealQuickActions(for: shift, actionsBottom: bottom)
                                }
                        }
                    }
                }
            }
        }
    }

    /// Each of the selected date's cards gets an Actions button, like the Today tab.
    /// Not offered while bulk-selecting or when a date range filter lists many days.
    private var offersQuickActions: Bool {
        !store.state.schedule.isInSelectionMode
            && store.state.schedule.filterDateRangeStart == nil
    }

    private func quickActionsExpanded(for shift: ScheduledShift) -> Binding<Bool> {
        Binding(
            get: { shiftsShowingQuickActions.contains(shift.eventIdentifier) },
            set: { isExpanded in
                let id = shift.eventIdentifier
                if isExpanded {
                    offsetsBeforeReveal[id] = scrollOffset
                    shiftAwaitingReveal = id
                    shiftsShowingQuickActions.insert(id)
                } else {
                    shiftAwaitingReveal = nil
                    shiftsShowingQuickActions.remove(id)
                    if let previous = offsetsBeforeReveal.removeValue(forKey: id) {
                        restoreScroll(to: previous)
                    }
                }
            }
        )
    }

    /// Slides the list up just far enough to show newly opened actions above the
    /// tab bar and the assistant button.
    private func revealQuickActions(for shift: ScheduledShift, actionsBottom: CGFloat) {
        guard shiftAwaitingReveal == shift.eventIdentifier else { return }
        shiftAwaitingReveal = nil
        scroll(to: QuickActionsScroll.revealOffset(
            current: scrollOffset,
            actionsBottom: actionsBottom,
            visibleBottom: safeAreaBottom - AssistantButtonModifier.clearance
        ))
    }

    private func restoreScroll(to previous: CGFloat) {
        scroll(to: QuickActionsScroll.restoreOffset(current: scrollOffset, beforeReveal: previous))
    }

    private func hideAllQuickActions() {
        let earliest = offsetsBeforeReveal.values.min()
        shiftsShowingQuickActions = []
        offsetsBeforeReveal = [:]
        shiftAwaitingReveal = nil
        if let earliest {
            restoreScroll(to: earliest)
        }
    }

    private func scroll(to offset: CGFloat?) {
        guard let offset else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.35)) {
            scrollPosition.scrollTo(y: offset)
        }
    }

        private func resetListAnimation() {
        listOpacity = 0
        Task {
            try? await Task.sleep(nanoseconds: 50_000_000) // 0.05 seconds
            withAnimation(.easeIn(duration: 0.6)) {
                listOpacity = 1
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 0) {
            Spacer()

            if store.state.schedule.hasActiveFilters {
                // Filter-specific empty state
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.title2)
                        .foregroundColor(.secondary)

                    VStack(spacing: 2) {
                        Text("No Shifts Found")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)

                        Text("Try adjusting your filters or clearing them to see more shifts.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Button(action: clearAllFilters) {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))

                            Text("Clear Filters")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundColor(.white)
                        .background(
                            LinearGradient(
                                gradient: Gradient(colors: [.blue, .cyan]),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .cornerRadius(6)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.systemBackground))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color(.systemGray4), lineWidth: 2)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)
                )
                .padding(.horizontal, cardHorizontalPadding)
            } else {
                // No filter - standard "No shift scheduled" state matching TodayView
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.title2)
                        .foregroundColor(.secondary)

                    VStack(spacing: 2) {
                        Text("No shift scheduled")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)

                        Text("Add today's shift or enjoy your day off")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Button(action: {
                        Task {
                            await store.dispatch(action: .schedule(.addShiftButtonTapped))
                        }
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 14))

                            Text("Add Shift")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .foregroundColor(.white)
                        .background(
                            LinearGradient(
                                gradient: Gradient(colors: [.purple, .indigo]),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .cornerRadius(6)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.systemBackground))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color(.systemGray4), lineWidth: 2)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)
                )
                .padding(.horizontal, cardHorizontalPadding)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activeFiltersIndicator: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .font(.caption)
            Text("Filters applied")
                .font(.caption)
                .fontWeight(.semibold)
            Spacer()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color.blue.opacity(0.1))
        .foregroundColor(.blue)
        .cornerRadius(6)
        .padding(.horizontal)
    }

    private var addShiftButton: some View {
        Button(action: {
            Task {
                await store.dispatch(action: .schedule(.addShiftSheetToggled(true)))
            }
        }) {
            Image(systemName: "plus.circle")
                .foregroundColor(.primary)
        }
    }

    private var todayButton: some View {
        Button(action: {
            Task {
                await store.dispatch(action: .schedule(.jumpToToday))
            }
        }) {
            VStack(spacing: 4) {
                Image(systemName: "calendar.badge.clock")
                    .font(.title2)
                    .foregroundColor(.primary)
                Text("Today")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .keyboardShortcut("t", modifiers: .command)
        .accessibilityLabel("Jump to Today")
        .transaction { transaction in
            transaction.animation = .easeInOut(duration: 0.3)
        }
    }

    private var filterButton: some View {
        Button(action: {
            Task {
                await store.dispatch(action: .schedule(.filterSheetToggled(true)))
            }
        }) {
            VStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title2)
                    .foregroundColor(store.state.schedule.hasActiveFilters ? .blue : .primary)
                Text("Filter")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(store.state.schedule.hasActiveFilters ? .blue : .primary)
            }
            .frame(maxWidth: .infinity)
        }
        .keyboardShortcut("f", modifiers: [.command, .option])
    }

    private func shiftCard(for shift: ScheduledShift) -> some View {
        UnifiedShiftCard(
            shift: shift,
            onTap: {
                Task {
                    await store.dispatch(action: .schedule(.shiftTapped(shift)))
                }
            },
            isSelected: store.state.schedule.selectedShiftIds.contains(shift.id),
            onSelectionToggle: { shiftId in
                Task {
                    if store.state.schedule.isInSelectionMode {
                        // Already in selection mode - toggle selection
                        await store.dispatch(action: .schedule(.toggleShiftSelection(shiftId)))
                    } else {
                        // Not in selection mode - enter it
                        await store.dispatch(action: .schedule(.enterSelectionMode(mode: .delete, firstId: shiftId)))
                    }
                }
            },
            isInSelectionMode: store.state.schedule.isInSelectionMode
        )
        .padding(.horizontal, cardHorizontalPadding)  // Matches peekWidth from ScrollableMonthView in single column
    }

    private func clearAllFilters() {
        // logger.debug("Clearing all filters")
        Task {
            await store.dispatch(action: .schedule(.clearFilters))
        }
    }
}

// MARK: - Dematerialize Transition

/// Dissolves a view in place: it blurs and fades where it stands, with no movement.
/// With `blurs` off (Reduce Motion) it only fades.
struct DematerializeTransition: Transition {
    var blurs: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: blurs && !phase.isIdentity ? 8 : 0)
    }
}

// MARK: - Preview
#Preview("Schedule View with Animations") {
    let sampleLocation = Location(id: UUID(), name: "Main Office", address: "123 Main St")

    // Create multiple shift types for visual variety
    let morningShift = ShiftType(
        id: UUID(),
        symbol: "🌅",
        duration: .scheduled(
            from: HourMinuteTime(hour: 6, minute: 0),
            to: HourMinuteTime(hour: 14, minute: 0)
        ),
        title: "Morning Shift",
        description: "Early morning shift with team briefing",
        location: sampleLocation
    )

    let eveningShift = ShiftType(
        id: UUID(),
        symbol: "🌆",
        duration: .scheduled(
            from: HourMinuteTime(hour: 14, minute: 0),
            to: HourMinuteTime(hour: 22, minute: 0)
        ),
        title: "Evening Shift",
        description: "Evening shift with handover",
        location: sampleLocation
    )

    // Today's shift
    let todayShift = ScheduledShift(
        id: UUID(),
        eventIdentifier: UUID().uuidString,
        shiftType: morningShift,
        date: Date()
    )

    // Tomorrow's shift
    let tomorrowDate = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    let tomorrowShift = ScheduledShift(
        id: UUID(),
        eventIdentifier: UUID().uuidString,
        shiftType: eveningShift,
        date: tomorrowDate
    )

    // Create preview store with sample data
    let previewStore: Store = {
        var state = AppState()
        state.today.scheduledShifts = [todayShift, tomorrowShift]
        state.today.isLoading = false
        state.isCalendarAuthorized = true
        state.isCalendarAuthorizationVerified = true
        state.locations.locations = [sampleLocation]
        state.shiftTypes.shiftTypes = [morningShift, eveningShift]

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

    ScheduleView()
        .environment(\.reduxStore, previewStore)
}
