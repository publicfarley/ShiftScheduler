import SwiftUI

/// Draws the graphic under an assistant answer.
struct AssistantCardView: View {
    let card: AssistantCard

    var body: some View {
        Group {
            switch card {
            case .upcoming(let card): UpcomingCardView(card: card)
            case .schedule(let card): ScheduleCardView(card: card)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 18))
    }
}

// MARK: - Next shift / next day off

private struct UpcomingCardView: View {
    let card: UpcomingCard

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(card.day.month.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                Text(card.day.number)
                    .font(.title.weight(.semibold))
                Text(card.day.weekday)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
            .frame(minWidth: 62)
            .background(tint.opacity(0.15), in: .rect(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 3) {
                Text("\(card.heading) · \(card.countdown)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(card.title)
                    .font(.headline)
                if let detail = card.detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.heading), \(card.countdown). \(card.title), \(card.day.accessibilityLabel)")
    }

    private var tint: Color {
        card.day.entries.first.map { ShiftColorPalette.color(forSymbol: $0.symbol) } ?? .green
    }
}

// MARK: - Schedule

private struct ScheduleCardView: View {
    let card: ScheduleCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            switch card.layout {
            case .list(let days):
                if !days.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(days) { DayRow(day: $0) }
                    }
                }
            case .calendar(let weekdaySymbols, let weeks):
                CalendarGrid(weekdaySymbols: weekdaySymbols, weeks: weeks)
                typeRows
            case .months(let months):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(months, id: \.title) { month in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(month.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let days = month.days {
                                Text(days)
                                    .font(.subheadline)
                                    .monospacedDigit()
                            }
                            if let timeOff = month.timeOff {
                                Text("Time off: \(timeOff)")
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                typeRows
            case .totals:
                typeRows
            }
        }
    }

    /// "9 shifts · 10 time off · 12 off"
    private var summary: String {
        var parts = [card.shiftCount == 1 ? "1 shift" : "\(card.shiftCount) shifts"]
        if card.timeOffDayCount > 0 { parts.append("\(card.timeOffDayCount) time off") }
        if card.dayOffCount > 0 { parts.append("\(card.dayOffCount) off") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var typeRows: some View {
        if !card.types.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(card.types.enumerated()), id: \.offset) { _, type in
                    HStack(spacing: 10) {
                        SymbolBadge(symbol: type.symbol, isTimeOff: type.isTimeOff)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(type.title)
                                .font(.subheadline)
                            if let detail = type.detail {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Text("\(type.count)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// One day in a short list: the date, then each shift or "Off".
private struct DayRow: View {
    let day: CardDay

    @ScaledMetric(relativeTo: .subheadline) private var dateWidth = 58.0

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(day.isToday ? "Today" : day.weekday)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(day.isToday ? Color.accentColor : .primary)
                Text("\(day.month) \(day.number)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: dateWidth, alignment: .leading)

            if day.entries.isEmpty {
                Text("Off")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(day.entries.enumerated()), id: \.offset) { _, entry in
                        HStack(alignment: .top, spacing: 10) {
                            SymbolBadge(symbol: entry.symbol, isTimeOff: entry.isTimeOff)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.title)
                                    .font(.subheadline)
                                    .strikethrough(entry.isSickDay)
                                if let detail = entry.isSickDay ? "Sick day" : ScheduleCard.detail(of: entry) {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.accessibilityLabel)
    }
}

private struct CalendarGrid: View {
    let weekdaySymbols: [String]
    let weeks: [[CardDay?]]

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            GridRow {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                GridRow {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        if let day {
                            CalendarCell(day: day, showsMonth: day.id == firstDay || day.number == "1")
                        } else {
                            Color.clear
                                .gridCellUnsizedAxes(.vertical)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        // Seven columns can't fit the largest text sizes; the rows below the
        // grid, and VoiceOver, give the same information.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Where the month is named, so a range across two months reads clearly.
    private var firstDay: Date? {
        weeks.first?.compactMap { $0 }.first?.id
    }
}

private struct CalendarCell: View {
    let day: CardDay
    let showsMonth: Bool

    var body: some View {
        VStack(spacing: 1) {
            Text(showsMonth ? "\(day.month) \(day.number)" : day.number)
                .font(.caption2.weight(day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? Color.accentColor : .secondary)
            Text(day.entries.isEmpty ? " " : day.entries.map(\.symbol).joined(separator: "+"))
                .font(.subheadline.weight(.bold))
                .strikethrough(!day.entries.isEmpty && day.entries.allSatisfy(\.isSickDay))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.vertical, 5)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .background(fill, in: .rect(cornerRadius: 8))
        .overlay {
            if day.kind == .timeOff {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.accessibilityLabel)
    }

    private var fill: Color {
        guard day.kind == .working, let worked = day.entries.first(where: { !$0.isTimeOff }) else { return .clear }
        return ShiftColorPalette.color(forSymbol: worked.symbol).opacity(0.28)
    }
}

/// A shift type's symbol: filled for work, dashed outline for time off.
private struct SymbolBadge: View {
    let symbol: String
    let isTimeOff: Bool

    @ScaledMetric(relativeTo: .caption) private var width = 32.0

    var body: some View {
        Text(symbol)
            .font(.caption.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.vertical, 4)
            .frame(width: width)
            .background(isTimeOff ? .clear : ShiftColorPalette.color(forSymbol: symbol).opacity(0.28), in: .rect(cornerRadius: 6))
            .overlay {
                if isTimeOff {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
            }
    }
}

#Preview("Saturdays by month") {
    let calendar = Calendar(identifier: .gregorian)
    let first = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? .distantPast
    let last = calendar.date(from: DateComponents(year: 2027, month: 6, day: 30)) ?? .distantPast
    let range = DayRange(first: first, last: last)
    let location = Location(name: "Work", address: "1 Main St")
    let day = ShiftType(
        symbol: "D",
        duration: .scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 15, minute: 0)),
        title: "Day Shift", description: "", location: location
    )
    let vacation = ShiftType(symbol: "V", duration: .allDay, title: "Vacation", description: "", location: location)
    let shifts = range.days(calendar: calendar)
        .filter { Weekday.of($0, calendar: calendar) == .saturday }
        .enumerated()
        .map { ScheduledShift(eventIdentifier: "\($0)", shiftType: (4...9).contains($0) ? vacation : day, date: $1) }
    let digest = ScheduleDigest.make(shifts: shifts, range: range, weekdays: [.saturday], calendar: calendar)
    AssistantCardView(card: .schedule(ScheduleCard(digest, today: first, calendar: calendar, locale: .current)))
        .padding()
}
