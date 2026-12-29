import Foundation
import Testing
@testable import KazumiCore

private actor CatalogServer {
    typealias Reply = Result<String, NetworkFailure>
    private var replies: [Reply]
    private let clock: NetworkTestClock?
    private let advance: [Duration]
    private(set) var calls: [URLRequest] = []

    init(_ replies: [Reply], clock: NetworkTestClock? = nil, advance: [Duration] = []) {
        self.replies = replies
        self.clock = clock
        self.advance = advance
    }

    func send(_ request: URLRequest, _ snapshot: NetworkSnapshot) throws -> HTTPPayload {
        let index = calls.count
        calls.append(request)
        if advance.indices.contains(index) { clock?.advance(advance[index]) }
        guard !replies.isEmpty else { throw NetworkFailure(.policy) }
        let reply = try replies.removeFirst().get()
        return HTTPPayload(data: Data(reply.utf8), cacheControl: "max-age=60")
    }

    nonisolated func api(clock: NetworkTestClock? = nil, route: CatalogRoute = .system) -> Bangumi {
        let router = CatalogRouting(route)
        let timer = clock?.clock ?? NetworkClock()
        let http = HTTPClient(routing: router, clock: timer, transport: { try await self.send($0, $1) })
        return Bangumi(
            http: http, operation: CatalogOperation(routing: router, budget: .init(.seconds(8), clock: timer)))
    }
}

