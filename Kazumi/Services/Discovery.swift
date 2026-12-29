import Foundation
import KazumiCore
import Network
import Observation

enum DiscoveryPart: String, Sendable, CaseIterable {
    case trends, season, ranking, calendar
    #if os(macOS)
    case latest
    #endif
}

struct DiscoveryItems: Codable, Sendable {
    var trends: [Show] = []
    var season: [Show] = []
    var ranking: [Show] = []
    var days: [BroadcastDay] = []
    var fetched: Date?  // Older snapshots recorded one date for all four sections.
    var updates: [String: Date]?
    var deadlines: [String: Date]?
    var cacheNamespace: String?
    #if os(macOS)
    // Missing in older snapshots. Only the first page of each chart is persisted.
    var latest: [Show]?
    var cursors: [String: MacCatalogCursor]?
    #endif

    func today(_ day: Int = BroadcastDay.today()) -> [Show] { days.first { $0.id == day }?.shows ?? [] }

    func hasContent(_ part: DiscoveryPart) -> Bool {
        switch part {
        case .trends: !trends.isEmpty
        case .season: !season.isEmpty
        case .ranking: !ranking.isEmpty
        case .calendar: !days.isEmpty
        #if os(macOS)
        case .latest: latest?.isEmpty == false
        #endif
        }
    }

    private func state(_ part: DiscoveryPart, at now: Date) -> CatalogFreshness {
        guard let date = updates?[part.rawValue] ?? fetched else { return .expired }
        return CatalogFreshness.state(date, now: now, validUntil: deadlines?[part.rawValue])
    }

    func oldestStaleDate(_ parts: Set<DiscoveryPart>, at now: Date = Date()) -> Date? {
        parts.compactMap { part -> Date? in
            guard hasContent(part), state(part, at: now) != .expired, !fresh(part, at: now) else { return nil }
            return updates?[part.rawValue] ?? fetched
        }.min()
    }

    @discardableResult
    mutating func discardExpired(at now: Date = Date(), keepingUnstamped: Bool = false) -> Set<DiscoveryPart> {
        var removed = Set<DiscoveryPart>()
        for part in DiscoveryPart.allCases where state(part, at: now) == .expired {
            if keepingUnstamped && updates?[part.rawValue] == nil && fetched == nil { continue }
            if hasContent(part) { removed.insert(part) }
            updates?[part.rawValue] = nil
            deadlines?[part.rawValue] = nil
            #if os(macOS)
            cursors?[part.rawValue] = nil
            #endif
            switch part {
            case .trends: trends = []
            case .season: season = []
            case .ranking: ranking = []
            case .calendar: days = []
            #if os(macOS)
            case .latest: latest = nil
            #endif
            }
        }
        return removed
    }

    func matchingTitle(_ query: SearchOptions, at now: Date = Date()) -> [Show] {
        guard query.simpleTitle else { return [] }
        var visible = self
        visible.discardExpired(at: now)
        var values = visible.trends + visible.ranking + visible.season + visible.days.flatMap(\.shows)
        #if os(macOS)
        values += visible.latest ?? []
        #endif
        let word = query.keyword.trimmed
        return values.filter {
            $0.id > 0
                && ($0.title.localizedCaseInsensitiveContains(word)
                    || $0.original.localizedCaseInsensitiveContains(word))
        }.unique()
    }

    func fresh(_ part: DiscoveryPart, at now: Date = Date()) -> Bool {
        guard let date = updates?[part.rawValue] ?? fetched, hasContent(part) else { return false }
        if part == .calendar, !Calendar.current.isDate(date, inSameDayAs: now) { return false }
        #if os(macOS)
        if part == .latest, !Calendar.current.isDate(date, inSameDayAs: now) { return false }
        #endif
        if part == .season, Season(date: date) != Season(date: now) { return false }
        return state(part, at: now) == .fresh
    }

