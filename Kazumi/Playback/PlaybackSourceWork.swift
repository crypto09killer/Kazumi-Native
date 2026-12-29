import Foundation
import KazumiCore

/// One instance per episode request and network epoch. Share only live page
/// reads. A token URL is never memoized after the resolver has returned.
@MainActor final class PlaybackSourceWork {
    private struct Key: Hashable {
        let episode: Int
        let rule: String?
        let page: URL

        init(_ track: PlayTrack) {
            episode = track.number
            rule = track.rule?.id
            page = track.url.absoluteURL
        }
    }
    private struct Flight {
        let id: UUID
        let task: Task<Result<URL, Error>, Never>
        var readers = 0
    }
    private var requests: [Key: Flight] = [:]
    #if DEBUG
    var readerCount: Int { requests.values.reduce(0) { $0 + $1.readers } }
    #endif
    private var decoding: Set<Key> = []
    private(set) var valid = true
    let epoch: NetworkEpoch
    let decoders: RequestGate
    private let pages = RequestGate(slots: 3)

    init(snapshot: NetworkSnapshot = CatalogRouting.shared.snapshot) {
        epoch = snapshot.transportEpoch
        let limited = snapshot.path.map { $0.constrained || $0.metered } ?? false
        decoders = RequestGate(slots: limited || ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 : 2)
    }

    func invalidate() {
        valid = false
        for flight in requests.values { flight.task.cancel() }
        requests.removeAll()
        decoding.removeAll()
    }

    func isDecoding(_ track: PlayTrack) -> Bool { decoding.contains(Key(track)) }
    func claim(_ track: PlayTrack) -> Bool { valid && decoding.insert(Key(track)).inserted }
    func release(_ track: PlayTrack) { decoding.remove(Key(track)) }

    func resolve(
        _ track: PlayTrack, using operation: @escaping @MainActor (PlayTrack) async throws -> URL
    ) async throws -> URL {
        try Task.checkCancellation()
        let key = Key(track)
        guard valid, !isDecoding(track) else { throw CancellationError() }
        if requests[key] == nil {
            let id = UUID()
            let task = Task<Result<URL, Error>, Never> { [weak self, pages] in
                defer {
                    if self?.requests[key]?.id == id { self?.requests[key] = nil }
                }
                do {
                    let value = try await pages.perform { try await operation(track) }
                    return .success(value)
                } catch { return .failure(error) }
            }
            requests[key] = Flight(id: id, task: task)
        }
        guard var flight = requests[key] else { throw CancellationError() }
        flight.readers += 1
        requests[key] = flight
        defer {
            if var active = requests[key], active.id == flight.id {
                active.readers -= 1
                if active.readers == 0 {
                    requests[key] = nil
                    active.task.cancel()
                } else {
                    requests[key] = active
                }
            }
        }
        guard let result = await flight.task.valueUntilCancelled(), valid, !Task.isCancelled else {
            throw CancellationError()
        }
        return try result.get()
    }
}
