import SwiftUI

struct CourseGrid: View {
    let courses: [Course]
    let monday: Date?
    let edit: (Course) -> Void
    let delete: (Course) -> Void

    private let timeWidth: CGFloat = 45
    private let hourHeight: CGFloat = 84
    private let days = [1, 2, 3, 4, 5, 6, 0]

    var body: some View {
        let first = max(0, (courses.compactMap { Course.minutes($0.startTime) }.min() ?? 480) / 60 - 1)
        let last = min(24, (courses.compactMap { Course.minutes($0.endTime) }.max() ?? 1320) / 60 + 1)

        GeometryReader { geometry in
            let headerHeight: CGFloat = monday == nil ? 32 : 44
            let rows = Int(ceil(max(0, geometry.size.height - headerHeight) / hourHeight))
            let end = min(24, max(last, first + rows))
            let start = max(0, min(first, end - rows))
            let height = CGFloat(end - start) * hourHeight
            let width = max(1, (geometry.size.width - timeWidth) / 7)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: timeWidth)
                    ForEach(days, id: \.self) { day in
                        let date = monday.map { SchoolCalendar.addingDays((day + 6) % 7, to: $0) }
                        let today = date.map { SchoolCalendar.calendar.isDateInToday($0) } ?? false
                        VStack(spacing: 2) {
                            Text(Course.dayNames[day]).font(.caption.bold())
                            if let date { Text(SchoolCalendar.shortDate(date)).font(.caption2.monospacedDigit()) }
                        }
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: width, height: headerHeight)
                        .foregroundStyle(today ? Color.accentColor : .primary)
                        .background(today ? Color.accentColor.opacity(0.12) : .clear)
                    }
                }
                .frame(height: headerHeight)
                .background(.regularMaterial)
                Divider()
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            ForEach(start..<end, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                                    .frame(width: timeWidth, height: hourHeight, alignment: .top)
                                    .overlay(Divider(), alignment: .bottom)
                            }
                        }
                        ForEach(days, id: \.self) { day in
                            dayColumn(day, width: width, start: start, end: end)
                                .frame(width: width, height: height, alignment: .topLeading)
                                .overlay(Divider(), alignment: .leading)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.2)))
        }
        .padding(.horizontal, 8)
    }

    private func dayColumn(_ day: Int, width: CGFloat, start: Int, end: Int) -> some View {
        let blocks = CourseBlock.layout(courses.filter { $0.day == day })
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(start..<end, id: \.self) { _ in
                    Color.clear.frame(width: width, height: hourHeight)
                        .overlay(Divider(), alignment: .bottom)
                }
            }
            ForEach(blocks) { block in
                let laneWidth = width / CGFloat(block.lanes)
                let top = CGFloat(block.start - start * 60) / 60 * hourHeight
                let height = max(18, CGFloat(block.end - block.start) / 60 * hourHeight - 2)
                courseCard(block.course)
                    .frame(width: max(1, laneWidth - 3), height: height)
                    .offset(x: CGFloat(block.lane) * laneWidth + 1.5, y: top + 1)
            }
            if day == SchoolCalendar.calendar.component(.weekday, from: Date()) - 1,
               monday == nil || monday == SchoolCalendar.monday(of: Date()) {
                TimelineView(.everyMinute) { context in
                    let parts = SchoolCalendar.calendar.dateComponents([.hour, .minute], from: context.date)
                    let minutes = ((parts.hour ?? 0) - start) * 60 + (parts.minute ?? 0)
                    if minutes >= 0 && minutes < (end - start) * 60 {
                        Rectangle().fill(.red).frame(width: width, height: 2)
                            .offset(y: CGFloat(minutes) / 60 * hourHeight)
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    private func courseCard(_ course: Course) -> some View {
        let color = Color(hex: course.courseColor ?? "#409eff")
        return Button { edit(course) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(course.courseCode).font(.system(size: 11, weight: .bold)).lineLimit(2).layoutPriority(2)
                Text(course.courseName).font(.system(size: 10)).lineLimit(3).layoutPriority(1)
                if let venue = course.venue, !venue.isEmpty {
                    Text(venue).font(.system(size: 9)).lineLimit(2).foregroundStyle(.secondary)
                }
            }
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 3)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color.opacity(0.18))
            .overlay(alignment: .top) { color.frame(height: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(course.courseName)，\(course.dayName) \(course.startTime) 至 \(course.endTime)，\(course.venue ?? "")")
        .contextMenu {
            Button { edit(course) } label: { Label("编辑", systemImage: "pencil") }
            Button(role: .destructive) { delete(course) } label: { Label("删除", systemImage: "trash") }
        }
    }
}

/// Courses explicitly saved despite a conflict must still be reachable on the grid.
struct CourseBlock: Identifiable {
    let course: Course
    let start: Int
    let end: Int
    let lane: Int
    var lanes: Int
    var id: Int { course.id }

    static func layout(_ courses: [Course]) -> [CourseBlock] {
        var result: [CourseBlock] = []
        var ends: [Int] = []
        var groupStart = 0
        for course in courses.sorted(by: { $0.startTime < $1.startTime }) {
            guard let start = Course.minutes(course.startTime), let end = Course.minutes(course.endTime),
                  end > start else { continue }
            if ends.allSatisfy({ $0 <= start }) {
                ends.removeAll()
                groupStart = result.count
            }
            let lane = ends.firstIndex { $0 <= start } ?? ends.count
            if lane == ends.count {
                ends.append(end)
                for i in groupStart..<result.count { result[i].lanes = ends.count }
            } else {
                ends[lane] = end
            }
            result.append(CourseBlock(course: course, start: start, end: end, lane: lane, lanes: ends.count))
        }
        return result
    }
}
