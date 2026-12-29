import Foundation

public struct Bangumi: Sendable {
    public static let shared = Bangumi()
    public let http: HTTPClient
    public let operation: CatalogOperation?

    public init(http: HTTPClient = .shared, operation: CatalogOperation? = nil) {
        self.http = http
        self.operation = operation
    }

    public func scoped() -> Self {
        if operation != nil { return self }
        return Self(http: http, operation: CatalogOperation(routing: http.routing))
    }

    func request(
        _ path: String, parameters: [String: String] = [:], body: JSONValue? = nil,
        token: String? = nil, next: Bool = false
    ) throws -> URLRequest {
        let base = next ? "https://next.bgm.tv" : "https://api.bgm.tv"
        let url = try WebAddress.adding(parameters, to: WebAddress.checked(base + path))
        var request = URLRequest(url: url)
        request.setValue(HTTPClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try body.encoded()
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token { try request.authorize(token, host: "api.bgm.tv") }
        return request
    }

    public func trending() async throws -> [Show] {
        let scoped = self.scoped()
        let query = try request("/p1/trending/subjects", parameters: ["type": "2", "limit": "24"], next: true)
        do {
            return try await scoped.read(query, reserve: .seconds(3), retry: false) { data in
                let shows = data["data"].items.compactMap { Show(json: $0["subject"]) }
                guard !shows.isEmpty else { throw MediaError.unexpectedData }
                return shows
            }
        } catch {
            try Task.checkCancellation()
            guard NetworkFailure.classify(error).permitsAlternate else { throw error }
            return try await scoped.search(SearchOptions(sort: .heat)).items
        }
    }

    public func calendar() async throws -> [BroadcastDay] {
        try await read(request("/calendar")) { data in
            var seen = Set<Int>()
            let parsed = data.items.compactMap { day -> BroadcastDay? in
                guard let n = day["weekday"]["id"].int, (1...7).contains(n), seen.insert(n).inserted,
                    case .array = day["items"]
                else { return nil }
                let shows = day["items"].items.compactMap(Show.init(json:)).sorted {
                    ($0.votes ?? 0) > ($1.votes ?? 0)
                }
                return BroadcastDay(id: n, shows: shows)
            }
            guard parsed.count == data.items.count, parsed.contains(where: { !$0.shows.isEmpty }) else {
                throw MediaError.unexpectedData
            }
            return parsed
        }
    }

    public struct SearchPage: Sendable {
        public let items: [Show]
        public let next: Int?
        public var limited = false
    }

    public func search(_ options: SearchOptions, offset: Int = 0, limit: Int = 24) async throws -> SearchPage {
        guard (0...1_000_000).contains(offset), (1...100).contains(limit) else { throw MediaError.unexpectedData }
        let query = try request(
            "/v0/search/subjects", parameters: ["offset": String(offset), "limit": String(limit)],
            body: options.body)
        let scoped = self.scoped()
        let canFallback =
            offset == 0 && options.tag == nil
            && (options.simpleTitle
                || (options.keyword.nonEmpty == nil && options.season != nil && options.sort == .heat))
        do {
            return try await scoped.read(
                query, category: .search, reserve: canFallback ? .seconds(3) : .zero,
                retry: false
            ) { data in
                guard case .array(let nodes) = data["data"] else { throw MediaError.unexpectedData }
                let hasMore =
                    !nodes.isEmpty
                    && (data["total"].int.map { offset + nodes.count < $0 } ?? (nodes.count == limit))
                let shows = nodes.compactMap(Show.init(json:))
                guard nodes.isEmpty || !shows.isEmpty else { throw MediaError.unexpectedData }
                return SearchPage(items: shows, next: hasMore ? offset + nodes.count : nil)
            }
        } catch {
            try Task.checkCancellation()
            guard canFallback, NetworkFailure.classify(error).transient else { throw error }
            if let word = options.keyword.nonEmpty {
                return try await scoped.searchTitle(word, limit: min(25, limit))
            }
            if let season = options.season {
                return try await scoped.seasonalFallback(season, limit: limit)
            }
            throw error
        }
    }

    private func searchTitle(_ word: String, limit: Int) async throws -> SearchPage {
        var query = try request(
            "/search/subject/" + word.queryEncoded,
            parameters: ["type": "2", "responseGroup": "large", "start": "0", "max_results": String(limit)])
        query.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        return try await read(query, category: .search, retry: false) { result in
            guard case .array(let rows) = result["list"] else {
                if result["results"].int == 0 { return SearchPage(items: [], next: nil, limited: true) }
                throw MediaError.unexpectedData
            }
            let shows = rows.compactMap(Show.init(json:))
            guard rows.isEmpty || !shows.isEmpty else { throw MediaError.unexpectedData }
            // The two search APIs rank differently. Do not mix their cursors.
            return SearchPage(items: shows, next: nil, limited: true)
        }
    }

    private func seasonalFallback(_ season: Season, limit: Int) async throws -> SearchPage {
        let month = (season.quarter - 1) * 3 + 1
        var items: [Show] = []
        // This compatibility path is only used after a timeout. Keep all
        // three month reads within the remaining operation budget.
        for n in month..<(month + 3) {
            try Task.checkCancellation()
            let query = try request(
                "/v0/subjects",
                parameters: [
                    "type": "2", "sort": "rank", "year": String(season.year), "month": String(n), "limit": "50",
                ])
            do {
                let batch = try await read(query, retry: false) { page in
                    guard case .array(let rows) = page["data"] else { throw MediaError.unexpectedData }
                    return rows.compactMap(Show.init(json:))
                }
                items += batch
            } catch {
                guard NetworkFailure.classify(error).permitsAlternate else { throw error }
                if operation?.budget.remaining == .zero { break }
            }
        }
        try Task.checkCancellation()
        if items.isEmpty, season == Season() { items = try await calendar().flatMap(\.shows) }
        let matching = items.unique().filter { $0.date >= season.start && $0.date < season.end }
            .sorted { ($0.votes ?? 0, $0.id) > ($1.votes ?? 0, $1.id) }
        guard !matching.isEmpty else { throw NetworkFailure(.connect) }
        return SearchPage(items: Array(matching.prefix(limit)), next: nil, limited: true)
    }

    public func topRanked() async throws -> [Show] {
        try await read(request("/v0/subjects", parameters: ["type": "2", "sort": "rank", "limit": "24"])) { data in
            let result = data["data"].items.compactMap(Show.init(json:))
            guard !result.isEmpty else { throw MediaError.unexpectedData }
            return result
        }
    }

    public func detail(_ id: Int) async throws -> Show {
        guard id > 0 else { throw MediaError.unexpectedData }
        return try await read(request("/v0/subjects/\(id)")) { data in
            guard let item = Show(json: data), item.id == id else { throw MediaError.unexpectedData }
            return item
        }
    }

    public func related(_ id: Int) async throws -> [Show] {
        try await read(request("/v0/subjects/\(id)/subjects")) { data in
            guard case .array(let rows) = data,
                rows.allSatisfy({ ($0["id"].int ?? 0) > 0 })
            else { throw MediaError.unexpectedData }
            return rows.compactMap(Show.init(json:)).unique()
        }
    }

    public func credits(_ id: Int, staff: Bool) async throws -> [Credit] {
        try await read(request("/v0/subjects/\(id)/" + (staff ? "persons" : "characters"))) { data in
            guard case .array(let rows) = data else { throw MediaError.unexpectedData }
            var seen = Set<Int>()
            let list = rows.compactMap { node -> Credit? in
                guard let id = node["id"].int, id > 0, let name = node["name"].text.nonEmpty,
                    seen.insert(id).inserted
                else {
                    return nil
                }
                let actor = node["actors"].items.first?["name"].text.nonEmpty
                let job = actor.map { "配音 · " + $0 } ?? node["relation"].text
                return Credit(
                    id: id, name: name, job: job, avatar: Show.picture(node["images"]["medium"].text), person: staff
                )
            }
            guard rows.isEmpty || !list.isEmpty else { throw MediaError.unexpectedData }
            return list
        }
    }

    public func episodes(_ id: Int) async throws -> [Episode] {
        guard id > 0 else { throw MediaError.unexpectedData }
        let scoped = self.scoped()
        do {
            return try await scoped.episodePages(id)
        } catch {
            try Task.checkCancellation()
            guard NetworkFailure.classify(error).transient else { throw error }
            return try await scoped.read(request("/subject/\(id)/ep"), category: .publicEpisodes, retry: false) {
                other in
                guard other["id"].int == id, case .array = other["eps"] else { throw MediaError.unexpectedData }
                return Self.mainEpisodes(other["eps"].items)
            }
        }
    }

    static func mainEpisodes(_ rows: [JSONValue]) -> [Episode] {
        var seen = Set<Int>()
        return rows.filter { row in
            guard let id = row["id"].int, id > 0, row["type"].int == 0 else { return false }
            return seen.insert(id).inserted
        }
        .sorted {
            ($0["sort"].number ?? .greatestFiniteMagnitude) < ($1["sort"].number ?? .greatestFiniteMagnitude)
        }
        .enumerated().compactMap { index, row in
            guard let id = row["id"].int else { return nil }
            return Self.episode(row, id: id, number: index + 1)
        }
    }

    private static func episode(_ row: JSONValue, id: Int, number: Int) -> Episode {
        let duration = row["duration"].text.split(separator: ":").compactMap { Int($0) }
        var seconds = row["duration_seconds"].int
        if seconds == nil, duration.count == 3, (0...99).contains(duration[0]),
            (0...59).contains(duration[1]), (0...59).contains(duration[2])
        {
            seconds = duration[0] * 3600 + duration[1] * 60 + duration[2]
        }
        return Episode(
            id: id, number: number, title: row["name_cn"].text.nonEmpty ?? row["name"].text.trimmed,
            date: row["airdate"].text, duration: seconds, synopsis: row["desc"].text.trimmed,
            ordinal: row["sort"].text.nonEmpty ?? String(number))
    }

    private func episodePages(_ id: Int) async throws -> [Episode] {
        var results: [Episode] = []
        var seen = Set<Int>()
        var offset = 0
        var expectedTotal: Int?
        repeat {
            let query = try request(
                "/v0/episodes",
                parameters: [
                    "subject_id": String(id), "type": "0", "limit": "100", "offset": String(offset),
                ])
            let position = offset
            let expected = expectedTotal
            let previousIDs = seen
            let page: (rows: [JSONValue], total: Int?) = try await read(
                query, category: .publicEpisodes, reserve: offset == 0 ? .seconds(2) : .zero, retry: false
            ) { data in
                var ids = previousIDs
                guard case .array(let rows) = data["data"], rows.count <= 100,
                    data["offset"] == .null || data["offset"].int == position,
                    rows.allSatisfy({ row in
                        guard let episodeID = row["id"].int, episodeID > 0, ids.insert(episodeID).inserted else {
                            return false
                        }
                        return (row["subject_id"] == .null || row["subject_id"].int == id)
                            && (row["type"] == .null || row["type"].int == 0)
                    })
                else { throw MediaError.unexpectedData }
                let total = data["total"].int
                guard data["total"] == .null || total != nil, expected == nil || expected == total,
                    total.map({ $0 >= position + rows.count && $0 <= 5000 && (!rows.isEmpty || $0 == position) })
                        ?? true
                else { throw MediaError.unexpectedData }
                return (rows, total)
            }
            expectedTotal = page.total
            for node in page.rows {
                guard let episodeID = node["id"].int else { throw NetworkFailure(.invalidData) }
                seen.insert(episodeID)
                results.append(Self.episode(node, id: episodeID, number: results.count + 1))
            }
            offset += page.rows.count
            if offset >= (page.total ?? offset) { return results }
            guard !page.rows.isEmpty else { throw NetworkFailure(.invalidData) }
            try Task.checkCancellation()
        } while offset < 5000
        throw NetworkFailure(.invalidData)
    }
}

extension SearchOptions {
    public var simpleTitle: Bool {
        guard let word = keyword.nonEmpty, word != ".", word != "..", word.count <= 180 else { return false }
        return sort == .match && tag == nil && year == nil && season == nil
    }
}

public extension Array where Element: Identifiable {
    func unique() -> Self {
        var seen = Set<Element.ID>()
        return filter { seen.insert($0.id).inserted }
    }
}
