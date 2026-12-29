import WidgetKit
import SwiftUI
import AppIntents
import Security

struct RefreshCoursesIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新课表"

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: "CourseScheduleWidget")
        return .result()
    }
}

struct CourseScheduleEntry: TimelineEntry {
    let date: Date
    let courses: [WidgetCourse]
    var emptyMessage = "今天没有课"
}

struct WidgetCourse: Identifiable {
    let id: String
    let code: String
    let name: String
    let venue: String
    let startTime: String
    let endTime: String
    let color: String
    let isEnded: Bool
}

struct CourseScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> CourseScheduleEntry {
        CourseScheduleEntry(date: Date(), courses: [
            WidgetCourse(id: "1", code: "CS101", name: "数据结构", venue: "A301", startTime: "09:00", endTime: "10:30", color: "#409eff", isEnded: true),
            WidgetCourse(id: "2", code: "MATH201", name: "线性代数", venue: "B102", startTime: "14:00", endTime: "15:30", color: "#e6a23c", isEnded: false)
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (CourseScheduleEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CourseScheduleEntry>) -> Void) {
        Task {
            let schedule = await fetchSchedule()
            let now = Date()
            let midnight = SchoolCalendar.addingDays(1, to: SchoolCalendar.calendar.startOfDay(for: now))
            // The system can defer a refresh, so include midnight and today's course endings.
            let endings = schedule?.courses(on: now).compactMap { $0.endDate(on: now) }.filter { $0 > now } ?? []
            let dates = Set([now, midnight] + endings).sorted()
            let entries = dates.map { entry(schedule, at: $0) }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
        }
    }

    private func entry(_ schedule: CourseSchedule?, at date: Date) -> CourseScheduleEntry {
        let courses = (schedule?.courses(on: date) ?? []).map { course in
            WidgetCourse(
                id: String(course.id), code: course.courseCode, name: course.courseName,
                venue: course.venue ?? "", startTime: course.startTime, endTime: course.endTime,
                color: course.courseColor ?? "#409eff",
                isEnded: (course.endDate(on: date) ?? date) <= date
            )
        }.sorted { a, b in
            if a.isEnded != b.isEnded { return !a.isEnded }
            return a.startTime < b.startTime
        }
        let readingWeek = schedule?.semester?.isReadingWeek(on: date) == true
        let emptyMessage = schedule == nil ? "课表暂不可用" : readingWeek ? "Reading Week\n本周停课" : "今天没有课"
        return CourseScheduleEntry(date: date, courses: courses, emptyMessage: emptyMessage)
    }

    private func fetchSchedule() async -> CourseSchedule? {
        guard let baseURL = readKeychain(key: "mikeagenda.baseURL").flatMap(URL.init(string:)),
              let session = getSession() else { return nil }

        var request = URLRequest(url: baseURL.appendingPathComponent("api/getCourses"))
        request.setValue(session, forHTTPHeaderField: "session")
        request.setValue("session=\(session)", forHTTPHeaderField: "Cookie")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return try JSONDecoder().decode(CourseSchedule.self, from: data)
        } catch {
            return nil
        }
    }

    private func getSession() -> String? {
        readKeychain(key: "mikeagenda.session")
    }

    private func readKeychain(key: String) -> String? {
        let service = "cn.matrixecho.MikeAgenda"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrAccessGroup as String: "7T69YP7U49.cn.matrixecho.MikeAgenda",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

struct CourseScheduleWidgetEntryView: View {
    let entry: CourseScheduleEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if entry.courses.isEmpty {
                Text(entry.emptyMessage)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ForEach(Array(entry.courses.prefix(3).enumerated()), id: \.element.id) { _, course in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(course.isEnded ? Color(hex: course.color).opacity(0.3) : Color(hex: course.color))
                            .frame(width: 5, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(course.code)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(course.isEnded ? Color(hex: course.color).opacity(0.4) : Color(hex: course.color))
                                .lineLimit(1)
                            Text("\(course.startTime)-\(course.endTime)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(course.isEnded ? .secondary.opacity(0.4) : .secondary)
                        }
                    }
                    .opacity(course.isEnded ? 0.5 : 1)
                }
                Spacer(minLength: 0)
            }
            Button(intent: RefreshCoursesIntent()) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13))
            }
            .accessibilityLabel("刷新课表")
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(7)
    }
}

struct CourseScheduleWidget: Widget {
    let kind = "CourseScheduleWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CourseScheduleProvider()) { entry in
            CourseScheduleWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "mikeagenda://refresh"))
        }
        .configurationDisplayName("今日课表")
        .description("显示今天的课程安排")
        .supportedFamilies([.systemSmall])
    }
}

extension Color {
    /// 解析后端保存的颜色字符串，与主 App 中 Color(hex:) 行为一致：
    /// 支持 #rgb / #rgba / #rrggbb / #rrggbbaa 以及 CSS rgb()/rgba() 写法。
    init(hex: String) {
        let input = hex.trimmingCharacters(in: .whitespacesAndNewlines)

        if let rgba = Color.parseRGBFunction(input) {
            self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
            return
        }

        let digits = input.hasPrefix("#") ? String(input.dropFirst()) : input
        var int: UInt64 = 0
        guard Scanner(string: digits).scanHexInt64(&int) else {
            self.init(.sRGB, red: 0, green: 0, blue: 0, opacity: 1)
            return
        }
        let a, r, g, b: UInt64
        switch digits.count {
        case 3: // #rgb
            r = ((int >> 8) & 0xF) * 17
            g = ((int >> 4) & 0xF) * 17
            b = (int & 0xF) * 17
            a = 255
        case 4: // #rgba
            r = ((int >> 12) & 0xF) * 17
            g = ((int >> 8) & 0xF) * 17
            b = ((int >> 4) & 0xF) * 17
            a = (int & 0xF) * 17
        case 6: // #rrggbb
            (a, r, g, b) = (255, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8: // #rrggbbaa（CSS hex8，alpha 在末尾）
            (r, g, b, a) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
    }

    private static func parseRGBFunction(_ input: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        let lower = input.lowercased()
        guard lower.hasPrefix("rgb"),
              let open = lower.firstIndex(of: "("),
              let close = lower.lastIndex(of: ")"),
              open < close else { return nil }
        let inner = lower[lower.index(after: open)..<close]
        let tokens = inner
            .replacingOccurrences(of: "/", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .split(separator: " ")
            .map(String.init)
        guard tokens.count >= 3,
              let r = colorComponent(tokens[0]),
              let g = colorComponent(tokens[1]),
              let b = colorComponent(tokens[2]) else { return nil }
        let a = tokens.count >= 4 ? (alphaComponent(tokens[3]) ?? 1) : 1
        return (r, g, b, a)
    }

    private static func colorComponent(_ token: String) -> Double? {
        if token.hasSuffix("%"), let value = Double(token.dropLast()) {
            return min(max(value / 100, 0), 1)
        }
        guard let value = Double(token) else { return nil }
        return min(max(value / 255, 0), 1)
    }

    private static func alphaComponent(_ token: String) -> Double? {
        if token.hasSuffix("%"), let value = Double(token.dropLast()) {
            return min(max(value / 100, 0), 1)
        }
        guard let value = Double(token) else { return nil }
        return min(max(value, 0), 1)
    }
}
