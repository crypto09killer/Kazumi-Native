import Foundation
import Testing
@testable import KazumiCore

private actor ArtworkFixture {
    private(set) var requests: [URLRequest] = []
    private var pending: [Int: CheckedContinuation<HTTPPayload, Error>] = [:]
    var active: Int { pending.count }
    private(set) var peak = 0

    func fetch(_ request: URLRequest) async throws -> HTTPPayload {
        let index = requests.count
        requests.append(request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending[index] = continuation
                peak = max(peak, pending.count)
            }
        } onCancel: {
            Task { await self.resolve(index, .failure(CancellationError())) }
        }
    }

    func resolve(_ index: Int, _ response: Result<HTTPPayload, Error>) {
        pending.removeValue(forKey: index)?.resume(with: response)
    }

    func reply(_ index: Int, body: String = "decoded") {
        resolve(index, .success(HTTPPayload(data: Data(body.utf8), cacheControl: "max-age=120")))
    }
}

@Suite struct ArtworkSchedulingTests {
    private let fixture = ArtworkFixture()
    private let gate = RequestGate(slots: 6)
    private let clock = NetworkTestClock()
    private let router = CatalogRouting()
    private let host = "lain.bgm.tv"
    private let scheduler: ArtworkRequestScheduler
    private let http: HTTPClient

    init() {
        let f = fixture
        let client = HTTPClient(
            routing: router, clock: clock.clock, transport: { request, _ in try await f.fetch(request) })
        http = client
        scheduler = ArtworkRequestScheduler(http: client, gate: gate, clock: clock.clock)
    }

    private func start(
        _ id: Int = 1, automatic: Bool = true, lowPower: Bool = false
    ) -> Task<LoadedArtwork<Int>, Error> {
        Task {
            let url = try WebAddress.checked("https://lain.bgm.tv/pic/cover/m/ab/cd/\(id)_test.jpg")
            return try await scheduler.load(url, allowAcceleration: automatic, lowPower: lowPower) {
                $0 == Data("decoded".utf8) ? id : nil
            }
        }
    }

    @Test func delayedHedgeChoosesDecodedResponseAndCachedDisplayDoesNotResetMemory() async throws {
        let attempt = start()
        try await eventually { await fixture.requests.count == 1 && clock.pending == 2 }
        clock.advance(.milliseconds(599))
        #expect(await fixture.requests.count == 1)
        clock.advance(.milliseconds(1))
        try await eventually { await fixture.requests.count == 2 }
        await fixture.reply(1)
        let winner = try await attempt.value
        #expect(winner.source == .accelerator)
        #expect(winner.image == 1 && winner.validUntil != nil)
        try await eventually { await fixture.active == 0 }
        let url = try WebAddress.checked("https://lain.bgm.tv/pic/cover/m/ab/cd/1_test.jpg")
        let cached = try await scheduler.load(url, allowAcceleration: true, cached: 2) { _ in nil }
        #expect(cached.source == .cache && cached.image == 2 && cached.validUntil == nil)
        let key = EndpointHealth.Key(router.snapshot, .artwork, host)
        #expect(await http.executor.health.success(key) == nil)
        let next = start()
        try await eventually { await fixture.requests.count == 3 }
        #expect(await fixture.requests.last?.url?.host == "wsrv.nl")
        await fixture.reply(2)
        _ = try await next.value
        router.observe(.init(status: .satisfied, interfaces: [.wifi]))
        router.observe(.init(status: .satisfied, interfaces: [.cellular]))
        let changed = start()
        try await eventually { await fixture.requests.count == 4 }
        #expect(await fixture.requests.last?.url?.host == host)
        await fixture.reply(3)
        _ = try await changed.value
    }

    @Test func validationAndConstrainedPathsAreSerialAndHaveAHardDeadline() async throws {
        router.observe(.init(status: .satisfied, interfaces: [.wifi], constrained: true))
        let task = start()
        try await eventually { await fixture.requests.count == 1 && clock.pending == 1 }
        clock.advance(.seconds(1))
        #expect(await fixture.requests.count == 1)
        await fixture.reply(0, body: "<html>login</html>")
        try await eventually { await fixture.requests.count == 2 && clock.pending == 1 }
        #expect(await fixture.peak == 1)
        clock.advance(.seconds(7))
        await #expect(throws: NetworkFailure(.connect)) { try await task.value }
        try await eventually { await fixture.active == 0 }
        #expect(await http.executor.health.success(.init(router.snapshot, .artwork, host)) == nil)
    }

