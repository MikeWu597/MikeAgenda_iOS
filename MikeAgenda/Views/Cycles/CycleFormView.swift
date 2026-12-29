import SwiftUI

struct CycleFormView: View {
    let cycle: Cycle?
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var note = ""
    @State private var cycleType = "weekly"
    @State private var dayConfig = "1"
    @State private var dayInt = 1
    @State private var executeToday = false
    @State private var isLoading = false

    private let cycleTypes = [("daily", "每天"), ("weekly", "每周"), ("monthly", "每月固定日期"), ("monthly_last", "每月倒数")]

    init(cycle: Cycle? = nil, onSaved: @escaping () -> Void) {
        self.cycle = cycle
        self.onSaved = onSaved
        _name = State(initialValue: cycle?.name ?? cycle?.title ?? "")
        _note = State(initialValue: cycle?.note ?? "")
        if let rule = cycle?.rule {
            _cycleType = State(initialValue: rule.type)
            let first = rule.days.first ?? 1
            _dayConfig = State(initialValue: String(first))
            _dayInt = State(initialValue: rule.type == "weekly" ? 1 : first)
        }
    }

    var nextPreview: String {
        guard let d = computeNextDate() else { return "--" }
        return SchoolCalendar.iso(d)
    }

    var body: some View {
        Form {
            Section("名称") { TextField("请输入任务名称", text: $name) }
            Section("备注") { TextField("备注（可选）", text: $note) }
            Section("周期类型") {
                Picker("类型", selection: $cycleType) {
                    ForEach(cycleTypes, id: \.0) { Text($0.1).tag($0.0) }
                }
                .onChange(of: cycleType) { _, _ in dayInt = 1; dayConfig = "1" }
            }
            if cycleType == "weekly" {
                Section("星期") {
                    Picker("选择星期", selection: $dayConfig) {
                        ForEach([("0","周日"),("1","周一"),("2","周二"),("3","周三"),("4","周四"),("5","周五"),("6","周六")], id: \.0) { v, label in Text(label).tag(v) }
                    }
                }
            } else if cycleType == "monthly" {
                Section("日期") { Stepper("第 \(dayInt) 天", value: $dayInt, in: 1...31) }
            } else if cycleType == "monthly_last" {
                Section("日期") { Stepper("倒数第 \(dayInt) 天", value: $dayInt, in: 1...31) }
            }
            Section("今天执行") { Toggle("今天执行", isOn: $executeToday) }
            Section("下次执行") { Text(nextPreview).foregroundColor(.blue) }
            Section {
                Button {
                    save()
                } label: {
                    HStack { Spacer(); if isLoading { ProgressView() }; Text(cycle == nil ? "创建周期" : "保存修改"); Spacer() }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading || effectiveRule == nil)
            }
        }
        .navigationTitle(cycle == nil ? "创建周期" : "编辑周期")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
    }

    private var effectiveRule: CycleRule? {
        let day = cycleType == "weekly" ? dayConfig : String(dayInt)
        if let cycle {
            // Do not overwrite an unreadable legacy rule with form defaults.
            guard let original = cycle.rule else { return nil }
            if original.type == cycleType && (cycleType == "daily" || original.days.first == Int(day)) {
                return original
            }
        }
        return CycleRule(type: cycleType, day: day)
    }

    private func computeNextDate() -> Date? {
        if executeToday { return Date() }
        if let cycle, effectiveRule == cycle.rule, let next = cycle.nextTime.flatMap(AgendaDate.day) { return next }
        return effectiveRule?.next(after: Date())
    }

    private func save() {
        guard !isLoading, let rule = effectiveRule, let next = computeNextDate() else { return }
        isLoading = true
        let configStr = rule.config
        let nextStr = !executeToday && cycle?.rule == rule && cycle?.nextTime.flatMap(AgendaDate.day) != nil
            ? (cycle?.nextTime ?? "") : SchoolCalendar.iso(next) + "T00:00:00"

        Task {
            do {
                if let cycle {
                    try await APIClient.shared.updateCycle(id: cycle.id, name: name, note: note, cycleType: cycleType, config: configStr, next: nextStr)
                } else {
                    try await APIClient.shared.createCycle(name: name, note: note, cycleType: cycleType, config: configStr, next: nextStr)
                }
                await MainActor.run { onSaved(); dismiss() }
            } catch { isLoading = false; OperationFeedback.failed(error) }
        }
    }
}
