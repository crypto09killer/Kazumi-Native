import Foundation
import Testing
@testable import KazumiCore

private func account(pages: [Int: String]) -> BangumiAccount {
    BangumiAccount(token: UUID().uuidString) { request in
        guard request.httpMethod == "GET", let url = request.url else { throw MediaError.unexpectedData }
        if url.path == "/v0/me" {
            return Data(#"{"id":8,"username":"viewer"}"#.utf8)
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard url.path == "/v0/users/viewer/collections",
            query.contains(URLQueryItem(name: "subject_type", value: "2")),
            query.contains(URLQueryItem(name: "limit", value: "50")),
            let index = query.first(where: { $0.name == "offset" })?.value.flatMap(Int.init),
            let data = pages[index]
        else {
            Issue.record("意外的分页请求")
            throw MediaError.unexpectedData
        }
        return Data(data.utf8)
    }
}

@Test func previewUsesServerOffsetsAndKeepsFirstReadableOccurrence() async throws {
    let service = account(pages: [
        0: """
            {"total":4,"data":[
              {"type":3,"subject_type":2,"subject_id":11,"subject":{"id":11,"name":"风"}},
              {"type":1,"subject_type":2,"subject_id":12,"subject":null}]}
            """,
        2: """
            {"total":4,"data":[
              {"type":2,"subject_type":2,"subject_id":11,"subject":{"id":11,"name":"风"}},
              {"type":1,"subject_type":2,"subject_id":13,"subject":{"id":13,"name":"雨"}}]}
            """,
    ])
    let preview = try await service.collections(service.profile())
    #expect(preview.map(\.id) == [11, 13])
    #expect(preview.map(\.shelf) == [.watching, .wish])
}

@Test func emptyPageBeforeTotalIsNotAnEmptyCollection() async throws {
    let service = account(pages: [0: #"{"total":1,"data":[]}"#])
    let profile = try await service.profile()
    await #expect(throws: MediaError.self) { try await service.collections(profile) }
}
