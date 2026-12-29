import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @ObservedObject private var courseModel = CourseListViewModel.shared

    private var selectedCourses: [Course] {
        let date = viewModel.selectedDate
        let now = Date()
        let today = SchoolCalendar.calendar.isDate(date, inSameDayAs: now)
        let courses = courseModel.schedule?.courses(on: date) ?? []
        return today ? courses.filter { ($0.endDate(on: date) ?? now) > now } : courses
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DateHeader(date: $viewModel.selectedDate)
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 12)
                    .padding(.top, 8)

                if viewModel.isLoading {
                    LoadingOverlay()
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 16)], spacing: 16) {
                        courseSection
                        todoSection
                        cycleSection
                        renewalSection
                        projectSection
                    }
                    .padding(16)
                }
            }
        }
        .navigationTitle("")
        .navigationBarHidden(true)
        .onAppear {
            viewModel.advanceDayIfNeeded()
            viewModel.startAutoRefresh()
        }
        .task(id: viewModel.day) { await viewModel.loadAll() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            viewModel.advanceDayIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            viewModel.advanceDayIfNeeded()
        }
        .onDisappear { viewModel.stopAutoRefresh() }
        .refreshable { await viewModel.loadAll() }
    }

    @ViewBuilder
    private var courseSection: some View {
        let courses = selectedCourses
        if !courses.isEmpty {
            SectionCard(title: "课表", icon: "calendar", count: courses.count) {
                ForEach(courses) { course in
                    courseRow(course)
                }
            }
        }
    }

    @ViewBuilder
    private var todoSection: some View {
        let items = viewModel.sortedItems
        SectionCard(title: "待办事项", icon: "checkmark.circle", count: items.count) {
            if viewModel.hasItems && items.isEmpty {
                EmptyStateView(icon: "tray", message: "今天没有待办事项")
            } else {
                ForEach(items) { item in
                    itemRow(item)
                }
            }
        }
    }

    @ViewBuilder
    private var cycleSection: some View {
        let cycles = viewModel.cycles
        if !cycles.isEmpty {
            SectionCard(title: "周期任务", icon: "arrow.triangle.2.circlepath", count: cycles.count) {
                ForEach(cycles) { cycle in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cycle.name ?? cycle.title ?? "")
                            .font(.system(size: 16, weight: .medium))
                        if let formatted = cycle.rule?.description, !formatted.isEmpty {
                            Text(formatted)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    @ViewBuilder
    private var renewalSection: some View {
        let renewals = viewModel.filteredRenewals
        if !renewals.isEmpty {
            SectionCard(title: "续订提醒", icon: "bell", count: renewals.count) {
                ForEach(renewals) { renewal in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(renewal.name)
                            .font(.system(size: 16, weight: .medium))
                        if let expiry = renewal.expiryDate?.prefix(10) {
                            Text("到期: \(String(expiry))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    @ViewBuilder
    private var projectSection: some View {
        let projects = viewModel.projects
        if !projects.isEmpty {
            SectionCard(title: "项目", icon: "folder", count: projects.count) {
                ForEach(projects) { project in
                    HStack {
                        ColorIndicator(color: Color(hex: project.color))
                        Text(project.name)
                            .font(.system(size: 16, weight: .medium))
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(viewModel.projectParticipation[project.id] == true ? Color.blue.opacity(0.1) : .clear)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func courseRow(_ course: Course) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(course.startTime) - \(course.endTime)")
                    .font(.system(size: 14, weight: .semibold))
                if !course.courseCode.isEmpty {
                    Text(course.courseCode)
                        .font(.caption2.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: course.courseColor ?? "#409eff"))
                        .clipShape(Capsule())
                }
            }
            HStack {
                Text(course.courseName)
                    .font(.caption)
                if let venue = course.venue, !venue.isEmpty {
                    Text("·")
                    Label(venue, systemImage: "mappin")
                        .font(.caption)
                }
            }
            .foregroundColor(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func itemRow(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                let cats = viewModel.categories.filter { c in item.categoryIDs.contains(String(c.id)) }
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
                    .lineLimit(1)
            }
            if let deadline = item.deadline {
                Label(String(deadline.prefix(10)), systemImage: "alarm")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    let icon: String
    let count: Int
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.headline)
                CountBadge(count: count)
                Spacer()
            }
            content
        }
        .padding(16)
        .background(.ultraThinMaterial)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(.white.opacity(0.15), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        // 网格同一行内卡片高度不一致时，靠上对齐而不是被拉伸
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
