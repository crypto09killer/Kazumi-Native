import Foundation

/// The grant lives only as long as one player item. Publish the paths of a
/// playlist atomically, after all of its tags and resource URLs validate.
actor HLSRegistry {
    nonisolated let rootPath: String
    private let prefix: String
    private let origin: HLSOrigin
    private let gate: RequestGate
    private var resources: [String: HLSResource]
    private var paths: [HLSResource: String]
    private var playlists: [String: Data] = [:]
    private var playlistBytes = 0
    private var recent: (path: String, data: Data, type: String)?
    private var stopped = false
    private static let playlistType = "application/vnd.apple.mpegurl"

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
        resources.removeAll()
        paths.removeAll()
        playlists.removeAll()
        recent = nil
    }

    func respond(_ request: HLSLocalRequest) async throws -> Data {
        let (data, type) = try await load(request.path)
        try origin.check()
        guard !stopped else { throw CancellationError() }
        return try request.response(data, type: type)
    }

    private func load(_ path: String) async throws -> (Data, String) {
        try origin.check()
        guard !stopped, let resource = resources[path] else { throw HLSLocalRequest.Invalid.missing }
        if let saved = playlists[path] { return (saved, Self.playlistType) }
        if let recent, recent.path == path { return (recent.data, recent.type) }

        let (data, finalURL) = try await gate.perform { [origin] in try await origin.fetch(resource) }
        try origin.check()
        guard !stopped else { throw CancellationError() }
        if resource.kind == .playlist {
            if let saved = playlists[path] { return (saved, Self.playlistType) }
            return (try publish(data, at: path, parent: resource, base: finalURL), Self.playlistType)
        }
        let type = try HLSPayload.type(of: data, for: resource)
        // A HEAD or an initial small Range is often followed by a second
        // request. Keep at most one small, validated object in memory.
        recent = data.count <= 3 << 20 ? (path, data, type) : nil
        return (data, type)
    }

    private func publish(_ data: Data, at path: String, parent: HLSResource, base: URL) throws -> Data {
        var staged = [HLSResource: String]()
        let local = try HLSManifest.rewrite(data, parent: parent, base: base) { item in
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
