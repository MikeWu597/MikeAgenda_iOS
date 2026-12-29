import SwiftUI

struct CourseFormView: View {
    @State private var draft: Course
    @State private var start: Date
    @State private var end: Date
    let semester: Semester?
    private let original: Course?

    init(course: Course?, semester: Semester?) {
        original = course
        self.semester = semester
        let value = course ?? Course(courseCode: "", courseName: "", courseColor: "#409eff", venue: nil,
                                     day: 1, startTime: "09:00", endTime: "10:00", isActive: true,
                                     semesterID: semester?.id)
        _draft = State(initialValue: value)
        _start = State(initialValue: Self.time(value.startTime, fallbackHour: 9))
        _end = State(initialValue: Self.time(value.endTime, fallbackHour: 10))
    }

    private var invalidTime: Bool { Self.hhmm(start) >= Self.hhmm(end) }
    private var missingWeeks: Bool {
        guard draft.isActive, let semester else { return false }
        if draft.teachingWeeks?.isEmpty == true { return true }
        if original?.isActive == true && original?.teachingWeeks == draft.teachingWeeks { return false }
        if let weeks = draft.teachingWeeks { return weeks.allSatisfy(semester.readingWeeks.contains) }
        return semester.readingWeeks.count == semester.weekCount
    }
    private var canSave: Bool {
        !draft.courseCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !draft.courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !invalidTime && !missingWeeks
    }

    var body: some View {
        Form {
            Section("基本信息") {
                TextField("课程代码", text: $draft.courseCode)
                    .autocorrectionDisabled()
                TextField("课程名称", text: $draft.courseName)
                TextField("地点（可选）", text: Binding(get: { draft.venue ?? "" }, set: { draft.venue = $0 }))
                TextField("授课教师（可选）", text: $draft.instructorName)
                ColorPicker("颜色标签", selection: Binding(
                    get: { Color(hex: draft.courseColor ?? "#409eff") },
                    set: { draft.courseColor = $0.toHex() }
                ), supportsOpacity: false)
            }
            Section("时间") {
                Picker("星期", selection: $draft.day) {
                    ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { day in
                        Text(Course.dayNames[day]).tag(day)
                    }
                }
                DatePicker("开始时间", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("结束时间", selection: $end, displayedComponents: .hourAndMinute)
                if invalidTime {
                    Text("结束时间必须晚于开始时间").font(.footnote).foregroundStyle(.red)
                }
            }
            if let semester {
                TeachingWeekPicker(semester: semester, day: draft.day, isActive: draft.isActive,
                                   selection: $draft.teachingWeeks)
                if missingWeeks {
                    Text("请至少选择一周，或停用这门课。").font(.footnote).foregroundStyle(.red)
                }
            } else {
                Section("授课周次") {
                    Text("每周授课。设置学期后，可以指定授课周次。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Section { Toggle("启用", isOn: $draft.isActive) }
        }
        .modifier(ScheduleEditor(title: draft.id == 0 ? "添加课程" : "编辑课程", canSave: canSave) { confirmed in
            var course = draft
            course.startTime = Self.hhmm(start)
            course.endTime = Self.hhmm(end)
            course.semesterID = semester?.id
            try await CourseListViewModel.shared.save(course, revision: semester?.revision ?? 0, confirmation: confirmed)
        })
    }

    private static func time(_ value: String, fallbackHour: Int) -> Date {
        let minutes = Course.minutes(value) ?? fallbackHour * 60
        return SchoolCalendar.calendar.date(from: DateComponents(year: 2001, month: 1, day: 1,
                                                                hour: minutes / 60, minute: minutes % 60)) ?? Date()
    }

    private static func hhmm(_ date: Date) -> String {
        let parts = SchoolCalendar.calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

private struct TeachingWeekPicker: View {
    let semester: Semester
    let day: Int
    let isActive: Bool
    @Binding var selection: [Int]?

    private var weeks: ClosedRange<Int> { 1...semester.weekCount }
    private var selected: Set<Int> { Set(selection ?? Array(weeks)) }
    private var count: Int { selected.subtracting(semester.readingWeeks).count }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                Button("全部") { selection = nil }
                Button("单周") { selection = weeks.filter { !$0.isMultiple(of: 2) } }
                Button("双周") { selection = weeks.filter { $0.isMultiple(of: 2) } }
                Button("清空") { selection = [] }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading)

            WeekSelectionGrid(semester: semester, day: day, selection: selected,
                              disabledWeeks: semester.readingWeeks) { week in
                var next = selected
                if !next.insert(week).inserted { next.remove(week) }
                selection = next.sorted()
            }
        } header: {
            HStack {
                Text("授课周次")
                Spacer()
                Text(isActive ? "实际上课 \(count) 周" : "已停用")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(Course.weekSummary(selection) + (selection == nil ? " · 学期延长时自动包含新增周次" : ""))
                if !semester.readingWeeks.isEmpty {
                    Text("Reading Week 停课，保留原授课规则。")
                }
            }
        }
    }
}
