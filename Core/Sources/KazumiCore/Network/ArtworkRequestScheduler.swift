import Foundation

/// Stored values are compatible with the existing image source setting.
/// Permission to share the public image address is checked separately.
public enum ArtworkPreference: String, Sendable {
    case automatic, original = "direct", relay
}

public struct LoadedArtwork<Value: Sendable>: Sendable {
    public enum Source: Sendable { case cache, original, accelerator }
    public let image: Value
    public let source: Source
    public let validUntil: Date?
}

/// Only canonical public Bangumi image files may enter this path. An adapter
/// must explicitly enable the accelerator and supply its real thumbnail decoder.
public struct ArtworkRequestScheduler: Sendable {
    public static let shared = ArtworkRequestScheduler()
    private static let downloads = RequestGate(slots: 6)
    private let http: HTTPClient
    private let gate: RequestGate
    private let clock: NetworkClock

    public init(http: HTTPClient = .shared) {
        self.init(http: http, gate: Self.downloads, clock: NetworkClock())
    }

    init(http: HTTPClient, gate: RequestGate, clock: NetworkClock) {
        self.http = http
        self.gate = gate
        self.clock = clock
    }

    public func load<Value: Sendable>(
        _ url: URL, allowAcceleration: Bool, preference: ArtworkPreference = .automatic, cached: Value? = nil,
        lowPower: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled,
        decode: @escaping @Sendable (Data) throws -> Value?
    ) async throws -> LoadedArtwork<Value> {
        try Task.checkCancellation()
        if let cached { return .init(image: cached, source: .cache, validUntil: nil) }
        let budget = RequestBudget(.seconds(8), clock: clock)
        let snapshot = http.routing.snapshot
        let original = Self.imageRequest(url)
        guard RequestCategory.artwork.allowsAlternates(for: original) else {
            throw NetworkFailure(.policy)
        }
        var sources = [url]
        if allowAcceleration, preference != .original {
            let endpoint = try WebAddress.checked("https://wsrv.nl/")
            let relay = try WebAddress.adding(["url": url.absoluteString], to: endpoint)
            sources = preference == .relay ? [relay, url] : [url, relay]
        }
        let candidates = sources.map { source in
            RequestCandidate<LoadedArtwork<Value>>(host: source.host ?? "", gate: gate) { active, slice in
                let start = Date()
                let payload = try await http.fetch(
                    Self.imageRequest(source), snapshot: active, budget: slice, limit: 8 << 20)
                try Task.checkCancellation()
                guard !payload.data.isEmpty, let value = try decode(payload.data) else {
                    throw NetworkFailure(.invalidData)
                }
                let maximum = start.addingTimeInterval(7 * 86400)
                let result = LoadedArtwork(
                    image: value, source: source == url ? .original : .accelerator,
                    validUntil: min(maximum, payload.cacheExpiry(at: start) ?? maximum))
                return ValidatedResponse(value: result)
            }
        }
        return try await http.executor.run(
            candidates, original: original, category: .artwork, service: .artwork,
            snapshot: snapshot, budget: budget, hedgeAfter: .milliseconds(600),
            preferFirst: preference == .relay, lowPower: lowPower)
    }

    static func imageRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return request
    }

    /// The Bangumi image API can return a CDN address. Accept only a matching,
    /// unsigned public file. Build a new request rather than copying headers.
    static func redirect(_ original: URLRequest, to url: URL) -> URLRequest? {
        guard let from = original.url, from.host == "api.bgm.tv", url.host == "lain.bgm.tv",
            original.value(forHTTPHeaderField: "Accept") == "image/*",
            RequestCategory.artwork.allowsAlternates(for: original)
        else { return nil }
        var next = imageRequest(url)
        guard RequestCategory.artwork.allowsAlternates(for: next) else { return nil }
        let path = from.path.split(separator: "/")
        let file = url.path.split(separator: "/")
        let kind = path[1] == "subjects" ? "cover" : (path[1] == "persons" ? "mono" : "crt")
        guard file[1] == kind, file[5].prefix(while: { $0.isNumber }) == path[2] else { return nil }
        next.cachePolicy = original.cachePolicy
        next.timeoutInterval = original.timeoutInterval
        return next
    }
}
