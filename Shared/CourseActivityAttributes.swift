#if !targetEnvironment(macCatalyst)
import ActivityKit
import Foundation

nonisolated struct CourseActivityAttributes: ActivityAttributes {
    public nonisolated struct ContentState: Codable, Hashable {
        var courseCode: String
        var courseName: String
        var venue: String
        var startTime: String
        var endTime: String
    }
}
#endif
