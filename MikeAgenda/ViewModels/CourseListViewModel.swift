import Foundation
import Combine
import WidgetKit

/// One schedule for the signed-in account. A write invalidates earlier in-flight reads.
@MainActor
final class CourseListViewModel: ObservableObject {
    static let shared = CourseListViewModel()

    @Published private(set) var schedule: CourseSchedule?
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String?
    private var generation = 0

    var courses: [Course] { schedule?.courses ?? [] }
    var semester: Semester? { schedule?.semester }

    func load() async {
        guard SessionService.shared.isAuthenticated else { return }
        generation += 1
        let request = generation
        isLoading = true
        defer { if request == generation { isLoading = false } }
        do {
            let next = try await APIClient.shared.getCourseSchedule()
            guard request == generation else { return }
            apply(next)
        } catch {
            guard request == generation, !Task.isCancelled else { return }
            loadError = error.localizedDescription
        }
    }

    func save(_ course: Course, revision: Int, confirmation: ScheduleConfirmation?) async throws {
        try await update {
            try await APIClient.shared.addOrUpdateCourse(course, revision: revision, confirmation: confirmation)
        }
    }

    func save(_ semester: Semester, revision: Int, confirmation: ScheduleConfirmation?) async throws {
        try await update {
            try await APIClient.shared.saveSemester(semester, revision: revision, confirmation: confirmation)
        }
    }

    func delete(_ course: Course) async throws {
        let revision = semester?.revision ?? 0
        do {
            try await update { try await APIClient.shared.deleteCourse(course, revision: revision) }
        } catch {
            if error is ScheduleConfirmation { await load() }
            throw error
        }
    }

    private func update(_ operation: () async throws -> CourseSchedule) async throws {
        let session = SessionService.shared.session
        let next = try await operation()
        guard session == SessionService.shared.session else { throw APIError.unauthorized }
        generation += 1
        isLoading = false
        apply(next)
    }

    func refreshFromWidget() async {
        await load()
        reloadWidget()
    }

    func setTeaching(_ enabled: Bool, forceReload: Bool = false) {
        if forceReload { generation += 1; isLoading = false }
        if var current = schedule, current.teachingEnabled != enabled {
            current.teachingEnabled = enabled
            apply(current)
        } else if forceReload {
            if !enabled { CourseActivityService.shared.stop() }
            reloadWidget()
        }
    }

    private func apply(_ next: CourseSchedule) {
        if let enabled = next.teachingEnabled { SettingsService.shared.receivedTeachingStatus(enabled) }
        loadError = nil
        if schedule != next {
            schedule = next
            // Changes may also come from the web client when the app returns to the foreground.
            reloadWidget()
        }
        CourseActivityService.shared.update(next)
    }

    func clear() {
        generation += 1
        SettingsService.shared.clearTeaching()
        schedule = nil
        isLoading = false
        loadError = nil
        CourseActivityService.shared.stop()
        reloadWidget()
    }

    private func reloadWidget() {
        #if !targetEnvironment(macCatalyst)
        WidgetCenter.shared.reloadTimelines(ofKind: "CourseScheduleWidget")
        #endif
    }
}
