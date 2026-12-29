import SwiftUI

struct ChecklistListView: View {
    @State private var checklists: [Checklist] = []
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var hasLoaded = false
    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        List {
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if checklists.isEmpty {
                EmptyStateView(icon: "checklist", message: "暂无检查清单", action: { showCreate = true }, actionLabel: "创建清单")
            } else {
                ForEach(checklists) { cl in
                    NavigationLink {
                        ChecklistDetailView(checklist: cl, onUpdate: { Task { await load() } })
                    } label: {
                        HStack {
                            Image(systemName: "checklist")
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cl.name)
                                    .font(.system(size: 15, weight: .medium))
                                if let items = cl.items {
                                    let done = items.filter(\.checked).count
                                    Text("\(done)/\(items.count) 已完成")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task {
                                do {
                                    try await APIClient.shared.deleteChecklist(id: cl.id)
                                    await load()
                                } catch { OperationFeedback.failed(error) }
                            }
                        } label: { Label("删除", systemImage: "trash") }
                    }
                }
            }
        }
        .navigationTitle("检查清单")
        .toolbar {
            Button { showCreate = true } label: { Image(systemName: "plus") }
        }
        .task {
            await OperationFeedback.initialRead(while: { isLoading }) { await load() }
        }
        .refreshable { await load() }
        .alert("创建清单", isPresented: $showCreate) {
            TextField("名称", text: $newName)
            Button("取消", role: .cancel) { newName = "" }
            Button("创建") {
                Task {
                    do {
                        try await APIClient.shared.createChecklist(name: newName)
                        newName = ""
                        await load()
                    } catch {
                        OperationFeedback.failed(error)
                        if SessionService.shared.isAuthenticated { showCreate = true }
                    }
                }
            }.disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("请输入检查清单名称")
        }
    }

    private func load() async {
        isLoading = !hasLoaded
        do {
            checklists = try await latest.value { try await APIClient.shared.getChecklists() }
            hasLoaded = true
            isLoading = false
        } catch {
            isLoading = !hasLoaded
            OperationFeedback.failed(error)
        }
    }
}
