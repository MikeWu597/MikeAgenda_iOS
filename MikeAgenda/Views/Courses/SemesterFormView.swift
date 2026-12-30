import SwiftUI

struct SemesterFormView: View {
    private let revision: Int
    private let supportsNumbering: Bool
    @State private var name: String
    @State private var first: Date
    @State private var last: Date
    @State private var readingWeeks: Set<Int>
    @State private var readingWeeksCounted: Bool

    init(semester: Semester?, supportsNumbering: Bool) {
        let start = semester?.start ?? SchoolCalendar.monday(of: Date())
        self.supportsNumbering = supportsNumbering
        revision = semester?.revision ?? 0
        _name = State(initialValue: semester?.name ?? "")
        _first = State(initialValue: start)
        _last = State(initialValue: semester?.end ?? SchoolCalendar.addingDays(18 * 7 - 1, to: start))
        _readingWeeks = State(initialValue: semester?.readingWeeks ?? [])
        _readingWeeksCounted = State(initialValue: semester?.readingWeeksCounted ?? true)
    }

    var body: some View {
        let draft = Semester(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                             firstWeek: first, lastWeek: last, readingWeeks: readingWeeks,
                             readingWeeksCounted: readingWeeksCounted)
        Form {
            Section {
                TextField("学期名称", text: $name)
                DatePicker("第一周", selection: $first, displayedComponents: .date)
                DatePicker("最后一周", selection: $last, displayedComponents: .date)
            } header: {
                Text("当前学期")
            } footer: {
                Text("选择该周任意一天即可。每周从周一开始，到周日结束。")
            }

            Section("学期预览") {
                if draft.weekCount > 0 {
                    LabeledContent("开学周一", value: SchoolCalendar.iso(draft.start))
                    LabeledContent("结束周日", value: SchoolCalendar.iso(draft.end))
                    LabeledContent("总周数", value: "\(draft.weekCount) 周")
                    if draft.numberedWeekCount != draft.weekCount {
                        LabeledContent("计入周号", value: "\(draft.numberedWeekCount) 周")
                    }
                    LabeledContent("当前进度", value: draft.status(on: Date()))
                } else {
                    Text("最后一周不能早于第一周。").foregroundStyle(.red)
                }
            }

            if draft.weekCount > 0 {
                let selected = draft.readingWeeks
                Section {
                    Toggle("占用周号", isOn: $readingWeeksCounted)
                        .disabled(!supportsNumbering)
                    WeekSelectionGrid(semester: draft, day: 1, selection: selected, selectingBreaks: true) { week in
                        if !readingWeeks.insert(week).inserted { readingWeeks.remove(week) }
                    }
                    if !selected.isEmpty {
                        Button("清空停课周") { readingWeeks.removeAll() }
                    }
                } header: {
                    HStack {
                        Text("Reading Week")
                        Spacer()
                        Text("已选 \(selected.count) 周")
                    }
                    .textCase(nil)
                } footer: {
                    if !supportsNumbering {
                        Text("所选周停课，周号照常计算。更新服务端后可更改计号方式。")
                    } else {
                        Text(readingWeeksCounted
                             ? "可多选。所选周的所有课程停课，周号照常计算。取消选择后恢复原有安排。"
                             : "可多选。所选周停课且不占用周号，复课后接着编号。学期结束日期不变。")
                    }
                }
            }

            Section {
                Label(revision == 0
                      ? "已有课程默认每周授课，可在课程编辑页调整。"
                      : "修改首周会同步移动上课日期。自定义周次按周号保留。",
                      systemImage: "calendar")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .modifier(ScheduleEditor(title: "学期设置", canSave: !draft.name.isEmpty && draft.weekCount > 0) { confirmed in
            try await CourseListViewModel.shared.save(draft, revision: revision, confirmation: confirmed)
        })
    }
}

/// Present server-side conflict and trimming previews without losing unsaved form state.
struct ScheduleEditor: ViewModifier {
    let title: String
    let canSave: Bool
    let save: (ScheduleConfirmation?) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var outdated = false
    @State private var confirmation: ScheduleConfirmation?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .disabled(saving)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("保存") { submit(nil) }.disabled(!canSave || outdated)
                    }
                }
            }
            .alert(confirmation?.code == .trim ? "确认调整周次" : "上课时间冲突",
                   isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
                   presenting: confirmation) { notice in
                Button("取消", role: .cancel) {}
                if notice.code == .trim {
                    Button("移除并保存", role: .destructive) { submit(notice) }
                } else {
                    Button("仍然保存") { submit(notice) }
                }
            } message: { notice in
                Text(notice.message)
            }
            .alert("保存失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
    }

    private func submit(_ confirmed: ScheduleConfirmation?) {
        guard !saving && canSave && !outdated else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save(confirmed)
                dismiss()
            } catch let notice as ScheduleConfirmation {
                if notice.code == .courseChanged {
                    outdated = true
                    self.error = notice.message
                    await CourseListViewModel.shared.load()
                } else if notice.code == .changed {
                    outdated = true
                    self.error = "学期设置已在其他地方更改。当前草稿仍可查看，请返回课表核对最新周次后重新编辑。"
                    await CourseListViewModel.shared.load()
                } else {
                    confirmation = notice
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
