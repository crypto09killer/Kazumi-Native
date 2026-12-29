import Foundation
import Testing
@testable import KazumiCore

@Suite struct RequestPolicyTests {
    @Test func publicResourceAllowlist() throws {
        let api = Bangumi()
        let calendar = try api.request("/calendar")
        #expect(RequestCategory.publicCatalog.allowsAlternates(for: calendar))
        for feed in CatalogFeed.allCases {
            let request = try api.catalogRequest(.init(feed))
            #expect(RequestCategory.publicCatalog.allowsAlternates(for: request))
        }
        #expect(
            try RequestCategory.publicEpisodes.allowsAlternates(
                for:
                    api.request("/v0/episodes", parameters: ["subject_id": "42", "type": "0"])))
        for category: RequestCategory in [
            .search, .account, .signedRequest, .personalMedia, .ruleSite,
            .customRepository, .webDAV, .playback, .download, .unknown,
        ] {
            #expect(!category.allowsAlternates(for: calendar))
        }
        let index = URLRequest(url: try WebAddress.checked(RuleRepository.official + "index.json"))
        #expect(RequestCategory.ruleIndex.allowsAlternates(for: index))
        #expect(!RequestCategory.ruleFile.allowsAlternates(for: index))
        #expect(
            try RequestCategory.ruleFile.allowsAlternates(
                for: URLRequest(url: WebAddress.checked(RuleRepository.official + "fixture.json"))))
    }

    @Test func neverForwardSearchSecretsOrWrites() throws {
        let api = Bangumi()
        for name in ["Authorization", "X-Signature", "Cookie", "x-api-key", "Referer", "Proxy-Authorization"] {
            var request = try api.request("/calendar")
            request.setValue("fixture", forHTTPHeaderField: name)
            #expect(!RequestCategory.publicCatalog.allowsAlternates(for: request))
        }
        for request in [
            try api.request("/search/subject/private"),
            try api.request("/v0/search/subjects", body: .object(["keyword": .string("fixture")])),
            try api.request("/v0/subjects", parameters: ["token": "42"]),
            try api.request("/v0/subjects", parameters: ["offset": "private"]),
            try api.request("/calendar", body: .object([:])),
            try api.request("/v0/subjects/42/unknown"),
        ] {
            #expect(!RequestCategory.publicCatalog.allowsAlternates(for: request))
        }
        var request = try api.request("/calendar")
        request.httpBody = Data([1])
        #expect(!RequestCategory.publicCatalog.allowsAlternates(for: request))
        request.httpBody = nil
        request.httpMethod = "DELETE"
        #expect(!RequestCategory.publicCatalog.allowsAlternates(for: request))
    }

    @Test func onlyStandardImageResources() throws {
        let cover = "https://lain.bgm.tv/pic/cover/l/aa/23/1234_AsDFw.jpg"
        let image = "https://api.bgm.tv/v0/subjects/42/image?type=large"
        for url in [cover, image] {
            #expect(try RequestCategory.artwork.allowsAlternates(for: URLRequest(url: WebAddress.checked(url))))
        }
        for url in [
            cover + "?token=fixture", image + "&other=1", cover + "#fragment",
            "https://lain.bgm.tv/private/avatar.png", "https://example.org/pic/cover/l/aa/23/1234.jpg",
            cover.replacingOccurrences(of: "1234", with: "%2e%2e"),
            cover.replacingOccurrences(of: "jpg", with: "mp4"),
        ] {
            let request = URLRequest(url: try WebAddress.checked(url))
            #expect(!RequestCategory.artwork.allowsAlternates(for: request))
        }
    }

    @Test func failuresDoNotLeakUnderlyingFields() {
        let sensitive = "https://secret.example.org/search?q=fixture"
        let error = URLError(.serverCertificateUntrusted, userInfo: [NSLocalizedDescriptionKey: sensitive])
        #expect(NetworkFailure.classify(error).kind == .tls)
        #expect(!readableError(error).contains("secret"))
        #expect(!NetworkFailure.classify(error).permitsAlternate)
        #expect(NetworkFailure.classify(CancellationError()).kind == .cancelled)
        #expect(NetworkFailure.classify(URLError(.cannotFindHost)).kind == .dns)
        #expect(NetworkFailure.classify(URLError(.timedOut), proxy: true).localizedDescription.contains("指定代理"))
        for value in [401, 403, 407, 429] { #expect(!NetworkFailure.http(value).permitsAlternate) }
        for value in [502, 503, 504] {
            #expect(NetworkFailure.http(value).transient)
            #expect(!NetworkFailure.http(value).connectionFailure)
        }
        #expect(NetworkFailure.http(429, retryAfter: "120").retryAfter == .seconds(120))
        #expect(NetworkFailure.http(429, retryAfter: "invalid").retryAfter == .seconds(60))
        #expect(
            NetworkFailure.http(
                429, retryAfter: "Thu, 01 Jan 1970 00:01:30 GMT",
                now: Date(timeIntervalSince1970: 10)
            ).retryAfter == .seconds(80))
    }
}
