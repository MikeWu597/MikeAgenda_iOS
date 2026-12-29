import Foundation
#if !targetEnvironment(macCatalyst)
import ActivityKit
#endif

final class CourseActivityService {
    static let shared = CourseActivityService()

    private var courseTimer: Timer?

    private init() {}

    func update(_ schedule: CourseSchedule) {
        #if !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
        let now = Date()
        let today = schedule.courses(on: now).filter { ($0.endDate(on: now) ?? now) > now }
        applyCourseActivity(today, now: now)
        #endif
    }

    func stop() {
        courseTimer?.invalidate()
        courseTimer = nil
        #if !targetEnvironment(macCatalyst)
        endAllActivities()
        #endif
    }

    #if !targetEnvironment(macCatalyst)
    private func applyCourseActivity(_ courses: [Course], now: Date) {
        courseTimer?.invalidate()
        courseTimer = nil

        guard let current = courses.first, let endDate = current.endDate(on: now),
              ActivityAuthorizationInfo().areActivitiesEnabled else {
            endAllActivities()
            return
        }

        let state = CourseActivityAttributes.ContentState(
            courseCode: current.courseCode,
            courseName: current.courseName,
            venue: current.venue ?? "",
            startTime: current.startTime,
            endTime: current.endTime
        )

        let existingActivities = Activity<CourseActivityAttributes>.activities
        if let existing = existingActivities.first {
            Task {
                await existing.update(ActivityContent(state: state, staleDate: endDate))
            }
        } else {
            let attributes = CourseActivityAttributes()
            let content = ActivityContent(state: state, staleDate: endDate)
            do {
                _ = try Activity.request(attributes: attributes, content: content)
            } catch {
                print("Failed to start course activity: \(error)")
            }
        }

        courseTimer = Timer.scheduledTimer(withTimeInterval: max(1, endDate.timeIntervalSinceNow), repeats: false) { _ in
            Task { @MainActor in
                guard let schedule = CourseListViewModel.shared.schedule else { return }
                CourseActivityService.shared.update(schedule)
            }
        }
    }

    private func endAllActivities() {
        courseTimer?.invalidate()
        courseTimer = nil
        for activity in Activity<CourseActivityAttributes>.activities {
            Task {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
    #endif
}
