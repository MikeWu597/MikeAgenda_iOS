import SwiftUI
import Combine

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var selectedDate = Date()
    @Published private(set) var items: [Item] = []
    @Published private(set) var renewals: [Renewal] = []
    @Published private(set) var projects: [Project] = []
    @Published private(set) var categories: [Category] = []
    @Published private(set) var isLoading = true
    @Published private(set) var hasItems = false

    @Published private var dailyCycles: [Cycle] = []
    @Published private var dailyParticipation: [Int: Bool] = [:]
    private var cyclesDay = ""
    private var participationDay = ""
    private var observedToday = Date()
    private var generation = 0
    private var refreshing = false
    private var retry: Task<Void, Never>?
    private var retryDelay = 4
    private var refreshTimer: Timer?
    private let settings = SettingsService.shared

    var day: String { SchoolCalendar.iso(selectedDate) }
    var cycles: [Cycle] { cyclesDay == day ? dailyCycles : [] }
    var projectParticipation: [Int: Bool] { participationDay == day ? dailyParticipation : [:] }
    var sortedItems: [Item] { Item.forDashboard(items, on: selectedDate) }
    var filteredRenewals: [Renewal] { renewals.filter { $0.isDue(on: selectedDate) } }

    func advanceDayIfNeeded(now: Date = Date()) {
        let cal = SchoolCalendar.calendar
        if cal.isDate(selectedDate, inSameDayAs: observedToday) && !cal.isDate(now, inSameDayAs: observedToday) {
            selectedDate = now
        }
        observedToday = now
    }

    func loadAll() async {
        retry?.cancel()
        retry = nil
        generation += 1
        let request = generation
        let date = selectedDate
        let key = SchoolCalendar.iso(date)
        refreshing = true
        defer { if generation == request { refreshing = false } }

        async let cats = try? APIClient.shared.getCategories()
        async let its = try? APIClient.shared.getItems()
        async let cycs = try? APIClient.shared.getTodayCycles(date: key.replacingOccurrences(of: "-", with: ""))
        async let rens = try? APIClient.shared.getAllRenewals()
        async let projs = try? APIClient.shared.getProjects(on: date)
        async let schedule: Void = CourseListViewModel.shared.load()
        let (categoryRows, itemRows, cycleRows, renewalRows, projectRows) =
            await (cats, its, cycs, rens, projs)
        await schedule
        guard request == generation, key == day, !Task.isCancelled else { return }

        // Empty responses are authoritative. Failed reads keep the last snapshot for this day.
        if let categoryRows { categories = categoryRows }
        if let itemRows { items = itemRows; hasItems = true }
        if let cycleRows { cyclesDay = key; dailyCycles = cycleRows }
        if let renewalRows { renewals = renewalRows }
        if let projectRows { projects = projectRows }
        isLoading = !hasItems && projectRows == nil && renewalRows == nil && cycleRows == nil
        var failed = categoryRows == nil || itemRows == nil || cycleRows == nil ||
            renewalRows == nil || projectRows == nil || CourseListViewModel.shared.loadError != nil
        if let projectRows {
            var flags = [Int: Bool]()
            for project in projectRows {
                if let count = project.participationCount {
                    flags[project.id] = count > 0
                } else {
                    // Older servers do not include per-day counts.
                    guard request == generation, !Task.isCancelled else { return }
                    if let records = try? await APIClient.shared.getProjectRecords(projectID: project.id) {
                        flags[project.id] = records.contains { $0.localDay == key }
                    } else {
                        flags[project.id] = projectParticipation[project.id]
                        failed = true
                    }
                }
            }
            guard request == generation, key == day, !Task.isCancelled else { return }
            participationDay = key
            dailyParticipation = flags
        }
        if failed {
            let delay = retryDelay
            retryDelay = min(60, retryDelay * 2)
            retry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard let self, request == generation, key == day, !refreshing else { return }
                retry = nil
                await loadAll()
            }
        } else {
            retryDelay = 4
        }
    }

    func startAutoRefresh() {
        refreshTimer?.invalidate()
        guard let interval = settings.refreshInterval, interval > 0 else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.refreshing else { return }
                self.advanceDayIfNeeded()
                await self.loadAll()
            }
        }
    }

    func stopAutoRefresh() {
        generation += 1
        refreshing = false
        retry?.cancel()
        retry = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
}
