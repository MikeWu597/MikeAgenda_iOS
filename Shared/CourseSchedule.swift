import Foundation

/// A teaching week runs Monday through Sunday. Count civil days, including across DST
/// and New Year, rather than using the device's first weekday or week-of-year setting.
nonisolated enum SchoolCalendar {
    static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.timeZone = .current
        return cal
    }

    static func date(_ value: String) -> Date? {
        let parts = value.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              iso(date) == value else { return nil }
        return date
    }

    static func iso(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func shortDate(_ date: Date) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }

    static func addingDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func monday(of date: Date) -> Date {
        let offset = (calendar.component(.weekday, from: date) + 5) % 7
        return addingDays(-offset, to: calendar.startOfDay(for: date))
    }

    static func sunday(of date: Date) -> Date { addingDays(6, to: monday(of: date)) }
}

nonisolated struct Semester: Decodable, Equatable, Identifiable {
    let id: Int
    let name: String
    let start: Date
    let end: Date
    let revision: Int
    // Calendar positions stay fixed for date navigation and break selection.
    let weekCount: Int
    let readingWeeks: Set<Int>
    let readingWeeksCounted: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, revision
        case start = "start_date"
        case end = "end_date"
        case readingWeeks = "reading_weeks"
        case readingWeeksCounted = "reading_weeks_counted"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        readingWeeksCounted = try c.decodeIfPresent(Bool.self, forKey: .readingWeeksCounted) ?? true
        guard let first = SchoolCalendar.date(try c.decode(String.self, forKey: .start)),
              let last = SchoolCalendar.date(try c.decode(String.self, forKey: .end)),
              first <= last, first == SchoolCalendar.monday(of: first), last == SchoolCalendar.sunday(of: last)
        else { throw DecodingError.dataCorruptedError(forKey: .start, in: c, debugDescription: "无效的学期日期") }
        start = first
        end = last
        let count = Self.calendarWeekCount(from: first, to: last)
        weekCount = count
        let breaks = try c.decodeIfPresent(Set<Int>.self, forKey: .readingWeeks) ?? []
        readingWeeks = breaks.filter { $0 > 0 && $0 <= count }
    }

    init(name: String, firstWeek: Date, lastWeek: Date, readingWeeks: Set<Int> = [],
         readingWeeksCounted: Bool = true) {
        id = 1
        self.name = name
        start = SchoolCalendar.monday(of: firstWeek)
        end = SchoolCalendar.sunday(of: lastWeek)
        revision = 0
        let count = Self.calendarWeekCount(from: start, to: end)
        weekCount = count
        self.readingWeeks = readingWeeks.filter { $0 > 0 && $0 <= count }
        self.readingWeeksCounted = readingWeeksCounted
    }

    private static func calendarWeekCount(from start: Date, to end: Date) -> Int {
        guard end >= start else { return 0 }
        return (SchoolCalendar.calendar.dateComponents([.day], from: start, to: end).day ?? 0) / 7 + 1
    }

    var numberedWeekCount: Int { weekCount - (readingWeeksCounted ? 0 : readingWeeks.count) }

    /// Convert a calendar position to the number used by teaching_weeks.
    func weekNumber(for calendarWeek: Int) -> Int? {
        guard calendarWeek > 0, calendarWeek <= weekCount else { return nil }
        guard !readingWeeksCounted else { return calendarWeek }
        guard !readingWeeks.contains(calendarWeek) else { return nil }
        return calendarWeek - readingWeeks.filter { $0 < calendarWeek }.count
    }

    func isTeachingWeek(_ number: Int) -> Bool {
        number > 0 && number <= numberedWeekCount && (!readingWeeksCounted || !readingWeeks.contains(number))
    }

    /// Returns the calendar position, including unnumbered Reading Weeks.
    func week(on date: Date) -> Int? {
        let cal = SchoolCalendar.calendar
        let day = cal.startOfDay(for: date)
        guard day >= start, day <= end, let days = cal.dateComponents([.day], from: start, to: day).day else { return nil }
        return days / 7 + 1
    }

    func date(week: Int, day: Int = 1) -> Date {
        SchoolCalendar.addingDays((week - 1) * 7 + (day + 6) % 7, to: start)
    }

    func isReadingWeek(on date: Date) -> Bool {
        week(on: date).map(readingWeeks.contains) ?? false
    }

    func weekLabel(for calendarWeek: Int) -> String {
        guard let number = weekNumber(for: calendarWeek) else { return "Reading Week" }
        return "第 \(number) 周" + (readingWeeks.contains(calendarWeek) ? "（Reading Week）" : "")
    }

    func status(on date: Date) -> String {
        if let week = week(on: date) { return weekLabel(for: week) }
        return date < start ? "尚未开学" : "学期已结束"
    }
}

/// Shared by the app and WidgetKit, including the pre-semester response format.
nonisolated struct CourseSchedule: Decodable, Equatable {
    let semester: Semester?
    let courses: [Course]
    let supportsSemester: Bool
    let supportsReadingWeekNumbering: Bool
    var teachingEnabled: Bool?

    enum CodingKeys: String, CodingKey {
        case success, semester, courses
        case supportsReadingWeekNumbering = "supports_reading_week_numbering"
        case teachingEnabled = "teaching_enabled"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Bool.self, forKey: .success) else {
            throw DecodingError.dataCorruptedError(forKey: .success, in: c, debugDescription: "加载课表失败")
        }
        supportsSemester = c.contains(.semester)
        supportsReadingWeekNumbering = try c.decodeIfPresent(Bool.self, forKey: .supportsReadingWeekNumbering) ?? false
        teachingEnabled = try c.decodeIfPresent(Bool.self, forKey: .teachingEnabled)
        semester = try c.decodeIfPresent(Semester.self, forKey: .semester)
        courses = try c.decode([Course].self, forKey: .courses)
    }

    func courses(inWeek calendarWeek: Int?) -> [Course] {
        let number: Int?
        if let semester {
            guard let calendarWeek, !semester.readingWeeks.contains(calendarWeek),
                  let week = semester.weekNumber(for: calendarWeek) else { return [] }
            number = week
        } else {
            number = calendarWeek
        }
        return courses.filter { course in
            guard course.isActive else { return false }
            if let id = course.semesterID, id != semester?.id { return false }
            guard let selected = course.teachingWeeks else { return true }
            return number.map(selected.contains) ?? false
        }
    }

    // The management grid uses courses(inWeek:) even when reminders are disabled.
    func courses(on date: Date) -> [Course] {
        guard teachingEnabled != false else { return [] }
        let day = SchoolCalendar.calendar.component(.weekday, from: date) - 1
        return courses(inWeek: semester?.week(on: date))
            .filter { $0.day == day }
            .sorted { $0.startTime < $1.startTime }
    }
}