    mutating func merge(
        _ response: Discovery.Response, for part: DiscoveryPart, date: Date = Date(), validUntil: Date? = nil
    ) throws {
        // Public charts and the weekly schedule have no user filters. An empty
        // payload must not evict a populated snapshot or mark it as refreshed.
        switch (part, response) {
        case (.calendar, .days(let days)):
            guard days.contains(where: { !$0.shows.isEmpty }) else { throw MediaError.unexpectedData }
        case (.trends, .shows(let shows)), (.season, .shows(let shows)), (.ranking, .shows(let shows)):
            guard !shows.isEmpty else { throw MediaError.unexpectedData }
        #if os(macOS)
        case (.latest, .chart(let page)), (.trends, .chart(let page)), (.ranking, .chart(let page)):
            guard !page.shows.isEmpty else { throw MediaError.unexpectedData }
        #endif
        default: throw MediaError.unexpectedData
        }
        if let fetched, updates == nil {
            updates = Dictionary(
                uniqueKeysWithValues: DiscoveryPart.allCases.filter(hasContent).map { ($0.rawValue, fetched) })
        }
        fetched = nil
        switch (part, response) {
        case (.trends, .shows(let values)): trends = values.unique()
        case (.season, .shows(let values)): season = values.unique()
        case (.ranking, .shows(let values)): ranking = values.unique()
        #if os(macOS)
        case (.trends, .chart(let page)): trends = page.shows.unique()
        case (.ranking, .chart(let page)): ranking = page.shows.unique()
        case (.latest, .chart(let page)): latest = page.shows.unique()
        #endif
        case (.calendar, .days(let values)): days = values
        default: throw MediaError.unexpectedData
        }
        #if os(macOS)
        if case .chart(let page) = response {
            if cursors == nil { cursors = [:] }
            cursors?[part.rawValue] = page.next
        }
        #endif
        if updates == nil { updates = [:] }
        updates?[part.rawValue] = date
        if deadlines == nil { deadlines = [:] }
        deadlines?[part.rawValue] = validUntil
    }
}

