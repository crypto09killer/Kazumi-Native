import Foundation
import Testing
@testable import KazumiCore

private func sampleDate(_ value: String) throws -> Date {
    try #require(ISO8601DateFormatter().date(from: value + "T12:00:00Z"))
}

private func cursor(_ feed: CatalogFeed) throws -> CatalogCursor {
    CatalogCursor(feed, now: try sampleDate("2026-01-08"), timeZone: .gmt)
}

private func item(_ id: Int, _ date: String, watching: Int = 0, rank: Int = 1) -> JSONValue {
    .object([
        "id": .int(id), "name": .string("样本 \(id)"), "date": .string(date),
        "rating": .object(["rank": .int(rank)]),
        "collection": .object(["doing": .int(watching)]),
    ])
}

@Test func dateCursorAdvancesPastInvalidDuplicatesFutureAndYearBoundary() throws {
    let start = try cursor(.latest)
    let nodes: [JSONValue] = [
        item(1, "2026-01-09"), item(2, "2026-01-01"), item(3, "2026-01-08"), item(3, "2026-01-08"),
        item(5, "2026-01-00"), item(6, ""), item(7, "2025-12-28"), .null,
    ]
    let first = try start.page(.object(["data": .array(nodes), "total": .int(9)]))
    #expect(first.entries.map(\.id) == [3, 2])
    let second = try #require(first.next)
    #expect(second.offset == 8)
    let last = try second.page(.object(["data": .array([item(8, "2026-01-10")]), "total": .int(9)]))
    #expect(last.entries.isEmpty)
    let previous = try #require(last.next)
    #expect(previous.offset == 0)
    #expect(previous.month == 12 && previous.year == 2025)
    #expect(previous.cutoff == start.cutoff)
    let query = try #require(Bangumi.shared.catalogRequest(previous).url?.query())
    #expect(query.contains("sort=date") && query.contains("year=2025") && query.contains("month=12"))
    let feb = CatalogCursor(.latest, now: try sampleDate("2025-03-01"), timeZone: .gmt)
    let february = try #require(feb.page(.object(["data": .array([])])).next)
    let febPage = try february.page(.object(["data": .array([item(10, "2025-02-29"), item(11, "2025-02-28")])]))
    #expect(febPage.entries.map(\.id) == [11])
}

@Test func broadcastsUseTheRequestedDayAndActualWatchingCount() throws {
    let days: JSONValue = .array([
        .object([
            "weekday": .object(["id": .int(4)]),
            "items": .array([item(1, "", watching: 21), item(2, "", watching: 75)]),
        ]),
        .object([
            "weekday": .object(["id": .int(5)]),
            "items": .array([item(3, "", watching: 97), item(1, "", watching: 21)]),
        ]),
    ])
    let today = try cursor(.daily).page(days)
    #expect(today.entries.map(\.id) == [2, 1])
    #expect(today.entries.first?.activity == 75)
    let week = try cursor(.weekly).page(days)
    #expect(week.entries.map(\.id) == [3, 2, 1])
    #expect(week.next == nil)
    #expect(throws: MediaError.self) { try cursor(.daily).page(.array([])) }
}

@Test func chartRoutesKeepServiceOrderAndHandleMissingDates() throws {
    let trending: JSONValue = .object([
        "data": .array([
            .object(["subject": item(50, ""), "count": .int(450)]),
            .object(["subject": item(40, ""), "count": .int(321)]),
        ]), "total": .int(90),
    ])
    let page = try cursor(.popular).page(trending)
    #expect(page.next?.offset == 2)
    #expect(page.entries.map(\.id) == [50, 40])
    #expect(page.entries.last?.activity == 321)
    let more = try #require(page.next)
    #expect(try Bangumi.shared.catalogRequest(more).url?.host() == "next.bgm.tv")
    let ranked: JSONValue = .object([
        "data": .array([
            item(5, "2019-03-04", rank: 2), item(7, "2026-01-04", rank: 8), item(8, "2026-01-02", rank: 0),
            item(9, "2026-01-00", rank: 10),
        ]), "total": .int(4),
    ])
    #expect(try cursor(.annual).page(ranked).entries.map(\.id) == [7])
    #expect(try cursor(.acclaimed).page(ranked).entries.map(\.id) == [5, 7, 9])
    #expect(try Bangumi.shared.catalogRequest(cursor(.annual)).url?.query()?.contains("year=2026") == true)
    #expect(throws: MediaError.self) { try cursor(.latest).page(.null) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["KAZUMI_NETWORK_TESTS"] == "1"))
func onlineCatalogPagesHaveRealContinuations() async throws {
    for feed in CatalogFeed.allCases {
        var request = CatalogCursor(feed)
        var entries = [CatalogEntry]()
        for step in 0..<4 {
            let page = try await Bangumi.shared.catalog(request)
            print(
                "目录验证", feed, step, page.entries.count, "条", page.entries.first?.show.date ?? "",
                page.entries.last?.show.date ?? "")
            guard let next = page.next else {
                entries += page.entries
                break
            }
            #expect(next != request)
            if !entries.isEmpty, !page.entries.isEmpty {
                #expect(page.entries.contains { !entries.map(\.id).contains($0.id) })
                if feed == .latest { #expect(entries.last!.show.date >= page.entries.first!.show.date) }
                break
            }
            entries += page.entries
            request = next
        }
        #expect(!entries.isEmpty)
    }
}
