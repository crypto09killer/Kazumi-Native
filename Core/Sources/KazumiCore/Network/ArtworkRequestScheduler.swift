import Foundation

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
        _ url: URL, allowAcceleration: Bool, cached: Value? = nil,
        lowPower: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled,
        decode: @escaping @Sendable (Data) throws -> Value?
    ) async throws -> LoadedArtwork<Value> {
        try Task.checkCancellation()
        if let cached { return .init(image: cached, source: .cache, validUntil: nil) }
        let budget = RequestBudget(.seconds(8), clock: clock)
        let snapshot = http.routing.snapshot
        let original = URLRequest(url: url)
        guard url.host == "lain.bgm.tv", RequestCategory.artwork.allowsAlternates(for: original) else {
            throw NetworkFailure(.policy)
        }
        var sources = [url]
        if allowAcceleration {
            let endpoint = try WebAddress.checked("https://wsrv.nl/")
            sources.append(try WebAddress.adding(["url": url.absoluteString], to: endpoint))
        }
        let candidates = sources.map { source in
            RequestCandidate<LoadedArtwork<Value>>(host: source.host ?? "", gate: gate) { active, slice in
                let start = Date()
                let payload = try await http.fetch(
                    URLRequest(url: source), snapshot: active, budget: slice, limit: 8 << 20)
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
            snapshot: snapshot, budget: budget, hedgeAfter: .milliseconds(600), lowPower: lowPower)
    }
}