    @Test func twoFailuresAfterSuccessOpenCircuitEvenAfterACacheHit() async throws {
        let first = start(1, automatic: false)
        try await eventually { await fixture.requests.count == 1 }
        await fixture.reply(0)
        _ = try await first.value
        for i in 1...2 {
            let attempt = start(i + 1, automatic: false)
            try await eventually { await fixture.requests.count == i + 1 }
            await fixture.resolve(i, .failure(URLError(.timedOut)))
            await #expect(throws: NetworkFailure(.connect)) { try await attempt.value }
        }
        let url = try WebAddress.checked("https://lain.bgm.tv/pic/cover/m/ab/cd/1.jpg")
        _ = try await scheduler.load(url, allowAcceleration: true, cached: 1) { _ in nil }
        let task = start(4)
        try await eventually { await fixture.requests.count == 4 }
        #expect(await fixture.requests.last?.url?.host == "wsrv.nl")
        await fixture.reply(3)
        _ = try await task.value
    }

    @Test func sixGlobalSlotsIncludeCancelledAndQueuedLoads() async throws {
        let work = (1...9).map { start($0, automatic: false) }
        try await eventually { await gate.waiting == 3 }
        try await eventually { await fixture.active == 6 }
        #expect(await fixture.peak == 6)
        await fixture.reply(0)
        try await eventually { await fixture.requests.count == 7 }
        for job in work { job.cancel() }
        for job in work { _ = await job.result }
        try await eventually { await gate.waiting == 0 }
        try await eventually { await fixture.active == 0 }
        let next = start(10, automatic: false)
        try await eventually { await fixture.active == 1 }
        let last = await fixture.requests.count - 1
        await fixture.reply(last)
        #expect(try await next.value.image == 10)
        #expect(await fixture.peak == 6)
    }

    @Test func queuedTimeoutDoesNotTripTheOriginCircuit() async throws {
        let busy = RequestGate(slots: 1)
        let scheduler = ArtworkRequestScheduler(http: http, gate: busy, clock: clock.clock)
        let blocker = Task {
            try await busy.perform {
                try await clock.clock.sleep(clock.now + .seconds(40))
            }
        }
        try await eventually { clock.pending == 1 }
        let url = try WebAddress.checked("https://lain.bgm.tv/pic/cover/m/ab/cd/4.jpg")
        for _ in 0..<2 {
            let queued = Task { try await scheduler.load(url, allowAcceleration: false) { _ in 42 } }
            try await eventually { await busy.waiting == 1 && clock.pending == 2 }
            clock.advance(.seconds(8))
            await #expect(throws: NetworkFailure(.connect)) { try await queued.value }
            try await eventually { await busy.waiting == 0 }
        }
        blocker.cancel()
        _ = await blocker.result
        #expect(await fixture.requests.isEmpty)
        #expect(
            try await http.executor.health.acquire(.init(router.snapshot, .artwork, host), service: .artwork) != nil
        )
    }

    @Test func noForwardingOfPrivateOrUnknownPathsAndProxyFailureIsTerminal() async throws {
        for name in [
            "https://example.org/pic/cover/m/ab/cd/1.jpg",
            "https://lain.bgm.tv/pic/cover/m/ab/cd/1.jpg?token=example",
            "https://lain.bgm.tv/pic/cover/m/ab/cd/private.jpg",
        ] {
            let url = try WebAddress.checked(name)
            await #expect(throws: NetworkFailure(.policy)) {
                try await scheduler.load(url, allowAcceleration: true) { _ in 1 }
            }
        }
        router.select(.invalid)
        await #expect(throws: NetworkFailure(.policy, proxy: true)) { try await start().value }
        #expect(await fixture.requests.isEmpty)
    }
}
