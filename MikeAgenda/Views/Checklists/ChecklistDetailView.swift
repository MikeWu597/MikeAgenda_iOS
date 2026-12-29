import SwiftUI

struct ChecklistDetailView: View {
    let checklist: Checklist
    let onUpdate: () -> Void

    @State private var items: [ChecklistItem] = []
    @State private var editItems: [ChecklistItem] = []
    @State private var isSaving = false
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var isEditing = false
    @State private var showAdd = false
    @State private var newItemContent = ""
    @State private var showCompletedAlert = false

    var allChecked: Bool {
        !items.isEmpty && items.allSatisfy(\.checked)
    }

    var body: some View {
        List {
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if items.isEmpty && !isEditing {
                EmptyStateView(icon: "checklist", message: "暂无项目", action: { startEditing() }, actionLabel: "编辑清单")
            } else if isEditing {
                ForEach(editItems.indices, id: \.self) { i in
                    HStack {
                        Image(systemName: "line.3.horizontal")
                            .foregroundColor(.secondary)
                        TextField("项目内容", text: $editItems[i].name)
                    }
                }
                .onDelete { idx in editItems.remove(atOffsets: idx) }
                .onMove { from, to in editItems.move(fromOffsets: from, toOffset: to) }

                Button { showAdd = true } label: {
                    Label("添加项目", systemImage: "plus")
                }
            } else {
                ForEach(items.indices, id: \.self) { i in
                    let item = items[i]
                    HStack {
                        Button { toggleItem(at: i) } label: {
                            Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.checked ? .green : .secondary)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                        Text(item.name)
                            .strikethrough(item.checked)
                            .foregroundColor(item.checked ? .secondary : .primary)
                    }
                }
            }
        }
        .disabled(isSaving)
        .navigationTitle(checklist.name)
        .toolbar {
            if isEditing {
                Button("保存") { saveEdits() }.disabled(isSaving || editItems.contains { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            } else {
                Button("编辑") { startEditing() }.disabled(isLoading || isSaving)
            }
        }
        .task {
            await OperationFeedback.initialRead(while: { isLoading }) { await refresh() }
        }
        .refreshable { await refresh() }
        .alert("添加项目", isPresented: $showAdd) {
            TextField("内容", text: $newItemContent)
            Button("取消", role: .cancel) { newItemContent = "" }
            Button("添加") { editItems.append(ChecklistItem(name: newItemContent)); newItemContent = "" }
        }
        .alert("已完成", isPresented: $showCompletedAlert) {
            Button("清空勾选") { clearAllChecks() }
            Button("确定", role: .cancel) {}
        } message: {
            Text("所有项目已完成！")
        }
        .onChange(of: allChecked) { _, new in
            if new { showCompletedAlert = true }
        }
    }

    private func refresh() async {
        guard !isEditing, !isSaving else { return }
        do {
            let details = try await latest.value { try await APIClient.shared.getChecklist(id: checklist.id) }
            guard !isEditing, !isSaving, let loaded = details.items else { return }
            items = loaded
            isLoading = false
        } catch { OperationFeedback.failed(error) }
    }

    private func toggleItem(at index: Int) {
        guard !isSaving, items.indices.contains(index), let id = items[index].id else { return }
        latest.invalidate()
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await APIClient.shared.updateChecklistItemStatus(id: id, checked: !items[index].checked)
                items[index].checked.toggle()
                onUpdate()
            } catch { OperationFeedback.failed(error) }
        }
    }

    private func clearAllChecks() {
        var cleared = items
        for i in cleared.indices { cleared[i].checked = false }
        save(cleared)
    }

    private func startEditing() {
        guard !isLoading, !isSaving else { return }
        latest.invalidate()
        editItems = items
        isEditing = true
    }

    private func saveEdits() { save(editItems) }

    private func save(_ changes: [ChecklistItem]) {
        guard !isLoading, !isSaving else { return }
        guard changes != items else { isEditing = false; return }
        latest.invalidate()
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let saved = try await APIClient.shared.saveChecklistItems(
                    id: checklist.id, original: items, items: changes)
                guard let result = saved.items else { throw APIError.invalidResponse }
                items = result
                isEditing = false
                onUpdate()
            } catch { OperationFeedback.failed(error) }
        }
    }
}
