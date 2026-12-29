import Foundation
import Testing
@testable import KazumiCore

@Suite struct EndpointHealthTests {
    private let router: CatalogRouting
    private let clock = NetworkTestClock()
    private let health: EndpointHealth
    private let key: EndpointHealth.Key

    init() {
        let router = CatalogRouting()
        self.router = router
        health = EndpointHealth(routing: router, clock: clock.clock)
        key = .init(router.snapshot, .artwork, "EXAMPLE.ORG")
    }

    private func record(_ outcome: EndpointHealth.Outcome) async throws {
        let ticket = try #require(await health.acquire(key, service: .artwork))
        await health.finish(ticket, outcome, service: .artwork)
    }

    @Test func memoryUsesOnlyValidatedLiveResponses() async throws {
        try await record(.ignored)
        #expect(await health.success(key) == nil)
        try await record(.validated)
        let initial = clock.now
        clock.advance(.seconds(299))
        try await record(.ignored)
        #expect(await health.success(key) == initial)
        #expect(await health.success(.init(router.snapshot, .publicCatalog, "example.org")) == nil)
        #expect(await health.success(.init(router.snapshot, .artwork, "other.example.org")) == nil)
        clock.advance(.seconds(1))
        #expect(await health.success(key) == nil)
    }

    @Test func onlyOneConcurrentHalfOpenProbe() async throws {
        try await record(.failed(.init(.connect)))
        try await record(.validated)
        try await record(.failed(.init(.dns)))
        try await record(.failed(.init(.cancelled)))
        let late = try #require(await health.acquire(key, service: .artwork))
        try await record(.failed(.init(.connect)))
        await health.finish(late, .validated, service: .artwork)
        clock.advance(.seconds(59))
        #expect(try await health.acquire(key, service: .artwork) == nil)
        clock.advance(.seconds(1))
        let permits = try await withThrowingTaskGroup(of: EndpointHealth.Permit?.self) { group in
            for _ in 0..<50 {
                group.addTask { [health, key] in try await health.acquire(key, service: .artwork) }
            }
            var result: [EndpointHealth.Permit] = []
            for try await permit in group { if let permit { result.append(permit) } }
            return result
        }
        #expect(permits.count == 1)
        await health.finish(try #require(permits.first), .ignored, service: .artwork)
        try await record(.failed(.init(.connect)))
        #expect(try await health.acquire(key, service: .artwork) == nil)
        clock.advance(.seconds(60))
        try await record(.validated)
        #expect(await health.success(key) == clock.now)
    }

    @Test func staleCallbacksAndNonConnectionFailures() async throws {
        for kind: NetworkErrorKind in [.tls, .auth, .verify, .invalidData, .cancelled, .ruleMismatch] {
            try await record(.failed(.init(kind)))
            try await record(.failed(.init(kind)))
        }
        let old = try #require(await health.acquire(key, service: .artwork))
        router.resetHealth()
        await health.finish(old, .validated, service: .artwork)
        #expect(await health.success(key) == nil)
        #expect(await health.success(.init(router.snapshot, .artwork, key.host)) == nil)
        await #expect(throws: CancellationError.self) { try await health.acquire(key, service: .artwork) }
    }

    @Test func rateLimitIsIndependentOfHostAndEpoch() async throws {
        try await record(.failed(.http(429, retryAfter: "300")))
        router.resetHealth()
        let other = EndpointHealth.Key(router.snapshot, .artwork, "other.example.org")
        clock.advance(.seconds(299))
        await #expect(throws: NetworkFailure(.rateLimit, status: 429, retryAfter: .seconds(1))) {
            try await health.acquire(other, service: .artwork)
        }
        try await health.checkLimit(.catalog)
        clock.advance(.seconds(1))
        #expect(try await health.acquire(other, service: .artwork) != nil)
    }

    @Test func handoverInFlightRetainsOnlyTheServerLimit() async throws {
        let permit = try #require(await health.acquire(key, service: .artwork))
        router.resetHealth()
        await health.finish(permit, .failed(.http(429, retryAfter: "27")), service: .artwork)
        let new = EndpointHealth.Key(router.snapshot, .artwork, "mirror.example.org")
        await #expect(throws: NetworkFailure(.rateLimit, status: 429, retryAfter: .seconds(27))) {
            try await health.acquire(new, service: .artwork)
        }
        #expect(await health.success(new) == nil)
        clock.advance(.seconds(27))
        #expect(try await health.acquire(new, service: .artwork) != nil)
    }

    @Test func invalidContentBreaksConnectionFailureStreakWithoutRecordingSuccess() async throws {
        try await record(.failed(.init(.connect)))
        try await record(.failed(.init(.invalidData)))
        try await record(.failed(.init(.dns)))
        #expect(await health.success(key) == nil)
        #expect(try await health.acquire(key, service: .artwork) != nil)
    }
}
