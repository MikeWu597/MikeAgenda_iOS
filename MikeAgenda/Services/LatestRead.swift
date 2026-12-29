/// A refresh started before a newer read or a successful edit must not put
/// removed rows (or old check marks) back into a list.
@MainActor
final class LatestRead {
    private var revision = 0

    func invalidate() { revision += 1 }

    func value<T>(_ read: @MainActor () async throws -> T) async throws -> T {
        invalidate()
        let request = revision
        let result: T
        do {
            result = try await read()
        } catch {
            guard request == revision && !Task.isCancelled else { throw CancellationError() }
            throw error
        }
        guard request == revision && !Task.isCancelled else { throw CancellationError() }
        return result
    }
}
