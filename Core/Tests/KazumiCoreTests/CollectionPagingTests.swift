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

@Test func completeSnapshotKeepsIDsEvenWhenPublicMetadataIsMissing() async throws {
    let service = account(pages: [
        0: """
            {"total":2,"offset":0,"data":[{"subject_id":11,"subject_type":2,"type":3,
            "rate":7,"private":false,"ep_status":1,"updated_at":"a","subject":{"id":11,"name":"风"}}]}
            """,
        1: """
            {"total":2,"offset":1,"data":[{"subject_id":12,"subject_type":2,"type":1,
            "rate":0,"private":true,"ep_status":0,"updated_at":"b","subject":null}]}
            """,
    ])
    let rows = try await service.trackedSubjects(service.profile())
    #expect(rows.map(\.id) == [11, 12])
    #expect(rows.first?.show?.id == 11)
    #expect(rows.last?.show == nil)
    #expect(rows.last?.rating.shelf == .wish)
}

@Test(arguments: [
    (2, 1, 11),  // Duplicate across pages.
    (3, 1, 12),  // The total changed while paginating.
    (2, 0, 12),  // The server repeated the first offset.
])
func inconsistentSnapshotFailsBeforeReconciliation(total: Int, offset: Int, id: Int) async throws {
    let service = account(pages: [
        0: """
            {"total":2,"offset":0,"data":[{"subject_id":11,"subject_type":2,"type":3,
            "rate":7,"private":false,"ep_status":1,"updated_at":"a"}]}
            """,
        1: """
            {"total":\(total),"offset":\(offset),"data":[{"subject_id":\(id),"subject_type":2,"type":1,
            "rate":0,"private":true,"ep_status":0,"updated_at":"b"}]}
            """,
    ])
    let profile = try await service.profile()
    await #expect(throws: MediaError.self) { try await service.trackedSubjects(profile) }
}