private actor DiscoveryDisk {
    private let file: URL?
    private var lastWrite = -1
    init(file: URL?) { self.file = file }

    // Keep one alternate snapshot alongside the original. This also bounds
    // storage when the user changes the custom base repeatedly.
    private var alternate: URL? { file?.appendingPathExtension("mirror") }

    func read(namespace: String?) -> DiscoveryItems? {
        func load(_ url: URL?, scope: String?) -> DiscoveryItems? {
            guard let url, let data = try? Data(contentsOf: url),
                var items = try? JSONDecoder().decode(DiscoveryItems.self, from: data),
                items.cacheNamespace == scope
            else { return nil }
            items.discardExpired()
            return items
        }
        guard let namespace, var saved = load(alternate, scope: namespace) else {
            return load(file, scope: nil)
        }
        // A mirror can have just one usable chart. Fill other sections from
        // the official snapshot without relabelling them as freshly loaded.
        let missing = DiscoveryPart.allCases.filter { !saved.hasContent($0) }
        guard !missing.isEmpty, let original = load(file, scope: nil) else { return saved }
        for part in missing where original.hasContent(part) {
            let key = part.rawValue
            guard let date = original.updates?[key] ?? original.fetched else { continue }
            let response: Discovery.Response
            switch part {
            case .trends: response = .shows(original.trends)
            case .season: response = .shows(original.season)
            case .ranking: response = .shows(original.ranking)
            case .calendar: response = .days(original.days)
            #if os(macOS)
            case .latest:
                response = .chart(
                    MacCatalogPage(shows: original.latest ?? [], next: original.cursors?[key] ?? .end))
            #endif
            }
            try? saved.merge(response, for: part, date: date, validUntil: original.deadlines?[key])
            #if os(macOS)
            if let cursor = original.cursors?[key] {
                if saved.cursors == nil { saved.cursors = [:] }
                saved.cursors?[key] = cursor
            }
            #endif
        }
        return saved
    }

    func write(_ items: DiscoveryItems, revision: Int) {
        guard let file = items.cacheNamespace == nil ? file : alternate, revision > lastWrite else { return }
        lastWrite = revision
        // Unstamped records may still be visible after clearing the disk cache.
        // Avoid saving them again when a different tab fetches another section.
        var snapshot = items
        snapshot.discardExpired()
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
    }

    func diskUsage() throws -> Int64 {
        try [file, alternate].compactMap { $0 }.reduce(0) { try $0 + CacheFiles.bytes(at: $1) }
    }

    func clear(revision: Int) throws {
        guard let file, revision > lastWrite else { return }
        lastWrite = revision
        for url in [file, alternate].compactMap({ $0 }) where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

/// A failed chart should not block the calendar or discard cached shelves.
/// Concurrent tabs that need the same section share a single request.
@MainActor @Observable
final class Discovery {
    enum Response: Sendable {
        case shows([Show]), days([BroadcastDay])
        #if os(macOS)
        case chart(MacCatalogPage)
        #endif
    }
    typealias Fetch = @Sendable (DiscoveryPart) async throws -> Response

    private(set) var items = DiscoveryItems()
    private(set) var revision = 0
    private(set) var offline = false
    private(set) var canPrefetchCovers = false
    private(set) var standbyNetwork: StandbyNetwork = .unavailable
    private var failures: [DiscoveryPart: String] = [:]
    private var cleared = Set<DiscoveryPart>()
    private var pending: [DiscoveryPart: Task<Void, Never>] = [:]
    private var restoring: Task<DiscoveryItems?, Never>?
    @ObservationIgnored private let monitor: NWPathMonitor?
    @ObservationIgnored private let routing: CatalogRouting
    @ObservationIgnored private var networkObserver: Task<Void, Never>?
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored private var interrupted = Set<DiscoveryPart>()
    private(set) var epoch: NetworkEpoch
    @ObservationIgnored private let disk: DiscoveryDisk
    @ObservationIgnored private var namespace: String?
    @ObservationIgnored private let fetch: Fetch?
    @ObservationIgnored private var generation = UUID()
    #if os(macOS)
    @ObservationIgnored private var streams: [MacChart: MacCatalogStream] = [:]

    func stream(_ chart: MacChart) -> MacCatalogStream {
        if let stream = streams[chart] { return stream }
        let stream = MacCatalogStream()
        stream.reset(chart.seed(items))
        streams[chart] = stream
        return stream
    }
    #endif

    init(
        cache: URL? = LocalFiles.discovery, observePath: Bool = true,
        routing: CatalogRouting? = nil, fetch: Fetch? = nil
    ) {
        let routes = routing ?? (observePath ? .shared : CatalogRouting())
        self.routing = routes
        epoch = routes.snapshot.epoch
        namespace = routes.snapshot.catalogSources.cacheNamespace
        let disk = DiscoveryDisk(file: cache)
        self.disk = disk
        self.fetch = fetch
        monitor = observePath ? NWPathMonitor() : nil
        if !observePath {
            standbyNetwork = .unmetered
            canPrefetchCovers = true
        }
        if cache != nil { restoring = Task { [namespace] in await disk.read(namespace: namespace) } }
        let signals = routes.changes()
        networkObserver = Task { [weak self] in
            for await _ in signals {
                guard let self, !Task.isCancelled else { return }
                self.updateNetwork(routes.snapshot)
            }
        }
        monitor?.pathUpdateHandler = { path in routes.observe(NetworkPathFingerprint(path)) }
        monitor?.start(queue: DispatchQueue(label: "app.kazuminative.network"))
    }

    private func updateNetwork(_ snapshot: NetworkSnapshot) {
        if let path = snapshot.path {
            offline = path.status == .unsatisfied
            let available = path.status == .satisfied && !path.constrained
            canPrefetchCovers = snapshot.catalogEnabled && available && !path.metered
            standbyNetwork = available ? (path.metered ? .metered : .unmetered) : .unavailable
        }
        guard epoch != snapshot.epoch else { return }
        epoch = snapshot.epoch
        recovery?.cancel()
        if namespace != snapshot.catalogSources.cacheNamespace {
            interrupted.formUnion(DiscoveryPart.allCases.filter { items.hasContent($0) })
            generation = UUID()
            namespace = snapshot.catalogSources.cacheNamespace
            restoring?.cancel()
            restoring = Task { [disk, namespace] in await disk.read(namespace: namespace) }
            items = DiscoveryItems()
            revision &+= 1
            #if os(macOS)
            for (chart, stream) in streams { stream.reset(chart.seed(items)) }
            #endif
        }
        interrupted.formUnion(pending.keys)
        for job in pending.values { job.cancel() }
        pending.removeAll()
        #if os(macOS)
        for stream in streams.values { stream.networkChanged() }
        #endif
        guard snapshot.catalogEnabled, !offline, snapshot.path?.status != .requiresConnection,
            !failures.isEmpty || !interrupted.isEmpty
        else { return }
        recovery = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard let self, self.routing.snapshot.epoch == snapshot.epoch, !Task.isCancelled else { return }
            let parts = self.interrupted.union(self.failures.keys)
            await self.load(parts, refresh: true)
        }
    }

    isolated deinit {
        monitor?.cancel()
        networkObserver?.cancel()
        recovery?.cancel()
        restoring?.cancel()
        for task in pending.values { task.cancel() }
    }

    func loading(_ parts: Set<DiscoveryPart>) -> Bool {
        !parts.isEmpty && (restoring != nil || !parts.isDisjoint(with: pending.keys))
    }

    func issue(_ parts: Set<DiscoveryPart>) -> String? {
        if let error = DiscoveryPart.allCases.lazy.filter(parts.contains).compactMap({ self.failures[$0] }).first {
            return error
        }
        return cleared.isDisjoint(with: parts) ? nil : "已清除缓存，可重新载入。"
    }

    func retry(_ parts: Set<DiscoveryPart>) async {
        await load(parts.intersection(cleared.union(failures.keys)), refresh: true)
    }

    func load(_ parts: Set<DiscoveryPart>, refresh: Bool = false) async {
        guard !parts.isEmpty, !Task.isCancelled else { return }
        updateNetwork(routing.snapshot)
        let key = generation
        if let read = restoring {
            let saved = await read.value
            guard key == generation, !Task.isCancelled else { return }
            if restoring != nil {
                if let saved {
                    items = saved
                    #if os(macOS)
                    for (chart, stream) in streams { stream.reset(chart.seed(saved)) }
                    #endif
                    revision &+= 1
                }
                restoring = nil
            }
        }
        // A tab can outlive both the disk TTL and a shorter server deadline.
        // Content left on screen by an explicit disk clear has no timestamp.
        var visible = items
        let expired = visible.discardExpired(keepingUnstamped: true)
        if !expired.isEmpty {
            items = visible
            #if os(macOS)
            for (chart, stream) in streams where expired.contains(chart.part) {
                stream.reset(chart.seed(visible))
            }
            #endif
            revision &+= 1
        }
        guard epoch == routing.snapshot.epoch else { return }
        let requestEpoch = epoch
        var requests: [Task<Void, Never>] = []
        for part in DiscoveryPart.allCases where parts.contains(part) {
            if let job = pending[part] {
                requests.append(job)
                continue
            }
            let resume = interrupted.remove(part) != nil
            guard refresh || resume || !items.fresh(part) else { continue }
            guard routing.snapshot.catalogEnabled else {
                failures[part] = "已关闭在线番剧资料与海报，可在“网络与缓存”中开启。"
                continue
            }
            guard !offline else {
                failures[part] = NetworkFailure(.offline).localizedDescription
                continue
            }
            guard routing.route != .invalid else {
                failures[part] = NetworkFailure(.policy, proxy: true).localizedDescription
                continue
            }
            failures[part] = nil
            cleared.remove(part)
            let api = Bangumi.shared.scoped()
            let began = Date()
            let job = Task { [weak self, fetch] in
                do {
                    try Task.checkCancellation()
                    guard self?.routing.snapshot.epoch == requestEpoch else { return }
                    let result: Response
                    if let fetch {
                        result = try await fetch(part)
                    } else {
                        result = try await Self.fetchPart(part, api: api, epoch: requestEpoch)
                    }
                    guard let self, self.generation == key, self.routing.snapshot.epoch == requestEpoch,
                        !Task.isCancelled
                    else { return }
                    try self.items.merge(result, for: part, date: began, validUntil: api.operation?.cacheExpiry)
                    self.items.cacheNamespace = self.namespace
                    #if os(macOS)
                    for (chart, stream) in self.streams where chart.part == part {
                        stream.reset(chart.seed(self.items))
                    }
                    #endif
                    self.pending[part] = nil
                    self.revision &+= 1
                    await self.disk.write(self.items, revision: self.revision)
                } catch {
                    guard let self, self.generation == key, self.routing.snapshot.epoch == requestEpoch else {
                        return
                    }
                    self.pending[part] = nil
                    if !Task.isCancelled, NetworkFailure.classify(error).kind != .cancelled {
                        self.failures[part] = readableError(error)
                    }
                }
            }
            requests.append(job)
            pending[part] = job
        }
        for job in requests { await job.value }
    }

    func diskUsage() async throws -> Int64 { try await disk.diskUsage() }

    func clearDiskCache() async throws {
        generation = UUID()
        recovery?.cancel()
        interrupted.removeAll()
        restoring?.cancel()
        restoring = nil
        for job in pending.values { job.cancel() }
        pending.removeAll()
        #if os(macOS)
        for stream in streams.values { stream.cancel() }
        #endif
        failures.removeAll()
        cleared = Set(DiscoveryPart.allCases.filter { !items.hasContent($0) })
        items.fetched = nil
        items.updates = nil
        items.deadlines = nil
        revision &+= 1
        try await disk.clear(revision: revision)
    }

    private nonisolated static func fetchPart(
        _ part: DiscoveryPart, api: Bangumi, epoch: NetworkEpoch
    ) async throws -> Response {
        switch part {
        #if os(macOS)
        case .trends, .ranking, .latest:
            let cursor: MacCatalogCursor =
                part == .latest ? .newest() : part == .ranking ? .ranking(0) : .popular(0)
            let page = try await api.catalogPage(from: cursor)
            return .chart(page)
        #else
        case .trends, .ranking:
            // Fill the full gallery's first page with the same request as its
            // home shelf. Opening a shelf must not repeat a cold network fetch.
            let cursor = CatalogCursor(part == .trends ? .popular : .acclaimed)
            let cache = CatalogCache.shared
            let saved = await cache.catalog(cursor)
            let began = Date()
            do {
                let page = try await api.catalog(cursor, refresh: true)
                try Task.checkCancellation()
                guard !page.entries.isEmpty else { throw MediaError.unexpectedData }
                await cache.store(
                    .init(
                        cursor: cursor, page: page, date: began,
                        validUntil: api.operation?.cacheExpiry), generation: saved.generation, epoch: epoch)
                return .shows(page.entries.prefix(24).map(\.show))
            } catch {
                try Task.checkCancellation()
                guard part == .trends, NetworkFailure.classify(error).permitsAlternate else { throw error }
                // General search heat has a different order, so never use
                // this fallback as the starting cursor for the monthly chart.
                return .shows(try await api.search(.init(sort: .heat)).items)
            }
        #endif
        case .season: return .shows(try await api.search(.init(season: Season(), sort: .heat), limit: 48).items)
        case .calendar: return .days(try await api.calendar())
        }
    }
}
