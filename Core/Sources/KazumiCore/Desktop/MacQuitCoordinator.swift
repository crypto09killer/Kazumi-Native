#if os(macOS)
import Foundation

/// Several quit requests can arrive while an asynchronous write or a failure
/// dialog is pending. Reply to AppKit once, and allow retry after cancellation.
@MainActor
public final class MacQuitCoordinator {
    public private(set) var pending = false

    public init() {}

    public func request(
        save: @escaping @MainActor () async throws -> Void,
        quitOnFailure: @escaping @MainActor (Error) -> Bool,
        reply: @escaping @MainActor (Bool) -> Void
    ) {
        guard !pending else { return }
        pending = true
        Task {
            let quit: Bool
            do {
                try await save()
                quit = true
            } catch {
                quit = quitOnFailure(error)
            }
            pending = false
            reply(quit)
        }
    }
}
#endif
