import Foundation

struct NetworkClock: Sendable {
    typealias Instant = ContinuousClock.Instant
    var now: @Sendable () -> Instant = { .now }
    var sleep: @Sendable (Instant) async throws -> Void = { try await ContinuousClock().sleep(until: $0) }
}

/// Nested operations pass the same absolute deadline to pagination, transport and fallbacks.
public struct RequestBudget: Sendable {
    let clock: NetworkClock
    let deadline: NetworkClock.Instant

    public init(_ duration: Duration) {
        self.init(duration, clock: NetworkClock())
    }

    public init(_ duration: Duration, timer: PlaybackClock) {
        self.init(duration, clock: NetworkClock(now: { timer.now }, sleep: { try await timer.sleep(until: $0) }))
    }

    public func waitUntilExpired() async throws {
        try await clock.sleep(deadline)
        try Task.checkCancellation()
    }

    init(_ duration: Duration, clock: NetworkClock) {
        self.clock = clock
        deadline = clock.now() + duration
    }

    private init(deadline: NetworkClock.Instant, clock: NetworkClock) {
        self.clock = clock
        self.deadline = deadline
    }

    public func limited(to duration: Duration) -> Self {
        Self(deadline: min(deadline, clock.now() + duration), clock: clock)
    }

    public var remaining: Duration { max(.zero, clock.now().duration(to: deadline)) }

    public func check() throws {
        try Task.checkCancellation()
        guard clock.now() < deadline else { throw URLError(.timedOut) }
    }
}
