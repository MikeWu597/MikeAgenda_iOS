import SwiftUI

/// The semester editor selects breaks. The course editor keeps those weeks visible but unavailable.
struct WeekSelectionGrid: View {
    let semester: Semester
    let day: Int
    let selection: Set<Int>
    var disabledWeeks: Set<Int> = []
    let toggle: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 7)], spacing: 8) {
            ForEach(1...semester.weekCount, id: \.self) { week in
                let paused = disabledWeeks.contains(week)
                let selected = !paused && selection.contains(week)
                let date = SchoolCalendar.shortDate(semester.date(week: week, day: day))
                Button {
                    toggle(week)
                } label: {
                    VStack(spacing: 3) {
                        Text("\(week)").font(.headline.monospacedDigit())
                        Text(paused ? "停课" : date).font(.caption2.monospacedDigit())
                    }
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .background(selected ? Color.accentColor : Color.secondary.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(paused)
                .accessibilityLabel("第 \(week) 周，\(date)" + (paused ? "，Reading Week 停课" : ""))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
