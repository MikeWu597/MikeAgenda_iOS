import UIKit

/// Use system feedback on pages that have no error label. Never treat cancellation as a failed edit.
@MainActor
enum OperationFeedback {
    @TaskLocal private static var automaticRetry = false

    // Only idempotent reads are retried. SwiftUI cancels the task on navigation.
    // A failed first read must not strand the existing loading indicator forever.
    static func initialRead(while pending: () -> Bool, _ read: () async -> Void) async {
        await read()
        var delay = 3
        while pending() && !Task.isCancelled && SessionService.shared.isAuthenticated {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard pending(), !Task.isCancelled else { return }
            await $automaticRetry.withValue(true) { await read() }
            delay = min(60, delay * 2)
        }
    }

    static func failed(_ error: Error) {
        guard !automaticRetry else { return }
        guard !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: error.localizedDescription)
        }
    }
}
