import Foundation
import Synchronization

/// One user operation, including fallback calls and any pages skipped by a grid.
/// All attempts see the same route, budget and most restrictive cache deadline.
public final class CatalogOperation: Sendable {
    let snapshot: NetworkSnapshot
    let budget: RequestBudget
    let routing: CatalogRouting
    private let limit = Mutex<Date?>(nil)
    public var cacheExpiry: Date? { limit.withLock { $0 } }
    public var serial: Bool {
        snapshot.path?.constrained == true || snapshot.path?.metered == true
            || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    public var epoch: NetworkEpoch { snapshot.epoch }
    public var current: Bool { routing.snapshot.epoch == snapshot.epoch }

    public init(routing: CatalogRouting = .shared, budget: RequestBudget = .init(.seconds(8))) {
        self.routing = routing
        self.snapshot = routing.snapshot
        self.budget = budget
    }

    func restrictCache(_ expiry: Date?) {
        guard let expiry else { return }
        limit.withLock { $0 = min($0 ?? expiry, expiry) }
    }

}

/// Only named Bangumi operations may opt into a future approved adapter.
/// Search compatibility (including the keyword in the path) stays on the origin.
enum PublicCatalogPolicy {
    static func candidates(for original: URLRequest, category: RequestCategory) throws -> [URLRequest] {
        guard let url = original.url, WebAddress.allowed(url), url.port == nil, url.fragment == nil,
            original.allHTTPHeaderFields?.keys.allSatisfy({
                ["accept", "accept-language", "user-agent", "cache-control", "content-type"].contains(
                    $0.lowercased())
            }) != false
        else { throw NetworkFailure(.policy) }
        switch category {
        case .search:
            let method = original.httpMethod
            let path = url.path(percentEncoded: true)
            let search = method == "POST" && path == "/v0/search/subjects" && original.httpBody != nil
            let title =
                method == "GET" && path.hasPrefix("/search/subject/") && path.split(separator: "/").count == 3
                && original.httpBody == nil
            guard url.host == "api.bgm.tv", (search || title) else { throw NetworkFailure(.policy) }
        case .publicEpisodes:
            let parts = url.path(percentEncoded: true).split(separator: "/")
            let legacy =
                url.host == "api.bgm.tv" && url.query == nil && original.httpMethod == "GET"
                && original.httpBody == nil && parts.count == 3 && parts[0] == "subject" && parts[2] == "ep"
                && Int(parts[1]).map { $0 > 0 } == true
            guard category.allowsAlternates(for: original) || legacy else { throw NetworkFailure(.policy) }
        case .publicCatalog:
            guard category.allowsAlternates(for: original) else { throw NetworkFailure(.policy) }
        default:
            throw NetworkFailure(.policy)
        }
        // No third-party data service has been approved for this build.
        return [original]
    }
}

extension Bangumi {
    /// Independent resources on the same detail page share a network snapshot,
    /// not a deadline. A resource's own pagination and retries keep its deadline.
    public func independentResource() throws -> Self {
        guard let operation else { return scoped() }
        try Task.checkCancellation()
        let child = CatalogOperation(
            routing: http.routing, budget: RequestBudget(.seconds(8), clock: operation.budget.clock))
        guard operation.routing === http.routing, child.epoch == operation.epoch else { throw CancellationError() }
        return Self(http: http, operation: child)
    }

    func read<Value: Sendable>(
        _ request: URLRequest, category: RequestCategory = .publicCatalog,
        reserve: Duration = .zero, retry: Bool = true,
        validate: @escaping @Sendable (JSONValue) throws -> Value
    ) async throws -> Value {
        let op = operation ?? CatalogOperation(routing: http.routing)
        guard op.current, op.routing === http.routing else { throw CancellationError() }
        let sources = try PublicCatalogPolicy.candidates(for: request, category: category)
        let candidates = sources.map { source in
            RequestCandidate<Value>(host: source.url?.host ?? "") { snapshot, budget in
                let started = Date()
                let data = try await http.fetch(source, category: category, snapshot: snapshot, budget: budget)
                let value = try validate(JSONValue(data: data.data))
                try budget.check()
                op.restrictCache(data.cacheExpiry(at: started))
                return ValidatedResponse(value: value)
            }
        }
        let time = op.budget.remaining
        let overall = op.budget.limited(to: max(time / 2, time - reserve))
        let canRetry =
            retry && request.httpMethod == "GET" && sources.count == 1 && category.allowsAlternates(for: request)
            && time >= .seconds(1)
        do {
            // A retry against the same origin cannot outrun a slow response by
            // cutting it short. Only a distinct fallback gets reserved time.
            return try await http.executor.run(
                candidates, original: request, category: category, service: .catalog,
                snapshot: op.snapshot, budget: overall, hedgeAfter: .milliseconds(800))
        } catch {
            try Task.checkCancellation()
            guard op.current else { throw CancellationError() }
            guard canRetry, NetworkFailure.classify(error).transient,
                overall.remaining > .milliseconds(400)
            else { throw error }
            try await overall.clock.sleep(overall.clock.now() + .milliseconds(300))
            return try await http.executor.run(
                candidates, original: request, category: category, service: .catalog,
                snapshot: op.snapshot, budget: overall)
        }
    }
}
