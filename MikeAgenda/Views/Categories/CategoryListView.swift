import SwiftUI

struct CategoryListView: View {
    @Environment(\.dismiss) private var close
    var onSelected: ((Int) -> Void)?
    @State private var categories: [Category] = []
    @State private var isLoading = true
    @State private var latest = LatestRead()
    @State private var showForm = false

    var body: some View {
        List {
            if isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if categories.isEmpty {
                EmptyStateView(icon: "tag", message: "暂无分类", action: { showForm = true }, actionLabel: "创建分类")
            } else {
                ForEach(categories) { cat in
                    HStack {
                        ColorIndicator(color: Color(hex: cat.color))
                        Text(cat.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let onSelected else { return }
                        onSelected(cat.id)
                        close()
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task {
                                do {
                                    try await APIClient.shared.deleteCategory(id: cat.id)
                                    await load()
                                } catch { OperationFeedback.failed(error) }
                            }
                        } label: { Label("删除", systemImage: "trash") }
                    }
                }
            }
        }
        .navigationTitle("分类")
        .toolbar {
            Button { showForm = true } label: { Image(systemName: "plus") }
        }
        .task {
            await OperationFeedback.initialRead(while: { isLoading }) { await load() }
        }
        .refreshable { await load() }
        .sheet(isPresented: $showForm) {
            NavigationStack { CategoryFormView(onSaved: { Task { await load() } }) }
        }
    }

    private func load() async {
        do {
            categories = try await latest.value { try await APIClient.shared.getCategories() }
            isLoading = false
        } catch { OperationFeedback.failed(error) }
    }
}

struct CategoryFormView: View {
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = Color.blue
    @State private var isLoading = false

    init(onSaved: @escaping () -> Void) {
        self.onSaved = onSaved
    }

    var body: some View {
        Form {
            Section("名称") {
                TextField("请输入分类名称", text: $name)
            }
            Section("颜色") {
                ColorPicker("选择颜色", selection: $color)
            }
            Section {
                Button {
                    save()
                } label: {
                    HStack {
                        Spacer()
                        if isLoading { ProgressView() }
                        Text("创建分类")
                        Spacer()
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
            }
        }
        .navigationTitle("创建分类")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        }
    }

    private func save() {
        isLoading = true
        Task {
            do {
                try await APIClient.shared.createCategory(name: name, color: color.toHex())
                onSaved()
                dismiss()
            } catch {
                isLoading = false
                OperationFeedback.failed(error)
            }
        }
    }
}
