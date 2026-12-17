import SwiftUI

struct AddEditShiftTypeView: View {
    @Environment(\.reduxStore) var store
    @Binding var isPresented: Bool

    let shiftType: ShiftType?

    @State private var title: String = ""
    @State private var symbol: String = ""
    @State private var shiftDescription: String = ""
    @State private var isAllDay: Bool = false
    /// A Project-style type: start and end times are picked for each scheduled shift
    @State private var hasVariableTimes: Bool = false
    @State private var startTime: Date = {
        var components = DateComponents()
        components.hour = 8
        components.minute = 0
        return Calendar.current.date(from: components) ?? Date()
    }()
    @State private var endTime: Date = {
        var components = DateComponents()
        components.hour = 16
        components.minute = 0
        return Calendar.current.date(from: components) ?? Date()
    }()
    @State private var selectedLocation: Location?

    var availableLocations: [Location] {
        store.state.locations.locations
    }

    var isValid: Bool {
        let hasTrimmedTitle = !title.trimmingCharacters(in: .whitespaces).isEmpty
        let hasTrimmedSymbol = !symbol.trimmingCharacters(in: .whitespaces).isEmpty
        let hasLocation = selectedLocation != nil
        // Note: Overnight shifts (endTime < startTime) are now supported
        // No time validation needed - all time combinations are valid

        return hasTrimmedTitle && hasTrimmedSymbol && hasLocation
    }

    var formTitle: String {
        shiftType != nil ? "Edit Shift Type" : "Add Shift Type"
    }

    var body: some View {
        NavigationStack {
            Form {
                // Warning banner if no locations available
                if availableLocations.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text("No locations available. Please create a location first.")
                                    .font(.callout)
                                    .foregroundColor(.orange)
                            }
                        }
                        .padding()
                        .background(Color(.systemYellow).opacity(0.2))
                    }
                }

                Section("Shift Type Details") {
                    TextField("Symbol (e.g., m, n, d)", text: $symbol)
                        .textInputAutocapitalization(.never)
                        .onChange(of: symbol) { oldValue, newValue in
                            if newValue.count > 20 {
                                symbol = String(newValue.prefix(20))
                            }
                        }

                    TextField("Title", text: $title)
                        .textInputAutocapitalization(.words)
                        .onChange(of: title) { oldValue, newValue in
                            if newValue.count > 100 {
                                title = String(newValue.prefix(100))
                            }
                        }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Description (optional)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextEditor(text: $shiftDescription)
                            .frame(minHeight: 100)
                            .scrollContentBackground(.hidden)
                            .onChange(of: shiftDescription) { oldValue, newValue in
                                if newValue.count > 500 {
                                    shiftDescription = String(newValue.prefix(500))
                                }
                            }
                    }
                }

                Section {
                    Toggle("Times Set Per Shift", isOn: $hasVariableTimes.animation())

                    if !hasVariableTimes {
                        Toggle("All Day", isOn: $isAllDay)
                    }

                    if !hasVariableTimes && !isAllDay {
                        DatePicker(
                            "Start Time",
                            selection: $startTime,
                            displayedComponents: .hourAndMinute
                        )

                        DatePicker(
                            "End Time",
                            selection: $endTime,
                            displayedComponents: .hourAndMinute
                        )

                        // Show info badge for overnight shifts
                        if endTime < startTime {
                            HStack {
                                Image(systemName: "moon.stars.fill")
                                    .foregroundColor(.blue)
                                Text("Overnight shift (ends next day)")
                                    .font(.caption)
                                    .foregroundColor(.blue)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text("Duration")
                } footer: {
                    if hasVariableTimes {
                        Text("Like a Project shift: you pick the start and end time each time you schedule it, and can change them later. Use the shift's notes to tell projects apart.")
                    }
                }

                Section("Location") {
                    if availableLocations.isEmpty {
                        Text("No locations available")
                            .foregroundColor(.secondary)
                    } else {
                        Picker("Select Location", selection: $selectedLocation) {
                            Text("Select Location")
                                .tag(nil as Location?)

                            ForEach(availableLocations) { location in
                                Text(location.name)
                                    .tag(location as Location?)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }

                if let error = store.state.shiftTypes.errorMessage {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundColor(.red)
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.red)
                            }
                        }
                        .padding()
                        .background(Color(.systemRed).opacity(0.1))
                    }
                }
            }
            .navigationTitle(formTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        Task {
                            await store.dispatch(action: .shiftTypes(.addEditSheetDismissed))
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        saveShiftType()
                    }
                    .disabled(!isValid || store.state.shiftTypes.isLoading)
                }
            }
            .onAppear {
                if let shiftType = shiftType {
                    title = shiftType.title
                    symbol = shiftType.symbol
                    shiftDescription = shiftType.shiftDescription
                    selectedLocation = shiftType.location

                    switch shiftType.duration {
                    case .allDay:
                        isAllDay = true
                    case .variable:
                        hasVariableTimes = true
                    case .scheduled(let from, let to):
                        isAllDay = false
                        startTime = from.toDate()
                        endTime = to.toDate()
                    }
                } else {
                    // Auto-select first location for new shifts
                    selectedLocation = availableLocations.first
                }
            }
            .dismissKeyboardOnTap()
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func saveShiftType() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespaces)

        guard !trimmedTitle.isEmpty, !trimmedSymbol.isEmpty else {
            return
        }

        guard let location = selectedLocation else {
            return
        }

        let duration: ShiftDuration
        if hasVariableTimes {
            duration = .variable
        } else if isAllDay {
            duration = .allDay
        } else {
            let startTime = HourMinuteTime(from: self.startTime)
            let endTime = HourMinuteTime(from: self.endTime)
            duration = .scheduled(from: startTime, to: endTime)
        }

        let newShiftType = ShiftType(
            id: shiftType?.id ?? UUID(),
            symbol: trimmedSymbol,
            duration: duration,
            title: trimmedTitle,
            description: shiftDescription,
            location: location
        )

        Task {
            await store.dispatch(action: .shiftTypes(.saveShiftType(newShiftType)))
        }
    }
}

#Preview {
    AddEditShiftTypeView(isPresented: .constant(true), shiftType: nil)
}
