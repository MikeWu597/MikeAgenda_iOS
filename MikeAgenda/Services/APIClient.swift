import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case invalidResponse
    case unauthorized
    case serverError(String)
    case decodingError(Error)
    case networkError(Error)
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的服务器地址"
        case .invalidResponse: return "服务器响应异常"
        case .unauthorized: return "登录已过期，请重新登录"
        case .serverError(let msg): return msg
        case .decodingError: return "数据解析失败"
        case .networkError(let err): return err.localizedDescription
        case .notConfigured: return "请先配置服务器连接"
        }
    }
}

struct ScheduleConfirmation: Decodable, LocalizedError {
    enum Reason: String, Decodable {
        case trim = "TRIM_WEEKS"
        case conflict = "COURSE_CONFLICT"
        case changed = "SEMESTER_CHANGED"
        case courseChanged = "COURSE_CHANGED"
    }
    enum CodingKeys: String, CodingKey {
        case code, message
        case confirmationID = "confirmation_id"
    }
    let confirmationID: String?
    let code: Reason
    let message: String
    var errorDescription: String? { message }
}

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    private let encoder = JSONEncoder()
    private let decoder: JSONDecoder = { let d = JSONDecoder(); return d }()

    var onUnauthorized: (() -> Void)?

    private var baseURL: URL? { ConnectionProfileStore.load().normalizedBaseURL }
    private var sessionToken: String? { SessionService.shared.session }

    // MARK: - Auth

    func login(username: String, password: String, serverURL: URL? = nil) async throws -> String {
        guard let baseURL = serverURL ?? self.baseURL else { throw APIError.notConfigured }
        let url = baseURL.appendingPathComponent("login")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(["username": username, "password": password])
        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
        let result = try decoder.decode(LoginResponse.self, from: data)
        guard result.success, let session = result.session, !session.isEmpty else {
            throw APIError.serverError(result.message ?? "登录失败")
        }
        return session
    }

    // MARK: - Items

    func getItems() async throws -> [Item] {
        let data = try await get("/api/getItems")
        return (try decoder.decode(ItemsResponse.self, from: data)).items
    }

    func getDoneItems() async throws -> [Item] {
        let data = try await get("/api/getDoneItems")
        return (try decoder.decode(DoneItemsResponse.self, from: data)).items
    }

    func createItem(title: String, description: String?, deadline: String?, plannedTime: String?, categories: [String]) async throws {
        var body: [String: Any] = ["title": title, "category": categories]
        if let description { body["description"] = description }
        if let deadline { body["deadline"] = deadline }
        if let plannedTime { body["plannedTime"] = plannedTime }
        try await post("/api/createItem", body: body)
    }

    func updateItem(id: Int, title: String, description: String?, deadline: String?, plannedTime: String?, categories: [String]) async throws {
        var body: [String: Any] = ["id": id, "title": title, "category": categories]
        if let description { body["description"] = description }
        if let deadline { body["deadline"] = deadline }
        if let plannedTime { body["planned_time"] = plannedTime }
        try await post("/api/updateItem", body: body)
    }

    func markItemAsDone(id: Int) async throws { try await post("/api/markItemAsDone", body: ["id": id]) }
    func markItemAsUndone(id: Int) async throws { try await post("/api/markItemAsUndone", body: ["id": id]) }
    func deleteItem(id: Int) async throws { try await post("/api/deleteItem", body: ["id": id]) }

    // MARK: - Categories

    func getCategories() async throws -> [Category] {
        let data = try await post("/api/getCategories", body: [:])
        return (try decoder.decode(CategoriesResponse.self, from: data)).categories
    }

    func createCategory(name: String, color: String, note: String = "") async throws {
        try await post("/api/createCategory", body: ["name": name, "color": color, "note": note])
    }

    func updateCategory(_ category: Category) async throws {
        try await put("/api/updateCategory/\(category.id)", body: [
            "name": category.name, "color": category.color, "note": category.note ?? ""
        ])
    }

    func deleteCategory(id: Int) async throws { try await post("/api/deleteCategory", body: ["id": id]) }

    // MARK: - Projects

    func getProjects(on date: Date? = nil) async throws -> [Project] {
        var params: [URLQueryItem] = []
        if let date, let interval = SchoolCalendar.calendar.dateInterval(of: .day, for: date) {
            params = [URLQueryItem(name: "start", value: String(Int(interval.start.timeIntervalSince1970))),
                      URLQueryItem(name: "end", value: String(Int(interval.end.timeIntervalSince1970)))]
        }
        let data = try await send("GET", "/api/getProjects", query: params)
        return try decoder.decode(ProjectsResponse.self, from: data).projects
    }

    func updateProject(_ project: Project) async throws {
        try await put("/api/updateProject/\(project.id)", body: [
            "name": project.name, "description": project.description ?? "", "color": project.color
        ])
    }

    func createProject(name: String, color: String, description: String = "") async throws {
        try await post("/api/createProject", body: ["name": name, "color": color, "description": description])
    }

    func getProjectRecords(projectID: Int) async throws -> [ProjectRecord] {
        let data = try await get("/api/getProjectRecords/\(projectID)")
        return (try decoder.decode(ProjectRecordsResponse.self, from: data)).records
    }

    func participateInProject(projectID: Int) async throws {
        try await post("/api/participateInProject", body: ["projectId": projectID])
    }

    func deleteProject(id: Int) async throws {
        try await delete("/api/deleteProject/\(id)")
    }

    // MARK: - Courses

    func getCourseSchedule() async throws -> CourseSchedule {
        let data = try await get("/api/getCourses")
        var result = try decoder.decode(CourseSchedule.self, from: data)
        if result.teachingEnabled == nil {
            result.teachingEnabled = (try? await getTeachingStatus()) ?? false
        }
        return result
    }

    func saveSemester(_ semester: Semester, revision: Int, confirmation: ScheduleConfirmation?) async throws -> CourseSchedule {
        var body: [String: Any] = [
            "name": semester.name, "start_date": SchoolCalendar.iso(semester.start),
            "end_date": SchoolCalendar.iso(semester.end), "semester_revision": revision,
            "reading_weeks": semester.readingWeeks.sorted(),
            "reading_weeks_counted": semester.readingWeeksCounted,
            "confirm_trim": confirmation?.code == .trim,
            "allow_conflict": confirmation?.code == .conflict
        ]
        body["confirmation_id"] = confirmation?.confirmationID
        return try await updateSchedule("/api/setSemester", body: body)
    }

    func addOrUpdateCourse(_ course: Course, revision: Int, confirmation: ScheduleConfirmation?) async throws -> CourseSchedule {
        var body: [String: Any] = [
            "course_code": course.courseCode,
            "course_name": course.courseName,
            "day": course.day,
            "start_time": course.startTime,
            "end_time": course.endTime,
            "is_active": course.isActive,
            "venue": course.venue ?? "",
            "course_color": course.courseColor ?? "#409eff",
            "instructor_name": course.instructorName,
            "semester_revision": revision,
            "allow_conflict": confirmation?.code == .conflict
        ]
        body["confirmation_id"] = confirmation?.confirmationID
        body["course_revision"] = course.revision
        if course.id > 0 { body["id"] = course.id }
        if let id = course.semesterID { body["semester_id"] = id }
        if let weeks = course.teachingWeeks {
            body["teaching_weeks"] = weeks
        } else {
            body["teaching_weeks"] = NSNull()
        }
        return try await updateSchedule("/api/addOrUpdateCourse", body: body)
    }

    func deleteCourse(_ course: Course, revision: Int) async throws -> CourseSchedule {
        var body: [String: Any] = ["id": course.id, "semester_revision": revision]
        body["course_revision"] = course.revision
        return try await updateSchedule("/api/deleteCourse", body: body)
    }

    private func updateSchedule(_ path: String, body: [String: Any]) async throws -> CourseSchedule {
        let data = try await post(path, body: body)
        let response = try decoder.decode(SimpleResponse.self, from: data)
        guard response.success else { throw APIError.serverError(response.message ?? "课表更新失败") }
        // Legacy course writes returned only an acknowledgement.
        if var snapshot = try? decoder.decode(CourseSchedule.self, from: data) {
            if snapshot.teachingEnabled == nil { snapshot.teachingEnabled = (try? await getTeachingStatus()) ?? false }
            return snapshot
        }
        return try await getCourseSchedule()
    }

    // MARK: - Cycles

    func getCycles() async throws -> [Cycle] {
        let data = try await get("/api/getCycles")
        return (try decoder.decode(CyclesResponse.self, from: data)).cycles
    }

    func getTodayCycles(date: String) async throws -> [Cycle] {
        let data = try await post("/api/getTodayCycles", body: ["date": date])
        return (try decoder.decode(CyclesResponse.self, from: data)).cycles
    }

    func createCycle(name: String, note: String, cycleType: String, config: String, next: String) async throws {
        try await post("/api/createCycle", body: [
            "name": name, "note": note, "cycle": cycleType, "config": config, "next": next
        ])
    }

    func updateCycle(id: Int, name: String, note: String, cycleType: String, config: String, next: String) async throws {
        try await post("/api/updateCycle", body: [
            "id": id, "name": name, "note": note, "cycle": cycleType, "config": config, "next": next
        ])
    }

    func deleteCycle(id: Int) async throws { try await post("/api/deleteCycle", body: ["id": String(id)]) }

    func updateCycleNextTime(id: Int, nexttime: String) async throws {
        try await post("/api/updateCycleNextTime", body: ["id": String(id), "nexttime": nexttime])
    }

    func delayCycleNextDate(id: Int) async throws {
        try await post("/api/delayCycleNextDate", body: ["id": String(id)])
    }

    // MARK: - Renewals

    func getAllRenewals() async throws -> [Renewal] {
        let data = try await post("/api/getAllRenewals", body: [:])
        return (try decoder.decode(RenewalsResponse.self, from: data)).data
    }

    func createRenewal(name: String, description: String, expiryDate: String, reminderDays: Int, categoryID: Int) async throws {
        guard categoryID > 0, Renewal.reminderRange.contains(reminderDays) else { throw APIError.invalidResponse }
        try await post("/api/createRenewals", body: [
            "name": name, "description": description,
            "expiryDate": expiryDate, "reminderDays": reminderDays, "categoryId": String(categoryID)
        ])
    }

    func updateRenewal(id: Int, name: String, description: String, expiryDate: String, reminderDays: Int, categoryID: Int) async throws {
        guard categoryID > 0, Renewal.reminderRange.contains(reminderDays) else { throw APIError.invalidResponse }
        try await put("/api/updateRenewals/\(id)", body: [
            "name": name, "description": description,
            "expiryDate": expiryDate, "reminderDays": String(reminderDays), "categoryId": String(categoryID)
        ])
    }

    func deleteRenewal(id: Int) async throws {
        try await delete("/api/deleteRenewals/\(id)")
    }

    func getAllRenewalCategories() async throws -> [RenewalCategory] {
        let data = try await post("/api/getAllRenewalCategories", body: [:])
        return try decoder.decode(RenewalCategoriesResponse.self, from: data).data
    }

    func updateRenewalCategory(_ category: RenewalCategory) async throws {
        try await put("/api/updateRenewalCategories/\(category.id)", body: [
            "name": category.name, "color": category.color, "description": category.note ?? ""
        ])
    }

    func createRenewalCategory(name: String, color: String = "#409eff", description: String = "") async throws {
        try await post("/api/createRenewalCategories", body: [
            "name": name, "color": color, "description": description
        ])
    }

    func deleteRenewalCategory(id: Int) async throws {
        try await post("/api/deleteRenewalCategories/\(id)", body: [:])
    }

    // MARK: - Settings

    func getTeachingStatus() async throws -> Bool {
        let data = try await get("/api/getTeachingStatus")
        let result = try decoder.decode(TeachingStatusResponse.self, from: data)
        guard result.success, let flag = result.teaching, flag == "0" || flag == "1" else { throw APIError.invalidResponse }
        return flag == "1"
    }

    func setTeachingStatus(_ enabled: Bool) async throws {
        try await post("/api/setTeachingStatus", body: ["teaching": enabled ? "1" : "0"])
    }

    func getImageStorageLimit() async throws -> Int {
        let data = try await get("/api/getImageStorageLimit")
        let result = try decoder.decode(ImageLimitResponse.self, from: data)
        guard result.success, result.limit > 0 else { throw APIError.invalidResponse }
        return result.limit
    }

    func setImageStorageLimit(bytes: Int) async throws {
        guard bytes > 0 else { throw APIError.invalidResponse }
        try await post("/api/setImageStorageLimit", body: ["limit": bytes])
    }

    func getSystemStatus() async throws -> SystemStatusData? {
        let data = try await get("/api/getSystemStatus")
        return try decoder.decode(SystemStatusResponse.self, from: data).status
    }

    // MARK: - Checklists

    func getChecklists() async throws -> [Checklist] {
        let data = try await get("/api/getChecklists")
        return try decoder.decode(ChecklistsResponse.self, from: data).checklists
    }

    func getChecklist(id: Int) async throws -> Checklist {
        let data = try await get("/api/getChecklist/\(id)")
        return try decoder.decode(ChecklistResponse.self, from: data).checklist
    }

    func saveChecklistItems(id: Int, original: [ChecklistItem], items: [ChecklistItem]) async throws -> Checklist {
        let payload = try encoder.encode(["original": original, "items": items])
        guard let body = try JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
            throw APIError.invalidResponse
        }
        let data = try await send("PUT", "/api/saveChecklistItems/\(id)", body: body)
        return try decoder.decode(ChecklistResponse.self, from: data).checklist
    }

    func createChecklist(name: String) async throws {
        try await post("/api/createChecklist", body: ["name": name, "orderIndex": 0])
    }

    func updateChecklist(_ list: Checklist) async throws {
        try await put("/api/updateChecklist/\(list.id)", body: ["name": list.name, "orderIndex": list.orderIndex])
    }

    func deleteChecklist(id: Int) async throws { try await delete("/api/deleteChecklist/\(id)") }

    func createChecklistItem(checklistID: Int, name: String) async throws {
        try await post("/api/createChecklistItem", body: ["checklistId": checklistID, "name": name, "orderIndex": 0])
    }

    func updateChecklistItemStatus(id: Int, checked: Bool) async throws {
        try await post("/api/updateChecklistItemStatus", body: ["id": id, "checked": checked])
    }

    func deleteChecklistItem(id: Int) async throws { try await delete("/api/deleteChecklistItem/\(id)") }

    // MARK: - Farm (the server uses a separate envelope and plain-text millivolts)

    func getFarmArchive() async throws -> FarmArchive {
        let data = try await get("/farm/images")
        let archive = try decoder.decode(FarmArchive.self, from: data)
        guard archive.ok, archive.total >= 0 else { throw APIError.invalidResponse }
        return archive
    }

    func getFarmImage(_ entry: FarmArchive.Image? = nil) async throws -> Data {
        let path: String
        if let entry {
            guard entry.name.range(of: #"^[0-9_-]+\.(?:jpe?g|png)$"#, options: [.regularExpression, .caseInsensitive]) != nil
            else { throw APIError.invalidURL }
            path = "/farm/images/\(entry.name)"
        } else {
            path = "/farm/latest.png"
        }
        let data = try await get(path)
        guard data.starts(with: [0xff, 0xd8, 0xff]) || data.starts(with: [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10])
        else { throw APIError.invalidResponse }
        return data
    }

    func getFarmMillivolts() async throws -> Int {
        let data = try await get("/farm/latest.txt")
        let raw = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(raw), (1...999999).contains(value) else { throw APIError.invalidResponse }
        return value
    }

    // MARK: - MTR

    func fetchMTRToAustin() async throws -> MTRTrainStatus {
        let data = try await get("/mtr/next-train-to-aus")
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["status"] as? String, status == "success",
              let inner = json["data"] as? [String: Any],
              let timeUntil = inner["timeUntilDeparture"] else {
            throw APIError.decodingError(NSError(domain: "", code: 0))
        }
        guard let seconds = Double(String(describing: timeUntil)), seconds >= 0,
              let rounded = Int(exactly: (seconds / 60).rounded()),
              let depart = inner["departHungHom"] as? String,
              let arrive = inner["actualArrivalAtAustin"] as? String else { throw APIError.invalidResponse }
        let minutes = String(rounded)
        return MTRTrainStatus(minutes: minutes, departTime: depart, arriveTime: arrive)
    }

    // MARK: - Helpers

    private func get(_ path: String) async throws -> Data {
        try await send("GET", path)
    }

    private func delete(_ path: String) async throws {
        _ = try await send("DELETE", path)
    }

    private func put(_ path: String, body: [String: Any]) async throws {
        _ = try await send("PUT", path, body: body)
    }

    @discardableResult
    private func post(_ path: String, body: [String: Any]) async throws -> Data {
        try await send("POST", path, body: body)
    }

    private func send(_ method: String, _ path: String, body: [String: Any] = [:], query: [URLQueryItem] = []) async throws -> Data {
        guard let baseURL else { throw APIError.notConfigured }
        guard let token = sessionToken, !token.isEmpty else { throw APIError.unauthorized }
        let endpoint = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: query.isEmpty ? endpoint : endpoint.appending(queryItems: query))
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(token, forHTTPHeaderField: "session")
        request.setValue("session=\(token)", forHTTPHeaderField: "Cookie")
        if method != "GET" {
            var merged = body
            merged["session"] = token
            request.httpBody = try JSONSerialization.data(withJSONObject: merged)
        }
        let (data, response) = try await session.data(for: request)
        // Neither success nor expiry from an old account may affect the current one.
        guard token == sessionToken, baseURL == self.baseURL else { throw CancellationError() }
        if (response as? HTTPURLResponse)?.statusCode == 409,
           let confirmation = try? decoder.decode(ScheduleConfirmation.self, from: data) {
            throw confirmation
        }
        try validate(response: response, data: data, authenticated: true)
        if path.hasPrefix("/api/") {
            let result = try decoder.decode(SimpleResponse.self, from: data)
            guard result.success else { throw APIError.serverError(result.message ?? "请求失败") }
        }
        return data
    }

    private func validate(response: URLResponse, data: Data, authenticated: Bool = false) throws {
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if httpResponse.statusCode == 401 {
            if authenticated { onUnauthorized?() }
            throw APIError.unauthorized
        }
        if !(200...299).contains(httpResponse.statusCode) {
            let msg = (try? decoder.decode(SimpleResponse.self, from: data))?.message ?? "请求失败"
            throw APIError.serverError(msg)
        }
    }
}
