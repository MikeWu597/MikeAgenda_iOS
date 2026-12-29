import SwiftUI

struct ProjectDetailView: View {
    let project: Project

    @State private var counts: [String: Int] = [:]
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var refreshID = UUID()
    @State private var isParticipating = false
    @State private var isSaving = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            Section {
                HStack {
                    ColorIndicator(color: Color(hex: project.color))
                    Text(project.name)
                        .font(.title3.bold())
                }

                Button {
                    participate()
                } label: {
                    Label(isParticipating ? "今日已打卡" : "今日打卡", systemImage: isParticipating ? "checkmark.circle.fill" : "hand.tap")
                }
                .disabled(isLoading || isSaving)
            }

            Section("活动日历") {
                CalendarHeatmap(counts: counts, color: Color(hex: project.color))
                    .frame(minHeight: 300)
            }
        }
        .navigationTitle("项目详情")
        .task(id: refreshID) {
            await OperationFeedback.initialRead(while: { isLoading }) { await load() }
        }
        .refreshable {
            await load()
            if isLoading && !Task.isCancelled { refreshID = UUID() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshID = UUID()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !isSaving { refreshID = UUID() }
        }
    }

    private func load() async {
        isLoading = true
        do {
            let records = try await latest.value { try await APIClient.shared.getProjectRecords(projectID: project.id) }
            counts = ProjectRecord.counts(records)
            isParticipating = counts[SchoolCalendar.iso(Date())] != nil
            isLoading = false
        } catch { OperationFeedback.failed(error) }
    }

    private func participate() {
        guard !isLoading, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await APIClient.shared.participateInProject(projectID: project.id)
                isLoading = true
                refreshID = UUID()
            } catch { OperationFeedback.failed(error) }
        }
    }
}

struct CalendarHeatmap: View {
    let counts: [String: Int]
    let color: Color

    private let calendar = SchoolCalendar.calendar

    var body: some View {
        let dates = recentMonths()
        VStack(spacing: 12) {
            ForEach(dates, id: \.self) { monthStart in
                MonthGrid(month: monthStart, counts: counts, accent: color)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func recentMonths() -> [Date] {
        let now = Date()
        return (0..<3).compactMap { calendar.date(byAdding: .month, value: -$0, to: now) }
            .map { calendar.date(from: calendar.dateComponents([.year, .month], from: $0))! }
    }
}

struct MonthGrid: View {
    let month: Date
    let counts: [String: Int]
    let accent: Color

    private let calendar = SchoolCalendar.calendar

    var body: some View {
        let days = daysInMonth()
        let peak = max(1, counts.values.max() ?? 1)

        VStack(spacing: 2) {
            Text(monthLabel)
                .font(.caption2.bold())
                .padding(4)
                .frame(maxWidth: .infinity)
                .background(accent.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 4))

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(16), spacing: 1), count: 7), spacing: 1) {
                let labels = ["日", "一", "二", "三", "四", "五", "六"]
                ForEach(labels, id: \.self) { label in
                    Text(label)
                        .font(.system(size: 7))
                        .foregroundColor(.secondary)
                }

                let firstWeekday = calendar.component(.weekday, from: days.first ?? month) - 1
                ForEach(0..<firstWeekday, id: \.self) { _ in
                    Color.clear.frame(width: 16, height: 16)
                }

                ForEach(days, id: \.self) { day in
                    let count = counts[SchoolCalendar.iso(day)] ?? 0
                    let intensity = 0.35 + 0.65 * Double(count) / Double(peak)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(count > 0 ? accent.opacity(intensity) : Color.secondary.opacity(0.15))
                        .frame(width: 16, height: 16)
                }
            }
        }
    }

    private var monthLabel: String {
        let f = DateFormatter()
        f.dateFormat = "M月"
        return f.string(from: month)
    }

    private func daysInMonth() -> [Date] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(bySetting: .day, value: $0, of: month) }
    }
}
