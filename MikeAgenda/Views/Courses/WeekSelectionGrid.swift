import SwiftUI

/// The semester editor selects breaks. The course editor keeps those weeks visible but unavailable.
struct WeekSelectionGrid: View {
    let semester: Semester
    let day: Int
    let selection: Set<Int>
    var selectingBreaks = false
    let toggle: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 7)], spacing: 8) {
            ForEach(1...semester.weekCount, id: \.self) { week in
                let number = semester.weekNumber(for: week)
                let paused = !selectingBreaks && semester.readingWeeks.contains(week)
                let value = selectingBreaks ? week : number
                let selected = !paused && value.map(selection.contains) == true
                let date = SchoolCalendar.shortDate(semester.date(week: week, day: day))
                Button {
                    if let value { toggle(value) }
                } label: {
                    VStack(spacing: 3) {
                        Text(number.map(String.init) ?? "停课").font(.headline.monospacedDigit())
                        Text(paused && number != nil ? "停课" : date).font(.caption2.monospacedDigit())
                    }
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .background(selected ? Color.accentColor : Color.secondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(paused)
                .accessibilityLabel("\(semester.weekLabel(for: week))，\(date)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
