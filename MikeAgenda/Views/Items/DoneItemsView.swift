import SwiftUI

struct DoneItemsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Item] = []
    @State private var categories: [Category] = []
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var searchText = ""
    @State private var editItem: Item?

    var filteredItems: [Item] {
        let sorted = items.sorted { a, b in
            let aTime = a.updatedAt ?? a.createdAt ?? ""
            let bTime = b.updatedAt ?? b.createdAt ?? ""
            return aTime > bTime
        }
        guard !searchText.isEmpty else { return sorted }
        return sorted.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            ($0.description ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("搜索已完成事项", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)

            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if filteredItems.isEmpty {
                EmptyStateView(icon: "checkmark.circle", message: searchText.isEmpty ? "暂无已完成事项" : "无匹配结果")
            } else {
                ForEach(filteredItems) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            let cats = categories.filter { c in item.categoryIDs.contains(String(c.id)) }
                            ForEach(cats) { cat in
                                Text(cat.name)
                                    .font(.caption2.bold())
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(hex: cat.color))
                                    .clipShape(Capsule())
                            }
                            Text(item.title)
                                .font(.system(size: 15, weight: .medium))
                                .lineLimit(2)
                        }
                        if let desc = item.description, !desc.isEmpty {
                            Text(desc)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                        }
                        HStack(spacing: 12) {
                            if let deadline = item.deadline {
                                Label(String(deadline.prefix(10)), systemImage: "calendar")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            if let planned = item.plannedTime {
                                Label(formatPlannedTime(planned), systemImage: "clock")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            if let updated = item.updatedAt {
                                Label("完成于 \(String(updated.prefix(10)))", systemImage: "checkmark")
                                    .font(.caption2)
                                    .foregroundColor(.blue)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { editItem = item }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task {
                                do {
                                    try await APIClient.shared.deleteItem(id: item.id)
                                    latest.invalidate()
                                    items.removeAll { $0.id == item.id }
                                } catch { OperationFeedback.failed(error) }
                            }
                        } label: { Label("删除", systemImage: "trash") }
                        Button {
                            Task {
                                do {
                                    try await APIClient.shared.markItemAsUndone(id: item.id)
                                    latest.invalidate()
                                    items.removeAll { $0.id == item.id }
                                } catch { OperationFeedback.failed(error) }
                            }
                        } label: { Label("恢复", systemImage: "arrow.uturn.backward") }
                        .tint(.orange)
                    }
                }
            }
        }
        .navigationTitle("已完成事项")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
        }
        .task {
            await OperationFeedback.initialRead(while: { isLoading }) { await load() }
        }
        .refreshable { await load() }
        .sheet(item: $editItem) { item in
            NavigationStack { ItemFormView(item: item, onSaved: { Task { await load() } }) }
        }
    }

    private func load() async {
        do {
            let (rows, tags) = try await latest.value {
                async let rows = APIClient.shared.getDoneItems()
                async let tags = try? APIClient.shared.getCategories()
                return try await (rows, tags)
            }
            items = rows
            if let tags { categories = tags }
            isLoading = false
        } catch { OperationFeedback.failed(error) }
    }

    private func formatPlannedTime(_ raw: String) -> String {
        if raw.count >= 16 {
            return String(raw.prefix(16))
        }
        return String(raw.prefix(10))
    }
}
