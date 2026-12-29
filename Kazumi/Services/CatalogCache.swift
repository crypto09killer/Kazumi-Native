import CryptoKit
import Foundation
import KazumiCore

extension PublicCatalogSources {
    /// Mirror-compatible replies share a separate namespace. Switching back
    /// never promotes a mirror's cache to an official response.
    var cacheNamespace: String? {
        guard mode != .original, let mirror else { return nil }
        return SHA256.hash(data: Data(mirror.absoluteString.utf8)).prefix(16)
            .map { String(format: "%02x", $0) }.joined()
    }
}

/// A completion and the SwiftUI notification can observe the same handover
/// in either order. Only the first observer should ask for a replacement.
struct CatalogHandover {
    private var epoch: NetworkEpoch
    init(_ epoch: NetworkEpoch = CatalogRouting.shared.snapshot.epoch) { self.epoch = epoch }

    mutating func consume(_ current: NetworkEpoch = CatalogRouting.shared.snapshot.epoch) -> Bool {
        guard epoch != current else { return false }
        epoch = current
        return true
    }
}

struct CachedSearch: Codable, Sendable {
    var limited: Bool? = nil
    let items: [Show]
    let next: Int?
    let date: Date
    var validUntil: Date? = nil
}

extension CatalogCursor {
    func allowsSnapshot(from saved: CatalogCursor) -> Bool {
        guard feed == saved.feed else { return false }
        switch feed {
        case .daily, .weekly: return cutoff == saved.cutoff
        case .annual: return year == saved.year
        default: return true
        }
    }
}

struct CachedCatalog: Codable, Sendable {
    let cursor: CatalogCursor
    let page: CatalogPage
    let date: Date
    var validUntil: Date? = nil
}

struct CachedDetail: Codable, Sendable {
    let show: Show
    let episodes: [Episode]
    let date: Date
    var validUntil: Date? = nil
    var cast: [Credit]? = nil
    var staff: [Credit]? = nil
    var related: [Show]? = nil
    var creditsDate: Date? = nil
    var creditsExpiry: Date? = nil

    var supplementalDate: Date { creditsDate ?? date }

    func supplementalState(at now: Date = Date()) -> CatalogFreshness {
        CatalogFreshness.state(supplementalDate, now: now, validUntil: creditsExpiry)
    }

    mutating func discardExpiredCredits(at now: Date = Date()) {
        guard supplementalState(at: now) == .expired else { return }
        cast = nil
        staff = nil
        related = nil
        creditsDate = nil
        creditsExpiry = nil
    }
}

