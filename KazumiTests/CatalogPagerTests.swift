import Foundation
import KazumiCore
import XCTest
@testable import Kazumi

private actor CatalogServer {
    private(set) var offsets: [Int] = []
    var offline = false
    var gap = 0

    func configure(offline: Bool = false, gap: Int = 0) {
        self.offline = offline
        self.gap = gap
    }

    func fetch(_ cursor: CatalogCursor, _ refresh: Bool) async throws -> CatalogPage {
        offsets.append(cursor.offset)
        try await Task.sleep(for: .milliseconds(20))
        if offline { throw URLError(.notConnectedToInternet) }
        let row: JSONValue = .object([
            "subject": .object(["name": .string("样本"), "id": .int(1)]),
            "count": .int(80),
        ])
        let next = try cursor.page(.object(["data": .array([row]), "total": .int(12)])).next
        let id = cursor.offset + (refresh && gap == 0 ? 10 : 1)
        let entries = cursor.offset < gap ? [] : [1, id, id].map { CatalogEntry(Show(id: $0, title: "样本 \($0)")) }
        return CatalogPage(entries: entries, next: next)
    }
}

@MainActor
final class CatalogPagerTests: XCTestCase {
    func testOpeningOrReturningDoesNotResetLoadedPages() async throws {
        let server = CatalogServer()
        let pager = CatalogPager(.popular, cache: nil, fetch: server.fetch)
        async let opening: Void = pager.open()
        async let repeated: Void = pager.open()
        _ = await (opening, repeated)
        XCTAssertEqual(pager.entries.map(\.id), [1])
        async let more: Void = pager.more()
        async let duplicate: Void = pager.more()
        _ = await (more, duplicate)
        await pager.open()
        let offsets = await server.offsets
        XCTAssertEqual(offsets, [0, 1])
        XCTAssertEqual(pager.entries.map(\.id), [1, 2])
        XCTAssertEqual(pager.next?.offset, 2)
        XCTAssertFalse(pager.loading)
    }

    func testReopeningStalePagesShowsTheirAgeAndExpiresAtOneDay() async throws {
        let server = CatalogServer()
        let pager = CatalogPager(.popular, cache: nil, fetch: server.fetch)
        await pager.open()
        await pager.more()
        let first = try XCTUnwrap(pager.updated)
        await server.configure(offline: true)
        await pager.open(at: first.addingTimeInterval(900))
        XCTAssertEqual(pager.cachedAt, first)
        XCTAssertNotNil(pager.failure)
        XCTAssertEqual(pager.entries.map(\.id), [1, 2])
        await pager.open(at: first.addingTimeInterval(86400))
        XCTAssertNil(pager.cachedAt)
        XCTAssertNil(pager.updated)
        XCTAssertTrue(pager.entries.isEmpty)
        XCTAssertNil(pager.next)
        XCTAssertNotNil(pager.failure)
        let offsets = await server.offsets
        XCTAssertEqual(offsets, [0, 1, 0, 0])
        await server.configure()
        await pager.retry()
        XCTAssertNil(pager.failure)
        XCTAssertEqual(pager.entries.map(\.id), [1, 10])
    }

    func testFailedRefreshKeepsExistingPagesAndCanRetry() async throws {
        let server = CatalogServer()
        let pager = CatalogPager(.popular, cache: nil, fetch: server.fetch)
        await pager.open()
        await pager.more()
        let first = pager.updated
        await server.configure(offline: true)
        await pager.refresh()
        XCTAssertNotNil(pager.failure)
        XCTAssertEqual(pager.updated, first)
        XCTAssertEqual(pager.next?.offset, 2)
        XCTAssertEqual(pager.entries.map(\.id), [1, 2])
        await server.configure()
        await pager.retry()
        XCTAssertNil(pager.failure)
        XCTAssertEqual(pager.next?.offset, 1)
        XCTAssertEqual(pager.entries.map(\.id), [1, 10])
    }

    func testRetryAfterFilteredPagesContinuesRatherThanLooping() async throws {
        let server = CatalogServer()
        await server.configure(gap: 6)
        let pager = CatalogPager(.popular, cache: nil, fetch: server.fetch)
        await pager.open()
        XCTAssertNotNil(pager.failure)
        await pager.retry()
        XCTAssertNil(pager.failure)
        let offsets = await server.offsets
        XCTAssertEqual(offsets, Array(0...6))
        XCTAssertEqual(pager.entries.map(\.id), [1, 7])
    }

    func testFirstPageCacheExpiryAndClearingDuringLoad() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = CatalogCache(root: folder)
        let server = CatalogServer()
        let pager = CatalogPager(.popular, cache: cache, fetch: server.fetch)
        await pager.open()
        await pager.more()
        let restored = CatalogPager(.popular, cache: cache, fetch: server.fetch)
        await restored.open()
        let requests = await server.offsets
        XCTAssertEqual(requests, [0, 1])
        XCTAssertEqual(restored.entries.map(\.id), [1])
        XCTAssertEqual(restored.next?.offset, 1)

        let cursor = CatalogCursor(.popular)
        let saved = await cache.catalog(cursor)
        let old = try XCTUnwrap(saved.page)
        await cache.clear()
        await cache.store(old, generation: saved.generation)
        let cleared = await cache.catalog(cursor)
        XCTAssertNil(cleared.page)
        let yesterday = Date().addingTimeInterval(-86400)
        let daily = CatalogCursor(.daily, now: yesterday)
        let page = CatalogPage(entries: old.page.entries, next: nil)
        await cache.store(.init(cursor: daily, page: page, date: yesterday), generation: cleared.generation)
        let today = await cache.catalog(CatalogCursor(.daily))
        XCTAssertNil(today.page)
    }

    func testRefreshCancelsAnOlderAppend() async throws {
        let server = CatalogServer()
        let pager = CatalogPager(.popular, cache: nil, fetch: server.fetch)
        await pager.open()
        let append = Task { await pager.more() }
        let deadline = ContinuousClock.now + .seconds(2)
        while !pager.loading, ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertTrue(pager.loading)
        await pager.refresh()
        await append.value
        XCTAssertNil(pager.failure)
        XCTAssertEqual(pager.entries.map(\.id), [1, 10])
        XCTAssertEqual(pager.next?.offset, 1)
    }
}
