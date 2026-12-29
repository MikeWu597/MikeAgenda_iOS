import Foundation

nonisolated struct Course: Identifiable, Decodable, Equatable {
    let id: Int
    var revision: Int?
    var courseCode: String
    var courseName: String
    var courseColor: String?
    var venue: String?
    var instructorName: String
    var day: Int  // Sunday = 0, matching the existing API.
    var startTime: String
    var endTime: String
    var isActive: Bool
    var semesterID: Int?
    var teachingWeeks: [Int]?   // nil = every week, [] = no scheduled occurrences.

    enum CodingKeys: String, CodingKey {
        case id, venue, day
        case revision = "course_revision"
        case courseCode = "course_code"
        case courseName = "course_name"
        case courseColor = "course_color"
        case instructorName = "instructor_name"
        case startTime = "start_time"
        case endTime = "end_time"
        case isActive = "is_active"
        case semesterID = "semester_id"
        case teachingWeeks = "teaching_weeks"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func integer(_ key: CodingKeys) -> Int? {
            if let number = try? c.decode(Int.self, forKey: key) { return number }
            return (try? c.decode(String.self, forKey: key)).flatMap(Int.init)
        }
        id = integer(.id) ?? 0
        revision = integer(.revision)
        courseCode = try c.decodeIfPresent(String.self, forKey: .courseCode) ?? ""
        courseName = try c.decodeIfPresent(String.self, forKey: .courseName) ?? ""
        courseColor = try c.decodeIfPresent(String.self, forKey: .courseColor)
        venue = try c.decodeIfPresent(String.self, forKey: .venue)
        instructorName = try c.decodeIfPresent(String.self, forKey: .instructorName) ?? ""
        day = integer(.day) ?? 0
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime) ?? ""
        endTime = try c.decodeIfPresent(String.self, forKey: .endTime) ?? ""
        isActive = (try? c.decode(Bool.self, forKey: .isActive)) ?? (integer(.isActive) != 0)
        semesterID = integer(.semesterID)
        teachingWeeks = try c.decodeIfPresent([Int].self, forKey: .teachingWeeks)
    }

    init(id: Int = 0, courseCode: String, courseName: String, courseColor: String?, venue: String?,
         instructorName: String = "", day: Int, startTime: String, endTime: String, isActive: Bool,
         semesterID: Int? = nil, teachingWeeks: [Int]? = nil) {
        self.id = id
        self.courseCode = courseCode
        self.courseName = courseName
        self.courseColor = courseColor
        self.venue = venue
        self.instructorName = instructorName
        self.day = day
        self.startTime = startTime
        self.endTime = endTime
        self.isActive = isActive
        self.semesterID = semesterID
        self.teachingWeeks = teachingWeeks
    }

    static let dayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    var dayName: String { Self.dayNames.indices.contains(day) ? Self.dayNames[day] : "" }

    static func minutes(_ time: String) -> Int? {
        let parts = time.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    func endDate(on date: Date) -> Date? {
        guard let minutes = Self.minutes(endTime) else { return nil }
        return SchoolCalendar.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date)
    }

    static func weekSummary(_ weeks: [Int]?) -> String {
        guard let weeks else { return "每周" }
        let sorted = Set(weeks).sorted()
        guard let first = sorted.first, let last = sorted.last else { return "未安排周次" }
        if sorted.count > 2 && zip(sorted, sorted.dropFirst()).allSatisfy({ $1 - $0 == 2 }) {
            return "第 \(first)–\(last) 周（\(first.isMultiple(of: 2) ? "双" : "单")周）"
        }
        var ranges: [String] = []
        var start = first, end = first
        for week in sorted.dropFirst() {
            if week != end + 1 {
                ranges.append(start == end ? "\(start)" : "\(start)–\(end)")
                start = week
            }
            end = week
        }
        ranges.append(start == end ? "\(start)" : "\(start)–\(end)")
        return "第 \(ranges.joined(separator: "、")) 周"
    }
}
