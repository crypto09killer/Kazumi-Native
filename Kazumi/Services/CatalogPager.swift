import Foundation
import KazumiCore
import Observation

/// One instance lives with one screen, not with individual recycled posters.
/// The disk cache stores only the first page. Navigation keeps the entire run.
@MainActor @Observable
final class CatalogPager {
    typealias Fetch = @Sendable (CatalogCursor, Bool) async throws -> CatalogPage
    let feed: CatalogFeed
    private(set) var entries: [CatalogEntry] = []
    private(set) var next: CatalogCursor?
    private(set) var loading = false
    private(set) var failure: String?
    private(set) var updated: Date?
    @ObservationIgnored private var ids = Set<Int>()
    @ObservationIgnored private var current: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var replacing = false
    @ObservationIgnored private var retryCursor: CatalogCursor?
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let cache: CatalogCache?

    init(_ feed: CatalogFeed, cache: CatalogCache? = .shared, fetch: Fetch? = nil) {
        self.feed = feed
        #if DEBUG && targetEnvironment(simulator)
        if fetch == nil && PlaybackFixture.usesCatalogPages {
            self.cache = nil
            self.fetch = PlaybackFixture.page
            return
        }
        #endif
        self.cache = cache
        self.fetch = fetch ?? { try await Bangumi.shared.catalog($0, refresh: $1) }
    }

    isolated deinit { current?.cancel() }

    func open() async {
        if let current { await current.value; return }
        guard updated == nil, failure == nil else { return }
        await run(initial: true, refresh: false)
    }

    func refresh() async {
        if let current, replacing { await current.value; return }
        await run(initial: true, refresh: true)
    }

    func more() async {
        guard next != nil, !loading, failure == nil else { return }
        await run(initial: false, refresh: false)
    }

    func retry() async {
        guard failure != nil, !loading else { return }
        await run(initial: replacing, refresh: replacing, resuming: retryCursor)
    }

    private func apply(_ page: CatalogPage, replacing: Bool) {
        if replacing { ids.removeAll(keepingCapacity: true) }
        var boundary = replacing ? nil : entries.last?.show.date
        let additions = page.entries.filter { entry in
            if feed == .latest, let boundary, entry.show.date > boundary { return false }
            guard ids.insert(entry.id).inserted else { return false }
            boundary = entry.show.date
            return true
        }
        if replacing { entries = additions } else { entries.append(contentsOf: additions) }
        next = page.next
    }

    private func run(initial: Bool, refresh: Bool, resuming: CatalogCursor? = nil) async {
        let token = UUID()
        generation = token
        current?.cancel()
        replacing = initial
        retryCursor = nil
        loading = true
        failure = nil
        let start = initial ? CatalogCursor(feed) : next
        let work = Task { [weak self, cache, fetch] in
            defer {
                if let self, self.generation == token {
                    self.loading = false
                    self.current = nil
                }
            }
            guard let start else { return }
            var cursor = resuming ?? start
            let began = Date()
            let saved = initial ? await cache?.catalog(cursor) : nil
            guard !Task.isCancelled, self?.generation == token else { return }
            if !refresh, let cached = saved?.page {
                self?.apply(cached.page, replacing: true)
                self?.updated = cached.date
                if cached.cursor == cursor && (0..<1800).contains(began.timeIntervalSince(cached.date)) { return }
            }
            do {
                // An empty month, duplicates across pages, or filtered future
                // premieres must not turn the footer into a permanent dead end.
                for _ in 0..<5 {
                    let page = try await fetch(cursor, refresh)
                    try Task.checkCancellation()
                    guard let self, self.generation == token else { return }
                    guard page.next != cursor, page.next == nil || page.next?.feed == self.feed else {
                        throw MediaError.unexpectedData
                    }
                    let boundary = !initial && self.feed == .latest ? self.entries.last?.show.date : nil
                    if !page.entries.contains(where: { entry in
                        (initial || !self.ids.contains(entry.id))
                            && (boundary.map { entry.show.date <= $0 } ?? true)
                    }),
                        let continuation = page.next
                    {
                        cursor = continuation
                        continue
                    }
                    if initial && page.entries.isEmpty && !self.entries.isEmpty {
                        throw MediaError.unexpectedData
                    }
                    self.apply(page, replacing: initial)
                    if initial {
                        self.updated = began
                        if let saved {
                            await cache?.store(
                                .init(cursor: start, page: page, date: began), generation: saved.generation)
                        }
                    }
                    return
                }
                throw MediaError.message("这几页没有可显示的作品。可继续查看更早的内容。")
            } catch {
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.retryCursor = cursor
                self.failure = readableError(error)
            }
        }
        current = work
        await work.value
    }
}
