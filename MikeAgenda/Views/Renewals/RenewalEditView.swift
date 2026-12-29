import SwiftUI

struct RenewalEditView: View {
    let renewal: Renewal
    let categories: [RenewalCategory]
    let onSaved: () -> Void

    @State private var name = ""
    @State private var description = ""
    @State private var expiryDate = Date()
    @State private var reminderDays = 7
    @State private var selectedCategoryID = 0
    @Environment(\.dismiss) private var dismiss
    @State private var isLoading = false
    @State private var validDate = false

    init(renewal: Renewal, categories: [RenewalCategory], onSaved: @escaping () -> Void) {
        self.renewal = renewal
        self.categories = categories
        self.onSaved = onSaved
        _name = State(initialValue: renewal.name)
        _description = State(initialValue: renewal.description ?? "")
        let date = renewal.expiryDate.flatMap(AgendaDate.day)
        _expiryDate = State(initialValue: date ?? Date())
        _validDate = State(initialValue: date != nil)
        _reminderDays = State(initialValue: renewal.reminderDays ?? 7)
        let selected = categories.first { $0.id == renewal.categoryID }
        _selectedCategoryID = State(initialValue: selected?.id ?? 0)
    }

    private var availableCategories: [RenewalCategory] {
        guard selectedCategoryID == 0 else { return categories }
        return [.uncategorized] + categories
    }

    private var canSave: Bool {
        validDate && !isLoading && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            Renewal.reminderRange.contains(reminderDays) && categories.contains { $0.id == selectedCategoryID }
    }

    var body: some View {
        Form {
            Section("名称") { TextField("请输入名称", text: $name) }
            Section("描述") { TextField("描述（可选）", text: $description) }
            Section("到期日") { DatePicker("到期日期", selection: $expiryDate, displayedComponents: .date) }
            Section("提前提醒天数") {
                TextField("天数", value: $reminderDays, format: .number).keyboardType(.numberPad)
            }
            Section("分类") {
                Picker("分类", selection: $selectedCategoryID) {
                    ForEach(availableCategories) { Text($0.name).tag($0.id) }
                }
            }
            Section {
                Button {
                    save()
                } label: {
                    HStack { Spacer(); if isLoading { ProgressView() }; Text("保存修改"); Spacer() }
                }
                .disabled(!canSave)
            }
        }
        .navigationTitle("编辑续订")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: expiryDate) { _, _ in validDate = true }
    }

    private func save() {
        guard canSave else { return }
        isLoading = true
        Task {
            do {
                try await APIClient.shared.updateRenewal(
                    id: renewal.id, name: name, description: description,
                    expiryDate: SchoolCalendar.iso(expiryDate),
                    reminderDays: reminderDays, categoryID: selectedCategoryID
                )
                onSaved()
                dismiss()
            } catch {
                isLoading = false
                OperationFeedback.failed(error)
            }
        }
    }
}
