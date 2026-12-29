import Foundation

actor EndpointHealth {
    struct Key: Hashable, Sendable {
        let epoch: NetworkEpoch
        let category: RequestCategory
        let host: String

        init(_ snapshot: NetworkSnapshot, _ category: RequestCategory, _ host: String) {
            epoch = snapshot.epoch
            self.category = category
            self.host = host.lowercased()
        }
    }

    struct Permit: Sendable {
        let key: Key
        fileprivate let circuit: UUID
        fileprivate let probe: UUID?
    }

    enum Outcome: Sendable {
        case validated, ignored, failed(NetworkFailure)
    }

    private struct Record {
        var circuit = UUID()
        var lastSuccess: NetworkClock.Instant?
        var failures = 0
        var retryAt: NetworkClock.Instant?
        var probe: UUID?
    }

    // A rate limit applies across mirrors and network changes, independently
    // of per-host reachability. Never use a new epoch to evade Retry-After.
    enum Service: Hashable, Sendable {
        case catalog, rules, artwork, other(String)
    }

    private let routing: CatalogRouting
    private let clock: NetworkClock
    private var epoch: NetworkEpoch?
    private var records: [Key: Record] = [:]
    private var limits: [Service: NetworkClock.Instant] = [:]

    init(routing: CatalogRouting, clock: NetworkClock = NetworkClock()) {
        self.routing = routing
        self.clock = clock
    }

    private func current(_ key: Key) -> Bool {
        let active = routing.snapshot.epoch
        if active != epoch {
            records.removeAll()
            epoch = active
        }
        return active == key.epoch
    }

    func success(_ key: Key) -> NetworkClock.Instant? {
        guard current(key), let record = records[key], record.retryAt == nil, let date = record.lastSuccess,
            date + .seconds(300) > clock.now()
        else { return nil }
        return date
    }

    func checkLimit(_ service: Service) throws {
        if let date = limits[service] {
            let delay = clock.now().duration(to: date)
            if delay > .zero { throw NetworkFailure(.rateLimit, status: 429, retryAfter: delay) }
            limits[service] = nil
        }
    }

    func acquire(_ key: Key, service: Service) throws -> Permit? {
        guard current(key) else { throw CancellationError() }
        try checkLimit(service)
        var record = records[key] ?? Record()
        if let retry = record.retryAt {
            guard retry <= clock.now(), record.probe == nil else { return nil }
            record.probe = UUID()
        }
        records[key] = record
        return Permit(key: key, circuit: record.circuit, probe: record.probe)
    }

    func validate(_ permit: Permit, service: Service) throws {
        guard current(permit.key) else { throw CancellationError() }
        try checkLimit(service)
        guard let record = records[permit.key], record.circuit == permit.circuit, record.probe == permit.probe
        else {
            throw NetworkFailure(.connect)
        }
    }

    // Unlike reachability, a server limit applies even when a handover or a
    // winning hedge has already made the attempt ineligible to publish data.
    func recordLimit(_ failure: NetworkFailure, service: Service) {
        guard failure.kind == .rateLimit, let delay = failure.retryAfter else { return }
        let now = clock.now()
        limits[service] = max(limits[service] ?? now, now + delay)
    }

    func finish(_ permit: Permit, _ outcome: Outcome, service: Service) {
        if case .failed(let failure) = outcome { recordLimit(failure, service: service) }
        let key = permit.key
        guard current(key) else { return }
        guard var record = records[key], record.circuit == permit.circuit, record.probe == permit.probe else {
            return
        }
        record.probe = nil
        switch outcome {
        case .validated:
            record.failures = 0
            record.retryAt = nil
            record.lastSuccess = clock.now()
        case .failed(let failure) where failure.kind != .cancelled:
            if failure.connectionFailure {
                record.failures += 1
            } else if failure.status != nil || failure.kind == .invalidData || failure.kind == .ruleMismatch {
                record.failures = 0
            }
            if record.failures >= 2 || permit.probe != nil {
                record = Record(retryAt: clock.now() + .seconds(60))
            }
        case .ignored, .failed: break
        }
        records[key] = record
    }
}
