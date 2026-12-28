import Foundation
import Testing
@testable import KazumiCore

@Test func platformChangesOnlyClientIdentityForCatalogRequests() throws {
    let request = try Bangumi.shared.request("/v0/subjects", parameters: ["limit": "3"])
    #expect(request.url?.absoluteString == "https://api.bgm.tv/v0/subjects?limit=3")
    #expect(request.httpMethod == "GET")
    #expect(request.httpBody == nil)
    #if os(macOS)
    let expected = "KazumiNative/Kazumi-Mac/0.1 (macOS)"
    #else
    let expected = "KazumiNative/Kazumi-iOS/0.1 (iOS)"
    #endif
    #expect(request.value(forHTTPHeaderField: "User-Agent") == expected)
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    #expect(request.allHTTPHeaderFields?.count == 2)
}

#if DEBUG && (targetEnvironment(simulator) || os(macOS))
@Test func debugCommentsUseOnlyTheInjectedTransport() async throws {
    let service = try DandanPlay.fixture { request in
        #expect(request.url?.path.hasSuffix("/search/episodes") == true)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == HTTPClient.userAgent)
        return Data(#"{"success":true,"animes":[{"animeId":7,"animeTitle":"云海"}]}"#.utf8)
    }
    let result = try await service.search("云海")
    #expect(result.series.map(\.id) == [7])
}
#endif
