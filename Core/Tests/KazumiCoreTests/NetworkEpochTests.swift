import Foundation
import Testing
@testable import KazumiCore

@Suite struct NetworkEpochTests {
    @Test func onlineHandoverAndPolicyChanges() throws {
        let router = CatalogRouting()
        let initial = router.snapshot.epoch
        let wifi = NetworkPathFingerprint(status: .satisfied, interfaces: [.wifi])
        router.observe(wifi)
        router.observe(wifi)
        #expect(router.snapshot.epoch == initial)
        for (index, sample) in [
            NetworkPathFingerprint(status: .satisfied, interfaces: [.cellular]),
            .init(status: .satisfied, interfaces: [.cellular], expensive: true),
            .init(status: .satisfied, interfaces: [.cellular], constrained: true, expensive: true),
            .init(status: .satisfied, interfaces: [.wifi, .other]),
            .init(status: .requiresConnection, interfaces: []),
            .init(status: .unsatisfied, interfaces: []),
            wifi,
        ].enumerated() {
            let previous = router.snapshot
            router.observe(sample)
            router.observe(sample)
            let stayedOnline = previous.path?.status == .satisfied && sample.status == .satisfied
            #expect(router.snapshot.isOnlineHandover(from: previous) == stayedOnline)
            #expect(router.snapshot.epoch.generation == UInt64(index + 1))
            #expect(router.snapshot.epoch.configurationVersion == 0)
            #expect(router.snapshot.path == sample)
        }
        let prior = router.snapshot
        router.setRuleMode(.ghFast)
        router.observe(.init(status: .satisfied, interfaces: [.cellular]))
        #expect(!router.snapshot.isOnlineHandover(from: prior))
    }

    @Test func snapshotsAndChangeSignals() async throws {
        let router = CatalogRouting()
        var changes = router.changes().makeAsyncIterator()
        _ = await changes.next()
        let proxy = try CatalogProxy(kind: .http, host: "proxy.example.org", port: 8080)
        router.select(.proxy(proxy))
        router.select(.proxy(proxy))
        _ = await changes.next()
        let first = router.snapshot
        #expect(first.route == .proxy(proxy))
        #expect(first.epoch.configurationVersion == 1)
        router.select(.invalid)
        router.select(.system)
        router.resetHealth()
        _ = await changes.next()
        #expect(router.snapshot.route == .system)
        #expect(router.snapshot.epoch.configurationVersion == 3)
        #expect(router.snapshot.epoch.generation == 4)
        #expect(first.route == .proxy(proxy))
    }

    @Test func concurrentReadsSeeTheAssociatedRoute() async {
        let router = CatalogRouting()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for _ in 0..<1000 {
                    router.select(.invalid)
                    router.select(.system)
                }
            }
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<500 {
                        let view = router.snapshot
                        #expect(
                            view.route == (view.epoch.configurationVersion.isMultiple(of: 2) ? .system : .invalid))
                    }
                }
            }
        }
        #expect(router.snapshot.epoch.configurationVersion == 2000)
    }

    @Test func absoluteBudgetIncludesTimeSpentBeforeTransport() throws {
        let clock = NetworkTestClock()
        let budget = RequestBudget(.seconds(8), clock: clock.clock)
        clock.advance(.milliseconds(7999))
        try budget.check()
        #expect(budget.remaining == .milliseconds(1))
        clock.advance(.milliseconds(1))
        #expect(throws: URLError(.timedOut)) { try budget.check() }
        clock.advance(.seconds(100))
        #expect(budget.remaining == .zero)
    }
}
