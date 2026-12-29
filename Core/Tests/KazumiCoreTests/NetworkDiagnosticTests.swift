import Foundation
import Synchronization
import Testing
@testable import KazumiCore

@Suite struct NetworkDiagnosticTests {
    @Test func catalogOffBlocksProbesAndOriginalsButRetainsTheCacheAndRepository() async throws {
        let requests = Mutex<[String]>([])
        let routing = CatalogRouting()
        let client = HTTPClient(routing: routing) { request, _ in
            requests.withLock { $0.append(request.url?.host ?? "") }
            return HTTPPayload(data: Data(#"[{"name":"Test","version":"1.0"}]"#.utf8))
        }
        let scheduler = ArtworkRequestScheduler(http: client)
        let checks = PublicNetworkProbes(http: client)
        let photo = try WebAddress.checked("https://example.org/cover.png")
        let version = routing.snapshot.epoch
        routing.setCatalogEnabled(false)
        #expect(routing.snapshot.epoch != version)
        #expect(try await checks.calendar().result == .failed(.policy))
        let image = try await checks.artwork(accelerated: true, allowAcceleration: true) { _ in true }
        #expect(image.first?.result == .failed(.policy))
        await #expect(throws: NetworkFailure(.policy)) {
            _ = try await scheduler.load(photo, allowAcceleration: false) { _ in 42 }
        }
        let hit = try await scheduler.load(photo, allowAcceleration: false, cached: 3) { _ in 42 }
        #expect(hit.source == .cache && hit.image == 3)
        #expect(requests.withLock { $0.isEmpty })
        let catalog = try await checks.rules("", mode: .raw, includeFile: false)
        #expect(catalog.first?.result == .validated)
        #expect(requests.withLock { $0 } == ["raw.githubusercontent.com"])
    }

    @Test func separateArtworkPathsRequirePermissionAndRealDecoding() async throws {
        let urls = Mutex<[URL]>([])
        let client = HTTPClient(routing: CatalogRouting()) { request, _ in
            let url = try #require(request.url)
            urls.withLock { $0.append(url) }
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return HTTPPayload(data: Data((url.host == "wsrv.nl" ? "html" : "image").utf8))
        }
        let checks = PublicNetworkProbes(http: client)
        let denied = try await checks.artwork(accelerated: true, allowAcceleration: false) { _ in true }
        #expect(denied.first?.result == .skipped && urls.withLock { $0.isEmpty })
        let cache = URLCache(memoryCapacity: 1 << 20, diskCapacity: 0, directory: nil)
        let address = try WebAddress.checked("https://lain.bgm.tv/r/400/pic/cover/l/13/c5/400602_ZI8Y9.jpg")
        let now = Date()
        ArtworkResponse(url: address, bytes: Data("image".utf8), start: now, expiry: now.addingTimeInterval(120))
            .store(in: cache, now: now)
        let direct = try await checks.artwork(accelerated: false, allowAcceleration: false, cache: cache) {
            $0 == Data("image".utf8)
        }
        #expect(direct.map(\.result) == [.cached, .validated])
        #expect(direct.first?.elapsedMilliseconds == nil && direct.last?.elapsedMilliseconds != nil)
        let accelerated = try await checks.artwork(accelerated: true, allowAcceleration: true) {
            $0 == Data("image".utf8)
        }
        #expect(accelerated.last?.result == .failed(.invalidData))
        #expect(urls.withLock { $0.map(\.host) } == ["lain.bgm.tv", "wsrv.nl"])
    }

    @Test func reportRejectsRawIdentifiersAndSeparatesProxyPolicyFromEvidence() async throws {
        let proxy = try CatalogProxy(kind: .http, host: "192.0.2.27", port: 8443)
        let client = HTTPClient(routing: CatalogRouting(.proxy(proxy))) { _, _ in
            let address = URL(string: "https://example.org/secret?q=private")!
            throw URLError(.secureConnectionFailed, userInfo: [NSURLErrorFailingURLErrorKey: address])
        }
        let row = try await PublicNetworkProbes(http: client).calendar()
        #expect(row.result == .failed(.tls))
        let report = NetworkDiagnosticReport(
            [row], platform: .iPadOS, version: "proxy.example.org", build: "Cookie: fixture",
            id: try #require(UUID(uuidString: "abcdefac-0000-4000-8000-000000000000")))
        #expect(report.text.contains("策略 " + NetworkDiagnosticReport.policyVersion))
        #expect(report.text.contains("指定代理") && report.text.contains("出口未知") && report.text.contains("TLS"))
        for forbidden in ["example.org", "192.0.2.27", "8443", "private", "secret", "Cookie", "https://", "直连"] {
            #expect(!report.text.contains(forbidden))
        }
    }

    @Test func automaticRuleProbeReportsOnlyDispatchedSourcesInOrder() async throws {
        let checks = PublicNetworkProbes(
            http: HTTPClient(routing: CatalogRouting()) { request, _ in
                guard request.url?.host == RuleEndpoint.ghFast.host else { throw URLError(.timedOut) }
                return HTTPPayload(data: Data(#"[{"name":"Test","version":"1.0"}]"#.utf8))
            })
        let first = try await checks.rules("", mode: .automatic, includeFile: false)
        #expect(first.first?.attemptedTargets == [.github, .gitCode, .jsDelivr])
        #expect(first.first?.target == .unknown && first.first?.networkMilliseconds == nil)
        let retry = try await checks.rules("", mode: .automatic, includeFile: false)
        let row = try #require(retry.first)
        #expect(row.target == .ghFast && row.result == .validated)
        #expect(row.attemptedTargets == [.ghProxy, .ghFast])
        #expect(row.line.contains("gh-proxy") && row.line.contains("ghfast"))
        #expect(!row.line.contains(".org") && !row.line.contains(".top") && !row.line.contains("index.json"))
    }

    @Test func ruleFailureSkipsTheFileAndNeverSwitchesACustomRepository() async throws {
        let calls = Mutex<[String]>([])
        let client = HTTPClient(routing: CatalogRouting()) { request, _ in
            let url = try #require(request.url)
            calls.withLock { $0.append(url.absoluteString) }
            return HTTPPayload(data: Data("<html>login</html>".utf8))
        }
        let rows = try await PublicNetworkProbes(http: client).rules(
            "https://private.example.org/repository/", mode: .automatic)
        #expect(rows.map(\.result) == [.failed(.invalidData), .skipped])
        #expect(rows.first?.target == .custom)
        #expect(calls.withLock { $0 } == ["https://private.example.org/repository/index.json"])
        #expect(!rows.contains { $0.line.contains("private") })
    }
}
