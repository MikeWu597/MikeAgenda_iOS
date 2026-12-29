import Foundation
import Combine

final class SessionService: ObservableObject {
    static let shared = SessionService()

    @Published var session: String?
    @Published var isAuthenticated = false
    @Published var profileVersion = 0
    @Published var setupError: String?

    private init() {
        session = ConnectionProfileStore.loadSession()
        isAuthenticated = session != nil
        APIClient.shared.onUnauthorized = { [weak self] in
            self?.clear()
        }
    }

    func save(_ token: String, profile: ConnectionProfile) throws {
        try ConnectionProfileStore.save(profile, session: token)
        CourseListViewModel.shared.clear()
        setupError = nil
        session = token
        profileVersion += 1
        isAuthenticated = true
    }

    func clear(removeProfile: Bool = false) {
        session = nil
        isAuthenticated = false
        do {
            if removeProfile { try ConnectionProfileStore.clear() }
            else { try ConnectionProfileStore.clearSession() }
        } catch {
            OperationFeedback.failed(error)
        }
        ConnectionProfileStore.clearWebCookies()
        CourseListViewModel.shared.clear()
        profileVersion += 1
    }
}
