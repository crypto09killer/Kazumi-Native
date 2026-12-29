import Foundation
import Synchronization
@testable import KazumiCore

final class NetworkTestClock: Sendable {
    private struct Waiter {
        let date: ContinuousClock.Instant
        let continuation: CheckedContinuation<Void, Error>
    }
    private struct State {
        var now = ContinuousClock.now
        var sleepers: [UUID: Waiter] = [:]
    }
    private let state = Mutex(State())
    var now: ContinuousClock.Instant { state.withLock { $0.now } }
    var pending: Int { state.withLock { $0.sleepers.count } }
    var clock: NetworkClock { NetworkClock(now: { self.now }, sleep: sleep) }

    func advance(_ amount: Duration) {
        let due = state.withLock { state in
            state.now += amount
            let ready = state.sleepers.filter { $0.value.date <= state.now }
            for id in ready.keys { state.sleepers[id] = nil }
            return ready
        }
        for waiter in due.values { waiter.continuation.resume() }
    }

    private func sleep(until date: ContinuousClock.Instant) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let registered = state.withLock { state in
                    guard !Task.isCancelled, state.now < date else { return false }
                    state.sleepers[id] = Waiter(date: date, continuation: continuation)
                    return true
                }
                if !registered { continuation.resume() }
            }
            try Task.checkCancellation()
        } onCancel: {
            let value = self.state.withLock { $0.sleepers.removeValue(forKey: id) }
            value?.continuation.resume(throwing: CancellationError())
        }
    }
}
