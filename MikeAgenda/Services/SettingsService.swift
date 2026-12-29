import SwiftUI
import Combine

final class SettingsService: ObservableObject {
    static let shared = SettingsService()

    private let refreshKey = "mikeagenda.refreshInterval"

    @Published var colorMode: String {
        didSet { ConnectionProfileStore.saveColorMode(colorMode) }
    }

    @Published var refreshInterval: Int? {
        didSet {
            if let interval = refreshInterval {
                UserDefaults.standard.set(interval, forKey: refreshKey)
            } else {
                UserDefaults.standard.removeObject(forKey: refreshKey)
            }
        }
    }

    @Published private(set) var isTeaching = false
    @Published private(set) var isSavingTeaching = false
    private var teachingRequest = 0

    var effectiveColorScheme: ColorScheme? {
        switch colorMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private init() {
        colorMode = ConnectionProfileStore.loadColorMode()
        let raw = UserDefaults.standard.object(forKey: refreshKey) as? Int
        refreshInterval = (raw != nil && raw! > 0) ? raw : nil
    }

    func receivedTeachingStatus(_ enabled: Bool) {
        guard !isSavingTeaching else { return }
        teachingRequest += 1
        isTeaching = enabled
    }

    func loadTeachingStatus() async {
        guard !isSavingTeaching else { return }
        let request = teachingRequest
        do {
            let value = try await APIClient.shared.getTeachingStatus()
            guard request == teachingRequest else { return }
            receivedTeachingStatus(value)
            CourseListViewModel.shared.setTeaching(value)
        } catch {
            OperationFeedback.failed(error)
        }
    }

    func saveTeachingStatus(_ enabled: Bool) {
        guard !isSavingTeaching, isTeaching != enabled else { return }
        let previous = isTeaching
        teachingRequest += 1
        let request = teachingRequest
        isSavingTeaching = true
        isTeaching = enabled
        Task {
            defer { if request == teachingRequest { isSavingTeaching = false } }
            do {
                try await APIClient.shared.setTeachingStatus(enabled)
                guard request == teachingRequest else { return }
                CourseListViewModel.shared.setTeaching(enabled, forceReload: true)
            } catch {
                guard request == teachingRequest else { return }
                isTeaching = previous
                OperationFeedback.failed(error)
            }
        }
    }

    func clearTeaching() {
        teachingRequest += 1
        isSavingTeaching = false
        isTeaching = false
    }
}
