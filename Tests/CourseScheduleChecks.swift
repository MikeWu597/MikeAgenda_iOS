// Run with "swiftc Shared/Course.swift Shared/CourseSchedule.swift Tests/CourseScheduleChecks.swift -o /tmp/check-schedule".
import Foundation

@main
struct CourseScheduleChecks {
    static func main() throws {
        func date(_ value: String) -> Date { SchoolCalendar.date(value)! }
        func schedule(_ json: String) throws -> CourseSchedule {
            try JSONDecoder().decode(CourseSchedule.self, from: Data(json.utf8))
        }

        let draft = Semester(name: "跨年", firstWeek: date("2026-12-27"), lastWeek: date("2027-01-13"))
        precondition(draft.start == date("2026-12-21") && draft.end == date("2027-01-17"))
        precondition(draft.weekCount == 4 && draft.week(on: date("2027-01-01")) == 2)
        precondition(draft.week(on: date("2026-12-20")) == nil && draft.week(on: date("2027-01-18")) == nil)
        precondition(draft.week(on: date("2027-01-17").addingTimeInterval(86399)) == 4)
        precondition(draft.date(week: 1, day: 0) == date("2026-12-27"))
        precondition(SchoolCalendar.date("2026-02-29") == nil)
        precondition(SchoolCalendar.date("2028-02-29") != nil)
        let reversed = Semester(name: "", firstWeek: draft.end, lastWeek: draft.start)
        precondition(reversed.weekCount == 0)
        let dst = Semester(name: "DST", firstWeek: date("2026-03-02"), lastWeek: date("2026-11-02"))
        for week in 1...dst.weekCount {
            for day in 0...6 {
                let civilDate = dst.date(week: week, day: day)
                precondition(dst.week(on: civilDate) == week)
                precondition(SchoolCalendar.calendar.component(.weekday, from: civilDate) == day + 1)
            }
        }

        let snapshot = """
        {"success":true,"semester":{"id":1,"name":"跨年","start_date":"2026-12-21","end_date":"2027-01-17",
        "reading_weeks":[2,4],"revision":5},"courses":[
          {"id":1,"course_code":"M","day":1,"is_active":1,"semester_id":1,"start_time":"12:00","teaching_weeks":null},
          {"id":"2","course_code":"ODD","day":"1","is_active":true,"semester_id":1,"start_time":"08:15","teaching_weeks":[1,3]},
          {"id":3,"course_code":"EVEN","day":1,"is_active":"1","teaching_weeks":[2,4]},
          {"id":4,"course_code":"LAB","day":0,"is_active":true,"teaching_weeks":[1,2,4]},
          {"id":5,"course_code":"OFF","day":1,"is_active":0},
          {"id":6,"course_code":"OTHER","day":1,"is_active":1,"semester_id":2}
        ]}
        """
        let plan = try schedule(snapshot)
        precondition(plan.supportsSemester && plan.courses.count == 6)
        precondition(!plan.supportsReadingWeekNumbering)
        precondition(plan.semester?.readingWeeks == [2, 4])
        precondition(plan.semester?.readingWeeksCounted == true && plan.semester?.numberedWeekCount == 4)
        precondition(plan.semester?.weekNumber(for: 2) == 2 && plan.semester?.isTeachingWeek(2) == false)
        precondition(plan.semester?.isReadingWeek(on: date("2027-01-02")) == true)
        precondition(plan.courses(inWeek: nil).isEmpty && plan.courses(inWeek: 0).isEmpty)
        precondition(plan.courses(inWeek: 2).isEmpty && plan.courses(inWeek: 4).isEmpty)
        precondition(plan.courses(inWeek: 5).isEmpty)
        precondition(plan.courses(on: date("2026-12-21")).map(\.id) == [2, 1])
        precondition(plan.courses(on: date("2026-12-27")).map(\.id) == [4])
        precondition(plan.courses(on: date("2026-12-28")).isEmpty)
        precondition(plan.courses(on: date("2027-01-03")).isEmpty)
        precondition(plan.courses(on: date("2027-01-04")).map(\.id) == [2, 1])
        precondition(plan.courses(on: date("2027-01-10")).isEmpty)
        precondition(plan.courses(on: date("2027-01-18")).isEmpty)
        let shifted = try schedule(snapshot.replacingOccurrences(of: #""revision":5"#, with: #""revision":5,"reading_weeks_counted":false"#))
        let term = shifted.semester!
        precondition(!term.readingWeeksCounted && term.numberedWeekCount == 2 && term.weekCount == 4)
        precondition(term.status(on: date("2027-01-01")) == "Reading Week")
        precondition(term.status(on: date("2027-01-04")) == "第 2 周")
        precondition(shifted.courses(on: date("2026-12-28")).isEmpty)
        precondition(shifted.courses(on: date("2027-01-03")).isEmpty)
        precondition(shifted.courses(on: date("2027-01-04")).map(\.id) == [3, 1])
        precondition(shifted.courses(on: date("2027-01-10")).map(\.id) == [4])
        precondition(shifted.courses(on: date("2027-01-11")).isEmpty)
        precondition(shifted.courses(on: date("2027-01-18")).isEmpty)
        precondition(shifted.courses == plan.courses)
        for counted in [true, false] {
            for mask in 0..<16 {
                let slots = 1...4
                let breaks = Set(slots.filter { mask & (1 << ($0 - 1)) != 0 })
                let preview = Semester(name: "Test", firstWeek: term.start, lastWeek: term.end,
                                       readingWeeks: breaks, readingWeeksCounted: counted)
                var number = 0
                var teaching = [Int]()
                for position in slots {
                    let paused = breaks.contains(position)
                    if counted || !paused { number += 1 }
                    if !paused { teaching.append(number) }
                    precondition(preview.weekNumber(for: position) == (paused && !counted ? nil : number))
                    precondition(preview.week(on: preview.date(week: position)) == position)
                    precondition(preview.isReadingWeek(on: preview.date(week: position, day: 0)) == paused)
                }
                precondition(preview.numberedWeekCount == number)
                precondition(slots.filter(preview.isTeachingWeek) == teaching)
            }
        }
        let restored = try schedule(snapshot.replacingOccurrences(of: "\"reading_weeks\":[2,4],", with: ""))
        precondition(restored.courses == plan.courses)
        precondition(restored.courses(on: date("2027-01-03")).map(\.id) == [4])
        precondition(Set(restored.courses(inWeek: 4).map(\.id)) == [1, 3, 4])

        let old = try schedule(#"{"success":true,"courses":[{"id":7,"day":0,"course_code":"SUN","is_active":1}]}"#)
        precondition(!old.supportsSemester && old.courses(on: date("2027-01-17")).map(\.id) == [7])
        let empty = try schedule(#"{"success":true,"semester":null,"courses":[]}"#)
        precondition(empty.supportsSemester && empty.semester == nil && empty.courses(inWeek: nil).isEmpty)
        let fresh = try schedule(#"{"success":true,"supports_reading_week_numbering":true,"semester":null,"courses":[]}"#)
        precondition(fresh.supportsReadingWeekNumbering && fresh.semester == nil)
        precondition(Course.minutes("09:05") == 545 && Course.minutes("24:00") == nil)
        precondition(Course.weekSummary([7, 2, 1, 1, 3, 5]) == "第 1–3、5、7 周")
        precondition(Course.weekSummary([1, 3, 5]) == "第 1–5 周（单周）")
        print("Course schedule checks passed in \(TimeZone.current.identifier)")
    }
}
