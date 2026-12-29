import SwiftUI

struct CycleListView: View {
    @State private var cycles: [Cycle] = []
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var showForm = false

    var body: some View {
        List {
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if cycles.isEmpty {
                EmptyStateView(icon: "arrow.triangle.2.circlepath", message: "暂无周期任务", action: { showForm = true }, actionLabel: "创建周期")
            } else {
                ForEach(cycles) { cycle in
                    NavigationLink {
                        CycleFormView(cycle: cycle, onSaved: { Task { await load() } })
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cycle.name ?? cycle.title ?? "未命名")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.primary)
                            if let formatted = cycle.rule?.description {
                                Text(formatted)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if let nextTime = cycle.nextTime {
                                Text("下次: \(String(nextTime.prefix(10)))")
                                    .font(.caption2)
                                    .foregroundColor(.blue)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task {
                                do { try await APIClient.shared.deleteCycle(id: cycle.id) }
                                catch { OperationFeedback.failed(error) }
                                await load()
                            }
                        } label: { Label("删除", systemImage: "trash") }
                        Button {
                            Task {
                                await executeToday(cycle)
                                await load()
                            }
                        } label: { Label("今日执行", systemImage: "checkmark") }
                        .tint(.green)
                        Button {
                            Task {
                                do { try await APIClient.shared.delayCycleNextDate(id: cycle.id) }
                                catch { OperationFeedback.failed(error) }
                                await load()
                            }
                        } label: { Label("推迟", systemImage: "forward") }
                        .tint(.blue)
                    }
                }
            }
        }
        .navigationTitle("周期任务")
        .toolbar { Button { showForm = true } label: { Image(systemName: "plus") } }
        .task {
            await OperationFeedback.initialRead(while: { isLoading }) { await load() }
        }
        .refreshable { await load() }
        .sheet(isPresented: $showForm) {
            NavigationStack { CycleFormView(onSaved: { Task { await load() } }) }
        }
    }

    private func load() async {
        do {
            cycles = try await latest.value { try await APIClient.shared.getCycles() }
            isLoading = false
        } catch { OperationFeedback.failed(error) }
    }

    private func executeToday(_ cycle: Cycle) async {
        guard let base = cycle.nextTime.flatMap(AgendaDate.day),
              let next = cycle.rule?.next(after: base) else { return }
        do {
            try await APIClient.shared.updateCycleNextTime(
                id: cycle.id, nexttime: SchoolCalendar.iso(next) + "T00:00:00")
        } catch { OperationFeedback.failed(error) }
    }
}
