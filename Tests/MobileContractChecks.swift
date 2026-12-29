import Foundation
import CoreLocation

@main struct MobileContractChecks {
    @MainActor static func main() async throws {
        let latest = LatestRead()
        var pending: CheckedContinuation<String, Never>?
        let beforeEdit = Task {
            try await latest.value { await withCheckedContinuation { pending = $0 } }
        }
        while pending == nil { await Task.yield() }
        let fresh = try await latest.value { "new" }
        precondition(fresh == "new")
        pending?.resume(returning: "old")
        do {
            _ = try await beforeEdit.value
            preconditionFailure("A late response replaced the new list")
        } catch is CancellationError {}
        do {
            _ = try await latest.value { latest.invalidate(); return 1 }
            preconditionFailure("A successful edit must invalidate older reads")
        } catch is CancellationError {}

        func decode<T: Decodable>(_ raw: String) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(raw.utf8))
        }
        for (source, expected) in [
            ("#000", "#000000"), ("#fff8", "#FFFFFF88"), ("00AABB", "#00AABB"),
            ("#10203040", "#10203040"), ("rgba(10,20,30,.5)", "#0A141E80"),
            ("rgb(100% 0% 50% / 25%)", "#FF008040"), ("HSL(120 100% 50%)", "#00FF00"),
            ("hsla(0.5turn, 100%, 50%, 0.5)", "#00FFFF80"), ("red", "#FF0000"),
            ("transparent", "#00000000"), ("rebeccapurple", "#663399"),
            ("#abcXYZ", "#409EFF"), ("#116FFFFFFC7FFFFFFDA", "#409EFF"),
            ("rgb(1,2,3)junk", "#409EFF"), ("rgba(0,0,0,NaN)", "#409EFF")
        ] { precondition(AgendaColor(source).hex == expected, source) }
        precondition(AgendaColor(1.091, -0.22, -0.15).hex == "#FF0000")
        precondition(AgendaColor(Double.nan, 1, 1).hex == "#409EFF")
        let projects: [Project] = try decode(#"[{"id":1,"name":"x","color":null},{"id":"2","name":"y","color":"red","description":"abc"}]"#)
        precondition(projects.count == 2 && projects[0].color == "#409eff" && projects[1].description == "abc")
        let broken = try? JSONDecoder().decode(ItemsResponse.self, from: Data(#"{"success":true}"#.utf8))
        precondition(broken == nil)
        let date = SchoolCalendar.date("2026-12-29")!
        let items: [Item] = try decode(#"""
        [{"id":1,"title":"future","planned_time":"2027-02-28T10:30"},
         {"id":"2","title":"late","deadline":"2026-12-06"},
         {"id":3,"title":"A","planned_time":"2026-12-29T10:30","category":"[1,10]"},
         {"id":4,"title":"B","deadline":"2026-12-30","category":["1"]},
         {"id":5,"title":"C","category":[10]}]
        """#)
        precondition(Item.forDashboard(items, on: date).map(\.id) == [4,3,5])
        precondition(items[2].categoryIDs == ["1", "10"] && items[4].categoryIDs == ["10"])
        for value in ["2027-01-23T10:30", "2027-01-23 10:30", "2027-01-23 10:30:00"] {
            precondition(AgendaDate.timestamp(AgendaDate.parse(value)!) == "2027-01-23 10:30:00")
        }
        for value in ["2027-01-23T10:30", "2027-01-23T10:30:12.567Z", "2027-01-23T10:30:12+08:00"] {
            let selected = AgendaDate.parse(value)
            precondition(selected != nil)
            precondition(AgendaDate.edited(value, selection: selected, includeTime: true) == value)
            precondition(AgendaDate.edited(value, selection: nil, includeTime: true) == nil)
        }
        precondition(AgendaDate.edited("old date", selection: nil, includeTime: true) == "old date")
        precondition(AgendaDate.edited("2026-12-30", selection: date, includeTime: false) == "2026-12-29")
        let orphan: Renewal = try decode(#"{"id":2,"category_id":"99","name":"A","expiry_date":"2026-12-30","reminder_days":"1"}"#)
        precondition(orphan.isDue(on: date) && !orphan.isDue(on: SchoolCalendar.addingDays(2, to: date)))
        precondition(RenewalCategory.groups([orphan], categories: []).first?.items == [orphan])
        for (kind, from, expected) in [
            ("monthly", "2026-01-31", "2026-03-31"), ("monthly_last", "2026-01-01", "2026-03-01")
        ] {
            let result = CycleRule(type: kind, day: "31")!.next(after: SchoolCalendar.date(from)!)!
            precondition(SchoolCalendar.iso(result) == expected)
        }
        let friday = CycleRule(raw: #"{"cycle":"weekly","config":{"day":5}}"#)!
        precondition(SchoolCalendar.iso(friday.next(after: SchoolCalendar.date("2027-01-02")!)!) == "2027-01-08")
        let course: CourseSchedule = try decode(#"{"success":true,"teaching_enabled":false,"courses":[{"id":1,"course_code":"","day":2,"is_active":1,"course_revision":3}]}"#)
        precondition(course.courses.count == 1 && course.courses[0].revision == 3)
        precondition(course.courses(inWeek: nil).count == 1 && course.courses(on: date).isEmpty)

        for bad in [NSNull(), -1, "no data", true, Double.nan] as [Any] {
            precondition((try? PortFlowData(["arrival_transit_time": bad])) == nil)
        }
        for (raw, minutes) in [("0",0),("1",1),("59",1),("60",1),("61",2)] {
            let data = try PortFlowData(["arrival_transit_time": raw])
            precondition(data.arrivalMinutes == minutes && data.departureMinutes == nil)
        }
        let camera = AgendaDate.parse("2026-12-29T10:30:00+08:00")!
        func sample(_ seconds: Double) -> CLLocation {
            CLLocation(coordinate: .init(latitude: 22.4, longitude: 114.0), altitude: 1,
                       horizontalAccuracy: 20, verticalAccuracy: 15, timestamp: camera.addingTimeInterval(seconds))
        }
        let metadata = ["{Exif}": ["DateTimeOriginal": "2026:12:29 10:30:00", "OffsetTimeOriginal": "+08:00"]]
        let photo = CheckInCapture(metadata: metadata, samples: [sample(-1), sample(8), sample(180)], confirmedAt: camera.addingTimeInterval(180))
        precondition(photo.time == camera && photo.location?.timestamp == camera.addingTimeInterval(-1))
        let missing = CheckInCapture(metadata: nil, samples: [sample(-600)], confirmedAt: camera)
        precondition(missing.time == camera && missing.location == nil)
        let profile = ConnectionProfile(domain: " https://localhost:8443/agenda/path/?q=1#fragment ", username: "a", password: "x")
        precondition(profile.normalizedBaseURL?.absoluteString == "https://localhost:8443/agenda/path")
        precondition(ConnectionProfile(domain: "ftp://localhost").normalizedBaseURL == nil)
        precondition(ConnectionProfile(domain: "https://localhost:99999").normalizedBaseURL == nil)
        print("Mobile model checks passed for \(TimeZone.current.identifier): color, dates, cycles, unassigned renewals, projects, courses, transit, photos and profile.")
    }
}
