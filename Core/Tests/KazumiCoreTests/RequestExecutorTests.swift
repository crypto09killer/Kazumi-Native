import Foundation
import Testing
@testable import KazumiCore

private actor ResponseGate {
    private var continuations: [String: CheckedContinuation<Int, Error>] = [:]
    private(set) var started: [String] = []
    private(set) var cancelled: Set<String> = []
    private(set) var finished: Set<String> = []

    nonisolated func candidate(_ host: String) -> RequestCandidate<Int> {
        RequestCandidate(host: host) { _, _ in
            try await withTaskCancellationHandler {
                try await self.wait(host)
            } onCancel: {
                Task { await self.cancelled(host) }
            }
        }
    }
    private func cancelled(_ host: String) { cancelled.insert(host) }
    private func wait(_ host: String) async throws -> ValidatedResponse<Int> {
        started.append(host)
        defer { finished.insert(host) }
        let value = try await withCheckedThrowingContinuation { continuations[host] = $0 }
        return ValidatedResponse(value: value)
    }

    func complete(_ host: String, _ result: Result<Int, Error>) {
        continuations.removeValue(forKey: host)?.resume(with: result)
    }
}

func eventually(_ ready: () async -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !(await ready()) {
        try #require(ContinuousClock.now < deadline, "Timed out waiting for a controlled test event")
        await Task.yield()
    }
}

@Suite struct RequestExecutorTests {
    private let router: CatalogRouting
    private let clock = NetworkTestClock()
    private let executor: RequestExecutor
    private let gate = ResponseGate()
    private let request: URLRequest
    private let a = "api.bgm.tv", b = "second.example.org", c = "third.example.org"

    init() throws {
        let router = CatalogRouting()
        self.router = router
        executor = RequestExecutor(routing: router, clock: clock.clock)
        request = try Bangumi().request("/calendar")
    }

    private func start(_ names: [String], lowPower: Bool = false) -> Task<Int, Error> {
        let snapshot = router.snapshot
        let budget = RequestBudget(.seconds(8), clock: clock.clock)
        return Task {
            try await executor.run(
                names.map(gate.candidate), original: request, category: .publicCatalog,
                service: .catalog, snapshot: snapshot, budget: budget, hedgeAfter: .milliseconds(800),
                lowPower: lowPower)
        }
    }

    @Test func delayedWinnerCancelsUncooperativeLoser() async throws {
        router.observe(.init(status: .satisfied, interfaces: [.wifi]))
        let task = start([a, b])
        try await eventually { await gate.started == [a] && clock.pending == 2 }
        clock.advance(.milliseconds(799))
        #expect(await gate.started == [a])
        clock.advance(.milliseconds(1))
        try await eventually { await gate.started == [a, b] }
        await gate.complete(b, .success(2))
        #expect(try await task.value == 2)
        try await eventually { await gate.cancelled.contains(a) && clock.pending == 0 }
        await gate.complete(a, .success(1))
        try await eventually { await gate.finished.contains(a) }
        #expect(await executor.health.success(.init(router.snapshot, .publicCatalog, a)) == nil)
        #expect(await executor.health.success(.init(router.snapshot, .publicCatalog, b)) != nil)
        let second = start([a, b])
        try await eventually { await gate.started == [a, b, b] }
        await gate.complete(b, .success(3))
        #expect(try await second.value == 3)
    }

    @Test func invalidResultsImmediatelyFreeSlots() async throws {
        let task = start([a, b, c])
        try await eventually { await gate.started == [a] }
        await gate.complete(a, .failure(MediaError.unexpectedData))
        try await eventually { await gate.started == [a, b] }
        await gate.complete(b, .failure(URLError(.timedOut)))
        try await eventually { await gate.started == [a, b, c] }
        await gate.complete(c, .success(3))
        #expect(try await task.value == 3)
    }

    @Test func pendingFirstPathSampleReservesFallbackWithoutHedging() async throws {
        let epoch = router.snapshot.epoch
        let task = start([a, b])
        try await eventually { await gate.started == [a] && clock.pending == 1 }
        router.observe(.init(status: .satisfied, interfaces: [.cellular], constrained: true))
        #expect(router.snapshot.epoch == epoch)
        clock.advance(.milliseconds(3999))
        #expect(await gate.started == [a])
        clock.advance(.milliseconds(1))
        try await eventually { await gate.started == [a, b] }
        try await eventually { await gate.cancelled.contains(a) }
        await gate.complete(a, .success(1))
        await gate.complete(b, .success(2))
        #expect(try await task.value == 2)
        try await eventually { clock.pending == 0 }
    }

    @Test func constrainedAndLowPowerReserveTimeForFallback() async throws {
        for (index, path) in [
            NetworkPathFingerprint(status: .satisfied, interfaces: [.wifi], constrained: true),
            .init(status: .satisfied, interfaces: [.wifi], expensive: true),
            .init(status: .satisfied, interfaces: [.wifi]),
        ].enumerated() {
            router.observe(path)
            let task = start([a, b], lowPower: index == 2)
            try await eventually { await gate.started.count == index * 2 + 1 && clock.pending == 1 }
            clock.advance(.seconds(3))
            #expect(await gate.started.count == index * 2 + 1)
            clock.advance(.seconds(1))
            try await eventually { await gate.started.count == index * 2 + 2 }
            await gate.complete(a, .success(1))
            await gate.complete(b, .success(2))
            #expect(try await task.value == 2)
            try await eventually { clock.pending == 0 }
        }
    }

    @Test func deadlineDoesNotWaitForTransportAcknowledgement() async throws {
        router.observe(.init(status: .satisfied, interfaces: [.wifi]))
        let task = start([a, b])
        try await eventually { await gate.started == [a] && clock.pending == 2 }
        clock.advance(.milliseconds(800))
        try await eventually { await gate.started.count == 2 && clock.pending == 2 }
        clock.advance(.milliseconds(7200))
        await #expect(throws: NetworkFailure(.connect)) { try await task.value }
        try await eventually { await gate.cancelled.count == 2 }
        await gate.complete(a, .success(1))
        await gate.complete(b, .success(2))
    }

    @Test func newEpochOrUserCancellationDoesNotTriggerFallback() async throws {
        for i in 1...2 {
            let task = start([a, b])
            try await eventually { await gate.started.count == i }
            if i == 1 { router.select(.invalid) } else { task.cancel() }
            await #expect(throws: CancellationError.self) { try await task.value }
            await gate.complete(a, .success(1))
            router.select(.system)
        }
        #expect(await gate.started == [a, a])
    }

    @Test func noReplayOrPolicyBypass() async throws {
        var write = request
        write.httpMethod = "POST"
        await #expect(throws: NetworkFailure(.policy)) {
            try await executor.run(
                [gate.candidate(a), gate.candidate(b)], original: write,
                category: .publicCatalog, service: .catalog, snapshot: router.snapshot, budget: .init(.seconds(1)))
        }
        router.select(.invalid)
        await #expect(throws: NetworkFailure(.policy, proxy: true)) { try await start([a, b]).value }
        #expect(await gate.started.isEmpty)
        router.select(.system)
        let task = start([a, b])
        try await eventually { await gate.started == [a] }
        await gate.complete(a, .failure(NetworkFailure.http(429)))
        await #expect(throws: NetworkFailure.http(429)) { try await task.value }
        #expect(await gate.started == [a])
    }
}