/// A small offline index of successful public metadata responses. The first search page is keyed by every filter.
actor CatalogCache {
    static let shared = CatalogCache()
    private let routing: CatalogRouting
    private let api: Bangumi
    private var files: CacheFiles
    private var root: URL { files.folder }
    private struct PendingEpisodes {
        let id = UUID()
        let epoch: NetworkEpoch
        let task: Task<[Episode], Error>
        var consumers = Set<UUID>()
    }

    private var requests: [Int: PendingEpisodes] = [:]
    private var generation = 0
    private var queryGeneration = 0

    struct Ticket: Sendable {
        let generation: Int
        let queryGeneration: Int
        let epoch: NetworkEpoch
    }

    func ticket() -> Ticket {
        Ticket(
            generation: generation, queryGeneration: queryGeneration, epoch: routing.snapshot.epoch)
    }

    private func current(_ ticket: Ticket?) -> Bool {
        guard let ticket else { return true }
        return !Task.isCancelled && generation == ticket.generation
            && ticket.epoch == routing.snapshot.epoch
    }
    init(
        root: URL = LocalFiles.cache.appending(path: "CatalogPages", directoryHint: .isDirectory),
        routing: CatalogRouting = .shared
    ) {
        self.routing = routing
        api = routing === CatalogRouting.shared ? .shared : Bangumi(http: HTTPClient(routing: routing))
        files = CacheFiles(folder: root, suffix: "json", count: 130, bytes: 40 << 20)
    }

    private func searchURL(_ options: SearchOptions) -> URL? {
        guard let data = try? options.body.encoded() else { return nil }
        let key = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent("query-" + key + ".json")
    }
    private func detailURL(_ id: Int, namespace: String?) -> URL {
        let prefix = id > 0 ? namespace.map { $0 + "-" } ?? "" : ""
        return root.appendingPathComponent("show-" + prefix + String(id) + ".json")
    }
    private func read<T: Decodable>(_ url: URL?) -> T? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private func save(_ item: some Encodable, to url: URL?) {
        guard let url, let data = try? JSONEncoder().encode(item), data.count < 5 << 20 else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            files.didStore(url)
        } catch { return }
    }
    func search(_ options: SearchOptions) -> CachedSearch? {
        guard let value: CachedSearch = read(searchURL(options)),
            CatalogFreshness.state(value.date, validUntil: value.validUntil) != .expired
        else { return nil }
        return value
    }
    private func catalogURL(_ feed: CatalogFeed, namespace: String?) -> URL {
        let prefix = namespace.map { $0 + "-" } ?? ""
        return root.appendingPathComponent("browse-" + prefix + feed.rawValue + ".json")
    }

    func catalog(_ cursor: CatalogCursor) -> (page: CachedCatalog?, generation: Int) {
        let namespace = routing.snapshot.catalogSources.cacheNamespace
        func page(_ scope: String?) -> CachedCatalog? {
            // Validate before choosing a source. A decodable but expired or
            // wrong-day mirror page must not hide a valid original.
            guard let saved: CachedCatalog = read(catalogURL(cursor.feed, namespace: scope)),
                CatalogFreshness.state(saved.date, validUntil: saved.validUntil) != .expired,
                cursor.allowsSnapshot(from: saved.cursor), !saved.page.entries.isEmpty,
                saved.page.next == nil || saved.page.next?.feed == cursor.feed
            else { return nil }
            return saved
        }
        if let namespace, let saved = page(namespace) { return (saved, generation) }
        return (page(nil), generation)
    }

    func store(_ result: CachedCatalog, generation: Int, epoch: NetworkEpoch? = nil) {
        let snapshot = routing.snapshot
        if let epoch, epoch != snapshot.epoch { return }
        guard self.generation == generation, !result.page.entries.isEmpty else { return }
        let url = catalogURL(result.cursor.feed, namespace: snapshot.catalogSources.cacheNamespace)
        if let old: CachedCatalog = read(url), old.date > result.date { return }
        guard result.validUntil.map({ $0 > Date() }) ?? true else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        save(result, to: url)
    }
    func store(_ page: CachedSearch, for options: SearchOptions, ticket: Ticket? = nil) {
        guard current(ticket), ticket?.queryGeneration == nil || ticket?.queryGeneration == queryGeneration else {
            return
        }
        if let old = search(options), old.date > page.date { return }
        guard !page.items.isEmpty, page.validUntil.map({ $0 > Date() }) ?? true else {
            clearSearch(options)
            return
        }
        save(page, to: searchURL(options))
    }
    func detail(_ id: Int, at now: Date = Date()) -> CachedDetail? {
        let namespace = routing.snapshot.catalogSources.cacheNamespace
        func detailIn(_ scope: String?) -> CachedDetail? {
            guard var value: CachedDetail = read(detailURL(id, namespace: scope)), value.show.id == id,
                CatalogFreshness.state(value.date, now: now, validUntil: value.validUntil) != .expired
            else { return nil }
            value.discardExpiredCredits(at: now)
            return value
        }
        if id > 0, let namespace, let saved = detailIn(namespace) { return saved }
        return detailIn(nil)
    }

    /// Keep the home screen independent of per-subject network calls and private file names.
    func homeHighlights(
        library: MediaLibrary, feed: DiscoveryItems, recent: Bool, suggestions: Bool,
        today: Date = Date()
    ) -> HomeHighlights {
        var episodes: [Int: [Episode]] = [:]
        var enriched = library
        let entries = library.collected.filter { $0.id > 0 && $0.shelf != .dropped }
        if recent {
            for entry in entries.lazy.filter({ $0.shelf == .watching }).prefix(24) {
                if Task.isCancelled { return HomeHighlights() }
                if let cached = detail(entry.id, at: today), cached.show.id == entry.id {
                    episodes[entry.id] = cached.episodes
                }
            }
        }
        if suggestions {
            for entry in entries.lazy.filter({ $0.favorite && $0.show.tags.isEmpty }).prefix(24) {
                if Task.isCancelled { return HomeHighlights() }
                if let show = detail(entry.id, at: today)?.show, show.id == entry.id {
                    enriched.entries[entry.id]?.show.tags = show.tags
                    if entry.show.studio == nil { enriched.entries[entry.id]?.show.studio = show.studio }
                }
            }
        }
        return HomeHighlights(
            recent: recent ? library.recentBroadcasts(episodes: episodes, today: today) : [],
            suggestions: suggestions
                ? enriched.suggestions(in: feed.season + feed.ranking + feed.trends + feed.today()) : []
        )
    }
    func store(_ update: CachedDetail, ticket: Ticket? = nil) {
        // Local library items use negative IDs. Only network lookups require a public ID.
        let namespace = routing.snapshot.catalogSources.cacheNamespace
        guard current(ticket), update.show.id != 0 else { return }
        let destination = detailURL(update.show.id, namespace: namespace)
        if let old = detail(update.show.id), old.date > update.date { return }
        guard update.validUntil.map({ $0 > Date() }) ?? true else {
            try? FileManager.default.removeItem(at: destination)
            return
        }
        var merged = update
        // Metadata requests are independent. A refresh of the episode list alone must not
        // discard the previously displayed cast when the credits endpoint is unavailable.
        if let previous = detail(update.show.id),
            (update.cast == nil && previous.cast != nil) || (update.staff == nil && previous.staff != nil)
                || (update.related == nil && previous.related != nil)
        {
            merged.cast = merged.cast ?? previous.cast
            merged.staff = merged.staff ?? previous.staff
            merged.related = merged.related ?? previous.related
            merged.creditsDate = min(update.supplementalDate, previous.supplementalDate)
            merged.creditsExpiry = [update.creditsExpiry, previous.creditsExpiry, previous.validUntil]
                .compactMap { $0 }.min()
        }
        // A no-store response for credits must not evict the fresh episode list.
        merged.discardExpiredCredits()
        guard current(ticket) else { return }
        save(merged, to: destination)
    }
    /// The local matcher and the detail screen can ask for the same series a few seconds apart.
    /// Only public identifiers and metadata are used in the shared catalog.
    func episodeMetadata(_ id: Int, known: Show? = nil) async throws -> [Episode] {
        guard id > 0, known == nil || known?.id == id else { throw MediaError.unexpectedData }
        let cached = detail(id)
        if let cached, !cached.episodes.isEmpty,
            CatalogFreshness.state(cached.date, validUntil: cached.validUntil) == .fresh
        {
            return cached.episodes
        }
        try Task.checkCancellation()
        let write = ticket()
        let consumer = UUID()
        let flight: PendingEpisodes
        if let pending = requests[id], pending.epoch == write.epoch {
            flight = pending
        } else {
            requests[id]?.task.cancel()
            let api = self.api.scoped()
            let task = Task {
                let began = Date()
                let list = try await api.episodes(id)
                var subject = cached?.show ?? known
                if subject == nil { subject = try? await api.detail(id) }
                try Task.checkCancellation()
                guard current(write), api.operation?.current == true else { throw CancellationError() }
                if let subject, subject.id == id, !list.isEmpty {
                    let existing = detail(id)?.show
                    store(
                        CachedDetail(
                            show: existing ?? subject, episodes: list, date: began,
                            validUntil: api.operation?.cacheExpiry), ticket: write)
                }
                return list
            }
            flight = PendingEpisodes(epoch: write.epoch, task: task)
            requests[id] = flight
        }
        requests[id]?.consumers.insert(consumer)
        defer { release(id, flight: flight.id, consumer: consumer) }
        return try await withTaskCancellationHandler {
            let episodes = try await flight.task.value
            try Task.checkCancellation()
            guard current(write) else { throw CancellationError() }
            return episodes
        } onCancel: {
            Task { await self.release(id, flight: flight.id, consumer: consumer) }
        }
    }

    private func release(_ id: Int, flight: UUID, consumer: UUID) {
        guard requests[id]?.id == flight else { return }
        requests[id]?.consumers.remove(consumer)
        if requests[id]?.consumers.isEmpty == true {
            requests.removeValue(forKey: id)?.task.cancel()
        }
    }

    func clearSearch(_ options: SearchOptions) {
        if let url = searchURL(options) { try? FileManager.default.removeItem(at: url) }
    }
    func diskUsage() throws -> Int64 { try files.usage() }

    @discardableResult func clear(queriesOnly: Bool = false) -> Bool {
        queryGeneration &+= 1
        if queriesOnly { return files.clear(prefix: "query-") }
        generation += 1
        for request in requests.values { request.task.cancel() }
        requests.removeAll()
        return files.clear()
    }
}
