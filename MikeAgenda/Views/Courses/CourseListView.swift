import SwiftUI

struct CourseListView: View {
    private enum Editor: Identifiable {
        case semester(Semester?)
        case course(Course?, Semester?)

        var id: String {
            switch self {
            case .semester: return "semester"
            case .course(let course, _): return "course-\(course?.id ?? 0)"
            }
        }
    }

    @ObservedObject private var model = CourseListViewModel.shared
    @State private var editor: Editor?
    @State private var pendingDelete: Course?
    @State private var deletionError: String?
    @State private var showAll = false
    // Keep navigation anchored to dates, including unnumbered Reading Weeks.
    @State private var selectedWeek: Int?
    @State private var today = Date()

    private var semester: Semester? { model.semester }
    private var currentWeek: Int? { semester?.week(on: today) }
    private var week: Int? { selectedWeek ?? currentWeek }
    private var visibleCourses: [Course] { model.schedule?.courses(inWeek: week) ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.loadError {
                HStack {
                    Label(message, systemImage: "exclamationmark.triangle")
                    Spacer()
                    Button("重试") { Task { await model.load() } }
                }
                .font(.subheadline)
                .padding()
            }
            if let schedule = model.schedule {
                Picker("查看方式", selection: $showAll) {
                    Text("周课表").tag(false)
                    Text("全部课程").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)

                if schedule.semester == nil {
                    if schedule.supportsSemester {
                        Button { editor = .semester(nil) } label: {
                            Label("设置学期，按周安排课程", systemImage: "calendar.badge.plus")
                                .font(.subheadline)
                        }
                        .padding(.vertical, 8)
                    } else {
                        Text("当前服务器仅支持每周课表，升级服务端后可设置学期。")
                            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                    }
                }
                if showAll {
                    allCourses
                } else {
                    if let semester { weekBar(semester) }
                    weekContent
                        .contentShape(Rectangle())
                        .simultaneousGesture(weekSwipe)
                }
            } else if model.isLoading {
                Spacer()
                ProgressView("加载课表…")
                Spacer()
            } else {
                Spacer()
            }
        }
        .navigationTitle("课程表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { editor = .semester(semester) } label: {
                    Label("学期设置", systemImage: "gearshape")
                }
                .disabled(model.schedule?.supportsSemester != true)
                Button { editor = .course(nil, semester) } label: {
                    Label("添加课程", systemImage: "plus")
                }
                .disabled(model.schedule == nil)
            }
        }
        .task {
            today = Date()
            await model.load()
        }
        .refreshable { await model.load() }
        .onChange(of: semester) { previous, next in
            if previous?.start != next?.start || (selectedWeek ?? 0) > (next?.weekCount ?? 0) {
                selectedWeek = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = Date() }
        .sheet(item: $editor) { destination in
            NavigationStack {
                switch destination {
                case .semester(let term):
                    SemesterFormView(semester: term, supportsNumbering: model.schedule?.supportsReadingWeekNumbering == true)
                case .course(let course, let term): CourseFormView(course: course, semester: term)
                }
            }
        }
        .alert("删除课程？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { course in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                Task {
                    do { try await model.delete(course) }
                    catch { deletionError = error.localizedDescription }
                }
            }
        } message: { course in
            Text("将删除“\(course.courseName)”的所有授课周次。")
        }
        .alert("删除失败", isPresented: Binding(get: { deletionError != nil }, set: { if !$0 { deletionError = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(deletionError ?? "") }
    }

    private func weekBar(_ term: Semester) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(term.name)
                    .lineLimit(1).font(.subheadline.weight(.medium))
                Spacer()
                Button("本周") { selectedWeek = nil }
                    .font(.subheadline).disabled(selectedWeek == nil)
            }
            HStack(spacing: 8) {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: 40, height: 40)
                }
                .accessibilityLabel("上一周").disabled(!canMove(-1))
                Spacer(minLength: 0)
                Menu {
                    ForEach(1...term.weekCount, id: \.self) { n in
                        Button {
                            selectedWeek = n == currentWeek ? nil : n
                        } label: {
                            let label = "\(term.weekLabel(for: n))  \(weekRange(term, n))"
                            if n == week { Label(label, systemImage: "checkmark") } else { Text(label) }
                        }
                    }
                } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 5) {
                            Text(weekTitle(term))
                                .font(.headline)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                        Text(week.map { weekRange(term, $0) } ?? "选择教学周")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityHint("选择教学周")
                Spacer(minLength: 0)
                Button { move(1) } label: {
                    Image(systemName: "chevron.right").frame(width: 40, height: 40)
                }
                .accessibilityLabel("下一周").disabled(!canMove(1))
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
    }

    private func weekTitle(_ term: Semester) -> String {
        guard let week else { return term.status(on: today) }
        guard let number = term.weekNumber(for: week) else { return "Reading Week" }
        return "第 \(number) 周 / 共 \(term.numberedWeekCount) 周"
    }

    private func weekRange(_ term: Semester, _ n: Int) -> String {
        "\(SchoolCalendar.shortDate(term.date(week: n))) – \(SchoolCalendar.shortDate(term.date(week: n, day: 0)))"
    }

    private func canMove(_ delta: Int) -> Bool {
        guard let semester else { return false }
        let index = week ?? (today < semester.start ? 0 : semester.weekCount + 1)
        return (1...semester.weekCount).contains(index + delta)
    }

    private func move(_ delta: Int) {
        guard let semester, canMove(delta) else { return }
        let index = week ?? (today < semester.start ? 0 : semester.weekCount + 1)
        let next = index + delta
        selectedWeek = next == currentWeek ? nil : next
    }

    private var weekSwipe: some Gesture {
        DragGesture(minimumDistance: 32).onEnded { drag in
            let d = drag.translation
            if abs(d.width) > max(55, abs(d.height) * 1.6) { move(d.width < 0 ? 1 : -1) }
        }
    }

    @ViewBuilder
    private var weekContent: some View {
        if let term = semester, week == nil {
            let before = today < term.start
            EmptyStateView(icon: "calendar", message: before ? "开学日期 \(SchoolCalendar.iso(term.start))" : "结束日期 \(SchoolCalendar.iso(term.end))",
                           action: { selectedWeek = before ? 1 : term.weekCount },
                           actionLabel: before ? "查看第一周" : "查看最后一周")
                .frame(maxHeight: .infinity)
        } else if let week, let semester, semester.readingWeeks.contains(week) {
            ContentUnavailableView("Reading Week", systemImage: "book",
                                   description: Text(semester.readingWeeksCounted
                                                     ? "本周停课，其他周次的安排不变。" : "本周停课，不占用周号。"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if visibleCourses.isEmpty {
            noCourses
        } else {
            CourseGrid(courses: visibleCourses, monday: week.flatMap { semester?.date(week: $0) },
                       edit: { editor = .course($0, semester) }, delete: { pendingDelete = $0 })
        }
    }

    private var noCourses: some View {
        EmptyStateView(icon: "calendar", message: model.courses.isEmpty ? "暂无课程" : "本周没有安排课程",
                       action: { editor = .course(nil, semester) }, actionLabel: "添加课程")
            .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var allCourses: some View {
        if model.courses.isEmpty {
            noCourses
        } else {
            List {
                if let semester, !semester.readingWeeks.isEmpty {
                    let breaks = semester.readingWeeks.sorted()
                    let summary = semester.readingWeeksCounted ? Course.weekSummary(breaks)
                        : breaks.map { weekRange(semester, $0) }.joined(separator: "、")
                    Label("Reading Week 停课  " + summary, systemImage: "book")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { day in
                    let courses = model.courses.filter { $0.day == day }.sorted { $0.startTime < $1.startTime }
                    if !courses.isEmpty {
                        Section(Course.dayNames[day]) {
                            ForEach(courses) { course in
                                Button { editor = .course(course, semester) } label: {
                                    HStack(spacing: 12) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Color(hex: course.courseColor ?? "#409eff")).frame(width: 5)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("\(course.courseCode) \(course.courseName)").font(.headline)
                                            Text([course.startTime + "–" + course.endTime, course.venue ?? ""]
                                                .filter { !$0.isEmpty }.joined(separator: "  "))
                                            Text(Course.weekSummary(course.teachingWeeks))
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if !course.isActive {
                                            Text("已停用").font(.caption).foregroundStyle(.secondary)
                                        }
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                    }
                                    .font(.subheadline)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("删除", role: .destructive) { pendingDelete = course }
                                }
                                .contextMenu {
                                    Button("编辑") { editor = .course(course, semester) }
                                    Button("删除", role: .destructive) { pendingDelete = course }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
