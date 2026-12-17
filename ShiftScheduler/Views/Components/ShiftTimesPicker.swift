import SwiftUI

// MARK: - Shift Times Picker

/// Start and end time pickers for a Project shift: a shift type whose times
/// are chosen for each scheduled shift.
///
/// Both times start blank, with nothing picked for the user. An end earlier
/// than the start means the shift runs past midnight into the next day.
struct ShiftTimesPicker: View {
    @Binding var start: HourMinuteTime?
    @Binding var end: HourMinuteTime?
    var accent: Color = .blue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ShiftTimeRow(label: "Start", time: $start, accent: accent)
            Divider()
            ShiftTimeRow(label: "End", time: $end, accent: accent)

            if let summary = ShiftTimesSummary(start: start, end: end) {
                Label(summary.text, systemImage: summary.isValid ? "clock" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(summary.isValid ? Color.secondary : Color.red)
                    .accessibilityLabel(summary.text)
            }
        }
    }
}

/// What the picker says under the two times: the length, and whether the
/// shift ends the next day. Pure, so it can be tested.
struct ShiftTimesSummary: Equatable {
    let text: String
    let isValid: Bool

    /// Nil until both times are picked.
    init?(start: HourMinuteTime?, end: HourMinuteTime?) {
        guard let start, let end else { return nil }
        guard start != end else {
            self.text = "Start and end can't be the same time"
            self.isValid = false
            return
        }
        let duration = ShiftDuration.scheduled(from: start, to: end)
        let minutes = Int(((duration.durationInHours ?? 0) * 60).rounded())
        let length = minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
        self.text = duration.spansNextDay ? "\(length), ends the next day" : length
        self.isValid = true
    }

    /// True when both times are picked and differ.
    static func isComplete(start: HourMinuteTime?, end: HourMinuteTime?) -> Bool {
        ShiftTimesSummary(start: start, end: end)?.isValid == true
    }
}

// MARK: - Shift Time Row

/// One labelled time. Blank until the user picks a time in the wheel sheet;
/// once picked, it can be adjusted in place.
struct ShiftTimeRow: View {
    let label: String
    @Binding var time: HourMinuteTime?
    var accent: Color = .blue

    @State private var isPicking = false
    @State private var wheelDate = Date()

    var body: some View {
        HStack {
            Text(label)
                .font(.body)
                .fontWeight(.medium)
                .foregroundStyle(.primary)

            Spacer()

            if let time {
                DatePicker(
                    label,
                    selection: Binding(
                        get: { time.toDate() },
                        set: { self.time = HourMinuteTime(from: $0) }
                    ),
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
            } else {
                Button {
                    wheelDate = Self.startOfCurrentHour()
                    isPicking = true
                } label: {
                    Text("Set time")
                        .fontWeight(.semibold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(accent.opacity(0.12)))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Set \(label.lowercased()) time")
            }
        }
        .frame(minHeight: 36)
        .sheet(isPresented: $isPicking) {
            NavigationStack {
                DatePicker(label, selection: $wheelDate, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .padding()
                    .navigationTitle("\(label) Time")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { isPicking = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Set") {
                                time = HourMinuteTime(from: wheelDate)
                                isPicking = false
                            }
                            .fontWeight(.semibold)
                        }
                    }
            }
            .presentationDetents([.height(320)])
        }
    }

    /// Where the wheel starts turning from. Nothing is picked until the user taps Set.
    private static func startOfCurrentHour() -> Date {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: Date())
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
    }
}

// MARK: - Edit Shift Times Sheet

/// Changes the start and end time of a scheduled Project shift.
/// Saving records the change in the change log and the undo history.
struct EditShiftTimesSheet: View {
    @Environment(\.reduxStore) var store
    @Environment(\.dismiss) var dismiss

    let shift: ScheduledShift

    @State private var start: HourMinuteTime?
    @State private var end: HourMinuteTime?

    init(shift: ScheduledShift) {
        self.shift = shift
        let times = shift.hasCustomTimes ? shift.shiftType?.duration.times : nil
        self._start = State(initialValue: times?.from)
        self._end = State(initialValue: times?.to)
    }

    private var accent: Color {
        ShiftColorPalette.colorForShift(shift.shiftType)
    }

    private var hasChanges: Bool {
        guard let start, let end else { return false }
        guard shift.hasCustomTimes, let saved = shift.shiftType?.duration.times else { return true }
        return saved.from != start || saved.to != end
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ShiftTimesPicker(start: $start, end: $end, accent: accent)
                } header: {
                    Text(shift.date.formatted(date: .complete, time: .omitted))
                } footer: {
                    Text("Change the times if the work runs shorter or longer than planned. The change is saved to the change log and can be undone.")
                }
            }
            .navigationTitle("\(shift.shiftType?.title ?? "Shift") Times")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let start, let end else { return }
                        Task {
                            await store.dispatch(action: .schedule(.updateShiftTimes(shift, start: start, end: end)))
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!ShiftTimesSummary.isComplete(start: start, end: end) || !hasChanges)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
