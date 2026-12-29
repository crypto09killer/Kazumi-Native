import Foundation
import Synchronization

/// The grant lives only as long as one player item. Publish the paths of a
/// playlist atomically, after all of its tags and resource URLs validate.
actor HLSRegistry {
    nonisolated let rootPath: String
    // Only the video fragment covering the requested VOD checkpoint counts.
    // A prefetched fragment, audio track or initialization map cannot confirm it.
    nonisolated let resumeResult = Mutex<Result<Void, PlaybackFailure>?>(nil)
    private let prefix: String
    private let origin: HLSOrigin
    private let gate: RequestGate
    private var resources: [String: HLSResource]
    private var paths: [HLSResource: String]
    private var playlists: [String: Data] = [:]
    // A 410 retires exactly this resource for this grant. AVPlayer can ask
    // for the same local path repeatedly while the buffered tail plays.
    private var gone = [String: PlaybackFailure]()
    private var playlistBytes = 0
    private var recent: (path: String, data: Data, type: String)?
    // A path identifies one object within this grant, including its byte
    // range, track and credential scope.
    private var transfers = [String: Transfer]()
    var readerCount: Int { transfers.values.reduce(0) { $0 + $1.readers.count } }
    private var stopped = false
    private static let playlistType = "application/vnd.apple.mpegurl"

    private typealias Payload = (Data, String)
    private struct Transfer {
        let task: Task<Void, Never>
        var readers: [UUID: CheckedContinuation<Payload, Error>] = [:]

        func finish(_ result: Result<Payload, Error>) {
            for reader in readers.values { reader.resume(with: result) }
        }
    }

    init(origin: HLSOrigin) {
        self.origin = origin
        let path = origin.grant.snapshot.path
        gate = RequestGate(slots: path?.constrained == true || path?.metered == true ? 1 : 3)
        let root = HLSResource(origin.grant.root)
        prefix = "/" + UUID().uuidString.lowercased() + "/"
        rootPath = prefix + UUID().uuidString.lowercased() + ".m3u8"
        resources = [rootPath: root]
        paths = [root: rootPath]
    }

    func prepare() async throws {
        _ = try await load(rootPath)
    }

    func stop() {
        stopped = true
        for transfer in transfers.values {
            transfer.task.cancel()
            transfer.finish(.failure(CancellationError()))
        }
        transfers.removeAll()
        resources.removeAll()
        paths.removeAll()
        playlists.removeAll()
        gone.removeAll()
        recent = nil
    }

    func respond(_ request: HLSLocalRequest) async throws -> Data {
        let (data, type) = try await load(request.path)
        try origin.check()
        guard !stopped else { throw CancellationError() }
        return try request.response(data, type: type)
    }

    private func load(_ path: String) async throws -> Payload {
        try origin.check()
        guard !stopped, let resource = resources[path] else { throw HLSLocalRequest.Invalid.missing }
        if let saved = playlists[path] { return (saved, Self.playlistType) }
        if let recent, recent.path == path { return (recent.data, recent.type) }

        if let expired = gone[path] { throw expired }
        // AVPlayer can seek into a fragment still being prefetched. Share
        // the validated bytes, then apply each local Range in respond().
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { reader in
                transfers[path, default: start(resource, at: path)].readers[id] = reader
            }
        } onCancel: {
            Task { await self.cancelReader(id, at: path) }
        }
    }

    private func start(_ resource: HLSResource, at path: String) -> Transfer {
        let task = Task {
            let result: Result<Payload, Error>
            do { result = .success(try await fetch(resource, at: path)) }
            catch { result = .failure(error) }
            // The last reader may have left and a new request started at the same path.
            guard !Task.isCancelled else { return }
            transfers.removeValue(forKey: path)?.finish(result)
        }
        return Transfer(task: task)
    }

    private func cancelReader(_ id: UUID, at path: String) {
        guard let reader = transfers[path]?.readers.removeValue(forKey: id) else { return }
        if transfers[path]?.readers.isEmpty == true {
            transfers.removeValue(forKey: path)?.task.cancel()
        }
        reader.resume(throwing: CancellationError())
    }

    private func fetch(_ resource: HLSResource, at path: String) async throws -> Payload {
        let data: Data
        let finalURL: URL
        do {
            (data, finalURL) = try await origin.fetch(resource, gate: gate)
        } catch let failure as PlaybackFailure where failure.reason.status == 410 {
            try origin.check()
            if !stopped {
                gone[path] = failure
                if resource.coversResume {
                    resumeResult.withLock { if $0 == nil { $0 = .failure(failure) } }
                }
            }
            throw failure
        }
        try origin.check()
        guard !stopped else { throw CancellationError() }
        if resource.kind == .playlist {
            return (try publish(data, at: path, parent: resource, base: finalURL), Self.playlistType)
        }
        let type = try HLSPayload.type(of: data, for: resource)
        if resource.coversResume { resumeResult.withLock { $0 = .success(()) } }
        // A HEAD or an initial small Range is often followed by a second
        // request. Keep at most one small, validated object in memory.
        recent = data.count <= 3 << 20 ? (path, data, type) : nil
        return (data, type)
    }

    private func publish(_ data: Data, at path: String, parent: HLSResource, base: URL) throws -> Data {
        var staged = [HLSResource: String]()
        let local = try HLSManifest.rewrite(data, parent: parent, base: base, grant: origin.grant) { item in
            if let existing = paths[item] ?? staged[item] { return existing }
            guard paths.count + staged.count < 12288 else { throw PlaybackFailure(.manifest, .init(.manifest)) }
            let id = prefix + UUID().uuidString.lowercased() + "." + item.suffix
            staged[item] = id
            return id
        }
        guard playlists.count < 48, playlistBytes + local.count <= 6 << 20 else {
            throw PlaybackFailure(.manifest, .init(.manifest))
        }
        for (item, id) in staged {
            paths[item] = id
            resources[id] = item
        }
        playlists[path] = local
        playlistBytes += local.count
        return local
    }
}