@Suite struct CatalogRecoveryTests {
    @Test func aSlowSingleOriginCanCompleteWithinTheFullResourceBudget() async throws {
        let clock = NetworkTestClock()
        let server = CatalogServer(
            [.success(#"{"id":42,"name":"独立条目"}"#)], clock: clock, advance: [.milliseconds(7700)])
        let api = server.api(clock: clock)
        #expect(try await api.detail(42).id == 42)
        #expect(await server.calls.map(\.timeoutInterval) == [8])
        #expect(api.operation?.budget.remaining == .milliseconds(300))
    }

    @Test func fastTransportFailureRetriesOnceWithinTheOriginalDeadline() async throws {
        let clock = NetworkTestClock()
        let server = CatalogServer(
            [.failure(.http(503)), .success(#"{"id":42,"name":"独立条目"}"#)],
            clock: clock, advance: [.milliseconds(700), .milliseconds(6100)])
        var timer = clock.clock
        timer.sleep = { deadline in
            if deadline == clock.now + .milliseconds(300) {
                clock.advance(.milliseconds(300))
            } else {
                try await clock.clock.sleep(deadline)
            }
        }
        let routing = CatalogRouting()
        let client = HTTPClient(routing: routing, clock: timer, transport: { try await server.send($0, $1) })
        let op = CatalogOperation(routing: routing, budget: .init(.seconds(8), clock: timer))
        #expect(try await Bangumi(http: client, operation: op).detail(42).id == 42)
        #expect(await server.calls.map(\.timeoutInterval) == [8, 7])
        #expect(op.budget.remaining == .milliseconds(900))
    }

    @Test func serialDetailRequestsGetIndependentDeadlinesWithoutCrossingEpochs() async throws {
        let clock = NetworkTestClock()
        let server = CatalogServer(
            Array(repeating: .success("[]"), count: 5), clock: clock,
            advance: Array(repeating: .seconds(3), count: 5))
        let root = server.api(clock: clock)
        for _ in 0..<5 {
            let resource = try root.independentResource()
            #expect(resource.operation?.budget.remaining == .seconds(8))
            #expect(resource.operation?.epoch == root.operation?.epoch)
            _ = try await resource.credits(1, staff: false)
            #expect(resource.operation?.budget.remaining == .seconds(5))
            #expect(resource.operation?.cacheExpiry != nil)
        }
        #expect(await server.calls.count == 5)
        #expect(root.operation?.budget.remaining == .zero)
        #expect(root.operation?.cacheExpiry == nil)
        root.operation?.routing.resetHealth()
        #expect(throws: CancellationError.self) { try root.independentResource() }
    }

    @Test func simpleTitleFallbackSharesDeadlineAndDoesNotMixPagination() async throws {
        let timer = NetworkTestClock()
        let server = CatalogServer(
            [
                .failure(.init(.connect)), .success(#"{"list":[{"id":42,"name":"Test"}],"results":96}"#),
            ], clock: timer, advance: [.seconds(4), .seconds(1)])
        let api = server.api(clock: timer)
        let page = try await api.search(.init("测试 文字"))
        #expect(page.items.map(\.id) == [42])
        #expect(page.limited && page.next == nil)
        let requests = await server.calls
        #expect(requests.map(\.httpMethod) == ["POST", "GET"])
        #expect(requests.allSatisfy { $0.url?.host == "api.bgm.tv" })
        #expect(requests.map(\.timeoutInterval) == [5, 4])
        #expect(requests.last?.value(forHTTPHeaderField: "Cache-Control") == "no-store")
        #expect(api.operation?.cacheExpiry != nil)
        #expect(api.operation?.budget.remaining == .seconds(3))
    }

    @Test func filtersAndLaterPagesNeverLoseSearchCriteria() async throws {
        for options in [
            SearchOptions("Term", tag: "A"), .init("Term", year: 2024),
            .init("Term", sort: .heat), .init("Term"),
        ] {
            let server = CatalogServer([.failure(.init(.connect))])
            await #expect(throws: NetworkFailure(.connect)) {
                try await server.api().search(options, offset: options.simpleTitle ? 24 : 0)
            }
            #expect(await server.calls.count == 1)
        }
    }

    @Test func authTLSAndRateLimitsAreTerminal() async throws {
        for error in [NetworkFailure(.tls), .http(401), .http(403), .http(429), .init(.verify)] {
            let server = CatalogServer([.failure(error)])
            let api = server.api()
            await #expect(throws: error) { try await api.trending() }
            if error.kind == .rateLimit {
                await #expect(throws: NetworkFailure.self) { try await api.calendar() }
            }
            #expect(await server.calls.count == 1)
        }
    }

    @Test func wrongSubjectOrInvalidCalendarDoesNotImproveHealth() async throws {
        for value in [#"{"id":43,"name":"wrong"}"#, "<html>error</html>"] {
            let server = CatalogServer([.success(value)])
            let api = server.api()
            await #expect(throws: NetworkFailure(.invalidData)) { try await api.detail(42) }
            let key = EndpointHealth.Key(api.http.routing.snapshot, .publicCatalog, "api.bgm.tv")
            #expect(await api.http.executor.health.success(key) == nil)
        }
        let server = CatalogServer([.success(#"[{"weekday":{"id":8},"items":[{"id":42,"name":"show"}]}]"#)])
        await #expect(throws: NetworkFailure(.invalidData)) { try await server.api().calendar() }
    }

    @Test func episodesRejectMismatchedOrRepeatedPages() async throws {
        let first = #"{"data":[{"id":9,"subject_id":42,"type":0}],"total":2}"#
        for second in [
            first, #"{"data":[{"id":10,"subject_id":19}],"total":2}"#,
            #"{"data":[{"id":10,"type":3}],"total":2}"#, #"{"data":[],"total":2}"#,
        ] {
            let server = CatalogServer([.success(first), .success(second)])
            await #expect(throws: NetworkFailure(.invalidData)) { try await server.api().episodes(42) }
            #expect(await server.calls.count == 2)
        }
    }

    @Test func invalidProxyOrNewEpochStopsBeforeTransport() async throws {
        let server = CatalogServer([])
        let invalid = server.api(route: .invalid)
        await #expect(throws: NetworkFailure(.policy, proxy: true)) { try await invalid.detail(1) }
        let api = server.api()
        api.http.routing.resetHealth()
        await #expect(throws: CancellationError.self) { try await api.detail(1) }
        #expect(await server.calls.isEmpty)
    }

    @Test func publicReadsNeverBorrowAccountOrSiteCookies() async throws {
        let server = CatalogServer([])
        for account in [true, false] {
            let client = HTTPClient(
                temporaryCookies: !account, privateSession: account, routing: CatalogRouting(),
                transport: { try await server.send($0, $1) })
            let api = Bangumi(http: client)
            await #expect(throws: NetworkFailure(.policy)) { try await api.calendar() }
        }
        #expect(await server.calls.isEmpty)
    }

    #if os(macOS)
    @Test func desktopPublicDirectoriesUseManagedCacheFreeReads() async throws {
        let server = CatalogServer([
            .success(#"{"data":[{"id":18,"name":"甲","date":"2026-01-04"}],"total":2}"#),
            .success(#"{"data":[{"subject":{"id":20,"name":"乙"}}],"total":2}"#),
            .success(#"{"data":[{"id":21,"name":"丙"}],"total":2}"#),
        ])
        let api = server.api()
        let today = try #require(
            Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 10)))
        for (cursor, expected): (MacCatalogCursor, Int) in [
            (.latest(year: 2026, month: 1, offset: 0), 18), (.popular(0), 20), (.ranking(0), 21),
        ] {
            let page = try await api.catalogPage(from: cursor, at: today)
            #expect(page.shows.map(\.id) == [expected])
            #expect(page.next != cursor)
        }
        let calls = await server.calls
        #expect(calls.map { $0.url?.host } == ["api.bgm.tv", "next.bgm.tv", "api.bgm.tv"])
        #expect(calls.allSatisfy { $0.cachePolicy == .reloadIgnoringLocalCacheData })
    }
    #endif

    @Test func cacheDeadlinesAreBoundedByTheServer() throws {
        let now = Date(timeIntervalSince1970: 1_600_000_000)
        func state(_ age: TimeInterval) -> CatalogFreshness {
            CatalogFreshness.state(now.addingTimeInterval(-age), now: now)
        }
        #expect(state(-1) == .expired && state(899) == .fresh)
        #expect(state(900) == .stale && state(86400) == .expired)
        for header in ["no-store", "no-cache", "private", "max-age=0", "max-age=invalid"] {
            #expect(HTTPPayload(data: Data(), cacheControl: header).cacheExpiry(at: now) == now)
        }
        let response = HTTPPayload(data: Data(), cacheControl: "public, max-age=30", age: "17")
        #expect(response.cacheExpiry(at: now) == now.addingTimeInterval(13))
        let expiring = HTTPPayload(
            data: Data(), expires: "Sun, 13 Sep 2020 12:27:00 GMT",
            serverDate: "Sun, 13 Sep 2020 12:26:40 GMT")
        #expect(expiring.cacheExpiry(at: now) == now.addingTimeInterval(20))
    }

    @Test func onlyApprovedCatalogRoutesCanBeConsidered() throws {
        let api = Bangumi()
        for request in [
            try api.request("/v0/me"), try api.request("/calendar", parameters: ["token": "sample"]),
            try api.request("/search/subject/query"), try api.request("/calendar", token: "fixture"),
        ] {
            #expect(throws: NetworkFailure.self) {
                try PublicCatalogPolicy.candidates(for: request, category: .publicCatalog)
            }
        }
    }

    @Test func invalidPaginationOrAuxiliaryDataCannotSucceed() async throws {
        for json in [
            #"{"data":[{"id":1},{"id":1}],"total":2}"#,
            #"{"data":[{"id":1}],"total":0}"#,
            #"{"data":[{"id":1}],"offset":20}"#,
            #"{"data":[],"total":50}"#,
        ] {
            let server = CatalogServer([.success(json)])
            let api = server.api()
            await #expect(throws: NetworkFailure(.invalidData)) { try await api.episodes(42) }
            let host = EndpointHealth.Key(api.http.routing.snapshot, .publicEpisodes, "api.bgm.tv")
            #expect(await api.http.executor.health.success(host) == nil)
        }
        let server = CatalogServer([.success("[{}]"), .success("[{}]"), .success("[]")])
        let api = server.api()
        await #expect(throws: NetworkFailure(.invalidData)) { try await api.related(42) }
        await #expect(throws: NetworkFailure(.invalidData)) { try await api.credits(42, staff: true) }
        #expect(try await api.credits(42, staff: true).isEmpty)
    }

    @Test func totalCannotChangeBetweenEpisodePages() async throws {
        let server = CatalogServer([
            .success(#"{"data":[{"id":1}],"total":2}"#),
            .success(#"{"data":[{"id":2}],"total":3}"#),
        ])
        await #expect(throws: NetworkFailure(.invalidData)) { try await server.api().episodes(42) }
        #expect(await server.calls.count == 2)
    }
}
