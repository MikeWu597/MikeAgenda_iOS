import SwiftUI

struct ItemFormView: View {
    let item: Item?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var hasDeadline = false
    @State private var deadlineDate = Date()
    @State private var hasPlannedTime = false
    @State private var plannedDate = Date()
    @State private var selectedCategoryIDs: Set<String> = []
    @State private var categories: [Category] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    init(item: Item? = nil, onSaved: @escaping () -> Void) {
        self.item = item
        self.onSaved = onSaved
        if let item {
            _title = State(initialValue: item.title)
            _description = State(initialValue: item.description ?? "")
            _selectedCategoryIDs = State(initialValue: Set(item.categoryIDs))
            if let deadline = item.deadline.flatMap(AgendaDate.day) {
                _deadlineDate = State(initialValue: deadline)
                _hasDeadline = State(initialValue: true)
            }
            if let date = item.plannedTime.flatMap({ AgendaDate.parse($0) }) {
                _plannedDate = State(initialValue: date)
                _hasPlannedTime = State(initialValue: true)
            }
        }
    }

    var body: some View {
        Form {
            Section {
                TextField("请输入事项标题", text: $title)
                    .font(.system(size: 16))
            } header: {
                Text("标题")
            }

            Section {
                TextField("请输入事项描述（可选）", text: $description, axis: .vertical)
                    .lineLimit(3...6)
            } header: {
                Text("描述")
            }
            Section("截止日期") {
                if hasDeadline {
                    DatePicker("截止日期", selection: $deadlineDate, displayedComponents: .date)
                        .labelsHidden()
                    Button("清除截止日期") { hasDeadline = false }
                        .foregroundColor(.red)
                } else {
                    Button("设置截止日期") { hasDeadline = true; deadlineDate = Date() }
                }
            }
            Section("计划时间") {
                if hasPlannedTime {
                    DatePicker("计划时间", selection: $plannedDate)
                        .labelsHidden()
                    Button("清除计划时间") { hasPlannedTime = false }
                        .foregroundColor(.red)
                } else {
                    Button("设置计划时间") { hasPlannedTime = true; plannedDate = Date() }
                }
            }
            Section("分类") {
                if categories.isEmpty {
                    Text("暂无分类")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(categories) { cat in
                        HStack {
                            ColorIndicator(color: Color(hex: cat.color))
                            Text(cat.name)
                            Spacer()
                            if selectedCategoryIDs.contains(String(cat.id)) {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            let id = String(cat.id)
                            if selectedCategoryIDs.contains(id) {
                                selectedCategoryIDs.remove(id)
                            } else {
                                selectedCategoryIDs.insert(id)
                            }
                        }
                    }
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage).foregroundColor(.red)
                }
            }

            Section {
                Button {
                    save()
                } label: {
                    HStack {
                        Spacer()
                        if isLoading { ProgressView() }
                        Text(item == nil ? "创建事项" : "保存修改")
                        Spacer()
                    }
                }
                .disabled(title.isEmpty || isLoading)
            }
        }
        .navigationTitle(item == nil ? "新建事项" : "编辑事项")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        }
        .task {
            do {
                categories = try await APIClient.shared.getCategories()
                selectedCategoryIDs.formIntersection(categories.map { String($0.id) })
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func save() {
        isLoading = true
        errorMessage = nil
        let previous = item?.categoryIDs ?? []
        let cats = previous.filter(selectedCategoryIDs.contains) + selectedCategoryIDs.subtracting(previous).sorted()
        let dl = AgendaDate.edited(item?.deadline, selection: hasDeadline ? deadlineDate : nil, includeTime: false)
        let pt = AgendaDate.edited(item?.plannedTime, selection: hasPlannedTime ? plannedDate : nil, includeTime: true)

        Task {
            do {
                if let item {
                    try await APIClient.shared.updateItem(
                        id: item.id,
                        title: title,
                        description: description.isEmpty ? nil : description,
                        deadline: dl,
                        plannedTime: pt,
                        categories: cats
                    )
                } else {
                    try await APIClient.shared.createItem(
                        title: title,
                        description: description.isEmpty ? nil : description,
                        deadline: dl,
                        plannedTime: pt,
                        categories: cats
                    )
                }
                await MainActor.run {
                    onSaved()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
}
