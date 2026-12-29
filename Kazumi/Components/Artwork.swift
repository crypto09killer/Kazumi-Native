import ImageIO
import KazumiCore
import SwiftUI

actor ArtworkCache {
    static let shared = ArtworkCache()
    typealias Fetch = @Sendable (URLRequest) async throws -> Data
    private let fetch: Fetch
    private let images = NSCache<NSString, WillDisplay>()
    // System cache eviction must not hide a cover that the view still owns.
    // The bounded lookup never retains pixel data or initiates a new fetch.
    private struct DisplayedCover {
        let identity: String
        weak var image: CGImage?
    }
    private var recentlyDisplayed: [DisplayedCover] = []
    private var lastDirectSuccess = Date.distantPast
    private var lastDirectFailure = Date.distantPast
    private var inFlight: [String: Task<CGImage, Error>] = [:]
    private var generation = UUID()
    #if DEBUG
    // Tests can hold the fetch until the visible caller actually joins it.
    private(set) var visibleJoinCount = 0
    #endif
    private final class WillDisplay {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    init(fetch: @escaping Fetch = { try await HTTPClient.shared.data(for: $0, limit: 18 << 20, retry: false) }) {
        self.fetch = fetch
        images.totalCostLimit = 85 << 20
    }

    /// Control Center only reuses a cover the user has already seen. Do not
    /// probe a CDN or wait for an in-flight image from this path.
    func displayedCover(for show: Show, mode: String) -> CGImage? {
        guard !show.isPersonal else { return nil }
        for url in [show.image, show.thumbnail].compactMap({ $0 }) {
            let id = "\(mode)@\(url.absoluteString)"
            if let image = recentlyDisplayed.last(where: { $0.identity == id })?.image {
                return image
            }
        }
        return nil
    }

    func clear() {
        generation = UUID()
        pending.removeAll()
        prefetchOwner = nil
        for task in inFlight.values { task.cancel() }
        inFlight = [:]
        images.removeAllObjects()
        recentlyDisplayed.removeAll()
        lastDirectSuccess = .distantPast
        lastDirectFailure = .distantPast
    }

    private func imageAddresses(_ url: URL, mode: String) -> [URL] {
        // Only known public artwork paths can be offered to the optional image CDN.
        guard mode != "direct", url.host == "lain.bgm.tv", url.query == nil, url.fragment == nil,
            url.path.contains("/pic/"), !url.path.contains(".."),
            let relay = URL(string: "https://wsrv.nl/?url=" + ("lain.bgm.tv" + url.path).queryEncoded)
        else { return [url] }
        // Use completed requests as the route signal. A slow first poster must
        // not block cached images or make every other row wait for a probe.
        if mode == "relay"
            || (lastDirectFailure > lastDirectSuccess && Date().timeIntervalSince(lastDirectFailure) < 60)
        {
            return [relay, url]
        }
        return [url, relay]
    }

    func load(_ url: URL, maxPixels: Int, mode: String, prefetch: Bool = false) async throws -> CGImage {
        try Task.checkCancellation()
        let key = "\(mode):\(maxPixels)@\(url.absoluteString)"
        // A speculative download is not a displayed cover for Now Playing.
        func displayed(_ image: CGImage) {
            guard !prefetch, !Task.isCancelled else { return }
            let identity = "\(mode)@\(url.absoluteString)"
            recentlyDisplayed.removeAll { $0.identity == identity }
            if recentlyDisplayed.count >= 256 { recentlyDisplayed.removeFirst() }
            recentlyDisplayed.append(DisplayedCover(identity: identity, image: image))
        }
        if let cached = images.object(forKey: key as NSString) {
            displayed(cached.image)
            return cached.image
        }
        let started = generation
        if let active = inFlight[key] {
            #if DEBUG
            if !prefetch { visibleJoinCount += 1 }
            #endif
            let image = try await active.value
            guard started == generation else { throw CancellationError() }
            displayed(image)
            return image
        }
        let task = Task { () throws -> CGImage in
            let candidates = imageAddresses(url, mode: mode)
            for address in candidates {
                try Task.checkCancellation()
                let automatic = mode == "automatic" && address == url && candidates.count > 1
                let cold = automatic && Date().timeIntervalSince(lastDirectSuccess) > 900
                var request = URLRequest(
                    url: address, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: cold ? 2 : 9)
                request.setValue("image/*", forHTTPHeaderField: "Accept")
                let data: Data
                do {
                    data = try await fetch(request)
                } catch {
                    try Task.checkCancellation()
                    if cold && generation == started { lastDirectFailure = Date() }
                    continue
                }
                try Task.checkCancellation()
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                    let image = CGImageSourceCreateThumbnailAtIndex(
                        source, 0,
                        [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceShouldCacheImmediately: true,
                        ] as CFDictionary)
                else { continue }
                guard generation == started else { throw CancellationError() }
                if automatic { lastDirectSuccess = Date() }
                // A visible waiter can resume before the prefetch caller. Publish
                // the pixels before completing the shared task in either order.
                images.setObject(
                    WillDisplay(image), forKey: key as NSString, cost: image.height * image.bytesPerRow)
                return image
            }
            throw MediaError.unexpectedData
        }
        inFlight[key] = task
        defer { if started == generation { inFlight[key] = nil } }
        let image = try await task.value
        guard started == generation, !task.isCancelled else { throw CancellationError() }
        displayed(image)
        return image
    }

    /// A visible request joins the same in-flight decode. Drop stale queued
    /// items when the reader moves more quickly than the network.
    private var pending: [(URL, String)] = []
    private var prefetchOwner: UUID?
    private var warming = 0

    func prefetch(_ addresses: [URL], mode: String, owner: UUID) {
        guard !Task.isCancelled else { return }
        #if os(macOS)
        let limit = 16, concurrency = 3
        #else
        let limit = 24, concurrency = 2
        #endif
        prefetchOwner = owner
        var seen = Set<URL>()
        pending = addresses.prefix(limit).compactMap { url in
            let key = "\(mode):540@\(url.absoluteString)"
            #if os(macOS)
            guard url.scheme == "https", url.host == "lain.bgm.tv", url.path.hasPrefix("/pic/cover/"),
                url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil
            else { return nil }
            #endif
            guard WebAddress.allowed(url), seen.insert(url).inserted,
                inFlight[key] == nil, images.object(forKey: key as NSString) == nil
            else { return nil }
            return (url, mode)
        }
        for _ in 0..<min(concurrency - warming, pending.count) {
            warming += 1
            Task(priority: .utility) { await warm() }
        }
    }

    func stopPrefetch(owner: UUID) {
        guard owner == prefetchOwner else { return }
        pending.removeAll()
        prefetchOwner = nil
    }

    private func warm() async {
        defer { warming -= 1 }
        while !pending.isEmpty {
            let (url, mode) = pending.removeFirst()
            _ = try? await load(url, maxPixels: 540, mode: mode, prefetch: true)
        }
    }
}

struct Artwork: View {
    let url: URL?
    var pixels = 540
    var alignment: Alignment = .center
    var symbol = "film.stack"
    @AppStorage("imageMode") private var mode = "automatic"
    @State private var bitmap: CGImage?
    @State private var displayedKey: String?
    @State private var failed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var key: String { "\(mode):\(pixels)@" + (url?.absoluteString ?? "") }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.artworkFill
                if displayedKey == key, let bitmap {
                    Image(decorative: bitmap, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                        .clipped()
                        .transition(.opacity)
                } else if url == nil || failed {
                    Image(systemName: symbol)
                        .font(.system(size: min(proxy.size.width, proxy.size.height) * 0.25, weight: .light))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .task(id: key) {
            guard displayedKey != key || bitmap == nil else { return }
            let requested = key
            failed = false
            bitmap = nil
            guard let url else { return }
            do {
                let result = try await ArtworkCache.shared.load(url, maxPixels: pixels, mode: mode)
                try Task.checkCancellation()
                withAnimation(reduceMotion ? nil : .easeIn(duration: 0.15)) {
                    displayedKey = requested
                    bitmap = result
                }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct Poster: View {
    let show: Show
    var badge = true
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if show.posterURL == nil, let file = app.library.entries[show.id]?.previewFile {
                EpisodeStill(file: file)
            } else {
                Artwork(url: show.posterURL, alignment: .top)
            }
        }
        .aspectRatio(0.70, contentMode: .fit)
        .overlay(alignment: .topTrailing) {
            if badge, let label = show.scoreLabel {
                Label(label, systemImage: "star.fill")
                    .font(.caption2.bold().monospacedDigit())
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .labelStyle(ScoreStyle())
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(.black.opacity(0.68), in: Capsule())
                    .padding(7)
            }
        }
        .overlay(alignment: .bottom) {
            if let latest = app.library.entries[show.id]?.latest, !latest.completed, latest.fraction > 0 {
                ProgressView(value: latest.fraction)
                    .padding(.horizontal, 9).padding(.vertical, 8)
                    .background(
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            }
        }
        .clipShape(.rect(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(
                .primary.opacity(0.07), lineWidth: 0.6)
        }
    }
}

extension LibraryEntry {
    var previewFile: SavedFile? {
        files[nextEpisode] ?? latest.flatMap { files[$0.episode] } ?? files.keys.min().flatMap { files[$0] }
    }
}

struct ScoreStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(.yellow).imageScale(.small)
            configuration.title.foregroundStyle(.white)
        }
    }
}

struct PosterTile: View {
    let show: Show
    var subtitle: String?
    var inShelf = false
    // The same show can appear in several shelves at once. The origin must
    // identify the concrete tile, including when navigating back into a shelf.
    @Namespace private var origin
    var body: some View {
        #if os(macOS)
        let destination = Destination.artwork(show, origin)
        let transition = true
        let titleFont = Font.system(size: 14, weight: .medium)
        let captionFont = Font.system(size: 12)
        let reserveTitle = inShelf || subtitle != nil
        #else
        let destination = inShelf ? Destination.artwork(show, origin) : .show(show)
        let transition = inShelf
        let titleFont = Font.subheadline.weight(.medium)
        let captionFont = Font.caption
        let reserveTitle = inShelf
        #endif
        NavigationLink(value: destination) {
            VStack(alignment: .leading, spacing: 8) {
                if transition {
                    Poster(show: show)
                        .matchedTransitionSource(id: show.id, in: origin) {
                            $0.clipShape(.rect(cornerRadius: 13, style: .continuous))
                        }
                } else {
                    Poster(show: show)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(show.title).font(titleFont).foregroundStyle(.primary)
                        .lineLimit(2, reservesSpace: reserveTitle)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if let subtitle {
                        Text(subtitle).font(captionFont).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            [show.title, show.scoreLabel.map { "评分 \($0)" }, subtitle].compactMap { $0 }.joined(separator: "，")
        )
        .accessibilityIdentifier("poster-\(show.id)")
        .contextMenu { ShowMenu(show: show) }
        #if os(macOS)
        .modifier(MacPosterPlay(show: show))
        #endif
    }
}

extension Show {
    var posterURL: URL? {
        if thumbnail?.path.contains("/pic/cover/c/") == true { return image ?? thumbnail }
        return thumbnail ?? image
    }
}
