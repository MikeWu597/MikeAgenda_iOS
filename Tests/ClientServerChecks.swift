// Compile separately from the app. The actual Swift client talks only to the
// disposable loopback server in tests/mobileContracts.js --serve. No keychain access.
import Foundation

enum ConnectionProfileStore {
    static var address: URL?
    struct TestProfile { let normalizedBaseURL: URL? }
    static func load() -> TestProfile { TestProfile(normalizedBaseURL: address) }
}

final class SessionService {
    static let shared = SessionService()
    var session: String?
}

final class SettingsService {
    static let shared = SettingsService()
    let refreshInterval: Int? = nil
}

final class CourseListViewModel {
    static let shared = CourseListViewModel()
    var loadError: String?
    func load() async {
        do { _ = try await APIClient.shared.getCourseSchedule(); loadError = nil }
        catch { loadError = error.localizedDescription }
    }
}

@main @MainActor struct ClientServerChecks {
    static func main() async throws {
        guard let url = CommandLine.arguments.dropFirst().first.flatMap(URL.init(string:)),
              url.host == "127.0.0.1", url.scheme == "http", url.port != nil else {
            fatalError("Pass a temporary local test server URL")
        }
        let api = APIClient.shared
        let token = try await api.login(username: "test", password: "test", serverURL: url)
        ConnectionProfileStore.address = url
        SessionService.shared.session = token
        var unauthorized = 0
        api.onUnauthorized = { unauthorized += 1 }
        SessionService.shared.session = "expired"
        let old = Task { try await api.getItems() }
        try await Task.sleep(for: .milliseconds(50))
        SessionService.shared.session = token
        do {
            _ = try await old.value
            preconditionFailure("The old response should have been ignored")
        } catch is CancellationError {}
        precondition(unauthorized == 0)

        try await api.setTeachingStatus(true)
        let enabled = try await api.getTeachingStatus()
        let memory = try await api.getSystemStatus()?.memoryUsage
        let limit = try await api.getImageStorageLimit()
        precondition(enabled && memory != nil && limit > 0)
        let archive = try await api.getFarmArchive()
        let firstData = try await api.getFarmImage(archive.images[0])
        let latest = try await api.getFarmImage()
        let millivolts = try await api.getFarmMillivolts()
        precondition(firstData == latest && archive.total == latest.count && millivolts == 3715)
        try await api.createCategory(name: "A", color: "#00FF00")
        var category = try await api.getCategories()[0]
        category.name = "B"
        try await api.updateCategory(category)
        try await api.createItem(title: "A", description: "info", deadline: nil,
                                 plannedTime: "2027-01-23T10:30", categories: [String(category.id)])
        let item = try await api.getItems()[0]
        precondition(item.categoryIDs == [String(category.id)])
        let planned = AgendaDate.parse(item.plannedTime!)!
        try await api.updateItem(id: item.id, title: "Edited", description: item.description,
                                 deadline: nil, plannedTime: AgendaDate.edited(item.plannedTime, selection: planned, includeTime: true),
                                 categories: item.categoryIDs)
        let dashboard = DashboardViewModel()
        dashboard.selectedDate = SchoolCalendar.date("2028-02-28")!
        let slow = Task { await dashboard.loadAll() }
        try await Task.sleep(for: .milliseconds(60))
        dashboard.selectedDate = SchoolCalendar.date("2028-02-29")!
        await dashboard.loadAll()
        await slow.value
        precondition(dashboard.cycles.first?.name == "20280229" && dashboard.items.count == 1)
        SessionService.shared.session = "offline"
        await dashboard.loadAll()
        precondition(!dashboard.isLoading && dashboard.items.count == 1 && dashboard.cycles.first?.name == "20280229")
        let empty = DashboardViewModel()
        await empty.loadAll()
        precondition(empty.isLoading && !empty.hasItems)
        empty.stopAutoRefresh()
        dashboard.stopAutoRefresh()
        SessionService.shared.session = token
        try await api.markItemAsDone(id: item.id)
        let done = try await api.getDoneItems()[0]
        precondition(done.updatedAt != nil && done.plannedTime == "2027-01-23T10:30")
        try await api.markItemAsUndone(id: item.id)
        try await api.deleteItem(id: item.id)
        try await api.deleteCategory(id: category.id)

        try await api.createRenewalCategory(name: "Books", color: "#FFCCAA", description: "note")
        var group = try await api.getAllRenewalCategories()[0]
        precondition(group.note == "note" && group.color == "#FFCCAA")
        group.name = "Services"
        try await api.updateRenewalCategory(group)
        try await api.createRenewal(name: "Test", description: "info", expiryDate: "2027-01-03", reminderDays: 0, categoryID: group.id)
        let plan = try await api.getAllRenewals()[0]
        precondition(plan.categoryID == group.id && plan.description == "info" && plan.reminderDays == 0)
        try await api.updateRenewal(id: plan.id, name: "Next", description: "more", expiryDate: "2027-01-05",
                                   reminderDays: 10, categoryID: group.id)
        let edited = try await api.getAllRenewals()[0]
        precondition(edited.reminderDays == 10 && edited.expiryDate == "2027-01-05")
        try await api.deleteRenewal(id: plan.id)
        try await api.deleteRenewalCategory(id: group.id)

        try await api.createProject(name: "Test", color: "#f00", description: "Keep")
        var project = try await api.getProjects()[0]
        project.name = "Edited"
        try await api.updateProject(project)
        try await api.participateInProject(projectID: project.id)
        try await api.participateInProject(projectID: project.id)
        let projects = try await api.getProjects(on: Date())
        let records = try await api.getProjectRecords(projectID: project.id)
        precondition(projects[0].participationCount == 2 && projects[0].description == "Keep")
        precondition(ProjectRecord.counts(records)[SchoolCalendar.iso(Date())] == 2)
        try await api.deleteProject(id: project.id)

        try await api.createCycle(name: "Lab", note: "Keep", cycleType: "weekly", config: #"{"day":"1,5"}"#, next: "2027-01-02")
        let cycle = try await api.getCycles()[0]
        let rule = cycle.rule!
        precondition(rule.days == [1,5] && cycle.nextTime == "2027-01-02")
        try await api.updateCycle(id: cycle.id, name: "Lab 2", note: cycle.note!, cycleType: rule.type,
                                  config: rule.config, next: cycle.nextTime!)
        let due = try await api.getTodayCycles(date: "20270102")
        precondition(due.count == 1 && due[0].note == "Keep" && due[0].rule == rule)
        try await api.delayCycleNextDate(id: cycle.id)
        try await api.updateCycleNextTime(id: cycle.id, nexttime: "2027-01-04")
        try await api.deleteCycle(id: cycle.id)

        try await api.createChecklist(name: "L")
        var list = try await api.getChecklists()[0]
        list.name = "Renamed"
        try await api.updateChecklist(list)
        let renamed = try await api.getChecklist(id: list.id)
        precondition(renamed.name == list.name && renamed.orderIndex == list.orderIndex)
        try await api.createChecklistItem(checklistID: list.id, name: "X")
        let child = try await api.getChecklist(id: list.id).items![0]
        try await api.updateChecklistItemStatus(id: child.id!, checked: true)
        let original = try await api.getChecklists()[0].items!
        var newItems = original + [ChecklistItem(name: "B")]
        newItems[0].name = "A"
        let result = try await api.saveChecklistItems(id: list.id, original: original, items: newItems)
        precondition(result.items![0].checked && result.items![0].id == child.id && result.items!.count == 2)
        try await api.deleteChecklist(id: list.id)

        let term = Semester(name: "Fall", firstWeek: SchoolCalendar.date("2026-09-07")!,
                            lastWeek: SchoolCalendar.date("2026-10-04")!, readingWeeks: [2])
        let initial = try await api.saveSemester(term, revision: 0, confirmation: nil)
        precondition(initial.supportsReadingWeekNumbering && initial.semester?.readingWeeksCounted == true)
        let revision = initial.semester!.revision
        var draft = Course(courseCode: "A", courseName: "Lab", courseColor: "rgba(10,20,30,0.5)", venue: "Library",
                           instructorName: "Name", day: 1, startTime: "09:00", endTime: "10:00",
                           isActive: true, teachingWeeks: [1,2])
        let added = try await api.addOrUpdateCourse(draft, revision: revision, confirmation: nil)
        let first = added.courses[0]
        precondition(first.revision == 1 && first.instructorName == "Name")
        draft.courseCode = "B"
        draft.teachingWeeks = [2,3]
        _ = try await api.addOrUpdateCourse(draft, revision: revision, confirmation: nil)
        let changed = Semester(name: "Fall", firstWeek: term.start, lastWeek: term.end,
                               readingWeeks: [2], readingWeeksCounted: false)
        do {
            _ = try await api.saveSemester(changed, revision: revision, confirmation: nil)
            preconditionFailure("Expected conflict when week 2 moves past the break")
        } catch let approval as ScheduleConfirmation {
            precondition(approval.code == .conflict && approval.confirmationID != nil)
            let ok = try await api.saveSemester(changed, revision: revision, confirmation: approval)
            precondition(ok.semester?.readingWeeksCounted == false && ok.semester?.numberedWeekCount == 3)
            precondition(ok.courses(inWeek: 2).isEmpty && ok.courses(inWeek: 3).count == 2)
            precondition(ok.courses(on: SchoolCalendar.date("2026-09-21")!).count == 2)
            let reloaded = try await api.getCourseSchedule()
            precondition(reloaded.semester == ok.semester && reloaded.courses == ok.courses)
            let reset = try await api.saveSemester(term, revision: reloaded.semester!.revision, confirmation: nil)
            precondition(reset.courses(inWeek: 3).count == 1 && reset.semester?.readingWeeksCounted == true)
            let resumed = Semester(name: term.name, firstWeek: term.start, lastWeek: term.end)
            do {
                _ = try await api.saveSemester(resumed, revision: reset.semester!.revision, confirmation: nil)
                preconditionFailure("Expected conflict when removing a reading week")
            } catch let notice as ScheduleConfirmation {
                precondition(notice.code == .conflict)
                let restored = try await api.saveSemester(resumed, revision: reset.semester!.revision, confirmation: notice)
                precondition(restored.courses(inWeek: 2).count == 2)
            }
        }
        try await api.setTeachingStatus(false)
        let hidden = try await api.getCourseSchedule()
        precondition(hidden.teachingEnabled == false && hidden.courses.count == 2 && hidden.courses(on: term.start).isEmpty)
        _ = try await api.deleteCourse(first, revision: hidden.semester!.revision)
        let mtr = try await api.fetchMTRToAustin()
        precondition(mtr.minutes == "1")
        SessionService.shared.session = "invalid"
        do { _ = try await api.getItems(); preconditionFailure() } catch APIError.unauthorized {}
        precondition(unauthorized == 1)
        print("Swift client ↔ SQLite/Express checks passed, including late 401, optional fields and reading-week confirmation.")
    }
}
